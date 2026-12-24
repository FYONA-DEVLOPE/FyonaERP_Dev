"""«مركز الإدارة والمراقبة» and the bank-change requests of FYONA Partners
(owner 24-12-2026): the marketers' side and the administration's side.
All rules live in ``app.domain.services.partners.centre``."""
from __future__ import annotations

import os
from datetime import datetime, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import require_admin_perm
from app.api.responses import ok
from app.core.config import settings
from app.core.database import get_db
from app.core.jwt_compat import jwt
from app.core.logging import get_logger
from app.domain.entities.partner_entities import Partner
from app.domain.services.partners import centre, core, notify

from .partners import _decode, _fail, _load, approved_partner

logger = get_logger("partners_centre")

router = APIRouter(prefix="/partners", tags=["FYONA Partners"])
admin_router = APIRouter(prefix="/admin/partners", tags=["Admin - FYONA Partners"])

READ = require_admin_perm("subscription_requests", "read")
WRITE = require_admin_perm("subscription_requests", "update")
FILE_TOKEN_HOURS = 6


def _err(exc: core.PartnerError):
    raise HTTPException(status_code=exc.status, detail=exc.message)


async def _commit(db: AsyncSession) -> None:
    await db.commit()
    await notify.dispatch(db)


def _remove(paths) -> None:
    for full in paths or []:
        try:
            os.remove(full)
        except OSError:
            pass


def _serve(post, file_id: str) -> FileResponse:
    f = centre.file_of(post, file_id)
    full = centre.file_path(f["file"]) if f else None
    if full is None:
        raise HTTPException(404, detail="الملف غير موجود")
    return FileResponse(full, media_type=f["mime"], headers={"Cache-Control": "private, max-age=3600"})


# ── marketers ──

class CommentIn(BaseModel):
    body: str = Field(..., min_length=1, max_length=1500)


class BankRequestIn(BaseModel):
    holder_name: str = Field(..., max_length=120)
    bank_name: str = Field(..., max_length=120)
    account_no: str = Field(..., max_length=64)
    reason: str = Field(..., max_length=600)


@router.get("/centre")
async def centre_posts(kind: Optional[str] = None, limit: int = Query(50, ge=1, le=100),
                       offset: int = Query(0, ge=0), p: Partner = Depends(approved_partner),
                       db: AsyncSession = Depends(get_db)):
    """The posts, newest first (pinned on top). Opening the first page marks
    the centre as seen: «new» is what came after the previous visit."""
    seen = p.centre_seen_at
    items = await centre.list_posts(db, kind=kind, seen_at=seen, limit=limit, offset=offset)
    if offset == 0 and not kind:
        p.centre_seen_at = core.now()
        await db.commit()
    return ok({"items": items, "kinds": [{"id": k, "ar": v[0], "en": v[1], "mark": v[2]}
                                         for k, v in centre.KINDS.items()]})


@router.get("/centre/posts/{post_id}")
async def centre_post(post_id: str, p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    try:
        post = await centre.get_post(db, post_id, published=True)
    except core.PartnerError as exc:
        _fail(exc)
    items = await centre.comments(db, post, viewer=p.id)
    return ok({"post": centre.post_view(post, comments=len(items), seen_at=p.centre_seen_at), "comments": items})


@router.post("/centre/posts/{post_id}/comments")
async def centre_comment(post_id: str, body: CommentIn, p: Partner = Depends(approved_partner),
                         db: AsyncSession = Depends(get_db)):
    try:
        post = await centre.get_post(db, post_id, published=True)
        c = await centre.add_comment(db, post, partner=p, author=p.full_name, body=body.body)
    except core.PartnerError as exc:
        await db.rollback()
        _fail(exc)
    await _commit(db)
    return ok(centre.comment_view(c, viewer=p.id))


@router.delete("/centre/comments/{comment_id}")
async def centre_comment_delete(comment_id: str, p: Partner = Depends(approved_partner),
                                db: AsyncSession = Depends(get_db)):
    done = await centre.delete_comment(db, comment_id, partner=p)
    await db.commit()
    return ok({"deleted": done})


@router.post("/centre/file-token")
async def centre_file_token(p: Partner = Depends(approved_partner)):
    """A short pass for the app's video player and PDF reader, which cannot
    send the sign-in header themselves."""
    now = datetime.now(timezone.utc)
    token = jwt.encode({"sub": str(p.id), "tv": int(p.token_version or 1), "type": "partner_file",
                        "iat": now, "exp": now + timedelta(hours=FILE_TOKEN_HOURS)},
                       settings.JWT_SECRET_KEY, algorithm=settings.JWT_ALGORITHM)
    return ok({"token": token, "expires_in": FILE_TOKEN_HOURS * 3600})


@router.get("/centre/posts/{post_id}/files/{file_id}")
async def centre_file(post_id: str, file_id: str, t: Optional[str] = None,
                      authorization: Optional[str] = Header(None), db: AsyncSession = Depends(get_db)):
    if authorization and authorization.lower().startswith("bearer "):
        p = await _load(db, _decode(authorization.split(" ", 1)[1].strip(), "partner_access"))
    elif t:
        p = await _load(db, _decode(t, "partner_file"))
    else:
        raise HTTPException(401, detail="Not authenticated")
    if p.status != "approved":
        raise HTTPException(403, detail="حسابك غير مفعّل")
    try:
        post = await centre.get_post(db, post_id, published=True)
    except core.PartnerError as exc:
        _fail(exc)
    return _serve(post, file_id)


@router.get("/me/bank-request")
async def my_bank_request(p: Partner = Depends(approved_partner), db: AsyncSession = Depends(get_db)):
    return ok({"request": await centre.bank_request_of(db, p.id), "bank": core.partner_view(p)["bank"]})


@router.post("/me/bank-request")
async def ask_bank_change(body: BankRequestIn, p: Partner = Depends(approved_partner),
                          db: AsyncSession = Depends(get_db)):
    try:
        p = await core.lock_partner(db, p.id)
        r = await centre.request_bank(db, p, holder=body.holder_name, bank_name=body.bank_name,
                                      account_no=body.account_no, reason=body.reason)
    except core.PartnerError as exc:
        await db.rollback()
        _fail(exc)
    await db.commit()
    logger.info("partner_bank_request", partner_id=str(p.id))
    return ok({"request": centre.bank_request_view(r)})


# ── administration ──

class PostIn(BaseModel):
    kind: str = Field("announcement", max_length=20)
    title: str = Field(..., min_length=1, max_length=200)
    body: str = Field("", max_length=8000)
    link: Optional[str] = Field(None, max_length=500)
    comments_on: bool = True
    pinned: bool = False
    publish: bool = False
    actor: Optional[str] = None


class AdminCommentIn(BaseModel):
    body: str = Field(..., min_length=1, max_length=1500)
    actor: Optional[str] = None


class DecideIn(BaseModel):
    reason: Optional[str] = Field(None, max_length=500)
    actor: Optional[str] = None


async def _admin_post(db: AsyncSession, post_id: str, lock: bool = False):
    try:
        return await centre.get_post(db, post_id, lock=lock)
    except core.PartnerError as exc:
        _err(exc)


async def _post_out(db: AsyncSession, post) -> dict:
    items = await centre.comments(db, post)
    return {"post": centre.post_view(post, comments=len(items), admin=True), "comments": items}


@admin_router.get("/centre/posts")
async def admin_posts(kind: Optional[str] = None, limit: int = Query(100, ge=1, le=200),
                      offset: int = Query(0, ge=0), db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok({"items": await centre.list_posts(db, kind=kind, admin=True, limit=limit, offset=offset),
               "kinds": [{"id": k, "ar": v[0], "en": v[1], "mark": v[2]} for k, v in centre.KINDS.items()],
               "file_max": centre.FILE_MAX, "files_per_post": centre.FILES_PER_POST})


@admin_router.post("/centre/posts")
async def admin_post_create(body: PostIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    try:
        post = await centre.save_post(db, None, kind=body.kind, title=body.title, body=body.body, link=body.link,
                                      comments_on=body.comments_on, pinned=body.pinned, actor=body.actor)
        sent = await centre.publish(db, post) if body.publish else 0
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    return ok({**await _post_out(db, post), "sent": sent})


@admin_router.get("/centre/posts/{post_id}")
async def admin_post_get(post_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok(await _post_out(db, await _admin_post(db, post_id)))


@admin_router.put("/centre/posts/{post_id}")
async def admin_post_edit(post_id: str, body: PostIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id, lock=True)
    try:
        await centre.save_post(db, post, kind=body.kind, title=body.title, body=body.body, link=body.link,
                               comments_on=body.comments_on, pinned=body.pinned, actor=body.actor)
        sent = await centre.publish(db, post) if body.publish else 0
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    return ok({**await _post_out(db, post), "sent": sent})


@admin_router.post("/centre/posts/{post_id}/publish")
async def admin_post_publish(post_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id, lock=True)
    sent = await centre.publish(db, post)
    await _commit(db)
    logger.info("partner_centre_published", post_id=str(post.id), sent=sent)
    return ok({**await _post_out(db, post), "sent": sent})


@admin_router.post("/centre/posts/{post_id}/files")
async def admin_post_file(post_id: str, file: UploadFile = File(...), name: str = Form(""),
                          db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id, lock=True)
    data = await file.read(centre.FILE_MAX + 1)
    try:
        await centre.add_file(db, post, name=name or file.filename or "", data=data)
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await db.commit()
    return ok(await _post_out(db, post))


@admin_router.delete("/centre/posts/{post_id}/files/{file_id}")
async def admin_post_file_delete(post_id: str, file_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id, lock=True)
    stale = await centre.remove_file(db, post, file_id)
    await db.commit()
    _remove([stale] if stale else [])
    return ok(await _post_out(db, post))


@admin_router.get("/centre/posts/{post_id}/files/{file_id}")
async def admin_post_file_get(post_id: str, file_id: str, db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return _serve(await _admin_post(db, post_id), file_id)


@admin_router.delete("/centre/posts/{post_id}")
async def admin_post_delete(post_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id, lock=True)
    stale = await centre.delete_post(db, post)
    await db.commit()
    _remove(stale)
    return ok({"deleted": True})


@admin_router.post("/centre/posts/{post_id}/comments")
async def admin_comment(post_id: str, body: AdminCommentIn, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    post = await _admin_post(db, post_id)
    try:
        await centre.add_comment(db, post, partner=None, author="إدارة FYONA", body=body.body)
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    return ok(await _post_out(db, post))


@admin_router.delete("/centre/comments/{comment_id}")
async def admin_comment_delete(comment_id: str, db: AsyncSession = Depends(get_db), _=Depends(WRITE)):
    done = await centre.delete_comment(db, comment_id)
    await db.commit()
    return ok({"deleted": done})


@admin_router.get("/bank-requests")
async def admin_bank_requests(status: str = Query("pending", pattern="^(pending|approved|rejected|all)$"),
                              db: AsyncSession = Depends(get_db), _=Depends(READ)):
    return ok({"items": await centre.bank_requests(db, status=status),
               "waiting": await centre.bank_requests_waiting(db)})


@admin_router.post("/bank-requests/{request_id}/{action}")
async def admin_bank_decide(request_id: str, action: str, body: DecideIn, db: AsyncSession = Depends(get_db),
                            _=Depends(WRITE)):
    if action not in ("approve", "reject"):
        raise HTTPException(404, detail="Not found")
    try:
        r, p = await centre.decide_bank_request(db, request_id, approve=action == "approve",
                                                note=body.reason, actor=body.actor)
    except core.PartnerError as exc:
        await db.rollback()
        _err(exc)
    await _commit(db)
    logger.info("partner_bank_request_decided", request_id=str(r.id), status=r.status)
    return ok({"request": centre.bank_request_view(r, p), "partner": core.partner_view(p)})
