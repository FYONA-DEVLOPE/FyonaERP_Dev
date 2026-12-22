"""«الشروحات التعليمية» (owner 22-12c).

The administration writes titled sections and, inside each, videos (a
YouTube link, a title, a short description and the parts a viewer can jump
to). Users and marketers have their own, separate lists:

    users     personal · business_mobile · business_desktop
    partners  personal · business_mobile · business_desktop · partners_app

Each list is shown or hidden by a switch of its own. The films live on
YouTube: the server keeps only these few rows, the apps keep nothing.
"""
from __future__ import annotations

import json
import re
from typing import Optional
from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import PartnerSetting, TutorialSection, TutorialVideo

TRACKS = {"users": ("personal", "business_mobile", "business_desktop"),
          "partners": ("personal", "business_mobile", "business_desktop", "partners_app")}
MAX_SECTIONS, MAX_VIDEOS, MAX_CHAPTERS = 60, 80, 40
_YT = re.compile(r"^[A-Za-z0-9_-]{11}$")


class TutorialError(Exception):
    def __init__(self, message: str, status: int = 422):
        super().__init__(message)
        self.message, self.status = message, status


def youtube_id(raw: str) -> Optional[str]:
    """The video's id from any YouTube link (watch, youtu.be, shorts, embed, live) or the id itself."""
    raw = (raw or "").strip()
    if _YT.match(raw):
        return raw
    m = re.search(r"(?:youtu\.be/|youtube(?:-nocookie)?\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/|live/|v/))"
                  r"([A-Za-z0-9_-]{11})(?![A-Za-z0-9_-])", raw)
    return m.group(1) if m else None


def seconds(raw) -> Optional[int]:
    """«1:05», «01:02:03», «75» or 75 → seconds."""
    if isinstance(raw, (int, float)) and not isinstance(raw, bool):
        return int(raw) if 0 <= raw < 86400 else None
    text = str(raw or "").strip().translate(str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789"))
    if not re.fullmatch(r"\d{1,5}(:\d{1,2}){0,2}", text):
        return None
    total = 0
    for part in text.split(":"):
        total = total * 60 + int(part)
    return total if total < 86400 else None


def _line(v, limit: int) -> str:
    return " ".join(str(v or "").split())[:limit]


def clean_chapters(raw) -> list:
    """Valid parts only, in the order of their time; the same second once."""
    out, seen = [], set()
    for c in raw if isinstance(raw, list) else []:
        if not isinstance(c, dict):
            continue
        t, title = seconds(c.get("t")), _line(c.get("title_ar"), 80)
        if t is None or not title or t in seen:
            continue
        seen.add(t)
        out.append({"t": t, "title_ar": title, "title_en": _line(c.get("title_en"), 80)})
    return sorted(out, key=lambda c: c["t"])[:MAX_CHAPTERS]


def _check(audience: str, track: str) -> None:
    if track not in TRACKS.get(audience, ()):
        raise TutorialError("قسم الشروحات غير معروف")


# ── the switches ──

def _switches(stored) -> dict:
    out = {a: {t: False for t in tracks} for a, tracks in TRACKS.items()}
    for a, tracks in (stored or {}).items() if isinstance(stored, dict) else []:
        for t, v in (tracks or {}).items() if isinstance(tracks, dict) and a in out else []:
            if t in out[a]:
                out[a][t] = bool(v)
    return out


async def switches(db: AsyncSession) -> dict:
    row = (await db.execute(select(PartnerSetting).where(PartnerSetting.key == "tutorials"))).scalar_one_or_none()
    try:
        return _switches(json.loads(row.value) if row else {})
    except ValueError:
        return _switches({})


async def set_switch(db: AsyncSession, audience: str, track: str, on: bool, actor: Optional[str] = None) -> dict:
    _check(audience, track)
    row = (await db.execute(select(PartnerSetting).where(PartnerSetting.key == "tutorials")
                            .with_for_update())).scalar_one_or_none()
    cur = _switches(json.loads(row.value) if row else {})
    cur[audience][track] = bool(on)
    if row is None:
        db.add(PartnerSetting(key="tutorials", value=json.dumps(cur), updated_by=actor))
    else:
        row.value, row.updated_by = json.dumps(cur), actor
    await db.flush()
    return cur


# ── views ──

def video_view(v: TutorialVideo) -> dict:
    try:
        chapters = json.loads(v.chapters or "[]")
    except ValueError:
        chapters = []
    return {"id": str(v.id), "section_id": str(v.section_id), "title_ar": v.title_ar,
            "title_en": v.title_en or v.title_ar, "about_ar": v.about_ar or "", "about_en": v.about_en or "",
            "youtube_id": v.youtube_id, "chapters": chapters, "duration_sec": int(v.duration_sec or 0),
            "thumb": f"https://i.ytimg.com/vi/{v.youtube_id}/hqdefault.jpg", "position": v.position}


async def _tree(db: AsyncSession, audience: str, tracks) -> dict:
    secs = (await db.execute(select(TutorialSection).where(
        TutorialSection.audience == audience, TutorialSection.track.in_(list(tracks)))
        .order_by(TutorialSection.position, TutorialSection.created_at))).scalars().all()
    vids = (await db.execute(select(TutorialVideo).where(
        TutorialVideo.section_id.in_([s.id for s in secs] or [None]))
        .order_by(TutorialVideo.position, TutorialVideo.created_at))).scalars().all() if secs else []
    by = {}
    for v in vids:
        by.setdefault(v.section_id, []).append(video_view(v))
    out = {t: [] for t in tracks}
    for s in secs:
        out[s.track].append({"id": str(s.id), "title_ar": s.title_ar, "title_en": s.title_en or s.title_ar,
                             "position": s.position, "videos": by.get(s.id, [])})
    return out


async def admin_tree(db: AsyncSession) -> dict:
    """Everything, for FYONA Control: both audiences, every list, its switch."""
    sw = await switches(db)
    out = {}
    for audience, tracks in TRACKS.items():
        tree = await _tree(db, audience, tracks)
        out[audience] = [{"track": t, "enabled": sw[audience][t], "sections": tree[t]} for t in tracks]
    return out


async def for_viewer(db: AsyncSession, audience: str, tracks=None) -> list:
    """The lists a viewer may open: switched on, with at least one video.
    Sections without a video are left out."""
    sw = await switches(db)
    wanted = [t for t in (tracks or TRACKS[audience]) if t in TRACKS[audience] and sw[audience][t]]
    tree = await _tree(db, audience, wanted)
    out = []
    for t in wanted:
        sections = [s for s in tree[t] if s["videos"]]
        if sections:
            out.append({"track": t, "sections": sections})
    return out


async def any_for(db: AsyncSession, audience: str, tracks=None) -> bool:
    return bool(await for_viewer(db, audience, tracks))


# ── writes (administration) ──

async def _section(db: AsyncSession, section_id: str) -> TutorialSection:
    try:
        row = await db.get(TutorialSection, UUID(str(section_id)))
    except ValueError:
        row = None
    if row is None:
        raise TutorialError("القسم غير موجود", 404)
    return row


async def _video(db: AsyncSession, video_id: str) -> TutorialVideo:
    try:
        row = await db.get(TutorialVideo, UUID(str(video_id)))
    except ValueError:
        row = None
    if row is None:
        raise TutorialError("الفيديو غير موجود", 404)
    return row


async def add_section(db: AsyncSession, audience: str, track: str, title_ar: str, title_en: str = "",
                      actor: Optional[str] = None) -> TutorialSection:
    _check(audience, track)
    title = _line(title_ar, 120)
    if not title:
        raise TutorialError("اكتب عنوان القسم")
    n, last = (await db.execute(select(func.count(), func.max(TutorialSection.position)).where(
        TutorialSection.audience == audience, TutorialSection.track == track))).one()
    if n >= MAX_SECTIONS:
        raise TutorialError(f"أقصى عدد للأقسام {MAX_SECTIONS}")
    row = TutorialSection(audience=audience, track=track, title_ar=title, title_en=_line(title_en, 120) or None,
                          position=(last or 0) + 1, created_by=actor)
    db.add(row)
    await db.flush()
    return row


async def edit_section(db: AsyncSession, section_id: str, change: dict) -> TutorialSection:
    row = await _section(db, section_id)
    if "title_ar" in change:
        title = _line(change["title_ar"], 120)
        if not title:
            raise TutorialError("اكتب عنوان القسم")
        row.title_ar = title
    if "title_en" in change:
        row.title_en = _line(change["title_en"], 120) or None
    await db.flush()
    return row


async def delete_section(db: AsyncSession, section_id: str) -> None:
    row = await _section(db, section_id)
    for v in (await db.execute(select(TutorialVideo).where(TutorialVideo.section_id == row.id))).scalars().all():
        await db.delete(v)
    await db.delete(row)
    await db.flush()


def _video_fields(change: dict, *, new: bool) -> dict:
    out = {}
    if new or "title_ar" in change:
        out["title_ar"] = _line(change.get("title_ar"), 160)
        if not out["title_ar"]:
            raise TutorialError("اكتب عنوان الفيديو")
    if "title_en" in change:
        out["title_en"] = _line(change["title_en"], 160) or None
    if "about_ar" in change:
        out["about_ar"] = _line(change["about_ar"], 400) or None
    if "about_en" in change:
        out["about_en"] = _line(change["about_en"], 400) or None
    if new or "url" in change:
        vid = youtube_id(change.get("url") or "")
        if vid is None:
            raise TutorialError("رابط يوتيوب غير صحيح — الصق رابط الفيديو كما هو من يوتيوب")
        out["youtube_id"] = vid
    if "chapters" in change:
        raw = change["chapters"] if isinstance(change["chapters"], list) else []
        clean = clean_chapters(raw)
        if len(clean) != len(raw):
            raise TutorialError("جزء غير صالح: اكتب عنوان الجزء ووقته مثل 1:30 بدون تكرار الوقت")
        out["chapters"] = json.dumps(clean, ensure_ascii=False)
    if "duration_sec" in change:
        d = seconds(change["duration_sec"])
        if d is None:
            raise TutorialError("مدة الفيديو غير صالحة — اكتبها مثل 4:30")
        out["duration_sec"] = d
    return out


async def add_video(db: AsyncSession, section_id: str, change: dict, actor: Optional[str] = None) -> TutorialVideo:
    sec = await _section(db, section_id)
    fields = _video_fields(change, new=True)
    n, last = (await db.execute(select(func.count(), func.max(TutorialVideo.position)).where(
        TutorialVideo.section_id == sec.id))).one()
    if n >= MAX_VIDEOS:
        raise TutorialError(f"أقصى عدد للفيديوهات في القسم {MAX_VIDEOS}")
    row = TutorialVideo(section_id=sec.id, position=(last or 0) + 1, created_by=actor, **fields)
    db.add(row)
    await db.flush()
    return row


async def edit_video(db: AsyncSession, video_id: str, change: dict) -> TutorialVideo:
    row = await _video(db, video_id)
    for k, v in _video_fields(change, new=False).items():
        setattr(row, k, v)
    await db.flush()
    return row


async def delete_video(db: AsyncSession, video_id: str) -> None:
    await db.delete(await _video(db, video_id))
    await db.flush()


async def reorder(db: AsyncSession, kind: str, ids: list) -> None:
    """Write the order the administration dragged: sections of one list, or videos of one section."""
    model = TutorialSection if kind == "sections" else TutorialVideo
    rows = []
    for raw in ids:
        try:
            row = await db.get(model, UUID(str(raw)))
        except ValueError:
            row = None
        if row is None:
            raise TutorialError("عنصر غير موجود", 404)
        rows.append(row)
    scope = {(r.audience, r.track) if kind == "sections" else r.section_id for r in rows}
    if len(scope) > 1:
        raise TutorialError("الترتيب داخل قائمة واحدة فقط")
    for i, row in enumerate(rows):
        row.position = i + 1
    await db.flush()
