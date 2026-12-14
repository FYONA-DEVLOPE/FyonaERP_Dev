"""Owner 14-12: «فشل تصفير الحساب» — the reset could not delete a branch
while a side table (employee finance publishers) still named it."""
from uuid import uuid4

import pytest
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker

from app.domain.services.branch_lifecycle_service import Branch
from app.domain.services import branch_lifecycle_service as lifecycle
from app.domain.services import qa_employee_finance
from tests.unit.test_qa_business_ledger import engine, _seed  # noqa: F401


@pytest.mark.asyncio
async def test_a_branch_named_by_a_side_table_is_still_deleted(engine):
    org, _owner, main, _ = await _seed(engine, f"brdel-{uuid4().hex[:18]}@example.test")
    async with engine.begin() as conn:
        # The same shape the service installs (branch → publisher → snapshot,
        # none of them cascading).
        await conn.execute(text(f"""
            CREATE TABLE IF NOT EXISTS {qa_employee_finance.PUBLISHERS} (
              branch_id uuid PRIMARY KEY REFERENCES public.branches(id),
              session_id uuid NOT NULL)"""))
        await conn.execute(text(f"""
            CREATE TABLE IF NOT EXISTS {qa_employee_finance.SNAPSHOTS} (
              branch_id uuid NOT NULL REFERENCES {qa_employee_finance.PUBLISHERS}(branch_id),
              employee_id uuid NOT NULL, recipient_id uuid NOT NULL,
              grant_revision text NOT NULL, version integer NOT NULL,
              records jsonb NOT NULL, PRIMARY KEY (branch_id, employee_id))"""))
    extra = uuid4()
    async with async_sessionmaker(engine, expire_on_commit=False).begin() as db:
        db.add(Branch(id=extra, organization_id=org, name="فرع ثان",
                      is_default=False, is_active=True, is_archived=False))
        await db.flush()
        for branch in (main, extra):
            await db.execute(text(
                f"INSERT INTO {qa_employee_finance.PUBLISHERS} (branch_id, session_id) "
                "VALUES (:b, :s) ON CONFLICT DO NOTHING"), {"b": branch, "s": uuid4()})
            await db.execute(text(
                f"INSERT INTO {qa_employee_finance.SNAPSHOTS} "
                "(branch_id, employee_id, recipient_id, grant_revision, version, records) "
                "VALUES (:b, :e, :r, 'g', 1, '[]'::jsonb) ON CONFLICT DO NOTHING"),
                {"b": branch, "e": uuid4(), "r": uuid4()})
    async with async_sessionmaker(engine, expire_on_commit=False).begin() as db:
        await lifecycle._delete_branch_row(db, extra)
    async with engine.begin() as conn:
        assert not await conn.scalar(text("SELECT 1 FROM public.branches WHERE id = :b"), {"b": extra})
        assert await conn.scalar(text("SELECT 1 FROM public.branches WHERE id = :b"), {"b": main})
        for table in (qa_employee_finance.PUBLISHERS, qa_employee_finance.SNAPSHOTS):
            assert not await conn.scalar(text(f"SELECT 1 FROM {table} WHERE branch_id = :b"), {"b": extra})
            # The other branch's rows are untouched.
            assert await conn.scalar(text(f"SELECT 1 FROM {table} WHERE branch_id = :b"), {"b": main})
