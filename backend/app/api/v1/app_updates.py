"""FYONA update management (owner, 02-12 — round 2).

Releases per platform (android / ios / windows): version, build, optional or
forced, Arabic/English «what's new» bullets, staged rollout (0–100 %) and a
halt switch for a bad version. Stored as platform configuration (no user
data). The app asks ``GET /app/update`` — public, cheap, never required:
a failed check never blocks the app.

Staged rollout is deterministic per install: the same device stays in or out
of a stage as the percentage grows. Windows packages are uploaded here and
served from this server with their SHA-256 and size, which the app verifies
before it runs anything.
"""
from __future__ import annotations

import hashlib
import os
import re
import uuid
from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy.ext.asyncio import AsyncSession

from ...api.deps import require_admin_perm
from ...api.responses import ok
from ...core.database import get_db
from ...core.paths import UPLOAD_ROOT
from ...domain.services.admin_settings_service import AdminSettingsService

router = APIRouter()

KEY = "app_releases"
PLATFORMS = ("android", "ios", "windows", "admin_windows", "admin_android", "partners_android")
# Served from this server as a file the app installs itself (owner 12-12):
# the users' computer edition and the admin app on Windows and Android.
# Users' phones update from their stores only.
# The marketers' app (FYONA Partners, owner 17-12) is not in any store: it
# updates itself from here the same way, always as a required update.
PACKAGED = {"windows": (".exe", ".msix"), "admin_windows": (".exe",), "admin_android": (".apk",),
            "partners_android": (".apk",)}
ALWAYS_FORCED = ("admin_windows", "admin_android", "partners_android")
KINDS = ("optional", "forced")
STATUSES = ("active", "halted")
PACKAGE_DIR = "app_releases"
MAX_PACKAGE = 400 * 1024 * 1024
_VERSION = re.compile(r"^\d{1,4}\.\d{1,4}\.\d{1,4}$")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


async def _load(db: AsyncSession) -> list[dict]:
    rows = await AdminSettingsService(db)._get_json(KEY, [])
    return rows if isinstance(rows, list) else []


async def _save(db: AsyncSession, rows: list[dict]) -> None:
    await AdminSettingsService(db)._set_json(KEY, rows)


def bucket(install_id: str, release_id: str) -> int:
    """0–99, stable for one install and one release."""
    h = hashlib.sha256(f"{install_id}:{release_id}".encode()).digest()
    return int.from_bytes(h[:4], "big") % 100


def in_rollout(rel: dict, install_id: str) -> bool:
    pct = int(rel.get("rollout", 100))
    if pct >= 100:
        return True
    if pct <= 0 or not install_id:
        return False
    return bucket(install_id, rel["id"]) < pct


def decide(rows: list[dict], platform: str, build: int, install_id: str) -> dict:
    """The update this install should see, and the notes of its own build."""
    mine = [r for r in rows if r.get("platform") == platform]
    current = next((r for r in mine if int(r.get("build", 0)) == build), None)
    newer = [r for r in mine if r.get("status") == "active" and int(r.get("build", 0)) > build
             and in_rollout(r, install_id)]
    update = None
    if newer:
        best = max(newer, key=lambda r: int(r["build"]))
        # Skipping past a forced release keeps it forced; a halted (bad)
        # installed version must move to the good one.
        forced = any(r.get("kind") == "forced" for r in newer) or (
            current is not None and current.get("status") == "halted")
        update = {
            "id": best["id"], "version": best["version"], "build": int(best["build"]),
            "kind": "forced" if forced else "optional",
            "notes_ar": best.get("notes_ar") or [], "notes_en": best.get("notes_en") or [],
            "store_url": best.get("store_url") or None,
        }
        pkg = best.get("package") if platform in PACKAGED else None
        if platform in PACKAGED:
            if not pkg:
                update = None  # nothing to install yet
            else:
                update.update({"download_path": f"/app/update/package/{best['id']}",
                               "sha256": pkg["sha256"], "size": pkg["size"],
                               "file_ext": os.path.splitext(pkg["file"])[1]})
    whats_new = None
    if current is not None and (current.get("notes_ar") or current.get("notes_en")):
        whats_new = {"version": current["version"], "build": int(current["build"]),
                     "notes_ar": current.get("notes_ar") or [], "notes_en": current.get("notes_en") or []}
    return {"update": update, "whats_new": whats_new}


# ── public: the app's check ─────────────────────────────────────────────────

@router.get("/app/update")
async def check_update(
    platform: str = Query(..., max_length=16),
    build: int = Query(..., ge=0, le=10**9),
    install_id: str = Query("", max_length=80),
    db: AsyncSession = Depends(get_db),
):
    if platform not in PLATFORMS:
        raise HTTPException(400, detail="منصة غير معروفة")
    out = decide(await _load(db), platform, build, install_id)
    if platform in ("android", "ios", "windows"):
        out["experience"] = await experience_for_app(db)
    return ok(out)


@router.get("/app/update/package/{release_id}")
async def download_package(release_id: str, db: AsyncSession = Depends(get_db)):
    rel = next((r for r in await _load(db) if r.get("id") == release_id), None)
    pkg = (rel or {}).get("package")
    if not rel or rel.get("status") != "active" or not pkg:
        raise HTTPException(404, detail="الحزمة غير متاحة")
    path = os.path.join(UPLOAD_ROOT, PACKAGE_DIR, os.path.basename(pkg["file"]))
    if not os.path.isfile(path):
        raise HTTPException(404, detail="الحزمة غير متاحة")
    return FileResponse(path, media_type="application/octet-stream",
                        filename=pkg.get("name") or f"FYONA-{rel['version']}-setup{os.path.splitext(pkg['file'])[1]}",
                        headers={"X-Content-SHA256": pkg["sha256"], "Cache-Control": "no-store"})


# ── admin: «إدارة التحديثات» ────────────────────────────────────────────────

def _bullets(v) -> list[str]:
    if v is None:
        return []
    items = v if isinstance(v, list) else str(v).splitlines()
    out = [str(x).strip().lstrip("-•·* ").strip() for x in items]
    out = [x for x in out if x]
    if len(out) > 60 or any(len(x) > 300 for x in out):
        raise HTTPException(400, detail="الملاحظات: 60 نقطة كحد أقصى و300 حرف لكل نقطة")
    return out


class ReleaseIn(BaseModel):
    platform: str
    version: str = Field(..., max_length=20)
    build: int = Field(..., ge=1, le=10**9)
    kind: str = "optional"
    notes_ar: list[str] | str | None = None
    notes_en: list[str] | str | None = None
    rollout: int = Field(100, ge=0, le=100)
    store_url: Optional[str] = Field(None, max_length=300)


class ReleasePatch(BaseModel):
    kind: Optional[str] = None
    notes_ar: list[str] | str | None = None
    notes_en: list[str] | str | None = None
    rollout: Optional[int] = Field(None, ge=0, le=100)
    status: Optional[str] = None
    store_url: Optional[str] = Field(None, max_length=300)


def _check_store_url(u: Optional[str]) -> Optional[str]:
    if not u:
        return None
    if not re.match(r"^https://(play\.google\.com|apps\.apple\.com)/", u):
        raise HTTPException(400, detail="رابط المتجر يجب أن يكون من Google Play أو App Store")
    return u


def _require_ios_store_url(platform: str, url: Optional[str]) -> None:
    """An iPhone can only update from the App Store: an iOS release without
    its link showed nothing at all on iPhones (owner 05-12)."""
    if platform == "ios" and not url:
        raise HTTPException(400, detail="رابط App Store مطلوب لإصدارات iOS")


@router.get("/admin/app-releases")
async def list_releases(db: AsyncSession = Depends(get_db), _=Depends(require_admin_perm("admin_controls", "read"))):
    rows = sorted(await _load(db), key=lambda r: (r.get("platform", ""), -int(r.get("build", 0))))
    return ok({"releases": rows})


@router.post("/admin/app-releases")
async def create_release(body: ReleaseIn, db: AsyncSession = Depends(get_db),
                         _=Depends(require_admin_perm("admin_controls", "update"))):
    if body.platform not in PLATFORMS or body.kind not in KINDS:
        raise HTTPException(400, detail="منصة أو نوع غير صالح")
    if not _VERSION.match(body.version):
        raise HTTPException(400, detail="رقم الإصدار بصيغة 1.4.134")
    _require_ios_store_url(body.platform, _check_store_url(body.store_url))
    rows = await _load(db)
    if any(r["platform"] == body.platform and int(r["build"]) == body.build for r in rows):
        raise HTTPException(409, detail="هذا الرقم موجود لهذه المنصة")
    rel = {"id": uuid.uuid4().hex[:12], "platform": body.platform, "version": body.version,
           "build": body.build, "kind": body.kind, "notes_ar": _bullets(body.notes_ar),
           "notes_en": _bullets(body.notes_en), "rollout": body.rollout, "status": "active",
           "store_url": _check_store_url(body.store_url), "created_at": _now(), "package": None}
    rows.append(rel)
    await _save(db, rows)
    return ok({"release": rel})


@router.put("/admin/app-releases/{release_id}")
async def update_release(release_id: str, body: ReleasePatch, db: AsyncSession = Depends(get_db),
                         _=Depends(require_admin_perm("admin_controls", "update"))):
    rows = await _load(db)
    rel = next((r for r in rows if r.get("id") == release_id), None)
    if rel is None:
        raise HTTPException(404, detail="الإصدار غير موجود")
    patch = body.model_dump(exclude_unset=True)
    if "kind" in patch and patch["kind"] not in KINDS:
        raise HTTPException(400, detail="نوع غير صالح")
    if "status" in patch and patch["status"] not in STATUSES:
        raise HTTPException(400, detail="حالة غير صالحة")
    for k in ("notes_ar", "notes_en"):
        if k in patch:
            patch[k] = _bullets(patch[k])
    if "store_url" in patch:
        patch["store_url"] = _check_store_url(patch["store_url"])
        _require_ios_store_url(rel.get("platform", ""), patch["store_url"])
    rel.update(patch)
    rel["updated_at"] = _now()
    if patch.get("status") == "halted":
        rel["halted_at"] = _now()
    await _save(db, rows)
    return ok({"release": rel})


@router.delete("/admin/app-releases/{release_id}")
async def delete_release(release_id: str, db: AsyncSession = Depends(get_db),
                         _=Depends(require_admin_perm("admin_controls", "update"))):
    rows = await _load(db)
    rel = next((r for r in rows if r.get("id") == release_id), None)
    if rel is None:
        raise HTTPException(404, detail="الإصدار غير موجود")
    if rel.get("package"):
        path = os.path.join(UPLOAD_ROOT, PACKAGE_DIR, os.path.basename(rel["package"]["file"]))
        try:
            os.remove(path)
        except OSError:
            pass
    await _save(db, [r for r in rows if r.get("id") != release_id])
    return ok({"deleted": release_id})


@router.post("/admin/app-releases/{release_id}/package")
async def upload_package(release_id: str, package: UploadFile = File(...), db: AsyncSession = Depends(get_db),
                         _=Depends(require_admin_perm("admin_controls", "update"))):
    rows = await _load(db)
    rel = next((r for r in rows if r.get("id") == release_id), None)
    if rel is None or rel.get("platform") not in PACKAGED:
        raise HTTPException(404, detail="الحزمة لإصدار يُثبَّت من هذا الخادم فقط (ويندوز أو تطبيق الأدمن)")
    ext = os.path.splitext(package.filename or "")[1].lower()
    if ext not in PACKAGED[rel["platform"]]:
        raise HTTPException(400, detail="نوع الملف لا يطابق المنصة: " + " أو ".join(PACKAGED[rel["platform"]]))
    folder = os.path.join(UPLOAD_ROOT, PACKAGE_DIR)
    old = rel.get("package")
    rel["package"] = await _store(package, release_id, ext)
    await _save(db, rows)
    if old:
        try:
            os.remove(os.path.join(folder, os.path.basename(old["file"])))
        except OSError:
            pass
    return ok({"release": rel})


async def _store(package: UploadFile, release_id: str, ext: str) -> dict:
    """Writes the uploaded file under a name of ours; its size and SHA-256
    are what the app checks before it runs anything."""
    folder = os.path.join(UPLOAD_ROOT, PACKAGE_DIR)
    os.makedirs(folder, exist_ok=True)
    name = f"{release_id}_{uuid.uuid4().hex}{ext}"
    path = os.path.join(folder, name)
    digest, size = hashlib.sha256(), 0
    try:
        with open(path, "wb") as f:
            while chunk := await package.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_PACKAGE:
                    raise HTTPException(413, detail="الحزمة أكبر من 400 ميجا")
                digest.update(chunk)
                f.write(chunk)
    except BaseException:
        try:
            os.remove(path)
        except OSError:
            pass
        raise
    if size == 0:
        os.remove(path)
        raise HTTPException(400, detail="الملف فارغ")
    return {"file": name, "sha256": digest.hexdigest(), "size": size, "uploaded_at": _now(),
            "name": os.path.basename(package.filename or "")[:120] or None}


# ── one step: the file names its app (owner 12-12) ──────────────────────────

_NAMED = re.compile(r"(\d{1,4}\.\d{1,4}\.\d{1,4})[+_\-. ](\d{1,9})(?=\D*$)")
APP_NAMES = {"windows": "فيونا للمستخدمين — ويندوز", "admin_windows": "تطبيق الأدمن — ويندوز",
             "admin_android": "تطبيق الأدمن — أندرويد", "partners_android": "تطبيق المسوقين — أندرويد"}


def detect_package(filename: str) -> dict:
    """Which app a build file is, from its name as the build produces it:

    * ``FYONA-ERP-Setup-1.4.140-6232.exe``      → the users' computer edition
    * ``FYONA_Control_Setup-1.7.8-22.exe``      → the admin app, Windows
    * ``FYONA_Control-1.7.8-22.apk``            → the admin app, Android
    * ``FYONA_Partners-1.0.3-4.apk``            → the marketers' app, Android

    Never guessed: a name that does not say which app and which version is
    refused, so a wrong file cannot stop the users' copies.
    """
    name = os.path.basename(filename or "").strip()
    low, ext = name.lower(), os.path.splitext(name)[1].lower()
    partners = "partners" in low
    admin = ("control" in low or "admin" in low) and not partners
    users = "erp" in low
    if ext == ".apk":
        if partners:
            platform = "partners_android"
        elif not admin:
            raise HTTPException(400, detail="ملف APK يُقبل لتطبيق الأدمن أو تطبيق المسوقين فقط — تحديث جوال المستخدمين يكون برابط المتجر")
        else:
            platform = "admin_android"
    elif ext in (".exe", ".msix"):
        if partners or admin == users:
            raise HTTPException(400, detail="اسم الملف لا يحدد التطبيق. ارفع الملف باسمه الأصلي: FYONA-ERP-Setup-… للمستخدمين أو FYONA_Control_Setup-… للأدمن")
        platform = "admin_windows" if admin else "windows"
        if ext not in PACKAGED[platform]:
            raise HTTPException(400, detail="نوع الملف لا يطابق التطبيق")
    else:
        raise HTTPException(400, detail="الملف يجب أن يكون exe (ويندوز) أو apk (أدمن أو مسوقين أندرويد)")
    # «… (1).exe»: a browser's second download of the same file.
    m = _NAMED.search(re.sub(r"\s*\(\d+\)$", "", os.path.splitext(name)[0]))
    if not m:
        raise HTTPException(400, detail="اسم الملف لا يحمل رقم الإصدار والبناء (مثال: FYONA-ERP-Setup-1.4.140-6232.exe). ارفعه باسمه الأصلي دون تغيير")
    return {"platform": platform, "app": APP_NAMES[platform], "version": m.group(1),
            "build": int(m.group(2)), "ext": ext, "name": name}


@router.get("/admin/app-releases/detect")
async def detect(name: str = Query(..., max_length=200),
                 _=Depends(require_admin_perm("admin_controls", "read"))):
    return ok(detect_package(name))


@router.post("/admin/app-releases/upload")
async def upload_release(
    package: UploadFile = File(...),
    notes_ar: str = Form("", max_length=8000),
    notes_en: str = Form("", max_length=8000),
    kind: str = Form("forced", max_length=20),
    db: AsyncSession = Depends(get_db),
    _=Depends(require_admin_perm("admin_controls", "update")),
):
    """Upload the build file, write what changed (one change per line),
    publish. The admin app is always a required update: every older copy
    stops at the update window until it has installed this one. The users'
    computer edition may be published as optional (owner 16-12): it then
    waits in the profile under «التحديثات» until the user installs it."""
    found = detect_package(package.filename or "")
    if kind not in KINDS:
        raise HTTPException(400, detail="نوع التحديث غير معروف")
    if found["platform"] in ALWAYS_FORCED:
        kind = "forced"
    notes = _bullets(notes_ar)
    if not notes:
        raise HTTPException(400, detail="اكتب وصف التعديلات — كل تعديل في سطر")
    rows = await _load(db)
    newest = max((int(r.get("build", 0)) for r in rows if r.get("platform") == found["platform"]), default=0)
    if found["build"] <= newest:
        raise HTTPException(409, detail=f"رقم البناء في الملف ({found['build']}) ليس أحدث من المنشور ({newest}) — لن يراه أحد")
    rid = uuid.uuid4().hex[:12]
    pkg = await _store(package, rid, found["ext"])
    rel = {"id": rid, "platform": found["platform"], "version": found["version"], "build": found["build"],
           "kind": kind, "notes_ar": notes, "notes_en": _bullets(notes_en), "rollout": 100,
           "status": "active", "store_url": None, "created_at": _now(), "package": pkg}
    rows = await _load(db)
    rows.append(rel)
    await _save(db, rows)
    return ok({"release": rel, "app": found["app"]})


# ── experience reports: where the app sends its summaries ───────────────────
#
# The app carries no address or key for the monitoring server. Both are set
# here by the admin server and handed to the app with its update check, so the
# reports are switched on or off for every device without a new build. The
# summaries are counters about the app itself (screens, freezes, failures) —
# never names, amounts or anything a user typed — and go straight from the
# device to the monitoring server; nothing of them is stored here.

EXPERIENCE_KEY = "app_experience_reports_v1"


class ExperienceIn(BaseModel):
    enabled: bool
    url: str = Field("", max_length=300)
    key: str = Field("", max_length=200)
    window_s: int = Field(900, ge=60, le=3600)


async def _experience(db: AsyncSession) -> dict:
    v = await AdminSettingsService(db)._get_json(EXPERIENCE_KEY, {})
    return v if isinstance(v, dict) else {}


async def experience_for_app(db: AsyncSession) -> Optional[dict]:
    v = await _experience(db)
    if not v.get("enabled") or not v.get("url") or not v.get("key"):
        return None
    return {"url": v["url"], "key": v["key"], "window_s": int(v.get("window_s") or 900)}


def _experience_public(v: dict) -> dict:
    import hashlib
    key = str(v.get("key") or "")
    return {"enabled": bool(v.get("enabled")), "url": v.get("url") or "", "window_s": int(v.get("window_s") or 900),
            "key_id": hashlib.sha256(key.encode()).hexdigest()[:12] if key else ""}


@router.get("/admin/experience-reports")
async def get_experience(db: AsyncSession = Depends(get_db), _=Depends(require_admin_perm("admin_controls", "read"))):
    return ok(_experience_public(await _experience(db)))


@router.put("/admin/experience-reports")
async def set_experience(body: ExperienceIn, db: AsyncSession = Depends(get_db),
                         _=Depends(require_admin_perm("admin_controls", "update"))):
    url = body.url.strip()
    if url and not url.startswith("https://"):
        raise HTTPException(400, detail="عنوان التقارير يجب أن يبدأ بـ https://")
    v = {"enabled": body.enabled, "url": url, "key": body.key.strip(), "window_s": body.window_s}
    await AdminSettingsService(db)._set_json(EXPERIENCE_KEY, v)
    return ok(_experience_public(v))


# ── one sync rule on every device ───────────────────────────────────────────

class SyncRuleIn(BaseModel):
    required: int = Field(..., ge=0, le=99)


@router.get("/admin/sync-rule")
async def get_sync_rule(db: AsyncSession = Depends(get_db), _=Depends(require_admin_perm("admin_controls", "read"))):
    from .business_relay import required_sync_rule
    return ok({"required": await required_sync_rule(db, fresh=True)})


@router.put("/admin/sync-rule")
async def set_sync_rule(body: SyncRuleIn, db: AsyncSession = Depends(get_db),
                        _=Depends(require_admin_perm("admin_controls", "update"))):
    """Set after the update that carries the rule is published for Android,
    iPhone and the computer: copies still on an older rule stop exchanging
    work until they update (nothing of theirs is lost)."""
    from .business_relay import SYNC_RULE_KEY, required_sync_rule
    await AdminSettingsService(db)._set_json(SYNC_RULE_KEY, body.required)
    return ok({"required": await required_sync_rule(db, fresh=True)})
