"""Where a marketer works, and the merchants the administration sends him
(«طلبات التفعيل») — owner 21-12-2026.

* The marketer picks his country, his governorate and one or more areas.
* The administration finds the marketers of an area and sends one of them a
  merchant who wants the system activated.
* The marketer accepts it (in progress → done, or failed with the reason,
  which reaches the administration), or passes it to another marketer of the
  same area: it is then «منقول» for him and «منقول إليك» for the other.
"""
from __future__ import annotations

import json
from typing import Optional
from uuid import UUID

from sqlalchemy import delete, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import (Partner, PartnerArea, PartnerLead, PartnerLeadEvent,
                                                  PartnerLocationRequest)

from . import core, geo, notify

MAX_AREAS = 60
SYSTEMS = ("mobile", "desktop", "both")
SYSTEM_AR = {"mobile": "جوال", "desktop": "كمبيوتر", "both": "جوال وكمبيوتر"}
SYSTEM_EN = {"mobile": "Phone", "desktop": "Computer", "both": "Phone and computer"}
OPEN = ("new", "in_progress")


# ── the marketer's location ──

def _resolve(country: str, region_id: str, area_ids: list) -> tuple[dict, dict, list]:
    c = geo.country_of(country)
    if c is None:
        raise core.PartnerError("اختر الدولة", 422, "geo_country", "Choose the country")
    region = geo.region_of(c["code"], region_id)
    if region is None:
        raise core.PartnerError("اختر المحافظة", 422, "geo_region", "Choose the governorate")
    ids = list(dict.fromkeys(str(a) for a in (area_ids or [])))
    areas = [a for a in (geo.area_of(region, i) for i in ids) if a is not None]
    if geo.areas_total(region["id"]) and not areas:
        raise core.PartnerError("اختر منطقة واحدة على الأقل", 422, "geo_areas", "Choose at least one area")
    if len(areas) > MAX_AREAS:
        raise core.PartnerError(f"يمكن اختيار {MAX_AREAS} منطقة كحد أقصى", 422, "geo_areas_many",
                                f"At most {MAX_AREAS} areas can be chosen")
    return c, region, areas


async def _apply(db: AsyncSession, p: Partner, country: str, region: dict, areas: list) -> None:
    c = {"code": country}
    p.geo_country, p.geo_region = c["code"], region["id"]
    p.geo_region_ar, p.geo_region_en = region["ar"][:160], region["en"][:160]
    await db.execute(delete(PartnerArea).where(PartnerArea.partner_id == p.id))
    for a in areas:
        db.add(PartnerArea(partner_id=p.id, country=c["code"], region_id=region["id"], area_id=a["id"],
                           name_ar=a["ar"][:160], name_en=a["en"][:160]))
    await db.flush()


async def set_location(db: AsyncSession, p: Partner, country: str, region_id: str, area_ids: list) -> Optional[dict]:
    """His first choice is written at once. After that (owner 22-12) a change
    is only a request the administration approves or refuses: returns the
    request's view then, None when the place was written."""
    c, region, areas = _resolve(country, region_id, area_ids)
    if not p.geo_country:
        await _apply(db, p, c["code"], region, areas)
        return None
    now_ids = sorted(a["id"] for a in (await areas_of(db, [p.id]))[p.id])
    if p.geo_country == c["code"] and p.geo_region == region["id"] and now_ids == sorted(a["id"] for a in areas):
        raise core.PartnerError("لم تغيّر شيئاً في منطقتك", 409, "geo_same", "Nothing changed in your area")
    await db.execute(delete(PartnerLocationRequest).where(PartnerLocationRequest.partner_id == p.id,
                                                          PartnerLocationRequest.status == "pending"))
    req = PartnerLocationRequest(partner_id=p.id, country=c["code"], region_id=region["id"],
                                 region_ar=region["ar"][:160], region_en=region["en"][:160],
                                 areas=json.dumps([{"id": a["id"], "ar": a["ar"][:160], "en": a["en"][:160]}
                                                   for a in areas], ensure_ascii=False),
                                 status="pending")
    db.add(req)
    await db.flush()
    return location_request_view(req)


def location_request_view(r: PartnerLocationRequest) -> dict:
    c = geo.country_of(r.country) or {"code": r.country, "ar": r.country, "en": r.country}
    return {"id": str(r.id), "partner_id": str(r.partner_id), "status": r.status, "note": r.note,
            "country": {"code": c["code"], "ar": c["ar"], "en": c["en"]},
            "region": {"id": r.region_id, "ar": r.region_ar, "en": r.region_en},
            "areas": json.loads(r.areas or "[]"), "decided_by": r.decided_by,
            "created_at": r.created_at.isoformat() if r.created_at else None,
            "decided_at": r.decided_at.isoformat() if r.decided_at else None}


async def location_request_of(db: AsyncSession, partner_id) -> Optional[dict]:
    """The marketer's latest request to change his place (waiting, or the
    refusal he has not replaced yet)."""
    r = (await db.execute(select(PartnerLocationRequest).where(PartnerLocationRequest.partner_id == partner_id)
                          .order_by(PartnerLocationRequest.created_at.desc()).limit(1))).scalar_one_or_none()
    if r is None or r.status == "approved":
        return None
    return location_request_view(r)


async def decide_location_request(db: AsyncSession, request_id: str, *, approve: bool, note: Optional[str],
                                  actor: Optional[str]) -> tuple[PartnerLocationRequest, Partner]:
    try:
        rid = UUID(str(request_id))
    except ValueError:
        raise core.PartnerError("الطلب غير موجود", 404, "geo_request", "Request not found")
    r = (await db.execute(select(PartnerLocationRequest).where(PartnerLocationRequest.id == rid)
                          .with_for_update())).scalar_one_or_none()
    if r is None:
        raise core.PartnerError("الطلب غير موجود", 404, "geo_request", "Request not found")
    p = await core.lock_partner(db, r.partner_id)
    if r.status != "pending":
        raise core.PartnerError("تم البت في هذا الطلب من قبل", 409, "geo_request_done", "This request is already decided")
    r.decided_at, r.decided_by = core.now(), actor
    r.note = " ".join((note or "").split())[:500] or None
    if approve:
        r.status = "approved"
        await _apply(db, p, r.country, {"id": r.region_id, "ar": r.region_ar or "", "en": r.region_en or ""},
                     json.loads(r.areas or "[]"))
        await notify.add(db, p, "location_approved",
                         ar=("✅ تمت الموافقة على تغيير منطقتك", f"منطقتك الآن: {r.region_ar}."),
                         en=("✅ Your area change is approved", f"Your area is now: {r.region_en}."),
                         data={"request_id": str(r.id)})
    else:
        r.status = "rejected"
        await notify.add(db, p, "location_rejected",
                         ar=("لم تتم الموافقة على تغيير منطقتك", r.note or "بقيت منطقتك كما هي. تواصل مع الإدارة للتفاصيل."),
                         en=("Your area change was not approved", r.note or "Your area stays as it is. Contact the administration."),
                         data={"request_id": str(r.id)})
    await db.flush()
    return r, p


async def areas_of(db: AsyncSession, partner_ids) -> dict:
    ids = list(partner_ids)
    out: dict = {i: [] for i in ids}
    if ids:
        for a in (await db.execute(select(PartnerArea).where(PartnerArea.partner_id.in_(ids))
                                   .order_by(PartnerArea.name_ar))).scalars().all():
            out[a.partner_id].append({"id": a.area_id, "ar": a.name_ar, "en": a.name_en})
    return out


def location_view(p: Partner, areas: Optional[list] = None) -> Optional[dict]:
    if not p.geo_country:
        return None
    c = geo.country_of(p.geo_country) or {"code": p.geo_country, "ar": p.geo_country, "en": p.geo_country}
    return {"country": {"code": c["code"], "ar": c["ar"], "en": c["en"]},
            "region": {"id": p.geo_region, "ar": p.geo_region_ar, "en": p.geo_region_en},
            "areas": areas or []}


async def location_of(db: AsyncSession, p: Partner) -> Optional[dict]:
    if not p.geo_country:
        return None
    return location_view(p, (await areas_of(db, [p.id]))[p.id])


def in_area(country: Optional[str] = None, region_id: Optional[str] = None, area_id: Optional[str] = None,
            text: Optional[str] = None) -> list:
    """SQL conditions: marketers who cover this place."""
    conds = []
    if country:
        conds.append(Partner.geo_country == country.strip().upper())
    if region_id:
        conds.append(Partner.geo_region == region_id)
    if area_id:
        conds.append(Partner.id.in_(select(PartnerArea.partner_id).where(PartnerArea.area_id == area_id)))
    if text and text.strip():
        conds.append(place_like(text))
    return conds


_HAMZA = ("أإآٱةىؤئ", "ااااهيوي")


def folded(column):
    """SQL: a name without hamza, «ة» as «ه» — the way people type it."""
    return func.translate(func.lower(func.coalesce(column, "")), *_HAMZA)


def place_like(text: str):
    """Marketers whose country, governorate or one of their areas holds the
    typed letters (owner 22-12: «امانه العاصمه» finds «أمانة العاصمة», from
    the first letters)."""
    f = geo.fold(text)[:60]
    like = f"%{f}%"
    codes = [c["code"] for c in geo.countries() if f in geo.fold(c["en"]) or f in geo.fold(c["ar"])][:40]
    return or_(folded(Partner.geo_region_ar).like(like), folded(Partner.geo_region_en).like(like),
               Partner.geo_country.in_(codes or ["--"]),
               Partner.id.in_(select(PartnerArea.partner_id).where(
                   or_(folded(PartnerArea.name_ar).like(like), folded(PartnerArea.name_en).like(like)))))


# ── activation requests ──

def _place(lead: PartnerLead, en: bool = False) -> str:
    parts = ([lead.area_en, lead.region_en, lead.country_en] if en else [lead.area_ar, lead.region_ar, lead.country_ar])
    return (", " if en else "، ").join(x for x in parts if x)


def lead_view(lead: PartnerLead, *, viewer=None, names: Optional[dict] = None, admin: bool = False) -> dict:
    """A request as its reader sees it. For a marketer who passed it on it is
    «transferred» whatever happened to it afterwards."""
    names = names or {}
    mine = viewer is None or lead.partner_id == viewer
    v = {
        "id": str(lead.id), "ref_no": lead.ref_no,
        "status": lead.status if mine else "transferred",
        "merchant_name": lead.merchant_name, "merchant_phone": lead.merchant_phone,
        "country": {"code": lead.country, "ar": lead.country_ar, "en": lead.country_en},
        "region": {"id": lead.region_id, "ar": lead.region_ar, "en": lead.region_en},
        "area": {"id": lead.area_id, "ar": lead.area_ar, "en": lead.area_en} if lead.area_id else None,
        "address_note": lead.address_note, "address_ar": _place(lead), "address_en": _place(lead, True),
        "system": lead.system, "system_ar": SYSTEM_AR.get(lead.system or ""), "system_en": SYSTEM_EN.get(lead.system or ""),
        "fail_reason": lead.fail_reason if (mine or admin) else None,
        "transfers": int(lead.transfers or 0),
        "created_at": lead.created_at.isoformat() if lead.created_at else None,
        "updated_at": lead.updated_at.isoformat() if lead.updated_at else None,
    }
    who = names.get(lead.partner_id)
    if admin:
        v["partner"] = who
        v["created_by"] = lead.created_by
        v["note_seen"] = lead.note_seen_at is not None
    if mine and lead.from_partner_id:
        v["transferred_to_me"] = True
        v["from_partner"] = names.get(lead.from_partner_id)
    elif not mine:
        v["to_partner"] = who
    return v


async def people(db: AsyncSession, ids) -> dict:
    ids = [i for i in set(ids) if i]
    if not ids:
        return {}
    rows = (await db.execute(select(Partner).where(Partner.id.in_(ids)))).scalars().all()
    return {p.id: {"id": str(p.id), "full_name": p.full_name, "phone": p.phone_e164, "code": p.code} for p in rows}


async def views(db: AsyncSession, rows, *, viewer=None, admin: bool = False) -> list[dict]:
    ids = set()
    for r in rows:
        ids.update((r.partner_id, r.from_partner_id))
    names = await people(db, ids)
    return [lead_view(r, viewer=viewer, names=names, admin=admin) for r in rows]


async def _event(db: AsyncSession, lead: PartnerLead, action: str, *, partner_id=None, to=None, note=None) -> None:
    db.add(PartnerLeadEvent(lead_id=lead.id, partner_id=partner_id, to_partner_id=to, action=action, note=note))


async def create(db: AsyncSession, p: Partner, *, merchant_name: str, merchant_phone: str, country: str,
                 region_id: str, area_id: Optional[str], address_note: Optional[str], system: Optional[str],
                 idem_key: Optional[str], actor: Optional[str]) -> PartnerLead:
    if p.status != "approved":
        raise core.PartnerError("طلبات التفعيل للمسوقين المعتمدين فقط", 409, "partner_inactive",
                                "Activation requests go to approved marketers only")
    key = (idem_key or "").strip()[:80] or None
    if key:
        old = (await db.execute(select(PartnerLead).where(PartnerLead.idem_key == key))).scalar_one_or_none()
        if old is not None:
            return old
    name = " ".join((merchant_name or "").split())[:160]
    phone = "".join(ch for ch in (merchant_phone or "") if ch.isdigit() or ch == "+")[:32]
    if len(name) < 2:
        raise core.PartnerError("اكتب اسم التاجر", 422, "lead_name", "Type the merchant's name")
    if len(phone.lstrip("+")) < 6:
        raise core.PartnerError("اكتب رقم التاجر", 422, "lead_phone", "Type the merchant's number")
    c = geo.country_of(country)
    region = geo.region_of(c["code"], region_id) if c else None
    if c is None or region is None:
        raise core.PartnerError("اختر دولة التاجر ومحافظته", 422, "lead_address", "Choose the merchant's country and governorate")
    area = geo.area_of(region, area_id) if area_id else None
    if area_id and area is None:
        raise core.PartnerError("المنطقة غير معروفة", 422, "lead_area", "Unknown area")
    if system and system not in SYSTEMS:
        raise core.PartnerError("نوع النظام غير معروف", 422, "lead_system", "Unknown system type")
    lead = PartnerLead(
        ref_no=await core.new_ref(db, PartnerLead.ref_no, "AR"), partner_id=p.id, merchant_name=name,
        merchant_phone=phone, country=c["code"], region_id=region["id"], area_id=area["id"] if area else None,
        country_ar=c["ar"], country_en=c["en"], region_ar=region["ar"][:160], region_en=region["en"][:160],
        area_ar=area["ar"][:160] if area else None, area_en=area["en"][:160] if area else None,
        address_note=" ".join((address_note or "").split())[:300] or None, system=system or None,
        status="new", created_by=actor, idem_key=key)
    db.add(lead)
    await db.flush()
    await _event(db, lead, "sent", to=p.id, note=actor)
    await notify.add(db, p, "lead_new",
                     ar=("📍 طلب تفعيل نظام جديد", f"التاجر: {name} — {_place(lead)}. افتح «طلبات التفعيل» للقبول."),
                     en=("📍 New activation request", f"Merchant: {name} — {_place(lead, True)}. Open «Activation requests»."),
                     data={"lead_id": str(lead.id), "ref_no": lead.ref_no})
    return lead


async def mine(db: AsyncSession, p: Partner, lead_id: str, *, lock: bool = False, holder: bool = True) -> PartnerLead:
    cond = PartnerLead.ref_no == str(lead_id).upper()
    try:
        cond = or_(cond, PartnerLead.id == UUID(str(lead_id)))
    except ValueError:
        pass
    q = select(PartnerLead).where(cond)
    if lock:
        q = q.with_for_update()
    lead = (await db.execute(q)).scalar_one_or_none()
    if lead is not None and lead.partner_id != p.id:
        passed = None if holder else (await db.execute(select(PartnerLeadEvent.id).where(
            PartnerLeadEvent.lead_id == lead.id, PartnerLeadEvent.partner_id == p.id,
            PartnerLeadEvent.action == "transferred").limit(1))).first()
        if passed is None:
            lead = None
    if lead is None:
        raise core.PartnerError("الطلب غير موجود", 404, "lead_not_found", "Request not found")
    return lead


def visible_to(pid):
    """Requests he holds + requests he passed to someone else."""
    return or_(PartnerLead.partner_id == pid,
               PartnerLead.id.in_(select(PartnerLeadEvent.lead_id).where(
                   PartnerLeadEvent.partner_id == pid, PartnerLeadEvent.action == "transferred")))


# ── the administration's «طلبات التفعيل» section (owner 22-12b) ──

# The filters of the section, by what happened to the request.
ADMIN_TABS = ("open", "new", "in_progress", "done", "failed", "returned", "transferred")


def admin_tab(tab: Optional[str]) -> list:
    if tab == "open":
        return [PartnerLead.status.in_(OPEN)]
    if tab == "transferred":
        return [PartnerLead.transfers > 0]
    if tab in ("new", "in_progress", "done", "failed", "returned"):
        return [PartnerLead.status == tab]
    return []


def lead_like(text: str):
    """The merchant's name or number, the request's number or its place."""
    f = geo.fold(text)[:60]
    like, raw = f"%{f}%", f"%{text.strip()[:60]}%"
    return or_(folded(PartnerLead.merchant_name).like(like), PartnerLead.merchant_phone.ilike(raw),
               PartnerLead.ref_no.ilike(raw), folded(PartnerLead.region_ar).like(like),
               folded(PartnerLead.area_ar).like(like), folded(PartnerLead.country_ar).like(like),
               folded(PartnerLead.region_en).like(like), folded(PartnerLead.area_en).like(like))


async def admin_counts(db: AsyncSession, *conds) -> dict:
    rows = dict((await db.execute(select(PartnerLead.status, func.count()).where(*conds)
                                  .group_by(PartnerLead.status))).all())
    moved = (await db.execute(select(func.count()).where(PartnerLead.transfers > 0, *conds))).scalar() or 0
    out = {k: int(rows.get(k, 0)) for k in ("new", "in_progress", "done", "failed", "returned")}
    out["open"] = out["new"] + out["in_progress"]
    out["transferred"] = int(moved)
    out["all"] = sum(int(n) for n in rows.values())
    return out


async def nearest(db: AsyncSession, country: str, region_id: Optional[str], area_id: Optional[str],
                  limit: int = 40) -> list[dict]:
    """The approved marketers closest to a merchant's address: those who
    cover his area first, then the rest of his governorate, then the rest
    of his country. Among equals, the one with fewer requests in hand."""
    code = (country or "").strip().upper()
    rows = (await db.execute(select(Partner).where(Partner.status == "approved", Partner.geo_country == code)
                             .limit(2000))).scalars().all()
    if not rows:
        return []
    ids = [p.id for p in rows]
    places = await areas_of(db, ids)
    busy = dict((await db.execute(select(PartnerLead.partner_id, func.count()).where(
        PartnerLead.partner_id.in_(ids), PartnerLead.status.in_(OPEN)).group_by(PartnerLead.partner_id))).all())
    done = dict((await db.execute(select(PartnerLead.partner_id, func.count()).where(
        PartnerLead.partner_id.in_(ids), PartnerLead.status == "done").group_by(PartnerLead.partner_id))).all())
    out = []
    for p in rows:
        mine = places.get(p.id) or []
        same_region = bool(region_id) and p.geo_region == region_id
        covers = same_region and bool(area_id) and any(a["id"] == area_id for a in mine)
        rank = 0 if covers else 1 if same_region else 2
        out.append({"id": str(p.id), "full_name": p.full_name, "phone": p.phone_e164, "code": p.code,
                    "rank": rank, "near": ("area", "region", "country")[rank],
                    "location": location_view(p, mine), "open_leads": int(busy.get(p.id, 0)),
                    "done_leads": int(done.get(p.id, 0))})
    out.sort(key=lambda x: (x["rank"], x["open_leads"], -x["done_leads"], x["full_name"] or ""))
    return out[:limit]


# What the marketers did with the requests — the administration hears of
# each step (failed / returned are its «ملاحظات الفشل»).
FEED_ACTIONS = ("accepted", "transferred", "done")


async def events_since(db: AsyncSession, after, limit: int = 200) -> list[dict]:
    rows = (await db.execute(select(PartnerLeadEvent, PartnerLead)
                             .join(PartnerLead, PartnerLead.id == PartnerLeadEvent.lead_id)
                             .where(PartnerLeadEvent.action.in_(FEED_ACTIONS), PartnerLeadEvent.created_at > after)
                             .order_by(PartnerLeadEvent.created_at).limit(limit))).all()
    names = await people(db, [x for e, _l in rows for x in (e.partner_id, e.to_partner_id)])
    return [{"id": str(e.id), "action": e.action, "at": e.created_at.isoformat(),
             "by": names.get(e.partner_id), "to": names.get(e.to_partner_id),
             "lead": {"id": str(l.id), "ref_no": l.ref_no, "merchant_name": l.merchant_name,
                      "merchant_phone": l.merchant_phone, "address_ar": _place(l), "status": l.status}}
            for e, l in rows]


async def accept(db: AsyncSession, p: Partner, lead: PartnerLead) -> None:
    if lead.status == "in_progress":
        return
    if lead.status != "new":
        raise core.PartnerError("لا يمكن قبول هذا الطلب", 409, "lead_state", "This request cannot be accepted")
    lead.status = "in_progress"
    await _event(db, lead, "accepted", partner_id=p.id)


async def finish(db: AsyncSession, p: Partner, lead: PartnerLead, status: str, reason: Optional[str]) -> None:
    if lead.status == status:
        return
    if lead.status != "in_progress":
        raise core.PartnerError("اقبل الطلب أولاً", 409, "lead_state", "Accept the request first")
    note = " ".join((reason or "").split())[:1000]
    if status == "failed" and len(note) < 3:
        raise core.PartnerError("اكتب سبب فشل التنفيذ", 422, "lead_reason", "Write why it failed")
    lead.status, lead.decided_at = status, core.now()
    lead.fail_reason = note if status == "failed" else None
    lead.note_seen_at = None
    await _event(db, lead, status, partner_id=p.id, note=note or None)


async def candidates(db: AsyncSession, p: Partner, lead: PartnerLead) -> list[dict]:
    """Other approved marketers of the merchant's area (then of his governorate)."""
    base = [Partner.status == "approved", Partner.id != p.id]
    passed = {x for (x,) in (await db.execute(select(PartnerLeadEvent.partner_id).where(
        PartnerLeadEvent.lead_id == lead.id, PartnerLeadEvent.action.in_(("transferred", "returned"))))).all()}
    near: list[Partner] = []
    if lead.area_id:
        near = list((await db.execute(select(Partner).where(*base, *in_area(area_id=lead.area_id))
                                      .order_by(Partner.full_name).limit(60))).scalars().all())
    same = list((await db.execute(select(Partner).where(*base, Partner.geo_region == lead.region_id)
                                  .order_by(Partner.full_name).limit(120))).scalars().all())
    seen, rows = set(), []
    for group, exact in ((near, True), (same, False)):
        for x in group:
            if x.id in seen or x.id in passed:
                continue
            seen.add(x.id)
            rows.append((x, exact))
    areas = await areas_of(db, [x.id for x, _ in rows])
    return [{"id": str(x.id), "full_name": x.full_name, "phone": x.phone_e164, "code": x.code,
             "same_area": exact, "location": location_view(x, areas.get(x.id))} for x, exact in rows]


async def transfer(db: AsyncSession, p: Partner, lead: PartnerLead, to_id: str) -> Partner:
    if lead.status not in OPEN:
        raise core.PartnerError("لا يمكن نقل هذا الطلب", 409, "lead_state", "This request cannot be transferred")
    ok_ids = {c["id"] for c in await candidates(db, p, lead)}
    if str(to_id) not in ok_ids:
        raise core.PartnerError("اختر مسوقاً من نفس المنطقة", 422, "lead_target", "Choose a marketer of the same area")
    other = await db.get(Partner, UUID(str(to_id)))
    await _event(db, lead, "transferred", partner_id=p.id, to=other.id)
    lead.partner_id, lead.from_partner_id = other.id, p.id
    lead.status, lead.transfers = "new", int(lead.transfers or 0) + 1
    await notify.add(db, other, "lead_transfer",
                     ar=("📍 طلب تفعيل منقول إليك", f"نقل إليك {p.full_name} طلب التاجر {lead.merchant_name} — {_place(lead)}."),
                     en=("📍 An activation request was passed to you",
                         f"{p.full_name} passed you the merchant {lead.merchant_name} — {_place(lead, True)}."),
                     data={"lead_id": str(lead.id), "ref_no": lead.ref_no})
    return other


async def give_back(db: AsyncSession, p: Partner, lead: PartnerLead, reason: Optional[str]) -> None:
    """No other marketer covers the area: the request returns to the administration."""
    if lead.status not in OPEN:
        raise core.PartnerError("لا يمكن إرجاع هذا الطلب", 409, "lead_state", "This request cannot be returned")
    if await candidates(db, p, lead):
        raise core.PartnerError("يوجد مسوقون في نفس المنطقة — انقل الطلب إلى أحدهم", 409, "lead_has_candidates",
                                "There are marketers in this area — pass the request to one of them")
    note = " ".join((reason or "").split())[:1000] or "لا يوجد مسوق آخر في المنطقة"
    lead.status, lead.fail_reason, lead.decided_at, lead.note_seen_at = "returned", note, core.now(), None
    await _event(db, lead, "returned", partner_id=p.id, note=note)


async def counts(db: AsyncSession, pid) -> dict:
    rows = dict((await db.execute(select(PartnerLead.status, func.count()).where(PartnerLead.partner_id == pid)
                                  .group_by(PartnerLead.status))).all())
    return {"new": int(rows.get("new", 0)), "in_progress": int(rows.get("in_progress", 0))}
