"""Marketer notifications: a row in the notification centre + a push.

The push is sent only AFTER the caller commits (``dispatch``), so a rolled
back operation never rings a phone. Each kind has its own sound:

* money  — commission added / transfer done / reward (the admin's money sound)
* reject — operation or request refused             (FYONA Partners' own sound)
* review — operation waiting for review             (FYONA Partners' own sound)
* broadcast — a message from the administration     (FYONA Partners' own sound)
* contract — the agreement is ending soon           (FYONA Partners' own sound)
* payout  — a transfer request received / accepted  (FYONA Partners' own sound)
* welcome — the account was approved                (FYONA Partners' own sound)
* lead    — an activation request (a merchant to visit) (FYONA Partners' own sound)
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
    # Owner 17-12c: one calm sound of its own per kind of notice.
    "broadcast": "broadcast", "contract_expiring": "contract",
    "payout_requested": "payout", "payout_approved": "payout",
    "account_approved": "welcome",
    # Teams (owner 21-12): the leader's share is money; the rest stays calm.
    "team_share": "money", "team_share_back": "reject", "team_joined": "welcome", "team_level": "welcome",
    # Activation requests (owner 21-12b): a soft sound of their own.
    "lead_new": "lead", "lead_transfer": "lead",
    "sara_rush": "general",
    "deduction": "reject",
    # A change of area decided by the administration (owner 22-12).
    "location_approved": "welcome", "location_rejected": "reject",
    # «مركز الإدارة والمراقبة» (owner 24-12c): calm sounds of its own, one
    # per kind of post, and one for a reply in a discussion.
    "centre_plan": "c_plan", "centre_promotion": "c_promo", "centre_event": "c_event",
    "centre_workshop": "c_event", "centre_news": "c_news", "centre_announcement": "c_news",
    "centre_reply": "c_reply", "centre_room": "c_reply", "centre_message": "c_reply",
    # His request to change his bank, decided by the administration.
    "bank_approved": "welcome", "bank_rejected": "reject",
}
CHANNEL = {"money": "partners_money", "reject": "partners_reject_v2", "review": "partners_review_v2",
           "general": "partners_general_v2", "broadcast": "partners_broadcast",
           "contract": "partners_contract", "payout": "partners_payout", "welcome": "partners_welcome",
           "lead": "partners_lead",
           "c_plan": "partners_centre_plan", "c_promo": "partners_centre_promo",
           "c_event": "partners_centre_event", "c_news": "partners_centre_news",
           "c_reply": "partners_centre_reply"}
# Android raw resource / iOS bundle file of each sound.
RES = {"money": "money", "reject": "p_reject", "review": "p_review", "general": "p_notify",
       "broadcast": "p_broadcast", "contract": "p_contract", "payout": "p_payout", "welcome": "p_welcome",
       "lead": "p_lead",
       "c_plan": "c_plan", "c_promo": "c_promo", "c_event": "c_event", "c_news": "c_news", "c_reply": "c_reply"}
IOS_SOUND = {k: f"{v}.wav" for k, v in RES.items()}

_PENDING_KEY = "partner_push"
# The loop keeps only a weak reference to a task: one that is not held here
# can be collected before it finishes, and its push is then never sent
# (owner 17-12c: «some notifications arrive and some do not»).
_TASKS: set = set()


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


def push_only(db: AsyncSession, partner_ids: Iterable, kind: str, title: str, body: str,
              data: Optional[dict] = None) -> int:
    """Ring the phones of these marketers WITHOUT a row in their notification
    list (owner 24-12c: the list stays as it is; a post of «مركز الإدارة»
    reaches the phone and is read inside the centre). Sent after commit."""
    payload = dict(data or {})
    payload["kind"] = kind
    ids = list(dict.fromkeys(partner_ids))
    queue = db.info.setdefault(_PENDING_KEY, [])
    for pid in ids:
        queue.append((pid, kind, title[:200], body, payload))
    return len(ids)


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
        task = asyncio.get_running_loop().create_task(_send_all(jobs))
        _TASKS.add(task)
        task.add_done_callback(_TASKS.discard)
    missed = sum(1 for pid, *_ in pending if not tokens.get(pid))
    if missed:
        logger.info("partner_push_no_device", count=missed)


def discard(db: AsyncSession) -> None:
    try:
        db.info.pop(_PENDING_KEY, None)
    except Exception:  # noqa: BLE001 - never raises
        pass


async def _send_all(jobs: list) -> None:
    invalid: list[str] = []
    for toks, kind, title, body, data in jobs:
        # One retry after a short pause: a passing network fault must not
        # lose the notification.
        for attempt in (1, 2):
            try:
                bad = await asyncio.to_thread(send, toks, kind=kind, title=title, body=body, data=data)
                invalid += bad
                logger.info("partner_push_sent", kind=kind, devices=len(toks), removed=len(bad))
                break
            except Exception as exc:  # noqa: BLE001
                logger.warning("partner_push_failed", error=str(exc), kind=kind, attempt=attempt)
                if attempt == 1:
                    await asyncio.sleep(2)
    if invalid:
        try:
            from app.core.database import async_session_factory
            async with async_session_factory() as s:
                await s.execute(delete(PartnerDevice).where(PartnerDevice.token.in_(invalid)))
                await s.commit()
        except Exception as exc:  # noqa: BLE001
            logger.warning("partner_push_cleanup_failed", error=str(exc))


# FCM refuses a whole message whose data has one of these keys (or a key
# starting with «google» / «gcm»). Root cause found 17-12: the broadcast
# carried «from», FCM answered INVALID_ARGUMENT, and that answer was read as
# «dead phone» — the marketer's device was deleted and nothing reached it
# afterwards.
_RESERVED_KEYS = {"from", "notification", "message_type", "collapse_key"}


def safe_data(data: dict) -> dict:
    out = {}
    for k, v in (data or {}).items():
        k = str(k)
        if k in _RESERVED_KEYS or k.startswith(("google", "gcm")):
            k = f"x_{k}"
        out[k] = "" if v is None else str(v)
    return out


def dead_tokens(tokens: list, responses) -> tuple[list, list]:
    """(tokens FCM says no longer exist, error codes of every failure).

    Only «this phone is gone» removes a device. A refused MESSAGE (invalid
    argument), a quota or a network fault never does."""
    dead, codes = [], []
    for tok, resp in zip(tokens, responses or []):
        if getattr(resp, "success", True):
            continue
        exc = getattr(resp, "exception", None)
        code = str(getattr(exc, "code", "") or type(exc).__name__).upper()
        codes.append(code)
        blob = f"{code} {type(exc).__name__} {exc}".upper().replace("-", "_")
        if "UNREGISTERED" in blob or "NOT_FOUND" in blob or "SENDER_ID_MISMATCH" in blob or "SENDERIDMISMATCH" in blob:
            dead.append(tok)
    return dead, codes


def build_message(token: str, *, kind: str, title: str, body: str, data: dict):
    from firebase_admin import messaging

    sound = sound_of(kind)
    payload = safe_data(data)
    payload.update(title=title, body=body, sound=sound)
    return messaging.Message(
        token=token,
        notification=messaging.Notification(title=title, body=body),
        data=payload,
        android=messaging.AndroidConfig(
            priority="high",
            ttl=86400,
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
    """Blocking FCM send (run in a thread). Returns the tokens of phones
    that no longer exist (never a token whose message was merely refused)."""
    from app.core.firebase import initialize_firebase, is_enabled

    tokens = list(dict.fromkeys(tokens))
    if not tokens or not is_enabled():
        return []
    initialize_firebase()
    from firebase_admin import messaging

    resp = messaging.send_each([build_message(t, kind=kind, title=title, body=body, data=data)
                                for t in tokens])
    dead, codes = dead_tokens(tokens, resp.responses)
    if codes:
        logger.warning("partner_push_refused", kind=kind, devices=len(tokens), codes=sorted(set(codes)),
                       removed=len(dead))
    return dead
