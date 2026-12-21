"""Owner 20-12: every country has its cash currency; Syria's is the new pound
(never a third plain SYP); Israel's currency is never served."""
from app.api.v1.personal_finance import CASH_CURRENCY_BY_COUNTRY
from app.domain.services.currency_service import CentralFXEngine


def test_every_country_has_a_cash_currency_and_israel_has_none():
    assert len(CASH_CURRENCY_BY_COUNTRY) >= 235
    assert "IL" not in CASH_CURRENCY_BY_COUNTRY
    assert "ILS" not in CASH_CURRENCY_BY_COUNTRY.values()
    assert "SYP" not in CASH_CURRENCY_BY_COUNTRY.values()
    assert CASH_CURRENCY_BY_COUNTRY["SY"] == "SYP_NEW"
    assert CASH_CURRENCY_BY_COUNTRY["PS"] == "JOD"
    assert CASH_CURRENCY_BY_COUNTRY["YE"] == "YER" and CASH_CURRENCY_BY_COUNTRY["SA"] == "SAR"
    assert CASH_CURRENCY_BY_COUNTRY["MV"] == "MVR" and CASH_CURRENCY_BY_COUNTRY["UZ"] == "UZS"
    assert all(len(k) == 2 and k.isupper() and 3 <= len(v) <= 7 for k, v in CASH_CURRENCY_BY_COUNTRY.items())


def test_the_served_rates_never_hold_the_israeli_currency():
    rates = {"USD": 1.0, "ILS": 3.6, "SYP": 121.7, "MVR": 15.4}
    obs = {"ILS": {"provider": "x"}, "MVR": {"provider": "x"}}
    e = CentralFXEngine()
    e._derive_syrian_pounds(rates, obs)
    e._drop_unlisted(rates, obs)
    assert "ILS" not in rates and "ILS" not in obs
    assert rates["MVR"] == 15.4 and "SYP_NEW" in rates and "SYP_OLD" in rates and "MVR" in obs
    e._drop_unlisted({"USD": 1.0})   # nothing to drop, no observations: no error


def test_every_offered_currency_has_a_rate_even_when_the_sources_do_not_quote_it():
    import re, pathlib
    root = pathlib.Path(__file__).resolve().parents[3]
    src = (root / "lib/shared/widgets/currency_selector.dart").read_text(encoding="utf-8")
    block = src[src.index("const Map<String, String> worldCurrencies"):]
    offered = set(re.findall(r"'([A-Z_]{3,8})':", block[:block.index("};")]))
    assert len(offered) >= 155
    # what the main public source quotes today, less the two it never does
    e = CentralFXEngine()
    rates = {c: 2.0 for c in offered if c not in ("SVC", "KPW", "SYP_NEW", "SYP_OLD", "YER", "YER_OLD")}
    rates.update({"USD": 1.0, "SYP": 121.7})
    obs = {}
    e._derive_syrian_pounds(rates, obs)
    e._fill_fixed(rates, obs)
    assert rates["SVC"] == 8.75 and rates["KPW"] == 900.0 and obs["SVC"]["provider"] == "fixed"
    missing = offered - set(rates) - {"YER", "YER_OLD"}   # the Yemeni rials come from their own city rates
    assert not missing, missing
    # a real or admin figure is never replaced
    kept = {"USD": 1.0, "SVC": 8.6}
    e._fill_fixed(kept)
    assert kept["SVC"] == 8.6


def test_palestine_has_its_currency_and_israel_is_still_nowhere():
    """Owner 21-12: «add Palestine among the currencies»."""
    from app.domain.services.currency_service import CentralFXEngine
    from app.domain.services import sara_presentation
    e = CentralFXEngine()
    rates = {"USD": 1.0, "ILS": 3.6, "JOD": 0.709}
    obs = {"ILS": {"provider": "x", "observed_at": "2026-12-21T10:00:00+00:00"}}
    e._derive_palestine(rates, obs)
    e._drop_unlisted(rates, obs)
    assert rates["PSS"] == 3.6 and "ILS" not in rates and "ILS" not in obs
    assert "ILS" not in str(obs["PSS"])
    # the admin's own figure wins; no source invents nothing
    fixed = {"USD": 1.0, "ILS": 3.6, "PSS": 3.5}
    e._derive_palestine(fixed)
    assert fixed["PSS"] == 3.5
    none = {"USD": 1.0}
    e._derive_palestine(none)
    assert "PSS" not in none
    assert sara_presentation.currency_name("PSS") == "شيكل فلسطيني"
    assert sara_presentation.currency_name("PSS", "en") == "Palestinian shekel"
