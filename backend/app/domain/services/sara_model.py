"""Sara's provider is independent of Falcon and OpenCode configuration."""
import re

from openai import AsyncOpenAI
from app.core.config import settings
from app.domain.services.ai_router import classify_difficulty


def client():
    return AsyncOpenAI(api_key=settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY,
                       base_url=settings.SARA_BASE_URL, timeout=90, max_retries=1)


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


def options(query, messages=None):
    # DeepSeek documents medium as mapping to its standard high budget;
    # never request max. Only a plain opening question skips thinking: an
    # answer to her own question, or a line carrying a figure, is read with
    # thought (owner 24-12: short answers out of order were asked again).
    hard = (classify_difficulty(query) != 'low' or bool(re.search(r'[0-9٠-٩]', str(query or '')))
            or in_form([m for m in (messages or []) if isinstance(m, dict)][:-1]))
    return {'model': settings.SARA_MODEL, 'max_tokens': 4096 if hard else 2048,
            'reasoning_effort': 'medium' if hard else 'low',
            # Forms are filled the same way every time (owner 23-12): the
            # provider's default of 1.0 made her skip or add questions.
            'temperature': 0.3,
            'extra_body': {'thinking': {'type': 'enabled' if hard else 'disabled'}}}
