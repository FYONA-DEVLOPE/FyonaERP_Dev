"""The Falcon's exact engine: every rule checked against figures worked out
by hand (owner 26-12-2026)."""
import math
from datetime import date, timedelta

import pytest

from app.domain.services import falcon_engine as eng

T = date(2026, 12, 26)


def P(**k):
    base = dict(id=k.get("name", "x"), name="x", unit="حبة", stock=10, price=10, cost=6, age=364)
    weeks = k.pop("weeks", {})
    if isinstance(weeks, list):           # oldest first, ending this week
        weeks = {len(weeks) - 1 - i: v for i, v in enumerate(weeks) if v}
    p = eng.Product(**{**base, **k, "weeks": weeks})
    sold = sum(weeks.values())
    if sold and "qty" not in k:
        p.qty, p.sales, p.cogs = sold, sold * p.price, sold * p.cost
        p.profit = p.sales - p.cogs
        q90 = sum(v for w, v in weeks.items() if w < 13)
        p.qty90, p.sales90, p.profit90 = q90, q90 * p.price, q90 * (p.price - p.cost)
        p.last = p.last if p.last is not None else min(weeks) * 7
        p.first = max(weeks) * 7
    return eng.measure(p, T)


def test_steady_product_is_measured_exactly():
    p = P(weeks=[7] * 52, stock=30)
    assert p.m["weekly"] == 7 and p.m["sigma"] == 0
    assert p.m["cover"] == 30 and p.m["runs_out"] == (T + timedelta(days=30)).isoformat()
    # 7 a week for 37 days, no variation, 30 in hand
    assert p.m["order"]["qty"] == 7 and p.m["order"]["cost"] == 42
    assert p.m["margin"] == pytest.approx(0.4) and p.m["verdict"] == "success"


def test_order_adds_a_cushion_for_months_that_swing():
    assert P(weeks=[4, 10] * 26, stock=0).m["sigma"] == 0      # weeks make up for each other
    y = ([4] * 4 + [10] * 4) * 6 + [4] * 4
    p = P(weeks=y, stock=0)
    sums = [sum(y[i:i + 4]) for i in range(len(y) - 3)]
    mean = sum(sums) / len(sums)
    sigma = math.sqrt(sum((v - mean) ** 2 for v in sums) / (len(sums) - 1))
    span = 37 / 7
    want = p.m["weekly"] * span + min(1.645 * sigma * math.sqrt(span / 4), 1.5 * p.m["weekly"] * span)
    assert p.m["order"]["qty"] == math.ceil(want - 1e-6)
    longer = eng.order_quantity(p, lead=21, cover=60)
    assert longer["qty"] > p.m["order"]["qty"]


def test_empty_weeks_while_out_of_stock_are_not_lost_demand():
    p = P(weeks=[8] * 40 + [0] * 6, stock=0)
    assert p.m["weekly"] == 8 and p.m["out"]
    assert p.m["lost_month"] == pytest.approx(8 / 7 * 30 * 4, abs=0.01)


def test_the_same_silence_with_goods_on_the_shelf_is_dead_stock():
    p = P(weeks=[8] * 30 + [0] * 14, stock=25)
    assert p.m["dead"] and p.m["weekly"] == 0 and p.m["order"] is None
    assert p.m["excess_value"] == 150 and p.m["verdict"] == "failed"
    assert eng.actions([p], eng.shop([p]))[0]["kind"] == "dead"


def test_a_new_product_is_not_judged():
    p = P(weeks=[2], age=5, stock=20)
    assert p.m["verdict"] == "new" and not p.m["dead"] and not p.m["slow"]
    q = P(weeks={}, age=10, stock=20, sales=0)
    assert q.m["verdict"] == "new" and q.m["order"] is None and q.m["weekly"] is None


def test_too_much_stock():
    p = P(weeks=[7] * 52, stock=400)
    assert p.m["slow"] and p.m["cover"] == 400
    assert p.m["excess_qty"] == 400 - 90 and p.m["order"] is None


def test_trend_only_when_proven():
    assert eng.trend(list(range(1, 27))) == "up"
    assert eng.trend(list(range(26, 0, -1))) == "down"
    assert eng.trend([5, 6] * 13) == "flat"
    assert eng.trend([1, 2, 3]) is None


def test_expiry_first_expiring_first():
    lots = [(10, T + timedelta(days=7)), (30, T + timedelta(days=21)), (5, T - timedelta(days=1))]
    p = P(weeks=[7] * 52, stock=45, lots=lots)
    # one a day: 7 of the first lot in 7 days, 14 of the second in the next 14
    assert p.m["expired_qty"] == 5 and p.m["expiry_risk_qty"] == 3 + 16
    assert p.m["expiry_risk_value"] == 24 * 6


def test_order_never_outlives_the_shelf():
    p = P(weeks=[70] * 52, stock=20, lots=[(20, T + timedelta(days=10))])
    assert p.m["order"]["capped"] and p.m["order"]["qty"] == 100 - 20


def test_losses():
    p = P(weeks=[3] * 30, price=5, cost=6)
    assert p.m["loss"] and p.m["price_loss"] and p.m["verdict"] == "failed"
    assert not eng.order_plan([p])["lines"]


def test_price_change_and_break_even():
    p = P(weeks=[7] * 52)
    c = eng.price_change(p, 9)
    assert c["old_unit_profit"] == 4 and c["new_unit_profit"] == 3
    assert c["break_even_qty"] == 40 and c["break_even_change"] == pytest.approx(1 / 3)
    assert eng.price_for_margin(6, 0.25) == 8


def test_abc_and_money_states():
    a, b, c = P(name="a", weeks=[20] * 40), P(name="b", weeks=[4] * 40), P(name="c", weeks=[1] * 40)
    d = P(name="d", weeks=[1] * 20 + [0] * 20, stock=100)
    s = eng.shop([a, b, c, d])
    assert a.m["abc"] == "A" and c.m["abc"] == "C"
    assert s["states"]["dead"] == 600 and s["value"] == sum(s["states"].values())


def test_budget_goes_to_the_best_return_first():
    rich = P(name="rich", weeks=[7] * 52, stock=0, price=10, cost=2)
    poor = P(name="poor", weeks=[7] * 52, stock=0, price=10, cost=9)
    plan = eng.order_plan([poor, rich], budget=100)
    assert [x["p"].name for x in plan["lines"]] == ["rich", "poor"]
    assert plan["lines"][0]["qty"] == 37 and plan["total"] <= 100
    assert plan["lines"][1]["qty"] == math.floor((100 - 74) / 9)


def test_branches_of_one_name_become_one_product():
    a = eng.Product(id="1", name="سكر  ناعم", stock=10, cost=4, price=6, qty=5, weeks={0: 5}, age=100, last=0)
    b = eng.Product(id="2", name="سكر ناعم", stock=30, cost=8, price=6, qty=7, weeks={0: 3, 2: 4}, age=50, last=0)
    [m] = eng.merge_branches([a, b])
    assert m.stock == 40 and m.cost == 7 and m.weeks == {0: 8, 2: 4} and m.age == 100 and m.qty == 12


def test_rows_are_reshaped_never_trusted():
    rows = eng.read_rows([{"name": "a", "stock": "inf", "w": {"x": 1, "3": "4", "999": 5, "2": -3}, "lots": [["5", "bad"], 7]},
                          {"no": 1}, "x", None])
    assert len(rows) == 1 and rows[0].stock == 0 and rows[0].weeks == {3: 4.0} and rows[0].lots == []
    assert eng.read_rows("boom") == []


def test_season_against_the_ordinary_weeks():
    weeks = [5] * 100
    for w in range(40, 44):
        weeks[99 - w] = 20
    p = P(weeks=weeks, age=800)
    h = eng.season_history(p, T, T - timedelta(days=43 * 7), T - timedelta(days=40 * 7), 28)
    assert h["lift"] == 4 and h["qty"] == 80 and h["proven"]
    young = P(weeks=[5] * 20, age=140)
    assert eng.season_history(young, T, T - timedelta(days=43 * 7), T - timedelta(days=40 * 7), 28) is None


@pytest.mark.parametrize("said,want", [
    ("الارز البسمتي", "أرز بسمتي 5 كجم"), ("شاحن ايفون", "شاحن آيفون 20W"), ("indomie", "Indomie Chicken 75g"),
    ("زيت دوّار الشمس", "زيت دوار الشمس 1.5 لتر"), ("سكر", "سكر 2 كجم")])
def test_find_by_the_merchants_words(said, want):
    goods = [P(name=n) for n in ("أرز بسمتي 5 كجم", "شاحن آيفون 20W", "Indomie Chicken 75g", "زيت دوار الشمس 1.5 لتر", "سكر 2 كجم", "حليب")]
    assert eng.find(goods, said)[0].name == want


def test_find_other_names_and_nothing():
    goods = [P(name="مكيف جري 18"), P(name="بطاطس")]
    assert eng.find(goods, "split air con", {"مكيف جري 18": ["split air conditioner"]})[0].name == "مكيف جري 18"
    assert eng.find(goods, "ثلاجة") == []
