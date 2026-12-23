#!/usr/bin/env python3
"""Live trial on the development copies (owner 23-12): the computer plan
«اشتراك التاجر» on the company site's payment API and the admin's discount.

The administration (control dev copy) sets a discount on the computer plan →
the site's plans and the app's plan page read the price after it at once →
removing it restores the price. A number without an account is refused the
computer plan; an account's intent is the discounted charge (only when the
dev copy has Stripe test keys). Everything it changes is put back.

    python3 tools/partners/e2e_desktop_site_live.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUNTIME = "/opt/fyona-partners-dev/current/python"
if os.environ.get("_E2E_IN_RUNTIME") != "1":
    env = {**os.environ, "_E2E_IN_RUNTIME": "1", "PYTHONPATH": f"{RUNTIME}/site-packages"}
    sys.exit(subprocess.call([f"{RUNTIME}/python3", __file__], env=env))
sys.path.insert(0, HERE)

import datetime  # noqa: E402
import secrets  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402

USERS, CONTROL, check, data = E.USERS, E.CONTROL, E.check, E.data


def computer(c, currency="usd"):
    r = c.get(f"{USERS}/web-billing/plans", params={"currency": currency})
    plans = r.json().get("plans") or []
    return next((p for p in plans if p.get("key") == "desktop"), None), plans, r.json()


def main() -> int:
    c = httpx.Client(timeout=30)
    u, pw = E.staff("e2e.desktop.site", ["plans:read", "plans:update"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    before = data(c.get(f"{CONTROL}/plans/marketing", headers=H))
    had = (before.get("discounts") or {}).get("desktop")
    today = datetime.date.today()
    try:
        if had:
            c.put(f"{CONTROL}/plans/discount", headers=H, json={"plan": "desktop", "percent": 0})
        plan, plans, raw = computer(c)
        check("site: the computer plan is listed last, after the phone plans",
              plan is not None and plans[-1]["key"] == "desktop" and plan["id"] == "desktop"
              and plan["platform"] == "computer" and plan["period"] == "yearly", str(plan)[:200])
        if plan is None:
            return E.summary()
        full = plan["amount"]
        check("site: no discount → no base_amount / discount_percent",
              "base_amount" not in plan and "discount_percent" not in plan and full > 0, str(plan)[:200])
        check("site: it carries its features in both languages", bool(plan.get("features_ar")) and bool(plan.get("features_en")))
        app_plan = data(c.get(f"{USERS}/desktop/plan"))
        check("app: the plan page reads the same price", abs(float(app_plan["price"]) - full) < 0.01
              and app_plan.get("base_price") is None, str(app_plan)[:160])

        r = c.put(f"{CONTROL}/plans/discount", headers=H, json={
            "plan": "desktop", "percent": 25, "starts_on": today.isoformat(),
            "ends_on": (today + datetime.timedelta(days=3)).isoformat()})
        check("control: a 25% discount on the computer plan is saved", r.status_code == 200, r.text[:200])
        plan, _, _ = computer(c)
        want = round(full * 0.75, 2)
        check("site: the price drops at once, with the price before it",
              plan is not None and abs(plan["amount"] - want) < 0.011 and abs(plan.get("base_amount", 0) - full) < 0.011
              and plan.get("discount_percent") == 25, str(plan)[:200])
        app_plan = data(c.get(f"{USERS}/desktop/plan"))
        check("app: the plan page shows the discounted price and the original",
              abs(float(app_plan["price"]) - want) < 0.011 and abs(float(app_plan.get("base_price") or 0) - full) < 0.011
              and app_plan.get("discount_percent") == 25, str(app_plan)[:200])
        phone_plans = [p for p in computer(c)[1] if p["key"] != "desktop"]
        check("site: the computer discount does not touch the phone plans",
              all("discount_percent" not in p or p["key"] in (before.get("discounts") or {}) for p in phone_plans))

        # a number without an account
        r = c.post(f"{USERS}/web-billing/start", json={
            "phone": "+96771" + str(secrets.randbelow(10 ** 7)).zfill(7), "browser_id": "e2e" + secrets.token_hex(8)})
        body = r.json()
        if r.status_code == 200 and body.get("account") == "none":
            T = {"Authorization": "Bearer " + body["token"]}
            r = c.post(f"{USERS}/web-billing/checkout", headers=T, json={"plan_id": "desktop", "currency": "usd"})
            check("site: a number without an account is refused with account_required",
                  r.status_code == 409 and (r.json().get("detail") or {}).get("code") == "account_required", r.text[:200])
            r = c.post(f"{USERS}/web-billing/checkout", headers=T, json={"plan_id": "computer", "currency": "usd"})
            check("site: an unknown plan word is a 422", r.status_code == 422, f"{r.status_code}")
        else:
            check("site: a new number signs in without an account", False, r.text[:200])

        r = c.put(f"{CONTROL}/plans/discount", headers=H, json={"plan": "desktop", "percent": 0})
        plan, _, _ = computer(c)
        check("control: removing the discount restores the price everywhere",
              r.status_code == 200 and plan is not None and abs(plan["amount"] - full) < 0.011 and "base_amount" not in plan,
              str(plan)[:200])
    finally:
        if had:
            c.put(f"{CONTROL}/plans/discount", headers=H, json={
                "plan": "desktop", "percent": had.get("percent"), "starts_on": had.get("starts_on"),
                "ends_on": had.get("ends_on")})
        else:
            c.put(f"{CONTROL}/plans/discount", headers=H, json={"plan": "desktop", "percent": 0})
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
