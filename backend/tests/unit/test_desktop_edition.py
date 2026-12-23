"""Computer (Windows) edition — Merchant plan rules (owner 11-12)."""
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest

from app.domain.services import desktop_edition as desk
from app.domain.services.section_entitlements import access_snapshot, active_subscriptions

NOW = datetime(2026, 12, 11, 12, 0, tzinfo=timezone.utc)


def _org(entries=None, **kw):
    base = dict(section_subscriptions=entries, subscription_plan=None, subscription_status=None,
                subscription_start_date=None, subscription_end_date=None, trial_end_date=None,
                business_setup_completed=True, has_used_free_plan=False)
    base.update(kw)
    return SimpleNamespace(**base)


def _cfg(**trial):
    stored = {"trial": trial} if trial else None
    return desk.merged(stored)


def test_platforms():
    assert desk.is_desktop_platform("windows")
    assert desk.is_desktop_platform(" Windows ")
    assert not desk.is_desktop_platform("android")
    assert not desk.is_desktop_platform("ios")
    assert not desk.is_desktop_platform(None)
    req = SimpleNamespace(headers={"X-Device-Platform": "windows"})
    assert desk.is_desktop_request(req)
    assert not desk.is_desktop_request(SimpleNamespace(headers={}))
    assert not desk.is_desktop_request(None)


def test_config_defaults_and_update():
    cfg = desk.merged(None)
    assert cfg["name_ar"] == "اشتراك التاجر"
    assert cfg["name_en"] == "Merchant Subscription"
    assert cfg["trial"] == {"enabled": False, "days": 7}
    update = desk.clean_update({"price": "250,5", "currency": "SAR", "trial": {"enabled": True, "days": 14}})
    stored = desk.apply(None, update)
    cfg = desk.merged(stored)
    assert cfg["price"] == 250.5 and cfg["currency"] == "SAR"
    assert cfg["trial"] == {"enabled": True, "days": 14}
    # A later partial trial update keeps the other trial field.
    cfg = desk.merged(desk.apply(stored, desk.clean_update({"trial": {"enabled": False}})))
    assert cfg["trial"] == {"enabled": False, "days": 14}


@pytest.mark.parametrize("bad", [
    {"price": -1}, {"price": True}, {"currency": "XXX"}, {"duration_days": 0},
    {"trial": {"days": 91}}, {"name_ar": "  "}, {"enabled": "yes"}, [],
])
def test_config_rejects(bad):
    with pytest.raises(ValueError):
        desk.clean_update(bad)


def test_phone_plan_never_opens_the_computer():
    end = (NOW + timedelta(days=100)).isoformat()
    org = _org({"business": {"status": "active", "start_date": NOW.isoformat(), "end_date": end}})
    assert not desk.access(org, _cfg(), NOW)["active"]
    projected = desk.project_status({"status": "active", "sections": access_snapshot(org, now=NOW)["sections"]},
                                    org, _cfg(), now=NOW)
    assert projected["sections"]["business"]["active"] is False
    assert projected["sections"]["personal"]["active"] is False
    assert projected["edition"] == "desktop"
    assert projected["status"] == "none"


def test_computer_plan_never_opens_the_phone():
    org = _org({"personal": {"status": "active", "start_date": NOW.isoformat(),
                             "end_date": (NOW + timedelta(days=5)).isoformat()}},
               subscription_plan="personal", subscription_status="active")
    desk.activate(org, 365, now=NOW, device_id="dev-1")
    # Phone readers: unchanged projection, no desktop key in active sections.
    assert set(active_subscriptions(org, NOW)) == {"personal"}
    assert org.subscription_plan == "personal"
    snap = access_snapshot(org, now=NOW)
    assert snap["sections"]["business"]["active"] is False
    assert snap["sections"]["personal"]["active"] is True
    # Computer: Business open, Personal never.
    projected = desk.project_status({"sections": snap["sections"]}, org, _cfg(), now=NOW)
    assert projected["sections"]["business"] == {"active": True, "plan": "desktop",
                                                  "end_date": (NOW + timedelta(days=365)).isoformat()}
    assert projected["sections"]["personal"]["active"] is False
    assert projected["status"] == "active"
    assert org.section_subscriptions["desktop"]["device_id"] == "dev-1"


def test_renewal_extends_from_the_end():
    org = _org({})
    desk.activate(org, 10, now=NOW)
    _, end = desk.activate(org, 30, now=NOW + timedelta(days=2))
    assert end == NOW + timedelta(days=40)


def test_trial_once_and_admin_switch():
    org = _org({})
    assert not desk.access(org, _cfg(), NOW)["trial_available"]          # off by default
    cfg = _cfg(enabled=True, days=5)
    assert desk.access(org, cfg, NOW)["trial_available"]
    desk.start_trial(org, cfg, now=NOW)
    state = desk.access(org, cfg, NOW + timedelta(days=1))
    assert state["active"] and state["plan"] == "trial"
    with pytest.raises(ValueError):
        desk.start_trial(org, cfg, now=NOW + timedelta(days=1))           # once only
    assert not desk.access(org, _cfg(enabled=False), NOW + timedelta(days=1))["active"]
    assert not desk.access(org, cfg, NOW + timedelta(days=6))["active"]    # ended
    projected = desk.project_status({"sections": {}}, org, cfg, now=NOW + timedelta(days=6))
    assert projected["status"] == "expired"


def test_cancel():
    org = _org({})
    desk.activate(org, 30, now=NOW)
    desk.cancel(org, now=NOW)
    assert not desk.access(org, _cfg(), NOW)["active"]
    assert org.section_subscriptions["desktop"]["status"] == "cancelled"


def test_project_keeps_pending_off_the_phone_gate():
    org = _org({})
    projected = desk.project_status({"status": "pending", "sections": {}}, org, _cfg(),
                                    pending={"id": "r1", "status": "pending"}, now=NOW)
    assert projected["status"] == "none"
    assert projected["desktop"]["pending_request"]["id"] == "r1"
    assert projected["desktop"]["plan"]["name_en"] == "Merchant Subscription"


@pytest.mark.asyncio
async def test_workspace_allowed_merchant_or_employee():
    merchant = _org({})
    employee_org = _org({})

    class _Db:
        async def get(self, _model, _id):
            return employee_org

    employee = SimpleNamespace(organization_id="emp-org")
    cfg = _cfg()
    assert not await desk.workspace_allowed(_Db(), merchant_org=merchant, user=employee, cfg=cfg, now=NOW)
    desk.activate(employee_org, 30, now=NOW)
    assert await desk.workspace_allowed(_Db(), merchant_org=merchant, user=employee, cfg=cfg, now=NOW)
    employee_org.section_subscriptions = {}
    desk.activate(merchant, 30, now=NOW)
    assert await desk.workspace_allowed(_Db(), merchant_org=merchant, user=employee, cfg=cfg, now=NOW)


def test_merchant_check_honours_the_computer_plan_on_computers_only():
    from fastapi import HTTPException
    from app.domain.services.merchant_subscription_service import require_merchant_subscription

    org = _org({})
    desk.activate(org, 30)
    token = desk._PLATFORM.set("android")
    try:
        with pytest.raises(HTTPException):
            require_merchant_subscription(org)
        desk._PLATFORM.set("windows")
        require_merchant_subscription(org)
    finally:
        desk._PLATFORM.reset(token)


@pytest.mark.asyncio
async def test_a_new_account_on_a_computer_finishes_the_business_questions(monkeypatch):
    """Owner 12-12: a new account on a computer (computer trial, no phone
    Business section) was refused at the end of the questions: ✕ and «تخطي»
    answered «network error». The phone keeps its own rule."""
    from fastapi import HTTPException
    from app.api.v1 import subscription as sub

    class Db:
        commits = 0

        async def commit(self):
            self.commits += 1

    cfg = _cfg(enabled=True, days=5)
    org = _org({}, business_setup_completed=False)
    desk.start_trial(org, cfg)
    assert desk.is_active(org, cfg)

    async def get_org(_id, _db):
        return org

    async def load_config(_db):
        return cfg

    async def phone_status(_org, _db):
        return {"sections": {"business": {"active": False}}}

    monkeypatch.setattr(sub, "_get_org", get_org)
    monkeypatch.setattr(sub, "_calc_status", phone_status)
    monkeypatch.setattr(desk, "load_config", load_config)
    computer = SimpleNamespace(headers={"X-Device-Platform": "windows"})
    phone = SimpleNamespace(headers={"X-Device-Platform": "android"})

    db = Db()
    await sub.complete_business_setup(org_id="o", db=db, request=computer)
    assert org.business_setup_completed is True and db.commits == 1

    # The same account on a phone: the phone section decides, as before.
    org.business_setup_completed = False
    with pytest.raises(HTTPException) as refused:
        await sub.complete_business_setup(org_id="o", db=Db(), request=phone)
    assert refused.value.status_code == 403 and org.business_setup_completed is False

    # A computer without a plan (trial ended, nothing paid) is still refused.
    bare = _org({}, business_setup_completed=False)

    async def get_bare(_id, _db):
        return bare

    monkeypatch.setattr(sub, "_get_org", get_bare)
    with pytest.raises(HTTPException):
        await sub.complete_business_setup(org_id="o", db=Db(), request=computer)
    assert bare.business_setup_completed is False


@pytest.mark.asyncio
async def test_a_trusted_computer_of_a_verified_number_is_not_asked_again(monkeypatch):
    """Owner 13-12: the computer got in with a code at sign-in, then «توثيق رقم
    الهاتف» came once more after subscribing. A number is verified once."""
    from app.domain.services import auth2_service as a2

    def db_with(dev, user):
        class Result:
            def scalar_one_or_none(self):
                return dev

        class Db:
            async def execute(self, _q):
                return Result()

            async def get(self, _model, _id):
                return user

        return Db()

    trusted = SimpleNamespace(trusted=True, revoked_at=None, desktop_verified_at=None)
    untrusted = SimpleNamespace(trusted=False, revoked_at=None, desktop_verified_at=None)
    user = SimpleNamespace(id="u", phone_e164="+967700000000")
    monkeypatch.setattr(a2, "store_review_account", lambda _u: False)

    monkeypatch.setattr(a2, "verification_pending", lambda _u: False)
    assert await desk.device_verified(db_with(trusted, user), "u", "d1") is True
    # A computer the account does not trust yet proves itself first.
    assert await desk.device_verified(db_with(untrusted, user), "u", "d1") is False
    # A number never proven (signed up without a code): asked — once.
    monkeypatch.setattr(a2, "verification_pending", lambda _u: True)
    assert await desk.device_verified(db_with(trusted, user), "u", "d1") is False
    done = SimpleNamespace(trusted=True, revoked_at=None, desktop_verified_at=NOW)
    assert await desk.device_verified(db_with(done, user), "u", "d1") is True
    # No device id, a removed device: never verified.
    assert await desk.device_verified(db_with(trusted, user), "u", None) is False
    gone = SimpleNamespace(trusted=True, revoked_at=NOW, desktop_verified_at=NOW)
    assert await desk.device_verified(db_with(gone, user), "u", "d1") is False


@pytest.mark.asyncio
async def test_the_free_plan_never_asks_for_the_number_code(monkeypatch):
    """Owner 16-12: «اذا التاجر دخل واشترك بالمجانيه يطلب منه تحقق من رقمه …
    التحقق فقط اذا اشترك في الباقه المدفوعه»."""
    cfg = _cfg(enabled=True, days=5)
    org = _org({})
    org.id = "own"
    desk.start_trial(org, cfg)
    assert desk.free_only(org, cfg)

    class _Db:
        async def get(self, _model, _id):
            return org

    async def config(_db):
        return cfg

    async def unverified(_db, _user, _device):
        return False

    monkeypatch.setattr(desk, "load_config", config)
    monkeypatch.setattr(desk, "device_verified", unverified)
    # Free: the store opens on a computer that proved nothing.
    await desk.require_workspace(_Db(), user_id="u", own_org_id="own", target_org_id="own", device_id="d1")
    # Paid: the same computer is asked for the code.
    desk.activate(org, 30)
    assert not desk.free_only(org, cfg)
    from fastapi import HTTPException
    with pytest.raises(HTTPException) as refused:
        await desk.require_workspace(_Db(), user_id="u", own_org_id="own", target_org_id="own", device_id="d1")
    assert refused.value.detail["code"] == "phone_verification_required"


# ── The administration's discount on the computer plan (owner 23-12) ──

def _offer(**kw):
    return {"discounts": {"desktop": {"percent": 25, "starts_on": "2026-12-10",
                                      "ends_on": "2026-12-20", **kw}}}


@pytest.mark.parametrize("day,expected", [(9, 0), (10, 25), (15, 25), (20, 25), (21, 0)])
def test_discount_runs_only_between_its_two_days(day, expected):
    now = datetime(2026, 12, day, 23, 30, tzinfo=timezone.utc)
    assert desk.discount_percent(_offer(), now) == expected


@pytest.mark.parametrize("controls", [None, {}, {"discounts": None}, {"discounts": {"business": {"percent": 50}}},
                                      {"discounts": {"desktop": {"percent": 0}}},
                                      {"discounts": {"desktop": {"percent": 100}}},
                                      {"discounts": {"desktop": {"percent": "x"}}},
                                      {"discounts": {"desktop": "junk"}}])
def test_no_discount_from_nothing_or_junk(controls):
    assert desk.discount_percent(controls, NOW) == 0


def test_buyer_price_keeps_the_admin_price_beside_it():
    cfg = desk.merged({"price": 89})
    priced = desk.with_discount(cfg, 20)
    assert (priced["price"], priced["base_price"], priced["discount_percent"]) == (71.2, 89.0, 20)
    assert cfg["price"] == 89.0 and "base_price" not in cfg
    plan = desk.public_plan(priced)
    assert (plan["price"], plan["base_price"], plan["discount_percent"]) == (71.2, 89.0, 20)
    plain = desk.public_plan(desk.with_discount(cfg, 0))
    assert plain["price"] == 89.0 and plain["base_price"] is None and plain["discount_percent"] is None
