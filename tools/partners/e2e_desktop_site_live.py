#!/usr/bin/env python3
"""Live trial on the development copies (owner 23-12): the computer plan
«اشتراك التاجر» on the company site's payment API and the admin's discount.

The administration (control dev copy) sets a discount on the computer plan →
the app's plan page reads the price after it at once → removing it restores
the price. The site neither lists the computer plan nor takes a payment for
it (owner 23-12: bought inside the computer app only). Everything it changes
is put back.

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
        plan, plans, _ = computer(c)
        check("site: the computer plan is NOT listed (bought inside the computer app only)",
              plan is None and len(plans) >= 1, str(plan)[:200])
        app_plan = data(c.get(f"{USERS}/desktop/plan"))
        full = float(app_plan["price"])
        check("app: the plan page reads the admin price, no discount", full > 0 and app_plan.get("base_price") is None,
              str(app_plan)[:160])

        r = c.put(f"{CONTROL}/plans/discount", headers=H, json={
            "plan": "desktop", "percent": 25, "starts_on": today.isoformat(),
            "ends_on": (today + datetime.timedelta(days=3)).isoformat()})
        check("control: a 25% discount on the computer plan is saved", r.status_code == 200, r.text[:200])
        want = round(full * 0.75, 2)
        app_plan = data(c.get(f"{USERS}/desktop/plan"))
        check("app: the plan page shows the discounted price and the original at once",
              abs(float(app_plan["price"]) - want) < 0.011 and abs(float(app_plan.get("base_price") or 0) - full) < 0.011
              and app_plan.get("discount_percent") == 25, str(app_plan)[:200])
        check("site: the computer discount does not touch the phone plans",
              all("discount_percent" not in p or p["key"] in (before.get("discounts") or {}) for p in computer(c)[1]))

        r = c.post(f"{USERS}/web-billing/start", json={
            "phone": "+96771" + str(secrets.randbelow(10 ** 7)).zfill(7), "browser_id": "e2e" + secrets.token_hex(8)})
        body = r.json()
        if r.status_code == 200 and body.get("token"):
            T = {"Authorization": "Bearer " + body["token"]}
            r = c.post(f"{USERS}/web-billing/checkout", headers=T, json={"plan_id": "desktop", "currency": "usd"})
            check("site: paying for the computer plan is refused with plan_unavailable",
                  r.status_code == 409 and (r.json().get("detail") or {}).get("code") == "plan_unavailable", r.text[:200])
        else:
            check("site: a new number signs in", False, r.text[:200])

        r = c.put(f"{CONTROL}/plans/discount", headers=H, json={"plan": "desktop", "percent": 0})
        app_plan = data(c.get(f"{USERS}/desktop/plan"))
        check("control: removing the discount restores the price",
              r.status_code == 200 and abs(float(app_plan["price"]) - full) < 0.011 and app_plan.get("base_price") is None,
              str(app_plan)[:200])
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
