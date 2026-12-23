"""Computer plan by card + automatic renewal (owner 11-12) — no network:
the database and Stripe are small fakes."""
import json
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.domain.entities.payment_entities import StripePayment
from app.domain.services import desktop_edition as desk
from app.domain.services.desktop_stripe import DesktopStripe
from app.domain.services.payment_service import PaymentService


class _Result:
    def __init__(self, value):
        self.value = value

    def scalar_one(self):
        return self.value


class FakeDB:
    def __init__(self, payment, org):
        self.payment, self.org, self.added, self.commits = payment, org, [], 0

    async def get(self, model, key):
        if model is StripePayment:
            return self.payment if self.payment.id == key else None
        return self.org if self.org.id == key else None

    async def execute(self, _stmt):
        return _Result(self.payment)

    def add(self, obj):
        self.added.append(obj)

    async def commit(self):
        self.commits += 1

    async def refresh(self, _obj):
        pass


class FakeStripe:
    def __init__(self):
        self.created = []
        outer = self

        class Subscription:
            @staticmethod
            def create(**kw):
                outer.created.append(kw)
                return SimpleNamespace(id="sub_desk_1", **kw)

            @staticmethod
            def retrieve(_id):
                return SimpleNamespace(status="canceled", metadata={})

            @staticmethod
            def modify(*_a, **_k):
                raise AssertionError("not expected")

            @staticmethod
            def cancel(_id):
                outer.created.append({"cancel": _id})

        class PaymentIntent:
            @staticmethod
            def retrieve(_id):
                return SimpleNamespace(payment_method="pm_1", customer="cus_1")

        class Product:
            @staticmethod
            def create(**_kw):
                return SimpleNamespace(id="prod_desk")

        self.Subscription, self.PaymentIntent, self.Product = Subscription, PaymentIntent, Product


def _setup(status="paid", entries=None):
    org = SimpleNamespace(id=uuid4(), section_subscriptions=entries or {}, subscription_plan="premium",
                          subscription_status="active", subscription_start_date=None,
                          subscription_end_date=None)
    payment = StripePayment(id=uuid4(), user_id=uuid4(), organization_id=org.id, status=status,
                            plan_name=desk.PLAN_KEY, currency="USD", amount_minor=12000,
                            stripe_payment_intent_id="pi_1",
                            metadata_=json.dumps({"kind": "desktop", "days": 365}))
    db = FakeDB(payment, org)
    service = DesktopStripe(db)
    fake = FakeStripe()

    async def _stripe():
        return fake

    async def _cfg_get(_key, default=None):
        return None

    async def _cfg_set(_key, _value):
        return None
    service._stripe, service._cfg_get, service._cfg_set = _stripe, _cfg_get, _cfg_set

    async def _number():
        return "INV-TEST-0001"
    service._invoice_number = _number
    session = SimpleNamespace(id="cs_1", metadata={"fyona_kind": "desktop",
                                                    "fyona_payment_id": str(payment.id),
                                                    "fyona_org_id": str(org.id)})
    return org, payment, db, service, fake, session


@pytest.mark.asyncio
async def test_card_payment_activates_once_and_schedules_renewal():
    org, payment, db, service, fake, session = _setup()
    await service.activate_paid(session)
    entry = desk.paid_entry(org)
    assert entry is not None
    end = datetime.fromisoformat(entry["end_date"])
    assert timedelta(days=364) < end - datetime.now(timezone.utc) <= timedelta(days=365)
    # The phone plan is untouched.
    assert org.subscription_plan == "premium"
    assert json.loads(payment.metadata_)["activated"] is True
    # Renewal: yearly, same card, starts when the paid period ends.
    (sub,) = fake.created
    assert sub["default_payment_method"] == "pm_1" and sub["customer"] == "cus_1"
    assert sub["trial_end"] == int(end.timestamp())
    assert sub["items"][0]["price_data"]["recurring"] == {"interval": "year"}
    assert sub["metadata"]["fyona_kind"] == "desktop"
    assert desk.plan_entry(org)["stripe_subscription_id"] == "sub_desk_1"
    # A second delivery (webhook after the app's poll) changes nothing.
    await service.activate_paid(session)
    assert desk.paid_entry(org)["end_date"] == entry["end_date"]
    assert len(fake.created) == 1


@pytest.mark.asyncio
async def test_unpaid_payment_never_activates():
    org, _payment, _db, service, fake, session = _setup(status="pending")
    await service.activate_paid(session)
    assert desk.paid_entry(org) is None and not fake.created


@pytest.mark.asyncio
async def test_renewal_extends_once_per_paid_invoice():
    org, _payment, db, service, _fake, _session = _setup()
    meta = {"fyona_kind": "desktop", "fyona_org_id": str(org.id), "fyona_user_id": str(uuid4())}

    async def _cfg(_db):
        return desk.merged(None)
    import app.domain.services.desktop_edition as module
    original = module.load_config
    module.load_config = _cfg
    try:
        # Trial-start invoice (0) does nothing.
        await service.renewal_paid(SimpleNamespace(id="in_0", amount_paid=0), meta)
        assert desk.paid_entry(org) is None
        await service.renewal_paid(SimpleNamespace(id="in_1", amount_paid=12000), meta)
        first = desk.paid_entry(org)["end_date"]
        await service.renewal_paid(SimpleNamespace(id="in_1", amount_paid=12000), meta)
        assert desk.paid_entry(org)["end_date"] == first
    finally:
        module.load_config = original


@pytest.mark.asyncio
async def test_phone_activation_routes_desktop_payments_away():
    org, _payment, db, _service, fake, session = _setup()
    called = {}

    async def _activate(self, obj):
        called["obj"] = obj
    original = DesktopStripe.activate_paid
    DesktopStripe.activate_paid = _activate
    try:
        await PaymentService(db)._activate_subscription(session)
    finally:
        DesktopStripe.activate_paid = original
    assert called["obj"] is session
    assert org.subscription_plan == "premium"


def test_renewal_keeps_the_card_subscription():
    org = SimpleNamespace(section_subscriptions={})
    desk.activate(org, 30)
    desk.set_auto_renew(org, "sub_x")
    desk.activate(org, 365)
    assert desk.plan_entry(org)["stripe_subscription_id"] == "sub_x"
    desk.set_auto_renew(org, None)
    assert "stripe_subscription_id" not in desk.plan_entry(org)


@pytest.mark.asyncio
async def test_cancelled_subscription_turns_auto_renew_off():
    org, _payment, _db, service, _fake, _session = _setup(
        entries={"desktop": {"status": "active", "end_date": "2099-01-01T00:00:00+00:00",
                             "stripe_subscription_id": "sub_desk_1"}})
    stripe_sub = SimpleNamespace(id="sub_desk_1", status="active",
                                 metadata={"fyona_kind": "desktop", "fyona_org_id": str(org.id)})
    await service.subscription_changed(stripe_sub, "canceled")
    assert await service.auto_renew_state(org) is None


@pytest.mark.asyncio
async def test_in_app_intent_activates_through_the_status_poll():
    """Round 3 (owner 11-12): the computer pays inside the app — the poll
    asks Stripe and only ITS «succeeded» (right amount) activates."""
    org, payment, db, service, fake, _session = _setup(status="pending")
    intent = SimpleNamespace(id="pi_1", status="succeeded", amount=12000, currency="usd",
                             metadata={"fyona_kind": "desktop", "fyona_payment_id": str(payment.id),
                                       "fyona_org_id": str(org.id)})
    fake.PaymentIntent.retrieve = staticmethod(lambda _id: intent)

    async def _by_intent(_id):
        return payment
    service._payment_by_intent = _by_intent

    async def _renewal(*_a):
        return None
    service._start_renewal = _renewal

    async def _no_renew(_org):
        return None
    service.auto_renew_state = _no_renew
    result = await service.payment_status(str(payment.id), org)
    assert result["status"] == "paid" and result["activated"] is True
    assert desk.paid_entry(org) is not None


@pytest.mark.asyncio
async def test_in_app_intent_not_succeeded_stays_pending():
    org, payment, _db, service, fake, _session = _setup(status="pending")
    fake.PaymentIntent.retrieve = staticmethod(
        lambda _id: SimpleNamespace(id="pi_1", status="requires_payment_method", amount=12000, currency="usd"))

    async def _no_renew(_org):
        return None
    service.auto_renew_state = _no_renew
    result = await service.payment_status(str(payment.id), org)
    assert result["status"] == "pending" and desk.paid_entry(org) is None


def test_card_frame_page_holds_no_secret():
    from app.domain.services.desktop_card_frame import PAGE
    assert "js.stripe.com/v3" in PAGE and "confirmCardPayment" in PAGE
    assert "pk_live" not in PAGE and "sk_" not in PAGE


def test_card_frame_policy_pins_its_script_and_stripe_only():
    from app.domain.services.desktop_card_frame import CSP
    assert "'sha256-" in CSP and "https://js.stripe.com" in CSP
    assert "'unsafe-inline'" not in CSP.split("script-src", 1)[1].split(";", 1)[0]
    assert "frame-ancestors 'none'" in CSP


@pytest.mark.asyncio
async def test_card_payment_and_renewal_each_write_one_paid_invoice():
    """Owner 19-12: the admin hears the money sound for a computer plan paid
    by card as for one paid by transfer — the watcher announces every new
    card invoice, and this path wrote none."""
    from app.domain.entities.subscription_invoice_entities import SubscriptionInvoice
    org, payment, db, service, _fake, session = _setup()
    payment.amount = 120.0
    await service.activate_paid(session)
    await service.activate_paid(session)  # the webhook after the poll
    invoices = [x for x in db.added if isinstance(x, SubscriptionInvoice)]
    assert len(invoices) == 1
    inv = invoices[0]
    assert (inv.plan_name, inv.payment_method, inv.status) == (desk.PLAN_KEY, "stripe", "paid")
    assert (inv.amount, inv.currency, inv.provider_payment_id) == (120.0, "USD", "pi_1")
    assert inv.user_id == payment.user_id and inv.organization_id == org.id

    meta = {"fyona_kind": "desktop", "fyona_org_id": str(org.id), "fyona_user_id": str(uuid4())}

    async def _cfg(_db):
        return desk.merged(None)
    import app.domain.services.desktop_edition as module
    original = module.load_config
    module.load_config = _cfg
    try:
        paid = SimpleNamespace(id="in_9", amount_paid=12000, currency="usd")
        await service.renewal_paid(paid, meta)
        await service.renewal_paid(paid, meta)
    finally:
        module.load_config = original
    invoices = [x for x in db.added if isinstance(x, SubscriptionInvoice)]
    assert len(invoices) == 2
    assert invoices[1].provider_payment_id == "in_9" and invoices[1].amount == 120.0
    assert "تجديد" in invoices[1].notes


# ── Discount + the company site (owner 23-12) ──

async def _same_currency(plan, period, target=None):
    minor = int(round(float(plan.price_yearly) * 100))
    return {"amount_minor": minor, "currency": (target or "usd").lower(),
            "display_amount": float(plan.price_yearly), "display_currency": (target or "usd").upper(),
            "base_amount": float(plan.price_yearly), "base_currency": "USD", "exchange_rate": 1.0,
            "source": "same_currency"}


@pytest.mark.asyncio
async def test_site_lists_the_computer_plan_with_its_discount():
    service = DesktopStripe(None)
    service._resolve_charge = _same_currency
    cfg = desk.with_discount(desk.merged({"price": 89}), 20)
    plan = await service.web_plan(cfg, "usd")
    assert (plan["id"], plan["key"], plan["platform"], plan["period"]) == ("desktop", "desktop", "computer", "yearly")
    assert (plan["amount"], plan["base_amount"], plan["discount_percent"], plan["currency"]) == (71.2, 89.0, 20, "USD")
    assert plan["features_ar"] and plan["features_en"] and plan["name"] == "اشتراك التاجر"
    plain = await service.web_plan(desk.merged({"price": 89}), "usd")
    assert plain["amount"] == 89.0 and "base_amount" not in plain and "discount_percent" not in plain
    assert await service.web_plan(desk.merged({"price": 89, "enabled": False}), "usd") is None
    assert await service.web_plan(desk.merged({"price": 0}), "usd") is None


@pytest.mark.asyncio
async def test_discounted_first_payment_renews_at_the_admin_price():
    org, payment, db, service, fake, session = _setup()
    payment.amount_minor = 7120
    payment.metadata_ = json.dumps({"kind": "desktop", "days": 365, "renew_minor": 8900})
    await service.activate_paid(session)
    sub = next(c for c in fake.created if "items" in c)
    assert sub["items"][0]["price_data"]["unit_amount"] == 8900


@pytest.mark.asyncio
async def test_the_phone_discount_never_touches_the_computer_price():
    from app.domain.services.payment_service import PaymentService
    service = PaymentService(None)
    plan = SimpleNamespace(code="desktop", name="اشتراك الأعمال", name_en="Business", package_type=None)
    assert await service._apply_plan_discount(plan, 89.0) == 89.0
