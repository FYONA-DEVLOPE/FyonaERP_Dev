"""Admin API for FYONA Partners (`/api/v1/admin/partners/...`).

Reached only through the admin bridge (FYONA Control): the same platform
admin gate as every admin route; FYONA Control adds its staff permissions
and the audit trail on its side, and passes the staff name as `actor`.
"""
from __future__ import annotations

import json
import os
import re
import uuid as uuid_lib
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import and_, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import require_admin_perm
from app.api.responses import ok
from app.core.database import get_db
from app.core.logging import get_logger
from app.domain.entities.partner_entities import (Partner, PartnerArea, PartnerDocument, PartnerLead,
                                                  PartnerLedger, PartnerLocationRequest, PartnerPayout,
                                                  PartnerReferral)
from app.domain.services.partners import centre, config, core, geo, hooks, leads, notify, sara, team

from .partners import (_day_range, agreement_file, document_view, documents_of, receipt_file,
                       receipts_dir)

logger = get_logger("admin_partners")
router = APIRouter(prefix="/admin/partners", tags=["Admin - FYONA Partners"])

READ = require_admin_perm("subscription_requests", "read")
WRITE = require_admin_perm("subscription_requests", "update")


TWO_PAGES_FROM = datetime(2026, 12, 22, tzinfo=timezone.utc)


def _err(exc: core.PartnerError):
    raise HTTPException(status_code=exc.status, detail=exc.message)


async def _partner(db: AsyncSession, partner_id: str, lock: bool = False) -> Partner:
    try:
        pid = UUID(partner_id)
    except ValueError:
        raise HTTPException(404, detail="المسوق غير موجود")
    if lock:
        try:
            p = await core.lock_partner(db, pid)
        except core.PartnerError as exc:
            _err(exc)
        if p.status == "deleted":
            raise HTTPException(404, detail="المسوق غير موجود")
        return p
    p = await db.get(Partner, pid)
    if p is None or p.status == "deleted":
        raise HTTPException(404, detail="المسوق غير موجود")
    return p


# A deleted marketer (owner 22-12) is in no list: not his row, nor his
# operations, payout requests or activation requests.
GONE = select(Partner.id).where(Partner.status == "deleted")


async def _commit(db: AsyncSession) -> None:
    await db.commit()
    await notify.dispatch(db)


# ── marketers ──

@router.get("")
async def list_partners(status: Optional[str] = None, q: Optional[str] = None,
                        country: Optional[str] = Query(None, max_length=2), region: Optional[str] = Query(None, max_length=24),
                        area: Optional[str] = Query(None, max_length=24), place: Optional[str] = Query(None, max_length=60),
                        limit: int = Query(100, ge=1, le=500), offset: int = Query(0, ge=0),
                        db: AsyncSession = Depends(get_db), _=Depends(READ)):
    # Owner 21-12b: the marketers who cover a country / governorate / area,
    # picked from the lists or searched by the place's name.
    conds = leads.in_area(country, region, area, place)
    conds.append(Partner.status != "deleted")
    # Owner 22-12b: a sign-up waits here only once the marketer has sent his
    # place and the agreement; before that he is «لم يكمل التسجيل».
    if status == "pending":
        conds += [Partner.status == "pending", Partner.submitted_at.isnot(None)]
    elif status == "incomplete":
        conds += [Partner.status == "pending", Partner.submitted_at.is_(None)]
    elif status in ("approved", "rejected", "suspended"):
        conds.append(Partner.status == status)
    if q and q.strip():
        # Owner 22-12: one box — his name, phone or code, or the place he
        # works in; the first letters are enough, hamza or not.
        like = f"%{q.strip()[:60]}%"
        name = f"%{geo.fold(q)[:60]}%"
        conds.append(or_(leads.folded(Partner.full_name).like(name), Partner.phone_e164.ilike(like),
                         Partner.code.ilike(like), leads.place_like(q)))
    rows = (await db.execute(select(Partner).where(*conds).order_by(Partner.created_at.desc())
                             .limit(limit).offset(offset))).scalars().all()
    ids = [p.id for p in rows]
    counts: dict = {}
    if ids:
        for pid, st, n in (await db.execute(select(PartnerReferral.partner_id, PartnerReferral.status,
                                                   func.count()).where(PartnerReferral.partner_id.in_(ids))
                                            .group_by(PartnerReferral.partner_id, PartnerReferral.status))).all():
            counts.setdefault(pid, {})[st] = int(n)
    by_status = dict((await db.execute(select(Partner.status, func.count()).group_by(Partner.status))).all())
    incomplete = (await db.execute(select(func.count()).where(
        Partner.status == "pending", Partner.submitted_at.is_(None)))).scalar() or 0
    by_status["pending"] = int(by_status.get("pending", 0)) - int(incomplete)
    items = []
    for p in rows:
        v = core.partner_view(p)
        c = counts.get(p.id, {})
        v["operations"] = {k: c.get(k, 0) for k in ("pending_review", "approved", "rejected", "refunded")}
        v["customers"] = 0
        items.append(v)
    if ids:
        cust = dict((await db.execute(select(PartnerReferral.partner_id,
                                             func.count(func.distinct(PartnerReferral.organization_id)))
                                      .where(PartnerReferral.partner_id.in_(ids),
                                             PartnerReferral.status == "approved")
                                      .group_by(PartnerReferral.partner_id))).all())
        for v in items:
            v["customers"] = int(cust.get(UUID(v["id"]), 0))
        docs = dict((await db.execute(select(PartnerDocument.partner_id, func.count())
                                      .where(PartnerDocument.partner_id.in_(ids), PartnerDocument.slot.in_((1, 2)))
                                      .group_by(PartnerDocument.partner_id))).all())
        for v in items:
            v["documents"] = int(docs.get(UUID(v["id"]), 0))
        sizes = await team._sizes(db, ids)
        lead_ids = {p.sponsor_id for p in rows if p.sponsor_id}
        heads = dict((await db.execute(select(Partner.id, Partner.full_name).where(Partner.id.in_(lead_ids)))).all()) if lead_ids else {}
        places = await leads.areas_of(db, ids)
        for v, p in zip(items, rows):
            v["team_size"] = sizes.get(p.id, 0)
            v["sponsor_name"] = heads.get(p.sponsor_id) if p.sponsor_id else None
            v["location"] = leads.location_view(p, places.get(p.id))
    soon = core.now().date() + timedelta(days=30)
    expiring = (await db.execute(select(func.count()).where(
        Partner.status == "approved", Partner.agreement_expires_on.isnot(None),
        Partner.agreement_expires_on <= soon))).scalar() or 0
    open_payouts = (await db.execute(select(func.count()).where(
        PartnerPayout.status.in_(core.OPEN_PAYOUT), PartnerPayout.partner_id.notin_(GONE)))).scalar() or 0
    failed = (await db.execute(select(func.count()).where(
        PartnerLead.status.in_(("failed", "returned")), PartnerLead.note_seen_at.is_(None),
        PartnerLead.partner_id.notin_(GONE)))).scalar() or 0
    moves = (await db.execute(select(func.count()).where(PartnerLocationRequest.status == "pending"))).scalar() or 0
    open_leads = (await db.execute(select(func.count()).where(
        PartnerLead.status.in_(leads.OPEN), PartnerLead.partner_id.notin_(GONE)))).scalar() or 0
    return ok({"items": items, "summary": {**{k: int(by_status.get(k, 0))
                                              for k in ("pending", "approved", "rejected", "suspended")},
                                           "incomplete": int(incomplete)},
               "open_leads": int(open_leads),
               "open_payouts": int(open_payouts), "expiring": int(expiring), "failed_leads": int(failed),
               "location_requests": int(moves),
               # Owner 24-12c: marketers asking to change their bank.
               "bank_requests": await centre.bank_requests_waiting(db)})


@router.get("/settings")
async def get_settings(db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok(await config.load(db))


class SettingsIn(BaseModel):
    rates: Optional[dict] = None
    min_payout_usd: Optional[float] = Field(None, gt=0, le=1_000_000)
    payout_methods: Optional[list[dict]] = None
    registration_open: Optional[bool] = None
    # Team levels: [{members, rate_mobile, rate_desktop}] — the whole list.
    team_tiers: Optional[list[dict]] = None
    # Who signs for the company in the agreement («ويمثلها»).
    company_rep: Optional[str] = Field(None, max_length=120)
    # The marketers' training videos (the whole list) and Sara's approved facts.
    training_videos: Optional[list[dict]] = None
    sara_notes: Optional[str] = Field(None, max_length=4000)
    actor: Optional[str] = None


@router.put("/settings")
async def put_settings(body: SettingsIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    change = body.model_dump(exclude_none=True)
    actor = change.pop("actor", None)
    for product, plans in (change.get("rates") or {}).items():
        for plan, v in (plans or {}).items():
            try:
                fv = float(v)
            except (TypeError, ValueError):
                raise HTTPException(422, detail="نسبة العمولة غير صالحة")
            if not 0 <= fv <= 100:
                raise HTTPException(422, detail="نسبة العمولة بين 0 و 100")
    if "team_tiers" in change:
        if len(change["team_tiers"]) > config.MAX_TEAM_TIERS:
            raise HTTPException(422, detail=f"أقصى عدد لمستويات الفريق {config.MAX_TEAM_TIERS}")
        clean = config.clean_tiers(change["team_tiers"])
        if len(clean) != len(change["team_tiers"]):
            raise HTTPException(422, detail="مستوى فريق غير صالح: عدد الأعضاء 1 فأكثر بلا تكرار، والنسب بين 0 و 100")
    if "training_videos" in change:
        if len(change["training_videos"]) > config.MAX_VIDEOS:
            raise HTTPException(422, detail=f"أقصى عدد للفيديوهات {config.MAX_VIDEOS}")
        if len(config.clean_videos(change["training_videos"])) != len(change["training_videos"]):
            raise HTTPException(422, detail="فيديو غير صالح: اكتب العنوان ورابطاً يبدأ بـ https://")
    saved = await config.save(db, change, actor=actor)
    await db.commit()
    return ok(saved, "تم الحفظ")


@router.get("/feed")
async def feed(after: Optional[datetime] = None, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    """New sign-ups and payout requests since `after` (FYONA Control alerts)."""
    after = after or datetime(1970, 1, 1, tzinfo=timezone.utc)
    # Owner 22-12b: a sign-up is news only when it is complete (place +
    # agreement) — not when the phone number was verified.
    regs = (await db.execute(select(Partner).where(Partner.submitted_at > after, Partner.status != "deleted")
                             .order_by(Partner.submitted_at).limit(200))).scalars().all()
    pays = (await db.execute(select(PartnerPayout, Partner.full_name, Partner.phone_e164)
                             .join(Partner, Partner.id == PartnerPayout.partner_id)
                             .where(PartnerPayout.created_at > after)
                             .order_by(PartnerPayout.created_at).limit(200))).all()
    # Agreement reminders marked since `after` (a month, three weeks, a week).
    contracts = []
    for p in (await db.execute(select(Partner).where(Partner.contract_alerts.isnot(None)))).scalars().all():
        fresh = []
        for stage, stamp in json.loads(p.contract_alerts or "{}").items():
            try:
                if datetime.fromisoformat(stamp) > after:
                    fresh.append((int(stage), stage, stamp))
            except (TypeError, ValueError):
                continue
        if fresh and p.agreement_expires_on:
            # Reminders skipped together (a date set close to its end) = only the latest.
            _days, stage, stamp = min(fresh)
            contracts.append({"partner": core.partner_view(p), "stage": stage, "at": stamp,
                              "expires_on": p.agreement_expires_on.isoformat(),
                              "days_left": (p.agreement_expires_on - core.now().date()).days})
    return ok({
        "contracts": contracts,
        # Activation requests that failed or came back since `after`.
        "lead_notes": await leads.views(db, (await db.execute(select(PartnerLead).where(
            PartnerLead.status.in_(("failed", "returned")), PartnerLead.decided_at > after)
            .order_by(PartnerLead.decided_at).limit(100))).scalars().all(), admin=True),
        "registrations": [core.partner_view(p) for p in regs],
        # Each step the marketers took on the activation requests.
        "lead_events": await leads.events_since(db, after),
        # Marketers asking to change where they work (owner 22-12).
        "location_requests": await _move_views(db, (await db.execute(select(PartnerLocationRequest).where(
            PartnerLocationRequest.status == "pending", PartnerLocationRequest.created_at > after)
            .order_by(PartnerLocationRequest.created_at).limit(100))).scalars().all()),
        # Owner 24-12c: requests to change the bank, and the marketers' comments
        # under the posts of «مركز الإدارة».
        "bank_requests": await centre.bank_requests(db, status="pending", after=after),
        "centre_comments": await centre.comments_since(db, after),
        "payouts": [{**core.payout_view(x, admin=True), "partner_name": n, "partner_phone": ph}
                    for x, n, ph in pays],
        "now": datetime.now(timezone.utc).isoformat(),
    })


@router.post("/reconcile")
async def reconcile(db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    out = await hooks.reconcile(db)
    # FYONA Control calls this every minute: the agreement reminders ride on it.
    try:
        fired = await core.contract_tick(db)
        await _commit(db)
        # Sara's «وقت التسويق» reminders (8:00 and 14:00, each marketer's clock).
        rushed = await sara.rush_tick(db)
        if rushed:
            await _commit(db)
            out = {**(out or {}), "sara_reminders": rushed}
        out = {**(out or {}), "contract_reminders": len(fired)}
    except Exception as exc:  # noqa: BLE001 - reminders never break reconciling
        await db.rollback()
        notify.discard(db)
        logger.warning("partner_contract_tick_failed", error=str(exc))
    return ok(out)


# ── teams (owner 21-12) ──

@router.get("/teams")
async def teams(db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok(await team.all_teams(db))


class SponsorIn(BaseModel):
    ref: Optional[str] = Field(None, max_length=40)   # leader's code or phone; empty = out of any team
    actor: Optional[str] = None


@router.put("/{partner_id}/sponsor")
async def set_sponsor(partner_id: str, body: SponsorIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    """The administration puts a marketer in a team (or takes him out)."""
    p = await _partner(db, partner_id, lock=True)
    before = p.sponsor_id
    try:
        leader = await team.set_sponsor(db, p, body.ref)
        if leader is not None and leader.id != before and p.status == "approved":
            await team.joined(db, p)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    return ok({"partner": core.partner_view(p), "team": await team.of_partner(db, p)})


# ── lookup by number, rewards ──

@router.get("/lookup")
async def lookup(q: str = Query(..., min_length=2, max_length=40), db: AsyncSession = Depends(get_db),
                 _=Depends(READ)):
    """A marketer by his phone number or his code (the reward form)."""
    raw = q.strip()
    digits = "".join(ch for ch in raw if ch.isdigit())
    conds = [Partner.code == raw.upper(), Partner.code.ilike(f"%{raw}%")]
    if len(digits) >= 4:
        conds.append(Partner.phone_e164.like(f"%{digits[-9:]}%"))
    if not digits or len(digits) < len(raw) - 1:
        conds.append(Partner.full_name.ilike(f"%{raw}%"))      # owner 21-12b: by his name too
    rows = (await db.execute(select(Partner).where(or_(*conds), Partner.status != "deleted")
                             .order_by(Partner.full_name).limit(12))).scalars().all()
    items = []
    for p in rows:
        bal = await core.balances(db, p.id)
        items.append({**core.partner_view(p), "currencies": await core.wallet_currencies(db, p.id),
                      "balances": [{"currency": c["currency"], "available": c["available"]} for c in bal["currencies"]]})
    return ok({"items": items})


# ── geography (the same lists the marketers' app shows) ──

@router.get("/geo/countries")
async def geo_countries(_=Depends(READ)):
    return ok({"items": geo.countries()})


@router.get("/geo/countries/{code}")
async def geo_country(code: str, _=Depends(READ)):
    c = geo.country_of(code)
    if c is None:
        raise HTTPException(404, detail="الدولة غير موجودة")
    return ok({"country": c, "regions": geo.regions(c["code"])})


@router.get("/geo/regions/{region_id}/areas")
async def geo_areas(region_id: str, q: Optional[str] = Query(None, max_length=60),
                    limit: int = Query(200, ge=1, le=500), offset: int = Query(0, ge=0), _=Depends(READ)):
    """Every place of a governorate, a page at a time, searched by name."""
    items, total = geo.areas(region_id, q, limit, offset)
    return ok({"items": items, "total": total})


@router.get("/geo/used")
async def geo_used(db: AsyncSession = Depends(get_db), _=Depends(READ)):
    """Countries, governorates and areas that have marketers (the filter's
    short lists, each with how many marketers work there)."""
    spots: dict = {}
    for rid, aid, ar, en, n in (await db.execute(
            select(PartnerArea.region_id, PartnerArea.area_id, PartnerArea.name_ar, PartnerArea.name_en, func.count())
            .join(Partner, Partner.id == PartnerArea.partner_id)
            .where(Partner.status != "deleted", Partner.geo_region == PartnerArea.region_id)
            .group_by(PartnerArea.region_id, PartnerArea.area_id, PartnerArea.name_ar, PartnerArea.name_en))).all():
        spots.setdefault(rid, []).append({"id": aid, "ar": ar, "en": en, "marketers": int(n)})
    rows = (await db.execute(select(Partner.geo_country, Partner.geo_region, Partner.geo_region_ar,
                                    Partner.geo_region_en, func.count())
                             .where(Partner.geo_country.isnot(None), Partner.status != "deleted")
                             .group_by(Partner.geo_country, Partner.geo_region, Partner.geo_region_ar,
                                       Partner.geo_region_en))).all()
    by: dict = {}
    for cc, rid, ar, en, n in rows:
        c = geo.country_of(cc) or {"code": cc, "ar": cc, "en": cc}
        slot = by.setdefault(cc, {"code": cc, "ar": c["ar"], "en": c["en"], "marketers": 0, "regions": []})
        slot["marketers"] += int(n)
        slot["regions"].append({"id": rid, "ar": ar, "en": en, "marketers": int(n),
                                "areas": sorted(spots.get(rid, []), key=lambda a: (-a["marketers"], a["ar"]))})
    return ok({"items": sorted(by.values(), key=lambda x: -x["marketers"])})


# ── activation requests: a merchant sent to a marketer (owner 21-12b) ──

class LeadIn(BaseModel):
    merchant_name: str = Field(..., min_length=2, max_length=160)
    merchant_phone: str = Field(..., min_length=6, max_length=32)
    country: str = Field(..., min_length=2, max_length=2)
    region: str = Field(..., min_length=1, max_length=24)
    area: Optional[str] = Field(None, max_length=24)
    address_note: Optional[str] = Field(None, max_length=300)
    system: Optional[str] = Field(None, pattern="^(mobile|desktop|both)$")
    idem_key: Optional[str] = Field(None, max_length=80)
    actor: Optional[str] = None


@router.post("/{partner_id}/leads")
async def create_lead(partner_id: str, body: LeadIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    try:
        lead = await leads.create(db, p, merchant_name=body.merchant_name, merchant_phone=body.merchant_phone,
                                  country=body.country, region_id=body.region, area_id=body.area,
                                  address_note=body.address_note, system=body.system, idem_key=body.idem_key,
                                  actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    return ok((await leads.views(db, [lead], admin=True))[0])


@router.get("/leads")
async def list_leads(status: Optional[str] = None, partner_id: Optional[str] = None,
                     notes: bool = False, q: Optional[str] = Query(None, max_length=80),
                     limit: int = Query(100, ge=1, le=300), offset: int = Query(0, ge=0),
                     db: AsyncSession = Depends(get_db), _=Depends(READ)):
    """Every activation request; `notes` = the failure notes (failed, or
    returned because no marketer covers the area). `status` is one of the
    section's filters (owner 22-12b): open, new, in_progress, done, failed,
    returned, transferred."""
    conds = [PartnerLead.partner_id.notin_(GONE)]
    base = list(conds)
    if q and q.strip():
        base.append(leads.lead_like(q))
        conds.append(leads.lead_like(q))
    if notes:
        conds.append(PartnerLead.status.in_(("failed", "returned")))
    else:
        conds += leads.admin_tab(status)
    if partner_id:
        try:
            conds.append(leads.visible_to(UUID(partner_id)))
        except ValueError:
            raise HTTPException(404, detail="المسوق غير موجود")
    rows = (await db.execute(select(PartnerLead).where(*conds).order_by(PartnerLead.updated_at.desc())
                             .limit(limit).offset(offset))).scalars().all()
    unseen = (await db.execute(select(func.count()).where(
        PartnerLead.status.in_(("failed", "returned")), PartnerLead.note_seen_at.is_(None),
        PartnerLead.partner_id.notin_(GONE)))).scalar() or 0
    return ok({"items": await leads.views(db, rows, admin=True), "unseen_notes": int(unseen),
               "counts": await leads.admin_counts(db, *base)})


@router.get("/leads/nearest")
async def nearest_marketers(country: str = Query(..., min_length=2, max_length=2),
                            region: Optional[str] = Query(None, max_length=24),
                            area: Optional[str] = Query(None, max_length=24),
                            db: AsyncSession = Depends(get_db), _=Depends(READ)):
    """The marketers closest to a merchant's address (owner 22-12b): the
    administration writes the merchant and his place, and picks one."""
    return ok({"items": await leads.nearest(db, country, region, area)})


@router.post("/leads/notes/seen")
async def leads_notes_seen(db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    from sqlalchemy import update as sql_update
    res = await db.execute(sql_update(PartnerLead).where(PartnerLead.status.in_(("failed", "returned")),
                                                         PartnerLead.note_seen_at.is_(None))
                           .values(note_seen_at=datetime.now(timezone.utc), updated_at=PartnerLead.updated_at))
    await db.commit()
    return ok({"seen": res.rowcount or 0})


@router.get("/leads/{lead_id}")
async def get_lead(lead_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    from app.domain.entities.partner_entities import PartnerLeadEvent
    cond = PartnerLead.ref_no == lead_id.upper()
    try:
        cond = or_(cond, PartnerLead.id == UUID(lead_id))
    except ValueError:
        pass
    lead = (await db.execute(select(PartnerLead).where(cond))).scalar_one_or_none()
    if lead is None:
        raise HTTPException(404, detail="الطلب غير موجود")
    events = (await db.execute(select(PartnerLeadEvent).where(PartnerLeadEvent.lead_id == lead.id)
                               .order_by(PartnerLeadEvent.created_at))).scalars().all()
    names = await leads.people(db, [x for e in events for x in (e.partner_id, e.to_partner_id)])
    out = (await leads.views(db, [lead], admin=True))[0]
    out["events"] = [{"action": e.action, "note": e.note, "by": names.get(e.partner_id),
                      "to": names.get(e.to_partner_id), "at": e.created_at.isoformat()} for e in events]
    return ok(out)


# ── a deduction from the marketer's balance (owner 21-12b) ──

class DeductIn(BaseModel):
    amount: Decimal = Field(..., gt=0, max_digits=16, decimal_places=4)
    currency: str = Field(..., min_length=3, max_length=10)
    reason: Optional[str] = Field(None, max_length=500)
    idem_key: str = Field(..., min_length=6, max_length=80)
    actor: Optional[str] = None


@router.post("/{partner_id}/deduct")
async def deduct(partner_id: str, body: DeductIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    if p.status not in ("approved", "suspended"):
        raise HTTPException(409, detail="الخصم للمسوقين المعتمدين فقط")
    try:
        row = await core.deduct(db, p, amount=body.amount, currency=body.currency, reason=body.reason,
                                idem_key=body.idem_key, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    logger.info("partner_deduction", partner_id=str(p.id), currency=row.currency, by=body.actor)
    return ok({"deduction": {"id": str(row.id), "amount": str(-row.amount), "currency": row.currency,
                             "reason": row.note}, "balances": await core.balances(db, p.id)})


@router.get("/{partner_id}/deductions")
async def deductions(partner_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    p = await _partner(db, partner_id)
    rows = (await db.execute(select(PartnerLedger).where(PartnerLedger.partner_id == p.id,
                                                         PartnerLedger.entry_type == "deduction")
                             .order_by(PartnerLedger.created_at.desc()).limit(100))).scalars().all()
    return ok({"items": [{"id": str(r.id), "amount": str(-r.amount), "currency": r.currency, "reason": r.note,
                          "created_at": r.created_at.isoformat()} for r in rows]})


class GiftIn(BaseModel):
    amount: Decimal = Field(..., gt=0, max_digits=16, decimal_places=4)
    currency: str = Field(..., min_length=3, max_length=10)
    message: Optional[str] = Field(None, max_length=500)
    idem_key: str = Field(..., min_length=6, max_length=80)
    actor: Optional[str] = None


@router.post("/{partner_id}/gift")
async def gift(partner_id: str, body: GiftIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    if p.status != "approved":
        raise HTTPException(409, detail="المكافآت للمسوقين المعتمدين فقط")
    try:
        row = await core.give_gift(db, p, amount=body.amount, currency=body.currency, message=body.message,
                                   idem_key=body.idem_key, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    return ok({"gift": {"id": str(row.id), "amount": str(row.amount), "currency": row.currency,
                        "message": row.note}, "balances": await core.balances(db, p.id)})


@router.get("/{partner_id}/gifts")
async def gifts(partner_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    p = await _partner(db, partner_id)
    rows = (await db.execute(select(PartnerLedger).where(PartnerLedger.partner_id == p.id,
                                                         PartnerLedger.entry_type == "gift")
                             .order_by(PartnerLedger.created_at.desc()).limit(100))).scalars().all()
    return ok({"items": [{"id": str(r.id), "amount": str(r.amount), "currency": r.currency, "message": r.note,
                          "created_at": r.created_at.isoformat()} for r in rows]})


# ── the signed agreement (two pictures) ──

@router.get("/{partner_id}/documents")
async def documents(partner_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    p = await _partner(db, partner_id)
    return ok({"items": [document_view(d) for d in await documents_of(db, p.id)]})


@router.get("/{partner_id}/documents/{slot}")
async def document_file(partner_id: str, slot: int, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    p = await _partner(db, partner_id)
    for d in await documents_of(db, p.id):
        if d.slot == slot:
            full = agreement_file(d.file_name)
            if full:
                return FileResponse(full, media_type=d.mime, headers={"Cache-Control": "private, no-store"})
    raise HTTPException(404, detail="المستند غير موجود")


class NotifyIn(BaseModel):
    title: str = Field(..., min_length=1, max_length=200)
    body: str = Field(..., min_length=1, max_length=2000)
    partner_ids: Optional[list[str]] = None     # empty / missing = every approved marketer
    actor: Optional[str] = None


@router.post("/notify")
async def notify_partners(body: NotifyIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    if body.partner_ids:
        ids = []
        for i in body.partner_ids:
            try:
                ids.append(UUID(i))
            except ValueError:
                continue
        rows = (await db.execute(select(Partner).where(Partner.id.in_(ids)))).scalars().all()
    else:
        rows = (await db.execute(select(Partner).where(Partner.status == "approved"))).scalars().all()
    for p in rows:
        await notify.add(db, p, "broadcast", ar=(body.title, body.body), data={"sender": "admin"})
    await _commit(db)
    return ok({"sent": len(rows)})


@router.get("/operations")
async def operations(partner_id: Optional[str] = None, status: Optional[str] = None,
                     product: Optional[str] = None, q: Optional[str] = None,
                     date_from: Optional[date] = Query(None, alias="from"),
                     date_to: Optional[date] = Query(None, alias="to"),
                     limit: int = Query(100, ge=1, le=500), offset: int = Query(0, ge=0),
                     db: AsyncSession = Depends(get_db), _=Depends(READ)):
    conds = [PartnerReferral.status != "awaiting_payment", PartnerReferral.partner_id.notin_(GONE)]
    if partner_id:
        try:
            conds.append(PartnerReferral.partner_id == UUID(partner_id))
        except ValueError:
            raise HTTPException(404, detail="المسوق غير موجود")
    if status in ("pending_review", "approved", "rejected", "refunded"):
        conds.append(PartnerReferral.status == status)
    if product in ("mobile", "desktop"):
        conds.append(PartnerReferral.product == product)
    start, end = _day_range(date_from, date_to)
    if start:
        conds.append(PartnerReferral.created_at >= start)
    if end:
        conds.append(PartnerReferral.created_at < end)
    if q:
        like = f"%{q.strip()[:60]}%"
        conds.append(or_(PartnerReferral.ref_no.ilike(like), PartnerReferral.customer_name.ilike(like)))
    where = and_(*conds)
    rows = (await db.execute(select(PartnerReferral, Partner.full_name, Partner.code)
                             .join(Partner, Partner.id == PartnerReferral.partner_id).where(where)
                             .order_by(PartnerReferral.created_at.desc()).limit(limit).offset(offset))).all()
    total = (await db.execute(select(func.count()).select_from(PartnerReferral).where(where))).scalar() or 0
    return ok({"items": [{**core.referral_view(r, admin=True), "partner_name": n, "partner_code": c}
                         for r, n, c in rows], "total": int(total)})


async def _referral(db: AsyncSession, op_id: str, lock: bool = False) -> PartnerReferral:
    cond = PartnerReferral.ref_no == op_id.strip().upper()
    try:
        cond = or_(cond, PartnerReferral.id == UUID(op_id))
    except ValueError:
        pass
    q = select(PartnerReferral).where(cond)
    if lock:
        q = q.with_for_update()
    r = (await db.execute(q)).scalar_one_or_none()
    if r is None:
        raise HTTPException(404, detail="العملية غير موجودة")
    return r


@router.get("/operations/{op_id}")
async def operation(op_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    r = await _referral(db, op_id)
    p = await db.get(Partner, r.partner_id)
    lead = await db.get(Partner, r.team_leader_id) if r.team_leader_id else None
    out = {**core.referral_view(r, admin=True), "partner_name": p.full_name if p else None,
           "partner_code": p.code if p else None, "team_leader_name": lead.full_name if lead else None}
    entries = (await db.execute(select(PartnerLedger).where(PartnerLedger.referral_id == r.id)
                                .order_by(PartnerLedger.created_at))).scalars().all()
    out["ledger"] = [{"type": e.entry_type, "amount": str(e.amount), "currency": e.currency,
                      "partner_id": str(e.partner_id),
                      "at": e.created_at.isoformat() if e.created_at else None} for e in entries]
    return ok(out)


class ReasonIn(BaseModel):
    reason: Optional[str] = Field(None, max_length=1000)
    actor: Optional[str] = None


@router.post("/operations/{op_id}/reject")
async def reject_operation(op_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    """Refuse a commission (e.g. abuse) without touching the subscription."""
    r = await _referral(db, op_id, lock=True)
    await core.lock_partner(db, r.partner_id)
    if r.status == "awaiting_payment":
        raise HTTPException(409, detail="العملية لم تُدفع بعد")
    await core.reject(db, r, reason=body.reason, actor=body.actor)
    await _commit(db)
    return ok(core.referral_view(r, admin=True))


# ── payouts ──

@router.get("/payouts")
async def payouts(status: Optional[str] = None, partner_id: Optional[str] = None, q: Optional[str] = None,
                  limit: int = Query(100, ge=1, le=500), offset: int = Query(0, ge=0),
                  db: AsyncSession = Depends(get_db), _=Depends(READ)):
    conds = [PartnerPayout.partner_id.notin_(GONE)]
    if status in ("requested", "approved", "rejected", "paid"):
        conds.append(PartnerPayout.status == status)
    elif status == "open":
        conds.append(PartnerPayout.status.in_(core.OPEN_PAYOUT))
    if partner_id:
        try:
            conds.append(PartnerPayout.partner_id == UUID(partner_id))
        except ValueError:
            raise HTTPException(404, detail="المسوق غير موجود")
    if q:
        conds.append(PartnerPayout.ref_no.ilike(f"%{q.strip()[:30]}%"))
    rows = (await db.execute(select(PartnerPayout, Partner.full_name, Partner.phone_e164)
                             .join(Partner, Partner.id == PartnerPayout.partner_id).where(*conds)
                             .order_by(PartnerPayout.created_at.desc()).limit(limit).offset(offset))).all()
    return ok({"items": [{**core.payout_view(x, admin=True), "partner_name": n, "partner_phone": ph}
                         for x, n, ph in rows]})


async def _payout_row(db: AsyncSession, payout_id: str) -> PartnerPayout:
    cond = PartnerPayout.ref_no == payout_id.strip().upper()
    try:
        cond = or_(cond, PartnerPayout.id == UUID(payout_id))
    except ValueError:
        pass
    x = (await db.execute(select(PartnerPayout).where(cond))).scalar_one_or_none()
    if x is None:
        raise HTTPException(404, detail="الطلب غير موجود")
    return x


@router.get("/payouts/{payout_id}")
async def payout(payout_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    x = await _payout_row(db, payout_id)
    p = await db.get(Partner, x.partner_id)
    return ok({**core.payout_view(x, admin=True), "partner_name": p.full_name if p else None,
               "partner_phone": p.phone_e164 if p else None,
               "balances": await core.balances(db, x.partner_id)})


@router.post("/payouts/{payout_id}/approve")
async def approve_payout(payout_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    x = await _payout_row(db, payout_id)
    try:
        x = await core.approve_payout(db, x.id, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    return ok(core.payout_view(x, admin=True))


@router.post("/payouts/{payout_id}/reject")
async def reject_payout(payout_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    x = await _payout_row(db, payout_id)
    try:
        x = await core.reject_payout(db, x.id, reason=body.reason, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    return ok(core.payout_view(x, admin=True))


_RECEIPT_EXT = {".png", ".jpg", ".jpeg", ".webp", ".heic", ".pdf"}


@router.post("/payouts/{payout_id}/paid")
async def paid_payout(payout_id: str, receipt: UploadFile = File(...), note: str = Form(""),
                      actor: str = Form(""), db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    x = await _payout_row(db, payout_id)
    if x.status == "paid":
        return ok(core.payout_view(x, admin=True))
    ext = os.path.splitext(receipt.filename or "")[1].lower() or ".jpg"
    if ext not in _RECEIPT_EXT:
        raise HTTPException(400, detail="صيغة السند غير مدعومة")
    data = await receipt.read()
    if not data:
        raise HTTPException(400, detail="أرفق صورة السند")
    if len(data) > 8 * 1024 * 1024:
        raise HTTPException(400, detail="حجم السند يتجاوز 8 ميجابايت")
    folder = receipts_dir()
    os.makedirs(folder, mode=0o700, exist_ok=True)
    name = f"{x.id}_{uuid_lib.uuid4().hex}{ext}"
    with open(os.path.join(folder, name), "wb") as fh:
        fh.write(data)
    try:
        x = await core.mark_paid(db, x.id, receipt_path=name, note=note or None, actor=actor or None)
    except core.PartnerError as exc:
        await db.rollback()
        try:
            os.remove(os.path.join(folder, name))
        except OSError:
            pass
        _err(exc)
    await _commit(db)
    return ok(core.payout_view(x, admin=True))


@router.get("/payouts/{payout_id}/receipt")
async def payout_receipt(payout_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    x = await _payout_row(db, payout_id)
    full = receipt_file(x.receipt_path)
    if full is None:
        raise HTTPException(404, detail="لا يوجد سند")
    return FileResponse(full, headers={"Cache-Control": "private, no-store"})


# ── requests to change the place of work (owner 22-12) ──

async def _move_views(db: AsyncSession, rows) -> list[dict]:
    rows = list(rows)
    people = {p.id: p for p in (await db.execute(select(Partner).where(
        Partner.id.in_({r.partner_id for r in rows} or {uuid_lib.uuid4()})))).scalars().all()}
    places = await leads.areas_of(db, list(people))
    out = []
    for r in rows:
        p = people.get(r.partner_id)
        if p is None or p.status == "deleted":
            continue
        out.append({**leads.location_request_view(r),
                    "partner": {"id": str(p.id), "full_name": p.full_name, "phone": p.phone_e164,
                                "code": p.code, "status": p.status},
                    "current": leads.location_view(p, places.get(p.id))})
    return out


@router.get("/location-requests")
async def location_requests(status: str = Query("pending", pattern="^(pending|approved|rejected|all)$"),
                            limit: int = Query(100, ge=1, le=300), db: AsyncSession = Depends(get_db),
                            _=Depends(READ)):
    conds = [] if status == "all" else [PartnerLocationRequest.status == status]
    rows = (await db.execute(select(PartnerLocationRequest).where(*conds)
                             .order_by(PartnerLocationRequest.created_at.desc()).limit(limit))).scalars().all()
    return ok({"items": await _move_views(db, rows)})


@router.post("/location-requests/{request_id}/{action}")
async def decide_location_request(request_id: str, action: str, body: ReasonIn,
                                  db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    if action not in ("approve", "reject"):
        raise HTTPException(404, detail="غير موجود")
    try:
        r, _p = await leads.decide_location_request(db, request_id, approve=action == "approve",
                                                    note=body.reason, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    return ok((await _move_views(db, [r]) or [leads.location_request_view(r)])[0])


# ── one marketer (declared last: «/{partner_id}» must not shadow the routes above) ──

@router.get("/{partner_id}")
async def get_partner(partner_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    p = await _partner(db, partner_id)
    counts = dict((await db.execute(select(PartnerReferral.status, func.count()).where(
        PartnerReferral.partner_id == p.id).group_by(PartnerReferral.status))).all())
    customers = {}
    for product in ("mobile", "desktop"):
        customers[product] = int((await db.execute(select(func.count(func.distinct(
            PartnerReferral.organization_id))).where(PartnerReferral.partner_id == p.id,
                                                     PartnerReferral.product == product,
                                                     PartnerReferral.status == "approved"))).scalar() or 0)
    gifts = (await db.execute(select(func.count()).where(PartnerLedger.partner_id == p.id,
                                                         PartnerLedger.entry_type == "gift"))).scalar() or 0
    return ok({"partner": core.partner_view(p), "balances": await core.balances(db, p.id),
               "documents": [document_view(d) for d in await documents_of(db, p.id)],
               "currencies": await core.wallet_currencies(db, p.id), "gifts": int(gifts),
               "operations": {k: int(counts.get(k, 0)) for k in ("pending_review", "approved", "rejected", "refunded")},
               "customers": customers, "decided_by": p.decided_by, "team": await team.of_partner(db, p),
               "location": await leads.location_of(db, p), "leads": await leads.counts(db, p.id),
               "location_request": await leads.location_request_of(db, p.id),
               "decided_at": p.decided_at.isoformat() if p.decided_at else None,
               "last_seen_at": p.last_seen_at.isoformat() if p.last_seen_at else None})


def rate_of_view(cfg: dict, p: Partner, product: str) -> str:
    plan = "desktop" if product == "desktop" else "business"
    return format(core.rate_of(cfg, p, product, plan).normalize(), "f")


class PartnerSettingsIn(BaseModel):
    # Payout limit of this marketer in USD; 0 / null = the programme default.
    min_payout_usd: Optional[Decimal] = Field(None, ge=0, le=1_000_000, max_digits=12, decimal_places=2)
    clear_min: bool = False
    # This marketer's commission percent; -1 = back to the programme rate.
    rate_mobile: Optional[Decimal] = Field(None, ge=-1, le=100, max_digits=6, decimal_places=3)
    rate_desktop: Optional[Decimal] = Field(None, ge=-1, le=100, max_digits=6, decimal_places=3)
    payout_method: Optional[str] = Field(None, max_length=32)
    # Owner 17-12: the bank is typed by the administration.
    bank_name: Optional[str] = Field(None, max_length=120)
    account_no: Optional[str] = Field(None, max_length=64)
    holder_name: Optional[str] = Field(None, max_length=120)
    agreement_expires_on: Optional[date] = None
    actor: Optional[str] = None


def _typed_bank(p: Partner, bank_name: Optional[str], account_no: Optional[str], holder: Optional[str]) -> None:
    name = " ".join((bank_name or "").split())[:120]
    if len(name) < 2:
        raise HTTPException(422, detail="اكتب اسم البنك")
    no = "".join((account_no or "").split())[:64]
    if no and not re.match(r"^[0-9A-Za-z+\-]{3,64}$", no):
        raise HTTPException(422, detail="رقم الحساب غير صالح")
    p.payout_method, p.bank_name = core.BANK_TEXT, name
    p.payout_account_no = no or None
    p.payout_holder = " ".join((holder or "").split())[:120] or p.payout_holder or p.full_name


@router.put("/{partner_id}/settings")
async def partner_settings(partner_id: str, body: PartnerSettingsIn, db: AsyncSession = Depends(get_db),
                           _=Depends(WRITE)):
    """The administration sets ONE marketer's payout limit and his bank."""
    from .partners import _clean_bank
    p = await _partner(db, partner_id, lock=True)
    changed = []
    if body.clear_min or (body.min_payout_usd is not None and body.min_payout_usd == 0):
        p.min_payout_usd = None
        changed.append("min")
    elif body.min_payout_usd is not None:
        p.min_payout_usd = config.money(body.min_payout_usd, "USD")
        changed.append("min")
    for field in ("rate_mobile", "rate_desktop"):
        v = getattr(body, field)
        if v is not None:
            setattr(p, field, None if v < 0 else v)
            changed.append("rate")
    if body.bank_name:
        _typed_bank(p, body.bank_name, body.account_no if body.account_no is not None else p.payout_account_no,
                    body.holder_name)
        await core.bank_account(db, p)
        await core.ensure_wallet(db, p.id, "USD")
        changed.append("bank")
    elif body.payout_method or body.account_no:
        try:
            bank = await _clean_bank(db, body.payout_method or p.payout_method or "", body.account_no or p.payout_account_no or "",
                                     body.holder_name if body.holder_name is not None else p.payout_holder, p.full_name)
        except core.PartnerError as exc:
            _err(exc)
        for k, v in bank.items():
            setattr(p, k, v)
        p.bank_name = None
        await core.bank_account(db, p)
        changed.append("bank")
    if body.agreement_expires_on is not None and body.agreement_expires_on != p.agreement_expires_on:
        p.agreement_expires_on = body.agreement_expires_on
        p.contract_alerts = None       # a renewed agreement starts its reminders again
        changed.append("agreement")
    if changed:
        cfg = await config.load(db)
        lim = core.effective_min_usd(cfg, p)
        bank = core.bank_label(p, cfg) or ""
        if "min" in changed:
            await notify.add(db, p, "settings_changed",
                             ar=("تم تحديث حد طلب الصرف", f"يمكنك طلب صرف مستحقاتك عند وصول رصيدك إلى {lim} دولار."),
                             en=("Payout limit updated", f"You can request a payout once your balance reaches {lim} USD."))
        if "rate" in changed:
            size = await core.team_size(db, p.id)
            rm = team._f(core.rate_of(cfg, p, "mobile", "business", size))
            rd = team._f(core.rate_of(cfg, p, "desktop", "desktop", size))
            await notify.add(db, p, "settings_changed",
                             ar=("تم تحديث نسبة عمولتك", f"اشتراك الجوال: {rm}% — اشتراك الكمبيوتر: {rd}%"),
                             en=("Your commission rate was updated", f"Phone subscription: {rm}% — Computer subscription: {rd}%"))
        if "bank" in changed:
            await notify.add(db, p, "settings_changed",
                             ar=("تم تحديث بنك الاستلام", f"{bank} — {p.payout_account_no or ''}".strip(" —")),
                             en=("Receiving bank updated", f"{bank} — {p.payout_account_no or ''}".strip(" —")))
        if "agreement" in changed:
            end = p.agreement_expires_on.isoformat()
            await notify.add(db, p, "settings_changed",
                             ar=("تم تحديث تاريخ اتفاقيتك", f"اتفاقيتك مع FYONA سارية حتى {end}."),
                             en=("Your agreement date was updated", f"Your agreement with FYONA runs until {end}."))
    await _commit(db)
    return ok({"partner": core.partner_view(p), "balances": await core.balances(db, p.id)})


class ApproveIn(BaseModel):
    reason: Optional[str] = Field(None, max_length=1000)
    # First approval (owner 17-12): the bank typed by the administration and
    # the agreement's end date; both kept when reactivating.
    bank_name: Optional[str] = Field(None, max_length=120)
    account_no: Optional[str] = Field(None, max_length=64)
    holder_name: Optional[str] = Field(None, max_length=120)
    agreement_expires_on: Optional[date] = None
    actor: Optional[str] = None


@router.post("/{partner_id}/approve")
async def approve_partner(partner_id: str, body: ApproveIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    if p.status == "approved":
        return ok(core.partner_view(p))
    first = p.approved_at is None
    # Owner 17-12d: one picture of the signed agreement is enough (it was two).
    # Owner 21-12b: the agreement is two pages now — both pictures are needed
    # (sign-ups made before that day keep the one picture they sent).
    need = 2 if (p.created_at and p.created_at >= TWO_PAGES_FROM) else 1
    if first and len([d for d in await documents_of(db, p.id) if d.slot in (1, 2)]) < need:
        raise HTTPException(409, detail="لم يرفع المسوق صورتي الاتفاقية بعد" if need == 2 else "لم يرفع المسوق صورة مستند الاتفاقية بعد")
    if body.bank_name:
        _typed_bank(p, body.bank_name, body.account_no, body.holder_name)
    elif not p.payout_method:
        raise HTTPException(422, detail="اكتب اسم البنك المخصص لهذا المسوق")
    if body.agreement_expires_on is not None:
        if body.agreement_expires_on <= core.now().date():
            raise HTTPException(422, detail="تاريخ انتهاء الاتفاقية يجب أن يكون بعد اليوم")
        if body.agreement_expires_on != p.agreement_expires_on:
            p.contract_alerts = None
        p.agreement_expires_on = body.agreement_expires_on
    elif not p.agreement_expires_on:
        raise HTTPException(422, detail="حدد تاريخ انتهاء الاتفاقية")
    if not p.code:
        p.code = await core.new_code(db)
    p.status, p.decided_at, p.decided_by = "approved", datetime.now(timezone.utc), body.actor
    p.approved_at = p.approved_at or p.decided_at
    p.suspend_reason = None
    await core.bank_account(db, p)
    # His bank opens in US dollars; other currencies join with their money.
    await core.ensure_wallet(db, p.id, "USD")
    await notify.add(db, p, "account_approved",
                     ar=("🎉 تم اعتماد حسابك كمسوق" if first else "تم تفعيل حسابك من جديد",
                         f"كودك التسويقي: {p.code} — شاركه مع عملائك عند الاشتراك."),
                     en=("🎉 You are now a FYONA partner" if first else "Your account is active again",
                         f"Your code: {p.code} — share it with customers when they subscribe."),
                     data={"code": p.code})
    if first:
        await db.flush()
        await team.joined(db, p)    # he typed a marketer's number: that marketer's team grows
    await _commit(db)
    return ok(core.partner_view(p))


@router.post("/{partner_id}/reject")
async def reject_partner(partner_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    if p.status != "pending":
        raise HTTPException(409, detail="يمكن رفض طلبات التسجيل قيد المراجعة فقط")
    p.status, p.decided_at, p.decided_by = "rejected", datetime.now(timezone.utc), body.actor
    p.reject_reason = (body.reason or "").strip()[:1000] or None
    await notify.add(db, p, "account_rejected",
                     ar=("لم يتم قبول طلب التسجيل", p.reject_reason or "يمكنك التواصل مع الدعم لمعرفة التفاصيل."),
                     en=("Your application was not accepted", p.reject_reason or "Contact support for details."))
    await _commit(db)
    return ok(core.partner_view(p))


@router.post("/{partner_id}/suspend")
async def suspend_partner(partner_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    p = await _partner(db, partner_id, lock=True)
    if p.status == "suspended":
        return ok(core.partner_view(p))
    if p.status != "approved":
        raise HTTPException(409, detail="يمكن إيقاف الحسابات المعتمدة فقط")
    p.status, p.decided_at, p.decided_by = "suspended", datetime.now(timezone.utc), body.actor
    p.suspend_reason = (body.reason or "").strip()[:1000] or None
    # The push goes out before the token is cut, so the phone still hears it.
    await notify.add(db, p, "account_suspended",
                     ar=("تم إيقاف حسابك", p.suspend_reason or "تواصل مع الإدارة لمعرفة التفاصيل."),
                     en=("Your account is suspended", p.suspend_reason or "Contact the administration."))
    p.token_version = int(p.token_version or 1) + 1
    await _commit(db)
    return ok(core.partner_view(p))


@router.post("/{partner_id}/reactivate")
async def reactivate_partner(partner_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db),
                             _=Depends(WRITE)):
    p = await _partner(db, partner_id)
    if p.status not in ("suspended", "rejected"):
        raise HTTPException(409, detail="الحساب ليس موقوفاً")
    return await approve_partner(partner_id, ApproveIn(reason=body.reason, actor=body.actor), db)


@router.post("/{partner_id}/delete")
async def delete_partner(partner_id: str, body: ReasonIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    """«حذف المسوق نهائياً»: he leaves every list; to come back he signs up
    from the start and uploads the agreement again."""
    p = await _partner(db, partner_id, lock=True)
    files = [d.file_name for d in await documents_of(db, p.id)]
    try:
        await core.delete_partner(db, p, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _err(exc)
    await _commit(db)
    for name in files:                      # his agreement pictures leave the disk too
        full = agreement_file(name)
        if full:
            try:
                os.remove(full)
            except OSError:
                logger.warning("partner agreement file not removed: %s", name)
    return ok({"deleted": True, "id": str(p.id)})
