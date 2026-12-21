"""Business relay endpoints: carry device operations, keep nothing.

See app.domain.services.business_relay for the contract.
"""

from typing import Any
from uuid import UUID

import time

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import (
    get_current_org_id,
    get_current_session_id,
    get_current_user_uuid,
)
from app.core.database import get_db
from app.core import relay_wake, schema_once, sync_wake
from app.domain.services import business_relay as relay

# The rule every device decides conflicts by (docs/BUSINESS_SYNC_ENGINE.md).
# 1 = the builds before 12-12; 2 = server order + batch move, the same on
# Android, iPhone and the computer. Two devices on different rules can keep
# different books after offline sales collide, so once the admin requires a
# rule, a copy still on an older one exchanges nothing until it is updated
# (its work stays on the device and is sent after the update).
SYNC_RULE_KEY = "sync_rule_required"
_rule = {"at": 0.0, "value": 0}


async def required_sync_rule(db: AsyncSession, *, fresh: bool = False) -> int:
    """Never an error: the relay must carry work whatever happens to this
    setting (a missing table in a lab, a database hiccup) — then nothing is
    required. Read inside a savepoint, so a failed read leaves the request's
    own transaction usable."""
    if fresh or time.monotonic() - _rule["at"] > 20:
        from app.domain.services.admin_settings_service import AdminSettingsService
        value = 0
        try:
            async with db.begin_nested():
                value = int(await AdminSettingsService(db)._get_json(SYNC_RULE_KEY, 0) or 0)
        except Exception:  # noqa: BLE001
            value = 0
        _rule["value"] = value
        _rule["at"] = time.monotonic()
    return _rule["value"]


async def _same_rule(request: Request, db: AsyncSession = Depends(get_db)) -> None:
    need = await required_sync_rule(db)
    if need <= 1:
        return
    try:
        has = int(request.headers.get("x-sync-rule") or 1)
    except ValueError:
        has = 1
    if has < need:
        raise HTTPException(status_code=426, detail={
            "code": "update_required",
            "message_ar": "حدّث فيونا لمتابعة المزامنة. عملك محفوظ على هذا الجهاز ويُرسل بعد التحديث.",
            "message_en": "Update FYONA to continue syncing. Your work is kept on this device and is sent after the update.",
        })


router = APIRouter(dependencies=[Depends(_same_rule)])


def ok(data):
    return {"success": True, "message": "تم", "data": data}


class _Body(BaseModel):
    model_config = ConfigDict(extra="forbid")
    replica_id: UUID


class PushNotice(BaseModel):
    """Owner 07-12: a salary/debt done on the merchant's phone (offline too)
    tells the employee the moment it reaches the relay. The operation itself
    stays sealed; only this short line is readable, kept in the employee's
    notification center like any employment event."""
    model_config = ConfigDict(extra="forbid")
    user_id: UUID
    title: str = Field(min_length=1, max_length=80)
    body: str = Field(min_length=1, max_length=160)
    route: str = Field(default="/employee-profile", max_length=200,
                       pattern=r"^/employee-profile")


class PushItem(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: UUID
    branch_id: UUID | None = None
    kind: str = Field(default="ops", pattern=r"^ops$")
    payload: Any
    notice: PushNotice | None = None


class PushBody(_Body):
    items: list[PushItem] = Field(min_length=1, max_length=relay.MAX_BATCH)


class AckBody(_Body):
    ids: list[UUID] = Field(min_length=1, max_length=relay.MAX_BATCH)


class SnapshotBody(_Body):
    target: UUID
    payload: Any




async def _ready(db: AsyncSession):
    conn = await db.connection()
    await schema_once.ensure("business-relay", conn, relay.install)
    return conn


def _denied(exc: Exception) -> HTTPException:
    return HTTPException(403, "غير مصرح")


@router.post("/register", summary="ربط قاعدة بيانات الجهاز بالحساب")
async def register(body: _Body, org_id: str = Depends(get_current_org_id),
                   user_id: UUID = Depends(get_current_user_uuid),
                   session_id: UUID | None = Depends(get_current_session_id),
                   db: AsyncSession = Depends(get_db)):
    try:
        data = await relay.register(await _ready(db), org=UUID(org_id),
                                    user=user_id, session=session_id,
                                    replica_id=body.replica_id)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    return ok(data)


@router.post("/push", summary="تسليم عمليات الجهاز إلى محطة العبور")
async def push(body: PushBody, org_id: str = Depends(get_current_org_id),
               user_id: UUID = Depends(get_current_user_uuid),
               db: AsyncSession = Depends(get_db)):
    conn = await _ready(db)
    # Owner 06-12: a device that has not taken the account's reset yet never
    # sends its old operations back; its next pull brings the reset.
    waiting = (await conn.execute(text(
        "SELECT o.payload FROM business_relay_inbox i JOIN business_relay_ops o "
        "ON o.id = i.op_id WHERE i.replica_id = :r AND o.kind = 'reset' LIMIT 1"),
        {"r": body.replica_id})).scalar()
    if waiting is not None:
        from app.domain.services import business_reset_events as resets

        event = await resets.latest(db, org_id) or {}
        raise HTTPException(409, detail=resets.error_detail(event))
    try:
        data = await relay.push(
            conn, org=UUID(org_id), user=user_id,
            replica_id=body.replica_id,
            items=[item.model_dump(exclude={"notice"}) for item in body.items],
        )
    except relay.RelayRevoked as exc:
        raise HTTPException(410, "انتهت صلاحية الوصول") from exc
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    except relay.RelayInvalid as exc:
        raise HTTPException(422, "حمولة غير صالحة") from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    if body.items:
        # Owner 09-12: the store's other phones (the owner's devices, the
        # employees) fetch it now, app closed or not.
        try:
            others = (await conn.execute(text(
                "SELECT DISTINCT user_id FROM business_relay_replicas "
                "WHERE organization_id = :o AND retired = false AND id <> :r"),
                {"o": UUID(org_id), "r": body.replica_id})).scalars().all()
            await db.commit()
            sync_wake.wake(others)
        except Exception:  # never fails the push: the operations are stored
            await db.rollback()
    notices = [(item.id, item.notice) for item in body.items if item.notice]
    if notices:
        try:
            await _employee_notices(db, UUID(org_id), user_id, notices)
        except Exception:  # never fails the push: the operation is stored
            await db.rollback()
    return ok({"items": data})


async def _employee_notices(db: AsyncSession, org: UUID, sender: UUID, notices) -> None:
    from sqlalchemy import select as _select
    from app.domain.entities.auth_entities import User
    from app.domain.entities.branch_entities import BranchMember
    from app.domain.entities.notification_entities import AppNotification
    from app.domain.services.employment_notification_service import save_employment_event
    from app.domain.services.push_service import notify_user

    owner = (await db.execute(_select(User).where(User.id == sender))).scalar_one_or_none()
    if owner is None or str(owner.organization_id) != str(org):
        return  # only the merchant's own devices tell employees
    for op_id, notice in notices[:20]:
        member = (await db.execute(_select(BranchMember).where(
            BranchMember.organization_id == org,
            BranchMember.user_id == notice.user_id,
            BranchMember.status == "active"))).scalar_one_or_none()
        if member is None:
            continue
        event_id = f"employee-finance:{op_id}"
        seen = (await db.execute(_select(AppNotification.id).where(
            AppNotification.user_id == notice.user_id,
            AppNotification.event_id == event_id))).first()
        if seen is not None:
            continue  # a retried push never notifies twice
        await save_employment_event(db, recipient_id=notice.user_id, event_id=event_id,
                                    title=notice.title, body=notice.body,
                                    route=notice.route, image_url=owner.avatar if hasattr(owner, "avatar") else None)
        await db.commit()
        await notify_user(db, user_id=notice.user_id, title=notice.title,
                          body=notice.body, action_payload=notice.route)


class PullBody(_Body):
    # Long poll: hold the request up to this many seconds until something
    # arrives, so another device's work shows up within a second or two.
    wait: int = Field(default=0, ge=0, le=25)


@router.post("/pull", summary="العمليات الموجّهة لهذا الجهاز")
async def pull(body: PullBody, org_id: str = Depends(get_current_org_id),
               user_id: UUID = Depends(get_current_user_uuid),
               db: AsyncSession = Depends(get_db)):
    import asyncio

    loop = asyncio.get_running_loop()
    deadline = loop.time() + body.wait
    while True:
        # Registered before the read: a commit in between still wakes us.
        with relay_wake.listen(relay_wake.business_key(org_id)) as woke:
            try:
                data = await relay.pull(await _ready(db), org=UUID(org_id),
                                        user=user_id, replica_id=body.replica_id)
            except relay.RelayAccessDenied as exc:
                raise _denied(exc) from exc
            await db.commit()
            left = deadline - loop.time()
            if data["items"] or data["resync_required"] or left <= 0:
                return ok(data)
            woken = await relay_wake.sleep(woke, min(left, relay_wake.recheck()))
            # Nothing came and the wake-up channel was live all along: the
            # answer is still «nothing», no need to read the database again.
            if not woken and relay_wake.live() and deadline - loop.time() <= 0.05:
                return ok(data)


@router.post("/ack", summary="إقرار الحفظ المحلي")
async def ack(body: AckBody, org_id: str = Depends(get_current_org_id),
              user_id: UUID = Depends(get_current_user_uuid),
              db: AsyncSession = Depends(get_db)):
    try:
        purged = await relay.ack(await _ready(db), org=UUID(org_id),
                                 user=user_id, replica_id=body.replica_id,
                                 op_ids=body.ids)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    return ok({"purged": purged})


@router.post("/snapshot/request", summary="طلب نسخة كاملة من جهاز آخر")
async def snapshot_request(body: _Body, org_id: str = Depends(get_current_org_id),
                           user_id: UUID = Depends(get_current_user_uuid),
                           db: AsyncSession = Depends(get_db)):
    try:
        data = await relay.request_snapshot(await _ready(db), org=UUID(org_id),
                                            user=user_id,
                                            replica_id=body.replica_id)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    if data.pop("asked", False):
        # Owner 21-12: an employee joined while the merchant's phone was
        # away and waited for the store's data until the merchant opened the
        # store by hand. The phones that hold the data are woken (app closed
        # or not) the moment the copy is asked for — once per request, not
        # every time the waiting device repeats it (a phone that is off gets
        # the push when it is back).
        await _wake_others(db, org_id, body.replica_id)
    return ok(data)


async def _wake_others(db: AsyncSession, org_id: str, replica_id: UUID,
                       only: UUID | None = None) -> None:
    """Silent «sync now» push to the accounts of the store's other devices
    (or of the one device [only]). Never fails the request."""
    try:
        users = (await db.execute(text(
            "SELECT DISTINCT user_id FROM business_relay_replicas "
            "WHERE organization_id = :o AND retired = false AND id <> :r"
            + (" AND id = :t" if only else "")),
            {"o": UUID(org_id), "r": replica_id, **({"t": only} if only else {})},
        )).scalars().all()
        await db.commit()
        sync_wake.wake(users)
    except Exception:  # noqa: BLE001
        await db.rollback()


@router.post("/snapshot/serve", summary="تسليم نسخة كاملة لجهاز ينتظرها")
async def snapshot_serve(body: SnapshotBody,
                         org_id: str = Depends(get_current_org_id),
                         user_id: UUID = Depends(get_current_user_uuid),
                         db: AsyncSession = Depends(get_db)):
    try:
        sent = await relay.serve_snapshot(
            await _ready(db), org=UUID(org_id), user=user_id,
            replica_id=body.replica_id, target=body.target,
            payload=body.payload)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    except relay.RelayInvalid as exc:
        raise HTTPException(422, "حمولة غير صالحة") from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    if sent:
        # The waiting device takes its copy now, app closed or not.
        await _wake_others(db, org_id, body.replica_id, only=body.target)
    return ok({"sent": sent})


@router.post("/snapshot/applied", summary="اكتمل استلام النسخة الكاملة")
async def snapshot_applied(body: _Body, org_id: str = Depends(get_current_org_id),
                           user_id: UUID = Depends(get_current_user_uuid),
                           db: AsyncSession = Depends(get_db)):
    try:
        await relay.snapshot_applied(await _ready(db), org=UUID(org_id),
                                     user=user_id, replica_id=body.replica_id)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    return ok({})


@router.post("/restored", summary="أُعيدت نسخة احتياطية على هذا الجهاز")
async def restored(body: _Body, org_id: str = Depends(get_current_org_id),
                   user_id: UUID = Depends(get_current_user_uuid),
                   db: AsyncSession = Depends(get_db)):
    """Every other device of the account takes a fresh full copy."""
    try:
        told = await relay.announce_restore(await _ready(db), org=UUID(org_id),
                                            user=user_id, replica_id=body.replica_id)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    return ok({"devices_told": told})


@router.post("/retire", summary="إيقاف هذا الجهاز عن استلام العمليات")
async def retire(body: _Body, org_id: str = Depends(get_current_org_id),
                 user_id: UUID = Depends(get_current_user_uuid),
                 db: AsyncSession = Depends(get_db)):
    try:
        await relay.retire(await _ready(db), org=UUID(org_id), user=user_id,
                           replica_id=body.replica_id)
    except relay.RelayAccessDenied as exc:
        raise _denied(exc) from exc
    await db.commit()
    await relay_wake.notify(relay_wake.business_key(org_id))
    return ok({})


@router.get("/replicas", summary="أجهزتي المرتبطة بمحطة العبور")
async def replicas(org_id: str = Depends(get_current_org_id),
                   user_id: UUID = Depends(get_current_user_uuid),
                   db: AsyncSession = Depends(get_db)):
    return ok({"items": await relay.my_replicas(await _ready(db), org=UUID(org_id),
                                                user=user_id)})
