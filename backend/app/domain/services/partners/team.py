"""Marketers' teams (owner 21-12-2026).

* A new marketer may type the number (or code) of the marketer who brought
  him while his sign-up waits; once the administration approves him he is a
  member of that marketer's team. Every marketer can have a team of his own.
* The administration opens team levels (`config.team_tiers`): a leader whose
  team reaches a level's member count earns that level's rates on his own
  operations.
* The leader alone decides how much of each commission a member keeps
  (default: all of it), one percent for phone and one for computer; the rest
  moves to the leader with every approved operation (`core._team_split`).
"""
from __future__ import annotations

from decimal import Decimal
from typing import Optional
from uuid import UUID

from sqlalchemy import func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import Partner, PartnerLedger, PartnerReferral

from . import config, core, notify

PartnerError = core.PartnerError


def _f(v) -> str:
    return core._pct(v)


def tier_view(t: Optional[dict]) -> Optional[dict]:
    if t is None:
        return None
    return {"members": int(t["members"]), "rate_mobile": _f(t["rate_mobile"]), "rate_desktop": _f(t["rate_desktop"])}


def brief(p: Optional[Partner]) -> Optional[dict]:
    if p is None:
        return None
    return {"id": str(p.id), "full_name": p.full_name, "code": p.code, "phone": p.phone_e164, "status": p.status}


async def find_leader(db: AsyncSession, raw: Optional[str]) -> Partner:
    """The approved marketer behind a typed marketing code or phone number."""
    text = (raw or "").strip()
    code = core.normalize_code(text)
    digits = "".join(ch for ch in text if ch.isdigit())
    found: list[Partner] = []
    if code and not code.isdigit():
        found = list((await db.execute(select(Partner).where(Partner.code == code))).scalars().all())
    if not found and len(digits) >= 7:
        found = list((await db.execute(select(Partner).where(Partner.phone_e164 == "+" + digits))).scalars().all())
        if not found:
            found = list((await db.execute(select(Partner).where(
                Partner.phone_e164.like(f"%{digits.lstrip('0')[-9:]}")).limit(3))).scalars().all())
    found = [p for p in found if p.status == "approved"]
    if len(found) != 1:
        raise PartnerError("رقم المسوق غير صحيح أو غير معتمد", 404, "sponsor_not_found",
                           "This marketer number is wrong or not approved")
    return found[0]


async def _would_loop(db: AsyncSession, member_id, leader: Partner) -> bool:
    """True when `leader` is already somewhere under `member_id`."""
    seen = set()
    cur: Optional[Partner] = leader
    while cur is not None and cur.id not in seen:
        if cur.id == member_id:
            return True
        seen.add(cur.id)
        cur = await db.get(Partner, cur.sponsor_id) if cur.sponsor_id else None
    return False


async def set_sponsor(db: AsyncSession, member: Partner, raw: Optional[str]) -> Optional[Partner]:
    """Tie `member` to the marketer whose number was typed (empty = no one)."""
    if not (raw or "").strip():
        member.sponsor_id, member.team_joined_at = None, None
        member.team_keep_mobile = member.team_keep_desktop = None
        return None
    leader = await find_leader(db, raw)
    if leader.id == member.id or await _would_loop(db, member.id, leader):
        raise PartnerError("لا يمكن أن ينضم المسوق إلى فريقه هو", 400, "sponsor_self",
                           "A marketer cannot join his own team")
    if member.sponsor_id != leader.id:
        member.sponsor_id = leader.id
        member.team_keep_mobile = member.team_keep_desktop = None
        member.team_joined_at = core.now() if member.status == "approved" else None
    return leader


async def joined(db: AsyncSession, member: Partner) -> None:
    """`member` has just become an approved member of his leader's team:
    tell the leader, and tell him again when the team reached a new level."""
    if not member.sponsor_id:
        return
    leader = await db.get(Partner, member.sponsor_id)
    if leader is None:
        return
    member.team_joined_at = member.team_joined_at or core.now()
    await db.flush()
    if leader.status != "approved":
        return
    size = await core.team_size(db, leader.id)
    await notify.add(db, leader, "team_joined",
                     ar=("👥 عضو جديد في فريقك", f"انضم {member.full_name} إلى فريقك — عدد فريقك الآن {size}."),
                     en=("👥 New member in your team", f"{member.full_name} joined your team — {size} members now."),
                     data={"team": "1", "member_id": str(member.id)})
    cfg = await config.load(db)
    now_t, before_t = config.tier_for(cfg, size), config.tier_for(cfg, size - 1)
    if now_t is not None and now_t != before_t:
        rm = _f(core.rate_of(cfg, leader, "mobile", "business", size))
        rd = _f(core.rate_of(cfg, leader, "desktop", "desktop", size))
        await notify.add(db, leader, "team_level",
                         ar=(f"🎉 وصل فريقك إلى {now_t['members']} أعضاء",
                             f"ارتفعت نسبتك: اشتراك الجوال {rm}% — اشتراك الكمبيوتر {rd}%"),
                         en=(f"🎉 Your team reached {now_t['members']} members",
                             f"Your rate went up: phone {rm}% — computer {rd}%"),
                         data={"team": "1"})


def _keep(value) -> Optional[Decimal]:
    try:
        v = Decimal(str(value))
    except Exception:  # noqa: BLE001
        raise PartnerError("النسبة غير صالحة", 422, "bad_percent", "Invalid percent")
    if not Decimal(0) <= v <= Decimal(100):
        raise PartnerError("النسبة بين 0 و 100", 422, "bad_percent", "The percent is between 0 and 100")
    return None if v == 100 else v.quantize(Decimal("0.001"))


async def set_keep(db: AsyncSession, leader: Partner, *, member_id: Optional[str], keep_mobile=None,
                   keep_desktop=None) -> list[Partner]:
    """The leader sets what one member (or, with no member, every member)
    keeps of his commissions. The members are told."""
    conds = [Partner.sponsor_id == leader.id, Partner.status == "approved"]
    if member_id:
        try:
            conds.append(Partner.id == UUID(str(member_id)))
        except ValueError:
            raise PartnerError("العضو غير موجود في فريقك", 404, "member_not_found", "Not a member of your team")
    rows = list((await db.execute(select(Partner).where(*conds).with_for_update())).scalars().all())
    if member_id and not rows:
        raise PartnerError("العضو غير موجود في فريقك", 404, "member_not_found", "Not a member of your team")
    km = _keep(keep_mobile) if keep_mobile is not None else "same"
    kd = _keep(keep_desktop) if keep_desktop is not None else "same"
    for m in rows:
        before = (core.keep_of(m, "mobile"), core.keep_of(m, "desktop"))
        if km != "same":
            m.team_keep_mobile = km
        if kd != "same":
            m.team_keep_desktop = kd
        after = (core.keep_of(m, "mobile"), core.keep_of(m, "desktop"))
        if after != before:
            await notify.add(db, m, "team_keep",
                             ar=("تم تحديث نسبتك في الفريق",
                                 f"حدّد رئيس فريقك {leader.full_name} ما تستلمه من عمولتك: "
                                 f"اشتراك الجوال {_f(after[0])}% — اشتراك الكمبيوتر {_f(after[1])}%"),
                             en=("Your team share was updated",
                                 f"Your team leader {leader.full_name} set what you receive of your commission: "
                                 f"phone {_f(after[0])}% — computer {_f(after[1])}%"),
                             data={"team": "1"})
    return rows


async def _shares(db: AsyncSession, leader_id) -> dict:
    """What each member brought the leader, per currency (after take-backs)."""
    rows = (await db.execute(
        select(PartnerReferral.partner_id, PartnerLedger.currency, func.sum(PartnerLedger.amount))
        .join(PartnerReferral, PartnerReferral.id == PartnerLedger.referral_id)
        .where(PartnerLedger.partner_id == leader_id,
               PartnerLedger.entry_type.in_(("team_share", "team_share_back")))
        .group_by(PartnerReferral.partner_id, PartnerLedger.currency))).all()
    out: dict = {}
    for pid, cur, total in rows:
        total = Decimal(str(total or 0))
        if total:
            out.setdefault(pid, []).append({"currency": cur, "amount": str(config.money(total, cur))})
    return out


async def _sizes(db: AsyncSession, ids: list) -> dict:
    if not ids:
        return {}
    return {pid: int(n) for pid, n in (await db.execute(
        select(Partner.sponsor_id, func.count()).where(Partner.sponsor_id.in_(ids), Partner.status == "approved")
        .group_by(Partner.sponsor_id))).all()}


async def overview(db: AsyncSession, p: Partner) -> dict:
    """Everything the marketer's «الفريق» page shows."""
    cfg = await config.load(db)
    rows = list((await db.execute(select(Partner).where(Partner.sponsor_id == p.id)
                                  .order_by(Partner.team_joined_at.asc().nulls_last(), Partner.created_at))).scalars().all())
    members = [m for m in rows if m.status == "approved"]
    size = len(members)
    shares = await _shares(db, p.id)
    sizes = await _sizes(db, [m.id for m in members])
    ops = dict((await db.execute(
        select(PartnerReferral.partner_id, func.count()).where(
            PartnerReferral.partner_id.in_([m.id for m in members] or [p.id]), PartnerReferral.status == "approved")
        .group_by(PartnerReferral.partner_id))).all()) if members else {}
    leader = await db.get(Partner, p.sponsor_id) if p.sponsor_id else None
    base_m, base_d = core.rate_of(cfg, p, "mobile", "business"), core.rate_of(cfg, p, "desktop", "desktop")
    tiers = []
    for t in cfg.get("team_tiers") or []:
        v = tier_view(t)
        # What this level really gives HIM (never below his ordinary rate).
        v["rate_mobile"] = _f(max(base_m, Decimal(str(t["rate_mobile"]))))
        v["rate_desktop"] = _f(max(base_d, Decimal(str(t["rate_desktop"]))))
        v["reached"] = size >= t["members"]
        tiers.append(v)
    cur_t, nxt_t = config.tier_for(cfg, size), config.next_tier(cfg, size)
    return {
        "size": size,
        "waiting": sum(1 for m in rows if m.status == "pending"),
        "tiers": tiers,
        "current_tier": cur_t["members"] if cur_t else None,
        "next_tier": nxt_t["members"] if nxt_t else None,
        "to_next": (nxt_t["members"] - size) if nxt_t else None,
        "base_rates": {"mobile": _f(base_m), "desktop": _f(base_d)},
        "rates": {"mobile": _f(core.rate_of(cfg, p, "mobile", "business", size)),
                  "desktop": _f(core.rate_of(cfg, p, "desktop", "desktop", size))},
        "invite": {"code": p.code, "phone": p.phone_e164},
        "leader": ({"full_name": leader.full_name, "code": leader.code,
                    "keep_mobile": _f(core.keep_of(p, "mobile")), "keep_desktop": _f(core.keep_of(p, "desktop"))}
                   if leader is not None else None),
        "members": [{
            "id": str(m.id), "full_name": m.full_name, "phone": m.phone_e164, "code": m.code,
            "joined_at": (m.team_joined_at or m.approved_at or m.created_at).isoformat(),
            "keep_mobile": _f(core.keep_of(m, "mobile")), "keep_desktop": _f(core.keep_of(m, "desktop")),
            "team_size": sizes.get(m.id, 0), "operations": int(ops.get(m.id, 0)),
            "earned": shares.get(m.id, []),
        } for m in members],
    }


async def all_teams(db: AsyncSession) -> dict:
    """The administration's view: every team, its level and its members."""
    cfg = await config.load(db)
    rows = list((await db.execute(select(Partner).where(Partner.sponsor_id.isnot(None))
                                  .order_by(Partner.created_at))).scalars().all())
    by: dict = {}
    for m in rows:
        by.setdefault(m.sponsor_id, []).append(m)
    leaders = {l.id: l for l in (await db.execute(select(Partner).where(Partner.id.in_(list(by) or [None])))).scalars().all()} if by else {}
    teams = []
    for lid, ms in by.items():
        leader = leaders.get(lid)
        if leader is None:
            continue
        size = sum(1 for m in ms if m.status == "approved")
        t = config.tier_for(cfg, size)
        nxt = config.next_tier(cfg, size)
        teams.append({
            "leader": brief(leader), "size": size,
            "waiting": sum(1 for m in ms if m.status == "pending"),
            "tier": tier_view(t), "next_tier": nxt["members"] if nxt else None,
            "rates": {"mobile": _f(core.rate_of(cfg, leader, "mobile", "business", size)),
                      "desktop": _f(core.rate_of(cfg, leader, "desktop", "desktop", size))},
            "members": [{**brief(m), "keep_mobile": _f(core.keep_of(m, "mobile")),
                         "keep_desktop": _f(core.keep_of(m, "desktop")),
                         "joined_at": (m.team_joined_at or m.created_at).isoformat()} for m in ms],
        })
    teams.sort(key=lambda t: (-t["size"], t["leader"]["full_name"]))
    return {"tiers": [tier_view(t) for t in cfg.get("team_tiers") or []], "teams": teams,
            "members_total": sum(t["size"] for t in teams)}


async def of_partner(db: AsyncSession, p: Partner) -> dict:
    """One marketer's team facts for his file in the admin app."""
    cfg = await config.load(db)
    size = await core.team_size(db, p.id)
    t = config.tier_for(cfg, size)
    leader = await db.get(Partner, p.sponsor_id) if p.sponsor_id else None
    return {"size": size, "tier": tier_view(t), "leader": brief(leader),
            "keep_mobile": _f(core.keep_of(p, "mobile")), "keep_desktop": _f(core.keep_of(p, "desktop")),
            "rates": {"mobile": _f(core.rate_of(cfg, p, "mobile", "business", size)),
                      "desktop": _f(core.rate_of(cfg, p, "desktop", "desktop", size))}}


def ops_of(pid):
    """Operations a marketer reads: his own, and his members' operations
    that paid him a share (shown as «عمولة من العضو … في فريقك»)."""
    return or_(PartnerReferral.partner_id == pid,
               (PartnerReferral.team_leader_id == pid) & (PartnerReferral.team_cut > 0)
               & PartnerReferral.status.in_(("approved", "refunded", "rejected")))
