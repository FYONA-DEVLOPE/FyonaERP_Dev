"""The pictures of the app's own screens Sara may show (owner 25-12b).

The list is written by tools/sara_shots/build.py together with the pictures
inside the apps, so a name here always has a real picture there.
"""
import json
import os
import re
from functools import lru_cache

_FILE = os.path.join(os.path.dirname(__file__), '..', 'data', 'sara_shots.json')


@lru_cache(maxsize=1)
def catalog() -> dict:
    with open(_FILE, encoding='utf-8') as f:
        return json.load(f)


def _norm(v) -> str:
    return re.sub(r"[«»\"'*\s]+", '', str(v or ''))


def of(section: str) -> dict:
    return {k: v for k, v in catalog().items() if v['section'] == section}


def find(shot, spot, section=None):
    """(id, button) exactly as the app knows them, or None."""
    allowed = catalog() if section is None else of(section)
    want, button = _norm(shot), _norm(spot)
    if not button:
        return None
    named = [k for k in allowed if _norm(k) == want] or [k for k, v in allowed.items() if want in (_norm(v['ar']), _norm(v['en']))]
    for k in named:
        for name in allowed[k]['spots']:
            if _norm(name) == button:
                return k, name
    return None


def listing(section: str) -> str:
    """«id (page): button، button» lines for the prompt."""
    return '\n'.join(f"{k} ({v['ar']}): " + '، '.join(v['spots']) for k, v in of(section).items())
