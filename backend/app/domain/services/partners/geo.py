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
    return [{"id": r[0], "ar": r[1], "en": r[2],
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
    return None
