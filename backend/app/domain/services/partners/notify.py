"""Marketer notifications: a row in the notification centre + a push.

The push is sent only AFTER the caller commits (``dispatch``), so a rolled
back operation never rings a phone. Each kind has its own sound:

* money  — commission added / transfer done / reward (the admin's money sound)
* reject — operation or request refused             (FYONA Partners' own sound)
* review — operation waiting for review             (FYONA Partners' own sound)
* general — everything else                         (FYONA Partners' own sound)

Owner 17-12: the review / reject sounds borrowed from the admin app were
replaced by the marketers' own; Android keeps a channel's sound forever,
so the new sounds live on new channel ids (…_v2).
"""
from __future__ import annotations

import asyncio
import json
from typing import Iterable, Optional
from uuid import UUID

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import get_logger
from app.domain.entities.partner_entities import Partner, PartnerDevice, PartnerNotification

logger = get_logger("partners_notify")

SOUND_OF = {
    "referral_approved": "money", "payout_paid": "money", "gift": "money",
    "referral_rejected": "reject", "referral_refunded": "reject", "payout_rejected": "reject",
    "account_rejected": "reject", "account_suspended": "reject",
    "referral_pending": "review",
}
CHANNEL = {"money": "partners_money", "reject": "partners_reject_v2", "review": "partners_review_v2",
           "general": "partners_general_v2"}
# Android raw resource / iOS bundle file of each sound.
RES = {"money": "money", "reject": "p_reject", "review": "p_review", "general": "p_notify"}
IOS_SOUND = {k: f"{v}.wav" for k, v in RES.items()}

_PENDING_KEY = "partner_push"


def sound_of(kind: str) -> str:
    return SOUND_OF.get(kind, "general")


async def add(db: AsyncSession, partner: Partner | UUID, kind: str, *, ar: tuple[str, str],
              en: Optional[tuple[str, str]] = None, data: Optional[dict] = None,
              push: bool = True) -> PartnerNotification:
    """Write one notification for a marketer (in the caller's transaction)."""
    if not isinstance(partner, Partner):
        partner = await db.get(Partner, partner)
    title, body = ar
    if en and (partner.locale or "ar").startswith("en"):
        title, body = en
    payload = dict(data or {})
    payload["kind"] = kind
    row = PartnerNotification(partner_id=partner.id, kind=kind, title=title[:200], body=body,
                              data=json.dumps(payload, ensure_ascii=False))
    db.add(row)
    await db.flush()
    if push:
        db.info.setdefault(_PENDING_KEY, []).append(
            (partner.id, kind, title, body, {**payload, "notification_id": str(row.id)}))
    return row


async def dispatch(db: AsyncSession) -> None:
    """Send the pushes queued in this session. Call right after commit."""
    try:
        pending = db.info.pop(_PENDING_KEY, [])
    except Exception:  # noqa: BLE001
        return
    if not pending:
        return
    ids = list({p[0] for p in pending})
    try:
        rows = (await db.execute(select(PartnerDevice.partner_id, PartnerDevice.token)
                                 .where(PartnerDevice.partner_id.in_(ids)))).all()
    except Exception as exc:  # noqa: BLE001 - a push never breaks the caller
        logger.warning("partner_push_tokens_failed", error=str(exc))
        return
    tokens: dict = {}
    for pid, tok in rows:
        tokens.setdefault(pid, []).append(tok)
    jobs = [(tokens.get(pid, []), kind, title, body, data)
            for pid, kind, title, body, data in pending if tokens.get(pid)]
    if jobs:
        asyncio.get_running_loop().create_task(_send_all(jobs))


def discard(db: AsyncSession) -> None:
    try:
        db.info.pop(_PENDING_KEY, None)
    except Exception:  # noqa: BLE001 - never raises
        pass


async def _send_all(jobs: list) -> None:
    invalid: list[str] = []
    for toks, kind, title, body, data in jobs:
        try:
            invalid += await asyncio.to_thread(send, toks, kind=kind, title=title, body=body, data=data)
        except Exception as exc:  # noqa: BLE001
            logger.warning("partner_push_failed", error=str(exc), kind=kind)
    if invalid:
        try:
            from app.core.database import async_session_factory
            async with async_session_factory() as s:
                await s.execute(delete(PartnerDevice).where(PartnerDevice.token.in_(invalid)))
                await s.commit()
        except Exception as exc:  # noqa: BLE001
            logger.warning("partner_push_cleanup_failed", error=str(exc))


def build_message(token: str, *, kind: str, title: str, body: str, data: dict):
    from firebase_admin import messaging

    sound = sound_of(kind)
    payload = {str(k): str(v) for k, v in data.items()}
    payload.update(title=title, body=body, sound=sound)
    return messaging.Message(
        token=token,
        notification=messaging.Notification(title=title, body=body),
        data=payload,
        android=messaging.AndroidConfig(
            priority="high",
            notification=messaging.AndroidNotification(
                channel_id=CHANNEL[sound], color="#8E1B32",
                click_action="FLUTTER_NOTIFICATION_CLICK",
                sound=RES[sound],
            ),
        ),
        apns=messaging.APNSConfig(payload=messaging.APNSPayload(
            aps=messaging.Aps(sound=IOS_SOUND[sound], content_available=True))),
    )


def send(tokens: Iterable[str], *, kind: str, title: str, body: str, data: dict) -> list[str]:
    """Blocking FCM send (run in a thread). Returns tokens FCM called invalid."""
    from app.core.firebase import initialize_firebase, is_enabled
    from app.domain.services.push_service import classify_invalid_tokens

    tokens = list(dict.fromkeys(tokens))
    if not tokens or not is_enabled():
        return []
    initialize_firebase()
    from firebase_admin import messaging

    resp = messaging.send_each([build_message(t, kind=kind, title=title, body=body, data=data)
                                for t in tokens])
    return classify_invalid_tokens(tokens, resp.responses)
