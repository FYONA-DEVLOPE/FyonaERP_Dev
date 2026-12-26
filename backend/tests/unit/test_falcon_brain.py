"""The Falcon's report and chat: seasons, words, and no unproven number."""
import asyncio
import json
from datetime import date, timedelta
from types import SimpleNamespace

import pytest

from app.domain.services import falcon_brain as brain
from app.domain.services import falcon_identity as who
from app.domain.services import falcon_seasons as seasons

T = date.today()


def row(name, weekly=7, weeks=60, stock=30, price=10, cost=6, **k):
    w = {str(i): weekly for i in range(weeks)} if weekly else {}
    n, n90 = weekly * weeks, weekly * min(weeks, 13)
    return {"id": name, "name": name, "unit": "حبة", "stock": stock, "min": 0, "price": price, "cost": cost, "sales": n * price,
            "qty": n, "cogs": n * cost, "profit": n * (price - cost), "s90": n90 * price, "q90": n90, "p90": n90 * (price - cost),
            "age": weeks * 7, "first": weeks * 7 - 1 if weekly else None, "last": 0 if weekly else None, "w": w, **k}


ROWS = [row("أرز بسمتي", stock=5), row("سكر", weekly=0, weeks=40, stock=90), row("شاي", stock=0, weekly=14),
        row("زيت", price=5, cost=6)]


def shop(rows=None, scope="inventory", ref=None, lang="ar", **k):
    return brain.Shop({"today": T.isoformat(), "items": rows or ROWS}, scope, ref, "SAR", lang, "YE", **k)


@pytest.fixture(autouse=True)
def _no_network(monkeypatch):
    async def ask(names, timeout, think=False):
        return {}
    async def market(*a, **k):
        return None
    monkeypatch.setattr(who, "_ask", ask)
    monkeypatch.setattr(who, "market", market)
    who._CACHE.clear()


def test_report_of_the_whole_stock_is_ready_without_the_model():
    r = asyncio.run(brain.report(shop(), "المخزون"))
    kinds = [c["kind"] for c in r["cards"]]
    assert kinds[0] == "decisions" and "chart" in kinds and kinds[-1] == "basis"
    items = {i["title"]: i for i in r["cards"][0]["items"]}
    assert items["شاي"]["kind"] == "reorder_out" and items["سكر"]["kind"] == "dead" and items["زيت"]["kind"] == "price_loss"
    assert "540 " in items["سكر"]["chip"]
    assert r["attention"] and r["recommendations"] and r["suggested_questions"]
    text = json.dumps(r, ensure_ascii=False)
    assert "None" not in text and "nan" not in text


def test_report_of_one_product_and_in_english():
    r = asyncio.run(brain.report(shop(scope="product", ref="أرز بسمتي"), ""))
    assert "منتج ناجح عندك" in r["status_line"] and r["suggested_order_qty"] == 32
    en = asyncio.run(brain.report(shop(scope="product", ref="أرز بسمتي", lang="en"), ""))
    text = json.dumps({**en, "x": ""}, ensure_ascii=False).replace("أرز بسمتي", "").replace("حبة", "")
    assert not any("\u0600" <= c <= "\u06ff" for c in text)


def test_empty_shop():
    r = asyncio.run(brain.report(shop(rows=[row("جديد", weekly=0, weeks=0, stock=0)]), ""))
    assert r["cards"] == [] and "لا توجد بيانات كافية" in r["status_line"]


def test_every_number_must_come_from_the_calculations():
    ev = '{"stock": "1,240 حبة", "p": "12.4%"}'
    assert brain.unproven("عندك 1,240 حبة وربحك 12%", ev) == []
    assert brain.unproven("ربحك المتوقع 35% وتحتاج ١٥٠ حبة", ev) == ["35", "150"]


def _model(replies):
    """A model that answers with the given messages, one a step."""
    seen = []

    class C:
        def with_options(self, **k):
            return self

        @property
        def chat(self):
            async def create(**k):
                seen.append(k)
                r = replies.pop(0)
                calls = [SimpleNamespace(id="1", function=SimpleNamespace(name=r[0], arguments=json.dumps(r[1])))] if isinstance(r, tuple) else None
                return SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content="" if calls else r, tool_calls=calls))])
            return SimpleNamespace(completions=SimpleNamespace(create=create))
    return C(), seen


def ask(monkeypatch, replies, q, **k):
    from app.core.config import settings
    from app.domain.services import sara_model
    c, seen = _model(replies)
    monkeypatch.setattr(sara_model, "client", lambda: c)
    monkeypatch.setattr(settings, "SARA_API_KEY", "x")
    return asyncio.run(brain.chat(shop(**k), q, [])), seen


def test_chat_draws_the_result_and_keeps_proven_numbers(monkeypatch):
    out, _ = ask(monkeypatch, [("order_plan", {"name": "ارز"}), "اطلب 32 حبة، تكلفتها 192 ريال."], "كم اطلب من الرز؟")
    assert out["answer"].startswith("اطلب 32") and ":::bars" in out["answer"]


def test_chat_invented_number_is_sent_back_then_dropped(monkeypatch):
    out, seen = ask(monkeypatch, [("product", {"name": "سكر"}), "هامش السوق 45%.", "لا تشترِ منه. هامش السوق 45%."], "وش وضع السكر؟")
    assert "45" in seen[-1]["messages"][-1]["content"]
    assert "45" not in out["answer"]


def test_chat_without_the_model_still_answers(monkeypatch):
    from app.core.config import settings
    monkeypatch.setattr(settings, "SARA_API_KEY", None)
    monkeypatch.setattr(settings, "DEEPSEEK_API_KEY", None)
    out = asyncio.run(brain.chat(shop(), "وضع المخزون؟", []))
    assert "ربحك في آخر 90 يومًا" in out["answer"]


@pytest.mark.parametrize("tool,args", [("overview", {}), ("product", {"name": "سكر"}), ("order_plan", {"budget": 50, "cover_days": 60}),
                                       ("price_change", {"name": "شاي", "change_percent": -10}), ("season", {}), ("season", {"key": "ramadan"}),
                                       ("product_season", {"name": "سكر"}), ("market", {"name": "سكر"}), ("compare", {"names": ["سكر", "شاي"]}),
                                       ("branches", {}), *[("list_products", {"which": w}) for w in brain.LISTS],
                                       ("product", {"name": "ثلاجة"}), ("nope", {}), ("price_change", {"name": "شاي"})])
def test_every_tool_runs(tool, args):
    for lang in ("ar", "en"):
        t = brain.Tools(shop(lang=lang))
        out = asyncio.run(t.run(tool, args))
        assert isinstance(json.dumps(out, ensure_ascii=False), str)
        assert "None" not in " ".join(t.draw + t.fallback)


def test_branches_are_compared():
    rows = [{**r, "branch_name": b} for b in ("صنعاء", "عدن") for r in ROWS]
    t = brain.Tools(shop(rows=rows))
    out = asyncio.run(t.run("branches", {}))
    assert [b["branch"] for b in out["branches"]] == ["صنعاء", "عدن"] and len(t.shop.products) == 4


def test_seasons():
    day = date(2026, 12, 26)
    cal = {s.key: s for s in seasons.calendar(day, "YE")}
    assert cal["ramadan"].start == date(2027, 1, 25) and cal["ramadan"].end == date(2027, 3, 8) and cal["ramadan"].day == date(2027, 2, 8)
    assert cal["ramadan"].previous[0] == date(2026, 2, 4)
    assert cal["winter"].start < day and "christmas" not in cal
    assert "ramadan" not in {s.key for s in seasons.calendar(day, "US")}
    south = {s.key: s for s in seasons.calendar(day, "AU")}
    assert south["summer"].start < day < south["summer"].end
    assert "winter" not in {s.key for s in seasons.calendar(day, "ID", 365)}
    assert seasons.next_of("eid_adha", day, "SA").start.year == 2027


@pytest.mark.parametrize("year,ramadan,fitr,adha", [(1448, date(2027, 2, 8), date(2027, 3, 10), date(2027, 5, 16))])
def test_moon_dates_continue_the_known_years(year, ramadan, fitr, adha):
    r, f, a, _ = seasons.moon_dates(year)
    assert abs((r - ramadan).days) <= 1 and abs((f - fitr).days) <= 1 and abs((a - adha).days) <= 1


def test_model_lines_are_read_strictly():
    out = who._parse_lines("1|أرز|rice|grocery|ramadan_food, nonsense|العائلات|رز؛ عيش|high\n2||||||| unknown\n9|x|x|grocery||||high\nhello", ["عيش", "صنف 1"])
    assert out["عيش"]["tags"] == ["ramadan_food"] and out["عيش"]["names"] == ["رز", "عيش"]
    assert out["صنف 1"]["known"] is False and len(out) == 2


def seasonal(name, stock, past, **k):
    """Sold [past] a week last summer only."""
    r = row(name, weekly=0, weeks=100, stock=stock, price=1800, cost=1500, **k)
    w = {str(i): past for i in range(100) if 122 <= i * 7 <= 235}
    n = sum(w.values())
    r.update(w=w, qty=n, sales=n * 1800, cogs=n * 1500, profit=n * 300, first=690, last=min(int(i) for i in w) * 7)
    return r


def december(rows, scope="inventory", ref=None, monkeypatch=None):
    monkeypatch.setattr(brain, "date", type("D", (date,), {"today": classmethod(lambda c: date(2026, 12, 26))}))
    return brain.Shop({"today": "2026-12-26", "items": rows}, scope, ref, "SAR", "ar", "YE")


def test_goods_out_of_season_wait_and_are_not_cleared(monkeypatch):
    s = december([seasonal("مكيف سبليت", 14, 3), row("سكر", weekly=0, weeks=40, stock=90)], monkeypatch=monkeypatch)
    r = asyncio.run(brain.report(s, ""))
    ac, sugar = s.products
    assert ac.m["verdict"] == "waiting" and ac.m["order"] is None and ac.m["excess_qty"] == 0
    assert sugar.m["dead"]
    assert [i["title"] for i in r["cards"][0]["items"]] == ["سكر"]
    assert "تنتظر موسمها" in json.dumps(r, ensure_ascii=False)


def test_more_than_its_season_takes_clears_only_the_rest(monkeypatch):
    s = december([seasonal("مكيف سبليت", 200, 3)], monkeypatch=monkeypatch)
    r = asyncio.run(brain.report(s, ""))
    ac = s.products[0]
    assert ac.m["season_takes"] + ac.m["excess_qty"] == 200 and 30 < ac.m["season_takes"] < 60
    text = r["cards"][0]["items"][0]["text"]
    assert "أبقِها" in text and str(int(ac.m["excess_qty"])) in text
    assert abs(sum(s.s["states"].values()) - s.s["value"]) < 0.01


def test_a_seasonal_thing_that_failed_in_its_season_is_not_excused(monkeypatch):
    dead = row("مكيف سبليت", weekly=0, weeks=100, stock=14)
    dead.update(w={"90": 12}, qty=12, sales=120, cogs=72, profit=48, first=630, last=630)
    s = december([dead], monkeypatch=monkeypatch)
    asyncio.run(brain.report(s, ""))
    assert s.products[0].m["dead"] and s.products[0].m["verdict"] == "failed"


def test_near_the_end_of_the_season_the_order_shrinks():
    p = brain.eng.measure(brain.eng.read_rows([row("بطانية", stock=2)])[0], T)
    full = p.m["order"]["qty"]
    brain.eng.end_of_season(p, 20)
    assert 0 < p.m["order"]["qty"] < full
    assert brain.eng.order_plan([p], cover=60)["lines"][0]["qty"] < full
    brain.eng.end_of_season(p, 5)
    assert p.m["order"] is None and not p.m["low"] and not brain.eng.order_plan([p])["lines"]


def test_a_product_with_stock_is_never_called_finished(monkeypatch):
    s = shop()
    assert brain.false_gone("الأولوية: شاي وأرز بسمتي مخلصين من المخزون.", s.products) == ["أرز بسمتي"]
    assert brain.false_gone("شاي خلص، وأرز بسمتي باقي منه 5 حبات.", s.products) == []
    assert brain.false_gone("أرز بسمتي قرب يخلص، يكفي 5 أيام", s.products) == []
    assert brain.false_gone("أرز بسمتي is out of stock", s.products) == ["أرز بسمتي"]
    out, seen = ask(monkeypatch, [("product", {"name": "ارز"}), "أرز بسمتي خلص من المخزون.", "أرز بسمتي قرب يخلص، اطلب 32 حبة."], "وش وضع الرز؟")
    assert "لم تخلص" in seen[-1]["messages"][-1]["content"] and "قرب يخلص" in out["answer"]


def test_only_the_drawing_of_the_answer_is_shown():
    a, b = ":::bars الأكثر بيعًا\n| شاي الكبوس | 34 حبة |\n| سكر | 12 حبة |\n:::", ":::cards الأرقام\n| المخزون | 70 حبة |\n:::"
    assert brain._fitting("الكاتشب صلصة طماطم وليس عندك.", [a, b]) == []
    assert brain._fitting("شاي الكبوس أكثر ما تبيع.", [a, b]) == [a]
    assert brain._fitting("شاي الكبوس أكثر ما تبيع.", [a, a.replace("الأكثر", "كمية")]) and len(brain._fitting("شاي الكبوس", [a, a.replace("الأكثر", "كمية")])) == 1


def test_the_report_says_the_rates_it_used():
    from app.domain.services import falcon_words as words
    say = words.Say("ar", "SAR", date(2026, 12, 26))
    card = say.rates({"USD": 3.75, "YER_OLD": 1 / 140, "EUR": 4.3957, "SAR": 1})
    assert "| 3.75 ريال سعودي |" in card and "| 1 ريال سعودي | 140 ريال يمني قديم |" in card
    assert card.count("\n|") == 3
    assert words.Say("ar", "KWD", date(2026, 12, 26)).money(0.000575).startswith("0.000575 ")


def test_price_less_cost_is_the_profit_he_reads():
    from datetime import date
    from app.domain.services import falcon_words as words
    import re
    for code, k in (("YER_NEW", 124.13), ("KWD", .08192), ("USD", .2666666667), ("JPY", 41.65), ("SAR", 1)):
        say = words.Say("ar", code, date(2026, 12, 26))
        n = [float(re.match(r"[\d,.]+", say.money(v * k))[0].replace(",", "")) for v in (12, 9, 3)]
        assert abs(n[0] - n[1] - n[2]) <= .0101 if code != "KWD" else abs(n[0] - n[1] - n[2]) <= .00101, (code, n)
    assert words.Say("ar", "KWD", date(2026, 12, 26)).money(.98304).startswith("0.983 ")


@pytest.mark.asyncio
async def test_a_quantity_he_names_is_worked_out():
    from app.domain.services import falcon_brain as brain
    item = {"id": "r", "name": "أرز بسمتي", "unit": "كيس", "stock": 8, "price": 42, "cost": 35, "qty": 140, "q90": 140, "sales": 5880,
            "cogs": 4900, "profit": 980, "s90": 5880, "p90": 980, "age": 90, "first": 89, "last": 1, "w": {str(i): 11 for i in range(13)}}
    tools = brain.Tools(brain.Shop({"items": [item]}, "inventory", None, "SAR", "ar"))
    out = await tools.run("for_quantity", {"name": "أرز", "quantity": 40})
    assert out["buying_it_costs"].startswith("1,400 ") and out["selling_it_brings"].startswith("1,680 ")
    assert out["profit_when_all_sold"].startswith("280 ") and out["with_the_stock_lasts"]


def _in_branches():
    def row(branch, stock, week):
        n = week * 20
        return {"id": branch, "name": "تمر سكري", "unit": "علبة", "branch_name": branch, "stock": stock, "price": 25, "cost": 15, "qty": n,
                "q90": week * 13, "sales": n * 25, "cogs": n * 15, "profit": n * 10, "s90": week * 325, "p90": week * 130, "age": 140,
                "first": 139, "last": 1, "w": {str(i): week for i in range(20)}}
    return [row("صنعاء", 60, 6), row("عدن", 0, 3)]


@pytest.mark.asyncio
async def test_each_branch_has_its_own_figures_and_transfers_are_real():
    from app.domain.services import falcon_brain as brain
    tools = brain.Tools(brain.Shop({"items": _in_branches()}, "inventory", None, "SAR", "ar"))
    each = {r["branch"]: r for r in (await tools.run("product", {"name": "تمر"}))["in_each_branch"]}
    assert each["صنعاء"]["stock"].startswith("60") and each["عدن"]["stock"].startswith("0")
    alone = await tools.run("product", {"name": "تمر", "branch": "فرع صنعاء"})
    assert alone["stock_value"].startswith("900 ") and "in_each_branch" not in alone
    move = (await tools.run("transfers", {}))["transfers"]
    assert [(m["from"], m["to"]) for m in move] == [("صنعاء", "عدن")]
    assert 0 < int(move[0]["quantity"].split()[0]) <= 60 - 6 / 7 * 37      # the giver keeps its own month
    both_out = [dict(r, stock=0) for r in _in_branches()]
    none = brain.Tools(brain.Shop({"items": both_out}, "inventory", None, "SAR", "ar"))
    assert (await none.run("transfers", {}))["transfers"] == []


@pytest.mark.asyncio
async def test_a_hidden_cost_is_never_told_as_zero():
    from app.domain.services import falcon_brain as brain
    rows = [{k: v for k, v in r.items() if k not in ("cost", "cogs", "profit", "p90", "branch_name")} for r in _in_branches()[:1]]
    shop = brain.Shop({"items": rows}, "inventory", None, "SAR", "ar")
    assert shop.no_costs
    out = await brain.Tools(shop).run("overview", {})
    assert "sales_90_days" in out and not any(k.startswith("profit") or k == "stock_value" for k in out)
    report = await brain.report(shop, "")
    assert "غير ظاهرين" in report["status_line"]
