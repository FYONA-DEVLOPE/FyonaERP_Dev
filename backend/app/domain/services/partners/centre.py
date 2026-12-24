"""«مركز الإدارة والمراقبة» of FYONA Partners and the requests to change the
receiving bank (owner 24-12-2026).

* The administration publishes a post — a marketing plan, a promotion, an
  event, news, a workshop or an announcement — with written details and its
  files (pictures, PDF, short videos) or a video link. Publishing rings the
  phone of EVERY approved marketer at once; the post is read inside the
  centre, with a discussion under it. The ordinary notification list is not
  touched.
* A marketer asks to change his bank; nothing changes until the
  administration approves. A refusal may carry a reason he reads.
"""
from __future__ import annotations

import json
import os
import re
import uuid as uuid_lib
from typing import Optional
from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import (Partner, PartnerBankRequest, PartnerPost,
                                                  PartnerPostComment)
from app.domain.services.partners import core, notify

KINDS = {
    "plan": ("خطة تسويقية", "Marketing plan", "📋"),
    "promotion": ("عرض ترويجي", "Promotion", "🎁"),
    "event": ("فعالية", "Event", "🎉"),
    "news": ("خبر", "News", "📰"),
    "workshop": ("ورشة عمل", "Workshop", "🎓"),
    "announcement": ("إعلان", "Announcement", "📣"),
}
FILE_MAX = 24 * 1024 * 1024      # the administration's gateway takes 25 MB
FILES_PER_POST = 10
EXT = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp", "application/pdf": ".pdf",
       "video/mp4": ".mp4", "video/webm": ".webm"}


def err(ar: str, status: int = 400, code: str = "centre", en: Optional[str] = None) -> core.PartnerError:
    return core.PartnerError(ar, status, code, en or ar)


def files_dir() -> str:
    from app.core import paths
    return os.path.join(os.path.dirname(paths.UPLOAD_ROOT), "partner_private", "centre")


def sniff(head: bytes) -> Optional[str]:
    if head[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if head[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image/webp"
    if head[:5] == b"%PDF-":
        return "application/pdf"
    if head[4:8] == b"ftyp":
        return "video/mp4"
    if head[:4] == b"\x1a\x45\xdf\xa3":
        return "video/webm"
    return None


def file_kind(mime: str) -> str:
    return "pdf" if mime == "application/pdf" else mime.split("/")[0]


def file_path(name: Optional[str]) -> Optional[str]:
    if not name or "/" in name or "\\" in name or name.startswith("."):
        return None
    full = os.path.join(files_dir(), name)
    return full if os.path.isfile(full) else None


def _files(post: PartnerPost) -> list[dict]:
    try:
        return list(json.loads(post.files or "[]"))
    except ValueError:
        return []


def _clean(text: Optional[str], limit: int) -> str:
    """Trimmed, line breaks kept (never more than two in a row)."""
    lines = [" ".join(x.split()) for x in (text or "").replace("\r", "").split("\n")]
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()[:limit]


def clean_link(link: Optional[str]) -> Optional[str]:
    link = (link or "").strip()
    if not link:
        return None
    if not re.match(r"^https://[^\s<>\"']{4,490}$", link):
        raise err("الرابط يجب أن يبدأ بـ https://", 422, "centre_link", "The link must start with https://")
    return link


def post_view(post: PartnerPost, *, comments: int = 0, seen_at=None, admin: bool = False) -> dict:
    ar, en, mark = KINDS.get(post.kind, KINDS["announcement"])
    out = {
        "id": str(post.id), "kind": post.kind, "kind_ar": ar, "kind_en": en, "mark": mark,
        "title": post.title, "body": post.body, "link": post.link,
        "files": [{"id": f["id"], "kind": f["kind"], "name": f["name"], "mime": f["mime"], "size": f["size"]}
                  for f in _files(post)],
        "comments_on": bool(post.comments_on), "pinned": bool(post.pinned), "comments": int(comments),
        "published_at": post.published_at.isoformat() if post.published_at else None,
        "created_at": post.created_at.isoformat() if post.created_at else None,
    }
    if admin:
        out["created_by"] = post.created_by
        out["draft"] = post.published_at is None
    else:
        out["new"] = bool(post.published_at and (seen_at is None or post.published_at > seen_at))
    return out


def comment_view(c: PartnerPostComment, *, viewer=None) -> dict:
    return {"id": str(c.id), "author": c.author, "admin": c.partner_id is None, "body": c.body,
            "mine": viewer is not None and c.partner_id == viewer,
            "partner_id": str(c.partner_id) if c.partner_id else None,
            "created_at": c.created_at.isoformat() if c.created_at else None}


async def _counts(db: AsyncSession, ids: list) -> dict:
    if not ids:
        return {}
    return dict((await db.execute(select(PartnerPostComment.post_id, func.count()).where(
        PartnerPostComment.post_id.in_(ids), PartnerPostComment.deleted_at.is_(None))
        .group_by(PartnerPostComment.post_id))).all())


async def get_post(db: AsyncSession, post_id: str, *, published: bool = False, lock: bool = False) -> PartnerPost:
    try:
        pid = UUID(str(post_id))
    except ValueError:
        raise err("المنشور غير موجود", 404, "centre_post", "Post not found")
    q = select(PartnerPost).where(PartnerPost.id == pid, PartnerPost.deleted_at.is_(None))
    if lock:
        q = q.with_for_update()
    post = (await db.execute(q)).scalar_one_or_none()
    if post is None or (published and post.published_at is None):
        raise err("المنشور غير موجود", 404, "centre_post", "Post not found")
    return post


async def list_posts(db: AsyncSession, *, kind: Optional[str] = None, admin: bool = False, seen_at=None,
                     limit: int = 50, offset: int = 0) -> list[dict]:
    conds = [PartnerPost.deleted_at.is_(None)]
    if not admin:
        conds.append(PartnerPost.published_at.isnot(None))
    if kind in KINDS:
        conds.append(PartnerPost.kind == kind)
    rows = (await db.execute(select(PartnerPost).where(*conds).order_by(
        PartnerPost.pinned.desc(), func.coalesce(PartnerPost.published_at, PartnerPost.created_at).desc())
        .limit(limit).offset(offset))).scalars().all()
    counts = await _counts(db, [r.id for r in rows])
    return [post_view(r, comments=counts.get(r.id, 0), seen_at=seen_at, admin=admin) for r in rows]


async def unread(db: AsyncSession, p: Partner) -> int:
    conds = [PartnerPost.deleted_at.is_(None), PartnerPost.published_at.isnot(None)]
    if p.centre_seen_at is not None:
        conds.append(PartnerPost.published_at > p.centre_seen_at)
    return int((await db.execute(select(func.count()).where(*conds))).scalar() or 0)


async def save_post(db: AsyncSession, post: Optional[PartnerPost], *, kind: str, title: str, body: str,
                    link: Optional[str], comments_on: bool, pinned: bool, actor: Optional[str]) -> PartnerPost:
    if kind not in KINDS:
        raise err("نوع المنشور غير معروف", 422, "centre_kind", "Unknown kind of post")
    title = " ".join((title or "").split())[:200]
    if len(title) < 2:
        raise err("اكتب عنوان المنشور", 422, "centre_title", "Write the post's title")
    if post is None:
        post = PartnerPost(created_by=(actor or "")[:120] or None, files="[]")
        db.add(post)
    post.kind, post.title, post.body = kind, title, _clean(body, 8000)
    post.link, post.comments_on, post.pinned = clean_link(link), bool(comments_on), bool(pinned)
    await db.flush()
    return post


async def add_file(db: AsyncSession, post: PartnerPost, *, name: str, data: bytes) -> dict:
    files = _files(post)
    if len(files) >= FILES_PER_POST:
        raise err(f"الحد {FILES_PER_POST} ملفات للمنشور الواحد", 400, "centre_files", f"A post takes up to {FILES_PER_POST} files")
    if not data:
        raise err("الملف فارغ", 400, "centre_file", "The file is empty")
    if len(data) > FILE_MAX:
        raise err("حجم الملف يتجاوز 24 ميجابايت — للفيديو الطويل ضع رابطه", 413, "centre_file_big",
                  "The file is over 24 MB — for a long video add its link")
    mime = sniff(data[:16])
    if mime is None:
        raise err("الملفات المقبولة: صورة، PDF، أو فيديو MP4", 415, "centre_file_type",
                  "Accepted files: a picture, a PDF or an MP4 video")
    os.makedirs(files_dir(), mode=0o700, exist_ok=True)
    fid = uuid_lib.uuid4().hex
    stored = f"{post.id}-{fid[:12]}{EXT[mime]}"
    full = os.path.join(files_dir(), stored)
    with open(full, "wb") as fh:
        fh.write(data)
    os.chmod(full, 0o600)
    shown = " ".join(os.path.basename((name or "").replace("\\", "/")).split())[:120] or stored
    entry = {"id": fid, "kind": file_kind(mime), "name": shown, "file": stored, "mime": mime, "size": len(data)}
    post.files = json.dumps(files + [entry], ensure_ascii=False)
    await db.flush()
    return entry


def file_of(post: PartnerPost, file_id: str) -> Optional[dict]:
    return next((f for f in _files(post) if f["id"] == file_id), None)


async def remove_file(db: AsyncSession, post: PartnerPost, file_id: str) -> Optional[str]:
    """Drops it from the post; returns the stored path to delete after commit."""
    files = _files(post)
    hit = next((f for f in files if f["id"] == file_id), None)
    if hit is None:
        return None
    post.files = json.dumps([f for f in files if f["id"] != file_id], ensure_ascii=False)
    await db.flush()
    return file_path(hit["file"])


def _short(text: str, n: int = 160) -> str:
    text = " ".join((text or "").split())
    return text if len(text) <= n else text[: n - 1].rstrip() + "…"


async def publish(db: AsyncSession, post: PartnerPost) -> int:
    """Makes the post visible and rings every approved marketer. Once."""
    if post.published_at is not None:
        return 0
    post.published_at = core.now()
    await db.flush()
    ids = [i for (i,) in (await db.execute(select(Partner.id).where(Partner.status == "approved"))).all()]
    ar, _en, mark = KINDS[post.kind]
    body = _short(post.body) or ar
    return notify.push_only(db, ids, f"centre_{post.kind}", f"{mark} {ar}: {post.title}", body,
                            {"post_id": str(post.id), "centre": "1"})


async def delete_post(db: AsyncSession, post: PartnerPost) -> list[str]:
    post.deleted_at = core.now()
    paths = [x for x in (file_path(f["file"]) for f in _files(post)) if x]
    await db.flush()
    return paths


async def comments(db: AsyncSession, post: PartnerPost, *, viewer=None, limit: int = 200) -> list[dict]:
    rows = (await db.execute(select(PartnerPostComment).where(
        PartnerPostComment.post_id == post.id, PartnerPostComment.deleted_at.is_(None))
        .order_by(PartnerPostComment.created_at).limit(limit))).scalars().all()
    return [comment_view(c, viewer=viewer) for c in rows]


async def add_comment(db: AsyncSession, post: PartnerPost, *, partner: Optional[Partner], author: str,
                      body: str) -> PartnerPostComment:
    if partner is not None and not post.comments_on:
        raise err("التعليقات مغلقة على هذا المنشور", 403, "centre_closed", "Comments are closed on this post")
    text = _clean(body, 1500)
    if not text:
        raise err("اكتب تعليقك", 422, "centre_comment", "Write your comment")
    c = PartnerPostComment(post_id=post.id, partner_id=partner.id if partner is not None else None,
                           author=" ".join((author or "").split())[:120] or "الإدارة", body=text)
    db.add(c)
    await db.flush()
    if partner is None:
        # The administration answered: those who took part in the discussion hear it.
        ids = [i for (i,) in (await db.execute(select(PartnerPostComment.partner_id).where(
            PartnerPostComment.post_id == post.id, PartnerPostComment.partner_id.isnot(None),
            PartnerPostComment.deleted_at.is_(None)).distinct())).all()]
        live = [i for (i,) in (await db.execute(select(Partner.id).where(
            Partner.id.in_(ids), Partner.status == "approved"))).all()] if ids else []
        notify.push_only(db, live, "centre_reply", f"💬 ردّت الإدارة: {post.title}", _short(text),
                         {"post_id": str(post.id), "centre": "1"})
    return c


async def delete_comment(db: AsyncSession, comment_id: str, *, partner: Optional[Partner] = None) -> bool:
    try:
        cid = UUID(str(comment_id))
    except ValueError:
        return False
    c = await db.get(PartnerPostComment, cid)
    if c is None or c.deleted_at is not None or (partner is not None and c.partner_id != partner.id):
        return False
    c.deleted_at = core.now()
    await db.flush()
    return True


async def comments_since(db: AsyncSession, after) -> list[dict]:
    """Marketers' comments since `after` (the administration's alerts)."""
    rows = (await db.execute(select(PartnerPostComment, PartnerPost.title).join(
        PartnerPost, PartnerPost.id == PartnerPostComment.post_id).where(
        PartnerPostComment.created_at > after, PartnerPostComment.partner_id.isnot(None),
        PartnerPostComment.deleted_at.is_(None), PartnerPost.deleted_at.is_(None))
        .order_by(PartnerPostComment.created_at).limit(100))).all()
    return [{**comment_view(c), "post_id": str(c.post_id), "post_title": title} for c, title in rows]


# ── requests to change the bank ──

def _bank_now(p: Partner) -> Optional[dict]:
    if not p.payout_method:
        return None
    return {"name": core.bank_label(p), "account_no": p.payout_account_no,
            "holder_name": p.payout_holder or p.full_name}


def bank_request_view(r: PartnerBankRequest, partner: Optional[Partner] = None) -> dict:
    out = {"id": str(r.id), "partner_id": str(r.partner_id), "status": r.status,
           "holder_name": r.holder, "bank_name": r.bank_name, "account_no": r.account_no,
           "reason": r.reason, "note": r.note, "old": json.loads(r.old) if r.old else None,
           "decided_by": r.decided_by,
           "created_at": r.created_at.isoformat() if r.created_at else None,
           "decided_at": r.decided_at.isoformat() if r.decided_at else None}
    if partner is not None:
        out["partner"] = {"id": str(partner.id), "full_name": partner.full_name, "phone": partner.phone_e164,
                          "code": partner.code}
    return out


async def request_bank(db: AsyncSession, p: Partner, *, holder: str, bank_name: str, account_no: str,
                       reason: str) -> PartnerBankRequest:
    holder = " ".join((holder or "").split())[:120]
    bank = " ".join((bank_name or "").split())[:120]
    no = "".join((account_no or "").split())[:64]
    why = _clean(reason, 600)
    if len(holder) < 3:
        raise err("اكتب اسم المستلم كاملاً", 422, "bank_holder", "Write the recipient's full name")
    if len(bank) < 2:
        raise err("اكتب اسم الحساب البنكي", 422, "bank_name", "Write the bank account's name")
    if not re.match(r"^[0-9A-Za-z+\-]{3,64}$", no):
        raise err("رقم الحساب غير صالح", 422, "bank_account", "The account number is not valid")
    if len(why) < 3:
        raise err("اكتب سبب التغيير", 422, "bank_reason", "Write why you are changing it")
    now_ = _bank_now(p) or {}
    if (now_.get("name"), now_.get("account_no"), now_.get("holder_name")) == (bank, no, holder):
        raise err("هذه هي بيانات بنكك الحالية", 409, "bank_same", "These are your current bank details")
    # A new request replaces the one still waiting.
    for old in (await db.execute(select(PartnerBankRequest).where(
            PartnerBankRequest.partner_id == p.id, PartnerBankRequest.status == "pending")
            .with_for_update())).scalars().all():
        await db.delete(old)
    r = PartnerBankRequest(partner_id=p.id, holder=holder, bank_name=bank, account_no=no, reason=why,
                           old=json.dumps(now_, ensure_ascii=False) if now_ else None)
    db.add(r)
    await db.flush()
    return r


async def bank_request_of(db: AsyncSession, partner_id) -> Optional[dict]:
    """His latest request while it waits, or the refusal he has not replaced."""
    r = (await db.execute(select(PartnerBankRequest).where(PartnerBankRequest.partner_id == partner_id)
                          .order_by(PartnerBankRequest.created_at.desc()).limit(1))).scalar_one_or_none()
    if r is None or r.status == "approved":
        return None
    return bank_request_view(r)


async def decide_bank_request(db: AsyncSession, request_id: str, *, approve: bool, note: Optional[str],
                              actor: Optional[str]) -> tuple[PartnerBankRequest, Partner]:
    try:
        rid = UUID(str(request_id))
    except ValueError:
        raise err("الطلب غير موجود", 404, "bank_request", "Request not found")
    r = (await db.execute(select(PartnerBankRequest).where(PartnerBankRequest.id == rid)
                          .with_for_update())).scalar_one_or_none()
    if r is None:
        raise err("الطلب غير موجود", 404, "bank_request", "Request not found")
    p = await core.lock_partner(db, r.partner_id)
    if r.status != "pending":
        raise err("تم البت في هذا الطلب من قبل", 409, "bank_request_done", "This request is already decided")
    r.decided_at, r.decided_by = core.now(), (actor or "")[:120] or None
    r.note = _clean(note, 500) or None
    if approve:
        r.status = "approved"
        p.payout_method, p.bank_name = core.BANK_TEXT, r.bank_name
        p.payout_account_no, p.payout_holder = r.account_no, r.holder
        await db.flush()
        await core.bank_account(db, p)          # his receiving account follows at once
        await notify.add(db, p, "bank_approved",
                         ar=("✅ تم اعتماد بنكك الجديد", f"{r.bank_name} · {r.account_no} · {r.holder}"),
                         en=("✅ Your new bank is approved", f"{r.bank_name} · {r.account_no} · {r.holder}"),
                         data={"request_id": str(r.id)})
    else:
        r.status = "rejected"
        await notify.add(db, p, "bank_rejected",
                         ar=("لم تتم الموافقة على تغيير البنك", r.note or "بقي بنكك كما هو."),
                         en=("Your bank change was not approved", r.note or "Your bank stays as it is."),
                         data={"request_id": str(r.id)})
    await db.flush()
    return r, p


async def bank_requests(db: AsyncSession, *, status: str = "pending", after=None, limit: int = 200) -> list[dict]:
    conds = [Partner.status != "deleted"]
    if status != "all":
        conds.append(PartnerBankRequest.status == status)
    if after is not None:
        conds.append(PartnerBankRequest.created_at > after)
    rows = (await db.execute(select(PartnerBankRequest, Partner).join(
        Partner, Partner.id == PartnerBankRequest.partner_id).where(*conds)
        .order_by(PartnerBankRequest.created_at.desc()).limit(limit))).all()
    return [bank_request_view(r, p) for r, p in rows]


async def bank_requests_waiting(db: AsyncSession) -> int:
    return int((await db.execute(select(func.count()).select_from(PartnerBankRequest).join(
        Partner, Partner.id == PartnerBankRequest.partner_id).where(
        PartnerBankRequest.status == "pending", Partner.status != "deleted"))).scalar() or 0)
