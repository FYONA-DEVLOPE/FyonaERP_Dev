"""Computer plan paid by card (Stripe) + automatic yearly renewal (owner 11-12).

The Stripe SDK for Flutter has no Windows support. The computer pays INSIDE
the app (owner 11-12, round 3: «never out to a website»): a PaymentIntent
here, and Stripe's own secure card fields (Stripe.js Elements) inside the
app's embedded WebView2 — card data goes straight to Stripe, never through
FYONA. A Stripe Checkout page stays only as the fallback for a PC without
WebView2. Like the phones:

* the charge is the computer plan's admin price (never the app's number);
* the card is saved on the organisation's Stripe customer
  (``setup_future_usage=off_session``);
* after the first payment a yearly Stripe subscription starts at the end of
  the paid period (``trial_end``) with that card, so the plan renews by
  itself; every paid renewal extends ONLY the computer plan.

Everything is tagged ``fyona_kind=desktop`` so the phone handlers (plan
activation, renewal, past-due profile) never see these objects.
"""
from __future__ import annotations

import json
from datetime import datetime
from types import SimpleNamespace
from typing import Optional
from uuid import UUID

from sqlalchemy import select

from app.core.config import settings
from app.core.logging import get_logger
from app.domain.entities.auth_entities import Organization, User
from app.domain.entities.notification_entities import AppNotification
from app.domain.entities.payment_entities import StripePayment
from app.domain.services import desktop_edition as desk
from app.domain.services.payment_service import PaymentService, StripeNotConfiguredError

logger = get_logger("desktop_stripe")

KIND = "desktop"
PRODUCT_SETTING = "desktop_stripe_product_id"


def is_desktop(obj) -> bool:
    meta = getattr(obj, "metadata", None) or {}
    try:
        return (meta.get("fyona_kind") or "") == KIND
    except AttributeError:
        return False


def _uuid(value) -> Optional[UUID]:
    try:
        return UUID(str(value))
    except (TypeError, ValueError):
        return None


def _meta(payment: StripePayment) -> dict:
    try:
        data = json.loads(payment.metadata_ or "{}")
        return data if isinstance(data, dict) else {}
    except ValueError:
        return {}


class DesktopStripe(PaymentService):
    # ── Pay ──
    async def stripe_open(self) -> bool:
        return await self._enabled()

    async def _charge_for(self, cfg: dict, currency: Optional[str] = None):
        """What a payment made now charges: the price after the admin's
        discount, and what the yearly renewal will charge (the admin's own
        price: a discount is for the first payment only)."""
        price = float(cfg.get("price") or 0)
        if price <= 0:
            raise ValueError("سعر اشتراك الكمبيوتر غير محدد من الإدارة")
        base_cur = str(cfg.get("currency") or "USD").upper()

        def shaped(amount: float):
            # The plan-shaped object _resolve_charge reads (price, currency, no
            # Stripe price): same FX / minimum-amount rules as the phone plans.
            return SimpleNamespace(id=None, name=cfg.get("name_ar") or "desktop",
                                   price_yearly=amount, price_monthly=None, currency=base_cur,
                                   stripe_price_id_yearly=None, stripe_price_id_monthly=None,
                                   code=KIND)
        target = (currency or "").lower() or (
            base_cur.lower() if base_cur.lower() in self.STRIPE_ALLOWED_CURRENCIES else "usd")
        charge = await self._resolve_charge(shaped(price), "yearly", target)
        full = None
        base_price = float(cfg.get("base_price") or 0)
        if base_price > price:
            full = await self._resolve_charge(shaped(base_price), "yearly", target)
        return charge, full, price, base_cur

    async def web_plan(self, cfg: dict, currency: str) -> Optional[dict]:
        """The computer plan as the company site lists it (owner 23-12), at
        the price a payment made now would charge; None while it is not sold."""
        if not cfg.get("enabled", True):
            return None
        try:
            charge, full, price, base_cur = await self._charge_for(cfg, currency)
        except (ValueError, StripeNotConfiguredError):
            return None

        def shown(c: dict) -> float:
            minor = self.STRIPE_CURRENCY_MINOR_UNITS.get(c["currency"], 100)
            return round(float(c.get("display_amount") or float(c["amount_minor"]) / minor), 2)
        out = {"id": KIND, "key": KIND, "name": cfg["name_ar"], "name_en": cfg["name_en"],
               "amount": shown(charge),
               "currency": (charge.get("display_currency") or charge["currency"]).upper(),
               "period": "yearly", "platform": "computer",
               "duration_days": int(cfg.get("duration_days") or 365),
               "features_ar": list(cfg.get("features_ar") or []),
               "features_en": list(cfg.get("features_en") or [])}
        if full is not None and shown(full) > out["amount"]:
            out.update(base_amount=shown(full), discount_percent=int(cfg.get("discount_percent") or 0))
        return out

    async def _new_payment(self, user: User, org: Organization, cfg: dict,
                           currency: Optional[str] = None, web_key: Optional[str] = None):
        """The computer plan's charge at the admin price, as a pending
        payment row + the metadata every Stripe object of it carries."""
        if not await self._enabled():
            raise StripeNotConfiguredError("الدفع بالبطاقة متوقف حالياً")
        charge, full, price, base_cur = await self._charge_for(cfg, currency)
        amount_minor = int(charge["amount_minor"])
        currency = charge["currency"]
        minor_units = self.STRIPE_CURRENCY_MINOR_UNITS.get(currency, 100)
        days = int(cfg.get("duration_days") or 365)
        notes = {"kind": KIND, "days": days}
        if full is not None and full["currency"] == currency and int(full["amount_minor"]) > amount_minor:
            notes["renew_minor"] = int(full["amount_minor"])
        if web_key:
            notes["channel"] = "web"

        customer_id = await self.get_or_create_customer(user, org)
        payment = StripePayment(
            user_id=user.id, organization_id=org.id, provider="stripe",
            plan_id=None, plan_name=desk.PLAN_KEY, period="yearly",
            amount=float(amount_minor) / minor_units, amount_minor=amount_minor,
            currency=currency.upper(), status="pending",
            mode=settings.STRIPE_MODE or "test",
            base_amount=charge["base_amount"],
            base_currency=(charge.get("base_currency") or base_cur).upper(),
            exchange_rate=charge["exchange_rate"],
            fx_source=charge.get("fx_source") or charge["source"],
            idempotency_key=web_key,
            metadata_=json.dumps(notes),
        )
        self.db.add(payment)
        await self.db.flush()
        meta = {
            "fyona_kind": KIND,
            "fyona_user_id": str(user.id),
            "fyona_org_id": str(org.id),
            "fyona_payment_id": str(payment.id),
            "fyona_days": str(days),
            "fyona_amount_minor": str(amount_minor),
            "fyona_currency": currency,
        }
        return payment, meta, charge, customer_id, price, base_cur

    async def create_intent(self, user: User, org: Organization, cfg: dict) -> dict:
        """In-app card payment (owner 11-12, round 3): a PaymentIntent the
        app confirms with Stripe's own card fields inside the app. The card
        is saved on the customer for the yearly renewal, like the phones."""
        payment, meta, charge, customer_id, price, base_cur = await self._new_payment(user, org, cfg)
        stripe = await self._stripe()
        intent = stripe.PaymentIntent.create(
            amount=payment.amount_minor, currency=payment.currency.lower(),
            customer=customer_id, setup_future_usage="off_session",
            payment_method_types=["card"],
            description="FYONA ERP — Merchant Subscription (Computer, yearly)",
            metadata=meta,
            idempotency_key=f"desk-intent-{payment.id}",
        )
        payment.stripe_payment_intent_id = intent.id
        await self.db.commit()
        logger.info("desktop_intent_created", org_id=str(org.id), payment_id=str(payment.id),
                    amount_minor=payment.amount_minor, currency=payment.currency)
        return {
            "client_secret": intent.client_secret,
            "publishable_key": settings.STRIPE_PUBLISHABLE_KEY,
            "payment_id": str(payment.id),
            "amount": payment.amount,
            "currency": payment.currency,
            "display_amount": charge.get("display_amount") or price,
            "display_currency": charge.get("display_currency") or base_cur,
            "saves_card": True,
        }

    async def web_intent(self, user: User, org: Organization, cfg: dict, currency: str) -> dict:
        """The company site's card fields (owner 23-12): the same payment as
        inside the app, answered in the site's own shape. One open payment
        per (account, price): reloading the page never opens a second one."""
        from app.domain.services.web_checkout import REUSE_WINDOW, WEB_KEY_PREFIX, _OPEN, _now
        if not await self._enabled():
            raise StripeNotConfiguredError("الدفع بالبطاقة متوقف حالياً")
        charge, _full, _price, _cur = await self._charge_for(cfg, currency)
        stripe = await self._stripe()
        name = cfg.get("name_ar") or KIND

        def out(intent, row) -> dict:
            return {"status": "ready", "client_secret": intent.client_secret, "saves_card": True,
                    "payment_intent": intent.id, "ref": str(row.id), "amount": row.amount,
                    "currency": row.currency, "plan_name": name}
        rows = (await self.db.execute(
            select(StripePayment).where(
                StripePayment.user_id == user.id, StripePayment.plan_name == desk.PLAN_KEY,
                StripePayment.status == "pending",
                StripePayment.amount_minor == int(charge["amount_minor"]),
                StripePayment.currency == charge["currency"].upper(),
                StripePayment.idempotency_key.like(f"{WEB_KEY_PREFIX}%"),
                StripePayment.stripe_payment_intent_id.isnot(None),
                StripePayment.created_at > _now() - REUSE_WINDOW,
            ).order_by(StripePayment.created_at.desc()).limit(1))).scalars().all()
        for row in rows:
            try:
                intent = stripe.PaymentIntent.retrieve(row.stripe_payment_intent_id)
            except Exception as exc:  # noqa: BLE001
                logger.warning("desktop_web_intent_retrieve_failed", error=str(exc))
                break
            state = getattr(intent, "status", "")
            if state == "succeeded":
                await self._on_payment_intent_succeeded(intent)
                return {"status": "paid", "payment_intent": intent.id, "ref": str(row.id)}
            if state == "processing":
                return {"status": "processing", "payment_intent": intent.id, "ref": str(row.id)}
            if state in _OPEN:
                return out(intent, row)
            row.status = "canceled"
        from uuid import uuid4
        payment, meta, _charge, customer_id, _p, _c = await self._new_payment(
            user, org, cfg, currency, web_key=f"{WEB_KEY_PREFIX}{uuid4().hex}")
        intent = stripe.PaymentIntent.create(
            amount=payment.amount_minor, currency=payment.currency.lower(),
            customer=customer_id, setup_future_usage="off_session",
            payment_method_types=["card"],
            description="FYONA ERP — Merchant Subscription (Computer, yearly)",
            metadata={**meta, "fyona_channel": "web_desktop"},
            idempotency_key=f"desk-intent-{payment.id}",
        )
        payment.stripe_payment_intent_id = intent.id
        await self.db.commit()
        logger.info("desktop_web_intent_created", org_id=str(org.id), payment_id=str(payment.id),
                    amount_minor=payment.amount_minor, currency=payment.currency)
        return out(intent, payment)

    async def create_checkout(self, user: User, org: Organization, cfg: dict, *,
                              currency: Optional[str] = None, success_url: Optional[str] = None,
                              cancel_url: Optional[str] = None, ui_mode: str = "hosted",
                              return_url: Optional[str] = None) -> dict:
        """Stripe's own page: the app's fallback (a PC without WebView2) and
        the company site's (hosted, or embedded in its page)."""
        payment, meta, charge, customer_id, price, base_cur = await self._new_payment(
            user, org, cfg, currency)
        amount_minor = payment.amount_minor
        currency = payment.currency.lower()
        stripe = await self._stripe()
        name = f"FYONA — {cfg.get('name_en') or 'Merchant Subscription'} (Computer, yearly)"
        if ui_mode == "embedded":
            page = {"ui_mode": "embedded", "return_url": return_url}
        else:
            api = f"{settings.API_BASE_URL}{settings.API_PREFIX}/payments/stripe"
            page = {"success_url": success_url or f"{api}/return?session_id={{CHECKOUT_SESSION_ID}}",
                    "cancel_url": cancel_url or f"{api}/cancel"}
        session = stripe.checkout.Session.create(
            mode="payment", payment_method_types=["card"], locale="auto",
            customer=customer_id,
            line_items=[{"quantity": 1, "price_data": {
                "currency": currency, "unit_amount": amount_minor,
                "product_data": {"name": name,
                                 "description": "FYONA ERP — computer edition"}}}],
            # Saved on the customer for the automatic renewal (owner 11-12).
            payment_intent_data={"setup_future_usage": "off_session", "metadata": meta},
            client_reference_id=str(user.id),
            **page,
            metadata=meta,
        )
        payment.stripe_checkout_session_id = session.id
        await self.db.commit()
        logger.info("desktop_checkout_created", org_id=str(org.id), payment_id=str(payment.id),
                    amount_minor=amount_minor, currency=currency)
        return {
            "checkout_url": getattr(session, "url", None),
            "session_id": session.id,
            "client_secret": getattr(session, "client_secret", None) if ui_mode == "embedded" else None,
            "plan_name": cfg.get("name_ar") or KIND,
            "payment_id": str(payment.id),
            "amount": payment.amount,
            "currency": payment.currency,
            "display_amount": charge.get("display_amount") or price,
            "display_currency": charge.get("display_currency") or base_cur,
            "saves_card": True,
        }

    async def payment_status(self, payment_id: str, org: Organization) -> dict:
        pid = _uuid(payment_id)
        payment = await self.db.get(StripePayment, pid) if pid else None
        if payment is None or payment.organization_id != org.id or payment.plan_name != desk.PLAN_KEY:
            raise LookupError("عملية الدفع غير موجودة")
        if payment.status == "pending" and payment.stripe_checkout_session_id:
            await self.confirm_checkout_session(payment)
            await self.db.refresh(payment)
        elif payment.status == "pending" and payment.stripe_payment_intent_id:
            # In-app payment: ask Stripe; only ITS «succeeded» activates,
            # through the same handler as the webhook (amount check, once).
            try:
                stripe = await self._stripe()
                intent = stripe.PaymentIntent.retrieve(payment.stripe_payment_intent_id)
            except Exception as exc:  # noqa: BLE001 - keep waiting
                logger.warning("desktop_intent_retrieve_failed", payment_id=str(payment.id), error=str(exc))
                intent = None
            if intent is not None and getattr(intent, "status", None) == "succeeded":
                await self._on_payment_intent_succeeded(intent)
                await self.db.refresh(payment)
        return {"status": payment.status,
                "activated": bool(_meta(payment).get("activated")),
                "auto_renew": bool(await self.auto_renew_state(org))}

    # ── Activation (webhook or the app's status poll, whichever first) ──
    async def activate_paid(self, obj) -> None:
        meta = getattr(obj, "metadata", None) or {}
        payment = await self.db.get(StripePayment, _uuid(meta.get("fyona_payment_id"))) \
            if _uuid(meta.get("fyona_payment_id")) else None
        if payment is None:
            logger.warning("desktop_payment_unknown", obj=getattr(obj, "id", None))
            return
        # One activation per payment, even when the webhook and the poll race.
        payment = (await self.db.execute(
            select(StripePayment).where(StripePayment.id == payment.id).with_for_update()
        )).scalar_one()
        data = _meta(payment)
        if data.get("activated") or payment.status != "paid":
            await self.db.commit()
            return
        org = await self.db.get(Organization, payment.organization_id)
        if org is None:
            await self.db.commit()
            return
        days = int(data.get("days") or 365)
        _start, end = desk.activate(org, days)
        data["activated"] = True
        data["end_date"] = end.isoformat()
        payment.metadata_ = json.dumps(data)
        await self._paid_invoice(
            org, payment.user_id, amount=payment.amount or (payment.amount_minor or 0) / 100,
            currency=payment.currency, start=_start, end=end, renewal=False,
            provider_id=payment.stripe_payment_intent_id or payment.stripe_checkout_session_id)
        self.db.add(AppNotification(
            organization_id=org.id, user_id=payment.user_id, type="success",
            title="تم تفعيل اشتراك الكمبيوتر",
            message=f"تم الدفع بالبطاقة وتفعيل «اشتراك التاجر» حتى {end.date().isoformat()}، "
                    "والتجديد التلقائي مفعّل بنفس البطاقة.",
            action="open_screen", action_payload="/subscription"))
        await self.db.commit()
        logger.info("desktop_activated_by_card", org_id=str(org.id), payment_id=str(payment.id),
                    end=end.isoformat())
        # FYONA Partners: Stripe confirmed and the plan is active → commission.
        from app.domain.services.partners import hooks as partner_hooks
        await partner_hooks.on_card_paid(self.db, payment)
        try:
            await self._start_renewal(payment, org, end)
        except Exception as exc:  # noqa: BLE001 - the paid period stays active
            logger.warning("desktop_renewal_setup_failed", org_id=str(org.id), error=str(exc))

    async def _invoice_number(self) -> str:
        from app.api.v1.subscription_invoices import _generate_invoice_number
        return await _generate_invoice_number(self.db)

    async def _paid_invoice(self, org, user_id, *, amount, currency, start, end, renewal: bool,
                            provider_id) -> None:
        """The paid invoice of a computer plan bought or renewed by card.

        Owner 19-12: a computer subscription paid by card activated without
        the admin hearing anything — the transfer path announced itself (the
        receipt) and the phone plans' card path too (their invoice), this one
        wrote no invoice. The admin's watcher announces every new card
        invoice with the money sound; the customer gets the invoice as well.
        Added to the caller's own commit; never stops the activation.
        """
        try:
            if user_id is None or not amount or float(amount) <= 0:
                return
            from app.domain.entities.subscription_invoice_entities import SubscriptionInvoice
            number = await self._invoice_number()
            self.db.add(SubscriptionInvoice(
                invoice_number=number, organization_id=org.id, user_id=user_id,
                plan_name=desk.PLAN_KEY, plan_description="اشتراك التاجر · كمبيوتر", period="yearly",
                amount=float(amount), currency=(currency or "USD").upper(), status="paid",
                payment_method="stripe", provider_payment_id=provider_id,
                subscription_start_date=start, subscription_end_date=end,
                notes="تجديد اشتراك الكمبيوتر بالبطاقة" if renewal else "اشتراك نسخة الكمبيوتر بالبطاقة"))
        except Exception as exc:  # noqa: BLE001 - the paid period stays active
            logger.warning("desktop_card_invoice_failed", org_id=str(org.id), error=str(exc))

    async def _product_id(self, stripe) -> str:
        cached = await self._cfg_get(PRODUCT_SETTING)
        if cached:
            return cached
        product = stripe.Product.create(name="FYONA — Merchant Subscription (Computer)",
                                        metadata={"fyona_kind": KIND})
        await self._cfg_set(PRODUCT_SETTING, product.id)
        return product.id

    async def _start_renewal(self, payment: StripePayment, org: Organization, end: datetime) -> None:
        stripe = await self._stripe()
        intent_id = payment.stripe_payment_intent_id
        if not intent_id and payment.stripe_checkout_session_id:
            session = stripe.checkout.Session.retrieve(payment.stripe_checkout_session_id)
            intent_id = getattr(session, "payment_intent", None)
        if not intent_id:
            return
        intent = stripe.PaymentIntent.retrieve(intent_id)
        method = getattr(intent, "payment_method", None)
        customer = getattr(intent, "customer", None)
        if isinstance(method, dict):
            method = method.get("id")
        if isinstance(customer, dict):
            customer = customer.get("id")
        if not method or not customer:
            return
        existing = desk.plan_entry(org).get("stripe_subscription_id")
        if existing:
            try:
                live = stripe.Subscription.retrieve(existing)
                if getattr(live, "status", "") in ("trialing", "active", "past_due"):
                    stripe.Subscription.modify(existing, trial_end=int(end.timestamp()),
                                               default_payment_method=method,
                                               proration_behavior="none")
                    return
            except Exception:  # noqa: BLE001 - a fresh subscription below
                pass
        sub = stripe.Subscription.create(
            customer=customer, default_payment_method=method,
            # A discount is for the first payment: the renewal charges the
            # administration's own price of that day.
            items=[{"price_data": {"currency": payment.currency.lower(),
                                   "unit_amount": int(_meta(payment).get("renew_minor")
                                                      or payment.amount_minor),
                                   "product": await self._product_id(stripe),
                                   "recurring": {"interval": "year"}}}],
            trial_end=int(end.timestamp()), proration_behavior="none",
            metadata={"fyona_kind": KIND, "fyona_org_id": str(org.id),
                      "fyona_user_id": str(payment.user_id)},
        )
        desk.set_auto_renew(org, sub.id)
        await self.db.commit()
        logger.info("desktop_renewal_scheduled", org_id=str(org.id), subscription=sub.id,
                    renews_at=end.isoformat())

    # ── Renewal lifecycle ──
    async def subscription_meta(self, sub_id) -> dict:
        if isinstance(sub_id, dict):
            sub_id = sub_id.get("id")
        if not sub_id:
            return {}
        try:
            stripe = await self._stripe()
            return dict(getattr(stripe.Subscription.retrieve(sub_id), "metadata", {}) or {})
        except Exception:  # noqa: BLE001
            return {}

    async def renewal_paid(self, invoice, meta: dict) -> None:
        org = await self.db.get(Organization, _uuid(meta.get("fyona_org_id"))) \
            if _uuid(meta.get("fyona_org_id")) else None
        if org is None:
            return
        invoice_id = getattr(invoice, "id", None)
        entry = desk.plan_entry(org)
        if invoice_id and entry.get("last_invoice") == invoice_id:
            return
        if not int(getattr(invoice, "amount_paid", 0) or 0):
            return  # the 0-amount trial invoice at subscription start
        cfg = await desk.load_config(self.db)
        _start, end = desk.activate(org, int(cfg.get("duration_days") or 365))
        desk.note_invoice(org, invoice_id)
        await self._paid_invoice(
            org, _uuid(meta.get("fyona_user_id")),
            amount=int(getattr(invoice, "amount_paid", 0) or 0) / 100,
            currency=getattr(invoice, "currency", None), start=_start, end=end, renewal=True,
            provider_id=invoice_id)
        self.db.add(AppNotification(
            organization_id=org.id, user_id=_uuid(meta.get("fyona_user_id")), type="success",
            title="تم تجديد اشتراك الكمبيوتر",
            message=f"تم تجديد «اشتراك التاجر» تلقائياً بالبطاقة حتى {end.date().isoformat()}.",
            action="open_screen", action_payload="/subscription"))
        await self.db.commit()
        logger.info("desktop_renewed", org_id=str(org.id), invoice=invoice_id, end=end.isoformat())

    async def renewal_failed(self, invoice, meta: dict) -> None:
        org_id = _uuid(meta.get("fyona_org_id"))
        user_id = _uuid(meta.get("fyona_user_id"))
        if org_id is None:
            return
        self.db.add(AppNotification(
            organization_id=org_id, user_id=user_id, type="warning",
            title="تعذّر تجديد اشتراك الكمبيوتر",
            message="لم تنجح محاولة الدفع التلقائي بالبطاقة. حدّث البطاقة أو ادفع بالتحويل البنكي "
                    "قبل انتهاء الاشتراك.",
            action="open_screen", action_payload="/subscription"))
        await self.db.commit()
        logger.warning("desktop_renewal_failed", org_id=str(org_id), invoice=getattr(invoice, "id", None))

    async def subscription_changed(self, stripe_sub, status: Optional[str] = None) -> None:
        org = await self.db.get(Organization, _uuid((getattr(stripe_sub, "metadata", None) or {}).get("fyona_org_id"))) \
            if _uuid((getattr(stripe_sub, "metadata", None) or {}).get("fyona_org_id")) else None
        if org is None:
            return
        if (status or getattr(stripe_sub, "status", "")) in ("canceled", "incomplete_expired", "unpaid"):
            if desk.plan_entry(org).get("stripe_subscription_id") == getattr(stripe_sub, "id", None):
                desk.set_auto_renew(org, None)
                await self.db.commit()

    async def set_web_auto_renew(self, payment: StripePayment, org: Organization,
                                 wanted: bool) -> Optional[str]:
        """The site's «renew automatically» answer for a paid computer plan:
        "on" | None (off) | "failed"."""
        if org is None or payment.status != "paid":
            return "failed"
        if not wanted:
            await self.stop_auto_renew(org)
            return None
        if not await self.auto_renew_state(org):
            end = desk.paid_entry(org)
            end = desk._aware(end.get("end_date")) if end else None
            if end is None:
                return "failed"
            await self._start_renewal(payment, org, end)
        return "on" if await self.auto_renew_state(org) else "failed"

    # ── Auto-renew switch ──
    async def auto_renew_state(self, org: Organization) -> Optional[str]:
        return desk.plan_entry(org).get("stripe_subscription_id")

    async def stop_auto_renew(self, org: Organization) -> None:
        sub_id = await self.auto_renew_state(org)
        if not sub_id:
            return
        stripe = await self._stripe()
        try:
            stripe.Subscription.cancel(sub_id)
        except Exception as exc:  # noqa: BLE001 - already gone on Stripe
            logger.warning("desktop_auto_renew_cancel_failed", error=str(exc))
        desk.set_auto_renew(org, None)
        await self.db.commit()

