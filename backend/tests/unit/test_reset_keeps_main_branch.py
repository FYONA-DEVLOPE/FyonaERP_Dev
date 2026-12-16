"""Owner 16-12: «سويت تصفير … بعدها سويت استعاده … مارجع اي بيانات».

An account whose every branch lives on its devices got a NEW main branch id
at every reset; the backup's records belong to the old id. The reset now
keeps the main branch's id, and a backup made before an old-style reset
gives its main branch back to the account."""
import json
from types import SimpleNamespace

import pytest
from sqlalchemy import select

from tests.unit.test_notifications_visibility import pg_url, db  # noqa: F401
from tests.unit.test_employee_finance import seed
from app.api.v1 import branches as api
from app.core import business_local_mode
from app.domain.entities.sale_entities import Branch
from app.domain.services import branch_lifecycle_service as lifecycle
from app.domain.services import business_reset_events as resets


def _data(response):
    return json.loads(bytes(response.body).decode())["data"]


async def _account(db, monkeypatch):
    async def yes(_db, _org):
        return True

    async def device(_db, _user, _body):
        return None

    monkeypatch.setattr(business_local_mode, "organization_enabled", yes)
    monkeypatch.setattr(api, "_reset_device", device)
    monkeypatch.setattr(api, "_after_reset", lambda *a, **k: None)
    org, owner, _, _, branches, _ = await seed(db)
    return org, owner, branches


async def _branches(db, org):
    return {b.id: b for b in (await db.execute(select(Branch).where(
        Branch.organization_id == org.id)
        .execution_options(populate_existing=True))).scalars().all()}


def _rows(branches, flag=True):
    return [api.RestoredBranch(id=b.id, name=b.name, is_default=(b.is_default if flag else None))
            for b in branches]


_request = SimpleNamespace(base_url="http://test/")


@pytest.mark.asyncio
async def test_reset_keeps_the_main_branch_id_and_restore_brings_the_others(db, monkeypatch):
    org, owner, branches = await _account(db, monkeypatch)
    main = branches[0].id
    await api.reset_all_business(None, str(org.id), owner.id, db)
    left = await _branches(db, org)
    assert list(left) == [main] and left[main].is_default

    body = api.RestoreBranchesIn(branches=_rows(branches), empty=[main])
    out = _data(await api.restore_device_branches(body, _request, str(org.id), owner.id, db))
    assert out["main"] is None and out["removed"] is None
    back = await _branches(db, org)
    assert set(back) == {b.id for b in branches}
    assert [b.id for b in back.values() if b.is_default] == [main]
    # Restored again: nothing changes, nothing doubles.
    await api.restore_device_branches(body, _request, str(org.id), owner.id, db)
    assert set(await _branches(db, org)) == {b.id for b in branches}


async def _old_style_reset(db, org, owner, name):
    """What a reset did before 16-12: every branch gone, a new main one."""
    fresh = await lifecycle.reset_whole_business(db, org.id, name)
    await resets.record(db, org.id, owner.id)
    await db.commit()
    return fresh.id


@pytest.mark.asyncio
async def test_backup_from_before_an_old_reset_gets_its_main_branch_back(db, monkeypatch):
    org, owner, branches = await _account(db, monkeypatch)
    main, name = branches[0].id, branches[0].name
    fresh = await _old_style_reset(db, org, owner, name)
    assert fresh != main
    # An old backup: no «is_default».
    body = api.RestoreBranchesIn(branches=_rows(branches, flag=False), empty=[fresh])
    out = _data(await api.restore_device_branches(body, _request, str(org.id), owner.id, db))
    assert out["main"] == str(main) and out["removed"] == str(fresh)
    back = await _branches(db, org)
    assert set(back) == {b.id for b in branches}
    assert back[main].is_default and back[main].name == name
    assert sum(1 for b in back.values() if b.is_default) == 1


@pytest.mark.asyncio
async def test_replacement_with_records_is_kept_beside_the_restored_main(db, monkeypatch):
    org, owner, branches = await _account(db, monkeypatch)
    main, name = branches[0].id, branches[0].name
    fresh = await _old_style_reset(db, org, owner, name)
    body = api.RestoreBranchesIn(branches=_rows(branches))
    out = _data(await api.restore_device_branches(body, _request, str(org.id), owner.id, db))
    assert out["main"] == str(main) and out["removed"] is None
    back = await _branches(db, org)
    assert set(back) == {b.id for b in branches} | {fresh}
    assert back[main].is_default and back[main].name == name
    assert not back[fresh].is_default and back[fresh].name != name
    assert sum(1 for b in back.values() if b.is_default) == 1
