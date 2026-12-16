"""Partner programme settings, chosen by the administration.

Stored as one JSON row (`partner_settings.key = 'config'`) and always merged
over the defaults, so a missing key never breaks a reader.
"""
from __future__ import annotations

import copy
import json
from decimal import Decimal, ROUND_HALF_UP
from typing import Optional

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.domain.entities.partner_entities import PartnerSetting

MOBILE_PLANS = ("personal", "business", "premium")
DESKTOP_PLANS = ("desktop",)
PRODUCTS = {"mobile": MOBILE_PLANS, "desktop": DESKTOP_PLANS}

DEFAULTS: dict = {
    # Percent of what the customer actually paid, per product and plan.
    "rates": {
        "mobile": {"personal": 10, "business": 10, "premium": 10},
        "desktop": {"desktop": 10},
    },
    # Smallest payout a marketer may ask for, in US dollars.
    "min_payout_usd": 100,
    # Ways the administration pays marketers (the marketer picks one per account).
    "payout_methods": [
        {"id": "jaib", "ar": "جيب", "en": "Jaib", "enabled": True},
        {"id": "kuraimi", "ar": "الكريمي", "en": "Al-Kuraimi", "enabled": True},
        {"id": "hawala", "ar": "حوالة", "en": "Money transfer", "enabled": True},
    ],
    # New marketer sign-ups (switch off to pause registrations).
    "registration_open": True,
}

# Minor units per currency for rounding commissions (customer currencies).
_DECIMALS = {"KWD": 3, "BHD": 3, "OMR": 3, "YER": 0, "YER_OLD": 0, "YER_NEW": 0}


def decimals(currency: Optional[str]) -> int:
    return _DECIMALS.get((currency or "").upper(), 2)


def money(value, currency: Optional[str]) -> Decimal:
    q = Decimal(1).scaleb(-decimals(currency))
    return Decimal(str(value or 0)).quantize(q, rounding=ROUND_HALF_UP)


def merged(stored: Optional[dict]) -> dict:
    out = copy.deepcopy(DEFAULTS)
    if not isinstance(stored, dict):
        return out
    rates = stored.get("rates")
    if isinstance(rates, dict):
        for product, plans in PRODUCTS.items():
            got = rates.get(product)
            if isinstance(got, dict):
                for plan in plans:
                    try:
                        v = float(got.get(plan, out["rates"][product][plan]))
                    except (TypeError, ValueError):
                        continue
                    if 0 <= v <= 100:
                        out["rates"][product][plan] = v
    try:
        m = float(stored.get("min_payout_usd", out["min_payout_usd"]))
        if 0 < m <= 1_000_000:
            out["min_payout_usd"] = m
    except (TypeError, ValueError):
        pass
    methods = stored.get("payout_methods")
    if isinstance(methods, list):
        clean = []
        seen = set()
        for m in methods:
            if not isinstance(m, dict):
                continue
            mid = str(m.get("id") or "").strip().lower()[:32]
            ar = str(m.get("ar") or "").strip()[:60]
            if not mid or not ar or mid in seen:
                continue
            seen.add(mid)
            clean.append({"id": mid, "ar": ar, "en": str(m.get("en") or ar).strip()[:60],
                          "enabled": bool(m.get("enabled", True))})
        if clean:
            out["payout_methods"] = clean
    if "registration_open" in stored:
        out["registration_open"] = bool(stored.get("registration_open"))
    return out


async def load(db: AsyncSession) -> dict:
    row = (await db.execute(select(PartnerSetting).where(PartnerSetting.key == "config"))).scalar_one_or_none()
    try:
        return merged(json.loads(row.value) if row else None)
    except ValueError:
        return merged(None)


async def save(db: AsyncSession, change: dict, *, actor: Optional[str] = None) -> dict:
    """Merge `change` over the stored settings (validated) and keep it."""
    current = await load(db)
    candidate = copy.deepcopy(current)
    if isinstance(change.get("rates"), dict):
        for product, plans in change["rates"].items():
            if product in PRODUCTS and isinstance(plans, dict):
                for plan, v in plans.items():
                    if plan in PRODUCTS[product]:
                        candidate["rates"][product][plan] = v
    for key in ("min_payout_usd", "payout_methods", "registration_open"):
        if key in change:
            candidate[key] = change[key]
    clean = merged(candidate)
    row = (await db.execute(select(PartnerSetting).where(PartnerSetting.key == "config")
                            .with_for_update())).scalar_one_or_none()
    if row is None:
        db.add(PartnerSetting(key="config", value=json.dumps(clean, ensure_ascii=False), updated_by=actor))
    else:
        row.value = json.dumps(clean, ensure_ascii=False)
        row.updated_by = actor
    await db.flush()
    return clean


def rate_for(cfg: dict, product: str, plan_key: str) -> Decimal:
    try:
        return Decimal(str(cfg["rates"][product][plan_key]))
    except (KeyError, TypeError):
        return Decimal("0")


def method(cfg: dict, method_id: str) -> Optional[dict]:
    for m in cfg.get("payout_methods") or []:
        if m.get("id") == method_id:
            return m
    return None
