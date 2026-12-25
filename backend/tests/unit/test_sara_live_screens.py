"""Owner 25-12: Sara never offers or opens a page of the first app."""
import os
import re
from pathlib import Path

import pytest

os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-at-least-sixteen")
os.environ.setdefault("DATABASE_URL", "postgresql+asyncpg://test:test@localhost/test")
os.environ.setdefault("REDIS_URL", "redis://localhost:6379")

from app.api.v1 import business_sara
from app.domain.services import sara_live_screens as live
from app.domain.services import sara_screen_links as links
from app.domain.services.knowledge_base import APP_KNOWLEDGE, EXTRA_SCREENS, all_routes, format_app_catalog_for_prompt

ROOT = Path(__file__).resolve().parents[3]


def test_nothing_sara_knows_leads_to_an_old_page():
    routes = all_routes() | {i["deep_link"] for i in APP_KNOWLEDGE.values()} | {e[2] for e in EXTRA_SCREENS}
    routes |= {t[2] for _, t in links._KEYWORDS} | live.SHARED | set(live.REPLACED.values())
    for route in routes:
        assert live.live_route(route) == route, route
    for _, target in links._BUSINESS_KEYWORDS:
        assert live.live_route(target[2], "business") == target[2], target[2]


def test_every_route_exists_in_the_app():
    names = dict(re.findall(r"static const (?:String )?(\w+)\s*=\s*'([^']+)'",
                            (ROOT / "lib/core/router/route_names.dart").read_text(encoding="utf-8")))
    src = (ROOT / "lib/core/router/app_router.dart").read_text(encoding="utf-8")
    paths = {names[n] for n in re.findall(r"path: RouteNames\.(\w+)", src)} | set(re.findall(r"path: '(/[^']+)'", src))
    assert len(paths) > 100
    for route in all_routes() | {t[2] for _, t in links._BUSINESS_KEYWORDS}:
        assert route.split("?")[0] in paths, route


def test_the_app_and_the_server_hold_the_same_old_pages():
    dart = (ROOT / "lib/features/ai/domain/agent/sara_screen_catalog.dart").read_text(encoding="utf-8")
    replaced = dart[dart.index("_replaced = {"):dart.index("};", dart.index("_replaced = {"))]
    assert set(re.findall(r"^    '(/[^']+)':", replaced, re.M)) == set(live.REPLACED)
    retired = dart[dart.index("_removed = {"):dart.index("};", dart.index("_entryPages = {"))]
    assert set(re.findall(r"'(/[^']+)'", retired)) == set(live.RETIRED)


@pytest.mark.parametrize("route,personal,business", [
    ("/settings/currencies", "/profile?open=currencies", "/business/profile?open=currencies"),
    ("/settings", "/profile", "/business/profile"),
    ("/sales", "/invoices", "/invoices"),
    ("/personal/recurring", "/personal/transactions?tab=recurring", "/personal/transactions?tab=recurring"),
    ("/personal/debts?debtId=x", "/personal/debts?debtId=x", "/personal/debts?debtId=x"),
    ("/settings/taxes", None, None), ("/login", None, None), ("", None, None),
])
def test_old_routes(route, personal, business):
    assert live.live_route(route) == personal
    assert live.live_route(route, "business") == business


def test_an_older_apps_list_loses_its_old_pages():
    sent = [{"route": "/settings/currencies", "title": "العملات", "summary": "x"},
            {"route": "/profile", "title": "الملف الشخصي", "summary": "x"},
            {"route": "/brand-new", "title": "جديدة", "summary": "x"}, "junk", {"title": "no route"}]
    assert [e["route"] for e in live.live_catalog(sent)] == ["/profile", "/brand-new"]
    assert [e["route"] for e in live.live_catalog(sent, "business")] == ["/profile", "/brand-new"]
    assert "/settings/currencies" not in format_app_catalog_for_prompt(sent)


def test_business_may_open_the_currencies_window_only_with_its_own_query():
    routes = links.BUSINESS_FALLBACK_ROUTES
    assert business_sara.screen_allowed("/business/profile?open=currencies", routes)
    assert not business_sara.screen_allowed("/business/profile?open=other", routes)
    assert not business_sara.screen_allowed("/settings/currencies", routes)


def test_personal_names_without_a_route_get_todays_page():
    from app.domain.services.sara_agent_service import SCREEN_ROUTES
    assert SCREEN_ROUTES["الإعدادات"] == "/profile"
    assert SCREEN_ROUTES["تخصيص العملات"] == "/profile?open=currencies"
    assert SCREEN_ROUTES["settings"] == "/profile"
    for name, route in SCREEN_ROUTES.items():
        assert live.live_route(route) == route, name


def test_section_names_are_the_ones_the_app_writes():
    import json
    from app.domain.services import maintenance_catalog as mcat
    words = {str(v) for v in json.loads((ROOT / "assets/l10n/app_ar.arb").read_text(encoding="utf-8")).values()}
    for _, (_ar, _en, items) in mcat.SECTIONS.items():
        for _k, ar, _e, _subs in items:
            assert ar in words, ar
