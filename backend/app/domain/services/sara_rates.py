"""Today's exchange rates, answered at once (owner 26-12).

«كم الدولار اليوم مقابل الريال السعودي؟» in the shops' app, the personal
section, the marketers' app and the Falcon is one thing: the model only reads
WHICH currencies are meant; the rates come from the live store, are written
here figure by figure, and are drawn as cards. No source is ever named.
"""
from __future__ import annotations

import asyncio
import json
import math
import re
import time
from datetime import datetime, timedelta, timezone
from decimal import ROUND_HALF_UP, Decimal
from typing import Optional

from app.core.logging import get_logger
from app.domain.services.sara_presentation import currency_catalog, currency_name

logger = get_logger(__name__)

# «الريال اليمني» and «الليرة السورية» are two currencies each: a question
# without «قديم/جديد» is answered with both, never with a question.
BOTH = {"YER": ("YER_OLD", "YER_NEW"), "SYP": ("SYP_NEW", "SYP_OLD")}
USUAL = ("SAR", "YER_OLD", "YER_NEW", "AED", "EUR", "EGP")
MAX_PAIRS = 10
# The store is refreshed every hour; a question asks for newer than this.
FRESH_SECONDS = 600

MONTHS = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]
MONTHS_EN = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
             "November", "December"]

_MONEY = (r"عمل[ةه]|عملات|دولار|يورو|ريال|درهم|دينار|جنيه|لير[ةه]|باوند|استرليني|إسترليني|روبي|يوان|فرنك|شيكل|كرون|روبل|"
          r"(?<!\w)(?:ال)?ين(?!\w)|بيزو|بيسو|بات |وون|رينمنبي|دونغ|رينغ?يت|"
          r"سعودي|إماراتي|اماراتي|قطري|عماني|كويتي|بحريني|(?:ال|بال|لل)(?:يمني|عدني|صنعاني|قديم|جديد|مصري|أخضر|اخضر)|طبع[ةه]|"
          r"يطلع قديم|يطلع جديد|"
          r"currenc|dollar|euro|riyal|rial|dirham|dinar|pound|lira|rupee|yuan|yen\b|franc|shekel|krona|ruble|peso|"
          r"\b(?:USD|SAR|EUR|AED|YER|EGP|GBP|KWD|QAR|OMR|BHD|JOD|TRY|SYP|INR|CNY|JPY|IQD|LYD|MAD|DZD|TND|SDG)\b")
_ASKS = (r"صرف|سعر|أسعار|اسعار|مقابل|يساوي|تساوي|يسوى|يسوي|تسوى|يعادل|تعادل|بكم|بكام|كم|حو[ّ]?ل|تحويل|اليوم|"
         r"rate|exchange|worth|equal|convert|how much|\bfx\b|\bin\b|\bto\b")
_ASK = re.compile(rf"(?=.*(?:{_MONEY}))(?=.*(?:{_ASKS}))", re.I | re.S)
_TITLE = ("أسعار الصرف اليوم", "Exchange rates today")


def figure(v: float) -> str:
    """A rate or a converted amount, exact to six figures and never «0»."""
    if not v:
        return "0"
    d = Decimal(repr(float(v)))
    digits = max(2, 5 - math.floor(math.log10(abs(float(v))))) if abs(v) < 1000 else 2
    d = d.quantize(Decimal(1).scaleb(-min(digits, 14)), ROUND_HALF_UP)
    text = f"{d:,f}"
    return text.rstrip("0").rstrip(".") if "." in text else text


def known(code) -> Optional[str]:
    code = str(code or "").strip().upper()
    code = {"ILS": "PSS", "NIS": "PSS"}.get(code, code)     # as FYONA lists it (21-12)
    return code if code in BOTH or code == "USD" or code in currency_catalog() else None


async def rate(source: str, target: str) -> Optional[float]:
    """1 [source] in [target] at the newest rate of today."""
    from app.domain.services.currency_service import CurrencyService
    service = CurrencyService.get_instance()
    asked = getattr(service, "_last_refresh_attempt", None)
    if not isinstance(asked, (int, float)) or time.monotonic() - asked > FRESH_SECONDS:
        try:
            await asyncio.wait_for(service.get_all_rates(force_refresh=True), 8)
        except Exception as exc:  # noqa: BLE001 - the last approved rate answers
            logger.warning("sara_rates_refresh_failed", error=type(exc).__name__)
    info = await service.get_rate(source, target)
    value = (info or {}).get("rate")
    return float(value) if value and math.isfinite(float(value)) and value > 0 else None


def today(language: str) -> str:
    # The day of most of the users (Riyadh, Sana'a), not the server's.
    d = datetime.now(timezone.utc) + timedelta(hours=3)
    return f"{d.day} {MONTHS_EN[d.month - 1] if language == 'en' else MONTHS[d.month - 1]} {d.year}"


async def pairs(source, targets, amount=1) -> list[tuple[str, str, float, float]]:
    """[(from, to, amount, the rate of one)], the two rials apart."""
    a = known(source)
    wanted = [t for t in (known(x) for x in (targets or [])) if t]
    if not a:
        return []
    try:
        amount = float(amount or 1)
    except (TypeError, ValueError):
        amount = 1.0
    if not (0 < amount < 1e15):
        amount = 1.0
    out, seen = [], set()
    for s in BOTH.get(a, (a,)):
        for w in wanted or USUAL:
            for t in BOTH.get(w, (w,)):
                if s == t or (s, t) in seen or len(out) >= MAX_PAIRS:
                    continue
                seen.add((s, t))
                if value := await rate(s, t):
                    out.append((s, t, amount, value))
    return out


def rows(found, language: str) -> list[tuple[str, str, str]]:
    """(what, its value, the other way round)."""
    out = []
    for s, t, amount, value in found:
        a, b = currency_name(s, language), currency_name(t, language)
        note = "" if amount != 1 else f"1 {b} = {figure(1 / value)} {a}"
        if amount != 1:
            note = f"1 {a} = {figure(value)} {b}"
        out.append((f"{figure(amount)} {a}", f"{figure(amount * value)} {b}", note))
    return out


def card(found, language: str, title: Optional[str] = None) -> str:
    head = title or f"{_TITLE[language == 'en']} · {today(language)}"
    return "\n".join([f":::cards {head}", *(f"| {a} | {b} | {c} |" for a, b, c in rows(found, language)), ":::"])


def reply(found, language: str) -> str:
    """One line that answers, then the drawn list."""
    a, b, _ = rows(found, language)[0]
    line = f"**{a} = {b}**" if len(found) == 1 else (
        f"Today's rates, {today(language)}:" if language == "en" else f"أسعار اليوم {today(language)}:")
    return f"{line}\n\n{card(found, language)}"


_TOOL = [{"type": "function", "function": {
    "name": "show_rates",
    "description": "The message asks ONLY what one or more currencies are worth today, or how much an amount is in another currency.",
    "parameters": {"type": "object", "properties": {
        "requests": {"type": "array", "maxItems": 5, "items": {"type": "object", "properties": {
            "from_currency": {"type": "string", "description": "ISO code; YER_OLD / YER_NEW / SYP_OLD / SYP_NEW when old or new is said, YER or SYP when not"},
            "to_currencies": {"type": "array", "items": {"type": "string"}, "description": "same codes; empty when he names no other currency"},
            "amount": {"type": "number", "description": "1 when no amount is said"}},
            "required": ["from_currency", "to_currencies", "amount"]}}}, "required": ["requests"]}}},
    {"type": "function", "function": {
        "name": "something_else",
        "description": "Anything else: execute or record a transfer, balances, debts, accounts, prices of goods, reports, plans, how to use the app, enabling currencies, an opinion on where rates will go.",
        "parameters": {"type": "object", "properties": {}}}}]
_READ = """You sort one message of an Arabic or English user and call exactly one function.
show_rates: he only wants to KNOW a rate or what an amount equals in another currency («كم الدولار اليوم», «بكم السعودي بالقديم», «100 دولار كم تساوي ريال سعودي», "usd to egp").
something_else: everything else, above all when he wants a transfer or any operation DONE between accounts («حول 100 دولار من حساب الكريمي إلى جيب»), asks about his own balances, debts, invoices or products, or how the app works.
«الصنعاني/طبعة قديمة/القديم» = YER_OLD, «العدني/طبعة جديدة/الجديد» = YER_NEW, «السعودي» = SAR, «الإماراتي» = AED, «الأخضر» = USD.
A bare «ريال» next to a Yemeni currency is SAR; a bare «ريال» with nothing else means SAR and YER both as the asked currencies. A name shared by several countries (دينار، جنيه، ليرة) with no country: take the largest one or the one named earlier in the talk.
from_currency is the currency whose value is asked; an amount belongs to from_currency."""


def asks(message: str, history=None) -> bool:
    """Worth reading as a rate question: money and a question about it, or a
    short line right after a card of rates («وبالقديم؟»)."""
    text = str(message or "").strip()
    if not text or len(text) > 300:
        return False
    if _ASK.search(text):
        return True
    last = next((str(h.get("content") or h.get("text") or "") for h in reversed(history or [])
                 if isinstance(h, dict) and h.get("role") == "assistant"), "")
    return len(text) <= 60 and any(t in last for t in _TITLE)


async def read(message: str, history=None) -> list[dict]:
    """The currencies asked for; [] when it is another kind of message."""
    from app.core.config import settings
    from app.domain.services import sara_model
    if not (settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY):
        return []
    talk = [{"role": h["role"], "content": str(h.get("content") or h.get("text") or "")[:500]}
            for h in (history or [])[-4:] if isinstance(h, dict) and h.get("role") in ("user", "assistant")
            and (h.get("content") or h.get("text"))]
    quoted = ("Earlier:\n" + "\n".join(f"{m['role']}: {m['content']}" for m in talk) + "\n\nMessage: ") if talk else ""
    res = await sara_model.client().with_options(timeout=12, max_retries=1).chat.completions.create(
        model=settings.SARA_MODEL, max_tokens=500, temperature=0, tools=_TOOL, tool_choice="required",
        messages=[{"role": "system", "content": _READ}, {"role": "user", "content": quoted + message}],
        extra_body={"thinking": {"type": "disabled"}})
    calls = res.choices[0].message.tool_calls or []
    if not calls or calls[0].function.name != "show_rates":
        return []
    got = json.loads(calls[0].function.arguments or "{}").get("requests")
    return [r for r in got if isinstance(r, dict)] if isinstance(got, list) else []


async def found_in(message: str, history=None):
    if not asks(message, history):
        return []
    try:
        out: list = []
        for r in await read(message, history):
            targets = r.get("to_currencies")
            for p in await pairs(r.get("from_currency"), targets if isinstance(targets, list) else [], r.get("amount")):
                if p not in out and len(out) < MAX_PAIRS:
                    out.append(p)
        return out
    except Exception as exc:  # noqa: BLE001 - the ordinary conversation goes on
        logger.warning("sara_rates_failed", error=type(exc).__name__)
        return []


async def direct(message: str, history=None, language: str = "ar") -> Optional[str]:
    """The whole answer to a question about rates, or None: another message."""
    found = await found_in(message, history)
    return reply(found, language) if found else None


async def for_tool(source, target, amount=1) -> dict:
    """What Sara's own rate tool returns inside a longer conversation."""
    found = await pairs(source, [target], amount)
    if not found:
        return {"error": "لا يوجد سعر صرف متاح لهاتين العملتين الآن. لا تخترع سعرًا."}
    s, t, _, value = found[0]
    out = {"from": s, "to": t, "rate": value, "date": today("en")}
    if len(found) > 1:
        out = {"rates": [{"from": a, "to": b, "rate": v} for a, b, _, v in found], "date": today("en"),
               "note": "two currencies share this name: give both, or ask which one before an operation"}
    return out
