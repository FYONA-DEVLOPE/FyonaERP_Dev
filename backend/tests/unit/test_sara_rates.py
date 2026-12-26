"""Today's rate in one answer: exact, drawn, no source named (owner 26-12)."""
import asyncio
import time
from fractions import Fraction

import pytest

from app.domain.services import sara_rates as r
from app.domain.services.currency_service import CurrencyService
from app.domain.services.sara_presentation import currency_catalog, currency_name

GLOBAL = {"USD": 1.0, "SAR": 3.75, "EUR": 0.8531, "AED": 3.6725, "EGP": 47.61, "KWD": 0.30711, "JPY": 156.42,
          "SYP": 111.3, "SYP_NEW": 111.3, "SYP_OLD": 11130.0, "PSS": 3.21, "IRR": 1064000.0}
YEMEN = {"sanaa": {"USD": {"average": 534.0}, "SAR": {"average": 140.0}},
         "aden": {"USD": {"average": 1554.0}, "SAR": {"average": 410.0}}}


@pytest.fixture(autouse=True)
def store(monkeypatch):
    service = CurrencyService.get_instance()

    async def rates(force_refresh=False):
        return {"global": GLOBAL, "yemen": YEMEN, "meta": {"fetched_at": None, "global_source": "exchangerate-api"}}
    monkeypatch.setattr(service, "get_all_rates", rates)
    monkeypatch.setattr(service, "_last_refresh_attempt", time.monotonic(), raising=False)


def run(x):
    return asyncio.new_event_loop().run_until_complete(x)


def test_every_pair_is_its_two_rates_divided():
    codes = [c for c in GLOBAL if c != "SYP"]
    for a in codes:
        for b in codes:
            if a == b:
                continue
            (_, _, _, value), = run(r.pairs(a, [b]))
            want = float(Fraction(str(GLOBAL[b])) / Fraction(str(GLOBAL[a])))
            assert value == pytest.approx(want, rel=1e-9), (a, b)
            shown = float(r.rows([(a, b, 1, value)], "ar")[0][1].split()[0].replace(",", ""))
            assert shown == pytest.approx(want, rel=5e-5), (a, b, shown)


def test_two_rials_and_two_pounds_are_both_told():
    got = run(r.pairs("USD", ["YER"]))
    assert [(t, v) for _, t, _, v in got] == [("YER_OLD", 534.0), ("YER_NEW", 1554.0)]
    assert [v for *_, v in run(r.pairs("SAR", ["YER_OLD"]))] == [140.0]
    assert [t for _, t, _, _ in run(r.pairs("USD", ["SYP"]))] == ["SYP_NEW", "SYP_OLD"]
    assert [t for _, t, _, _ in run(r.pairs("USD", ["ILS"]))] == ["PSS"]


def test_the_answer_is_a_drawn_list_without_a_source():
    for lang in ("ar", "en"):
        text = r.reply(run(r.pairs("USD", ["SAR", "YER"], 100)), lang)
        assert ":::cards" in text and text.rstrip().endswith(":::")
        assert "375 " + currency_name("SAR", lang) in text and "53,400" in text and "155,400" in text
        assert not any(w in text.lower() for w in ("api", "2dec", "http", "source", "مصدر", "موقع"))
        assert str(__import__("datetime").datetime.now().year) in text


def test_figures():
    assert [r.figure(v) for v in (3.75, 534, 0.0018726, 1064000, 0.00000094, 1234.567, 100)] == [
        "3.75", "534", "0.0018726", "1,064,000", "0.00000094", "1,234.57", "100"]


def test_which_messages_are_read():
    for q in ("كم سعر صرف الدولار اليوم مقابل الريال السعودي", "بكم السعودي بالريال القديم؟", "100 دولار كم يساوي جنيه مصري",
              "usd to egp", "how much is 50 euros in riyals", "سعر الين الياباني", "كم الدولار اليوم"):
        assert r.asks(q), q
    for q in ("كم رصيدي؟", "أضف عميل محمد", "ما المنتجات الراكدة", "", "how do I add a product?"):
        assert not r.asks(q), q
    card = [{"role": "assistant", "content": "أسعار الصرف اليوم · 26"}]
    assert r.asks("وبالقديم؟", card) and not r.asks("وبالقديم؟")


def test_other_messages_and_failures_leave_the_conversation_alone(monkeypatch):
    async def none(*a):
        return []
    monkeypatch.setattr(r, "read", none)
    assert run(r.direct("حول 100 دولار من الكريمي إلى جيب")) is None

    async def broken(*a):
        raise RuntimeError
    monkeypatch.setattr(r, "read", broken)
    assert run(r.direct("كم الدولار اليوم")) is None
    assert run(r.for_tool("USD", "XXX")).get("rate") is None


def test_every_listed_currency_is_known():
    assert all(r.known(c) for c in currency_catalog())


def test_the_connection_is_given_back_while_the_model_thinks():
    from app.domain.services import sara_model
    done = []

    class Db:
        async def commit(self): done.append("commit"); raise RuntimeError
        async def rollback(self): done.append("rollback")
    run(sara_model.release(Db()))
    run(sara_model.release(None))
    assert done == ["commit", "rollback"]
