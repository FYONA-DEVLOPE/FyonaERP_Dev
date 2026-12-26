"""Sara's provider is independent of Falcon and OpenCode configuration."""
import re

from openai import AsyncOpenAI
from app.core.config import settings
from app.domain.services.ai_router import classify_difficulty


def client():
    return AsyncOpenAI(api_key=settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY,
                       base_url=settings.SARA_BASE_URL, timeout=90, max_retries=1)


async def release(db):
    """Give the database connection back while the model thinks (26-12). The
    request kept it for the whole conversation, seconds each: ten people
    asking at once stopped every other request of the server. The session
    takes a connection again by itself at its next statement."""
    if db is None:
        return
    try:
        await db.commit()
    except Exception:  # noqa: BLE001 - nothing was pending that matters here
        await db.rollback()


def in_form(messages) -> bool:
    """Her last words were a question: the user's next line, however short,
    is an answer to be fitted into a form — the turn that needs thought most."""
    for m in reversed(messages or []):
        role = m.get('role') if isinstance(m, dict) else None
        if role == 'assistant' and not str(m.get('content') or '').strip():
            continue  # a tool call of this same turn
        if role == 'assistant':
            return bool(re.search(r'[؟?]', str(m.get('content') or '')))
        if role not in ('user', 'tool', 'system'):
            break
    return False


def thought_missing(messages) -> bool:
    """True when thinking cannot be asked for: the provider refuses a request
    in thinking mode unless every assistant message of the running turn (and
    every tool call) carries back the reasoning it was produced with. A step
    answered without thought has none — e.g. her plain reply that was sent
    back for correction, after which the turn looked like a form."""
    last_user = -1
    rows = [m for m in (messages or []) if isinstance(m, dict)]
    for i, m in enumerate(rows):
        if m.get('role') == 'user':
            last_user = i
    for i, m in enumerate(rows):
        if m.get('role') != 'assistant' or m.get('reasoning_content'):
            continue
        if m.get('tool_calls') or i > last_user:
            return True
    return False


def options(query, messages=None):
    # DeepSeek documents medium as mapping to its standard high budget;
    # never request max. Only a plain opening question skips thinking: an
    # answer to her own question, or a line carrying a figure, is read with
    # thought (owner 24-12: short answers out of order were asked again).
    hard = (classify_difficulty(query) != 'low' or bool(re.search(r'[0-9٠-٩]', str(query or '')))
            or in_form([m for m in (messages or []) if isinstance(m, dict)][:-1]))
    # Monitoring #86 (25-12): thinking switched on in the middle of a turn
    # whose earlier step had none was refused by the provider (400) and the
    # user saw «حدث خطأ مؤقت في الخادم». Such a turn finishes without it.
    think = hard and not thought_missing(messages)
    return {'model': settings.SARA_MODEL, 'max_tokens': 4096 if hard else 2048,
            'reasoning_effort': 'medium' if think else 'low',
            # Forms are filled the same way every time (owner 23-12): the
            # provider's default of 1.0 made her skip or add questions.
            'temperature': 0.3,
            'extra_body': {'thinking': {'type': 'enabled' if think else 'disabled'}}}
