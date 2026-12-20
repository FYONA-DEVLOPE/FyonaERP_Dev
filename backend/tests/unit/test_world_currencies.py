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
