"""Sara of the marketers knows the system as it is NOW — live run on the
DEVELOPMENT copies only (owner 23-12-2026). Same servers as e2e_live.py.

The administration opens a 25% discount on the Business plan → a marketer
asks Sara, on the real model, the questions the owner asked: the ledger, the
phone against the computer, the free plan's length, the prices and the
discount, what is under maintenance. The answers are printed for a human to
read, and checked against the live data.

  python3 tools/partners/e2e_sara_knowledge_live.py
"""
from __future__ import annotations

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
import json  # noqa: E402
import secrets  # noqa: E402
import time  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
from e2e_sara_live import marketer  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data


def num(v) -> str:
    f = float(v)
    return str(int(f)) if f == int(f) else f"{f:.2f}".rstrip("0").rstrip(".")


def main() -> int:
    c = httpx.Client(timeout=120)
    u, pw = E.staff("e2e.sara.know", ["plans:read", "plans:update"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    before = data(c.get(f"{CONTROL}/plans/marketing", headers=H))
    had = (before.get("discounts") or {}).get("business")
    today = datetime.date.today()
    ends = (today + datetime.timedelta(days=4)).isoformat()
    plans = data(c.get(f"{USERS}/subscription/plans"))
    business = next(p for p in plans if p["package_type"] == "business")
    full = float(business["price_yearly"])
    desk = data(c.get(f"{USERS}/desktop/plan"))
    pid, code, A = marketer(c, secrets.token_hex(2), "سالم")
    try:
        r = c.put(f"{CONTROL}/plans/discount", headers=H, json={
            "plan": "business", "percent": 25, "starts_on": today.isoformat(), "ends_on": ends})
        check("control: a 25% discount on the Business plan is saved", r.status_code == 200, r.text[:200])
        now = num(round(full * 0.75, 2))
        print(f"   live: business {num(full)} → {now} until {ends}; computer {num(desk['price'])}")
        time.sleep(62)                      # her copy of the live data is refreshed within a minute

        def ask(q):
            t0 = time.time()
            r = c.post(f"{USERS}/partners/sara/chat", headers=A, json={"message": q, "history": []})
            check(f"answer {r.status_code} in {time.time() - t0:.1f}s: {q}", r.status_code == 200, r.text[:200])
            out = data(r) if r.status_code == 200 else {"text": "", "diagram": None, "tips": []}
            print("   TEXT:", out["text"])
            print("   DRAW:", json.dumps(out["diagram"], ensure_ascii=False))
            return out, json.dumps(out, ensure_ascii=False)

        dunno = ("ما عندي", "اسأل الإدارة", "ما أعرف", "ما اعرف")
        out, blob = ask("هل في النظام دفتر أستاذ؟")
        check("   the ledger: she names the feature that does its job",
              any(w in blob for w in ("الديون", "بطاقة العميل", "كشف")) and not any(w in blob for w in dunno))
        out, blob = ask("ايش الفرق بين الجوال والكمبيوتر؟")
        d = out["diagram"] or {}
        check("   phone against computer: no side marked wrong, the fit is what differs",
              (d.get("kind") != "compare" or all(col.get("good") for col in d.get("columns", [])))
              and any(w in blob for w in ("كاشير", "أسرع", "الكبيرة", "كبير")))
        out, blob = ask("هل الجوال يشتغل بدون نت ويقرأ باركود؟ والكمبيوتر؟")
        check("   offline and barcode: both, on both", not any(w in out["text"] for w in ("الكمبيوتر فقط", "الجوال فقط", "ما يدعم")))
        out, blob = ask("كم مدة الخطة المجانية؟")
        check("   the free plan: she answers, never «ما عندي معلومة»", not any(w in blob for w in dunno))
        out, blob = ask("كم سعر باقة الأعمال وهل عليها خصم؟ وكم سعر الكمبيوتر؟")
        check("   prices: the live discounted price, the discount and the computer price",
              now in blob and "25" in blob and num(desk["price"]) in blob, f"want {now}, 25, {num(desk['price'])}")
        out, blob = ask("هل في قسم أو زر تحت الصيانة الآن؟")
        check("   maintenance: a plain answer from the live state", not any(w in blob for w in dunno))
    finally:
        if had:
            c.put(f"{CONTROL}/plans/discount", headers=H, json={
                "plan": "business", "percent": had.get("percent"), "starts_on": had.get("starts_on"),
                "ends_on": had.get("ends_on")})
        else:
            c.put(f"{CONTROL}/plans/discount", headers=H, json={"plan": "business", "percent": 0})
        sql(f"DELETE FROM partner_notifications WHERE partner_id='{pid}'")
        sql(f"DELETE FROM partner_devices WHERE partner_id='{pid}'")
        sql(f"DELETE FROM partners WHERE id='{pid}'")
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
