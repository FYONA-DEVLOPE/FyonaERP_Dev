"""Backup keys: derived on the server from a master secret (never stored
with the backups), per account, owner-only for a business; Personal server
backups are encrypted by the device and kept in Cloudflare R2, never on
this server's disk."""

from uuid import uuid4

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

import app.main  # noqa: F401 — every model registered (UserBackup relations)
from app.api import deps
from app.api.v1 import backups, storage
from app.core import backup_keys, r2
from app.core.database import get_db


def test_keys_are_per_account_stable_and_need_the_master(monkeypatch):
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "m" * 48)
    u, v = uuid4(), uuid4()
    assert backup_keys.account_key("u", u) == backup_keys.account_key("u", u)
    assert backup_keys.account_key("u", u) != backup_keys.account_key("u", v)
    assert backup_keys.account_key("u", u) != backup_keys.account_key("o", u)
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "n" * 48)
    other = backup_keys.account_key("u", u)
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "m" * 48)
    assert other != backup_keys.account_key("u", u)
    monkeypatch.delenv("FYONA_BACKUP_MASTER_KEY")
    try:
        backup_keys.account_key("u", u)
        raise AssertionError("no master must refuse")
    except HTTPException as e:
        assert e.status_code == 503


def test_business_key_is_owner_only(monkeypatch):
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "m" * 48)
    org = uuid4()
    app = FastAPI()
    app.include_router(storage.router, prefix="/api/v1")
    app.dependency_overrides[deps.get_current_user_uuid] = lambda: uuid4()
    app.dependency_overrides[deps.get_current_org_id] = lambda: str(org)
    app.dependency_overrides[get_db] = lambda: None
    owner = {"ok": True}

    async def fake_owner(db, user_id, org_id):
        if not owner["ok"]:
            raise HTTPException(403, detail="owner only")

    async def some_branches(db, user_id, org_id):
        return False

    from app.domain.services import branch_service
    monkeypatch.setattr(branch_service, "require_owner", fake_owner)
    monkeypatch.setattr(storage, "_reads_every_branch", some_branches)
    c = TestClient(app)
    r = c.get("/api/v1/business-storage/account-key")
    assert r.status_code == 200 and r.json()["data"]["key"] == backup_keys.account_key("o", org)
    owner["ok"] = False
    assert c.get("/api/v1/business-storage/account-key").status_code == 403


def test_employee_of_every_branch_reads_the_last_copy_and_never_writes_it(monkeypatch):
    """Owner 22-12b: a new device opens the store from its last copy on FYONA
    SERVER while the merchant is offline. Reading: the owner, or an employee
    whose membership covers every branch. Writing and deleting: the owner."""
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "m" * 48)
    org = uuid4()
    app = FastAPI()
    app.include_router(storage.router, prefix="/api/v1")
    app.dependency_overrides[deps.get_current_user_uuid] = lambda: uuid4()
    app.dependency_overrides[deps.get_current_org_id] = lambda: str(org)
    app.dependency_overrides[get_db] = lambda: None
    who = {"every_branch": True}

    async def not_owner(db, user_id, org_id):
        raise HTTPException(403, detail="owner only")

    async def every_branch(db, user_id, org_id):
        assert str(org_id) == str(org)
        return who["every_branch"]

    from app.domain.services import branch_service
    monkeypatch.setattr(branch_service, "require_owner", not_owner)
    monkeypatch.setattr(storage, "_reads_every_branch", every_branch)
    seen = []

    async def fake_download(tenant, body):
        seen.append((tenant, body.area))
        return {"success": True, "data": {"url": "https://r2.test/x"}}

    monkeypatch.setattr(storage, "_download", fake_download)
    c = TestClient(app)
    part = {"area": "b", "backup_id": "set-1", "part": "manifest.json"}
    up = {**part, "size": 10}
    assert c.get("/api/v1/business-storage/account-key").status_code == 200
    assert c.post("/api/v1/business-storage/download-url", json=part).status_code == 200
    assert c.post("/api/v1/business-storage/download-urls", json={"items": [part]}).status_code == 200
    assert seen == [(f"o_{org.hex}", "b")] * 2
    # He never writes the account's copy, and never removes one.
    for path, body in (("upload-url", up), ("commit", up), ("upload-urls", {"items": [up]})):
        assert c.post(f"/api/v1/business-storage/{path}", json=body).status_code == 403, path
    # An employee of some branches reads nothing of it.
    who["every_branch"] = False
    assert c.get("/api/v1/business-storage/account-key").status_code == 403
    assert c.post("/api/v1/business-storage/download-url", json=part).status_code == 403
    assert c.post("/api/v1/business-storage/download-urls", json={"items": [part]}).status_code == 403
    assert len(seen) == 2


async def test_every_branch_rule_is_the_live_membership(monkeypatch):
    """The rule itself: an active member with «all branches», of this
    organisation, whose account is active — anything else is refused."""
    asked = {}

    class _Res:
        def __init__(self, row):
            self._row = row

        def first(self):
            return self._row

    class _Db:
        def __init__(self, row):
            self.row = row

        async def execute(self, stmt):
            asked["sql"] = str(stmt)
            return _Res(self.row)

    u, o = uuid4(), uuid4()
    assert await storage._reads_every_branch(_Db((True,)), u, str(o)) is True
    assert await storage._reads_every_branch(_Db((False,)), u, str(o)) is False
    assert await storage._reads_every_branch(_Db(None), u, str(o)) is False
    sql = asked["sql"]
    assert "branch_members.status" in sql and "users.status" in sql and "organization_id" in sql


class _Row:
    pass


class _Db:
    def __init__(self):
        self.added = []

    def add(self, row):
        self.added.append(row)

    async def flush(self):
        pass

    async def commit(self):
        pass

    async def get(self, model, key):
        return None

    async def execute(self, stmt):
        class R:
            def scalar(self):
                return 0

            def scalars(self):
                class S:
                    def all(self):
                        return []
                return S()
        return R()


def test_encrypted_personal_backup_goes_to_r2_not_disk(monkeypatch, tmp_path):
    monkeypatch.setenv("FYONA_BACKUP_MASTER_KEY", "m" * 48)
    user = uuid4()
    put = {}

    async def fake_put(cfg, key, body, content_type="application/octet-stream"):
        put[key] = body

    async def fake_key(db, uid):
        return "a2V5"

    monkeypatch.setattr(r2.R2Config, "from_env", classmethod(lambda cls: r2.R2Config("a", "b", "c", "d")))
    monkeypatch.setattr(r2, "put", fake_put)
    monkeypatch.setattr(backups, "_get_or_create_key", fake_key)
    from app.core import storage as local_storage

    async def no_disk(*a, **k):
        raise AssertionError("must not write to the server disk")

    monkeypatch.setattr(local_storage, "unified_upload", no_disk)
    db = _Db()
    app = FastAPI()
    app.include_router(backups.router, prefix="/api/v1")
    app.dependency_overrides[deps.get_current_user_uuid] = lambda: user
    app.dependency_overrides[get_db] = lambda: db
    # The permission check is not what this test is about: allow.
    for route in app.routes:
        for d in getattr(route, "dependant", None).dependencies if getattr(route, "dependant", None) else []:
            if d.call and getattr(d.call, "__name__", "") not in ("get_current_user_uuid", "get_db"):
                app.dependency_overrides[d.call] = lambda: None
    c = TestClient(app)
    sealed = b"FYBK" + b"\x02" + b"x" * 100
    r = c.post("/api/v1/backups", files={"file": ("b.fybk", sealed, "application/octet-stream")},
               data={"encrypted": "true", "schema_version": "4.0.0", "record_count": "7", "meta": "{}"})
    assert r.status_code == 201, r.text
    assert r.json()["data"]["encrypted"] is True
    assert list(put) and list(put)[0].startswith(f"t/u_{user.hex}/b/personal-v1/")
    assert put[list(put)[0]] == sealed
    # Not a FYBK container: refused.
    bad = c.post("/api/v1/backups", files={"file": ("b.fybk", b"{}", "application/octet-stream")},
                 data={"encrypted": "true", "schema_version": "4.0.0"})
    assert bad.status_code == 400
    k = c.get("/api/v1/backups/account-key")
    assert k.status_code == 200 and k.json()["data"]["key"] == backup_keys.account_key("u", user)
