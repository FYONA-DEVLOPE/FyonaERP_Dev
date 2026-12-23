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

# What Sara may say about prices until the administration writes its own.
# Prices are no longer written by hand (owner 23-12): Sara reads them live
# from the system (system_now). The first default — a fixed price list — is
# dropped wherever it is still stored, so it can never contradict them.
LEGACY_SARA_NOTES = ("أسعار الاشتراك: الجوال (شخصي أو أعمال) 13 دولار، الباقة الذهبية للجوال 19 دولار، "
                     "الكمبيوتر 89 دولار.")
DEFAULT_SARA_NOTES = ""

DEFAULTS: dict = {
    # Percent of what the customer actually paid, per product and plan.
    "rates": {
        "mobile": {"personal": 10, "business": 10, "premium": 10},
        "desktop": {"desktop": 10},
    },
    # Smallest payout a marketer may ask for, in US dollars.
    "min_payout_usd": 100,
    # The banks a marketer may choose ONE of on the sign-up form (owner 16-12b).
    "payout_methods": [
        {"id": "jaib", "ar": "جيب", "en": "Jaib", "enabled": True},
        {"id": "kuraimi", "ar": "الكريمي", "en": "Al-Kuraimi", "enabled": True},
    ],
    # New marketer sign-ups (switch off to pause registrations).
    "registration_open": True,
    # Teams (owner 21-12): the administration opens as many team levels as
    # it wants. A marketer whose team reaches `members` approved members
    # earns `rate_mobile` / `rate_desktop` percent on his own operations
    # (the highest level reached counts; never below his ordinary rate).
    "team_tiers": [],
    # Who signs for the company in the agreement («ويمثلها», owner 21-12b).
    "company_rep": "",
    # Owner 22-12c: the training videos of the marketers' app
    # [{id, title_ar, title_en, url, minutes}] and what the administration
    # wants Sara to know as approved facts (prices, offers).
    "training_videos": [],
    "sara_notes": DEFAULT_SARA_NOTES,
}

MAX_TEAM_TIERS = 20
MAX_VIDEOS = 40


def clean_videos(raw) -> list:
    """Valid videos only: a title and an http(s) link."""
    out, seen = [], set()
    for i, v in enumerate(raw if isinstance(raw, list) else []):
        if not isinstance(v, dict):
            continue
        title = " ".join(str(v.get("title_ar") or "").split())[:80]
        url = str(v.get("url") or "").strip()[:500]
        if not title or not url.lower().startswith(("https://", "http://")):
            continue
        vid = "".join(c for c in str(v.get("id") or "") if c.isalnum() or c in "-_")[:40] or f"v{i + 1}"
        if vid in seen:
            vid = f"{vid}-{i + 1}"
        seen.add(vid)
        try:
            minutes = max(0, min(600, int(float(v.get("minutes") or 0))))
        except (TypeError, ValueError):
            minutes = 0
        out.append({"id": vid, "title_ar": title,
                    "title_en": " ".join(str(v.get("title_en") or "").split())[:80] or title,
                    "about_ar": " ".join(str(v.get("about_ar") or "").split())[:160],
                    "url": url, "minutes": minutes})
    return out[:MAX_VIDEOS]


def clean_tiers(raw) -> list:
    """Valid levels only, one per member count, smallest team first."""
    by: dict = {}
    for t in raw if isinstance(raw, list) else []:
        if not isinstance(t, dict):
            continue
        try:
            n = int(t.get("members"))
            rm = float(t.get("rate_mobile"))
            rd = float(t.get("rate_desktop"))
        except (TypeError, ValueError):
            continue
        if not (1 <= n <= 100_000 and 0 <= rm <= 100 and 0 <= rd <= 100):
            continue
        by[n] = {"members": n, "rate_mobile": rm, "rate_desktop": rd}
    return [by[n] for n in sorted(by)][:MAX_TEAM_TIERS]


def tier_for(cfg: dict, team_size: int) -> Optional[dict]:
    """The highest team level a team of this size has reached."""
    best = None
    for t in cfg.get("team_tiers") or []:
        if team_size >= t["members"]:
            best = t
    return best


def next_tier(cfg: dict, team_size: int) -> Optional[dict]:
    for t in cfg.get("team_tiers") or []:
        if team_size < t["members"]:
            return t
    return None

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
    out["team_tiers"] = clean_tiers(stored.get("team_tiers"))
    out["company_rep"] = " ".join(str(stored.get("company_rep") or "").split())[:120]
    out["training_videos"] = clean_videos(stored.get("training_videos"))
    if "sara_notes" in stored:
        out["sara_notes"] = str(stored.get("sara_notes") or "").replace(LEGACY_SARA_NOTES, "").strip()[:4000]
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
    for key in ("min_payout_usd", "payout_methods", "registration_open", "team_tiers", "company_rep",
                "training_videos", "sara_notes"):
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
