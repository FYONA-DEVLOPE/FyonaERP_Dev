"""Owner 13-12: the main phone, after the app was installed again, was asked
to verify itself and listed as one more device. A machine is recognised by
its own identity, not by the install."""

from datetime import timedelta

import pytest
from sqlalchemy import select

from app.domain.entities.auth2_entities import AuthDevice
from app.domain.entities.auth_entities import UserSession
from app.domain.services import auth2_service as a2

from tests.unit.auth2_support import (  # noqa: F401
    PASSWORD, PHONE, DeviceKey, auth_headers, env, proof, register,
)

pytestmark = pytest.mark.asyncio

HW = "a" * 64
OTHER_HW = "b" * 64


def _with_hw(dev: DeviceKey, hw: str = HW) -> dict:
    return {**dev.payload(), "hardware_id": hw}


async def _login(env, dev, payload):
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": payload,
            **(await proof(env, dev, "login"))}
    return await env.client.post("/auth2/login", json=body)


async def _devices(env):
    async with env.factory() as db:
        return list((await db.execute(select(AuthDevice))).scalars().all())


async def _live_sessions(env):
    async with env.factory() as db:
        return list((await db.execute(select(UserSession).where(
            UserSession.is_active.is_(True)))).scalars().all())


async def _register_with_hw(env, dev, hw=HW):
    tokens = await register(env, dev)
    # The app reports the machine with every signed-in request.
    r = await env.client.get("/auth/sessions", headers={
        **auth_headers(tokens, dev), "X-Device-Hardware": hw})
    assert r.status_code == 200, r.text
    return tokens


async def test_reinstall_on_the_main_phone_needs_no_verification_and_no_new_place(env):
    first = DeviceKey(name="S22 Ultra")
    await _register_with_hw(env, first)
    assert [d.hardware_id for d in await _devices(env)] == [HW]

    again = DeviceKey(name="S22 Ultra")  # the app installed again: new id, new key
    r = await _login(env, again, _with_hw(again))
    assert r.status_code == 200, r.text
    assert r.json()["device"] == {"device_id": again.id, "is_primary": True, "trusted": True}

    devices = await _devices(env)
    assert [(d.device_id, d.is_primary, d.trusted) for d in devices] == [(again.id, True, True)]
    sessions = await _live_sessions(env)
    assert [(s.fingerprint, s.is_primary) for s in sessions] == [(again.id, True)]


async def test_another_machine_is_still_verified(env):
    first = DeviceKey(name="S22 Ultra")
    await _register_with_hw(env, first)
    other = DeviceKey(name="S22 Ultra")
    r = await _login(env, other, _with_hw(other, OTHER_HW))
    assert r.status_code == 202 and r.json()["needs_verification"]
    # No identity reported (an older app): verified as before.
    old_app = DeviceKey(name="S22 Ultra")
    r = await _login(env, old_app, old_app.payload())
    assert r.status_code == 202 and r.json()["needs_verification"]


async def test_the_machine_identity_alone_opens_nothing(env):
    first = DeviceKey(name="S22 Ultra")
    await _register_with_hw(env, first)
    again = DeviceKey(name="S22 Ultra")
    # Right machine, wrong password.
    body = {"phone_e164": PHONE, "password": "Wrong-Passw0rd!", "device": _with_hw(again),
            **(await proof(env, again, "login"))}
    assert (await env.client.post("/auth2/login", json=body)).status_code == 401
    # Right machine and password, no proof of the new key.
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": _with_hw(again)}
    r = await env.client.post("/auth2/login", json=body)
    assert r.status_code == 202 and r.json()["needs_verification"]
    assert [d.device_id for d in await _devices(env)] == [first.id]


async def test_a_revoked_machine_is_not_let_back_in(env):
    first = DeviceKey(name="S22 Ultra")
    await _register_with_hw(env, first)
    async with env.factory() as db:
        dev = (await db.execute(select(AuthDevice))).scalar_one()
        dev.revoked_at = a2.utcnow()
        dev.trusted = False
        await db.commit()
    again = DeviceKey(name="S22 Ultra")
    r = await _login(env, again, _with_hw(again))
    assert r.status_code == 202 and r.json()["needs_verification"]


async def test_what_an_earlier_install_left_is_folded_into_the_machine(env):
    """The owner's list on 13-12: «main device» (the install of 07-12, never
    used again) and «this device» — the same phone, twice."""
    old = DeviceKey(name="S22 Ultra")
    await register(env, old)  # an app that reported no machine identity
    new = DeviceKey(name="S22 Ultra")
    async with env.factory() as db:
        user_id = (await db.execute(select(AuthDevice))).scalar_one().user_id
        device = await a2.trust_device(db, user_id, a2.parse_device(new.payload()), ip=None,
                                       make_primary_if_none=False)
        device.created_at = a2.utcnow() + timedelta(seconds=5)
        await db.commit()
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": new.payload(),
            **(await proof(env, new, "login"))}
    r = await env.client.post("/auth2/login", json=body)
    assert r.status_code == 200, r.text
    tokens = r.json()
    assert len(await _live_sessions(env)) == 2

    r = await env.client.get("/auth/sessions", headers={
        **auth_headers(tokens, new), "X-Device-Hardware": HW})
    assert r.status_code == 200, r.text
    assert len(r.json()) == 1
    devices = await _devices(env)
    assert [(d.device_id, d.is_primary, d.hardware_id) for d in devices] == [(new.id, True, HW)]
    assert [(s.fingerprint, s.is_primary) for s in await _live_sessions(env)] == [(new.id, True)]


async def test_a_second_phone_of_the_same_model_still_in_use_keeps_its_place(env):
    old = DeviceKey(name="S22 Ultra")
    old_tokens = await register(env, old)
    new = DeviceKey(name="S22 Ultra")
    async with env.factory() as db:
        user_id = (await db.execute(select(AuthDevice))).scalar_one().user_id
        await a2.trust_device(db, user_id, a2.parse_device(new.payload()), ip=None,
                              make_primary_if_none=False)
        await db.commit()
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": new.payload(),
            **(await proof(env, new, "login"))}
    tokens = (await env.client.post("/auth2/login", json=body)).json()
    async with env.factory() as db:  # the first phone is used after the second appeared
        for s in (await db.execute(select(UserSession).where(
                UserSession.fingerprint == old.id))).scalars().all():
            s.last_activity = a2.utcnow() + timedelta(minutes=5)
        await db.commit()
    r = await env.client.get("/auth/sessions", headers={
        **auth_headers(tokens, new), "X-Device-Hardware": HW})
    assert r.status_code == 200 and len(r.json()) == 2
    assert {d.device_id for d in await _devices(env)} == {old.id, new.id}
    r = await env.client.get("/auth/sessions", headers=auth_headers(old_tokens, old))
    assert r.status_code == 200


# ── Owner 22-12: «my own S22 was refused as a fourth device» ──
# The store copy and a copy installed from a file get different machine ids
# from Android; the device's name, model and system are the same.

HOME = {"X-Forwarded-For": "188.209.20.7"}
SAME_LINE = {"X-Forwarded-For": "188.209.20.93"}
ELSEWHERE = {"X-Forwarded-For": "41.33.10.2"}


async def _full_account(env):
    """The owner's phone (seen at home) and two computers: three of three."""
    phone = DeviceKey(name="S22 Ultra - AL-Qershi")
    tokens = await register(env, phone)
    r = await env.client.get("/auth/sessions", headers={
        **auth_headers(tokens, phone), "X-Device-Hardware": HW})
    assert r.status_code == 200
    async with env.factory() as db:
        first = (await db.execute(select(AuthDevice))).scalar_one()
        first.last_ip = "188.209.20.7"
        for name in ("DESKTOP-0S358GE", "DESKTOP-USPRN2R"):
            pc = DeviceKey(name=name)
            await a2.trust_device(db, first.user_id, a2.parse_device(pc.payload()), ip=None,
                                  make_primary_if_none=False)
            db.add(UserSession(user_id=first.user_id, refresh_token=f"t-{name}", fingerprint=pc.id,
                               device_name=name, is_active=True,
                               expires_at=a2.utcnow() + timedelta(days=30)))
        await db.commit()
    assert len(await _live_sessions(env)) == 3
    return phone


async def test_my_own_phone_from_another_copy_of_the_app_is_not_a_fourth_device(env):
    phone = await _full_account(env)
    again = DeviceKey(name="S22 Ultra - AL-Qershi")
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": _with_hw(again, OTHER_HW),
            **(await proof(env, again, "login"))}
    r = await env.client.post("/auth2/login", json=body, headers=SAME_LINE)
    assert r.status_code == 200, r.text                      # straight in: no refusal, no code
    assert r.json()["device"] == {"device_id": again.id, "is_primary": True, "trusted": True}
    sessions = await _live_sessions(env)
    assert len(sessions) == 3 and phone.id not in {s.fingerprint for s in sessions}
    assert len(await _devices(env)) == 3


async def test_the_same_phone_on_another_network_is_verified_but_never_refused(env):
    phone = await _full_account(env)
    again = DeviceKey(name="S22 Ultra - AL-Qershi")
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": _with_hw(again, OTHER_HW),
            **(await proof(env, again, "login"))}
    r = await env.client.post("/auth2/login", json=body, headers=ELSEWHERE)
    assert r.status_code == 202 and r.json()["needs_verification"], r.text   # not 409 «device limit»
    # Until it is verified the phone's earlier sign-in is untouched.
    assert phone.id in {s.fingerprint for s in await _live_sessions(env)}
    from tests.unit.auth2_support import drain
    r = await env.client.post("/auth2/login/verify/start", headers=ELSEWHERE, json={
        "verification_id": r.json()["verification_id"], "channel": "whatsapp"})
    assert r.status_code == 200, r.text
    await drain(env)
    r = await env.client.post("/auth2/login/verify", json={
        "challenge_id": r.json()["challenge_id"], "code": env.wa.last_code,
        **(await proof(env, again, "login_verify"))}, headers=ELSEWHERE)
    assert r.status_code == 200, r.text
    sessions = await _live_sessions(env)
    assert len(sessions) == 3 and again.id in {s.fingerprint for s in sessions}
    assert phone.id not in {s.fingerprint for s in sessions}
    devices = await _devices(env)
    assert len(devices) == 3 and [d.device_id for d in devices if d.is_primary] == [again.id]


async def test_a_device_that_is_none_of_mine_is_still_refused_when_full(env):
    await _full_account(env)
    stranger = DeviceKey(name="Redmi Note 12")
    body = {"phone_e164": PHONE, "password": PASSWORD, "device": _with_hw(stranger, OTHER_HW),
            **(await proof(env, stranger, "login"))}
    r = await env.client.post("/auth2/login", json=body, headers=HOME)
    assert r.status_code == 409 and r.json()["detail"]["code"] == "device_limit"
    assert r.json()["detail"]["devices"] == ["S22 Ultra - AL-Qershi", "DESKTOP-0S358GE", "DESKTOP-USPRN2R"]
