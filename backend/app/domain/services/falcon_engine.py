"""The Falcon's exact engine (owner 26-12-2026): every figure the Falcon says
is computed here, from the merchant's own dated sales. No model, no network.

Input: one compact row per product, made on the phone (or from the server's
own ledger): stock, cost, price, totals net of returns, and the quantity sold
in each of the last weeks (week 0 = the seven days ending today).

What it answers, and by which rule:
  demand    the last month, quarter and smoothed half year together, tested
            on the product's own past (rolling test)
  trend     Mann-Kendall test, 95 %: a rise or a fall is said only if proven
  cover     stock ÷ demand; the day it runs out
  order     demand × (delivery + cover) + a cushion for how much its months
            swing − stock, never more than sells before its shelf life ends
  dead/slow no sale for 90 days / more than 180 days of cover
  expiry    first-expiring first-out against the demand
  price     loss, minimum price, break-even volume of a discount
  ABC       share of the last 90 days' profit
What the data cannot prove is said to be unproven: `confidence` and `why`
travel with each figure, and a rate is None rather than a guess.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field
from datetime import date, timedelta
from typing import Iterable, Optional

LEAD_DAYS = 7        # delivery time when the merchant did not say his own
COVER_DAYS = 30      # one order is meant to last a month
Z95 = 1.645
DEAD_DAYS = 90
SLOW_COVER = 180
MAX_WEEKS = 130
WEAK_MARGIN = 0.10
MAX_ROWS = 6000


def num(value) -> float:
    try:
        v = float(value or 0)
    except (TypeError, ValueError):
        return 0.0
    return v if math.isfinite(v) else 0.0


def half_up(v: float, digits: int = 0) -> float:
    q = 10 ** digits
    return math.floor(abs(v) * q + 0.5 + 1e-9) / q * (1 if v >= 0 else -1)


@dataclass
class Product:
    id: str
    name: str
    unit: str = ""
    category: str = ""
    stock: float = 0.0
    min_stock: float = 0.0
    price: float = 0.0
    cost: float = 0.0
    sales: float = 0.0
    qty: float = 0.0
    cogs: float = 0.0
    profit: float = 0.0
    purchases: float = 0.0
    pqty: float = 0.0
    sales90: float = 0.0
    qty90: float = 0.0
    profit90: float = 0.0
    returned: float = 0.0
    age: int = 0                      # days since it was first bought / sold
    first: Optional[int] = None       # days since the first sale
    last: Optional[int] = None        # days since the last sale
    weeks: dict = field(default_factory=dict)   # {weeks ago: quantity}
    lots: list = field(default_factory=list)    # [(quantity, expiry date)]
    buys: list = field(default_factory=list)    # days ago of each purchase
    service: bool = False
    money_known: bool = True          # False: a rate is missing, money partial
    branch: str = ""
    m: dict = field(default_factory=dict)       # the measured figures


# ── reading the rows ──────────────────────────────────────────────────────
def _date(value) -> Optional[date]:
    try:
        return date.fromisoformat(str(value)[:10])
    except (TypeError, ValueError):
        return None


def _days(value) -> Optional[int]:
    if value is None or value == "":
        return None
    v = num(value)
    return int(v) if 0 <= v < 40000 else None


def read_rows(raw_rows) -> list[Product]:
    """Rows from the phone, re-shaped; nothing else in them is trusted."""
    out = []
    for raw in (raw_rows if isinstance(raw_rows, list) else [])[:MAX_ROWS]:
        if not isinstance(raw, dict) or not str(raw.get("name") or "").strip():
            continue
        weeks = {}
        for k, v in (raw.get("w") if isinstance(raw.get("w"), dict) else {}).items():
            try:
                i = int(k)
            except (TypeError, ValueError):
                continue
            q = num(v)
            if 0 <= i < MAX_WEEKS and q > 0:
                weeks[i] = q
        lots = []
        for lot in (raw.get("lots") if isinstance(raw.get("lots"), list) else [])[:60]:
            if isinstance(lot, (list, tuple)) and len(lot) == 2:
                day, q = _date(lot[1]), num(lot[0])
                if day and q > 0:
                    lots.append((q, day))
        p = Product(
            id=str(raw.get("id") or "")[:64], name=" ".join(str(raw["name"]).split())[:200],
            unit=str(raw.get("unit") or "")[:40], category=str(raw.get("cat") or "")[:120],
            branch=str(raw.get("branch_name") or "")[:120],
            stock=num(raw.get("stock")), min_stock=max(0.0, num(raw.get("min"))),
            price=max(0.0, num(raw.get("price"))), cost=max(0.0, num(raw.get("cost"))),
            sales=num(raw.get("sales")), qty=max(0.0, num(raw.get("qty"))), cogs=num(raw.get("cogs")),
            profit=num(raw.get("profit")), purchases=num(raw.get("buy")), pqty=num(raw.get("bqty")),
            sales90=num(raw.get("s90")), qty90=max(0.0, num(raw.get("q90"))), profit90=num(raw.get("p90")),
            returned=max(0.0, num(raw.get("ret"))),
            age=_days(raw.get("age")) or 0, first=_days(raw.get("first")), last=_days(raw.get("last")),
            weeks=weeks, lots=sorted(lots, key=lambda x: x[1]),
            buys=[d for d in (_days(b) for b in (raw.get("buys") or [])[:12]) if d is not None]
            if isinstance(raw.get("buys"), list) else [],
            service=raw.get("svc") is True, money_known=raw.get("fx") is not True)
        out.append(p)
    return out


def name_key(name: str) -> str:
    return " ".join(str(name).lower().split())


def merge_branches(rows: list[Product]) -> list[Product]:
    """«جميع الفروع»: the same name in several branches is one product."""
    merged: dict[str, Product] = {}
    value: dict[str, float] = {}
    for p in rows:
        key = name_key(p.name)
        e = merged.get(key)
        if e is None:
            merged[key] = Product(**{**p.__dict__, "weeks": dict(p.weeks), "lots": list(p.lots),
                                     "buys": list(p.buys), "branch": "", "m": {}})
            value[key] = max(p.stock, 0) * p.cost
            continue
        value[key] += max(p.stock, 0) * p.cost
        for f in ("stock", "min_stock", "sales", "qty", "cogs", "profit", "purchases", "pqty",
                  "sales90", "qty90", "profit90", "returned"):
            setattr(e, f, getattr(e, f) + getattr(p, f))
        e.price = e.price or p.price
        e.cost = e.cost or p.cost
        e.category = e.category or p.category
        e.age = max(e.age, p.age)
        e.first = max((d for d in (e.first, p.first) if d is not None), default=None)
        e.last = min((d for d in (e.last, p.last) if d is not None), default=None)
        for w, q in p.weeks.items():
            e.weeks[w] = e.weeks.get(w, 0.0) + q
        e.lots = sorted(e.lots + p.lots, key=lambda x: x[1])
        e.buys = sorted(set(e.buys + p.buys))[:12]
        e.money_known = e.money_known and p.money_known
    for key, e in merged.items():
        if e.stock > 0 and value[key] > 0:
            e.cost = value[key] / e.stock
    return list(merged.values())


# ── demand ────────────────────────────────────────────────────────────────
def series(p: Product) -> list[float]:
    """Weekly quantities, oldest first, over the weeks the product could sell.

    Whole weeks since it entered the shop; if it is out of stock now, the
    empty weeks since its last sale are not «no demand» and are left out.
    """
    horizon = max([p.age, p.first or 0]) + 1
    n = min(MAX_WEEKS, max(horizon // 7, 0))
    if p.weeks:
        n = max(n, max(p.weeks) + 1)
    newest = 0
    if p.stock <= 0 and p.weeks:
        newest = min(p.weeks)
    return [p.weeks.get(w, 0.0) for w in range(n - 1, newest - 1, -1)]


def _mean(xs) -> float:
    xs = list(xs)
    return sum(xs) / len(xs) if xs else 0.0


def _ses(y, a) -> float:
    level = y[0]
    for v in y[1:]:
        level += a * (v - level)
    return level


def _level(y) -> float:
    """The demand to expect now: the last month, the last quarter and a
    smoothed half year, weighed alike. On a million real sales of a real shop
    (UCI Online Retail II, 8,898 product-dates) this blend forecast the next
    five weeks better than any one method, and better than choosing for each
    product the method that had fitted it best."""
    return (_mean(y[-4:]) + _mean(y[-13:]) + _ses(y[-26:], 0.2)) / 3


def forecast(y: list[float]) -> dict:
    """Weekly demand, and how far the same rule was off on this product's own
    past: at each past week, what it said then against the four weeks after."""
    n = len(y)
    if n == 0 or not any(y):
        return {"weekly": None, "error": None, "tests": 0}
    if n < 10:
        return {"weekly": _mean(y), "error": None, "tests": 0}
    starts = range(max(6, n - 30), n - 3)
    real = [_mean(y[t:t + 4]) for t in starts]
    level = _mean(real)
    off = _mean(abs(r - _level(y[:t])) for r, t in zip(real, starts))
    return {"weekly": max(0.0, _level(y)), "error": off / level if level > 0 else None, "tests": len(starts)}


def trend(y: list[float]) -> Optional[str]:
    """'up' / 'down' only when proven (Mann-Kendall with ties, 95 %) on the
    last half year; 'flat' when the test ran and proved nothing; None when
    there is too little to test."""
    y = y[-26:]
    n = len(y)
    if n < 10 or sum(1 for v in y if v > 0) < 5:
        return None
    s = sum((y[j] > y[i]) - (y[j] < y[i]) for i in range(n - 1) for j in range(i + 1, n))
    ties: dict[float, int] = {}
    for v in y:
        ties[v] = ties.get(v, 0) + 1
    var = (n * (n - 1) * (2 * n + 5) - sum(t * (t - 1) * (2 * t + 5) for t in ties.values())) / 18
    if var <= 0:
        return "flat"
    z = (s - 1) / math.sqrt(var) if s > 0 else (s + 1) / math.sqrt(var) if s < 0 else 0.0
    return "up" if z > 1.96 else "down" if z < -1.96 else "flat"


def _std(xs) -> float:
    xs = list(xs)
    if len(xs) < 2:
        return 0.0
    m = _mean(xs)
    return math.sqrt(sum((x - m) ** 2 for x in xs) / (len(xs) - 1))


def _month_std(y) -> float:
    """How much four-week sales swing. Weeks that make up for each other cost
    no stock; busy months do, and the weekly spread alone misses them."""
    y = y[-52:]
    if len(y) < 12:
        return _std(y) * 2 if len(y) >= 4 else 0.0
    return _std(sum(y[i:i + 4]) for i in range(len(y) - 3))


def confidence(y: list[float]) -> str:
    sold = sum(1 for v in y if v > 0)
    if len(y) >= 26 and sold >= 12:
        return "high"
    if len(y) >= 8 and sold >= 4:
        return "medium"
    return "low" if sold else "none"


def whole(p: Product) -> bool:
    """Sold and counted in whole pieces (never «order 3.4 boxes»)."""
    return all(abs(v - round(v)) < 1e-6 for v in [p.stock, *p.weeks.values()])


def order_quantity(p: Product, *, lead: int = LEAD_DAYS, cover: int = COVER_DAYS,
                   weekly: Optional[float] = None, sigma: Optional[float] = None) -> Optional[dict]:
    """How much to buy now; None when the demand is unknown."""
    rate = p.m.get("weekly") if weekly is None else weekly
    if not rate:
        return None
    sd = p.m.get("sigma", 0.0) if sigma is None else sigma
    span = (lead + cover) / 7
    need = rate * span
    safety = Z95 * sd * math.sqrt(span / 4)
    # A few lucky weeks must not triple an order.
    safety = min(safety, 1.5 * need)
    target = need + safety
    capped = False
    shelf = p.m.get("shelf")
    if shelf and target > rate * shelf / 7:
        target, capped = rate * shelf / 7, True
    target = max(target, 0.0 if capped else p.min_stock)
    q = target - max(p.stock, 0.0)
    q = max(0.0, math.ceil(q - 1e-6) if whole(p) else half_up(q, 2))
    return {"qty": q, "cost": half_up(q * p.cost, 2) if p.cost > 0 else None, "need": need, "safety": safety,
            "target": target, "lead": lead, "cover": cover, "capped": capped}


# ── one product ───────────────────────────────────────────────────────────
def measure(p: Product, today: date) -> Product:
    y = series(p)
    f = forecast(y)
    m = p.m = {"history_weeks": len(y), "sold_weeks": sum(1 for v in y if v > 0),
               "confidence": confidence(y), "trend": trend(y), **f}
    if p.last is not None and p.last > DEAD_DAYS and p.stock > 0:
        # It was on the shelf and nobody bought it: whatever smoothing says,
        # the demand of today is nothing.
        m["weekly"] = 0.0
    m["sigma"] = _month_std(y)
    m["value"] = half_up(max(p.stock, 0.0) * p.cost, 2)
    margin_known = p.sales > 0 and p.money_known and (p.cogs > 0 or p.profit != 0 or p.service)
    m["margin"] = p.profit / p.sales if margin_known else None
    m["unit_margin"] = ((p.price - p.cost) / p.price) if p.price > 0 and p.cost > 0 else None
    m["unit_profit"] = (p.profit / p.qty if margin_known and p.qty > 0 else
                        p.price - p.cost if p.price > 0 and p.cost > 0 else None)
    # Shelf life: the merchant's own expiry dates, against his usual buying.
    if p.lots:
        left = [(d - today).days for _, d in p.lots]
        fresh = max(left)
        m["shelf"] = fresh if fresh > 0 else None
        m["next_expiry"] = p.lots[0][1].isoformat()
    weekly = m["weekly"]
    daily = weekly / 7 if weekly else 0.0
    if p.service:
        m["cover"] = None
    elif daily > 0:
        m["cover"] = max(p.stock, 0.0) / daily
        if p.stock > 0:
            m["runs_out"] = (today + timedelta(days=min(int(m["cover"]), 3650))).isoformat()
    else:
        m["cover"] = None
    # Expiry, first-expiring first: what cannot sell in time.
    risk, sold_by, expired = 0.0, 0.0, 0.0
    for q, d in p.lots:
        left = (d - today).days
        if left <= 0:
            expired += q
            continue
        room = max(0.0, daily * left - sold_by) if daily > 0 else 0.0
        used = min(q, room)
        sold_by += used
        if left <= 180:
            risk += q - used
    m["expired_qty"] = half_up(min(expired, max(p.stock, 0.0)), 2)
    m["expiry_risk_qty"] = (math.ceil(risk - 1e-6) if whole(p) else half_up(risk, 2))
    m["expiry_risk_qty"] = min(m["expiry_risk_qty"], max(0.0, p.stock - m["expired_qty"]))
    m["expiry_risk_value"] = half_up((m["expired_qty"] + m["expiry_risk_qty"]) * p.cost, 2)
    # Not moving.
    quiet = p.last if p.last is not None else p.age
    m["quiet_days"] = quiet
    m["dead"] = not p.service and p.stock > 0 and quiet >= DEAD_DAYS and p.age >= DEAD_DAYS
    m["slow"] = (not m["dead"] and not p.service and p.stock > 0 and m["cover"] is not None
                 and m["cover"] > SLOW_COVER and m["confidence"] in ("high", "medium"))
    m["excess_qty"] = 0.0
    if m["dead"]:
        m["excess_qty"] = p.stock
    elif m["slow"]:
        m["excess_qty"] = max(0.0, math.floor(p.stock - daily * DEAD_DAYS) if whole(p)
                              else half_up(p.stock - daily * DEAD_DAYS, 2))
    m["excess_value"] = half_up(m["excess_qty"] * p.cost, 2)
    # Out while it sells: the profit of each day without it.
    m["out"] = not p.service and p.stock <= 0 and p.qty > 0 and (p.last or 0) <= 180
    m["lost_month"] = (half_up(daily * 30 * m["unit_profit"], 2)
                       if m["out"] and daily > 0 and (m["unit_profit"] or 0) > 0 else 0.0)
    m["order"] = None if (p.service or m["dead"] or m["slow"]) else order_quantity(p)
    lead_cover = LEAD_DAYS + (Z95 * m["sigma"] * math.sqrt(LEAD_DAYS / 28) / daily if daily > 0 else 0)
    # `price_loss` is about today's price list; `loss` about what was sold.
    m["price_loss"] = p.price > 0 and p.cost > 0 and p.price < p.cost
    m["loss"] = p.sales > 0 and p.profit < 0 and p.money_known
    m["low"] = (not m["out"] and not m["dead"] and not m["slow"] and p.stock > 0 and daily > 0 and
                (m["cover"] <= min(lead_cover, LEAD_DAYS * 3) or p.stock <= p.min_stock)
                and bool(m["order"]) and m["order"]["qty"] > 0)
    m["verdict"], m["evidence"] = verdict(p)
    return p


def wait_for_season(p: Product, sold_last: Optional[float], starts: date) -> bool:
    """Goods of one season, out of it: a quiet air conditioner in December is
    not a failure. [sold_last] is what the shop sold of it in that season
    last time (None: no record that old). True when nothing should be
    cleared; what the season will not take stays marked as too much.

    What the goods are must say it, never the shop's past alone: on the real
    retail data, of the products that were quiet now and had sold in the same
    months a year before, under half came back."""
    m = p.m
    if not (m["dead"] or m["slow"]) or m["expired_qty"] or m["expiry_risk_qty"]:
        return False
    if sold_last is not None and sold_last <= 0:
        return False
    keep = p.stock if sold_last is None else min(p.stock, sold_last)
    extra = p.stock - keep
    if extra > 0.25 * p.stock:
        # More than its season takes: only the rest of it is too much.
        m["excess_qty"] = min(m["excess_qty"], math.floor(extra) if whole(p) else half_up(extra, 2))
        m["excess_value"] = half_up(m["excess_qty"] * p.cost, 2)
        m["season_takes"] = keep
        return False
    m.update(dead=False, slow=False, waiting=True, season_starts=starts.isoformat(), season_sold=sold_last,
             excess_qty=0.0, excess_value=0.0, order=None, low=False)
    m["verdict"], m["evidence"] = verdict(p)
    return True


def end_of_season(p: Product, days_left: int) -> None:
    """Goods of one season near its end: buy for the days that are left."""
    o = p.m["order"]
    if not o or days_left >= LEAD_DAYS + COVER_DAYS:
        return
    p.m["season_left"] = days_left
    if days_left <= LEAD_DAYS:
        p.m.update(order=None, low=False, out=False, lost_month=0.0)
        return
    p.m["order"] = order_quantity(p, cover=days_left - LEAD_DAYS)
    p.m["low"] = p.m["low"] and p.m["order"]["qty"] > 0


def verdict(p: Product) -> tuple[str, list]:
    """Success or failure from what is proven in the shop's own sales, with
    the evidence. Codes, not sentences: the wording is falcon_words'."""
    m = p.m
    ev = []
    if p.service:
        return ("service", ev)
    if m["confidence"] == "none" and p.age < 28:
        return "new", [("age", p.age)]
    if m.get("waiting"):
        return "waiting", [("season_sold", m["season_sold"])] if m["season_sold"] else []
    if m["dead"]:
        return "failed", [("quiet", m["quiet_days"]), ("tied", m["value"])]
    if m["loss"]:
        return "failed", [("loss", p.profit), ("margin", m["margin"])]
    if m["confidence"] in ("none", "low"):
        return ("new" if p.age < 56 else "watch"), [("history", m["history_weeks"], m["sold_weeks"])]
    steady = m["sold_weeks"] / max(m["history_weeks"], 1)
    ev.append(("steady", m["sold_weeks"], m["history_weeks"]))
    if m["margin"] is not None:
        ev.append(("margin", m["margin"]))
    if m["trend"] in ("up", "down"):
        ev.append(("trend", m["trend"]))
    if m["slow"]:
        return "slow", [("cover", m["cover"]), *ev]
    if m["price_loss"]:
        return "watch", [("below_cost", p.price, p.cost), *ev]
    if m["margin"] is None:
        return "watch", [("no_cost", 0), *ev]
    if m["margin"] < WEAK_MARGIN:
        return "watch", ev
    if m["trend"] == "down":
        return "watch", ev
    return ("success" if steady >= 0.5 else "steady"), ev


# ── prices ────────────────────────────────────────────────────────────────
def price_change(p: Product, new_price: float) -> dict:
    """What a new price does to one unit, and how much must be sold for the
    same profit. No guess about how many customers it brings or loses."""
    old_unit, new_unit = p.price - p.cost, new_price - p.cost
    monthly = (p.m.get("weekly") or 0) / 7 * 30
    out = {"old_price": p.price, "new_price": half_up(new_price, 4), "cost": p.cost,
           "old_unit_profit": half_up(old_unit, 4), "new_unit_profit": half_up(new_unit, 4),
           "old_margin": old_unit / p.price if p.price > 0 else None,
           "new_margin": new_unit / new_price if new_price > 0 else None,
           "monthly_qty": monthly if p.m.get("weekly") else None}
    if monthly > 0:
        out["old_month_profit"] = half_up(old_unit * monthly, 2)
        out["same_qty_month_profit"] = half_up(new_unit * monthly, 2)
        if new_unit > 0 and old_unit > 0:
            out["break_even_qty"] = math.ceil(old_unit * monthly / new_unit - 1e-6)
            out["break_even_change"] = old_unit / new_unit - 1
    return out


def price_for_margin(cost: float, margin: float) -> Optional[float]:
    return half_up(cost / (1 - margin), 4) if cost > 0 and 0 <= margin < 1 else None


# ── the whole shop / a category ───────────────────────────────────────────
def money_state(p: Product) -> str:
    """Where the money of this product's stock is: moving, slow or dead;
    'new' while it is too early to say."""
    m = p.m
    if m.get("waiting"):
        return "waiting"
    if m["dead"]:
        return "dead"
    if m["slow"]:
        return "slow"
    if m["weekly"]:
        return "moving"
    return "new"


def shop(products: list[Product]) -> dict:
    goods = [p for p in products if not p.service]
    value = sum(p.m["value"] for p in goods)
    by_state = {"moving": 0.0, "slow": 0.0, "dead": 0.0, "waiting": 0.0, "new": 0.0}
    for p in goods:
        state = money_state(p)
        if state in ("slow", "dead") and "season_takes" in p.m:
            # Part of it has a season to wait for.
            by_state[state] += p.m["excess_value"]
            by_state["waiting"] += p.m["value"] - p.m["excess_value"]
        else:
            by_state[state] += p.m["value"]
    # ABC on the profit of the last 90 days (of all time when a shop has
    # been quiet), losses apart.
    key = (lambda p: p.profit90) if any(p.profit90 > 0 for p in products) else (lambda p: p.profit)
    earning = sorted((p for p in products if key(p) > 0), key=key, reverse=True)
    total, run = sum(key(p) for p in earning), 0.0
    for p in earning:
        p.m["abc"] = "A" if run < 0.8 * total else "B" if run < 0.95 * total else "C"
        p.m["profit_share"] = key(p) / total
        run += key(p)
    a_items = [p for p in earning if p.m["abc"] == "A"]
    sales90, profit90 = sum(p.sales90 for p in products), sum(p.profit90 for p in products)
    known = [p for p in goods if p.m["weekly"]]
    return {
        "products": len(products), "value": half_up(value, 2),
        "states": {k: half_up(v, 2) for k, v in by_state.items()},
        "sales": half_up(sum(p.sales for p in products), 2), "profit": half_up(sum(p.profit for p in products), 2),
        "sales90": half_up(sales90, 2), "profit90": half_up(profit90, 2),
        "margin90": profit90 / sales90 if sales90 > 0 else None,
        "a_count": len(a_items), "a_share": sum(key(p) for p in a_items) / total if total > 0 else None,
        "dead": sorted((p for p in goods if p.m["dead"]), key=lambda p: -p.m["value"]),
        "slow": sorted((p for p in goods if p.m["slow"]), key=lambda p: -p.m["excess_value"]),
        "out": sorted((p for p in goods if p.m["out"]), key=lambda p: (-p.m["lost_month"], -p.qty90)),
        "low": sorted((p for p in goods if p.m["low"]), key=lambda p: (-(p.profit90), p.m["cover"])),
        "losing": sorted((p for p in products if p.m["loss"] or p.m["price_loss"]), key=lambda p: p.profit),
        "weak": sorted((p for p in products if p.m["margin"] is not None and 0 <= p.m["margin"] < WEAK_MARGIN),
                       key=lambda p: -p.sales90),
        "expiring": sorted((p for p in goods if p.m["expiry_risk_value"] > 0 or p.m["expired_qty"] > 0),
                           key=lambda p: -p.m["expiry_risk_value"]),
        "top_profit": earning,
        "top_sellers": sorted((p for p in products if p.qty90 > 0 or p.qty > 0),
                              key=lambda p: (-p.qty90, -p.qty)),
        "rising": sorted((p for p in products if p.m["trend"] == "up"), key=lambda p: -p.profit90),
        "falling": sorted((p for p in products if p.m["trend"] == "down"), key=lambda p: -p.profit),
        "dated": len(known), "money_known": all(p.money_known for p in products),
    }


def shop_status(s: dict) -> str:
    """One word for the whole: proven loss, money standing still and best
    goods missing decide it, in this order."""
    if s["products"] == 0 or (s["sales"] <= 0 and s["value"] <= 0):
        return "watch"
    idle = (s["states"]["dead"] + s["states"]["slow"]) / s["value"] if s["value"] > 0 else 0.0
    best_out = [p for p in s["out"] if p.m.get("abc") == "A"]
    if s["profit90"] < 0 or idle >= 0.5 or (s["a_count"] and len(best_out) >= max(2, s["a_count"] * 0.3)):
        return "weak"
    if s["sales90"] <= 0:
        return "watch"
    margin = s["margin90"] or 0
    if idle >= 0.2 or best_out or s["losing"] or margin < WEAK_MARGIN or s["expiring"]:
        return "watch"
    return "excellent" if margin >= 0.2 and idle < 0.1 and not s["out"] else "good"


PRODUCT_STATUS = {"success": "excellent", "steady": "good", "new": "watch", "watch": "watch", "slow": "watch",
                  "waiting": "good", "failed": "weak", "service": "good"}


def product_status(p: Product) -> str:
    base = PRODUCT_STATUS[p.m["verdict"]]
    if p.m["out"] or p.m["low"] or p.m["expiry_risk_value"] > 0:
        return "watch" if base in ("excellent", "good") else base
    return base


def actions(products: list[Product], s: dict, limit: int = 8) -> list[dict]:
    """The decisions, worth most money first. `impact` is money the figures
    prove: profit missed in a month, or capital that stands still."""
    out = []
    for p in s["out"]:
        o = p.m["order"]
        if o and o["qty"] > 0:
            out.append({"kind": "reorder_out", "p": p, "impact": p.m["lost_month"], **o})
    for p in s["low"]:
        o, up, weekly = p.m["order"], p.m["unit_profit"], p.m["weekly"] or 0
        out.append({"kind": "reorder_low", "p": p, "impact": half_up(max(up or 0, 0) * weekly / 7 * 30, 2), **o})
    for p in s["losing"]:
        out.append({"kind": "price_loss" if p.m["price_loss"] else "sold_loss", "p": p,
                    "impact": half_up(abs(min(p.profit90, 0)) or abs(min(p.profit, 0)), 2)})
    for p in s["expiring"]:
        out.append({"kind": "expired" if p.m["expired_qty"] > 0 and p.m["expiry_risk_qty"] <= 0 else "expiring",
                    "p": p, "impact": p.m["expiry_risk_value"]})
    for p in s["dead"]:
        if p.m["expiry_risk_value"] <= 0 and p.m["value"] > 0:
            out.append({"kind": "dead", "p": p, "impact": p.m["excess_value"]})
    for p in s["slow"]:
        if p.m["expiry_risk_value"] <= 0 and p.m["excess_value"] > 0:
            out.append({"kind": "slow", "p": p, "impact": p.m["excess_value"]})
    out.sort(key=lambda a: -a["impact"])
    seen, kept = set(), []
    for a in out:
        if id(a["p"]) in seen:
            continue
        seen.add(id(a["p"]))
        kept.append(a)
    return kept[:limit]


def order_plan(products: Iterable[Product], *, lead: int = LEAD_DAYS, cover: int = COVER_DAYS,
               budget: Optional[float] = None) -> dict:
    """Everything worth buying now for the asked period; with a budget, the
    profit each unit of money brings back first decides who gets it."""
    lines = []
    for p in products:
        if p.service or p.m["dead"] or p.m["slow"] or p.m["price_loss"] or p.m.get("waiting"):
            continue
        left = p.m.get("season_left")
        if left is not None and left <= lead:
            continue
        o = order_quantity(p, lead=lead, cover=cover if left is None else min(cover, left - lead))
        if o and o["qty"] > 0:
            lines.append({"p": p, **o})
    lines.sort(key=lambda x: (-(x["p"].m["unit_profit"] or 0) / x["p"].cost if x["p"].cost > 0 else 0,
                              x["p"].m["cover"] or 0))
    left_out = []
    if budget is not None:
        # First what customers will ask for in the period and he does not
        # have; the cushion against surprises only with what money is left.
        got, left = [0.0] * len(lines), budget
        for cushion in (False, True):
            for i, x in enumerate(lines):
                if not x["cost"]:
                    continue
                unit, p = x["cost"] / x["qty"], x["p"]
                sure = min(x["qty"], max(0.0, x["need"] - max(p.stock, 0.0)))
                sure = min(x["qty"], math.ceil(sure - 1e-6)) if whole(p) else sure
                want = x["qty"] - got[i] if cushion else sure
                afford = left / unit + 1e-9
                q = min(want, math.floor(afford) if whole(p) else math.floor(afford * 100) / 100)
                if q > 0:
                    got[i] += q
                    left -= q * unit
        kept = []
        for q, x in zip(got, lines):
            unit = x["cost"] / x["qty"] if x["cost"] else 0
            if q > 0:
                kept.append({**x, "qty": q, "cost": half_up(q * unit, 2)})
            if q < x["qty"] - 1e-9:
                left_out.append({**x, "qty": x["qty"] - q, "cost": half_up((x["qty"] - q) * unit, 2)})
        lines = kept
    else:
        lines.sort(key=lambda x: -x["p"].profit90)
    return {"lines": lines, "left_out": left_out, "lead": lead, "cover": cover, "budget": budget,
            "total": half_up(sum(x["cost"] or 0 for x in lines), 2),
            "no_cost": [x["p"] for x in lines if x["cost"] is None]}


# ── seasons in the shop's own past ────────────────────────────────────────
def season_history(p: Product, today: date, past_start: date, past_end: date, days: int) -> Optional[dict]:
    """How the same season sold last time against the ordinary weeks around
    it. None when the shop has no record of it."""
    a, b = (today - past_end).days // 7, (today - past_start).days // 7
    if a < 0 or p.age // 7 < b + 2 and not any(w > b for w in p.weeks):
        return None
    inside = [p.weeks.get(w, 0.0) for w in range(a, b + 1)]
    around = [p.weeks.get(w, 0.0) for w in (*range(max(0, a - 8), a), *range(b + 1, b + 9))
              if w <= max(p.age // 7, max(p.weeks, default=0))]
    if len(around) < 6 or not inside:
        return None
    season, normal = _mean(inside), _mean(around)
    if sum(inside) + sum(around) < 10:
        return None
    lift = season / normal if normal > 0 else None
    qty = season * days / 7
    return {"weekly": season, "normal": normal, "lift": lift, "qty": half_up(qty, 0 if whole(p) else 2),
            "proven": lift is None or lift >= 1.25 or lift <= 0.8}


def sold_in(p: Product, today: date, start: date, end: date) -> Optional[float]:
    """What it sold between two past dates; None when it was not there to be
    sold (younger than that, or first bought after it)."""
    a, b = (today - end).days, (today - start).days
    if a < 0 or p.age < b - 14 or (p.buys and p.first is None and max(p.buys) < a):
        return None
    return sum(v for w, v in p.weeks.items() if a <= w * 7 + 3 <= b)


# ── finding a product the merchant names in his own words ─────────────────
_FOLD = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي", "ـ": "",
                       "گ": "ك", "پ": "ب", "چ": "ج", "ڤ": "ف", **{chr(c): "" for c in range(0x64B, 0x653)},
                       **{ch: str(i) for i, ch in enumerate("٠١٢٣٤٥٦٧٨٩")}})


def fold(text: str) -> str:
    out = str(text or "").lower().translate(_FOLD)
    return " ".join("".join(c if c.isalnum() else " " for c in out).split())


def _stem(word: str) -> str:
    for pre in ("وال", "بال", "لل", "ال"):
        if word.startswith(pre) and len(word) - len(pre) >= 3:
            return word[len(pre):]
    return word


def _near(a: str, b: str) -> float:
    if a == b:
        return 1.0
    if len(a) >= 3 and len(b) >= 3 and (a.startswith(b) or b.startswith(a)):
        return 0.8
    if min(len(a), len(b)) < 4 or a[0].isdigit() or b[0].isdigit():
        return 0.0
    from difflib import SequenceMatcher
    r = SequenceMatcher(None, a, b).ratio()
    return r if r >= 0.8 else 0.0


def find(products: list[Product], text: str, aliases: Optional[dict] = None, limit: int = 5) -> list[Product]:
    """Products called [text], best first. `aliases` = other names of each
    product id (its common, English or dialect names)."""
    words = [_stem(w) for w in fold(text).split()]
    if not words:
        return []
    scored = []
    for p in products:
        best = 0.0
        for i, name in enumerate([p.name, *((aliases or {}).get(p.id) or [])]):
            own = [_stem(w) for w in fold(name).split()]
            if not own:
                continue
            hit = [max((_near(w, o) for o in own), default=0.0) for w in words]
            score = _mean(hit) + 0.15 * len(words) / max(len(own), len(words))
            if min(hit) == 0:
                score *= 0.6
            best = max(best, score - (0.05 if i else 0))
        if best >= 0.62:
            scored.append((best, p))
    scored.sort(key=lambda x: (-x[0], -x[1].profit90))
    if not scored:
        return []
    top = scored[0][0]
    return [p for sc, p in scored if sc >= top - 0.12][:limit]
