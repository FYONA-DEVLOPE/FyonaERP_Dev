"""Update management (round 2): optional / forced, staged rollout, halting a
bad version, «what's new» once per version, Windows package integrity."""

import hashlib

import pytest

from app.api.v1.app_updates import bucket, decide
from tests.unit.auth2_support import DeviceKey, env, register  # noqa: F401
from tests.unit.test_admin_center import _as_admin


def rel(id, build, **kw):
    return {"id": id, "platform": kw.pop("platform", "android"), "version": f"1.4.{build}", "build": build,
            "kind": kw.pop("kind", "optional"), "status": kw.pop("status", "active"), "rollout": kw.pop("rollout", 100),
            "notes_ar": kw.pop("notes_ar", ["تحسين"]), "notes_en": ["Better"], **kw}


def test_rules():
    rows = [rel("a", 100, notes_ar=["أ"]), rel("b", 101, kind="forced"), rel("c", 102)]
    d = decide(rows, "android", 100, "x")
    assert d["update"]["build"] == 102 and d["update"]["kind"] == "forced"  # a skipped forced stays forced
    assert d["whats_new"]["notes_ar"] == ["أ"]
    assert decide(rows, "android", 102, "x")["update"] is None
    assert decide(rows, "ios", 1, "x")["update"] is None  # other platform
    # halted: never offered; an install ON a halted build must move.
    rows = [rel("a", 100, status="halted"), rel("b", 101)]
    assert decide(rows, "android", 99, "x")["update"]["build"] == 101
    assert decide(rows, "android", 100, "x")["update"]["kind"] == "forced"
    assert decide([rel("h", 103, status="halted")], "android", 100, "x")["update"] is None


def test_staged_rollout_is_stable_and_proportional():
    ids = [f"install-{i}" for i in range(2000)]
    inside = [i for i in ids if decide([rel("r", 200, rollout=25)], "android", 1, i)["update"]]
    assert 400 < len(inside) < 600
    # growing the stage keeps everyone already in
    wider = {i for i in ids if decide([rel("r", 200, rollout=60)], "android", 1, i)["update"]}
    assert set(inside) <= wider
    assert decide([rel("r", 200, rollout=0)], "android", 1, "x")["update"] is None
    assert bucket("x", "r") == bucket("x", "r")


def test_windows_needs_a_package():
    r = rel("w", 300, platform="windows")
    assert decide([r], "windows", 1, "x")["update"] is None
    r["package"] = {"file": "f.exe", "sha256": "ab" * 32, "size": 10}
    u = decide([r], "windows", 1, "x")["update"]
    assert u["download_path"] == "/app/update/package/w" and u["sha256"] == "ab" * 32


@pytest.mark.asyncio
async def test_admin_flow_and_package(env, monkeypatch, tmp_path):
    import app.api.v1.app_updates as m
    monkeypatch.setattr(m, "UPLOAD_ROOT", str(tmp_path))
    await register(env, DeviceKey())
    h = await _as_admin(env, monkeypatch)
    c = env.client
    r = await c.post("/admin/app-releases", headers=h, json={
        "platform": "windows", "version": "1.4.134", "build": 6200, "kind": "optional",
        "notes_ar": "- سرعة أعلى\n- إصلاحات", "rollout": 100})
    assert r.status_code == 200, r.text
    rid = r.json()["data"]["release"]["id"]
    assert r.json()["data"]["release"]["notes_ar"] == ["سرعة أعلى", "إصلاحات"]
    assert (await c.post("/admin/app-releases", headers=h, json={"platform": "windows", "version": "1.4.134", "build": 6200})).status_code == 409
    assert (await c.get("/app/update", params={"platform": "windows", "build": 6193})).json()["data"]["update"] is None
    blob = b"MZ" + b"\0" * 1000
    r = await c.post(f"/admin/app-releases/{rid}/package", headers=h, files={"package": ("setup.exe", blob, "application/octet-stream")})
    assert r.status_code == 200, r.text
    u = (await c.get("/app/update", params={"platform": "windows", "build": 6193, "install_id": "i"})).json()["data"]["update"]
    assert u["sha256"] == hashlib.sha256(blob).hexdigest() and u["size"] == len(blob)
    got = await c.get(u["download_path"])
    assert got.status_code == 200 and got.content == blob
    # halt: no longer offered nor downloadable
    assert (await c.put(f"/admin/app-releases/{rid}", headers=h, json={"status": "halted"})).status_code == 200
    assert (await c.get("/app/update", params={"platform": "windows", "build": 6193})).json()["data"]["update"] is None
    assert (await c.get(u["download_path"])).status_code == 404
    assert (await c.get("/app/update", params={"platform": "symbian", "build": 1})).status_code == 400
    assert (await c.delete(f"/admin/app-releases/{rid}", headers=h)).status_code == 200
    # iOS needs its App Store link (owner 05-12: a release with none showed
    # nothing on iPhones), on create and on edit.
    ios = {"platform": "ios", "version": "1.4.138", "build": 6400, "kind": "forced", "rollout": 100}
    assert (await c.post("/admin/app-releases", headers=h, json=ios)).status_code == 400
    r = await c.post("/admin/app-releases", headers=h, json={
        **ios, "store_url": "https://apps.apple.com/app/id6839845206"})
    assert r.status_code == 200, r.text
    iid = r.json()["data"]["release"]["id"]
    assert (await c.put(f"/admin/app-releases/{iid}", headers=h, json={"store_url": ""})).status_code == 400


def test_the_file_names_its_app():
    from fastapi import HTTPException
    from app.api.v1.app_updates import detect_package as d
    assert d("FYONA-ERP-Setup-1.4.140-6232.exe") | {"app": 0, "name": 0} == {
        "platform": "windows", "version": "1.4.140", "build": 6232, "ext": ".exe", "app": 0, "name": 0}
    assert d("FYONA_Control_Setup-1.7.8-22.exe")["platform"] == "admin_windows"
    assert d("FYONA_Control_Setup-1.7.8+22.exe")["build"] == 22
    assert d("C:\\Users\\me\\Downloads\\FYONA_Control-1.7.8-22.apk")["platform"] == "admin_android"
    assert d("FYONA-ERP-Setup-1.4.140-6232 (1).exe")["build"] == 6232  # a browser's second download
    # owner 17-12: the marketers' app updates the same way
    assert d("FYONA_Partners-1.0.3-4.apk") | {"name": 0} == {
        "platform": "partners_android", "app": "تطبيق المسوقين — أندرويد", "version": "1.0.3", "build": 4, "ext": ".apk", "name": 0}
    for bad in ("FYONA_Partners-1.0.3-4.exe", "setup.exe", "FYONA-ERP-Setup.exe", "FYONA-ERP-1.4.140-6232.apk", "FYONA-ERP-Control-1.0.0-5.exe",
                "FYONA-ERP-Setup-1.4.140-6232.zip", ""):
        with pytest.raises(HTTPException):
            d(bad)


@pytest.mark.asyncio
async def test_upload_publishes_a_required_update(env, monkeypatch, tmp_path):
    import app.api.v1.app_updates as m
    monkeypatch.setattr(m, "UPLOAD_ROOT", str(tmp_path))
    await register(env, DeviceKey())
    h = await _as_admin(env, monkeypatch)
    c = env.client
    blob = b"MZ" + b"\1" * 3000
    file = {"package": ("FYONA-ERP-Setup-1.4.140-6232.exe", blob, "application/octet-stream")}
    assert (await c.post("/admin/app-releases/upload", files=file, data={"notes_ar": "x"})).status_code in (401, 403)
    assert (await c.post("/admin/app-releases/upload", headers=h, files=file, data={"notes_ar": "  "})).status_code == 400
    assert (await c.get("/admin/app-releases/detect", headers=h, params={"name": "FYONA_Control_Setup-1.7.8-22.exe"})
            ).json()["data"]["app"] == "تطبيق الأدمن — ويندوز"
    r = await c.post("/admin/app-releases/upload", headers=h, files=file,
                     data={"notes_ar": "مزامنة موحدة\n- قارئات الباركود\n\nتسجيل الدخول بجوجل"})
    assert r.status_code == 200, r.text
    rel_ = r.json()["data"]["release"]
    assert (rel_["platform"], rel_["build"], rel_["kind"]) == ("windows", 6232, "forced")
    assert rel_["notes_ar"] == ["مزامنة موحدة", "قارئات الباركود", "تسجيل الدخول بجوجل"]
    # every older users' computer copy is stopped until it updates; phones and the admin app are not touched
    u = (await c.get("/app/update", params={"platform": "windows", "build": 6100})).json()["data"]["update"]
    assert u["kind"] == "forced" and u["sha256"] == hashlib.sha256(blob).hexdigest() and u["file_ext"] == ".exe"
    assert (await c.get(u["download_path"])).content == blob
    assert (await c.get("/app/update", params={"platform": "windows", "build": 6232})).json()["data"]["update"] is None
    for other in ("android", "ios", "admin_windows", "admin_android"):
        assert (await c.get("/app/update", params={"platform": other, "build": 1})).json()["data"]["update"] is None
    # the same or an older build is refused (nobody would see it)
    assert (await c.post("/admin/app-releases/upload", headers=h, files=file, data={"notes_ar": "x"})).status_code == 409
    # the admin app, Windows and Android, the same way
    for name, platform, ext in (("FYONA_Control_Setup-1.7.8-22.exe", "admin_windows", ".exe"),
                                ("FYONA_Control-1.7.8-22.apk", "admin_android", ".apk"),
                                ("FYONA_Partners-1.0.3-22.apk", "partners_android", ".apk")):
        r = await c.post("/admin/app-releases/upload", headers=h, data={"notes_ar": "تحديث الأدمن"},
                         files={"package": (name, b"PK" + name.encode(), "application/octet-stream")})
        assert r.status_code == 200, r.text
        u = (await c.get("/app/update", params={"platform": platform, "build": 21})).json()["data"]["update"]
        assert u["kind"] == "forced" and u["file_ext"] == ext and u["build"] == 22
        assert (await c.get(u["download_path"])).content == b"PK" + name.encode()
    # a marketers' build is never offered to the admin app (and the reverse)
    u = (await c.get("/app/update", params={"platform": "admin_android", "build": 21})).json()["data"]["update"]
    assert u["version"] == "1.7.8"
    r = await c.post("/admin/app-releases/upload", headers=h, data={"notes_ar": "x", "kind": "optional"},
                     files={"package": ("FYONA_Partners-1.0.4-23.apk", b"PK2", "application/octet-stream")})
    assert r.json()["data"]["release"]["kind"] == "forced"
    assert (await c.get("/app/update", params={"platform": "windows", "build": 6232})).json()["data"]["update"] is None
    # owner 16-12: the users' computer edition may be optional; the admin app never is
    r = await c.post("/admin/app-releases/upload", headers=h, data={"notes_ar": "تحسينات", "kind": "optional"},
                     files={"package": ("FYONA-ERP-Setup-1.4.141-6240.exe", b"MZ" + b"\2" * 99, "application/octet-stream")})
    assert r.status_code == 200 and r.json()["data"]["release"]["kind"] == "optional", r.text
    assert (await c.get("/app/update", params={"platform": "windows", "build": 6232})).json()["data"]["update"]["kind"] == "optional"
    r = await c.post("/admin/app-releases/upload", headers=h, data={"notes_ar": "أدمن", "kind": "optional"},
                     files={"package": ("FYONA_Control_Setup-1.7.9-23.exe", b"MZ9", "application/octet-stream")})
    assert r.json()["data"]["release"]["kind"] == "forced"
    assert (await c.post("/admin/app-releases/upload", headers=h, data={"notes_ar": "x", "kind": "sometimes"},
                         files={"package": ("FYONA-ERP-Setup-1.4.142-6241.exe", b"MZ", "application/octet-stream")})).status_code == 400


@pytest.mark.asyncio
async def test_experience_reports_are_set_by_the_admin_and_handed_to_the_users_app_only(env, monkeypatch):
    await register(env, DeviceKey())
    c = env.client
    q = {"platform": "android", "build": 6100}
    assert (await c.get("/app/update", params=q)).json()["data"]["experience"] is None     # nothing set: nothing sent
    body = {"enabled": True, "url": "https://control.example/ingest/v1/client", "key": "app-id-1", "window_s": 900}
    assert (await c.put("/admin/experience-reports", json=body)).status_code in (401, 403)
    h = await _as_admin(env, monkeypatch)
    assert (await c.put("/admin/experience-reports", headers=h, json={**body, "url": "http://plain"})).status_code == 400
    r = await c.put("/admin/experience-reports", headers=h, json=body)
    assert r.status_code == 200, r.text
    # the admin side reads back a fingerprint of the key, never the key
    seen = (await c.get("/admin/experience-reports", headers=h)).json()["data"]
    assert seen["enabled"] is True and seen["key_id"] and "key" not in seen
    assert (await c.get("/app/update", params=q)).json()["data"]["experience"] == {
        "url": body["url"], "key": "app-id-1", "window_s": 900}
    assert "experience" not in (await c.get("/app/update", params={"platform": "admin_windows", "build": 1})).json()["data"]
    # switched off from the admin app: the next check tells every device to stop
    await c.put("/admin/experience-reports", headers=h, json={**body, "enabled": False})
    assert (await c.get("/app/update", params=q)).json()["data"]["experience"] is None


@pytest.mark.asyncio
async def test_one_sync_rule_once_required(env, monkeypatch):
    """A copy on the older rule exchanges nothing once the newer rule is
    required; nothing changes before that, and nothing for updated copies."""
    await register(env, DeviceKey())
    h = await _as_admin(env, monkeypatch)
    c = env.client

    async def relay(rule=None):
        headers = dict(h) | ({"X-Sync-Rule": str(rule)} if rule else {})
        return (await c.post("/business-relay/pull", headers=headers, json={"replica_id": "x"})).status_code

    assert (await c.get("/admin/sync-rule", headers=h)).json()["data"]["required"] == 0
    assert await relay() != 426 and await relay(2) != 426
    assert (await c.put("/admin/sync-rule", json={"required": 2})).status_code in (401, 403)
    assert (await c.put("/admin/sync-rule", headers=h, json={"required": 2})).json()["data"]["required"] == 2
    r = await c.post("/business-relay/push", headers=h, json={"replica_id": "x", "items": []})
    assert r.status_code == 426 and r.json()["detail"]["code"] == "update_required"
    assert await relay(1) == 426 and await relay("x") == 426
    assert await relay(2) != 426 and await relay(3) != 426
    await c.put("/admin/sync-rule", headers=h, json={"required": 0})
    assert await relay() != 426


@pytest.mark.asyncio
async def test_a_setting_that_cannot_be_read_never_stops_the_relay(env, monkeypatch):
    """Found on GitHub 12-12: without the settings table the relay answered
    with an error. Now nothing is required, and the request goes on."""
    import app.api.v1.business_relay as m
    from sqlalchemy import text
    from app.domain.services.admin_settings_service import AdminSettingsService

    await register(env, DeviceKey())
    h = await _as_admin(env, monkeypatch)

    async def broken(self, key, default):
        await self.db.execute(text("SELECT * FROM a_table_that_is_not_there"))

    monkeypatch.setattr(AdminSettingsService, "_get_json", broken)
    m._rule["at"] = 0.0
    r = await env.client.post("/business-relay/pull", headers=h, json={"replica_id": "x"})
    assert r.status_code not in (426, 500), r.text
    assert m._rule["value"] == 0
    m._rule["at"] = 0.0
