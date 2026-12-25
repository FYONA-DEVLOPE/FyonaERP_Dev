"""Today's screens only (owner 25-12): Sara never offers or opens a page the
user cannot reach in the current app.

Pages of the first app are still in its router, and apps already installed
still list them in the catalog they send, so every route that reaches Sara or
leaves her passes here: an old page becomes the one that does its job now, a
page with no successor is dropped. The app applies the same table
(lib/features/ai/domain/agent/sara_screen_catalog.dart).
"""
from typing import Optional

CURRENCIES = "/profile?open=currencies"
RECURRING = "/personal/transactions?tab=recurring"
TRANSFER = "/personal/banks?transfer=1"
CATEGORIES = "/personal/reports/view?kind=categories"

REPLACED = {
    "/products": "/inventory",
    "/purchases": "/invoices",
    "/sales": "/invoices",
    "/expenses": "/business/income-expense",
    "/payments": "/debts",
    "/debt-aging": "/debts",
    "/statement": "/banks",
    "/banks/statement": "/banks",
    "/banks/transfer": "/banks",
    "/sales-report": "/reports",
    "/purchase-report": "/reports",
    "/profit-loss": "/reports",
    "/cashflow": "/reports",
    "/cashflow-report": "/reports",
    "/comparative-report": "/reports",
    "/custom-report": "/reports",
    "/pos": "/sales/add",
    "/invitations": "/branches/invitations",
    "/users": "/employees",
    "/payroll": "/employees",
    "/import": "/data-import/smart-import",
    "/ai-suggestions": "/suggestions",
    "/reminders": "/notifications",
    "/settings": "/profile",
    "/settings/currencies": CURRENCIES,
    "/settings/customization": "/profile",
    "/settings/company": "/invoices/design",
    "/design-studio": "/invoices/design",
    "/design/invoice": "/invoices/design",
    "/design/report": "/invoices/design",
    "/design/brand": "/invoices/design",
    "/design/print": "/invoices/design",
    "/personal/reports-center": "/personal/reports",
    "/personal/account-tree": "/personal/financial-tree",
    "/personal/executive": "/personal/reports",
    "/personal/finance-overview": "/personal/reports",
    "/personal/all-banks-report": "/personal/reports",
    "/personal/analytics": "/personal/reports",
    "/personal/bank-statement": "/personal/banks",
    "/personal/transfer": TRANSFER,
    "/personal/recurring": RECURRING,
    "/personal/categories": CATEGORIES,
    "/personal/categories/add": CATEGORIES,
    "/personal/categories/edit": CATEGORIES,
}

RETIRED = frozenset({
    # no equivalent in this app
    "/accounts", "/admin/subscription-requests", "/attendance", "/balance-sheet", "/cheques", "/contracts",
    "/crm-dashboard", "/email/compose", "/email/settings", "/fiscal-years", "/fixed-assets", "/hr-reports",
    "/journal", "/leaves", "/ledger", "/projects", "/projects-dashboard", "/recurring-invoices",
    "/settings/custom-fields", "/settings/email-logs", "/settings/email-templates", "/settings/files",
    "/settings/taxes", "/trial-balance",
    # the way in: never a button inside a signed-in conversation
    "/choose-usage", "/forgot-password", "/login", "/maintenance", "/mfa/setup", "/mfa/verify", "/onboarding",
    "/reentry", "/register", "/splash", "/subscription/phone-entry", "/verify-email",
})

# Pages both sections share: Personal Sara may open these besides /personal/….
SHARED = frozenset({"/personal", "/profile", "/subscription", "/notifications", "/sessions", "/suggestions",
                    "/change-password", "/security/change-phone"})


def live_route(route, section: str = "personal") -> Optional[str]:
    """The route to open today, or None for a page with no successor."""
    route = str(route or "").strip()
    path = route.partition("?")[0]
    if not path or path in RETIRED:
        return None
    if path.startswith("/personal/account-detail/"):
        return "/personal/transactions"
    route = REPLACED.get(path, route)
    # Every section has its own profile page (its own currencies).
    if section == "business" and route.partition("?")[0] == "/profile":
        return "/business" + route
    return route


def live_catalog(entries, section: str = "personal") -> list:
    """The catalog an app sent, without the old pages an older app lists. An
    old entry is dropped, not renamed: its text explains the old page."""
    return [e for e in entries or [] if isinstance(e, dict)
            and live_route(e.get("route"), section) in (str(e.get("route") or "").strip(),
                                                        "/business" + str(e.get("route") or "").strip())]
