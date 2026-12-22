"""World geography for the marketers' programme (owner 21-12-2026).

country → governorate (first-level division) → areas (second-level
divisions; where a country has none, the towns of the governorate).
Built once by ``tools/partners/build_geo.py`` from GeoNames (CC-BY 4.0) with
Arabic names from GeoNames and Wikidata, and kept as small files beside this
code: ``countries.json`` and one ``<CC>.json.gz`` per country. Israel is
never listed; Palestine is.

The marketers' app and the admin app read the same lists from here, so a
marketer's areas and a merchant's address always use the same names.
"""
from __future__ import annotations

import gzip
import json
import os
import re
from functools import lru_cache
from typing import Optional

DATA = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(__file__)))), "data", "geo")


@lru_cache(maxsize=1)
def countries() -> list[dict]:
    with open(os.path.join(DATA, "countries.json"), encoding="utf-8") as fh:
        return json.load(fh)


@lru_cache(maxsize=1)
def _country_index() -> dict:
    return {c["code"]: c for c in countries()}


def country_of(code: Optional[str]) -> Optional[dict]:
    return _country_index().get((code or "").strip().upper())


@lru_cache(maxsize=48)
def regions(code: str) -> list[dict]:
    """[{id, ar, en, areas: [{id, ar, en}]}] of one country ([] if unknown)."""
    code = (code or "").strip().upper()
    if code not in _country_index():
        return []
    path = os.path.join(DATA, f"{code}.json.gz")
    if not os.path.isfile(path):
        return []
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        raw = json.load(fh)
    # ``places`` = how many places the governorate has in all (its page
    # by page list is ``areas()``); ``areas`` stays its districts.
    return [{"id": r[0], "ar": r[1], "en": r[2], "places": int(r[4]) if len(r) > 4 else len(r[3]),
             "areas": [{"id": a[0], "ar": a[1], "en": a[2]} for a in r[3]]} for r in raw]


def region_of(code: str, region_id: Optional[str]) -> Optional[dict]:
    for r in regions(code):
        if r["id"] == region_id:
            return r
    return None


def area_of(region: dict, area_id: Optional[str]) -> Optional[dict]:
    for a in region["areas"]:
        if a["id"] == area_id:
            return a
    rows, index, _ = _full(region["id"])
    i = index.get(str(area_id or ""))
    return None if i is None else {"id": rows[i][0], "ar": rows[i][1], "en": rows[i][2]}


# ── every place of a governorate (owner 22-12: «جميع المناطق بدون أي قصور») ──
#
# ``areas/<CC>/<region id>.json.gz`` = [[id, ar, en], …] already in reading
# order: the districts first, then cities, quarters and neighbourhoods, towns
# and villages (the bigger first). A governorate can hold tens of thousands
# of places, so the apps read them a page at a time and search here.

_SAFE_ID = re.compile(r"^[A-Z]{2}\.[A-Za-z0-9]{1,20}$")
_MARKS = re.compile("[\u064B-\u0652\u0670\u0640]")
_FOLD = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي"})


def fold(text: Optional[str]) -> str:
    """A name as people type it: no hamza, no vowel marks, «ة» = «ه»."""
    return " ".join(_MARKS.sub("", (text or "").lower()).translate(_FOLD).split())


@lru_cache(maxsize=24)
def _full(region_id: str) -> tuple:
    rid = str(region_id or "")
    rows: list = []
    if _SAFE_ID.match(rid):
        path = os.path.join(DATA, "areas", rid[:2], f"{rid}.json.gz")
        if os.path.isfile(path):
            with gzip.open(path, "rt", encoding="utf-8") as fh:
                rows = [tuple(r[:3]) for r in json.load(fh)]
    if not rows:
        region = region_of(rid[:2], rid)
        rows = [(a["id"], a["ar"], a["en"]) for a in (region or {}).get("areas", [])]
    return rows, {r[0]: i for i, r in enumerate(rows)}, [fold(r[1]) + "\n" + fold(r[2]) for r in rows]


def areas_total(region_id: str) -> int:
    return len(_full(region_id)[0])


def areas(region_id: str, q: Optional[str] = None, limit: int = 200, offset: int = 0) -> tuple[list[dict], int]:
    """One page of a governorate's places, and how many match in all.
    A search lists the names that START with the text first."""
    rows, _, folded = _full(region_id)
    f = fold(q)
    if f:
        starts = [i for i, t in enumerate(folded) if t.startswith(f) or ("\n" + f) in t]
        seen = set(starts)
        hits = starts + [i for i, t in enumerate(folded) if f in t and i not in seen]
    else:
        hits = range(len(rows))
    page = hits[offset:offset + limit]
    return [{"id": rows[i][0], "ar": rows[i][1], "en": rows[i][2]} for i in page], len(hits)
