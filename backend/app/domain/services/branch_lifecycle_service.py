"""Destructive branch lifecycle: permanent delete and data reset.

Risk-managed rules:
- The MAIN branch can never be deleted (it is the organization anchor).
- Resetting the main branch is allowed, but only touches legacy rows with
  branch_id NULL when it is the ONLY branch (never steals shared legacy data
  from other branches).
- Every dependent row is deleted in FK-safe order; other branches and all
  organization/staff/settings rows are untouched.
"""

import json
from typing import List
from uuid import UUID

from sqlalchemy import delete, func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.accounting_entities import JournalEntry
from app.domain.entities.branch_entities import (
    BranchInvitation, BranchMember, BranchTransfer,
)
from app.domain.entities.business_entities import (
    Customer, InventoryMovement, Product, Supplier,
)
from app.domain.entities.finance_entities import (
    BankAccount, BankTransaction, Expense, FinancialPayment,
)
from app.domain.entities.invoice_entities import Invoice
from app.domain.entities.notification_entities import AppNotification
from app.domain.entities.reconciliation_entities import Reconciliation
from app.domain.entities.sale_entities import (
    Branch, BranchStock, InventoryLot,
)


async def _other_branch_count(db: AsyncSession, org_id: UUID,
                              branch_id: UUID) -> int:
    return int((await db.execute(select(func.count()).select_from(Branch).where(
        Branch.organization_id == org_id, Branch.id != branch_id,
    ))).scalar_one())


async def _purge(
    db: AsyncSession, org_id: UUID, branch: Branch,
    keep_memberships: bool,
    preserve_banks: bool = False,
) -> None:
    bid = branch.id
    only_main = branch.is_default and await _other_branch_count(
        db, org_id, bid) == 0
    include_legacy = only_main

    def legacy(column):
        return or_(column == bid, column.is_(None)) if include_legacy \
            else column == bid

    # ── Transfers first (their rows reference accounts/products) ──
    transfer_ids = list((await db.execute(select(BranchTransfer.id).where(
        BranchTransfer.organization_id == org_id,
        or_(BranchTransfer.from_branch_id == bid,
            BranchTransfer.to_branch_id == bid),
    ))).scalars().all())
    if transfer_ids:
        for tid in transfer_ids:
            await db.execute(delete(AppNotification).where(
                AppNotification.event_id.like(f"branch_transfer:{tid}%")))
        await db.execute(delete(BranchTransfer).where(
            BranchTransfer.id.in_(transfer_ids)))

    # ── Invoices (child items/returns/receivables/payables cascade) ──
    invoice_ids = list((await db.execute(select(Invoice.id).where(
        Invoice.organization_id == org_id, legacy(Invoice.branch_id),
    ))).scalars().all())
    for iid in invoice_ids:
        await db.execute(delete(AppNotification).where(
            AppNotification.event_id.like(f"debt_created:{iid}%")))
    await db.execute(delete(FinancialPayment).where(
        FinancialPayment.organization_id == org_id,
        FinancialPayment.branch_id == bid,
    ))
    await db.execute(delete(Invoice).where(
        Invoice.organization_id == org_id,
        legacy(Invoice.branch_id),
    ))
    await db.execute(delete(Expense).where(
        Expense.organization_id == org_id,
        Expense.branch_id == bid,
    ))
    await db.execute(delete(JournalEntry).where(
        JournalEntry.organization_id == org_id,
        JournalEntry.branch_id == bid,
    ))
    await db.execute(delete(Reconciliation).where(
        Reconciliation.organization_id == org_id,
        Reconciliation.branch_id == bid,
    ))

    # ── Inventory / banks ──
    await db.execute(delete(InventoryMovement).where(
        InventoryMovement.organization_id == org_id,
        InventoryMovement.branch_id == bid,
    ))
    await db.execute(delete(InventoryLot).where(
        InventoryLot.organization_id == org_id,
        InventoryLot.branch_id == bid,
    ))
    if preserve_banks:
        # Reset keeps the branch's cash/bank accounts and their currencies.
        # Only transactions/balances return to zero; the owner may still
        # delete an account manually later.
        bank_ids = list((await db.execute(select(BankAccount.id).where(
            BankAccount.organization_id == org_id,
            BankAccount.branch_id == bid,
        ))).scalars().all())
        if bank_ids:
            await db.execute(delete(BankTransaction).where(
                BankTransaction.organization_id == org_id,
                BankTransaction.bank_account_id.in_(bank_ids),
            ))
            await db.execute(update(BankAccount).where(
                BankAccount.id.in_(bank_ids)).values(balance=0))
    else:
        await db.execute(delete(BankAccount).where(
            BankAccount.organization_id == org_id,
            BankAccount.branch_id == bid,
        ))

    # ── Products (stock/units/barcodes/prices cascade) ──
    await db.execute(delete(BranchStock).where(
        BranchStock.organization_id == org_id,
        BranchStock.branch_id == bid,
    ))
    await db.execute(delete(Product).where(
        Product.organization_id == org_id,
        legacy(Product.branch_id),
    ))

    # ── Parties ──
    await db.execute(delete(Customer).where(
        Customer.organization_id == org_id,
        legacy(Customer.branch_id),
    ))
    await db.execute(delete(Supplier).where(
        Supplier.organization_id == org_id,
        legacy(Supplier.branch_id),
    ))

    # ── Invitations / memberships ──
    invite_ids = list((await db.execute(select(BranchInvitation.id).where(
        BranchInvitation.organization_id == org_id,
        BranchInvitation.branch_id == bid,
    ))).scalars().all())
    for iid in invite_ids:
        await db.execute(delete(AppNotification).where(
            AppNotification.event_id.like(f"branch_invite:{iid}%")))
        await db.execute(delete(AppNotification).where(
            AppNotification.event_id.like(f"branch_invite_response:{iid}%")))
    await db.execute(delete(BranchInvitation).where(
        BranchInvitation.organization_id == org_id,
        BranchInvitation.branch_id == bid,
    ))
    if not keep_memberships:
        members = (await db.execute(select(BranchMember).where(
            BranchMember.organization_id == org_id))).scalars().all()
        for member in members:
            try:
                ids = [UUID(str(x)) for x in json.loads(
                    member.branch_ids or "[]")]
            except Exception:
                ids = []
            if bid in ids:
                ids = [x for x in ids if x != bid]
                member.branch_ids = json.dumps([str(x) for x in ids])
                if not ids and not member.all_branches:
                    await db.execute(delete(BranchMember).where(
                        BranchMember.id == member.id))


async def _release_references(db: AsyncSession, table: str, column: str,
                              value: UUID, depth: int = 0) -> None:
    """Clears what still points at one row and would block its deletion.

    Side tables added after the purge was written (employee finance
    publishers, 14-12: «فشل تصفير الحساب» — the branch could not be deleted
    while one of them still named it) reference the branch without a
    cascade. Whatever references the row through such a key is detached: a
    nullable column is emptied, a required one loses the row (after its own
    dependents). Keys that cascade or set null by themselves are left to
    the database."""
    from sqlalchemy import text
    if depth > 3 or db.get_bind().dialect.name != "postgresql":
        return
    rows = (await db.execute(text("""
        SELECT c.conrelid::regclass::text AS child, a.attname AS col,
               a.attnotnull AS required, c.conrelid = c.confrelid AS own
          FROM pg_constraint c
          JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
          JOIN pg_attribute f ON f.attrelid = c.confrelid AND f.attnum = c.confkey[1]
         WHERE c.contype = 'f' AND c.confrelid = CAST(:t AS regclass)
           AND f.attname = :c AND c.confdeltype IN ('a', 'r')
           AND array_length(c.conkey, 1) = 1
    """), {"t": table, "c": column})).all()
    for row in rows:
        child, col = row.child, '"' + row.col.replace('"', '""') + '"'
        if not row.required:
            await db.execute(text(f"UPDATE {child} SET {col} = NULL WHERE {col} = :v"), {"v": value})
            continue
        if not row.own:
            # The child's own rows may be referenced the same way (snapshots
            # of a publisher): only by the same single-column key.
            keys = (await db.execute(text("""
                SELECT DISTINCT f.attname AS col
                  FROM pg_constraint c
                  JOIN pg_attribute f ON f.attrelid = c.confrelid AND f.attnum = c.confkey[1]
                 WHERE c.contype = 'f' AND c.confrelid = CAST(:t AS regclass)
                   AND c.confdeltype IN ('a', 'r') AND array_length(c.conkey, 1) = 1
            """), {"t": child})).all()
            for key in keys:
                kc = '"' + key.col.replace('"', '""') + '"'
                values = (await db.execute(text(
                    f"SELECT {kc} FROM {child} WHERE {col} = :v"), {"v": value})).all()
                for (inner,) in values:
                    if inner is not None:
                        await _release_references(db, child, key.col, inner, depth + 1)
        await db.execute(text(f"DELETE FROM {child} WHERE {col} = :v"), {"v": value})


async def _delete_branch_row(db: AsyncSession, branch_id: UUID) -> None:
    await db.flush()
    await _release_references(db, "public.branches", "id", branch_id)
    await db.execute(delete(Branch).where(Branch.id == branch_id))


async def reset_branch_data(db: AsyncSession, org_id: UUID,
                            branch: Branch) -> None:
    await _purge(db, org_id, branch, keep_memberships=True,
                 preserve_banks=True)
    await db.flush()


async def delete_branch_permanently(db: AsyncSession, org_id: UUID,
                                    branch: Branch) -> None:
    if branch.is_default:
        raise ValueError("الفرع الرئيسي لا يمكن حذفه نهائيًا")
    await _purge(db, org_id, branch, keep_memberships=False)
    await _delete_branch_row(db, branch.id)
    await db.flush()


async def reset_whole_business(db: AsyncSession, org_id: UUID,
                               org_name: str) -> Branch:
    """Factory-reset all Business data: every branch, its operations and all
    branch staff links. The organization, owner, subscription and settings
    remain, and one fresh MAIN branch is recreated."""
    from app.domain.entities.invoice_entities import OrgInvoiceDesign
    from app.domain.services.branch_service import clean_branch_name

    branches = list((await db.execute(select(Branch).where(
        Branch.organization_id == org_id).order_by(
            Branch.is_default.asc()))).scalars().all())
    for branch in branches:
        await _purge(db, org_id, branch, keep_memberships=False)
        await _delete_branch_row(db, branch.id)
    await db.execute(delete(BranchMember).where(
        BranchMember.organization_id == org_id))
    await db.execute(delete(BranchInvitation).where(
        BranchInvitation.organization_id == org_id))
    await db.execute(delete(OrgInvoiceDesign).where(
        OrgInvoiceDesign.organization_id == org_id))
    name = clean_branch_name(org_name) or "الفرع الرئيسي"
    fresh = Branch(organization_id=org_id, name=name, is_default=True,
                   is_active=True, is_archived=False)
    db.add(fresh)
    await db.flush()
    return fresh


async def reset_business_around_device_ledgers(db: AsyncSession, org_id: UUID,
                                               keep: set[UUID]) -> Branch:
    """Factory reset of a Business account whose branches [keep] live on the
    devices (their records are emptied on every device through the relay;
    the server holds none of them). Those branches stay — they are the
    device store's identity, and their employees stay linked to them.
    Every other branch is emptied: extra ones deleted, the MAIN branch
    kept empty. Invitations and invoice designs go too. The organization,
    owner, subscription and settings remain."""
    from app.domain.entities.invoice_entities import OrgInvoiceDesign

    branches = list((await db.execute(select(Branch).where(
        Branch.organization_id == org_id).order_by(
            Branch.is_default.asc()))).scalars().all())
    main = None
    for branch in branches:
        if branch.id in keep:
            continue
        await _purge(db, org_id, branch, keep_memberships=False)
        if branch.is_default:
            main = branch
        else:
            await _delete_branch_row(db, branch.id)
    await db.execute(delete(BranchInvitation).where(
        BranchInvitation.organization_id == org_id))
    await db.execute(delete(OrgInvoiceDesign).where(
        OrgInvoiceDesign.organization_id == org_id))
    # Back to how a new account starts: no custom currencies or settings.
    from app.domain.entities.business_settings_entities import BusinessProjectSettings
    await db.execute(delete(BusinessProjectSettings).where(
        BusinessProjectSettings.organization_id == org_id))
    await db.flush()
    if main is None:
        main = next((b for b in branches if b.id in keep), None)
    if main is None:
        raise ValueError("لا يوجد فرع")
    return main
