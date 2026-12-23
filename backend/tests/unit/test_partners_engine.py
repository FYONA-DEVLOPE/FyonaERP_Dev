"""FYONA Partners engine on real PostgreSQL (disposable fixture socket only):
codes, operations, commissions, refunds, payouts, concurrency, reconcile."""
import asyncio
import json
import os
import uuid
from decimal import Decimal

import pytest
import pytest_asyncio
from sqlalchemy import URL, func, select, text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.domain.services import local_business_cutover as cutover


@pytest_asyncio.fixture
async def pg(monkeypatch):
    socket = os.environ.get("FYONA_TEST_CUTOVER_SOCKET")
    if socket is None:
        pytest.skip("A disposable PostgreSQL fixture socket is required")
    if not cutover.SOCKET_PATH.fullmatch(socket):
        pytest.fail("Refusing to connect to a non-fixture database")
    db = create_async_engine(URL.create("postgresql+asyncpg", username="root",
                                        database=cutover.FIXTURE_DB, query={"host": socket}))
    from app.core import partners_schema
    from app.domain.entities import partner_entities as m
    from app.domain.entities.admin_entities import SubscriptionRequest
    from app.domain.entities.auth_entities import Organization, User
    from app.domain.entities.payment_entities import StripePayment
    from app.domain.entities.subscription_invoice_entities import SubscriptionInvoice
    async with db.begin() as conn:
        await cutover._require_socket(conn, socket)
        for t in reversed(m.ALL_TABLES):
            await conn.execute(text(f"DROP TABLE IF EXISTS {t.__tablename__} CASCADE"))
        await conn.run_sync(lambda c: [t.__table__.create(c, checkfirst=True) for t in (
            Organization, User, SubscriptionRequest)])
    # Payments/invoices reference plans etc.: plain copies without FKs.
    async with db.begin() as conn:
        for model in (StripePayment, SubscriptionInvoice):
            cols = ", ".join(f"{c.name} {c.type.compile(dialect=conn.dialect)}"
                             + (" PRIMARY KEY" if c.primary_key else "") for c in model.__table__.columns)
            await conn.execute(text(f"CREATE TABLE IF NOT EXISTS {model.__tablename__} ({cols})"))
    await partners_schema.install(db)
    await partners_schema.install(db)   # idempotent

    rates = {"USD": Decimal(1), "SAR": Decimal("0.2666"), "YER_OLD": Decimal("0.0019")}

    async def fake_rate(cur):
        return rates.get((cur or "").upper())
    from app.domain.services.partners import core
    monkeypatch.setattr(core, "usd_rate", fake_rate)
    try:
        yield db
    finally:
        await db.dispose()


def S(pg):
    return async_sessionmaker(pg, expire_on_commit=False)


async def _partner(s, *, phone=None, approved=True):
    from app.domain.entities.partner_entities import Partner
    from app.domain.services.partners import core
    p = Partner(full_name="مسوق تجربة", phone_e164=phone or f"+9677{uuid.uuid4().int % 10**8:08d}",
                password_hash="x", status="approved" if approved else "pending")
    if approved:
        p.code = await core.new_code(s)
    s.add(p)
    await s.flush()
    return p


async def _user(s, phone):
    from app.domain.entities.auth_entities import Organization, User
    org = Organization(name="شركة العميل", slug=f"o-{uuid.uuid4().hex[:10]}")
    s.add(org)
    await s.flush()
    u = User(full_name="عميل", email=f"{uuid.uuid4().hex}@t.test", organization_id=org.id,
             password_hash="x", phone_e164=phone)
    s.add(u)
    await s.flush()
    return org, u


async def test_code_rules(pg):
    from app.domain.services.partners import core
    async with S(pg)() as s:
        p = await _partner(s)
        pending = await _partner(s, approved=False)
        _org, me = await _user(s, p.phone_e164)
        _org2, other = await _user(s, "+966500000001")
        assert (await core.resolve_code(s, f" {p.code.lower()} ", user_id=other.id)).id == p.id
        assert await core.resolve_code(s, "  ", user_id=other.id) is None
        with pytest.raises(core.PartnerError):
            await core.resolve_code(s, "FYNOPE99", user_id=other.id)
        pending.code = "FYPEND01"
        await s.flush()
        with pytest.raises(core.PartnerError):
            await core.resolve_code(s, "FYPEND01", user_id=other.id)
        with pytest.raises(core.PartnerError) as e:
            await core.resolve_code(s, p.code, user_id=me.id)     # own account
        assert e.value.code == "partner_code_self"


async def test_bank_flow_commission_once_and_reversal(pg):
    from app.domain.entities.partner_entities import PartnerLedger, PartnerNotification
    from app.domain.services.partners import config, core
    async with S(pg)() as s:
        await config.save(s, {"rates": {"mobile": {"business": 15}}})
        p = await _partner(s)
        org, u = await _user(s, "+966500000002")
        op = core.Op(source="bank_transfer", source_ref="req-1", product="mobile", plan_key="business",
                     amount=Decimal("300"), currency="SAR")
        r1 = await core.record(s, p, op, org_id=org.id, user_id=u.id)
        r2 = await core.record(s, p, op, org_id=org.id, user_id=u.id)      # same payment
        assert r1.id == r2.id and r1.status == "pending_review" and r1.ref_no.startswith("MK-")
        b = await core.balances(s, p.id)
        assert b["currencies"][0]["pending"] == "45.00" and b["usd"]["available"] == "0.00"
        await core.approve(s, r1, amount=300, currency="SAR")
        await core.approve(s, r1, amount=300, currency="SAR")             # double click
        rows = (await s.execute(select(PartnerLedger).where(PartnerLedger.partner_id == p.id))).scalars().all()
        assert [(x.entry_type, x.amount) for x in rows] == [("commission", Decimal("45.0000"))]
        b = await core.balances(s, p.id)
        assert b["currencies"][0]["available"] == "45.00" and b["currencies"][0]["pending"] == "0.00"
        await core.reject(s, r1, reason="احتيال")
        await core.reject(s, r1, reason="احتيال")
        b = await core.balances(s, p.id)
        assert b["currencies"][0]["available"] == "0.00" and b["currencies"][0]["earned"] == "0.00"
        kinds = (await s.execute(select(PartnerNotification.kind).where(
            PartnerNotification.partner_id == p.id).order_by(PartnerNotification.created_at))).scalars().all()
        assert kinds == ["referral_pending", "referral_approved", "referral_rejected"]
        await s.commit()


async def test_card_hidden_until_paid_then_refund(pg):
    from app.domain.entities.payment_entities import StripePayment
    from app.domain.services.partners import core, hooks
    async with S(pg)() as s:
        p = await _partner(s)
        org, u = await _user(s, "+966500000003")
        pay = StripePayment(id=uuid.uuid4(), user_id=u.id, organization_id=org.id, amount=99.0,
                            currency="USD", period="yearly", status="pending")
        s.add(pay)
        await s.commit()
        await hooks.on_card_started(s, p, payment=pay, product="mobile", plan_key="premium")
        ref = await core.find(s, "stripe", str(pay.id))
        assert ref.status == "awaiting_payment"
        await s.commit()
        await hooks.on_card_paid(s, pay, amount=99.0, currency="USD")
        await hooks.on_card_paid(s, pay, amount=99.0, currency="USD")   # webhook + app race
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "9.90"
        await hooks.on_refund(s, source="stripe", source_ref=str(pay.id), reason="refund")
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "0.00"
        ref = await core.find(s, "stripe", str(pay.id))
        assert ref.status == "refunded"


async def test_commission_is_on_what_was_really_paid_after_a_discount(pg):
    """Owner 23-12: with the administration's discount running the marketer's
    commission is on the discounted price that was paid, never on the price
    before it; a later price change simply pays on the new price."""
    from app.domain.entities.payment_entities import StripePayment
    from app.domain.services.partners import core, hooks
    async with S(pg)() as s:
        p = await _partner(s)
        org, u = await _user(s, "+966500000023")
        # «اشتراك التاجر» 89$ with 20% off → the card is charged 71.20$.
        pay = StripePayment(id=uuid.uuid4(), user_id=u.id, organization_id=org.id, amount=71.2,
                            base_amount=89.0, currency="USD", period="yearly", status="pending",
                            plan_name="desktop")
        s.add(pay)
        await s.commit()
        await hooks.on_card_started(s, p, payment=pay, product="desktop", plan_key="desktop")
        await s.commit()
        await hooks.on_card_paid(s, pay)
        ref = await core.find(s, "desktop_stripe", str(pay.id))
        assert ref.status == "approved" and ref.amount == Decimal("71.2")
        rate = Decimal(str(ref.rate_percent))
        assert rate > 0 and ref.commission == (Decimal("71.2") * rate / 100).quantize(Decimal("0.01"))
        assert ref.commission < Decimal("89") * rate / 100


async def test_card_code_typed_last_before_paying_counts(pg):
    """Owner 17-12c: the code is typed on the card screen after «ادفع الآن».
    An unpaid attempt opened with one code follows the code typed last; once
    paid, the marketer never changes."""
    from app.domain.entities.payment_entities import StripePayment
    from app.domain.services.partners import core, hooks
    async with S(pg)() as s:
        first = await _partner(s)
        last = await _partner(s)
        org, u = await _user(s, "+966500000013")
        pay = StripePayment(id=uuid.uuid4(), user_id=u.id, organization_id=org.id, amount=50.0,
                            currency="USD", period="yearly", status="pending")
        s.add(pay)
        await s.commit()
        await hooks.on_card_started(s, first, payment=pay, product="mobile", plan_key="premium")
        await hooks.on_card_started(s, last, payment=pay, product="mobile", plan_key="premium")
        ref = await core.find(s, "stripe", str(pay.id))
        assert ref.partner_id == last.id and ref.status == "awaiting_payment"
        await s.commit()
        await hooks.on_card_paid(s, pay, amount=50.0, currency="USD")
        await hooks.on_card_started(s, first, payment=pay, product="mobile", plan_key="premium")
        ref = await core.find(s, "stripe", str(pay.id))
        assert ref.partner_id == last.id and ref.status == "approved"
        assert (await core.balances(s, last.id))["usd"]["available"] == "5.00"
        assert (await core.balances(s, first.id))["usd"]["available"] == "0.00"


async def test_own_firebase_identity_drops_the_borrowed_token(pg):
    """1.0.5: the app registers under its own Firebase identity («android2»);
    the same marketer's old «android» token is dropped, nobody else's."""
    from sqlalchemy import select
    from app.api.v1.partners import DeviceIn, register_device
    from app.domain.entities.partner_entities import PartnerDevice
    async with S(pg)() as s:
        me = await _partner(s)
        other = await _partner(s)
        await s.commit()
        await register_device(DeviceIn(token="old-me", platform="android"), p=me, db=s)
        await register_device(DeviceIn(token="old-other", platform="android"), p=other, db=s)
        await register_device(DeviceIn(token="iphone-me", platform="ios"), p=me, db=s)
        await register_device(DeviceIn(token="new-me", platform="android2"), p=me, db=s)
        await register_device(DeviceIn(token="new-me", platform="android2"), p=me, db=s)   # every start
        rows = (await s.execute(select(PartnerDevice.partner_id, PartnerDevice.token))).all()
        assert {t for pid, t in rows if pid == me.id} == {"iphone-me", "new-me"}
        assert {t for pid, t in rows if pid == other.id} == {"old-other"}


async def test_online_agreement_sets_bank_one_year_and_seventy_dollars(pg):
    """Owner 18-12: the marketer fills the contract in the app — his bank is
    kept, the term is one year from signing and the payout limit is 70 $;
    with the signed page sent, the administration approves without typing."""
    from datetime import date
    from fastapi import HTTPException
    from app.api.v1 import admin_partners as adm
    from app.api.v1.partners import OnlineAgreementIn, online_agreement, online_agreement_end
    from app.domain.entities.partner_entities import PartnerDocument
    from app.domain.services.partners import core
    assert online_agreement_end(date(2026, 12, 18)) == date(2027, 12, 18)
    assert online_agreement_end(date(2028, 2, 29)) == date(2029, 2, 28)
    async with S(pg)() as s:
        p = await _partner(s)
        p.status, p.approved_at, p.code = "pending", None, None
        p.payout_method = p.bank_name = p.payout_account_no = p.agreement_expires_on = None
        await s.commit()
        with pytest.raises(HTTPException) as bad:
            await online_agreement(OnlineAgreementIn(full_name="سالم علي", bank_name="بنك الكريمي", account_no="12 ؟؟"), p=p, db=s)
        assert bad.value.status_code == 422
        with pytest.raises(HTTPException) as bad_id:
            await online_agreement(OnlineAgreementIn(full_name="سالم علي", bank_name="بنك الكريمي", account_no="300400",
                                                     id_type="جواز سفر", id_number="؟"), p=p, db=s)
        assert bad_id.value.status_code == 422
        got = json.loads((await online_agreement(OnlineAgreementIn(
            full_name="  سالم   علي ", bank_name="بنك  الكريمي", account_no="300 400 500",
            id_type=" جواز  سفر ", id_number="A0 1234567"), p=p, db=s)).body)["data"]
        assert got["id_type"] == "جواز سفر" and got["id_number"] == "A01234567"
        today = core.now().date()
        assert got["full_name"] == "سالم علي" and got["bank_name"] == "بنك الكريمي" and got["account_no"] == "300400500"
        assert got["date"] == today.isoformat() and got["expires_on"] == online_agreement_end(today).isoformat()
        assert got["min_payout_usd"] == "70" and got["number"].startswith("ON-")
        await s.refresh(p)
        assert (p.payout_method, p.bank_name, p.payout_account_no, p.payout_holder) == (
            core.BANK_TEXT, "بنك الكريمي", "300400500", "سالم علي")
        assert p.min_payout_usd == Decimal("70") and p.agreement_expires_on == online_agreement_end(today)
        # the signed page arrives → the administration approves with nothing typed
        s.add(PartnerDocument(partner_id=p.id, slot=1, file_name="x.png", mime="image/png", size=10))
        # (two pages since 22-12: a sign-up made from that day needs both pictures)
        s.add(PartnerDocument(partner_id=p.id, slot=2, file_name="y.png", mime="image/png", size=10))
        await s.commit()
        view = json.loads((await adm.approve_partner(str(p.id), adm.ApproveIn(), db=s)).body)["data"]
        assert view["status"] == "approved" and view["code"]
        with pytest.raises(HTTPException) as late:
            await online_agreement(OnlineAgreementIn(full_name="سالم علي", bank_name="بنك آخر", account_no="999"), p=p, db=s)
        assert late.value.status_code == 409


def test_a_refused_message_never_deletes_the_phone_and_no_reserved_key_is_sent():
    """Root cause 17-12: the broadcast's «from» key made FCM refuse the
    message (INVALID_ARGUMENT) and the refusal deleted the marketer's device."""
    from types import SimpleNamespace as NS
    from app.domain.services.partners import notify

    class InvalidArgumentError(Exception):
        code = "INVALID_ARGUMENT"

    class UnregisteredError(Exception):
        code = "NOT_FOUND"

    safe = notify.safe_data({"from": "admin", "kind": "broadcast", "gcm.x": 1, "google_y": None, "ref_no": "MK1"})
    assert "from" not in safe and safe["x_from"] == "admin" and safe["kind"] == "broadcast"
    assert not any(k.startswith(("google", "gcm")) for k in safe) and safe["ref_no"] == "MK1"
    assert all(isinstance(v, str) for v in safe.values())
    msg = notify.build_message("tok", kind="broadcast", title="t", body="b", data={"from": "admin"})
    assert "from" not in msg.data and msg.android.notification.channel_id == "partners_broadcast"

    dead, codes = notify.dead_tokens(["a", "b", "c"], [
        NS(success=False, exception=InvalidArgumentError("Invalid data payload key: from")),
        NS(success=False, exception=UnregisteredError("Requested entity was not found.")),
        NS(success=True, exception=None)])
    assert dead == ["b"] and codes == ["INVALID_ARGUMENT", "NOT_FOUND"]


async def _credit(s, p, amount, cur, ref):
    from app.domain.services.partners import core
    r = await core.record(s, p, core.Op(source="bank_transfer", source_ref=ref, product="desktop",
                                         plan_key="desktop", amount=Decimal(amount), currency=cur))
    r.rate_percent = Decimal(100)        # commission = amount (test convenience)
    await core.approve(s, r)
    return r


async def _account(s, p):
    from app.domain.entities.partner_entities import PartnerAccount
    a = PartnerAccount(partner_id=p.id, method="jaib", provider_name="جيب", holder_name="مسوق",
                       account_no="777000111")
    s.add(a)
    await s.flush()
    return a


async def test_payout_hold_release_paid_multi_currency(pg):
    from app.domain.services.partners import config, core
    async with S(pg)() as s:
        await config.save(s, {"min_payout_usd": 100})
        p = await _partner(s)
        acc = await _account(s, p)
        await _credit(s, p, "60", "USD", "a1")
        await _credit(s, p, "300", "SAR", "a2")          # 79.98 USD
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "139.98" and b["can_request_payout"]
        with pytest.raises(core.PartnerError) as e:
            await core.request_payout(s, p.id, amount_usd="99.99", account_id=acc.id, idem_key="k-low-0001")
        assert e.value.code == "payout_below_minimum"
        with pytest.raises(core.PartnerError) as e:
            await core.request_payout(s, p.id, amount_usd="140", account_id=acc.id, idem_key="k-high-001")
        assert e.value.code == "payout_over_balance"
        po = await core.request_payout(s, p.id, amount_usd="100", account_id=acc.id, idem_key="k-ok-00001")
        again = await core.request_payout(s, p.id, amount_usd="100", account_id=acc.id, idem_key="k-ok-00001")
        assert again.id == po.id
        lines = json.loads(po.lines)
        assert lines[0] == {"currency": "USD", "amount": "60.0000", "usd_rate": "1", "usd": "60.00"} \
            or (lines[0]["currency"] == "USD" and Decimal(lines[0]["amount"]) == 60)
        assert lines[1]["currency"] == "SAR" and Decimal(lines[1]["amount"]) == Decimal("150.04")
        b = await core.balances(s, p.id)
        assert Decimal(b["usd"]["available"]) == Decimal("39.98")
        assert Decimal(b["usd"]["held"]) == Decimal("100.00")
        await core.reject_payout(s, po.id, reason="بيانات الحساب ناقصة")
        await core.reject_payout(s, po.id, reason="بيانات الحساب ناقصة")
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "139.98" and b["usd"]["held"] == "0.00"
        po2 = await core.request_payout(s, p.id, amount_usd="139.98", account_id=acc.id, idem_key="k-all-0001")
        await core.approve_payout(s, po2.id)
        await core.mark_paid(s, po2.id, receipt_path="r.jpg")
        with pytest.raises(core.PartnerError):
            await core.reject_payout(s, po2.id)
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "0.00" and b["usd"]["paid"] == "139.98"
        await s.commit()


async def test_two_payout_requests_at_once_hold_once(pg):
    from app.domain.services.partners import config, core
    async with S(pg)() as s:
        await config.save(s, {"min_payout_usd": 100})
        p = await _partner(s)
        acc = await _account(s, p)
        await _credit(s, p, "150", "USD", "c1")
        await s.commit()
        pid, aid = p.id, acc.id

    async def one(key):
        async with S(pg)() as s2:
            try:
                await core.request_payout(s2, pid, amount_usd="120", account_id=aid, idem_key=key)
                await s2.commit()
                return True
            except core.PartnerError:
                await s2.rollback()
                return False
    results = await asyncio.gather(one("par-key-0001"), one("par-key-0002"))
    assert sorted(results) == [False, True]
    async with S(pg)() as s:
        b = await core.balances(s, pid)
        assert b["usd"]["available"] == "30.00" and b["usd"]["held"] == "120.00"


async def test_reconcile_catches_missed_hooks(pg):
    from app.domain.entities.admin_entities import SubscriptionRequest
    from app.domain.services.partners import core, hooks
    async with S(pg)() as s:
        p = await _partner(s)
        org, u = await _user(s, "+966500000004")
        ok_req = SubscriptionRequest(id=uuid.uuid4(), user_id=u.id, organization_id=org.id, plan_id="2",
                                     plan_name="business", status="pending", amount=Decimal("100"),
                                     currency="USD")
        no_req = SubscriptionRequest(id=uuid.uuid4(), user_id=u.id, organization_id=org.id, plan_id="2",
                                     plan_name="business", status="pending", amount=Decimal("100"),
                                     currency="USD")
        s.add_all([ok_req, no_req])
        await s.flush()
        for req in (ok_req, no_req):
            await core.record(s, p, core.Op(source="bank_transfer", source_ref=str(req.id), product="mobile",
                                            plan_key="business", amount=Decimal(100), currency="USD"))
        ok_req.status, no_req.status, no_req.rejection_reason = "approved", "rejected", "سند غير واضح"
        await s.commit()
        done = await hooks.reconcile(s)
        assert done["approved"] == 1 and done["rejected"] == 1
        again = await hooks.reconcile(s)
        assert again == {"approved": 0, "rejected": 0, "refunded": 0}
        r = await core.find(s, "bank_transfer", str(no_req.id))
        assert r.status == "rejected" and r.reject_reason == "سند غير واضح"
        b = await core.balances(s, p.id)
        assert b["usd"]["available"] == "10.00"


def test_partner_modules_do_not_import_python_jose():
    """The servers run PyJWT only (security round 06-12): python-jose is not
    installed there, so a partner module importing it would not start."""
    import pathlib
    root = pathlib.Path(__file__).resolve().parents[2] / "app"
    files = [root / "api/v1/partners.py", root / "api/v1/admin_partners.py",
             *sorted((root / "domain/services/partners").glob("*.py"))]
    for f in files:
        text = f.read_text(encoding="utf-8")
        assert "from jose" not in text and "import jose" not in text, f


def test_marketer_own_rates_and_limit_override_the_programme():
    """Owner 16-12b: phone and computer rate per marketer; limit per marketer."""
    from decimal import Decimal
    from types import SimpleNamespace

    from app.domain.services.partners import config, core

    cfg = config.merged({"rates": {"mobile": {"business": 10}, "desktop": {"desktop": 15}}, "min_payout_usd": 100})
    plain = SimpleNamespace(rate_mobile=None, rate_desktop=None, min_payout_usd=None)
    own = SimpleNamespace(rate_mobile=Decimal("12.5"), rate_desktop=Decimal("7"), min_payout_usd=Decimal("50"))
    assert core.rate_of(cfg, plain, "mobile", "business") == Decimal("10")
    assert core.rate_of(cfg, plain, "desktop", "desktop") == Decimal("15")
    assert core.rate_of(cfg, own, "mobile", "business") == Decimal("12.5")
    assert core.rate_of(cfg, own, "desktop", "desktop") == Decimal("7")
    assert core.effective_min_usd(cfg, plain) == Decimal("100.00")
    assert core.effective_min_usd(cfg, own) == Decimal("50.00")


def test_only_real_currency_codes_join_a_bank():
    import pytest

    from app.domain.services.partners import core

    for ok in ("USD", "SAR", "YER_OLD", "YER_NEW", " sar "):
        assert core.clean_currency(ok) == ok.strip().upper()
    for bad in ("", "US", "X1", "USDOLLAR", "YER_X", "../USD"):
        with pytest.raises(core.PartnerError):
            core.clean_currency(bad)


def test_agreement_reminders_a_month_three_weeks_and_a_week_before():
    from app.domain.services.partners import core

    assert core.contract_stage(45) is None
    assert core.contract_stage(31) is None
    assert core.contract_stage(30) == "30"
    assert core.contract_stage(24) == "30"
    assert core.contract_stage(23) == "23"
    assert core.contract_stage(8) == "23"
    assert core.contract_stage(7) == "7"
    assert core.contract_stage(0) == "7"
    assert core.contract_stage(-3) == "7"


def test_marketer_sounds_are_his_own_except_money():
    from app.domain.services.partners import notify

    assert notify.sound_of("referral_approved") == notify.sound_of("gift") == "money"
    assert notify.RES["money"] == "money"
    assert {notify.RES[k] for k in ("review", "reject", "general")} == {"p_review", "p_reject", "p_notify"}
    assert notify.CHANNEL["review"].endswith("_v2") and notify.CHANNEL["reject"].endswith("_v2")
    # Owner 17-12c: one calm sound of its own per kind, each on its own channel.
    assert notify.sound_of("contract_expiring") == "contract"
    assert notify.sound_of("broadcast") == "broadcast"
    assert notify.sound_of("payout_requested") == notify.sound_of("payout_approved") == "payout"
    assert notify.sound_of("account_approved") == "welcome"
    assert notify.sound_of("settings_changed") == "general"
    assert set(notify.CHANNEL) == set(notify.RES) == set(notify.IOS_SOUND)
    assert len(set(notify.CHANNEL.values())) == len(notify.CHANNEL)
    assert len(set(notify.RES.values())) == len(notify.RES)
