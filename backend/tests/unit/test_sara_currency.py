"""Sara currency separation (backend): per-currency sums, converted-or-stop
transfer, currency-tagged rows, and LLM anti-sum rules in both prompts.

Stripe SDK + database are mocked; no network, no real charges.
"""
import os
from datetime import datetime, timezone
from decimal import Decimal
from unittest.mock import AsyncMock, MagicMock, patch
from uuid import uuid4

import pytest

os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-at-least-sixteen")
os.environ.setdefault("DATABASE_URL", "postgresql+asyncpg://test:test@localhost/test")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379")
os.environ.setdefault("CELERY_BROKER_URL", "redis://localhost:6379/1")
os.environ.setdefault("CELERY_RESULT_BACKEND", "redis://localhost:6379/2")


def _rows(all_list):
    m = MagicMock()
    m.all.return_value = all_list
    sc = MagicMock()
    sc.all.return_value = all_list
    m.scalars.return_value = sc
    return m


def _empty_dup():
    """No prior row for the tool idempotency key (contract check-then-insert)."""
    m = MagicMock()
    m.scalar_one_or_none.return_value = None
    return m


def _acct(name, currency, balance):
    a = MagicMock()
    a.id = uuid4()
    a.bank_name = name
    a.currency = currency
    a.balance = Decimal(str(balance))
    return a


def _tx_row(desc, amount, currency, tx_type="expense"):
    t = MagicMock()
    t.id = uuid4()
    t.description = desc
    t.amount = Decimal(str(amount))
    t.currency = currency
    t.tx_type = tx_type
    t.category = "food"
    t.date = datetime.now(timezone.utc)
    return t


def _svc(db):
    from app.domain.services import sara_agent_service as mod
    return mod.ToolExecutor(db, uuid4(), uuid4(), lang="ar"), mod


# (Per-currency summaries, expenses and searches are computed on the phone
# from its ledger since Stage 6 — personal_analytics.dart / the device router.)


@pytest.mark.asyncio
async def test_transfer_cross_currency_converted_and_tagged():
    svc, mod = _svc(AsyncMock())
    db = svc._db
    usd = _acct("DollarVault", "USD", 1000)
    sar = _acct("RiyalVault", "SAR", 0)
    db.execute.side_effect = [_empty_dup(), _rows([usd, sar])]
    db.flush = AsyncMock()
    db.get = AsyncMock(return_value=MagicMock())
    db.add = MagicMock()
    fx = MagicMock()
    fx.convert = AsyncMock(return_value=3750.0)
    import app.domain.services.currency_service as cs_mod
    with patch.object(cs_mod.CurrencyService, "get_instance", return_value=fx):
        out = await svc._exec_create_transaction({
            "operation": "transfer",
            "amount": 1000,
            "from_account_name": "DollarVault",
            "to_account_name": "RiyalVault",
        })
    assert out.get("success") is True
    assert "1000 USD" in out["message"] and "3750.0 SAR" in out["message"]
    added = [c.args[0] for c in db.add.call_args_list]
    by_cur = {a.currency: a.amount for a in added}
    assert by_cur == {"USD": Decimal("1000"), "SAR": Decimal("3750.0")}


@pytest.mark.asyncio
async def test_transfer_no_rate_stops_without_writing():
    svc, mod = _svc(AsyncMock())
    db = svc._db
    usd = _acct("DollarVault", "USD", 1000)
    sar = _acct("RiyalVault", "SAR", 0)
    db.execute.side_effect = [_empty_dup(), _rows([usd, sar])]
    db.add = MagicMock()
    fx = MagicMock()
    fx.convert = AsyncMock(return_value=None)
    import app.domain.services.currency_service as cs_mod
    with patch.object(cs_mod.CurrencyService, "get_instance", return_value=fx):
        out = await svc._exec_create_transaction({
            "operation": "transfer",
            "amount": 1000,
            "from_account_name": "DollarVault",
            "to_account_name": "RiyalVault",
        })
    assert "error" in out
    assert "سعر صرف" in out["error"]
    db.add.assert_not_called()


@pytest.mark.asyncio
async def test_same_currency_transfer_untouched():
    svc, mod = _svc(AsyncMock())
    db = svc._db
    a1 = _acct("A", "SAR", 500)
    a2 = _acct("B", "SAR", 0)
    db.execute.side_effect = [_empty_dup(), _rows([a1, a2])]
    db.flush = AsyncMock()
    db.get = AsyncMock(return_value=MagicMock())
    db.add = MagicMock()
    out = await svc._exec_create_transaction({
        "operation": "transfer",
        "amount": 100,
        "from_account_name": "A",
        "to_account_name": "B",
    })
    assert out.get("success") is True
    added = [c.args[0] for c in db.add.call_args_list]
    assert [a.amount for a in added] == [Decimal("100"), Decimal("100")]


def fyona_noop():
    raise AssertionError("unreachable")


@pytest.mark.asyncio
async def test_prompt_rules_both_languages():
    from app.domain.services.sara_agent_service import build_dynamic_prompt
    from app.domain.models.agent_models import AgentContext, IntentClassification
    ctx = AgentContext(user_id="u", user_name="T", language="Arabic")
    intent = IntentClassification(category="analysis")
    en_ctx = AgentContext(user_id="u", user_name="T", language="en")
    ar = build_dynamic_prompt(ctx, intent, {"financial": {"by_currency": []}})
    en = build_dynamic_prompt(en_ctx, intent, {"financial": {"by_currency": []}})
    assert "never sum across currencies" in en.lower()
    assert "ممنوع" in ar and "العملات" in ar


@pytest.mark.asyncio
async def test_exchange_rate_read_uses_real_engine():
    svc, mod = _svc(AsyncMock())
    fx = MagicMock()
    fx.get_rate = AsyncMock(return_value={
        "rate": 540.0, "from": "USD", "to": "YER_OLD",
        "source": "test", "freshness": "fresh",
    })
    import app.domain.services.currency_service as cs_mod
    with patch.object(cs_mod.CurrencyService, "get_instance", return_value=fx):
        out = await svc._exec_get_exchange_rate(
            {"from_currency": "USD", "to_currency": "YER_OLD"})
    assert out.get("rate") == 540.0
    assert out.get("to") == "YER_OLD"


@pytest.mark.asyncio
async def test_exchange_rate_bare_yer_gives_both_rials():
    """Owner 26-12: a question about a rate is answered, never asked back; no
    single «rate» is given that an operation could take by mistake."""
    svc, mod = _svc(AsyncMock())
    fx = MagicMock()
    fx.get_rate = AsyncMock(side_effect=lambda a, b: {"rate": {"YER_OLD": 534.0, "YER_NEW": 1554.0}[b]})
    import app.domain.services.currency_service as cs_mod
    with patch.object(cs_mod.CurrencyService, "get_instance", return_value=fx):
        out = await svc._exec_get_exchange_rate({"from_currency": "USD", "to_currency": "YER"})
    assert "rate" not in out
    assert [(r["to"], r["rate"]) for r in out["rates"]] == [("YER_OLD", 534.0), ("YER_NEW", 1554.0)]
    assert "source" not in str(out)


@pytest.mark.asyncio
async def test_exchange_rate_missing_codes_rejected():
    svc, mod = _svc(AsyncMock())
    out = await svc._exec_get_exchange_rate({"from_currency": "USD"})
    assert "error" in out


@pytest.mark.asyncio
async def test_exchange_rate_unavailable_never_invented():
    svc, mod = _svc(AsyncMock())
    fx = MagicMock()
    fx.get_rate = AsyncMock(return_value={"rate": None, "from": "USD", "to": "XYZ"})
    import app.domain.services.currency_service as cs_mod
    with patch.object(cs_mod.CurrencyService, "get_instance", return_value=fx):
        out = await svc._exec_get_exchange_rate(
            {"from_currency": "USD", "to_currency": "XYZ"})
    assert "error" in out


@pytest.mark.asyncio
async def test_deposit_message_carries_currency():
    svc, mod = _svc(AsyncMock())
    db = svc._db
    acc = _acct("كاش", "YER_OLD", 0)
    db.execute.side_effect = [_empty_dup(), _rows([acc])]
    db.flush = AsyncMock()
    db.get = AsyncMock(return_value=MagicMock())
    db.add = MagicMock()
    out = await svc._exec_create_transaction({
        "operation": "deposit", "amount": 54000,
        "account_name": "كاش", "currency": "YER_OLD",
    })
    assert out.get("success") is True
    assert "YER_OLD" in out["message"]
    added = [c.args[0] for c in db.add.call_args_list]
    assert added[0].currency == "YER_OLD"
    assert added[0].amount == Decimal("54000")


def test_ar_prompt_is_masculine_and_complete():
    from app.domain.services.sara_agent_service import build_dynamic_prompt
    from app.domain.models.agent_models import AgentContext, IntentClassification
    ctx = AgentContext(user_id="u", user_name="T", language="Arabic")
    ar = build_dynamic_prompt(ctx, IntentClassification(category="delete"), {})
    for marker in ["تتكلمي", "صديقة", "كوني", "استخدمي", "اسألي",
                   "افهمي", "اختاري", "نفذي", "راجعي", "أنتِ", "آسفة"]:
        assert marker not in ar, marker
    assert "خبرني" in ar
    for needle in ["delete_budget", "delete_recurring", "YER_OLD",
                   "YER_NEW", "get_exchange_rate", "ask_clarification",
                   "receivable", "payable", "get_operation_status"]:
        assert needle in ar, needle


def test_he_is_spoken_to_as_a_man():
    from app.domain.services.sara_presentation import masculine
    assert masculine('ابدأي بسؤال، واضغطي الزر واختاري الباقة، وإذا ما قدرتي قولي لي') == 'ابدأ بسؤال، واضغط الزر واختر الباقة، وإذا ما قدرت قل لي'
    same = 'الراجحي اختياري، النادي، يدري، تشتري، إجمالي، صافي، سجلي، بنكي، يحكي، شخصي، كودي'
    assert masculine(same) == same


def test_an_english_marketer_reads_english_button_names():
    from app.domain.services.partners.sara import in_english
    out = in_english({"text": "Open «الحساب» then «الفريق».", "diagram": {"kind": "screen", "name": "الحساب", "nav": ["الرئيسية"],
                      "shots": [{"shot": "account", "spot": "الفريق", "text": "Tap «نسخ»"}]}})
    assert out["text"] == "Open “Account” then “Team”."
    assert out["diagram"]["name"] == "Account" and out["diagram"]["nav"] == ["Home"]
    assert out["diagram"]["shots"][0] == {"shot": "account", "spot": "الفريق", "text": "Tap “Copy”"}


def test_the_next_eid_and_a_drawing_a_colon_short():
    from datetime import date
    from app.domain.services import hijri
    from app.domain.services import sara_presentation as p
    line = hijri.coming(date(2026, 12, 26))
    assert 'عيد الفطر: 2027-03-09' in line and 'بداية رمضان: 2027-02-08' in line and 'عيد الأضحى: 2027-05-16' in line
    p._rich.set(2)
    out = p.present('نص\n::donut توزيع\n| أ | 1 |\n| ب | 2 |\n::', 'ar', 'personal')
    assert ':::donut توزيع' in out and '\n::\n' not in out + '\n' and out.rstrip().endswith(':::')
