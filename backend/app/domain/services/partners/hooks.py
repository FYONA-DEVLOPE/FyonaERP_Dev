"""Links between the existing subscription flows and the partner engine.

Rules:
* Only ``validate`` may refuse anything (a wrong code the customer typed,
  before any money moves). Every other hook is best-effort: it runs AFTER the
  existing flow committed, in its own commit, and a failure is logged — the
  subscription itself is never affected.
* Missed hooks are caught up by ``reconcile`` (run every minute by the
  admin server), which re-reads the payment's real state.
"""
from __future__ import annotations

from decimal import Decimal
from typing import Optional

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import get_logger
from app.domain.entities.partner_entities import Partner, PartnerReferral

from . import core, notify

logger = get_logger("partners_hooks")

BANK_SOURCES = ("bank_transfer", "desktop_bank")
CARD_SOURCES = ("stripe", "desktop_stripe")


async def validate(db: AsyncSession, raw_code: Optional[str], user_id) -> Optional[Partner]:
    """The marketer for a code the customer typed; HTTP 400 when it is wrong."""
    if not core.normalize_code(raw_code):
        return None
    try:
        return await core.resolve_code(db, raw_code, user_id=user_id)
    except core.PartnerError as exc:
        raise HTTPException(status_code=exc.status, detail=exc.message)


async def _run(db: AsyncSession, label: str, work) -> None:
    try:
        await work()
        await db.commit()
    except Exception as exc:  # noqa: BLE001 - never breaks the payment flow
        notify.discard(db)
        try:
            logger.error("partner_hook_failed", hook=label, error=str(exc))
            await db.rollback()
        except Exception:  # noqa: BLE001
            pass
        return
    try:
        await notify.dispatch(db)
    except Exception as exc:  # noqa: BLE001
        logger.warning("partner_hook_push_failed", hook=label, error=str(exc))


async def on_bank_request(db: AsyncSession, partner: Optional[Partner], *, request_id, org_id, user_id,
                          product: str, plan_key: str, period: str, amount, currency) -> None:
    """A receipt was sent: the operation shows as «under review»."""
    if partner is None:
        return

    async def work():
        p = await db.get(Partner, partner.id)
        await core.record(db, p, core.Op(
            source="desktop_bank" if product == "desktop" else "bank_transfer",
            source_ref=str(request_id), product=product, plan_key=plan_key, period=period,
            amount=Decimal(str(amount)) if amount is not None else None, currency=currency),
            org_id=org_id, user_id=user_id, status="pending_review")
    await _run(db, "bank_request", work)


async def on_card_started(db: AsyncSession, partner: Optional[Partner], *, payment, product: str,
                          plan_key: str) -> None:
    """A card payment was opened with a code: kept hidden until Stripe says paid."""
    if partner is None or payment is None:
        return

    async def work():
        p = await db.get(Partner, partner.id)
        await core.record(db, p, core.Op(
            source="desktop_stripe" if product == "desktop" else "stripe",
            source_ref=str(payment.id), product=product, plan_key=plan_key,
            period=payment.period or "yearly",
            amount=Decimal(str(payment.amount)) if payment.amount is not None else None,
            currency=payment.currency), org_id=payment.organization_id, user_id=payment.user_id,
            status="awaiting_payment")
    await _run(db, "card_started", work)


async def on_card_paid(db: AsyncSession, payment, *, amount=None, currency=None) -> None:
    """Stripe confirmed the money and the subscription is active."""
    if payment is None:
        return

    async def work():
        for source in CARD_SOURCES:
            ref = await core.find(db, source, str(payment.id))
            if ref is not None:
                await core.approve(db, ref, amount=amount if amount is not None else payment.amount,
                                   currency=currency or payment.currency, actor="stripe")
    await _run(db, "card_paid", work)


async def on_request_approved(db: AsyncSession, request_id, *, amount, currency,
                              plan_key: Optional[str], actor: Optional[str] = None) -> None:
    async def work():
        for source in BANK_SOURCES:
            ref = await core.find(db, source, str(request_id))
            if ref is not None:
                await core.approve(db, ref, amount=amount, currency=currency, plan_key=plan_key,
                                   actor=actor or "admin")
    await _run(db, "request_approved", work)


async def on_request_rejected(db: AsyncSession, request_id, *, reason: Optional[str],
                              actor: Optional[str] = None) -> None:
    async def work():
        for source in BANK_SOURCES:
            ref = await core.find(db, source, str(request_id))
            if ref is not None:
                await core.reject(db, ref, reason=reason, actor=actor or "admin")
    await _run(db, "request_rejected", work)


async def on_apple_paid(db: AsyncSession, partner: Optional[Partner], row, *, org_id) -> None:
    """App Store purchase verified by Apple and the plan activated."""
    if partner is None or row is None:
        return

    async def work():
        p = await db.get(Partner, partner.id)
        amount = Decimal(row.price_milli or 0) / 1000 if row.price_milli is not None else None
        ref = await core.record(db, p, core.Op(
            source="apple", source_ref=str(row.transaction_id), product="mobile", plan_key=row.plan,
            period="yearly", amount=amount, currency=(row.currency or "USD")),
            org_id=org_id, user_id=row.user_id, status="awaiting_payment")
        await core.approve(db, ref, actor="apple")
    await _run(db, "apple_paid", work)


async def on_refund(db: AsyncSession, *, source: str, source_ref, reason: Optional[str] = None) -> None:
    async def work():
        ref = await core.find(db, source, str(source_ref))
        if ref is not None:
            await core.reject(db, ref, reason=reason, refunded=True, actor=source)
    await _run(db, "refund", work)


# ── catch-up ──

async def reconcile(db: AsyncSession, *, limit: int = 200) -> dict:
    """Bring operations in line with the payments' real state (idempotent)."""
    from app.domain.entities.admin_entities import SubscriptionRequest
    from app.domain.entities.apple_iap_entities import AppleIapTransaction
    from app.domain.entities.payment_entities import StripePayment

    done = {"approved": 0, "rejected": 0, "refunded": 0}
    open_refs = (await db.execute(select(PartnerReferral).where(
        PartnerReferral.status.in_(("pending_review", "awaiting_payment", "approved")))
        .order_by(PartnerReferral.created_at.desc()).limit(limit * 5))).scalars().all()
    for ref in open_refs:
        try:
            if ref.source in BANK_SOURCES and ref.status == "pending_review":
                req = await db.get(SubscriptionRequest, _uuid(ref.source_ref))
                if req is not None and req.status == "approved":
                    await core.approve(db, ref, amount=req.amount, currency=req.currency, actor="reconcile")
                    done["approved"] += 1
                elif req is not None and req.status == "rejected":
                    await core.reject(db, ref, reason=req.rejection_reason, actor="reconcile")
                    done["rejected"] += 1
            elif ref.source in CARD_SOURCES:
                pay = await db.get(StripePayment, _uuid(ref.source_ref))
                if pay is None:
                    continue
                if ref.status == "awaiting_payment" and pay.status == "paid" and await _activated(db, pay):
                    await core.approve(db, ref, amount=pay.amount, currency=pay.currency, actor="reconcile")
                    done["approved"] += 1
                elif pay.status == "refunded" and ref.status in ("approved", "awaiting_payment"):
                    await core.reject(db, ref, refunded=True, actor="reconcile")
                    done["refunded"] += 1
            elif ref.source == "apple" and ref.status == "approved":
                row = (await db.execute(select(AppleIapTransaction).where(
                    AppleIapTransaction.transaction_id == ref.source_ref))).scalar_one_or_none()
                if row is not None and row.status == "revoked":
                    await core.reject(db, ref, refunded=True, actor="reconcile")
                    done["refunded"] += 1
        except Exception as exc:  # noqa: BLE001
            logger.warning("partner_reconcile_item_failed", ref=ref.ref_no, error=str(exc))
    await db.commit()
    await notify.dispatch(db)
    return done


async def _activated(db: AsyncSession, pay) -> bool:
    """The card payment did activate a subscription (not only «paid»)."""
    import json as _json
    from app.domain.entities.subscription_invoice_entities import SubscriptionInvoice
    try:
        meta = _json.loads(pay.metadata_ or "{}")
    except ValueError:
        meta = {}
    if isinstance(meta, dict) and meta.get("activated"):
        return True
    keys = [k for k in (pay.stripe_payment_intent_id, pay.stripe_checkout_session_id) if k]
    if not keys:
        return False
    return (await db.execute(select(SubscriptionInvoice.id).where(
        SubscriptionInvoice.provider_payment_id.in_(keys)).limit(1))).first() is not None


def _uuid(value):
    from uuid import UUID
    try:
        return UUID(str(value))
    except (TypeError, ValueError):
        return None
