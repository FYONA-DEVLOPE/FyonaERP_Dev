"""FYONA Partners app API (`/api/v1/partners/...`) — owner 16-12-2026.

The marketers' app talks ONLY to these routes, with its own tokens
(`type = partner_access`), which no other route accepts. A marketer reads
their own data only; every amount comes from the server.

Also here: the customer app's code check (`/partners/codes/{code}/check`,
customer token) used by the «كود المسوق» field before paying.
"""
from __future__ import annotations

import re

import json
import os
import uuid as uuid_lib
from datetime import date, datetime, time, timedelta, timezone
from decimal import Decimal
from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, Query, Request, UploadFile
from fastapi.responses import FileResponse
from app.core.jwt_compat import ExpiredSignatureError, JWTError, jwt
from pydantic import BaseModel, Field
from sqlalchemy import and_, func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user_uuid
from app.api.responses import ok
from app.core.config import settings
from app.core.database import get_db
from app.core.logging import get_logger
from app.core.rate_limiter import RateLimiter
from app.core.security import hash_password, verify_password
from app.domain.entities.partner_entities import (Partner, PartnerDevice, PartnerDocument, PartnerLead,
                                                  PartnerNotification, PartnerPayout, PartnerReferral)
from app.domain.services import auth2_service as a2
from app.domain.services.auth2_service import AuthError
from app.domain.services.otp import engine
from app.domain.services.otp.engine import OtpError
from app.domain.services.partners import centre, config, core, geo, leads, notify, sara, team
from app.domain.services import sara_shots, tutorials

logger = get_logger("partners_api")
router = APIRouter(prefix="/partners", tags=["FYONA Partners"])

ACCESS_MINUTES = 60 * 24
REFRESH_DAYS = 120
_login_limiter = RateLimiter(requests=8, window_seconds=900, key_prefix="rl_partner_login")
_ip_limiter = RateLimiter(requests=40, window_seconds=900, key_prefix="rl_partner_ip")
_otp_limiter = RateLimiter(requests=6, window_seconds=3600, key_prefix="rl_partner_otp")
# Live check of a typed code: enough for typing, not for guessing codes.
_code_limiter = RateLimiter(requests=30, window_seconds=900, key_prefix="rl_partner_code")
VISIBLE = ("pending_review", "approved", "rejected", "refunded")


# ── helpers ──

def _fail(exc: Exception):
    if isinstance(exc, core.PartnerError):
        raise HTTPException(status_code=exc.status, detail={"code": exc.code, "message_ar": exc.message,
                                                            "message_en": exc.en})
    if isinstance(exc, (AuthError, OtpError)):
        raise HTTPException(status_code=exc.status, detail=exc.detail())
    raise exc


def _ip(request: Request) -> str:
    return (request.client.host if request.client else None) or "unknown"


def _tokens(p: Partner) -> dict:
    now = datetime.now(timezone.utc)
    base = {"sub": str(p.id), "tv": int(p.token_version or 1), "iat": now}
    access = jwt.encode({**base, "type": "partner_access", "exp": now + timedelta(minutes=ACCESS_MINUTES),
                         "jti": uuid_lib.uuid4().hex}, settings.JWT_SECRET_KEY, algorithm=settings.JWT_ALGORITHM)
    refresh = jwt.encode({**base, "type": "partner_refresh", "exp": now + timedelta(days=REFRESH_DAYS),
                          "jti": uuid_lib.uuid4().hex}, settings.JWT_SECRET_KEY, algorithm=settings.JWT_ALGORITHM)
    return {"access_token": access, "refresh_token": refresh, "expires_in": ACCESS_MINUTES * 60,
            "partner": core.partner_view(p)}


def _decode(token: str, kind: str) -> dict:
    try:
        data = jwt.decode(token, settings.JWT_SECRET_KEY, algorithms=[settings.JWT_ALGORITHM])
    except ExpiredSignatureError:
        raise HTTPException(401, detail={"code": "token_expired", "message_ar": "انتهت الجلسة",
                                         "message_en": "Session expired"})
    except JWTError:
        raise HTTPException(401, detail={"code": "token_invalid", "message_ar": "جلسة غير صالحة",
                                         "message_en": "Invalid session"})
    if data.get("type") != kind:
        raise HTTPException(401, detail={"code": "token_invalid", "message_ar": "جلسة غير صالحة",
                                         "message_en": "Invalid session"})
    return data


async def _load(db: AsyncSession, data: dict) -> Partner:
    try:
        pid = UUID(str(data.get("sub")))
    except ValueError:
        raise HTTPException(401, detail="جلسة غير صالحة")
    p = await db.get(Partner, pid)
    if p is None or p.status == "deleted" or int(data.get("tv") or 0) != int(p.token_version or 1):
        raise HTTPException(401, detail={"code": "token_revoked", "message_ar": "سجّل الدخول من جديد",
                                         "message_en": "Please sign in again"})
    return p


async def current_partner(authorization: Optional[str] = Header(None),
                          db: AsyncSession = Depends(get_db)) -> Partner:
    """Any signed-in marketer (also pending/rejected: they see their state)."""
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, detail="Not authenticated")
    p = await _load(db, _decode(authorization.split(" ", 1)[1].strip(), "partner_access"))
    if p.status == "suspended":
        raise HTTPException(403, detail={"code": "partner_suspended",
                                         "message_ar": "تم إيقاف حسابك" + (f": {p.suspend_reason}" if p.suspend_reason else ""),
                                         "message_en": "Your account is suspended" + (f": {p.suspend_reason}" if p.suspend_reason else "")})
    return p


async def approved_partner(p: Partner = Depends(current_partner)) -> Partner:
    if p.status != "approved":
        raise HTTPException(403, detail={"code": "partner_not_approved",
                                         "message_ar": "حسابك بانتظار موافقة الإدارة",
                                         "message_en": "Your account is waiting for approval"})
    return p


def _day_range(d_from: Optional[date], d_to: Optional[date]):
    start = datetime.combine(d_from, time.min, tzinfo=timezone.utc) if d_from else None
    end = datetime.combine(d_to + timedelta(days=1), time.min, tzinfo=timezone.utc) if d_to else None
    return start, end


# ── sign-up / sign-in ──

class DeviceIn(BaseModel):
    token: Optional[str] = Field(None, max_length=512)
    platform: Optional[str] = Field(None, max_length=16)


class RegisterStartIn(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=120)
    phone: str = Field(..., min_length=6, max_length=20)
    password: str = Field(..., min_length=8, max_length=128)
    locale: str = Field("ar", max_length=8)
    idempotency_key: Optional[str] = Field(None, max_length=80)
    # Owner 17-12: the bank is typed by the administration when it approves
    # the marketer; older builds still send one (kept when valid).
    payout_method: Optional[str] = Field(None, max_length=32)
    account_no: Optional[str] = Field(None, max_length=64)
    holder_name: Optional[str] = Field(None, max_length=120)


_ACCOUNT_NO = re.compile(r"^[0-9A-Za-z+\-]{3,64}$")


async def _clean_bank(db: AsyncSession, method: str, account_no: str, holder: Optional[str], fallback: str) -> dict:
    cfg = await config.load(db)
    m = config.method(cfg, (method or "").strip().lower())
    if m is None or not m.get("enabled", True):
        raise core.PartnerError("اختر بنك الاستلام (جيب أو الكريمي)", 400, "bank_required",
                                "Choose your receiving bank (Jaib or Al-Kuraimi)")
    no = "".join((account_no or "").split())
    if not _ACCOUNT_NO.match(no):
        raise core.PartnerError("رقم الحساب غير صالح", 400, "bad_account_no", "Invalid account number")
    name = " ".join((holder or "").split())[:120] or fallback
    return {"payout_method": m["id"], "payout_account_no": no, "payout_holder": name}


class VerifyIn(BaseModel):
    challenge_id: str
    code: str = Field(..., min_length=4, max_length=8)
    new_password: Optional[str] = Field(None, min_length=8, max_length=128)


class ResendIn(BaseModel):
    challenge_id: str
    channel: Optional[str] = None


class LoginIn(BaseModel):
    phone: str = Field(..., min_length=6, max_length=20)
    password: str = Field(..., min_length=1, max_length=128)


class PhoneIn(BaseModel):
    phone: str = Field(..., min_length=6, max_length=20)
    locale: str = Field("ar", max_length=8)


class RefreshIn(BaseModel):
    refresh_token: str


def _start_view(view: dict) -> dict:
    return {k: view.get(k) for k in ("challenge_id", "channel", "status", "resend_after",
                                     "expires_in", "can_request_sms")}


async def _otp_started(db: AsyncSession, ch) -> dict:
    view = await engine.status_view(db, ch)
    await db.commit()
    engine.kick(ch.id)
    return _start_view(view)


@router.post("/auth/register/start")
async def register_start(body: RegisterStartIn, request: Request, db: AsyncSession = Depends(get_db)):
    try:
        cfg = await config.load(db)
        if not cfg.get("registration_open", True):
            raise core.PartnerError("التسجيل كمسوق متوقف حالياً", 403, "registration_closed",
                                    "Marketer sign-up is closed right now")
        name = a2.check_name(body.full_name)
        a2.check_password_policy(body.password)
        info = a2.normalize(body.phone)
        try:
            await _otp_limiter.check(f"{info.e164}")
            await _ip_limiter.check(_ip(request))
        except HTTPException:
            raise AuthError("rate_limited", 429, retry_after=900)
        if (await db.execute(select(Partner.id).where(Partner.phone_e164 == info.e164))).first():
            raise core.PartnerError("هذا الرقم مسجل كمسوق — سجّل الدخول", 409, "phone_taken",
                                    "This number is already registered — sign in")
        bank = (await _clean_bank(db, body.payout_method, body.account_no or "", body.holder_name, name)
                if body.payout_method else {})
        ch = await engine.start(
            db, purpose="partner_signup", phone_e164=info.e164, locale=body.locale or "ar",
            ip=_ip(request), idempotency_key=body.idempotency_key, country=info.country,
            payload={"kind": "partner_register", "full_name": name,
                     "password_hash": hash_password(body.password), "locale": (body.locale or "ar")[:8],
                     "bank": bank})
        return ok(await _otp_started(db, ch))
    except (core.PartnerError, AuthError, OtpError) as exc:
        _fail(exc)


async def _peek(db: AsyncSession, challenge_id: str, purpose: str, kind: str) -> dict:
    from app.domain.services.otp.secrets_box import decrypt_json  # same box as auth v2
    ch = await engine.get(db, challenge_id)
    if ch is None or ch.purpose != purpose:
        raise OtpError("otp_not_found", 404)
    payload = decrypt_json(ch.payload_enc) if ch.payload_enc else None
    if not payload or payload.get("kind") != kind:
        raise OtpError("otp_not_found", 404)
    return payload


@router.post("/auth/register/verify")
async def register_verify(body: VerifyIn, db: AsyncSession = Depends(get_db)):
    try:
        await _peek(db, body.challenge_id, "partner_signup", "partner_register")
        _ch, payload, phone = await engine.verify(db, body.challenge_id, body.code,
                                                  purposes={"partner_signup"})
        info = a2.normalize(phone)
        if (await db.execute(select(Partner.id).where(Partner.phone_e164 == info.e164))).first():
            raise core.PartnerError("هذا الرقم مسجل كمسوق — سجّل الدخول", 409, "phone_taken",
                                    "This number is already registered — sign in")
        bank = payload.get("bank") or {}
        p = Partner(full_name=payload["full_name"], phone_e164=info.e164,
                    password_hash=payload["password_hash"], locale=payload.get("locale") or "ar",
                    status="pending", payout_method=bank.get("payout_method"),
                    payout_account_no=bank.get("payout_account_no"), payout_holder=bank.get("payout_holder"),
                    display_currency="USD")
        db.add(p)
        await db.flush()
        if p.payout_method:
            await core.bank_account(db, p)
        await db.commit()
        logger.info("partner_registered", partner_id=str(p.id))
        return ok(_tokens(p))
    except (core.PartnerError, AuthError, OtpError) as exc:
        _fail(exc)


@router.post("/auth/otp/resend")
async def otp_resend(body: ResendIn, db: AsyncSession = Depends(get_db)):
    ch = await engine.get(db, body.challenge_id, lock=True)
    if ch is None or ch.purpose not in ("partner_signup", "partner_reset"):
        _fail(OtpError("otp_not_found", 404))
    try:
        ch = await engine.resend(db, ch, body.channel)
        return ok(await _otp_started(db, ch))
    except (AuthError, OtpError) as exc:
        _fail(exc)


@router.post("/auth/otp/status")
async def otp_status(body: ResendIn, db: AsyncSession = Depends(get_db)):
    ch = await engine.get(db, body.challenge_id)
    if ch is None or ch.purpose not in ("partner_signup", "partner_reset"):
        _fail(OtpError("otp_not_found", 404))
    return ok(_start_view(await engine.status_view(db, ch)))


@router.post("/auth/login")
async def login(body: LoginIn, request: Request, db: AsyncSession = Depends(get_db)):
    try:
        info = a2.normalize(body.phone)
        try:
            await _login_limiter.check(info.e164)
            await _ip_limiter.check(_ip(request))
        except HTTPException:
            raise AuthError("rate_limited", 429, retry_after=900)
        p = (await db.execute(select(Partner).where(Partner.phone_e164 == info.e164))).scalar_one_or_none()
        if p is None or not verify_password(body.password, p.password_hash):
            raise core.PartnerError("رقم الهاتف أو كلمة المرور غير صحيحة", 401, "bad_credentials",
                                    "Wrong phone number or password")
        if p.status == "suspended":
            why = f": {p.suspend_reason}" if p.suspend_reason else ""
            raise core.PartnerError("تم إيقاف حسابك" + why, 403, "partner_suspended", "Your account is suspended" + why)
        p.last_seen_at = datetime.now(timezone.utc)
        await db.commit()
        return ok(_tokens(p))
    except (core.PartnerError, AuthError) as exc:
        _fail(exc)


@router.post("/auth/password/start")
async def password_start(body: PhoneIn, request: Request, db: AsyncSession = Depends(get_db)):
    try:
        info = a2.normalize(body.phone)
        try:
            await _otp_limiter.check(f"reset:{info.e164}")
            await _ip_limiter.check(_ip(request))
        except HTTPException:
            raise AuthError("rate_limited", 429, retry_after=900)
        p = (await db.execute(select(Partner).where(Partner.phone_e164 == info.e164))).scalar_one_or_none()
        if p is None:
            raise core.PartnerError("هذا الرقم غير مسجل كمسوق", 404, "phone_unknown",
                                    "This number is not registered as a marketer")
        ch = await engine.start(db, purpose="partner_reset", phone_e164=info.e164,
                                locale=body.locale or "ar", ip=_ip(request), country=info.country,
                                payload={"kind": "partner_reset", "partner_id": str(p.id)})
        return ok(await _otp_started(db, ch))
    except (core.PartnerError, AuthError, OtpError) as exc:
        _fail(exc)


class CodeIn(BaseModel):
    challenge_id: str
    code: str = Field(..., min_length=4, max_length=8)


@router.post("/auth/password/check")
async def password_check(body: CodeIn, db: AsyncSession = Depends(get_db)):
    """The reset code, checked while it is fresh (owner 23-12): a WhatsApp
    code lives one minute at its provider — less than typing a new password
    takes. It stays good for /auth/password/verify; nothing changes here."""
    try:
        await _peek(db, body.challenge_id, "partner_reset", "partner_reset")
        await engine.prove(db, body.challenge_id, body.code, purposes={"partner_reset"})
        return ok({"ok": True})
    except (core.PartnerError, AuthError, OtpError) as exc:
        _fail(exc)


@router.post("/auth/password/verify")
async def password_verify(body: VerifyIn, db: AsyncSession = Depends(get_db)):
    try:
        if not body.new_password:
            raise AuthError("weak_password")
        a2.check_password_policy(body.new_password)
        await _peek(db, body.challenge_id, "partner_reset", "partner_reset")
        _ch, payload, _phone = await engine.verify(db, body.challenge_id, body.code,
                                                   purposes={"partner_reset"})
        p = await core.lock_partner(db, UUID(payload["partner_id"]))
        p.password_hash = hash_password(body.new_password)
        p.token_version = int(p.token_version or 1) + 1
        await db.execute(PartnerDevice.__table__.delete().where(PartnerDevice.partner_id == p.id))
        await db.commit()
        return ok(_tokens(p))
    except (core.PartnerError, AuthError, OtpError) as exc:
        _fail(exc)


@router.post("/auth/refresh")
async def refresh(body: RefreshIn, db: AsyncSession = Depends(get_db)):
    p = await _load(db, _decode(body.refresh_token, "partner_refresh"))
    if p.status == "suspended":
        _fail(core.PartnerError("تم إيقاف حسابك", 403, "partner_suspended", "Your account is suspended"))
    return ok(_tokens(p))


@router.post("/auth/logout")
async def logout(body: DeviceIn, p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    if body.token:
        await db.execute(PartnerDevice.__table__.delete().where(
            PartnerDevice.partner_id == p.id, PartnerDevice.token == body.token))
        await db.commit()
    return ok({"signed_out": True})


@router.post("/devices")
async def register_device(body: DeviceIn, p: Partner = Depends(current_partner),
                          db: AsyncSession = Depends(get_db)):
    if not body.token:
        raise HTTPException(400, detail="token required")
    row = (await db.execute(select(PartnerDevice).where(PartnerDevice.token == body.token))).scalar_one_or_none()
    if row is None:
        db.add(PartnerDevice(partner_id=p.id, token=body.token, platform=(body.platform or "")[:16]))
    else:
        row.partner_id, row.platform = p.id, (body.platform or row.platform or "")[:16]
        row.updated_at = datetime.now(timezone.utc)
    if (body.platform or "") == "android2":
        # 1.0.5+: the app has its own Firebase identity. A token the same
        # marketer's app made under the borrowed identity («android») still
        # reaches the same phone, so it is dropped (no double ring).
        await db.execute(PartnerDevice.__table__.delete().where(
            PartnerDevice.partner_id == p.id, PartnerDevice.platform == "android",
            PartnerDevice.token != body.token))
    await db.commit()
    return ok({"registered": True})


# ── the marketer's own data ──

def _public_cfg(cfg: dict) -> dict:
    return {"min_payout_usd": cfg["min_payout_usd"],
            "payout_methods": [m for m in cfg["payout_methods"] if m.get("enabled", True)]}


class LocaleIn(BaseModel):
    locale: str = Field(..., pattern="^(ar|en)$")


@router.get("/me")
async def me(p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db),
             x_tz_offset: Optional[str] = Header(None)):
    p.last_seen_at = datetime.now(timezone.utc)
    # His phone's clock (minutes east of UTC): Sara's reminders go by it.
    try:
        off = int(x_tz_offset) if x_tz_offset is not None else None
    except ValueError:
        off = None
    if off is not None and -720 <= off <= 840 and p.tz_offset_min != off:
        p.tz_offset_min = off
    unread = (await db.execute(select(func.count()).where(
        PartnerNotification.partner_id == p.id, PartnerNotification.read_at.is_(None)))).scalar() or 0
    cfg = await config.load(db)
    docs = (await db.execute(select(func.count()).where(PartnerDocument.partner_id == p.id))).scalar() or 0
    pages = (await db.execute(select(func.count()).where(PartnerDocument.partner_id == p.id,
                                                         PartnerDocument.slot.in_((1, 2))))).scalar() or 0
    size = await core.team_size(db, p.id) if p.status == "approved" else 0
    sponsor = await db.get(Partner, p.sponsor_id) if p.sponsor_id else None
    out = {"partner": core.partner_view(p), "unread": int(unread), "documents": int(docs),
           "agreement_pages": int(pages),      # the agreement's two pages (slot 3 = identity)
           # Owner 24-12b: the identity document is asked for on paper too.
           "identity": int(docs) > int(pages),
           "settings": _public_cfg(cfg),
           # The marketer he joined through (typed while signing up) and his own team.
           "sponsor": {"full_name": sponsor.full_name, "code": sponsor.code} if sponsor is not None else None,
           "team": {"size": size, "levels": len(cfg.get("team_tiers") or [])},
           # Where he works (country, governorate, areas) and the merchants sent to him.
           "location": await leads.location_of(db, p),
           # His request to change it, while it waits (or was refused).
           "location_request": await leads.location_request_of(db, p.id),
           "leads": await leads.counts(db, p.id) if p.status == "approved" else {"new": 0, "in_progress": 0},
           "company_rep": cfg.get("company_rep") or "",
           # Owner 24-12c: his waiting (or refused) request to change his bank.
           "bank_request": await centre.bank_request_of(db, p.id) if p.status == "approved" else None,
           # «الشروحات التعليمية» shows only when there is something to watch.
           "tutorials": await tutorials.any_for(db, "partners"),
           # His own commission percent (phone / computer), his team level included.
           "rates": {"mobile": format(core.rate_of(cfg, p, "mobile", "business", size).normalize(), "f"),
                     "desktop": format(core.rate_of(cfg, p, "desktop", "desktop", size).normalize(), "f")}}
    if p.status == "approved":
        out["balances"] = await core.balances(db, p.id)
        # Posts of «مركز الإدارة والمراقبة» since he last opened it.
        out["centre_unread"] = await centre.unread(db, p)
        counts = dict((await db.execute(select(PartnerReferral.status, func.count()).where(
            PartnerReferral.partner_id == p.id, PartnerReferral.status.in_(VISIBLE))
            .group_by(PartnerReferral.status))).all())
        out["counts"] = {k: int(counts.get(k, 0)) for k in VISIBLE}
    await db.commit()
    return ok(out)


@router.put("/me/locale")
async def set_locale(body: LocaleIn, p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    p.locale = body.locale
    await db.commit()
    return ok({"locale": p.locale})


def _ops_query(pid, status: Optional[str], product: Optional[str], d_from, d_to, q: Optional[str],
               kind: Optional[str] = None):
    # His own operations + his team members' operations that paid him a share.
    who = (PartnerReferral.partner_id == pid if kind == "own" else
           and_(team.ops_of(pid), PartnerReferral.partner_id != pid) if kind == "team" else team.ops_of(pid))
    conds = [who, PartnerReferral.status.in_(VISIBLE)]
    if status and status in VISIBLE:
        conds.append(PartnerReferral.status == status)
    if product in ("mobile", "desktop"):
        conds.append(PartnerReferral.product == product)
    start, end = _day_range(d_from, d_to)
    if start:
        conds.append(PartnerReferral.created_at >= start)
    if end:
        conds.append(PartnerReferral.created_at < end)
    if q:
        like = f"%{q.strip()[:60]}%"
        conds.append(or_(PartnerReferral.ref_no.ilike(like), PartnerReferral.customer_name.ilike(like)))
    return and_(*conds)


@router.get("/operations")
async def operations(status: Optional[str] = None, product: Optional[str] = None,
                     date_from: Optional[date] = Query(None, alias="from"),
                     date_to: Optional[date] = Query(None, alias="to"), q: Optional[str] = None,
                     kind: Optional[str] = Query(None, pattern="^(own|team)$"),
                     limit: int = Query(50, ge=1, le=200), offset: int = Query(0, ge=0),
                     p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    where = _ops_query(p.id, status, product, date_from, date_to, q, kind)
    rows = (await db.execute(select(PartnerReferral).where(where).order_by(
        PartnerReferral.created_at.desc()).limit(limit).offset(offset))).scalars().all()
    total = (await db.execute(select(func.count()).select_from(PartnerReferral).where(where))).scalar() or 0
    return ok({"items": await _op_views(db, p, rows), "total": int(total)})


async def _op_views(db: AsyncSession, p: Partner, rows) -> list[dict]:
    """Operations as this marketer reads them; a team member's operation
    carries the member's name."""
    ids = {r.partner_id for r in rows if r.partner_id != p.id}
    names = dict((await db.execute(select(Partner.id, Partner.full_name).where(Partner.id.in_(ids)))).all()) if ids else {}
    out = []
    for r in rows:
        v = core.referral_view(r, viewer=p.id)
        if v["kind"] == "team":
            v["member_name"] = names.get(r.partner_id)
        out.append(v)
    return out


@router.get("/operations/{op_id}")
async def operation(op_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    cond = PartnerReferral.ref_no == op_id.upper()
    try:
        cond = or_(cond, PartnerReferral.id == UUID(op_id))
    except ValueError:
        pass
    r = (await db.execute(select(PartnerReferral).where(cond, team.ops_of(p.id),
                                                       PartnerReferral.status.in_(VISIBLE)))).scalar_one_or_none()
    if r is None:
        raise HTTPException(404, detail="العملية غير موجودة")
    return ok((await _op_views(db, p, [r]))[0])


@router.get("/customers")
async def customers(product: str = Query("mobile", pattern="^(mobile|desktop)$"),
                    p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(PartnerReferral).where(
        PartnerReferral.partner_id == p.id, PartnerReferral.product == product,
        PartnerReferral.status.in_(VISIBLE)).order_by(PartnerReferral.created_at.desc()))).scalars().all()
    by: dict = {}
    for r in rows:
        key = str(r.organization_id or r.user_id or r.id)
        c = by.get(key)
        if c is None:
            c = by[key] = {"key": key, "name": r.customer_name, "phone": r.customer_phone,
                           "last_plan": r.plan_key, "last_period": r.period, "last_status": r.status,
                           "last_at": r.created_at.isoformat() if r.created_at else None,
                           "operations": 0, "approved": 0, "commission": {}}
        c["operations"] += 1
        if r.status == "approved":
            c["approved"] += 1
            if r.commission is not None and r.currency:
                cur = c["commission"].get(r.currency, Decimal(0))
                c["commission"][r.currency] = cur + core.net_commission(r)
    items = []
    for c in by.values():
        c["commission"] = [{"currency": k, "amount": str(config.money(v, k))} for k, v in c["commission"].items()]
        items.append(c)
    return ok({"items": items, "total": len(items)})


@router.get("/report")
async def report(date_from: Optional[date] = Query(None, alias="from"),
                 date_to: Optional[date] = Query(None, alias="to"),
                 status: Optional[str] = None, product: Optional[str] = None,
                 p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    where = _ops_query(p.id, status, product, date_from, date_to, None)
    rows = (await db.execute(select(PartnerReferral).where(where).order_by(
        PartnerReferral.created_at.asc()).limit(5000))).scalars().all()
    totals: dict = {}
    for r in rows:
        t = totals.setdefault(r.status, {"count": 0, "by_currency": {}})
        t["count"] += 1
        if r.currency:
            # What he received: his own operation after his leader's share,
            # or his share of a team member's operation.
            amt = Decimal(str(r.team_cut or 0)) if r.partner_id != p.id else core.net_commission(r)
            t["by_currency"][r.currency] = t["by_currency"].get(r.currency, Decimal(0)) + amt
    for t in totals.values():
        t["by_currency"] = [{"currency": k, "amount": str(config.money(v, k))} for k, v in t["by_currency"].items()]
    return ok({"from": date_from.isoformat() if date_from else None,
               "to": date_to.isoformat() if date_to else None,
               "partner": {"name": p.full_name, "code": p.code},
               "totals": totals, "items": await _op_views(db, p, rows),
               "generated_at": datetime.now(timezone.utc).isoformat()})


# ── the marketer's team (owner 21-12) ──

class SponsorIn(BaseModel):
    ref: Optional[str] = Field(None, max_length=40)   # the leader's marketing code or phone number


@router.put("/me/sponsor")
async def set_sponsor(body: SponsorIn, p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    """While the sign-up waits: the number of the marketer he joined through.
    He joins that marketer's team once the administration approves him."""
    if p.status != "pending":
        raise HTTPException(409, detail={"code": "sponsor_locked",
                                         "message_ar": "لا يمكن تغيير رقم المسوق بعد مراجعة الطلب",
                                         "message_en": "The marketer number cannot be changed after review"})
    try:
        leader = await team.set_sponsor(db, p, body.ref)
    except core.PartnerError as exc:
        await db.rollback()
        _fail(exc)
    await db.commit()
    return ok({"sponsor": {"full_name": leader.full_name, "code": leader.code} if leader is not None else None})


@router.get("/team")
async def my_team(p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    return ok(await team.overview(db, p))


class KeepIn(BaseModel):
    # Percent of his own commission the member keeps (100 = all of it).
    keep_mobile: Optional[Decimal] = Field(None, ge=0, le=100, max_digits=6, decimal_places=3)
    keep_desktop: Optional[Decimal] = Field(None, ge=0, le=100, max_digits=6, decimal_places=3)


async def _keep(db: AsyncSession, p: Partner, member_id: Optional[str], body: KeepIn):
    if body.keep_mobile is None and body.keep_desktop is None:
        raise HTTPException(422, detail="لا يوجد تغيير")
    try:
        await team.set_keep(db, p, member_id=member_id, keep_mobile=body.keep_mobile, keep_desktop=body.keep_desktop)
        await db.commit()
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _fail(exc)
    await notify.dispatch(db)
    return ok(await team.overview(db, p))


@router.put("/team/share")
async def team_share_all(body: KeepIn, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    """One figure for every member of his team at once."""
    return await _keep(db, p, None, body)


@router.put("/team/members/{member_id}")
async def team_share_one(member_id: str, body: KeepIn, p: Partner = Depends(approved_partner),
                         db: AsyncSession = Depends(get_db)):
    return await _keep(db, p, member_id, body)


# ── where he works: country → governorate → areas (owner 21-12b) ──

_GEO_CACHE = {"Cache-Control": "public, max-age=86400"}


@router.get("/geo/countries")
async def geo_countries():
    from fastapi.responses import JSONResponse
    return JSONResponse({"success": True, "message": "OK", "data": {"items": geo.countries()}}, headers=_GEO_CACHE)


@router.get("/geo/countries/{code}")
async def geo_country(code: str):
    from fastapi.responses import JSONResponse
    c = geo.country_of(code)
    if c is None:
        raise HTTPException(404, detail="الدولة غير موجودة")
    return JSONResponse({"success": True, "message": "OK", "data": {"country": c, "regions": geo.regions(c["code"])}},
                        headers=_GEO_CACHE)


@router.get("/geo/regions/{region_id}/areas")
async def geo_areas(region_id: str, q: Optional[str] = Query(None, max_length=60),
                    limit: int = Query(200, ge=1, le=500), offset: int = Query(0, ge=0)):
    """Every place of a governorate (districts, quarters, towns, villages),
    a page at a time, searched by name."""
    items, total = geo.areas(region_id, q, limit, offset)
    return ok({"items": items, "total": total})


class LocationIn(BaseModel):
    country: str = Field(..., min_length=2, max_length=2)
    region: str = Field(..., min_length=1, max_length=24)
    areas: list[str] = Field(default_factory=list, max_length=leads.MAX_AREAS)


@router.put("/me/location")
async def set_location(body: LocationIn, p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    """His country, his governorate and the areas he prefers to work in (one
    or more). The first time it is saved at once; a later change is sent to
    the administration and waits for its approval (owner 22-12)."""
    try:
        request = await leads.set_location(db, p, body.country, body.region, body.areas)
    except core.PartnerError as exc:
        await db.rollback()
        _fail(exc)
    await core.mark_submitted(db, p)
    await db.commit()
    return ok({"location": await leads.location_of(db, p), "request": request,
               "pending": request is not None})


# ── activation requests sent by the administration (owner 21-12b) ──

class LeadStatusIn(BaseModel):
    status: str = Field(..., pattern="^(done|failed)$")
    reason: Optional[str] = Field(None, max_length=1000)


class LeadTransferIn(BaseModel):
    to: str = Field(..., min_length=8, max_length=40)


class LeadReturnIn(BaseModel):
    reason: Optional[str] = Field(None, max_length=1000)


@router.get("/leads")
async def my_leads(limit: int = Query(100, ge=1, le=300), p: Partner = Depends(approved_partner),
                   db: AsyncSession = Depends(get_db)):
    rows = (await db.execute(select(PartnerLead).where(leads.visible_to(p.id))
                             .order_by(PartnerLead.updated_at.desc()).limit(limit))).scalars().all()
    return ok({"items": await leads.views(db, rows, viewer=p.id), "counts": await leads.counts(db, p.id)})


@router.get("/leads/{lead_id}")
async def my_lead(lead_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    try:
        lead = await leads.mine(db, p, lead_id, holder=False)
    except core.PartnerError as exc:
        _fail(exc)
    return ok((await leads.views(db, [lead], viewer=p.id))[0])


async def _lead_act(db: AsyncSession, p: Partner, lead_id: str, act):
    try:
        lead = await leads.mine(db, p, lead_id, lock=True)
        extra = await act(lead)
        await db.commit()
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _fail(exc)
    await notify.dispatch(db)
    return ok({**(await leads.views(db, [lead], viewer=p.id))[0], **(extra or {})})


@router.post("/leads/{lead_id}/accept")
async def lead_accept(lead_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    return await _lead_act(db, p, lead_id, lambda lead: leads.accept(db, p, lead))


@router.post("/leads/{lead_id}/status")
async def lead_status(lead_id: str, body: LeadStatusIn, p: Partner = Depends(approved_partner),
                      db: AsyncSession = Depends(get_db)):
    return await _lead_act(db, p, lead_id, lambda lead: leads.finish(db, p, lead, body.status, body.reason))


@router.get("/leads/{lead_id}/candidates")
async def lead_candidates(lead_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    try:
        lead = await leads.mine(db, p, lead_id)
    except core.PartnerError as exc:
        _fail(exc)
    return ok({"items": await leads.candidates(db, p, lead)})


@router.post("/leads/{lead_id}/transfer")
async def lead_transfer(lead_id: str, body: LeadTransferIn, p: Partner = Depends(approved_partner),
                        db: AsyncSession = Depends(get_db)):
    async def act(lead):
        await leads.transfer(db, p, lead, body.to)
    return await _lead_act(db, p, lead_id, act)


@router.post("/leads/{lead_id}/return")
async def lead_return(lead_id: str, body: LeadReturnIn, p: Partner = Depends(approved_partner),
                      db: AsyncSession = Depends(get_db)):
    return await _lead_act(db, p, lead_id, lambda lead: leads.give_back(db, p, lead, body.reason))


# ── the marketer's bank and its currencies ──

class CurrencyIn(BaseModel):
    currency: str = Field(..., min_length=3, max_length=10)


@router.get("/accounts")
async def accounts(p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    """His one bank (typed by the administration) and its currencies, which
    join by themselves when a commission or a reward arrives in a new one."""
    name = core.bank_label(p, await config.load(db), p.locale or "ar")
    return ok({"bank": {"method": p.payout_method, "name": name, "method_ar": name, "method_en": name,
                        "account_no": p.payout_account_no,
                        "holder_name": p.payout_holder or p.full_name} if p.payout_method else None,
               "currencies": await core.wallet_currencies(db, p.id),
               "agreement_expires_on": p.agreement_expires_on.isoformat() if p.agreement_expires_on else None,
               "balances": await core.balances(db, p.id)})


@router.put("/me/display-currency")
async def set_display_currency(body: CurrencyIn, p: Partner = Depends(approved_partner),
                               db: AsyncSession = Depends(get_db)):
    """The one currency his totals (net profit…) are shown in."""
    try:
        c = core.clean_currency(body.currency)
    except core.PartnerError as exc:
        _fail(exc)
    if c != "USD" and c not in await core.wallet_currencies(db, p.id):
        raise HTTPException(400, detail="هذه العملة غير موجودة في بنكك")
    if await core.usd_rate(c) is None:
        raise HTTPException(400, detail="لا يوجد سعر صرف لهذه العملة")
    p.display_currency = c
    await db.commit()
    return ok({"display_currency": c, "balances": await core.balances(db, p.id)})


# ── the signed agreement: two pictures while the sign-up waits (owner 17-12) ──

DOC_MIME = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp", "image/heic": ".heic"}
DOC_MAX = 10 * 1024 * 1024


def agreements_dir() -> str:
    return os.path.join(os.path.dirname(receipts_dir()), "agreements")


def agreement_file(name: Optional[str]) -> Optional[str]:
    if not name or "/" in name or "\\" in name or name.startswith("."):
        return None
    full = os.path.join(agreements_dir(), name)
    return full if os.path.isfile(full) else None


def _sniff(head: bytes) -> Optional[str]:
    if head.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image/webp"
    if head[4:12] in (b"ftypheic", b"ftypheix", b"ftypmif1", b"ftyphevc"):
        return "image/heic"
    return None


def document_view(d: PartnerDocument) -> dict:
    return {"id": str(d.id), "slot": d.slot, "mime": d.mime, "size": d.size,
            "created_at": d.created_at.isoformat() if d.created_at else None}


async def documents_of(db: AsyncSession, partner_id) -> list[PartnerDocument]:
    return list((await db.execute(select(PartnerDocument).where(PartnerDocument.partner_id == partner_id)
                                  .order_by(PartnerDocument.slot))).scalars().all())


# ── online agreement (owner 18-12) ─────────────────────────────────────────────
# The marketer fills the contract inside the app instead of photographing a
# paper one: his name, the bank that receives his money and its account. The
# terms are fixed here, never by the phone: one year from signing and a
# payout limit of 70 dollars. The app then draws these on the contract page
# with his signature and sends it as the agreement picture (slot 1).
ONLINE_AGREEMENT_MIN_USD = Decimal("70")


def online_agreement_end(day: date) -> date:
    """Same day next year (29 February → 28 February)."""
    try:
        return day.replace(year=day.year + 1)
    except ValueError:
        return day.replace(year=day.year + 1, day=28)


class OnlineAgreementIn(BaseModel):
    full_name: str = Field(..., min_length=3, max_length=120)
    bank_name: str = Field(..., min_length=2, max_length=120)
    account_no: str = Field(..., min_length=3, max_length=64)
    # Owner 18-12b: the government document written in the contract. Its
    # picture comes as the agreement's second picture (slot 2).
    id_type: Optional[str] = Field(None, max_length=40)
    id_number: Optional[str] = Field(None, max_length=40)
    # Owner 21-12b (the two-page agreement): the account holder's name as
    # the bank knows it («اسم المستلم»); empty = the marketer's own name.
    holder_name: Optional[str] = Field(None, max_length=120)


@router.post("/me/agreement-online")
async def online_agreement(body: OnlineAgreementIn, p: Partner = Depends(current_partner),
                           db: AsyncSession = Depends(get_db)):
    if p.status != "pending":
        raise HTTPException(409, detail="لا يمكن تغيير الاتفاقية بعد مراجعة الطلب")
    name = " ".join(body.full_name.split())[:120]
    bank = " ".join(body.bank_name.split())[:120]
    no = "".join(body.account_no.split())[:64]
    if len(name) < 3:
        raise HTTPException(422, detail="اكتب اسمك الكامل")
    if len(bank) < 2:
        raise HTTPException(422, detail="اكتب اسم البنك")
    if not re.match(r"^[0-9A-Za-z+\-]{3,64}$", no):
        raise HTTPException(422, detail="رقم الحساب غير صالح")
    id_type = " ".join((body.id_type or "").split())[:40]
    id_no = "".join((body.id_number or "").split())[:32]
    if (id_type or id_no) and (len(id_type) < 2 or not re.match(r"^[0-9A-Za-z\-/]{4,32}$", id_no)):
        raise HTTPException(422, detail="رقم الوثيقة الحكومية غير صالح")
    holder = " ".join((body.holder_name or "").split())[:120] or name
    today = core.now().date()
    cfg = await config.load(db)
    p.payout_method, p.bank_name = core.BANK_TEXT, bank
    p.payout_account_no, p.payout_holder = no, holder
    p.id_type, p.id_number = id_type or None, id_no or None
    p.agreement_expires_on = online_agreement_end(today)
    p.contract_alerts = None
    p.min_payout_usd = ONLINE_AGREEMENT_MIN_USD
    await db.commit()
    logger.info("partner_online_agreement", partner_id=str(p.id))
    return ok({"number": f"ON-{str(p.id).replace('-', '')[:8].upper()}", "date": today.isoformat(),
               "expires_on": p.agreement_expires_on.isoformat(), "years": 1,
               "min_payout_usd": str(ONLINE_AGREEMENT_MIN_USD), "full_name": name, "phone": p.phone_e164,
               "bank_name": bank, "account_no": no, "id_type": id_type or None, "id_number": id_no or None,
               # The two-page agreement (21-12b): what the new form prints.
               "holder_name": holder, "company_rep": cfg.get("company_rep") or "",
               "rate_mobile": format(core.rate_of(cfg, p, "mobile", "business").normalize(), "f"),
               "rate_desktop": format(core.rate_of(cfg, p, "desktop", "desktop").normalize(), "f")})


@router.get("/me/documents")
async def my_documents(p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    return ok({"items": [document_view(d) for d in await documents_of(db, p.id)]})


@router.post("/me/documents")
async def upload_document(slot: int = Form(..., ge=1, le=3), file: UploadFile = File(...),
                          id_type: Optional[str] = Form(None, max_length=40),
                          p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    """One page of the signed agreement (slot 1 or 2; 3 = the identity
    document — its one side, or its two sides joined — asked for with the
    paper agreement as with the online one, owner 24-12b). Only while the
    sign-up waits: after the decision the administration keeps what it reviewed."""
    if p.status != "pending":
        raise HTTPException(409, detail="لا يمكن تغيير مستندات الاتفاقية بعد مراجعة الطلب")
    kind = " ".join((id_type or "").split())[:40]
    if slot == 3 and len(kind) >= 2:
        p.id_type = kind
    data = await file.read(DOC_MAX + 1)
    if not data or len(data) > DOC_MAX:
        raise HTTPException(413, detail="حجم الصورة كبير جداً (الحد 10 ميجابايت)")
    mime = _sniff(data[:16])
    if mime is None:
        raise HTTPException(415, detail="أرفق صورة (JPG أو PNG)")
    os.makedirs(agreements_dir(), mode=0o700, exist_ok=True)
    name = f"{p.id}-{slot}-{uuid_lib.uuid4().hex[:10]}{DOC_MIME[mime]}"
    full = os.path.join(agreements_dir(), name)
    with open(full, "wb") as fh:
        fh.write(data)
    os.chmod(full, 0o600)
    old = (await db.execute(select(PartnerDocument).where(PartnerDocument.partner_id == p.id,
                                                          PartnerDocument.slot == slot))).scalar_one_or_none()
    if old is not None:
        stale = agreement_file(old.file_name)
        old.file_name, old.mime, old.size, old.created_at = name, mime, len(data), datetime.now(timezone.utc)
    else:
        stale = None
        db.add(PartnerDocument(partner_id=p.id, slot=slot, file_name=name, mime=mime, size=len(data)))
    await core.mark_submitted(db, p)
    await db.commit()
    if stale:
        try:
            os.remove(stale)
        except OSError:
            pass
    logger.info("partner_document_uploaded", partner_id=str(p.id), slot=slot)
    return ok({"items": [document_view(d) for d in await documents_of(db, p.id)]})


# ── payouts ──

class PayoutIn(BaseModel):
    amount_usd: Decimal = Field(..., gt=0, max_digits=14, decimal_places=2)
    account_id: Optional[str] = None   # None = his one bank
    idem_key: str = Field(..., min_length=8, max_length=80)


@router.post("/payouts")
async def request_payout(body: PayoutIn, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    try:
        payout = await core.request_payout(db, p.id, amount_usd=body.amount_usd, account_id=body.account_id,
                                           idem_key=body.idem_key)
        await db.commit()
    except core.PartnerError as exc:
        await db.rollback()
        notify.discard(db)
        _fail(exc)
    await notify.dispatch(db)
    return ok(core.payout_view(payout))


@router.get("/payouts")
async def payouts(status: Optional[str] = None, limit: int = Query(50, ge=1, le=200),
                  offset: int = Query(0, ge=0), p: Partner = Depends(approved_partner),
                  db: AsyncSession = Depends(get_db)):
    conds = [PartnerPayout.partner_id == p.id]
    if status in ("requested", "approved", "rejected", "paid"):
        conds.append(PartnerPayout.status == status)
    rows = (await db.execute(select(PartnerPayout).where(*conds).order_by(
        PartnerPayout.created_at.desc()).limit(limit).offset(offset))).scalars().all()
    return ok({"items": [core.payout_view(x) for x in rows]})


async def _own_payout(db: AsyncSession, p: Partner, payout_id: str) -> PartnerPayout:
    cond = PartnerPayout.ref_no == payout_id.upper()
    try:
        cond = or_(cond, PartnerPayout.id == UUID(payout_id))
    except ValueError:
        pass
    x = (await db.execute(select(PartnerPayout).where(cond, PartnerPayout.partner_id == p.id))).scalar_one_or_none()
    if x is None:
        raise HTTPException(404, detail="الطلب غير موجود")
    return x


@router.get("/payouts/{payout_id}")
async def payout(payout_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    return ok(core.payout_view(await _own_payout(db, p, payout_id)))


def receipts_dir() -> str:
    from app.core import paths
    return os.path.join(os.path.dirname(paths.UPLOAD_ROOT), "partner_private", "receipts")


def receipt_file(name: Optional[str]) -> Optional[str]:
    if not name or "/" in name or "\\" in name or name.startswith("."):
        return None
    full = os.path.join(receipts_dir(), name)
    return full if os.path.isfile(full) else None


@router.get("/payouts/{payout_id}/receipt")
async def payout_receipt(payout_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    x = await _own_payout(db, p, payout_id)
    full = receipt_file(x.receipt_path)
    if full is None:
        raise HTTPException(404, detail="لا يوجد سند")
    return FileResponse(full, headers={"Cache-Control": "private, no-store"})


# ── notification centre ──

class ReadIn(BaseModel):
    ids: Optional[list[str]] = None
    all: bool = False


@router.get("/notifications")
async def notifications(limit: int = Query(50, ge=1, le=200), before: Optional[datetime] = None,
                        p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    conds = [PartnerNotification.partner_id == p.id]
    if before:
        conds.append(PartnerNotification.created_at < before)
    rows = (await db.execute(select(PartnerNotification).where(*conds).order_by(
        PartnerNotification.created_at.desc()).limit(limit))).scalars().all()
    items = []
    for n in rows:
        try:
            data = json.loads(n.data or "{}")
        except ValueError:
            data = {}
        items.append({"id": str(n.id), "kind": n.kind, "sound": notify.sound_of(n.kind), "title": n.title,
                      "body": n.body, "data": data, "read": n.read_at is not None,
                      "created_at": n.created_at.isoformat() if n.created_at else None})
    return ok({"items": items})


@router.post("/notifications/read")
async def notifications_read(body: ReadIn, p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    q = update(PartnerNotification).where(PartnerNotification.partner_id == p.id,
                                          PartnerNotification.read_at.is_(None))
    if not body.all:
        ids = []
        for i in body.ids or []:
            try:
                ids.append(UUID(i))
            except ValueError:
                continue
        if not ids:
            return ok({"updated": 0})
        q = q.where(PartnerNotification.id.in_(ids))
    res = await db.execute(q.values(read_at=datetime.now(timezone.utc)))
    await db.commit()
    return ok({"updated": res.rowcount or 0})


# ── monitoring: is the marketers' service answering (no data, no sign-in) ──

# ── Sara and the training videos (owner 22-12c) ──

_sara_limiter = RateLimiter(requests=40, window_seconds=3600, key_prefix="rl_partner_sara")


class SaraTurn(BaseModel):
    role: str = Field(..., pattern="^(user|assistant)$")
    text: str = Field(..., max_length=2000)


class SaraIn(BaseModel):
    message: str = Field(..., min_length=1, max_length=1200)
    history: list[SaraTurn] = Field(default_factory=list, max_length=12)
    language: str = Field("ar", max_length=8)


@router.get("/sara/shots/{name}")
async def sara_shot(name: str):
    """A picture of the users' app for the marketers' Sara: the app's own empty
    demo screens, nobody's data. The same name may get a newer picture, so a
    phone keeps it for a day only."""
    if not re.fullmatch(r"[a-z0-9_]{1,60}\.webp", name):
        raise HTTPException(404)
    path = os.path.join(sara_shots.PICTURES, name)
    if not os.path.isfile(path):
        raise HTTPException(404)
    return FileResponse(path, media_type="image/webp", headers={"Cache-Control": "public, max-age=86400"})


@router.get("/sara/brief")
async def sara_brief(language: str = "ar", p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    """What Sara opens with: advice from his own figures and questions to tap."""
    f = await sara.facts(db, p)
    first = (p.full_name or "").split()[0] if (p.full_name or "").strip() else ""
    figures = {"operations": f["operations"]["approved"], "leads_done": f["leads"]["done"], "team": f["team"]["size"]}
    if language == "en":
        return ok({
            "hello": f"Hi {first} 👋 I'm Sara, your marketing coach. Ask me anything." if first else "Hi 👋 I'm Sara.",
            "advice": sara.advice(f, "en"), "figures": figures,
            "ask": ["How do I convince a merchant?", "Where does the merchant enter my code?", "How do I raise my commission?",
                    "What if they say it is expensive?", "How do I grow my team?", "How do I request a payout?"],
        })
    return ok({
        "hello": f"هلا {first} 👋 أنا سارة، مدرّبتك في التسويق. اسألني أي شي." if first else "هلا 👋 أنا سارة.",
        "advice": sara.advice(f),
        "figures": figures,
        "ask": ["كيف أقنع التاجر يشترك؟", "وين يكتب التاجر كودي؟", "كيف أزيد عمولتي؟",
                "ايش أقول لتاجر يقول غالي؟", "كيف أكبّر فريقي؟", "كيف أطلب الصرف؟"],
    })


@router.post("/sara/chat")
async def sara_chat(body: SaraIn, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    try:
        await _sara_limiter.check(str(p.id))
    except HTTPException:
        raise HTTPException(429, detail={"code": "sara_busy",
                                         "message_ar": "سألت كثير في وقت قصير، ارجع لي بعد شوي.",
                                         "message_en": "Too many questions in a short time. Try again shortly."})
    try:
        out = await sara.answer(db, p, body.message, [t.model_dump() for t in body.history],
                                lang="en" if body.language == "en" else "ar")
    except sara.SaraUnavailable:
        raise HTTPException(503, detail={"code": "sara_unavailable",
                                         "message_ar": "سارة مش متاحة دحين، جرّب بعد شوي.",
                                         "message_en": "Sara is not available right now. Try again shortly."})
    return ok(out)


@router.get("/training")
async def training(p: Partner = Depends(current_partner), db: AsyncSession = Depends(get_db)):
    cfg = await config.load(db)
    return ok({"items": cfg.get("training_videos") or []})


@router.get("/health")
async def partners_health(db: AsyncSession = Depends(get_db)):
    """Watched by the admin monitoring centre: the marketers' routes are
    loaded and their tables answer. Says nothing about any marketer."""
    try:
        await db.execute(select(func.count()).select_from(Partner).limit(1))
    except Exception as exc:  # noqa: BLE001
        logger.error("partners_health_failed", error=str(exc))
        raise HTTPException(status_code=503, detail="خدمة المسوقين غير جاهزة")
    return ok({"status": "ready"})


# ── customer app: check a marketer code before paying ──

@router.get("/codes/{code}/check")
async def check_code(code: str, user_id: UUID = Depends(get_current_user_uuid), db: AsyncSession = Depends(get_db)):
    try:
        await _code_limiter.check(str(user_id))
    except HTTPException:
        raise HTTPException(status_code=429, detail={"code": "rate_limited", "message_ar": "محاولات كثيرة، حاول بعد قليل",
                                                     "message_en": "Too many tries, try again shortly",
                                                     "message": "محاولات كثيرة، حاول بعد قليل"})
    try:
        await core.resolve_code(db, code, user_id=user_id)
    except core.PartnerError as exc:
        raise HTTPException(status_code=exc.status, detail={"code": exc.code, "message_ar": exc.message,
                                                            "message_en": exc.en, "message": exc.message})
    return ok({"valid": True, "code": core.normalize_code(code)})
