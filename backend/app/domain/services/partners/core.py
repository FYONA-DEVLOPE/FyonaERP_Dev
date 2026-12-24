"""Codes, marketing operations, the commission ledger, balances and payouts.

All functions work inside the caller's transaction and never commit; the
API layer commits once and then calls ``notify.dispatch``. Concurrency:
* an operation is unique per (source, source_ref) — the payment itself;
* every ledger row is unique by ``idem_key``;
* balance-changing actions on one marketer lock the marketer row first.
"""
from __future__ import annotations

import json
import secrets
import uuid
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from typing import Optional
from uuid import UUID

from sqlalchemy import delete as sql_delete, func, select, update as sql_update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import get_logger
from app.domain.entities.partner_entities import (Partner, PartnerAccount, PartnerLedger, PartnerWallet,
                                                  PartnerPayout, PartnerReferral)

from . import config, notify

logger = get_logger("partners")

CODE_ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"
OPEN_PAYOUT = ("requested", "approved")
# Ledger rows that are income (the rest is money held for / released from a payout).
EARNED_KINDS = ("commission", "reversal", "gift", "deduction", "team_cut", "team_cut_back", "team_share", "team_share_back")
PLAN_AR = {"personal": "شخصي", "business": "أعمال", "premium": "أعمال + شخصي", "desktop": "الكمبيوتر"}
PLAN_EN = {"personal": "Personal", "business": "Business", "premium": "Business + Personal",
           "desktop": "Computer"}


class PartnerError(Exception):
    """message = Arabic, en = English (the partners app shows the user's language)."""

    def __init__(self, message: str, status: int = 400, code: str = "partner_error", en: Optional[str] = None):
        super().__init__(message)
        self.message, self.status, self.code = message, status, code
        self.en = en or message


def now() -> datetime:
    return datetime.now(timezone.utc)


# ── identifiers ──

def normalize_code(raw: Optional[str]) -> str:
    return "".join(ch for ch in (raw or "").upper() if ch.isalnum())[:16]


async def _unique(db: AsyncSession, column, make) -> str:
    for _ in range(40):
        cand = make()
        if (await db.execute(select(func.count()).where(column == cand))).scalar() == 0:
            return cand
    raise PartnerError("تعذر إنشاء رقم فريد، حاول مرة أخرى", 503, "busy", "Please try again")


async def new_code(db: AsyncSession) -> str:
    return await _unique(db, Partner.code,
                         lambda: "FY" + "".join(secrets.choice(CODE_ALPHABET) for _ in range(6)))


async def new_ref(db: AsyncSession, column, prefix: str) -> str:
    return await _unique(db, column, lambda: f"{prefix}-{secrets.randbelow(90_000_000) + 10_000_000}")


def mask_phone(phone: Optional[str]) -> Optional[str]:
    if not phone:
        return None
    p = phone.strip()
    if len(p) <= 7:
        return p[:2] + "•" * max(0, len(p) - 2)
    return p[:5] + "•" * (len(p) - 8) + p[-3:]


def plan_label(plan_key: str, locale: str = "ar") -> str:
    return (PLAN_EN if locale.startswith("en") else PLAN_AR).get(plan_key, plan_key)


# ── FX (the platform's own exchange-rate system, admin overrides included) ──

async def usd_rate(currency: str) -> Optional[Decimal]:
    """US dollars for ONE unit of `currency`, or None when unknown."""
    cur = (currency or "").upper()
    if cur == "USD":
        return Decimal(1)
    try:
        from app.domain.services.currency_service import CentralFXEngine
        res = await CentralFXEngine.get_instance().get_rate(cur, "USD")
        r = (res or {}).get("rate")
        if r and float(r) > 0:
            return Decimal(str(r))
    except Exception as exc:  # noqa: BLE001
        logger.warning("partner_fx_unavailable", currency=cur, error=str(exc))
    return None


# ── codes on the customer side ──

async def resolve_code(db: AsyncSession, raw: Optional[str], *, user_id=None) -> Optional[Partner]:
    """The approved marketer behind a code the customer typed (None if empty).

    Refuses unknown, unapproved or suspended codes and a marketer's own
    account (no self-commission)."""
    code = normalize_code(raw)
    if not code:
        return None
    partner = (await db.execute(select(Partner).where(Partner.code == code))).scalar_one_or_none()
    if partner is None or partner.status != "approved":
        raise PartnerError("كود المسوق غير صحيح أو غير فعّال", 400, "partner_code_invalid",
                           "The marketer code is wrong or not active")
    if user_id is not None:
        from app.domain.entities.auth_entities import User
        phone = (await db.execute(select(User.phone_e164).where(User.id == user_id))).scalar_one_or_none()
        if phone and phone == partner.phone_e164:
            raise PartnerError("لا يمكن استخدام كود المسوق على حسابه الشخصي", 400, "partner_code_self",
                               "A marketer code cannot be used on the marketer's own account")
    return partner


async def _customer(db: AsyncSession, org_id, user_id) -> tuple[Optional[str], Optional[str]]:
    from app.domain.entities.auth_entities import Organization, User
    name = phone = None
    try:
        if user_id is not None:
            u = (await db.execute(select(User.full_name, User.phone_e164).where(User.id == user_id))).first()
            if u:
                name, phone = u[0], u[1]
        if org_id is not None:
            o = (await db.execute(select(Organization.name).where(Organization.id == org_id))).scalar_one_or_none()
            if o and (not name or name == "مستخدم FYONA"):
                name = o
    except Exception:  # noqa: BLE001 - a label never blocks a payment
        pass
    return name, mask_phone(phone)


# ── marketing operations ──

@dataclass
class Op:
    source: str
    source_ref: str
    product: str              # mobile | desktop
    plan_key: str
    period: str = "yearly"
    amount: Optional[Decimal] = None
    currency: Optional[str] = None


async def record(db: AsyncSession, partner: Partner, op: Op, *, org_id=None, user_id=None,
                 status: str = "pending_review") -> PartnerReferral:
    """Create the operation for a payment (idempotent per payment)."""
    existing = await find(db, op.source, op.source_ref)
    if existing is not None:
        # A card payment not paid yet (hidden from every marketer): the code
        # typed last, on the card screen right before confirming, is the one
        # that counts (owner 17-12c).
        if (status == "awaiting_payment" and existing.status == "awaiting_payment"
                and existing.partner_id != partner.id):
            existing.partner_id = partner.id
            existing.rate_percent = await rate_for(db, await config.load(db), partner, existing.product,
                                                   existing.plan_key)
        return existing
    cfg = await config.load(db)
    name, phone = await _customer(db, org_id, user_id)
    ref = PartnerReferral(
        ref_no=await new_ref(db, PartnerReferral.ref_no, "MK"),
        partner_id=partner.id, organization_id=org_id, user_id=user_id,
        customer_name=(name or "")[:160] or None, customer_phone=phone,
        product=op.product, plan_key=op.plan_key, period=op.period or "yearly",
        source=op.source, source_ref=str(op.source_ref)[:255],
        amount=Decimal(str(op.amount)) if op.amount is not None else None,
        currency=(op.currency or "").upper() or None,
        rate_percent=await rate_for(db, cfg, partner, op.product, op.plan_key), status=status,
    )
    try:
        async with db.begin_nested():
            db.add(ref)
    except IntegrityError:
        found = await find(db, op.source, op.source_ref)
        if found is None:
            raise
        return found
    if status == "pending_review":
        await _say_pending(db, partner, ref)
    return ref


async def find(db: AsyncSession, source: str, source_ref) -> Optional[PartnerReferral]:
    return (await db.execute(select(PartnerReferral).where(
        PartnerReferral.source == source, PartnerReferral.source_ref == str(source_ref)[:255])
        .with_for_update())).scalar_one_or_none()


def _commission(ref: PartnerReferral) -> Decimal:
    if ref.amount is None or not ref.currency:
        return Decimal(0)
    return config.money(Decimal(str(ref.amount)) * Decimal(str(ref.rate_percent or 0)) / 100, ref.currency)


async def _ledger(db: AsyncSession, *, partner_id, entry_type: str, amount: Decimal, currency: str,
                  idem_key: str, referral_id=None, payout_id=None, note: Optional[str] = None) -> bool:
    """Append one ledger row; False when this exact entry already exists."""
    if (await db.execute(select(PartnerLedger.id).where(PartnerLedger.idem_key == idem_key))).first():
        return False
    try:
        async with db.begin_nested():
            db.add(PartnerLedger(partner_id=partner_id, entry_type=entry_type, amount=amount,
                                 currency=currency, idem_key=idem_key, referral_id=referral_id,
                                 payout_id=payout_id, note=note))
    except IntegrityError:
        return False
    return True


async def approve(db: AsyncSession, ref: PartnerReferral, *, amount=None, currency=None,
                  plan_key: Optional[str] = None, actor: Optional[str] = None) -> PartnerReferral:
    """The payment is confirmed and the subscription active: credit the
    commission once. `amount`/`currency` = what was really paid."""
    # Status and ledger row change in the same transaction: an approved
    # operation already carries its commission row.
    if ref.status in ("approved", "refunded", "rejected"):
        return ref
    if amount is not None and currency:
        ref.amount, ref.currency = Decimal(str(amount)), currency.upper()
    if plan_key and plan_key in config.PRODUCTS.get(ref.product, ()):
        if plan_key != ref.plan_key:
            ref.plan_key = plan_key
            ref.rate_percent = await rate_for(db, await config.load(db), await db.get(Partner, ref.partner_id),
                                              ref.product, plan_key)
    ref.commission = _commission(ref)
    ref.status, ref.decided_at, ref.decided_by = "approved", now(), actor
    if ref.commission and ref.commission > 0:
        await _ledger(db, partner_id=ref.partner_id, entry_type="commission", amount=ref.commission,
                      currency=ref.currency, idem_key=f"commission:{ref.id}", referral_id=ref.id,
                      note=ref.ref_no)
        # The commission's currency joins the marketer's bank by itself.
        await ensure_wallet(db, ref.partner_id, ref.currency)
    partner = await db.get(Partner, ref.partner_id)
    leader = await _team_split(db, ref, partner)
    amt = _fmt(net_commission(ref), ref.currency)
    cut_ar = cut_en = ""
    if leader is not None:
        cut_ar = (f"\nعمولتك {_fmt(ref.commission, ref.currency)} — حصة رئيس فريقك "
                  f"{_fmt(ref.team_cut, ref.currency)} ({_pct(100 - ref.team_keep_percent)}%)")
        cut_en = (f"\nYour commission {_fmt(ref.commission, ref.currency)} — your team leader's share "
                  f"{_fmt(ref.team_cut, ref.currency)} ({_pct(100 - ref.team_keep_percent)}%)")
    await notify.add(
        db, partner, "referral_approved",
        ar=(f"💰 عمولة جديدة {amt}",
            f"تم اعتماد العملية {ref.ref_no} — اشتراك {_kind_ar(ref)} للعميل {ref.customer_name or ''}".strip()
            + cut_ar),
        en=(f"💰 New commission {amt}",
            f"Operation {ref.ref_no} approved — {_kind_en(ref)} subscription for {ref.customer_name or 'a customer'}"
            + cut_en),
        data={"ref_no": ref.ref_no, "referral_id": str(ref.id)})
    if leader is not None:
        share = _fmt(ref.team_cut, ref.currency)
        await notify.add(
            db, leader, "team_share",
            ar=(f"💰 عمولة من فريقك {share}",
                f"عمولة من العضو {partner.full_name} في فريقك — العملية {ref.ref_no}، اشتراك {_kind_ar(ref)}"),
            en=(f"💰 Team commission {share}",
                f"From your team member {partner.full_name} — operation {ref.ref_no}, {_kind_en(ref)} subscription"),
            data={"ref_no": ref.ref_no, "referral_id": str(ref.id), "team": "1"})
    return ref


# ── teams (owner 21-12) ──

def _pct(value) -> str:
    return format(Decimal(str(value)).normalize(), "f")


def keep_of(member: Optional[Partner], product: str) -> Decimal:
    """Percent of his own commission a team member keeps (100 = all of it)."""
    v = getattr(member, "team_keep_desktop" if product == "desktop" else "team_keep_mobile", None) if member else None
    if v is None:
        return Decimal(100)
    return min(Decimal(100), max(Decimal(0), Decimal(str(v))))


def net_commission(ref: PartnerReferral) -> Decimal:
    """What the marketer himself got from the operation (after his leader's share)."""
    gross = Decimal(str(ref.commission)) if ref.commission is not None else _commission(ref)
    return gross - Decimal(str(ref.team_cut or 0))


async def team_size(db: AsyncSession, partner_id) -> int:
    """Approved marketers who joined through this marketer's number."""
    return int((await db.execute(select(func.count()).select_from(Partner).where(
        Partner.sponsor_id == partner_id, Partner.status == "approved"))).scalar() or 0)


async def _team_split(db: AsyncSession, ref: PartnerReferral, member: Optional[Partner]) -> Optional[Partner]:
    """Move the leader's share of a just-credited commission from the member
    to his team leader. Returns the leader when something moved."""
    if member is None or not member.sponsor_id or not ref.commission or ref.commission <= 0:
        return None
    leader = await db.get(Partner, member.sponsor_id)
    if leader is None or leader.status != "approved" or leader.id == member.id:
        return None
    keep = keep_of(member, ref.product)
    cut = config.money(Decimal(str(ref.commission)) * (Decimal(100) - keep) / 100, ref.currency)
    if cut <= 0:
        return None
    if not await _ledger(db, partner_id=member.id, entry_type="team_cut", amount=-cut, currency=ref.currency,
                         idem_key=f"teamcut:{ref.id}", referral_id=ref.id, note=ref.ref_no):
        return None
    await _ledger(db, partner_id=leader.id, entry_type="team_share", amount=cut, currency=ref.currency,
                  idem_key=f"teamshare:{ref.id}", referral_id=ref.id, note=ref.ref_no)
    ref.team_leader_id, ref.team_keep_percent, ref.team_cut = leader.id, keep, cut
    await ensure_wallet(db, leader.id, ref.currency)
    return leader


async def _team_unsplit(db: AsyncSession, ref: PartnerReferral, *, refunded: bool) -> None:
    """A commission taken back: the leader's share returns the same way."""
    if not ref.team_leader_id or not ref.team_cut or ref.team_cut <= 0:
        return
    cut = Decimal(str(ref.team_cut))
    await _ledger(db, partner_id=ref.partner_id, entry_type="team_cut_back", amount=cut, currency=ref.currency,
                  idem_key=f"teamcutback:{ref.id}", referral_id=ref.id, note=ref.ref_no)
    if not await _ledger(db, partner_id=ref.team_leader_id, entry_type="team_share_back", amount=-cut,
                         currency=ref.currency, idem_key=f"teamshareback:{ref.id}", referral_id=ref.id,
                         note=ref.ref_no):
        return
    member = await db.get(Partner, ref.partner_id)
    name = member.full_name if member else ""
    what_ar = "استرد العميل مبلغ الاشتراك" if refunded else "رفضت الإدارة العملية"
    what_en = "the customer was refunded" if refunded else "the operation was refused"
    await notify.add(db, ref.team_leader_id, "team_share_back",
                     ar=(f"↩️ خُصمت عمولة الفريق للعملية {ref.ref_no}",
                         f"{what_ar} للعضو {name}، وخُصمت حصتك {_fmt(cut, ref.currency)} من رصيدك."),
                     en=(f"↩️ Team commission of {ref.ref_no} taken back",
                         f"For your member {name}, {what_en}; your share {_fmt(cut, ref.currency)} was taken back."),
                     data={"ref_no": ref.ref_no, "referral_id": str(ref.id), "team": "1"})


async def reject(db: AsyncSession, ref: PartnerReferral, *, reason: Optional[str] = None,
                 actor: Optional[str] = None, refunded: bool = False) -> PartnerReferral:
    """Refused (or refunded) operation: any credited commission is reversed."""
    target = "refunded" if refunded else "rejected"
    if ref.status == target:
        return ref
    if ref.status in ("rejected", "refunded"):
        return ref
    was_paid = ref.status == "approved"
    if was_paid and ref.commission and ref.commission > 0:
        await _ledger(db, partner_id=ref.partner_id, entry_type="reversal", amount=-ref.commission,
                      currency=ref.currency, idem_key=f"reversal:{ref.id}", referral_id=ref.id,
                      note=("refund " if refunded else "rejected ") + ref.ref_no)
        await _team_unsplit(db, ref, refunded=refunded)
    hidden = ref.status == "awaiting_payment"
    ref.status, ref.decided_at, ref.decided_by = target, now(), actor
    if reason:
        ref.reject_reason = reason.strip()[:1000]
    if hidden and not was_paid:
        return ref  # the marketer never saw an unpaid card attempt
    partner = await db.get(Partner, ref.partner_id)
    why_ar = f"\nالسبب: {ref.reject_reason}" if ref.reject_reason else ""
    why_en = f"\nReason: {ref.reject_reason}" if ref.reject_reason else ""
    if refunded:
        await notify.add(db, partner, "referral_refunded",
                         ar=(f"↩️ تم استرداد مبلغ العملية {ref.ref_no}",
                             f"استرد العميل مبلغ الاشتراك، وخُصمت العمولة {_fmt(net_commission(ref), ref.currency)} من رصيدك.{why_ar}"),
                         en=(f"↩️ Operation {ref.ref_no} refunded",
                             f"The customer was refunded; the commission {_fmt(net_commission(ref), ref.currency)} was taken back.{why_en}"),
                         data={"ref_no": ref.ref_no, "referral_id": str(ref.id)})
    else:
        await notify.add(db, partner, "referral_rejected",
                         ar=(f"تم رفض العملية {ref.ref_no}",
                             f"اشتراك {_kind_ar(ref)} للعميل {ref.customer_name or ''}{why_ar}"),
                         en=(f"Operation {ref.ref_no} rejected",
                             f"{_kind_en(ref)} subscription for {ref.customer_name or 'a customer'}{why_en}"),
                         data={"ref_no": ref.ref_no, "referral_id": str(ref.id)})
    return ref


async def _say_pending(db: AsyncSession, partner: Partner, ref: PartnerReferral) -> None:
    await notify.add(db, partner, "referral_pending",
                     ar=("لديك طلب جديد قيد المراجعة",
                         f"العميل: {ref.customer_name or '—'}{' — ' + ref.customer_phone if ref.customer_phone else ''}\n"
                         f"اشتراك {_kind_ar(ref)}{' — ' + _amount(ref) if ref.amount else ''} — رقم العملية {ref.ref_no}\n"
                         "تُضاف عمولتك فور اعتماد الإدارة."),
                     en=("You have a new request under review",
                         f"Customer: {ref.customer_name or '—'}{' — ' + ref.customer_phone if ref.customer_phone else ''}\n"
                         f"{_kind_en(ref)} subscription{' — ' + _amount(ref) if ref.amount else ''} — operation {ref.ref_no}\n"
                         "Your commission is added once the administration approves."),
                     data={"ref_no": ref.ref_no, "referral_id": str(ref.id)})


def _amount(ref: PartnerReferral) -> str:
    return f"{format(Decimal(str(ref.amount)).normalize(), 'f')} {ref.currency or ''}".strip()


def _kind_ar(ref: PartnerReferral) -> str:
    base = "كمبيوتر" if ref.product == "desktop" else f"جوال ({plan_label(ref.plan_key)})"
    return base


def _kind_en(ref: PartnerReferral) -> str:
    return "Computer" if ref.product == "desktop" else f"Mobile ({plan_label(ref.plan_key, 'en')})"


def _fmt(value, currency) -> str:
    if value is None:
        return ""
    d = config.decimals(currency)
    return f"{Decimal(str(value)):,.{d}f} {currency or ''}".strip()


# ── currencies of the marketer's bank ──

CURRENCY_RE = __import__("re").compile(r"^[A-Z]{3}(_(OLD|NEW))?$")


def clean_currency(raw: Optional[str]) -> str:
    c = (raw or "").strip().upper()
    if not CURRENCY_RE.match(c):
        raise PartnerError("عملة غير صالحة", 400, "bad_currency", "Invalid currency")
    return c


async def ensure_wallet(db: AsyncSession, partner_id, currency: Optional[str]) -> None:
    c = (currency or "").upper()
    if not c:
        return
    if (await db.execute(select(PartnerWallet.id).where(
            PartnerWallet.partner_id == partner_id, PartnerWallet.currency == c))).first():
        return
    try:
        async with db.begin_nested():
            db.add(PartnerWallet(partner_id=partner_id, currency=c))
    except IntegrityError:
        pass


async def wallet_currencies(db: AsyncSession, partner_id) -> list[str]:
    return [r[0] for r in (await db.execute(select(PartnerWallet.currency).where(
        PartnerWallet.partner_id == partner_id).order_by(PartnerWallet.created_at))).all()]


def rate_of(cfg: dict, partner: Optional[Partner], product: str, plan_key: str, team: int = 0) -> Decimal:
    """Commission percent for this marketer: his own phone / computer rate
    when the administration set one, else the programme's rate — raised to
    his team level's rate when his team (`team` approved members) reached one."""
    own = getattr(partner, "rate_desktop" if product == "desktop" else "rate_mobile", None) if partner else None
    if own is not None and Decimal(0) <= Decimal(str(own)) <= Decimal(100):
        base = Decimal(str(own))
    else:
        base = config.rate_for(cfg, product, plan_key)
    tier = config.tier_for(cfg, team) if team else None
    if tier is not None:
        base = max(base, Decimal(str(tier["rate_desktop" if product == "desktop" else "rate_mobile"])))
    return base


async def rate_for(db: AsyncSession, cfg: dict, partner: Optional[Partner], product: str, plan_key: str) -> Decimal:
    """`rate_of` with the marketer's team counted now."""
    team = await team_size(db, partner.id) if partner is not None and cfg.get("team_tiers") else 0
    return rate_of(cfg, partner, product, plan_key, team)


def effective_min_usd(cfg: dict, partner: Optional[Partner]) -> Decimal:
    """This marketer's payout limit in USD (his own, else the default)."""
    own = getattr(partner, "min_payout_usd", None) if partner is not None else None
    return config.money(own if own is not None and Decimal(str(own)) > 0 else cfg["min_payout_usd"], "USD")


# ── balances ──

async def balances(db: AsyncSession, partner_id) -> dict:
    """Per-currency balances (kept in their own currency) + USD equivalents."""
    cur: dict[str, dict] = {}

    def slot(c: str) -> dict:
        return cur.setdefault(c, {"currency": c, "available": Decimal(0), "pending": Decimal(0),
                                  "held": Decimal(0), "earned": Decimal(0), "paid": Decimal(0)})

    rows = (await db.execute(select(PartnerLedger.currency, PartnerLedger.entry_type,
                                    func.sum(PartnerLedger.amount))
                             .where(PartnerLedger.partner_id == partner_id)
                             .group_by(PartnerLedger.currency, PartnerLedger.entry_type))).all()
    for c, kind, total in rows:
        s = slot(c)
        total = Decimal(str(total or 0))
        s["available"] += total
        if kind in EARNED_KINDS:
            s["earned"] += total
    pend = (await db.execute(select(PartnerReferral).where(
        PartnerReferral.partner_id == partner_id, PartnerReferral.status == "pending_review"))).scalars().all()
    partner = await db.get(Partner, partner_id)
    led = await db.get(Partner, partner.sponsor_id) if pend and partner is not None and partner.sponsor_id else None
    in_team = led is not None and led.status == "approved"
    for r in pend:
        if r.currency:
            # What he will really receive: his leader's share is not his.
            keep = keep_of(partner, r.product) if in_team else Decimal(100)
            slot(r.currency)["pending"] += _commission(r) * keep / 100
    for p in (await db.execute(select(PartnerPayout).where(
            PartnerPayout.partner_id == partner_id,
            PartnerPayout.status.in_(OPEN_PAYOUT + ("paid",))))).scalars().all():
        for line in json.loads(p.lines or "[]"):
            key = "paid" if p.status == "paid" else "held"
            slot(line["currency"])[key] += Decimal(str(line["amount"]))
    for c in await wallet_currencies(db, partner_id):
        slot(c)
    usd = {k: Decimal(0) for k in ("available", "pending", "held", "earned", "paid")}
    missing: list[str] = []
    out = []
    order = await wallet_currencies(db, partner_id)
    for c in sorted(cur, key=lambda x: (x not in order, order.index(x) if x in order else 0, x != "USD", x)):
        s = cur[c]
        rate = await usd_rate(c)
        entry = {k: (str(config.money(v, c)) if k != "currency" else v) for k, v in s.items()}
        entry["usd_rate"] = str(rate) if rate is not None else None
        if rate is None:
            missing.append(c)
        else:
            for k in usd:
                usd[k] += s[k] * rate
        out.append(entry)
    cfg = await config.load(db)
    min_usd = effective_min_usd(cfg, partner)
    available_usd = config.money(usd["available"], "USD")
    # Every currency exchanged into the ONE currency the marketer chose
    # (like the users app's net profit), at the administration's rates.
    shown = (getattr(partner, "display_currency", None) or "USD").upper()
    shown_rate = await usd_rate(shown)
    if not shown_rate:
        shown, shown_rate = "USD", Decimal(1)
    display = {k: str(config.money(v / shown_rate, shown)) for k, v in usd.items()}
    display["currency"] = shown
    return {
        "currencies": out,
        "usd": {k: str(config.money(v, "USD")) for k, v in usd.items()},
        "display": display,
        "rates_missing": missing,
        "min_payout_usd": str(min_usd),
        "can_request_payout": available_usd >= min_usd and available_usd > 0,
    }


# ── payouts ──

async def lock_partner(db: AsyncSession, partner_id) -> Partner:
    p = (await db.execute(select(Partner).where(Partner.id == partner_id).with_for_update())).scalar_one_or_none()
    if p is None:
        raise PartnerError("المسوق غير موجود", 404, "partner_not_found", "Marketer not found")
    return p


async def request_payout(db: AsyncSession, partner_id, *, amount_usd, account_id, idem_key: str) -> PartnerPayout:
    partner = await lock_partner(db, partner_id)
    if partner.status != "approved":
        raise PartnerError("حسابك غير مفعّل لطلب الصرف", 403, "partner_inactive", "Your account cannot request payouts")
    idem_key = (idem_key or "").strip()[:80]
    if not idem_key:
        raise PartnerError("طلب غير صالح", 400, "bad_request", "Invalid request")
    same = (await db.execute(select(PartnerPayout).where(PartnerPayout.partner_id == partner.id,
                                                         PartnerPayout.idem_key == idem_key))).scalar_one_or_none()
    if same is not None:
        return same
    try:
        want = config.money(Decimal(str(amount_usd)), "USD")
    except Exception:  # noqa: BLE001
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    cfg = await config.load(db)
    min_usd = effective_min_usd(cfg, partner)
    if want <= 0:
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    if want < min_usd:
        raise PartnerError(f"الحد الأدنى لطلب الصرف {min_usd} دولار", 400, "payout_below_minimum",
                           f"The minimum payout is {min_usd} USD")
    # One bank per marketer: no account given = his own bank account.
    if account_id:
        try:
            acc_uuid = UUID(str(account_id))
        except (ValueError, TypeError):
            raise PartnerError("اختر حساب الاستلام", 400, "payout_account_missing", "Choose a receiving account")
        acc = (await db.execute(select(PartnerAccount).where(
            PartnerAccount.id == acc_uuid, PartnerAccount.partner_id == partner.id,
            PartnerAccount.deleted.is_(False)))).scalar_one_or_none()
    else:
        acc = await bank_account(db, partner)
    if acc is None:
        raise PartnerError("اختر حساب الاستلام", 400, "payout_account_missing", "Choose a receiving account")
    m = ({"id": BANK_TEXT, "ar": acc.provider_name, "en": acc.provider_name}
         if acc.method == BANK_TEXT else config.method(cfg, acc.method))
    if m is None or not m.get("enabled", True):
        raise PartnerError("وسيلة الاستلام هذه غير متاحة حالياً، اختر حساباً آخر", 400, "payout_method_closed",
                           "This receiving method is not available now; choose another account")

    # Available per currency (ledger) → allocate USD first, then the largest.
    avail = {c: Decimal(str(t or 0)) for c, t in (await db.execute(
        select(PartnerLedger.currency, func.sum(PartnerLedger.amount))
        .where(PartnerLedger.partner_id == partner.id).group_by(PartnerLedger.currency))).all()}
    pots = []
    for c, a in avail.items():
        if a <= 0:
            continue
        r = await usd_rate(c)
        if r is None:
            continue
        pots.append((c, a, r, a * r))
    pots.sort(key=lambda x: (x[0] != "USD", -x[3]))
    # A debt (a currency below zero after a deduction) is covered first:
    # its value is not withdrawable from the other currencies.
    debt_usd = Decimal(0)
    for c, a in avail.items():
        if a < 0:
            r = await usd_rate(c)
            debt_usd += -a * (r if r is not None else Decimal(1))
    total_usd = config.money(sum((p[3] for p in pots), Decimal(0)) - debt_usd, "USD")
    if debt_usd > 0 and want > total_usd:
        raise PartnerError(f"عليك مديونية للإدارة — المتاح للسحب {max(total_usd, Decimal(0))} دولار فقط", 400,
                           "payout_over_balance", f"You owe the administration — only {max(total_usd, Decimal(0))} USD can be withdrawn")
    if want > total_usd:
        raise PartnerError(f"الرصيد المتاح {total_usd} دولار فقط", 400, "payout_over_balance",
                           f"Only {total_usd} USD is available")
    remaining = want
    lines = []
    for c, a, r, a_usd in pots:
        if remaining <= 0:
            break
        if a_usd <= remaining + Decimal("0.005"):
            take, take_usd = a, a_usd
        else:
            take = config.money(remaining / r, c)
            if take > a:
                take = a
            take_usd = take * r
        if take <= 0:
            continue
        lines.append({"currency": c, "amount": str(take), "usd_rate": str(r),
                      "usd": str(config.money(take_usd, "USD"))})
        remaining -= take_usd
    if remaining > Decimal("0.01"):
        raise PartnerError("تعذر حجز المبلغ بأسعار الصرف الحالية، حاول بمبلغ أقل", 400, "payout_allocation",
                           "The amount cannot be held at the current exchange rates; try a smaller amount")

    payout = PartnerPayout(
        ref_no=await new_ref(db, PartnerPayout.ref_no, "PO"), partner_id=partner.id,
        amount_usd=want, lines=json.dumps(lines), idem_key=idem_key,
        account=json.dumps({"method": acc.method, "method_ar": m.get("ar"), "method_en": m.get("en"),
                            "provider_name": acc.provider_name, "holder_name": acc.holder_name,
                            "account_no": acc.account_no}, ensure_ascii=False),
        status="requested")
    db.add(payout)
    await db.flush()
    for line in lines:
        await _ledger(db, partner_id=partner.id, entry_type="payout_hold",
                      amount=-Decimal(line["amount"]), currency=line["currency"],
                      idem_key=f"hold:{payout.id}:{line['currency']}", payout_id=payout.id,
                      note=payout.ref_no)
    await notify.add(db, partner, "payout_requested",
                     ar=(f"تم استلام طلب الصرف {payout.ref_no}",
                         f"حجزنا {want} دولار من رصيدك حتى تراجع الإدارة الطلب."),
                     en=(f"Payout request {payout.ref_no} received",
                         f"{want} USD is held from your balance until the administration reviews it."),
                     data={"payout_id": str(payout.id), "ref_no": payout.ref_no}, push=False)
    return payout


async def _payout_locked(db: AsyncSession, payout_id) -> PartnerPayout:
    try:
        pid = UUID(str(payout_id))
    except (ValueError, TypeError):
        raise PartnerError("الطلب غير موجود", 404, "not_found", "Request not found")
    p = (await db.execute(select(PartnerPayout).where(PartnerPayout.id == pid).with_for_update())).scalar_one_or_none()
    if p is None:
        raise PartnerError("الطلب غير موجود", 404, "not_found", "Request not found")
    await lock_partner(db, p.partner_id)
    return p


async def approve_payout(db: AsyncSession, payout_id, *, actor: Optional[str] = None) -> PartnerPayout:
    p = await _payout_locked(db, payout_id)
    if p.status == "approved":
        return p
    if p.status != "requested":
        raise PartnerError("لا يمكن قبول هذا الطلب في حالته الحالية", 409, "bad_state", "This request cannot be approved now")
    p.status, p.decided_at, p.decided_by = "approved", now(), actor
    await notify.add(db, p.partner_id, "payout_approved",
                     ar=(f"✅ تمت الموافقة على طلب الصرف {p.ref_no}",
                         f"سيتم تحويل {p.amount_usd} دولار إلى حسابك، وسيصلك سند التحويل فور التنفيذ."),
                     en=(f"✅ Payout {p.ref_no} approved",
                         f"{p.amount_usd} USD will be transferred; you will get the receipt once it is sent."),
                     data={"payout_id": str(p.id), "ref_no": p.ref_no})
    return p


async def reject_payout(db: AsyncSession, payout_id, *, reason: Optional[str] = None,
                        actor: Optional[str] = None) -> PartnerPayout:
    p = await _payout_locked(db, payout_id)
    if p.status == "rejected":
        return p
    if p.status not in OPEN_PAYOUT:
        raise PartnerError("لا يمكن رفض طلب تم تحويله", 409, "bad_state", "A transferred payout cannot be rejected")
    for line in json.loads(p.lines or "[]"):
        await _ledger(db, partner_id=p.partner_id, entry_type="payout_release",
                      amount=Decimal(line["amount"]), currency=line["currency"],
                      idem_key=f"release:{p.id}:{line['currency']}", payout_id=p.id, note=p.ref_no)
    p.status, p.decided_at, p.decided_by = "rejected", now(), actor
    if reason:
        p.reject_reason = reason.strip()[:1000]
    why_ar = f"\nالسبب: {p.reject_reason}" if p.reject_reason else ""
    why_en = f"\nReason: {p.reject_reason}" if p.reject_reason else ""
    await notify.add(db, p.partner_id, "payout_rejected",
                     ar=(f"تم رفض طلب الصرف {p.ref_no}", f"أُعيد المبلغ المحجوز {p.amount_usd} دولار إلى رصيدك.{why_ar}"),
                     en=(f"Payout {p.ref_no} rejected", f"The held {p.amount_usd} USD is back in your balance.{why_en}"),
                     data={"payout_id": str(p.id), "ref_no": p.ref_no})
    return p


async def mark_paid(db: AsyncSession, payout_id, *, receipt_path: str, note: Optional[str] = None,
                    actor: Optional[str] = None) -> PartnerPayout:
    p = await _payout_locked(db, payout_id)
    if p.status == "paid":
        return p
    if p.status not in OPEN_PAYOUT:
        raise PartnerError("لا يمكن تنفيذ طلب مرفوض", 409, "bad_state", "A rejected payout cannot be paid")
    p.status, p.paid_at, p.receipt_path = "paid", now(), receipt_path
    p.decided_at = p.decided_at or p.paid_at
    p.decided_by = actor or p.decided_by
    if note:
        p.admin_note = note.strip()[:1000]
    await notify.add(db, p.partner_id, "payout_paid",
                     ar=(f"💰 تم تحويل مستحقاتك {p.amount_usd} دولار",
                         f"نُفّذ طلب الصرف {p.ref_no}. سند التحويل مرفق في تفاصيل الطلب."),
                     en=(f"💰 {p.amount_usd} USD sent to you",
                         f"Payout {p.ref_no} is done. The transfer receipt is in the request details."),
                     data={"payout_id": str(p.id), "ref_no": p.ref_no})
    return p


# ── views ──

def referral_view(r: PartnerReferral, *, admin: bool = False, viewer=None) -> dict:
    """`viewer` = the marketer reading it: his own operation shows what he
    received (after his leader's share); a team member's operation shows the
    leader's share as the commission (`kind` = team)."""
    gross = r.commission if r.commission is not None else _commission(r)
    cut = Decimal(str(r.team_cut or 0))
    team_row = viewer is not None and r.partner_id != viewer and r.team_leader_id == viewer
    shown = gross if admin else (cut if team_row else Decimal(str(gross)) - cut)
    out = {
        "kind": "team" if team_row else "own",
        "gross_commission": str(config.money(gross, r.currency)),
        "team_cut": str(config.money(cut, r.currency)) if cut > 0 else None,
        "team_percent": _pct(Decimal(100) - Decimal(str(r.team_keep_percent))) if cut > 0 and r.team_keep_percent is not None else None,
        "id": str(r.id), "ref_no": r.ref_no, "status": r.status, "product": r.product,
        "plan": r.plan_key, "period": r.period, "source": r.source,
        "amount": str(config.money(r.amount, r.currency)) if r.amount is not None else None,
        "currency": r.currency,
        "rate_percent": format(r.rate_percent.normalize(), "f") if r.rate_percent is not None else None,
        "commission": str(config.money(shown, r.currency)),
        "customer_name": r.customer_name, "customer_phone": r.customer_phone,
        "reject_reason": r.reject_reason,
        "created_at": r.created_at.isoformat() if r.created_at else None,
        "decided_at": r.decided_at.isoformat() if r.decided_at else None,
    }
    if admin:
        out.update(partner_id=str(r.partner_id), source_ref=r.source_ref,
                   team_leader_id=str(r.team_leader_id) if r.team_leader_id else None,
                   organization_id=str(r.organization_id) if r.organization_id else None,
                   decided_by=r.decided_by)
    return out


def payout_view(p: PartnerPayout, *, admin: bool = False) -> dict:
    out = {
        "id": str(p.id), "ref_no": p.ref_no, "status": p.status, "amount_usd": str(p.amount_usd),
        "lines": json.loads(p.lines or "[]"), "account": json.loads(p.account or "{}"),
        "reject_reason": p.reject_reason, "has_receipt": bool(p.receipt_path),
        "admin_note": p.admin_note,
        "created_at": p.created_at.isoformat() if p.created_at else None,
        "decided_at": p.decided_at.isoformat() if p.decided_at else None,
        "paid_at": p.paid_at.isoformat() if p.paid_at else None,
    }
    if admin:
        out.update(partner_id=str(p.partner_id), decided_by=p.decided_by)
    return out


BANK_TEXT = "bank"   # payout_method of a bank typed by the administration (owner 17-12)


def bank_label(p: Partner, cfg: Optional[dict] = None, locale: str = "ar") -> Optional[str]:
    """The marketer's bank as people read it: the name the administration
    typed, else the label of an older fixed choice (Jaib / Al-Kuraimi)."""
    if p.bank_name:
        return p.bank_name
    if not p.payout_method:
        return None
    m = config.method(cfg or {"payout_methods": config.DEFAULTS["payout_methods"]}, p.payout_method) or {}
    return m.get("en" if locale.startswith("en") else "ar") or p.payout_method


async def bank_account(db: AsyncSession, partner: Partner) -> Optional[PartnerAccount]:
    """The marketer's one receiving account (kept in step with his bank)."""
    if not partner.payout_method:
        return (await db.execute(select(PartnerAccount).where(
            PartnerAccount.partner_id == partner.id, PartnerAccount.deleted.is_(False))
            .order_by(PartnerAccount.is_default.desc(), PartnerAccount.created_at.desc()).limit(1))).scalar_one_or_none()
    cfg = await config.load(db)
    name = bank_label(partner, cfg) or partner.payout_method
    acct = partner.payout_account_no or ""
    rows = (await db.execute(select(PartnerAccount).where(
        PartnerAccount.partner_id == partner.id, PartnerAccount.deleted.is_(False)))).scalars().all()
    keep = None
    for a in rows:
        if (keep is None and a.method == partner.payout_method and a.account_no == acct
                and a.provider_name == name and a.holder_name == (partner.payout_holder or partner.full_name)):
            keep = a
        else:
            a.deleted, a.is_default = True, False
    if keep is None:
        keep = PartnerAccount(partner_id=partner.id, method=partner.payout_method, provider_name=name,
                              holder_name=partner.payout_holder or partner.full_name,
                              account_no=acct, is_default=True)
        db.add(keep)
        await db.flush()
    keep.is_default = True
    return keep


async def give_gift(db: AsyncSession, partner: Partner, *, amount, currency: str, message: Optional[str],
                    idem_key: str, actor: Optional[str] = None) -> PartnerLedger:
    """A reward from the administration: added to his balance in one of his
    bank's currencies, with a note of thanks (owner 17-12)."""
    c = clean_currency(currency)
    if c not in await wallet_currencies(db, partner.id):
        raise PartnerError("هذه العملة غير موجودة في بنك المسوق", 400, "currency_not_in_bank",
                           "This currency is not in the marketer's bank")
    try:
        value = config.money(Decimal(str(amount)), c)
    except Exception:  # noqa: BLE001
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    if value <= 0:
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    key = f"gift:{partner.id}:{(idem_key or '').strip()[:80]}"
    old = (await db.execute(select(PartnerLedger).where(PartnerLedger.idem_key == key))).scalar_one_or_none()
    if old is not None:
        return old
    note = " ".join((message or "").split())[:500] or None
    await _ledger(db, partner_id=partner.id, entry_type="gift", amount=value, currency=c,
                  idem_key=key, note=note)
    row = (await db.execute(select(PartnerLedger).where(PartnerLedger.idem_key == key))).scalar_one()
    amt = _fmt(value, c)
    await notify.add(db, partner, "gift",
                     ar=(f"🎁 مكافأة من إدارة FYONA {amt}", note or "شكراً لجهودك المميزة معنا."),
                     en=(f"🎁 A reward from FYONA {amt}", note or "Thank you for your great work with us."),
                     data={"amount": str(value), "currency": c, "message": note or "",
                           "gift_id": str(row.id), "by": actor or ""})
    return row


async def deduct(db: AsyncSession, partner: Partner, *, amount, currency: str, reason: Optional[str],
                 idem_key: str, actor: Optional[str] = None) -> PartnerLedger:
    """The administration takes an amount from the marketer's balance (owner
    21-12). More than he has = the currency goes below zero: a debt that the
    next money entering this currency covers first (the ledger is one sum)."""
    c = clean_currency(currency)
    if c not in await wallet_currencies(db, partner.id):
        raise PartnerError("هذه العملة غير موجودة في بنك المسوق", 400, "currency_not_in_bank",
                           "This currency is not in the marketer's bank")
    try:
        value = config.money(Decimal(str(amount)), c)
    except Exception:  # noqa: BLE001
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    if value <= 0:
        raise PartnerError("المبلغ غير صالح", 400, "bad_amount", "Invalid amount")
    key = f"deduct:{partner.id}:{(idem_key or '').strip()[:80]}"
    old = (await db.execute(select(PartnerLedger).where(PartnerLedger.idem_key == key))).scalar_one_or_none()
    if old is not None:
        return old
    note = " ".join((reason or "").split())[:500] or None
    await _ledger(db, partner_id=partner.id, entry_type="deduction", amount=-value, currency=c,
                  idem_key=key, note=note)
    row = (await db.execute(select(PartnerLedger).where(PartnerLedger.idem_key == key))).scalar_one()
    left = Decimal(str((await db.execute(select(func.sum(PartnerLedger.amount)).where(
        PartnerLedger.partner_id == partner.id, PartnerLedger.currency == c))).scalar() or 0))
    amt = _fmt(value, c)
    debt_ar = f" رصيدك في هذه العملة الآن مديونية {_fmt(-left, c)} تُسدَّد من أول مبلغ يدخل." if left < 0 else ""
    debt_en = f" This currency is now a debt of {_fmt(-left, c)}, covered by the next money that comes in." if left < 0 else ""
    await notify.add(db, partner, "deduction",
                     ar=(f"خصم من رصيدك {amt}", (note or "خصمت الإدارة هذا المبلغ من رصيدك.") + debt_ar),
                     en=(f"{amt} was deducted from your balance", (note or "The administration deducted this amount.") + debt_en),
                     data={"amount": str(value), "currency": c, "reason": note or "", "deduction_id": str(row.id),
                           "by": actor or ""})
    return row


# ── the agreement's end date: reminders (owner 17-12) ──

CONTRACT_STAGES = ((30, "30"), (23, "23"), (7, "7"))


def contract_stage(days_left: int) -> Optional[str]:
    """The latest reminder due: a month before, a week later, a week before."""
    due = None
    for days, key in CONTRACT_STAGES:
        if days_left <= days:
            due = key
    return due


async def contract_tick(db: AsyncSession, today: Optional[date] = None) -> list[tuple[Partner, str, int]]:
    """Mark the reminders that became due; the marketer hears the last one.
    Returns (partner, stage, days_left) for every reminder marked now."""
    today = today or now().date()
    rows = (await db.execute(select(Partner).where(
        Partner.status == "approved", Partner.agreement_expires_on.isnot(None),
        Partner.agreement_expires_on <= today + timedelta(days=30)))).scalars().all()
    fired = []
    for p in rows:
        left = (p.agreement_expires_on - today).days
        stage = contract_stage(left)
        if stage is None:
            continue
        sent = json.loads(p.contract_alerts or "{}")
        if stage in sent:
            continue
        stamp = now().isoformat()
        for _days, key in CONTRACT_STAGES:   # an earlier, skipped reminder is not sent late
            sent.setdefault(key, stamp)
            if key == stage:
                break
        p.contract_alerts = json.dumps(sent)
        fired.append((p, stage, left))
        if stage == "7":
            end = p.agreement_expires_on.isoformat()
            await notify.add(db, p, "contract_expiring",
                             ar=("اتفاقيتك مع FYONA قاربت على الانتهاء",
                                 f"تنتهي اتفاقيتك التسويقية مع شركة FYONA بتاريخ {end}. "
                                 "يرجى زيارة الشركة لتجديدها."),
                             en=("Your FYONA agreement ends soon",
                                 f"Your marketing agreement with FYONA ends on {end}. "
                                 "Please visit the company to renew it."),
                             data={"expires_on": end})
    return fired


async def delete_partner(db: AsyncSession, p: Partner, *, actor: Optional[str] = None) -> None:
    """«حذف المسوق نهائياً» (owner 22-12). He leaves every list and cannot
    sign in; his phone is freed, so coming back means signing up from the
    start with a new agreement. The money records stay (hidden) under the
    old row. Refused while a payout request of his is still open."""
    from app.domain.entities.partner_entities import (PartnerArea, PartnerDevice, PartnerDocument, PartnerLead,
                                                      PartnerLocationRequest)
    if p.status == "deleted":
        return
    open_payouts = (await db.execute(select(func.count()).where(
        PartnerPayout.partner_id == p.id, PartnerPayout.status.in_(OPEN_PAYOUT)))).scalar() or 0
    if open_payouts:
        raise PartnerError("لهذا المسوق طلب صرف مفتوح — أنهِه (تحويل أو رفض) ثم احذف المسوق", 409,
                           "partner_open_payout", "This marketer has an open payout request — finish it first")
    stamp = now()
    # The merchants he was still handling go back to the administration.
    for lead in (await db.execute(select(PartnerLead).where(
            PartnerLead.partner_id == p.id, PartnerLead.status.in_(("new", "in_progress"))))).scalars().all():
        lead.status, lead.fail_reason = "returned", "حُذف حساب المسوق"
        lead.decided_at, lead.note_seen_at = stamp, None
    # His team is released, and he leaves the team he was in.
    await db.execute(sql_update(Partner).where(Partner.sponsor_id == p.id)
                     .values(sponsor_id=None, team_keep_mobile=None, team_keep_desktop=None, team_joined_at=None))
    for model in (PartnerDevice, PartnerArea, PartnerLocationRequest, PartnerDocument):
        await db.execute(sql_delete(model).where(model.partner_id == p.id))
    p.deleted_phone, p.deleted_at, p.deleted_by = p.phone_e164, stamp, actor
    p.phone_e164 = "!" + uuid.uuid4().hex[:19]          # frees the number (the column is unique)
    p.status, p.decided_at, p.decided_by = "deleted", stamp, actor
    p.sponsor_id = p.team_joined_at = None
    p.geo_country = p.geo_region = p.geo_region_ar = p.geo_region_en = None
    p.token_version = int(p.token_version or 1) + 1
    await db.flush()


async def mark_submitted(db: AsyncSession, p: Partner) -> bool:
    """The sign-up is complete (his place + his identity document + the
    agreement's two pages): from now it waits at the administration. True
    the first time only."""
    from app.domain.entities.partner_entities import PartnerDocument
    if p.submitted_at is not None or p.status != "pending" or not p.geo_country:
        return False
    await db.flush()
    pages = (await db.execute(select(func.count()).where(
        PartnerDocument.partner_id == p.id, PartnerDocument.slot.in_((1, 2, 3))))).scalar() or 0
    if int(pages) < 3:
        return False
    p.submitted_at = now()
    return True


def partner_view(p: Partner) -> dict:
    return {
        # Still filling the sign-up (no place or no agreement yet).
        "incomplete": p.status == "pending" and p.submitted_at is None,
        "submitted_at": p.submitted_at.isoformat() if p.submitted_at else None,
        "id": str(p.id), "full_name": p.full_name, "phone": p.phone_e164, "status": p.status,
        "code": p.code, "reject_reason": p.reject_reason, "suspend_reason": p.suspend_reason,
        "locale": p.locale,
        "bank": {"method": p.payout_method, "name": bank_label(p), "account_no": p.payout_account_no,
                 "holder_name": p.payout_holder or p.full_name} if p.payout_method else None,
        "display_currency": p.display_currency or "USD",
        "min_payout_usd": str(p.min_payout_usd) if p.min_payout_usd is not None else None,
        "rate_mobile": format(p.rate_mobile.normalize(), "f") if p.rate_mobile is not None else None,
        "rate_desktop": format(p.rate_desktop.normalize(), "f") if p.rate_desktop is not None else None,
        "agreement_expires_on": p.agreement_expires_on.isoformat() if p.agreement_expires_on else None,
        "sponsor_id": str(p.sponsor_id) if p.sponsor_id else None,
        "geo_country": p.geo_country, "geo_region": p.geo_region,
        "geo_region_ar": p.geo_region_ar, "geo_region_en": p.geo_region_en,
        "id_type": p.id_type, "id_number": p.id_number,
        "team_keep_mobile": _pct(keep_of(p, "mobile")), "team_keep_desktop": _pct(keep_of(p, "desktop")),
        "created_at": p.created_at.isoformat() if p.created_at else None,
        "approved_at": p.approved_at.isoformat() if p.approved_at else None,
    }
