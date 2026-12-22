"""FYONA Partners — live end-to-end run on the DEVELOPMENT copies only.

users' server copy   https://qa.fyonacompany.com:18843   (fyona-partners-dev)
control copy         https://qa.fyonacompany.com:18743   (fyona-control-partners)

Marketer (pending) → staff approves in control → code → customers subscribe
with the code (bank receipt) → pending → staff approves one / rejects one
(reason reaches the marketer) → commission once (replay safe) → payout
request (held, alert with money sound in control) → reject (released) →
request again → approve → paid with receipt picture → marketer reads it →
permissions (read-only staff, suspended marketer). Card/Apple: covered by
the automated tests (the copy has no Stripe keys on purpose).

Run as root on the development server:
  python3 tools/partners/e2e_live.py
It refuses any other address. Test rows stay in the copy's database
(names start with «اختبار E2E»).
"""
from __future__ import annotations

import base64
import json
import os
import secrets
import sqlite3
import subprocess
import sys
import time
import uuid
from datetime import datetime, timedelta, timezone

USERS = "https://qa.fyonacompany.com:18843/api/v1"
CONTROL = "https://qa.fyonacompany.com:18743/api/v1"
STATE = "/var/lib/private/fyona-partners-dev/run"
CONTROL_DB = "/var/lib/private/fyona-control-partners/control.db"
RUNTIME = "/opt/fyona-partners-dev/current/python"
assert ":18843" in USERS and ":18743" in CONTROL  # never QA, never production

if os.environ.get("_E2E_IN_RUNTIME") != "1":
    env = {**os.environ, "_E2E_IN_RUNTIME": "1", "PYTHONPATH": f"{RUNTIME}/site-packages"}
    sys.exit(subprocess.call([f"{RUNTIME}/python3", __file__], env=env))

import bcrypt  # noqa: E402
import httpx  # noqa: E402
import jwt  # noqa: E402

PG_PORT = json.load(open(f"{STATE}/ports.json"))[0]
SECRET = open(f"{STATE}/jwt-secret").read().strip()
results: list[tuple[str, bool, str]] = []


def check(name: str, cond: bool, info: str = "") -> bool:
    results.append((name, bool(cond), info))
    print(("PASS " if cond else "FAIL ") + name + (f" — {info}" if info and not cond else ""), flush=True)
    return bool(cond)


def sql(q: str) -> list[list[str]]:
    out = subprocess.run(["psql", "-h", f"{STATE}/postgres", "-p", str(PG_PORT), "-U", "postgres",
                          "-d", "directory_pilot", "-AtF", "\t", "-c", q], check=True, capture_output=True,
                         text=True).stdout
    return [r.split("\t") for r in out.splitlines() if r]


def user_token(user_id: str, org_id: str) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode({"sub": user_id, "org": org_id, "role": "owner", "type": "access", "iat": now,
                       "exp": now + timedelta(minutes=30), "jti": str(uuid.uuid4())}, SECRET, algorithm="HS256")


def data(r: httpx.Response):
    try:
        b = r.json()
    except ValueError:
        return None
    return b.get("data", b) if isinstance(b, dict) else b


def staff(username: str, perms: list[str]) -> tuple[str, str]:
    sys.path.insert(0, "/root/fyona-partners/control/server")
    from control.security import hash_password  # noqa: E402
    pw = "E2e-" + secrets.token_urlsafe(12)
    db = sqlite3.connect(CONTROL_DB)
    db.execute("DELETE FROM staff WHERE username=?", (username,))
    db.execute("INSERT INTO staff(id,username,full_name,pw_hash,is_owner,permissions,active,alert_min_level,"
               "failed_logins,must_change_pw,created_at) VALUES(?,?,?,?,0,?,1,'high',0,0,?)",
               (str(uuid.uuid4()), username, f"اختبار E2E {username}", hash_password(pw), json.dumps(perms),
                time.time()))
    db.commit()
    db.close()
    return username, pw


def main() -> int:
    c = httpx.Client(timeout=30)
    run = secrets.token_hex(3)
    # ── staff in the control copy ──
    u, pw = staff("e2e.partners", ["partners:read", "partners:update", "partners:settings", "partners:payout",
                                   "partners:notify", "subscription_requests:read", "subscription_requests:update"])
    r = c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw})
    check("control: staff sign-in", r.status_code == 200, r.text[:200])
    H = {"Authorization": "Bearer " + data(r)["token"]}
    v, vpw = staff("e2e.viewer", ["partners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}

    # ── marketer registered (pending) — the SMS step itself is in the automated tests ──
    phone = "+96770" + str(secrets.randbelow(10 ** 7)).zfill(7)
    ppw = "Partner-" + secrets.token_urlsafe(8)
    pid = str(uuid.uuid4())
    hashed = bcrypt.hashpw(ppw.encode(), bcrypt.gensalt()).decode()
    sql(f"INSERT INTO partners(id, full_name, phone_e164, password_hash, status, locale, token_version, created_at) "
        f"VALUES('{pid}', 'اختبار E2E مسوق {run}', '{phone}', '{hashed}', 'pending', 'ar', 1, now())")
    r = c.post(f"{USERS}/partners/auth/login", json={"phone": phone, "password": ppw})
    check("marketer: sign-in while pending", r.status_code == 200, r.text[:200])
    PH = {"Authorization": "Bearer " + data(r)["access_token"]}
    me = data(c.get(f"{USERS}/partners/me", headers=PH))
    check("marketer: status pending, no code yet", me["partner"]["status"] == "pending" and not me["partner"].get("code"))

    # ── control: list + approve ──
    # Owner 22-12b: until his place and the agreement are sent he is «لم يكمل
    # التسجيل» — not a request waiting for approval (e2e_leads_live.py follows
    # the whole path to «قيد الانتظار» and the administration's notice).
    r = c.get(f"{CONTROL}/partners", headers=H, params={"status": "incomplete", "q": phone[-7:]})
    items = (data(r) or {}).get("items") or []
    check("control: the new sign-up is listed as unfinished", any(i["id"] == pid for i in items), r.text[:300])
    r = c.get(f"{CONTROL}/partners", headers=H, params={"status": "pending", "q": phone[-7:]})
    check("control: and not among the requests to approve", not any(i["id"] == pid for i in (data(r) or {}).get("items") or []), r.text[:300])
    check("control: read-only staff cannot approve",
          c.post(f"{CONTROL}/partners/{pid}/approve", headers=HV, json={}).status_code == 403)
    # Owner 17-12d: one picture of the signed agreement before any approval (it was two).
    APPROVE = {"bank_name": "بنك التضامن", "account_no": "500600", "agreement_expires_on": "2028-01-31"}
    r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE)
    check("control: no approval before the agreement picture", r.status_code == 409, r.text[:200])
    jpg = b"\xff\xd8\xff\xe0" + secrets.token_bytes(600) + b"\xff\xd9"
    up = [c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": str(i)},
                 files={"file": (f"a{i}.jpg", jpg, "image/jpeg")}) for i in (1,)]
    check("marketer: uploads the agreement's picture", all(x.status_code == 200 for x in up)
          and len(data(up[-1])["items"]) == 1, up[-1].text[:200])
    bad = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "1"},
                 files={"file": ("x.pdf", b"%PDF-1.4 hello", "application/pdf")})
    check("marketer: only pictures are accepted", bad.status_code == 415, bad.text[:200])
    check("marketer: /me counts the pictures", data(c.get(f"{USERS}/partners/me", headers=PH)).get("documents") == 1)
    r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json={})
    check("control: approval asks for the bank typed by hand", r.status_code == 422, r.text[:200])
    r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE)
    code = (data(r) or {}).get("code")
    check("control: approve gives a permanent code", r.status_code == 200 and bool(code), r.text[:300])
    got = data(r) or {}
    check("control: typed bank + agreement date kept", (got.get("bank") or {}).get("name") == "بنك التضامن"
          and got.get("agreement_expires_on") == "2028-01-31", r.text[:300])
    doc = c.get(f"{CONTROL}/partners/{pid}/documents/1", headers=H)
    check("control: the agreement picture opens any time", doc.status_code == 200 and doc.content == jpg)
    det = data(c.get(f"{CONTROL}/partners/{pid}", headers=H)) or {}
    check("control: marketer file lists the document + USD bank", len(det.get("documents") or []) == 1
          and det.get("currencies") == ["USD"], json.dumps(det)[:300])
    late = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "1"},
                  files={"file": ("a.jpg", jpg, "image/jpeg")})
    check("marketer: documents are frozen after the decision", late.status_code == 409)
    r2 = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json={})
    check("control: approving again keeps the same code", (data(r2) or {}).get("code") == code, r2.text[:200])
    me = data(c.get(f"{USERS}/partners/me", headers=PH))
    check("marketer: approved, code shown", me["partner"]["status"] == "approved" and me["partner"]["code"] == code)

    # ── customers (copy's own accounts, no subscription, no pending request) ──
    rows = sql("SELECT u.id, u.organization_id FROM users u JOIN organizations o ON o.id=u.organization_id "
               "WHERE u.role='owner' AND u.status='active' AND (u.tokens_valid_after IS NULL OR u.tokens_valid_after < now() - interval '1 minute') "
               "AND EXISTS (SELECT 1 FROM user_sessions us WHERE us.user_id=u.id AND us.is_active) AND NOT EXISTS (SELECT 1 FROM subscription_requests s "
               "WHERE s.organization_id=o.id AND s.status='pending') ORDER BY u.created_at DESC LIMIT 25")
    png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
    reqs = []
    bad_done = False
    for user_id, org_id in rows:
        T = {"Authorization": "Bearer " + user_token(user_id, org_id)}
        if not bad_done:
            r = c.post(f"{USERS}/subscription/subscribe", headers=T, data={"plan_id": "2", "period": "yearly",
                       "currency": "USD", "amount": "50", "partner_code": "FYZZZZZZ"},
                       files={"proof_images": ("r.png", png, "image/png")})
            if r.status_code == 400 and ("مسوق" in r.text or "partner" in r.text.lower()):
                check("customer: unknown marketer code refused before anything is saved", True)
                bad_done = True
            elif r.status_code == 400:
                continue  # this account cannot buy that plan; try the next one
            chk = c.get(f"{USERS}/partners/codes/{code.lower()}/check", headers=T)
            check("customer: code check (any letter case)", chk.status_code == 200 and (data(chk) or {}).get("valid"),
                  chk.text[:200])
        r = c.post(f"{USERS}/subscription/subscribe", headers=T, data={"plan_id": "2", "period": "yearly",
                   "currency": "USD", "amount": "50", "partner_code": f" {code.lower()} "},
                   files={"proof_images": ("r.png", png, "image/png")})
        if r.status_code != 200:
            continue
        req_id = sql(f"SELECT id FROM subscription_requests WHERE organization_id='{org_id}' AND status='pending' "
                     f"ORDER BY created_at DESC LIMIT 1")[0][0]
        reqs.append((req_id, user_id, org_id))
        if len(reqs) == 2:
            break
    check("customers: two bank-receipt requests with the code", len(reqs) == 2, f"{len(reqs)} of 2")
    if len(reqs) < 2:
        return summary()
    ops = data(c.get(f"{USERS}/partners/operations", headers=PH)) or {}
    items = ops.get("items") or []
    check("marketer: both operations under review", sum(1 for i in items if i["status"] == "pending_review") == 2,
          json.dumps(items, ensure_ascii=False)[:300])
    refs = [i["ref_no"] for i in items]
    check("operations: unique MK- numbers", len(set(refs)) == 2 and all(x.startswith("MK-") for x in refs))
    notes = data(c.get(f"{USERS}/partners/notifications", headers=PH)) or {}
    kinds = [n["kind"] for n in notes.get("items") or []]
    check("marketer: «under review» notices", kinds.count("referral_pending") == 2, str(kinds))

    # ── staff approves one, rejects the other with a reason ──
    a_id, r_id = reqs[0][0], reqs[1][0]
    personal_plan = sql("SELECT id FROM plans WHERE name='باقة شخصية' LIMIT 1")[0][0]
    bank = sql("SELECT id FROM platform_bank_accounts WHERE is_active IS NOT FALSE AND "
               "(currency='USD' OR currencies::text LIKE '%\"USD\"%') ORDER BY is_system NULLS FIRST LIMIT 1")[0][0]
    r = c.put(f"{CONTROL}/fyona/admin/subscription-requests/{a_id}/approve", headers=H,
              json={"amount": 50, "currency": "USD", "plan_id": personal_plan, "bank_account_id": bank, "actor": "اختبار E2E"})
    check("control: subscription approved", r.status_code == 200, r.text[:300])
    reason = "صورة السند غير واضحة"
    r = c.put(f"{CONTROL}/fyona/admin/subscription-requests/{r_id}/reject", headers=H, json={"reason": reason})
    check("control: subscription rejected", r.status_code == 200, r.text[:300])
    items = (data(c.get(f"{USERS}/partners/operations", headers=PH)) or {}).get("items") or []
    by = {i["source_ref"] if "source_ref" in i else i["ref_no"]: i for i in items}
    approved = [i for i in items if i["status"] == "approved"]
    rejected = [i for i in items if i["status"] == "rejected"]
    check("marketer: commission approved (10% of 50 USD = 5.00)",
          len(approved) == 1 and approved[0]["commission"] == "5.00", json.dumps(items, ensure_ascii=False)[:400])
    check("marketer: rejection shows the admin's reason", len(rejected) == 1 and rejected[0].get("reject_reason") == reason)
    # replay: approving the same request again must not pay twice
    c.put(f"{CONTROL}/fyona/admin/subscription-requests/{a_id}/approve", headers=H, json={"amount": 50, "currency": "USD", "plan_id": personal_plan, "bank_account_id": bank})
    bal = data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]
    check("no double commission on a repeated approval", float(bal["usd"]["earned"]) == 5.0, json.dumps(bal)[:300])
    led = sql(f"SELECT count(*) FROM partner_ledger WHERE partner_id='{pid}' AND entry_type='commission'")[0][0]
    check("ledger: exactly one commission row", led == "1", led)
    found = data(c.get(f"{CONTROL}/partners/operations", headers=H, params={"q": approved[0]["ref_no"]}))
    check("control: operation searchable by its number", any(i["ref_no"] == approved[0]["ref_no"]
                                                             for i in (found or {}).get("items") or []))

    # ── payouts ──
    cfg = data(c.get(f"{CONTROL}/partners/settings", headers=H))
    old_min = cfg["min_payout_usd"]
    # This marketer's own limit (the programme default stays as it is).
    r = c.put(f"{CONTROL}/partners/{pid}/settings", headers=H, json={
        "min_payout_usd": 2, "bank_name": "بنك الكريمي", "account_no": "777000111", "holder_name": "اختبار E2E"})
    got = data(r) or {}
    check("control: this marketer's payout limit = 2 USD", r.status_code == 200
          and float(got.get("balances", {}).get("min_payout_usd") or 0) == 2.0, r.text[:300])
    check("control: programme default unchanged", float(data(c.get(f"{CONTROL}/partners/settings", headers=H))["min_payout_usd"]) == float(old_min))
    try:
        acc = data(c.get(f"{USERS}/partners/accounts", headers=PH)) or {}
        check("marketer: his one bank is the typed «بنك الكريمي» 777000111",
              (acc.get("bank") or {}).get("name") == "بنك الكريمي" and acc["bank"]["account_no"] == "777000111", json.dumps(acc))
        check("marketer: the commission currency joined his bank by itself", "USD" in (acc.get("currencies") or []), json.dumps(acc))
        check("marketer: cannot add a currency by hand (owner 17-12)",
              c.post(f"{USERS}/partners/wallets", headers=PH, json={"currency": "SAR"}).status_code in (404, 405))
        dc = c.put(f"{USERS}/partners/me/display-currency", headers=PH, json={"currency": "SAR"})
        check("marketer: totals only in a currency of his bank", dc.status_code == 400, dc.text[:200])
        dc = c.put(f"{USERS}/partners/me/display-currency", headers=PH, json={"currency": "USD"})
        disp = (data(dc) or {}).get("balances", {}).get("display") or {}
        check("marketer: totals in his chosen currency (USD)", dc.status_code == 200 and disp.get("currency") == "USD"
              and float(disp.get("earned") or 0) > 0, dc.text[:300])
        r = c.put(f"{CONTROL}/partners/{pid}/settings", headers=H, json={"rate_mobile": 20, "rate_desktop": 7})
        rates = (data(c.get(f"{USERS}/partners/me", headers=PH)) or {}).get("rates") or {}
        check("control: this marketer's phone 20% / computer 7%", r.status_code == 200
              and float(rates.get("mobile", 0)) == 20 and float(rates.get("desktop", 0)) == 7, json.dumps(rates))
        c.put(f"{CONTROL}/partners/{pid}/settings", headers=H, json={"rate_mobile": -1, "rate_desktop": -1})
        rates = (data(c.get(f"{USERS}/partners/me", headers=PH)) or {}).get("rates") or {}
        check("control: back to the programme rates", float(rates.get("mobile", 0)) == float(cfg["rates"]["mobile"]["business"]), json.dumps(rates))
        acc = {"id": None}
        big = c.post(f"{USERS}/partners/payouts", headers=PH, json={"amount_usd": "6", 
                     "idem_key": "e2e-" + run + "-big"})
        check("payout above the available balance refused", big.status_code >= 400, big.text[:200])
        idem = "e2e-" + run + "-1"
        p1 = c.post(f"{USERS}/partners/payouts", headers=PH, json={"amount_usd": "3", "idem_key": idem})
        p1b = c.post(f"{USERS}/partners/payouts", headers=PH, json={"amount_usd": "3", "idem_key": idem})
        po = data(p1)
        check("payout requested (PO- number)", p1.status_code == 200 and po["ref_no"].startswith("PO-"), p1.text[:300])
        check("same request sent twice = one payout", data(p1b)["id"] == po["id"])
        bal = data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["usd"]
        check("requested amount is held (available 2.00, held 3.00)",
              float(bal["available"]) == 2.0 and float(bal["held"]) == 3.0, json.dumps(bal))
        # control alert (job every 8 s)
        alert = None
        for _ in range(30):
            rows_a = sqlite3.connect(CONTROL_DB).execute(
                "SELECT title, sound FROM alerts WHERE link=?", (f"partner_payout:{po['id']}",)).fetchall()
            if rows_a:
                alert = rows_a[0]
                break
            time.sleep(1)
        check("control: instant payout alert with its own payout sound", alert is not None and alert[1] == "payout", str(alert))
        r = c.post(f"{CONTROL}/partners/payouts/{po['id']}/reject", headers=H, json={"reason": "الحساب غير مكتمل"})
        check("control: payout rejected", r.status_code == 200, r.text[:200])
        bal = data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["usd"]
        check("rejected payout released back (available 5.00)", float(bal["available"]) == 5.0 and float(bal["held"]) == 0,
              json.dumps(bal))
        p2 = data(c.post(f"{USERS}/partners/payouts", headers=PH, json={"amount_usd": "4",
                         "idem_key": "e2e-" + run + "-2"}))
        check("control: payout approve", c.post(f"{CONTROL}/partners/payouts/{p2['id']}/approve", headers=H).status_code == 200)
        receipt = b"\x89PNG\r\n\x1a\n" + secrets.token_bytes(64)
        r = c.post(f"{CONTROL}/partners/payouts/{p2['id']}/paid", headers=H, json={
            "receipt_b64": base64.b64encode(receipt).decode(), "filename": "سند.png", "content_type": "image/png",
            "note": "حوالة رقم 123"})
        check("control: transfer receipt uploaded, payout paid", r.status_code == 200 and data(r)["status"] == "paid", r.text[:300])
        got = c.get(f"{USERS}/partners/payouts/{p2['id']}/receipt", headers=PH)
        check("marketer: receives the exact receipt picture", got.status_code == 200 and got.content == receipt)
        bal = data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["usd"]
        check("after payment: paid 4.00, available 1.00, held 0",
              float(bal["paid"]) == 4.0 and float(bal["available"]) == 1.0 and float(bal["held"]) == 0, json.dumps(bal))
        kinds = [n["kind"] for n in (data(c.get(f"{USERS}/partners/notifications", headers=PH)) or {}).get("items") or []]
        for k in ("referral_approved", "referral_rejected", "payout_rejected", "payout_approved", "payout_paid"):
            check(f"marketer notice: {k}", k in kinds, str(kinds))
        aud = sqlite3.connect(CONTROL_DB).execute(
            "SELECT action FROM audit WHERE action LIKE 'partners.%' AND ts > ?", (time.time() - 900,)).fetchall()
        acts = {a[0] for a in aud}
        check("control: audit log has every decision", {"partners.approve", "partners.partner_settings",
              "partners.payout.reject", "partners.payout.approve", "partners.payout.paid"} <= acts, str(acts))
        rep = data(c.get(f"{USERS}/partners/report", headers=PH, params={
            "from": (datetime.now(timezone.utc) - timedelta(days=1)).date().isoformat(),
            "to": datetime.now(timezone.utc).date().isoformat()}))
        check("marketer: report between two dates", rep is not None and "totals" in json.dumps(rep), json.dumps(rep)[:200])
        cust = data(c.get(f"{USERS}/partners/customers", headers=PH, params={"product": "mobile"}))
        check("marketer: mobile customers list", len((cust or {}).get("items") or []) >= 1, json.dumps(cust)[:200])
        # ── reward (owner 17-12): found by number, paid in one of his currencies ──
        lk = data(c.get(f"{CONTROL}/partners/lookup", headers=H, params={"q": phone[-9:]})) or {}
        hit = [i for i in lk.get("items") or [] if i["id"] == pid]
        check("control: marketer found by his number with his currencies", bool(hit) and hit[0]["currencies"] == ["USD"],
              json.dumps(lk)[:300])
        before = float(data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["usd"]["available"])
        g = c.post(f"{CONTROL}/partners/{pid}/gift", headers=H, json={"amount": 3, "currency": "USD",
                   "message": "شكراً لجهودك", "idem_key": "e2e-gift-" + run})
        g2 = c.post(f"{CONTROL}/partners/{pid}/gift", headers=H, json={"amount": 3, "currency": "USD",
                    "message": "شكراً لجهودك", "idem_key": "e2e-gift-" + run})
        after = float(data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["usd"]["available"])
        check("control: reward added once (+3 USD)", g.status_code == 200 and g2.status_code == 200
              and abs(after - before - 3) < 0.001, f"{before} → {after} {g.text[:200]}")
        check("control: reward refused in a currency outside his bank",
              c.post(f"{CONTROL}/partners/{pid}/gift", headers=H, json={"amount": 1, "currency": "SAR",
                     "idem_key": "e2e-gift-x-" + run}).status_code == 400)
        notes = data(c.get(f"{USERS}/partners/notifications", headers=PH)) or {}
        gift_note = [n for n in notes.get("items") or [] if n.get("kind") == "gift"]
        check("marketer: reward notification with the thanks note", bool(gift_note)
              and "شكراً لجهودك" in gift_note[0].get("body", ""), json.dumps(notes)[:300])
    finally:
        pass

    # ── agreement end date: a week left → last reminder to admin + marketer (owner 17-12) ──
    soon = (datetime.now(timezone.utc) + timedelta(days=6)).date().isoformat()
    r = c.put(f"{CONTROL}/partners/{pid}/settings", headers=H, json={"agreement_expires_on": soon})
    check("control: agreement date updated", r.status_code == 200 and data(r)["partner"]["agreement_expires_on"] == soon, r.text[:200])
    t_end = time.time() + 150
    note = alert = None
    while time.time() < t_end and not (note and alert):
        time.sleep(8)
        items = (data(c.get(f"{USERS}/partners/notifications", headers=PH)) or {}).get("items") or []
        note = note or next((n for n in items if n.get("kind") == "contract_expiring"), None)
        alert = alert or sqlite3.connect(CONTROL_DB).execute(
            "SELECT title FROM alerts WHERE link=? AND kind='partner_contract'", (f"partner:{pid}",)).fetchone()
    check("marketer: told to visit the company to renew", bool(note) and "تجديد" in (note or {}).get("body", ""), str(note))
    check("control: last agreement reminder for the administration", bool(alert) and "تنبيه أخير" in alert[0], str(alert))
    time.sleep(6)
    pushes = sqlite3.connect(CONTROL_DB).execute(
        "SELECT COUNT(*), SUM(sent_at IS NOT NULL AND (error IS NULL OR error='device removed')), SUM(error IS NULL AND sent_at IS NOT NULL) "
        "FROM outbox WHERE channel='fcm' AND ts > ?", (time.time() - 900,)).fetchone()
    check("control: admin pushes really sent (FCM)", pushes[0] > 0 and pushes[0] == pushes[1] and pushes[2] > 0, str(pushes))

    # ── suspension ──
    r = c.post(f"{CONTROL}/partners/{pid}/suspend", headers=H, json={"reason": "اختبار الإيقاف"})
    check("control: marketer suspended", r.status_code == 200, r.text[:200])
    check("suspended marketer is signed out", c.get(f"{USERS}/partners/me", headers=PH).status_code == 401)
    r = c.post(f"{USERS}/partners/auth/login", json={"phone": phone, "password": ppw})
    check("suspended marketer cannot sign in", r.status_code in (401, 403), r.text[:200])
    T = {"Authorization": "Bearer " + user_token(reqs[0][1], reqs[0][2])}
    chk = data(c.get(f"{USERS}/partners/codes/{code}/check", headers=T)) or {}
    check("a suspended marketer's code is not accepted", not chk.get("valid"), json.dumps(chk))
    c.post(f"{CONTROL}/partners/{pid}/reactivate", headers=H, json={})
    # test staff removed from the copy
    db = sqlite3.connect(CONTROL_DB)
    db.execute("DELETE FROM staff WHERE username IN ('e2e.partners','e2e.viewer')")
    db.execute("DELETE FROM sessions WHERE staff_id NOT IN (SELECT id FROM staff)")
    db.commit()
    return summary()


def summary() -> int:
    bad = [r for r in results if not r[1]]
    print(f"\n{len(results) - len(bad)}/{len(results)} passed")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
