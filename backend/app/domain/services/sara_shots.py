"""The pictures of the app's own screens Sara may show (owner 25-12b).

The list is written by tools/sara_shots/build.py together with the pictures
inside the apps, so a name here always has a real picture there. Every
picture has an Arabic and an English copy; the app shows the one of its own
language. «v1» is the list an app of 25-12b holds.
"""
import json
import os
import re
from functools import lru_cache

_DATA = os.path.join(os.path.dirname(__file__), '..', 'data')
PICTURES = os.path.join(_DATA, 'sara_shots')


@lru_cache(maxsize=2)
def catalog(v1: bool = False) -> dict:
    with open(os.path.join(_DATA, 'sara_shots_v1.json' if v1 else 'sara_shots.json'), encoding='utf-8') as f:
        return json.load(f)


def _norm(v) -> str:
    return re.sub(r"[«»\"'*\s]+", '', str(v or '')).lower()


def of(section: str, v1: bool = False) -> dict:
    return {k: v for k, v in catalog(v1).items() if v['section'] == section}


def find(shot, spot, section=None, v1: bool = False):
    """(id, button) exactly as the app knows them, or None. The button is
    recognised by its Arabic or its English name."""
    allowed = catalog(v1) if section is None else of(section, v1)
    want, button = _norm(shot), _norm(spot)
    if not button:
        return None
    named = [k for k in allowed if _norm(k) == want] or [k for k, v in allowed.items() if want in (_norm(v['ar']), _norm(v['en']))]
    # A long page is several pictures: the button may be on its next part.
    named += [k for n in list(named) for k in allowed if k not in named and re.sub(r'_\d$', '', k) == re.sub(r'_\d$', '', n)]
    for k in named:
        for name in allowed[k]['spots']:
            if button in (_norm(name), _norm((allowed[k].get('names') or {}).get(name))):
                return k, name
    return None


def listing(section: str, lang: str = 'ar', v1: bool = False) -> str:
    """«id (page): button، button» lines for the prompt."""
    if lang != 'en':
        return '\n'.join(f"{k} ({v['ar']}): " + '، '.join(v['spots']) for k, v in of(section, v1).items())
    return '\n'.join(f"{k} ({v['en']}): " + ', '.join((v.get('names') or {}).get(n, n) for n in v['spots'])
                     for k, v in of(section, v1).items())


def served(shot: str, spot: str, lang: str = 'ar') -> dict:
    """A users' app picture for an app that does not hold it: the file's name
    on the server, the page's size and the button's place in it."""
    v = catalog()[shot]
    en = lang == 'en' and spot in (v.get('spots_en') or {})
    return {'file': v['files'][1 if en else 0], 'w': v['w'], 'h': v['h'],
            'rect': (v['spots_en'] if en else v['spots'])[spot], 'page': v['en' if lang == 'en' else 'ar']}
