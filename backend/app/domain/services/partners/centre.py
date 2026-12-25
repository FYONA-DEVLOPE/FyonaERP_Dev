"""«مركز الإدارة والمراقبة» of FYONA Partners and the requests to change the
receiving bank (owner 24-12-2026).

* The administration publishes a post — a marketing plan, a promotion, an
  event, news, a workshop or an announcement — with written details and its
  files (pictures, PDF, short videos) or a video link. Publishing rings the
  phone of EVERY approved marketer at once; the post is read inside the
  centre, with a discussion under it. The ordinary notification list is not
  touched.
* Owner 25-12c: the administration picks the template a post is shown in, and
  for each post — and each independent discussion room, for everyone or for
  chosen governorates — which abilities marketers have (reply, react, attach
  a picture, edit …) and stops or reopens the discussion whenever it wants.
* A marketer asks to change his bank; nothing changes until the
  administration approves. A refusal may carry a reason he reads.
"""
from __future__ import annotations

import json
import os
import re
import uuid as uuid_lib
from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

from sqlalchemy import delete, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import (Partner, PartnerBankRequest, PartnerPost,
                                                  PartnerPostComment, PartnerPostMark)
from app.domain.services.partners import core, notify

KINDS = {
    "plan": ("خطة تسويقية", "Marketing plan", "📋"),
    "promotion": ("عرض ترويجي", "Promotion", "🎁"),
    "event": ("فعالية", "Event", "🎉"),
    "news": ("خبر", "News", "📰"),
    "workshop": ("ورشة عمل", "Workshop", "🎓"),
    "announcement": ("إعلان", "Announcement", "📣"),
}
# An independent discussion centre: never among the posts, always a chat.
ROOM = "room"
ROOM_LOOK = ("مركز نقاش", "Discussion centre", "💬")

# How a post is shown. The administration chooses; each kind has its own by default.
TEMPLATES = ("classic", "banner", "offer", "alert", "plan", "event", "question", "poll")
TEMPLATE_OF = {"plan": "plan", "promotion": "offer", "event": "event", "workshop": "event",
               "news": "banner", "announcement": "alert"}
LEVELS = ("info", "success", "warning", "urgent")

# What marketers may do, switched one by one for every post and every room.
FEATURES = {
    # key: (on in a post, on in a room)
    "reactions": (True, True),        # react to the post and to messages
    "replies": (True, True),          # answer one particular message
    "images": (False, True),          # attach a picture
    "links": (True, True),            # write links
    "edit": (True, True),             # change his own message (15 minutes)
    "delete": (True, True),           # delete his own message
    "names": (True, True),            # marketers' names (off: «مسوق» only)
    "members": (False, True),         # how many are inside, and who
    "views": (False, False),          # how many saw it
    "results": (True, True),          # the poll's result after voting
    "report": (True, True),           # report a message to the administration
    "approval": (False, False),       # a message waits for the administration
    "ring_all": (False, False),       # every message rings everybody
    "ring_admin": (False, True),      # the administration's messages ring everybody
}
SLOW = (0, 10, 30, 60, 300, 900, 3600)
REACTIONS = ("👍", "❤️", "🔥", "👏", "😂", "😮", "🙏")
EDIT_MINUTES = 15
IMAGE_MAX = 8 * 1024 * 1024
_LINK = re.compile(r"(https?://|www\.|\b[a-z0-9-]+\.(com|net|org|io|me|app|link|xyz|info)\b)", re.I)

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


def _list(raw) -> list:
    return raw if isinstance(raw, list) else []


def _when(raw) -> Optional[str]:
    if not raw:
        return None
    try:
        at = datetime.fromisoformat(str(raw).replace("Z", "+00:00"))
    except ValueError:
        raise err("التاريخ غير صالح", 422, "centre_date", "The date is not valid")
    return (at if at.tzinfo else at.replace(tzinfo=timezone.utc)).astimezone(timezone.utc).isoformat()


def _line(raw, limit: int) -> str:
    return " ".join(str(raw or "").split())[:limit]


def clean_options(raw: Optional[dict], kind: str) -> dict:
    """Only what the centre knows, each value within its limits."""
    raw = raw if isinstance(raw, dict) else {}
    room = kind == ROOM
    given = raw.get("features") if isinstance(raw.get("features"), dict) else {}
    out = {
        "template": raw.get("template") if raw.get("template") in TEMPLATES else TEMPLATE_OF.get(kind, "classic"),
        "features": {k: bool(given.get(k, d[1 if room else 0])) for k, d in FEATURES.items()},
        "slow": raw.get("slow") if raw.get("slow") in SLOW else 0,
        "level": raw.get("level") if raw.get("level") in LEVELS else "info",
        "ack": bool(raw.get("ack")),
        "closes_at": _when(raw.get("closes_at")),
        "rules": _clean(raw.get("rules"), 600),
        "regions": [],
    }
    for r in _list(raw.get("regions"))[:60]:
        if isinstance(r, dict) and r.get("country") and r.get("id") is not None:
            out["regions"].append({"country": str(r["country"])[:2].upper(), "id": str(r["id"])[:24],
                                   "ar": _line(r.get("ar"), 160), "en": _line(r.get("en") or r.get("ar"), 160)})
    steps = [x for x in (_line(s, 160) for s in _list(raw.get("steps"))[:30]) if x]
    if steps:
        out["steps"] = steps
    offer = raw.get("offer") if isinstance(raw.get("offer"), dict) else {}
    offer = {"price": _line(offer.get("price"), 40), "old": _line(offer.get("old"), 40),
             "code": _line(offer.get("code"), 40), "ends_at": _when(offer.get("ends_at"))}
    if any(offer.values()):
        out["offer"] = offer
    event = raw.get("event") if isinstance(raw.get("event"), dict) else {}
    event = {"starts_at": _when(event.get("starts_at")), "place": _line(event.get("place"), 160),
             "rsvp": bool(event.get("rsvp", True))}
    if event["starts_at"] or event["place"]:
        out["event"] = event
    poll = raw.get("poll") if isinstance(raw.get("poll"), dict) else {}
    choices = []
    for c in _list(poll.get("choices"))[:10]:
        text = _line(c.get("text") if isinstance(c, dict) else c, 120)
        if text:
            cid = str(c.get("id") or "")[:12] if isinstance(c, dict) else ""
            choices.append({"id": cid or uuid_lib.uuid4().hex[:8], "text": text})
    if choices:
        if len(choices) < 2:
            raise err("أضف خيارين على الأقل للتصويت", 422, "centre_poll", "A poll needs at least two choices")
        out["poll"] = {"question": _line(poll.get("question"), 200), "choices": choices, "multi": bool(poll.get("multi"))}
    elif out["template"] == "poll":
        raise err("أضف خيارات التصويت", 422, "centre_poll", "Add the poll's choices")
    return out


def options_of(post: PartnerPost) -> dict:
    try:
        raw = json.loads(post.options or "{}")
    except ValueError:
        raw = {}
    # A post from before the templates keeps the look and rules it had.
    if not raw:
        raw = {"template": "classic"}
    try:
        return clean_options(raw, post.kind)
    except core.PartnerError:
        return clean_options({"template": "classic"}, post.kind)


def is_for(post: PartnerPost, p: Partner) -> bool:
    """No governorate chosen = everybody."""
    regions = options_of(post)["regions"]
    return not regions or any(r["country"] == (p.geo_country or "") and r["id"] in ("", p.geo_region or "-")
                              for r in regions)


def is_open(post: PartnerPost) -> bool:
    ends = options_of(post)["closes_at"]
    return bool(post.comments_on) and not (ends and datetime.fromisoformat(ends) <= core.now())


def post_view(post: PartnerPost, *, comments: int = 0, seen_at=None, admin: bool = False) -> dict:
    ar, en, mark = ROOM_LOOK if post.kind == ROOM else KINDS.get(post.kind, KINDS["announcement"])
    out = {
        "id": str(post.id), "kind": post.kind, "kind_ar": ar, "kind_en": en, "mark": mark,
        "title": post.title, "body": post.body, "link": post.link,
        "files": [{"id": f["id"], "kind": f["kind"], "name": f["name"], "mime": f["mime"], "size": f["size"]}
                  for f in _files(post)],
        "comments_on": bool(post.comments_on) if admin else is_open(post), "open": is_open(post),
        "pinned": bool(post.pinned), "comments": int(comments), "room": post.kind == ROOM,
        "options": options_of(post),
        "published_at": post.published_at.isoformat() if post.published_at else None,
        "created_at": post.created_at.isoformat() if post.created_at else None,
    }
    if admin:
        out["created_by"] = post.created_by
        out["draft"] = post.published_at is None
    else:
        out["new"] = bool(post.published_at and (seen_at is None or post.published_at > seen_at))
    return out


def _comment_file(c: PartnerPostComment) -> Optional[dict]:
    try:
        return json.loads(c.file) if c.file else None
    except ValueError:
        return None


def comment_view(c: PartnerPostComment, *, viewer=None, names: bool = True) -> dict:
    mine = viewer is not None and c.partner_id == viewer
    f = _comment_file(c)
    return {"id": str(c.id),
            "author": c.author if names or c.partner_id is None or mine or viewer is None else "مسوق",
            "admin": c.partner_id is None, "body": c.body, "mine": mine,
            # Who wrote it is the administration's to know, not another marketer's.
            "partner_id": str(c.partner_id) if c.partner_id and viewer is None else None,
            "reply_to": str(c.reply_to) if c.reply_to else None, "pinned": bool(c.pinned),
            "waiting": bool(c.waiting), "edited": c.edited_at is not None,
            "file": {k: f[k] for k in ("id", "kind", "name", "mime", "size")} if f else None,
            "created_at": c.created_at.isoformat() if c.created_at else None}


async def _counts(db: AsyncSession, ids: list) -> dict:
    if not ids:
        return {}
    return dict((await db.execute(select(PartnerPostComment.post_id, func.count()).where(
        PartnerPostComment.post_id.in_(ids), PartnerPostComment.deleted_at.is_(None),
        PartnerPostComment.waiting.is_(False))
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
                     limit: int = 50, offset: int = 0, viewer: Optional[Partner] = None,
                     rooms: bool = False) -> list[dict]:
    conds = [PartnerPost.deleted_at.is_(None),
             PartnerPost.kind == ROOM if rooms else PartnerPost.kind != ROOM]
    if not admin:
        conds.append(PartnerPost.published_at.isnot(None))
    if kind in KINDS:
        conds.append(PartnerPost.kind == kind)
    rows = (await db.execute(select(PartnerPost).where(*conds).order_by(
        PartnerPost.pinned.desc(), func.coalesce(PartnerPost.published_at, PartnerPost.created_at).desc())
        .limit(limit).offset(offset))).scalars().all()
    if viewer is not None:
        rows = [r for r in rows if is_for(r, viewer)]
    counts = await _counts(db, [r.id for r in rows])
    out = [post_view(r, comments=counts.get(r.id, 0), seen_at=seen_at, admin=admin) for r in rows]
    await _decorate(db, rows, out, viewer=viewer, admin=admin)
    return out


async def _marks(db: AsyncSession, ids: list, kinds=None) -> list[PartnerPostMark]:
    if not ids:
        return []
    q = select(PartnerPostMark).where(PartnerPostMark.post_id.in_(ids))
    if kinds:
        q = q.where(PartnerPostMark.kind.in_(kinds))
    return list((await db.execute(q)).scalars().all())


def _tally(marks, kind: str, target) -> dict:
    out: dict = {}
    for m in marks:
        if m.kind == kind and m.target == target:
            out[m.value] = out.get(m.value, 0) + 1
    return out


async def _decorate(db: AsyncSession, rows, out: list[dict], *, viewer: Optional[Partner], admin: bool) -> None:
    """Reactions, votes, confirmations and what is new, for a list of posts."""
    ids = [r.id for r in rows]
    marks = await _marks(db, ids, None if admin else ("react", "vote", "ack", "rsvp", "step", "view", "mute", "ban"))
    last: dict = {}
    if ids:
        newest = select(PartnerPostComment).where(
            PartnerPostComment.post_id.in_(ids), PartnerPostComment.deleted_at.is_(None),
            PartnerPostComment.waiting.is_(False)).distinct(PartnerPostComment.post_id).order_by(
            PartnerPostComment.post_id, PartnerPostComment.created_at.desc())
        last = {c.post_id: c for c in (await db.execute(newest)).scalars().all()}
    waiting = dict((await db.execute(select(PartnerPostComment.post_id, func.count()).where(
        PartnerPostComment.post_id.in_(ids), PartnerPostComment.waiting.is_(True),
        PartnerPostComment.deleted_at.is_(None)).group_by(PartnerPostComment.post_id))).all()) if ids and admin else {}
    for r, v in zip(rows, out):
        own = [m for m in marks if m.post_id == r.id]
        opt = v["options"]
        v["reactions"] = _tally(own, "react", r.id)
        votes = _tally(own, "vote", r.id)
        voters = len({m.partner_id for m in own if m.kind == "vote"})
        acks = sum(1 for m in own if m.kind == "ack")
        views = len({m.partner_id for m in own if m.kind == "view"})
        c = last.get(r.id)
        if c is not None:
            seen = comment_view(c, viewer=viewer.id if viewer is not None else None, names=opt["features"]["names"])
            v["last"] = {k: seen[k] for k in ("author", "admin", "mine", "body", "file", "created_at")}
        if admin:
            v.update(votes=votes, voters=voters, acks=acks, views=views, waiting=int(waiting.get(r.id, 0)),
                     rsvp=_tally(own, "rsvp", r.id), reports=sum(1 for m in own if m.kind == "report"))
            continue
        mine = [m for m in own if viewer is not None and m.partner_id == viewer.id]
        voted = [m.value for m in mine if m.kind == "vote"]
        seen_at = max((m.at for m in mine if m.kind == "view"), default=None)
        fresh = [PartnerPostComment.post_id == r.id, PartnerPostComment.deleted_at.is_(None),
                 PartnerPostComment.waiting.is_(False)]
        if seen_at is not None:
            fresh.append(PartnerPostComment.created_at > seen_at)
        if viewer is not None:
            fresh.append(or_(PartnerPostComment.partner_id.is_(None), PartnerPostComment.partner_id != viewer.id))
        v["unread"] = int((await db.execute(select(func.count()).select_from(PartnerPostComment).where(*fresh)))
                          .scalar() or 0) if r.kind == ROOM else 0
        v["my_seen"] = seen_at is not None
        v["my"] = {"react": next((m.value for m in mine if m.kind == "react" and m.target == r.id), None),
                   "vote": voted, "ack": any(m.kind == "ack" for m in mine),
                   "rsvp": next((m.value for m in mine if m.kind == "rsvp"), None),
                   "steps": sorted(int(m.value) for m in mine if m.kind == "step" and m.value.isdigit()),
                   "mute": any(m.kind == "mute" for m in mine), "banned": any(m.kind == "ban" for m in mine)}
        if "poll" in opt:
            v["voters"] = voters
            if voted and opt["features"]["results"]:
                v["votes"] = votes
        if opt["features"]["views"]:
            v["views"] = views


async def _mark(db: AsyncSession, post: PartnerPost, p: Partner, kind: str, value: str = "", target=None,
                *, only: bool = True, on: Optional[bool] = None) -> bool:
    """Sets or clears one mark. ``only`` = one value at a time. True when it is on."""
    target = target or post.id
    q = select(PartnerPostMark).where(PartnerPostMark.target == target, PartnerPostMark.partner_id == p.id,
                                      PartnerPostMark.kind == kind)
    have = list((await db.execute(q)).scalars().all())
    same = next((m for m in have if m.value == value), None)
    turn_on = (same is None) if on is None else on
    for m in have:
        if (m is same and not turn_on) or (m is not same and only):
            await db.delete(m)
    if turn_on and same is None:
        await db.flush()
        db.add(PartnerPostMark(post_id=post.id, target=target, partner_id=p.id, kind=kind, value=value))
    elif turn_on and same is not None:
        same.at = core.now()
    await db.flush()
    return turn_on


async def _message(db: AsyncSession, post: PartnerPost, comment_id: str) -> PartnerPostComment:
    try:
        c = await db.get(PartnerPostComment, UUID(str(comment_id)))
    except ValueError:
        c = None
    if c is None or c.deleted_at is not None or c.post_id != post.id:
        raise err("الرسالة غير موجودة", 404, "centre_message", "Message not found")
    return c


async def mark(db: AsyncSession, post: PartnerPost, p: Partner, kind: str, value: str = "",
               comment_id: Optional[str] = None) -> None:
    """One tap of a marketer. The same tap again takes it back (except «قرأت»)."""
    opt = options_of(post)
    value = str(value or "")[:24]
    target = None
    if comment_id:
        if kind not in ("react", "report"):
            raise err("غير متاح", 422, "centre_mark", "Not available")
        target = (await _message(db, post, comment_id)).id
    if kind == "react":
        if not opt["features"]["reactions"] or value not in REACTIONS:
            raise err("التفاعل غير متاح هنا", 403, "centre_react", "Reactions are off here")
        await _mark(db, post, p, "react", value, target)
    elif kind == "report" and target is not None:
        if not opt["features"]["report"]:
            raise err("البلاغات غير متاحة هنا", 403, "centre_report", "Reports are off here")
        await _mark(db, post, p, "report", "", target, on=True)
    elif kind == "vote":
        poll = opt.get("poll")
        if not poll or value not in [c["id"] for c in poll["choices"]]:
            raise err("الخيار غير موجود", 422, "centre_vote", "No such choice")
        if not is_open(post) and opt["closes_at"]:
            raise err("انتهى التصويت", 403, "centre_closed", "The poll is over")
        await _mark(db, post, p, "vote", value, only=not poll["multi"])
    elif kind == "ack" and opt["ack"]:
        await _mark(db, post, p, "ack", on=True)
    elif kind == "rsvp" and opt.get("event", {}).get("rsvp") and value in ("yes", "maybe", "no"):
        await _mark(db, post, p, "rsvp", value)
    elif kind == "step" and value.isdigit() and int(value) < len(opt.get("steps", [])):
        await _mark(db, post, p, "step", value, only=False)
    elif kind == "mute":
        await _mark(db, post, p, "mute")
    else:
        raise err("غير متاح", 422, "centre_mark", "Not available")


async def see(db: AsyncSession, post: PartnerPost, p: Partner) -> None:
    await _mark(db, post, p, "view", on=True)


async def full_post(db: AsyncSession, post: PartnerPost, *, viewer: Optional[Partner] = None) -> dict:
    """A post or a room with its messages, as this reader may see it."""
    items = await comments(db, post, viewer=viewer.id if viewer is not None else None)
    view = post_view(post, comments=sum(1 for x in items if not x["waiting"]), admin=viewer is None,
                     seen_at=viewer.centre_seen_at if viewer is not None else None)
    await _decorate(db, [post], [view], viewer=viewer, admin=viewer is None)
    if viewer is None or view["options"]["features"]["members"]:
        rows = (await db.execute(select(Partner.id, Partner.full_name).where(Partner.id.in_(
            select(PartnerPostMark.partner_id).where(PartnerPostMark.post_id == post.id, PartnerPostMark.kind == "view")))
            .order_by(Partner.full_name).limit(300))).all()
        view["members"] = len(rows)
        if viewer is None or view["options"]["features"]["names"]:
            view["member_names"] = [n for _i, n in rows]
    if viewer is None:
        view["audience"] = len(await audience(db, post))
    return {"post": view, "comments": items, "marks": list(REACTIONS)}


async def audience(db: AsyncSession, post: PartnerPost, *, ring: bool = False) -> list:
    """The approved marketers it is for (``ring``: without those who silenced it)."""
    people = (await db.execute(select(Partner).where(Partner.status == "approved"))).scalars().all()
    ids = [p.id for p in people if is_for(post, p)]
    if ring and ids:
        quiet = {i for (i,) in (await db.execute(select(PartnerPostMark.partner_id).where(
            PartnerPostMark.post_id == post.id, PartnerPostMark.kind == "mute"))).all()}
        ids = [i for i in ids if i not in quiet]
    return ids


async def insight(db: AsyncSession, post: PartnerPost) -> dict:
    """For the administration: who saw it, who did not, who confirmed, voted
    or is coming, and the messages marketers reported."""
    marks = await _marks(db, [post.id])
    ids = set(await audience(db, post)) | {m.partner_id for m in marks}
    people = {p.id: p for p in (await db.execute(select(Partner).where(Partner.id.in_(ids)))).scalars().all()} if ids else {}
    reported: dict = {}
    for m in marks:
        if m.kind == "report":
            reported[str(m.target)] = reported.get(str(m.target), 0) + 1
    out = []
    for pid, p in people.items():
        own = [m for m in marks if m.partner_id == pid]
        seen = max((m.at for m in own if m.kind == "view"), default=None)
        out.append({"id": str(pid), "name": p.full_name, "region": p.geo_region_ar,
                    "seen_at": seen.isoformat() if seen else None, "ack": any(m.kind == "ack" for m in own),
                    "vote": [m.value for m in own if m.kind == "vote"],
                    "rsvp": next((m.value for m in own if m.kind == "rsvp"), None),
                    "steps": sum(1 for m in own if m.kind == "step"), "banned": any(m.kind == "ban" for m in own)})
    out.sort(key=lambda x: (x["seen_at"] is None, x["name"]))
    return {"people": out, "reported": reported}


async def ban(db: AsyncSession, post: PartnerPost, partner_id: str, on: bool) -> None:
    """Stops one marketer from writing here (he still reads)."""
    try:
        p = await db.get(Partner, UUID(str(partner_id)))
    except ValueError:
        p = None
    if p is None:
        raise err("المسوق غير موجود", 404, "partner", "Marketer not found")
    await _mark(db, post, p, "ban", on=on)


async def unread(db: AsyncSession, p: Partner) -> int:
    """New posts for him, and the rooms with messages he has not read."""
    conds = [PartnerPost.deleted_at.is_(None), PartnerPost.published_at.isnot(None), PartnerPost.kind != ROOM]
    if p.centre_seen_at is not None:
        conds.append(PartnerPost.published_at > p.centre_seen_at)
    posts = [x for x in (await db.execute(select(PartnerPost).where(*conds))).scalars().all() if is_for(x, p)]
    rooms = await list_posts(db, viewer=p, rooms=True)
    return len(posts) + sum(1 for r in rooms if (r["unread"] or not r["my_seen"]) and not r["my"]["mute"])


async def save_post(db: AsyncSession, post: Optional[PartnerPost], *, kind: str, title: str, body: str,
                    link: Optional[str], comments_on: bool, pinned: bool, actor: Optional[str],
                    options: Optional[dict] = None) -> PartnerPost:
    if kind not in KINDS and kind != ROOM:
        raise err("نوع المنشور غير معروف", 422, "centre_kind", "Unknown kind of post")
    title = " ".join((title or "").split())[:200]
    if len(title) < 2:
        raise err("اكتب عنوان المنشور", 422, "centre_title", "Write the post's title")
    # Everything is checked before anything is written.
    link = clean_link(link)
    chosen = json.dumps(clean_options(options, kind), ensure_ascii=False) if options is not None else None
    if post is None:
        post = PartnerPost(created_by=(actor or "")[:120] or None, files="[]")
        db.add(post)
    elif (post.kind == ROOM) != (kind == ROOM):
        raise err("لا يتحول المنشور إلى مركز نقاش", 422, "centre_kind", "A post does not become a discussion centre")
    if chosen is not None:
        post.options = chosen
    post.kind, post.title, post.body = kind, title, _clean(body, 8000)
    post.link, post.comments_on, post.pinned = link, bool(comments_on), bool(pinned)
    await db.flush()
    return post


def _store(post_id, name: str, data: bytes, *, images_only: bool = False) -> dict:
    """Checks the bytes, keeps the file and returns its row."""
    if not data:
        raise err("الملف فارغ", 400, "centre_file", "The file is empty")
    mime = sniff(data[:16])
    if images_only:
        if mime is None or not mime.startswith("image/"):
            raise err("أرفق صورة فقط", 415, "centre_file_type", "Attach a picture only")
        if len(data) > IMAGE_MAX:
            raise err("حجم الصورة يتجاوز 8 ميجابايت", 413, "centre_file_big", "The picture is over 8 MB")
    if len(data) > FILE_MAX:
        raise err("حجم الملف يتجاوز 24 ميجابايت — للفيديو الطويل ضع رابطه", 413, "centre_file_big",
                  "The file is over 24 MB — for a long video add its link")
    if mime is None:
        raise err("الملفات المقبولة: صورة، PDF، أو فيديو MP4", 415, "centre_file_type",
                  "Accepted files: a picture, a PDF or an MP4 video")
    os.makedirs(files_dir(), mode=0o700, exist_ok=True)
    fid = uuid_lib.uuid4().hex
    stored = f"{post_id}-{fid[:12]}{EXT[mime]}"
    full = os.path.join(files_dir(), stored)
    with open(full, "wb") as fh:
        fh.write(data)
    os.chmod(full, 0o600)
    shown = " ".join(os.path.basename((name or "").replace("\\", "/")).split())[:120] or stored
    return {"id": fid, "kind": file_kind(mime), "name": shown, "file": stored, "mime": mime, "size": len(data)}


async def add_file(db: AsyncSession, post: PartnerPost, *, name: str, data: bytes) -> dict:
    files = _files(post)
    if len(files) >= FILES_PER_POST:
        raise err(f"الحد {FILES_PER_POST} ملفات للمنشور الواحد", 400, "centre_files", f"A post takes up to {FILES_PER_POST} files")
    entry = _store(post.id, name, data)
    post.files = json.dumps(files + [entry], ensure_ascii=False)
    await db.flush()
    return entry


async def any_file(db: AsyncSession, post: PartnerPost, file_id: str) -> Optional[dict]:
    """A file of the post, or the picture of one of its messages."""
    hit = file_of(post, file_id)
    if hit is not None or not re.fullmatch(r"[0-9a-f]{32}", file_id or ""):
        return hit
    rows = (await db.execute(select(PartnerPostComment).where(
        PartnerPostComment.post_id == post.id, PartnerPostComment.deleted_at.is_(None),
        PartnerPostComment.file.contains(file_id)))).scalars().all()
    return next((x for x in map(_comment_file, rows) if x and x["id"] == file_id), None)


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
    ids = await audience(db, post)
    ar, _en, mark = ROOM_LOOK if post.kind == ROOM else KINDS[post.kind]
    body = _short(post.body) or ar
    return notify.push_only(db, ids, f"centre_{post.kind}", f"{mark} {ar}: {post.title}", body,
                            {"post_id": str(post.id), "centre": "1"})


async def delete_post(db: AsyncSession, post: PartnerPost) -> list[str]:
    post.deleted_at = core.now()
    sent = [_comment_file(c) for c in (await db.execute(select(PartnerPostComment).where(
        PartnerPostComment.post_id == post.id, PartnerPostComment.file.isnot(None)))).scalars().all()]
    paths = [x for x in (file_path(f["file"]) for f in [*_files(post), *filter(None, sent)]) if x]
    await db.flush()
    return paths


async def comments(db: AsyncSession, post: PartnerPost, *, viewer=None, limit: int = 300) -> list[dict]:
    """The newest messages, oldest first. A waiting one is seen by its writer
    and by the administration only."""
    conds = [PartnerPostComment.post_id == post.id, PartnerPostComment.deleted_at.is_(None)]
    if viewer is not None:
        conds.append(or_(PartnerPostComment.waiting.is_(False), PartnerPostComment.partner_id == viewer))
    rows = list(reversed((await db.execute(select(PartnerPostComment).where(*conds)
                                           .order_by(PartnerPostComment.created_at.desc()).limit(limit))).scalars().all()))
    marks = await _marks(db, [post.id], ("react", "report")) if rows else []
    names = options_of(post)["features"]["names"]
    out = []
    for c in rows:
        v = comment_view(c, viewer=viewer, names=names)
        v["reactions"] = _tally(marks, "react", c.id)
        if viewer is not None:
            v["my_react"] = next((m.value for m in marks if m.kind == "react" and m.target == c.id
                                  and m.partner_id == viewer), None)
        else:
            v["reports"] = sum(1 for m in marks if m.kind == "report" and m.target == c.id)
        out.append(v)
    return out


async def _may_write(db: AsyncSession, post: PartnerPost, partner: Partner, opt: dict, text: str) -> None:
    if not is_open(post):
        raise err("أوقفت الإدارة النقاش هنا" if post.kind == ROOM else "التعليقات مغلقة على هذا المنشور", 403,
                  "centre_closed", "The discussion is closed")
    if (await db.execute(select(PartnerPostMark.id).where(
            PartnerPostMark.post_id == post.id, PartnerPostMark.partner_id == partner.id,
            PartnerPostMark.kind == "ban"))).first() is not None:
        raise err("أوقفت الإدارة مشاركتك في هذا النقاش", 403, "centre_banned",
                  "The administration stopped you from writing here")
    if not opt["features"]["links"] and _LINK.search(text):
        raise err("الروابط غير مسموحة في هذا النقاش", 422, "centre_links", "Links are not allowed here")
    if opt["slow"]:
        last = (await db.execute(select(func.max(PartnerPostComment.created_at)).where(
            PartnerPostComment.post_id == post.id, PartnerPostComment.partner_id == partner.id))).scalar()
        left = opt["slow"] - (core.now() - last).total_seconds() if last is not None else 0
        if left > 0:
            raise err(f"انتظر {int(left) + 1} ثانية قبل رسالتك التالية", 429, "centre_slow",
                      f"Wait {int(left) + 1} seconds before your next message")


async def add_comment(db: AsyncSession, post: PartnerPost, *, partner: Optional[Partner], author: str,
                      body: str, reply_to: Optional[str] = None, picture: Optional[tuple] = None) -> PartnerPostComment:
    opt = options_of(post)
    text = _clean(body, 1500)
    if partner is not None:
        await _may_write(db, post, partner, opt, text)
        if picture is not None and not opt["features"]["images"]:
            raise err("إرفاق الصور غير متاح هنا", 403, "centre_images", "Pictures are off here")
    if not text and picture is None:
        raise err("اكتب تعليقك", 422, "centre_comment", "Write your comment")
    answered = None
    if reply_to and (partner is None or opt["features"]["replies"]):
        answered = await _message(db, post, reply_to)
    c = PartnerPostComment(post_id=post.id, partner_id=partner.id if partner is not None else None,
                           author=" ".join((author or "").split())[:120] or "الإدارة", body=text,
                           reply_to=answered.id if answered is not None else None,
                           waiting=partner is not None and opt["features"]["approval"], pinned=False)
    if picture is not None:
        c.file = json.dumps(_store(post.id, picture[0], picture[1], images_only=True), ensure_ascii=False)
    db.add(c)
    await db.flush()
    if not c.waiting:
        await _ring(db, post, c, opt, answered)
    return c


async def _ring(db: AsyncSession, post: PartnerPost, c: PartnerPostComment, opt: dict, answered) -> None:
    """Who hears a message: everybody when the administration chose so; else
    those who took part hear its answers, and whoever was answered."""
    everyone = opt["features"]["ring_all"] or (c.partner_id is None and opt["features"]["ring_admin"])
    ids: list = []
    if everyone:
        ids = await audience(db, post, ring=True)
    else:
        if c.partner_id is None:
            ids = [i for (i,) in (await db.execute(select(PartnerPostComment.partner_id).where(
                PartnerPostComment.post_id == post.id, PartnerPostComment.partner_id.isnot(None),
                PartnerPostComment.deleted_at.is_(None)).distinct())).all()]
        elif answered is not None and answered.partner_id is not None:
            ids = [answered.partner_id]
        allowed = set(await audience(db, post, ring=True)) if ids else set()
        ids = [i for i in ids if i in allowed]
    ids = [i for i in ids if i != c.partner_id]
    if c.partner_id is None:
        title = f"💬 الإدارة في {post.title}" if post.kind == ROOM else f"💬 ردّت الإدارة: {post.title}"
    else:
        title = f"💬 {c.author if opt['features']['names'] else 'مسوق'} — {post.title}"
    notify.push_only(db, ids, "centre_message" if post.kind == ROOM else "centre_reply", title,
                     _short(c.body) or "📷 صورة", {"post_id": str(post.id), "centre": "1"})


async def edit_comment(db: AsyncSession, comment_id: str, *, partner: Partner, body: str) -> PartnerPostComment:
    try:
        c = await db.get(PartnerPostComment, UUID(str(comment_id)))
    except ValueError:
        c = None
    if c is None or c.deleted_at is not None or c.partner_id != partner.id:
        raise err("الرسالة غير موجودة", 404, "centre_message", "Message not found")
    post = await get_post(db, str(c.post_id), published=True)
    opt = options_of(post)
    if not opt["features"]["edit"] or not is_open(post):
        raise err("تعديل الرسائل غير متاح هنا", 403, "centre_edit", "Editing is off here")
    if core.now() - c.created_at > timedelta(minutes=EDIT_MINUTES):
        raise err(f"يمكن التعديل خلال {EDIT_MINUTES} دقيقة من الإرسال", 403, "centre_edit_late",
                  f"A message can be edited within {EDIT_MINUTES} minutes")
    text = _clean(body, 1500)
    if not text:
        raise err("اكتب رسالتك", 422, "centre_comment", "Write your message")
    if not opt["features"]["links"] and _LINK.search(text):
        raise err("الروابط غير مسموحة في هذا النقاش", 422, "centre_links", "Links are not allowed here")
    c.body, c.edited_at = text, core.now()
    # A changed message is looked at again where the administration reads first.
    c.waiting = opt["features"]["approval"]
    await db.flush()
    return c


async def moderate(db: AsyncSession, post: PartnerPost, comment_id: str, action: str) -> None:
    c = await _message(db, post, comment_id)
    if action == "approve":
        if c.waiting:
            c.waiting = False
            await db.flush()
            answered = await db.get(PartnerPostComment, c.reply_to) if c.reply_to else None
            await _ring(db, post, c, options_of(post), answered)
    elif action in ("pin", "unpin"):
        c.pinned = action == "pin"
    elif action == "clear":                      # the reports were looked at
        await db.execute(delete(PartnerPostMark).where(PartnerPostMark.target == c.id, PartnerPostMark.kind == "report"))
    else:
        raise err("غير متاح", 422, "centre_action", "Not available")
    await db.flush()


async def delete_comment(db: AsyncSession, comment_id: str, *, partner: Optional[Partner] = None) -> bool:
    try:
        cid = UUID(str(comment_id))
    except ValueError:
        return False
    c = await db.get(PartnerPostComment, cid)
    if c is None or c.deleted_at is not None or (partner is not None and c.partner_id != partner.id):
        return False
    if partner is not None:
        post = await db.get(PartnerPost, c.post_id)
        if post is not None and not options_of(post)["features"]["delete"]:
            raise err("حذف الرسائل غير متاح هنا", 403, "centre_delete", "Deleting is off here")
    c.deleted_at = core.now()
    c.file, stale = None, _comment_file(c)
    await db.flush()
    full = file_path(stale["file"]) if stale else None
    if full:
        os.remove(full)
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
