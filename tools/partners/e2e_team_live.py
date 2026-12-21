"""FYONA Partners teams — live end-to-end run on the DEVELOPMENT copies only
(owner 21-12-2026). Same servers and rules as e2e_live.py.

Admin opens two team levels in control → a leader is approved → two new
marketers type his number / his code while they wait → control approves them
→ the leader's team is 2, his level and rates rise, he is told → the leader
sets one member to keep 96 % → a customer subscribes with the member's code
→ control approves → the member gets 96 % of his commission, the leader 4 %
as «عمولة من العضو … في فريقك», opened with its details → read-only staff
cannot change levels → a member of a member (network) → levels removed.

  python3 tools/partners/e2e_team_live.py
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

import base64  # noqa: E402
import json  # noqa: E402
import secrets  # noqa: E402
import sqlite3  # noqa: E402
import uuid  # noqa: E402

import bcrypt  # noqa: E402
import httpx  # noqa: E402

import e2e_live as E  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data
JPG = b"\xff\xd8\xff\xe0" + secrets.token_bytes(600) + b"\xff\xd9"
APPROVE = {"bank_name": "بنك التضامن", "account_no": "500600", "agreement_expires_on": "2028-01-31"}


def new_marketer(c, run: str, label: str):
    phone = "+96771" + str(secrets.randbelow(10 ** 7)).zfill(7)
    pw = "Partner-" + secrets.token_urlsafe(8)
    pid = str(uuid.uuid4())
    hashed = bcrypt.hashpw(pw.encode(), bcrypt.gensalt()).decode()
    sql(f"INSERT INTO partners(id, full_name, phone_e164, password_hash, status, locale, token_version, created_at) "
        f"VALUES('{pid}', 'اختبار E2E {label} {run}', '{phone}', '{hashed}', 'pending', 'ar', 1, now())")
    r = c.post(f"{USERS}/partners/auth/login", json={"phone": phone, "password": pw})
    assert r.status_code == 200, r.text
    return pid, phone, {"Authorization": "Bearer " + data(r)["access_token"]}


def approve(c, H, pid, PH):
    for slot in ("1", "2"):          # the agreement is two pictures (owner 21-12b)
        up = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": slot}, files={"file": ("a.jpg", JPG, "image/jpeg")})
        assert up.status_code == 200, up.text
    r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE)
    assert r.status_code == 200, r.text
    return data(r)["code"]


def main() -> int:
    c = httpx.Client(timeout=30)
    run = secrets.token_hex(3)
    u, pw = E.staff("e2e.team", ["partners:read", "partners:update", "partners:settings", "partners:payout",
                                 "subscription_requests:read", "subscription_requests:update"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    v, vpw = E.staff("e2e.teamview", ["partners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}

    before = data(c.get(f"{CONTROL}/partners/settings", headers=H))
    base_m = float(before["rates"]["mobile"]["personal"])
    tiers = [{"members": 2, "rate_mobile": base_m + 2, "rate_desktop": 21}, {"members": 3, "rate_mobile": base_m + 4, "rate_desktop": 28}]
    try:
        # ── admin: team levels ──
        r = c.put(f"{CONTROL}/partners/settings", headers=HV, json={"team_tiers": tiers})
        check("control: read-only staff cannot change team levels", r.status_code == 403, r.text[:200])
        r = c.put(f"{CONTROL}/partners/settings", headers=H, json={"team_tiers": [{"members": 0, "rate_mobile": 5, "rate_desktop": 5}]})
        check("control: a level of zero members is refused", r.status_code == 422, r.text[:200])
        r = c.put(f"{CONTROL}/partners/settings", headers=H, json={"team_tiers": list(reversed(tiers))})
        got = (data(r) or {}).get("team_tiers") or []
        check("control: two team levels saved, smallest team first", r.status_code == 200 and [t["members"] for t in got] == [2, 3], r.text[:300])

        # ── leader ──
        lid, lphone, LH = new_marketer(c, run, "قائد")
        lcode = approve(c, H, lid, LH)
        t = data(c.get(f"{USERS}/partners/team", headers=LH))
        check("leader: empty team, levels shown as the admin set them",
              t["size"] == 0 and [x["members"] for x in t["tiers"]] == [2, 3] and t["current_tier"] is None
              and t["next_tier"] == 2 and t["invite"]["code"] == lcode, json.dumps(t, ensure_ascii=False)[:400])

        # ── two new marketers type the leader's number / code while waiting ──
        aid, aphone, AH = new_marketer(c, run, "عضو أ")
        bid, _bphone, BH = new_marketer(c, run, "عضو ب")
        r = c.put(f"{USERS}/partners/me/sponsor", headers=AH, json={"ref": "FYZZZZZZ"})
        check("sign-up: an unknown marketer number is refused", r.status_code == 404 and "sponsor_not_found" in r.text, r.text[:200])
        r = c.put(f"{USERS}/partners/me/sponsor", headers=AH, json={"ref": lphone[4:]})     # local number
        check("sign-up: joins by the leader's phone number", r.status_code == 200 and data(r)["sponsor"]["code"] == lcode, r.text[:200])
        r = c.put(f"{USERS}/partners/me/sponsor", headers=BH, json={"ref": f" {lcode.lower()} "})
        check("sign-up: joins by the leader's code", r.status_code == 200 and data(r)["sponsor"]["code"] == lcode, r.text[:200])
        me = data(c.get(f"{USERS}/partners/me", headers=AH))
        check("sign-up: /me shows whose team he will join", (me.get("sponsor") or {}).get("code") == lcode, json.dumps(me, ensure_ascii=False)[:300])
        t = data(c.get(f"{USERS}/partners/team", headers=LH))
        check("leader: waiting members do not count yet", t["size"] == 0 and t["waiting"] == 2, json.dumps(t)[:200])
        det = data(c.get(f"{CONTROL}/partners/{aid}", headers=H))
        check("control: the pending marketer's file shows who brought him", ((det.get("team") or {}).get("leader") or {}).get("id") == lid,
              json.dumps(det.get("team"), ensure_ascii=False))

        acode = approve(c, H, aid, AH)
        r = c.put(f"{USERS}/partners/me/sponsor", headers=AH, json={"ref": ""})
        check("member: the number cannot be changed after approval", r.status_code == 409, r.text[:200])
        t = data(c.get(f"{USERS}/partners/team", headers=LH))
        check("leader: one member, no level yet", t["size"] == 1 and t["current_tier"] is None and float(t["rates"]["mobile"]) == base_m, json.dumps(t)[:300])
        approve(c, H, bid, BH)
        t = data(c.get(f"{USERS}/partners/team", headers=LH))
        check("leader: two members → level 2 reached, rates raised",
              t["size"] == 2 and t["current_tier"] == 2 and t["next_tier"] == 3 and float(t["rates"]["mobile"]) == base_m + 2
              and float(t["rates"]["desktop"]) == 21 and all(m["keep_mobile"] == "100" for m in t["members"]), json.dumps(t, ensure_ascii=False)[:400])
        me = data(c.get(f"{USERS}/partners/me", headers=LH))
        check("leader: /me carries the raised rate and the team size", float(me["rates"]["desktop"]) == 21 and me["team"]["size"] == 2, json.dumps(me.get("rates")))
        kinds = [n["kind"] for n in (data(c.get(f"{USERS}/partners/notifications", headers=LH)) or {}).get("items") or []]
        check("leader: told about each new member and the new level", kinds.count("team_joined") == 2 and kinds.count("team_level") == 1, str(kinds))
        teams = data(c.get(f"{CONTROL}/partners/teams", headers=HV))
        mine = [x for x in teams["teams"] if x["leader"]["id"] == lid]
        check("control: «الفريق» lists the team with its level", bool(mine) and mine[0]["size"] == 2 and (mine[0]["tier"] or {}).get("members") == 2
              and len(mine[0]["members"]) == 2, json.dumps(mine, ensure_ascii=False)[:300])

        # ── the leader decides what a member keeps ──
        r = c.put(f"{USERS}/partners/team/members/{aid}", headers=BH, json={"keep_mobile": 50})
        check("team: another marketer cannot touch the member", r.status_code == 404, r.text[:200])
        r = c.put(f"{USERS}/partners/team/members/{aid}", headers=LH, json={"keep_mobile": 101})
        check("team: more than 100 % refused", r.status_code == 422, r.text[:200])
        r = c.put(f"{USERS}/partners/team/members/{aid}", headers=LH, json={"keep_mobile": 96, "keep_desktop": 90})
        row = [m for m in (data(r) or {}).get("members", []) if m["id"] == aid]
        check("team: member keeps 96 % (phone) / 90 % (computer)", r.status_code == 200 and row and row[0]["keep_mobile"] == "96"
              and row[0]["keep_desktop"] == "90", r.text[:300])
        kinds = [n["kind"] for n in (data(c.get(f"{USERS}/partners/notifications", headers=AH)) or {}).get("items") or []]
        check("member: told that his share changed", "team_keep" in kinds, str(kinds))
        t = data(c.get(f"{USERS}/partners/team", headers=AH))
        check("member: sees his leader and what he keeps", (t.get("leader") or {}).get("code") == lcode and t["leader"]["keep_mobile"] == "96", json.dumps(t.get("leader"), ensure_ascii=False))

        # ── a customer subscribes with the MEMBER's code ──
        rows = sql("SELECT u.id, u.organization_id FROM users u JOIN organizations o ON o.id=u.organization_id "
                   "WHERE u.role='owner' AND u.status='active' AND (u.tokens_valid_after IS NULL OR u.tokens_valid_after < now() - interval '1 minute') "
                   "AND EXISTS (SELECT 1 FROM user_sessions us WHERE us.user_id=u.id AND us.is_active) AND NOT EXISTS (SELECT 1 FROM subscription_requests s "
                   "WHERE s.organization_id=o.id AND s.status='pending') ORDER BY u.created_at DESC LIMIT 25")
        png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
        req_id = None
        for user_id, org_id in rows:
            T = {"Authorization": "Bearer " + E.user_token(user_id, org_id)}
            r = c.post(f"{USERS}/subscription/subscribe", headers=T, data={"plan_id": "2", "period": "yearly", "currency": "USD",
                       "amount": "50", "partner_code": acode}, files={"proof_images": ("r.png", png, "image/png")})
            if r.status_code == 200:
                req_id = sql(f"SELECT id FROM subscription_requests WHERE organization_id='{org_id}' AND status='pending' "
                             f"ORDER BY created_at DESC LIMIT 1")[0][0]
                break
        if not check("customer: bank-receipt request with the member's code", req_id is not None):
            return E.summary()
        bal = data(c.get(f"{USERS}/partners/me", headers=AH))["balances"]["usd"]
        expect_c = round(50 * base_m / 100, 2)
        waiting_op = ((data(c.get(f"{USERS}/partners/operations", headers=AH)) or {}).get("items") or [{}])[0]
        check("member: «under review» shows what he will really receive (96 %)",
              abs(float(bal["pending"]) - float(waiting_op.get("gross_commission", 0)) * 0.96) < 0.006, json.dumps([bal, waiting_op])[:300])
        plan = sql("SELECT id FROM plans WHERE name='باقة شخصية' LIMIT 1")[0][0]
        bank = sql("SELECT id FROM platform_bank_accounts WHERE is_active IS NOT FALSE AND "
                   "(currency='USD' OR currencies::text LIKE '%\"USD\"%') ORDER BY is_system NULLS FIRST LIMIT 1")[0][0]
        r = c.put(f"{CONTROL}/fyona/admin/subscription-requests/{req_id}/approve", headers=H,
                  json={"amount": 50, "currency": "USD", "plan_id": plan, "bank_account_id": bank, "actor": "اختبار E2E"})
        check("control: subscription approved", r.status_code == 200, r.text[:300])
        c.put(f"{CONTROL}/fyona/admin/subscription-requests/{req_id}/approve", headers=H,
              json={"amount": 50, "currency": "USD", "plan_id": plan, "bank_account_id": bank, "actor": "اختبار E2E"})   # replay
        cut = round(expect_c * 0.04, 2)
        mb = data(c.get(f"{USERS}/partners/me", headers=AH))["balances"]["usd"]
        lb = data(c.get(f"{USERS}/partners/me", headers=LH))["balances"]["usd"]
        check(f"member: receives 96 % of his commission ({expect_c - cut:.2f} of {expect_c:.2f} USD)", abs(float(mb["available"]) - (expect_c - cut)) < 0.001, json.dumps(mb))
        check(f"leader: receives 4 % of the member's commission ({cut:.2f} USD), once", abs(float(lb["available"]) - cut) < 0.001, json.dumps(lb))
        led = sql(f"SELECT entry_type, amount::float FROM partner_ledger WHERE partner_id IN ('{aid}','{lid}') ORDER BY entry_type")
        check("ledger: commission, the member's cut and the leader's share — one row each",
              [x[0] for x in led] == ["commission", "team_cut", "team_share"], str(led))
        lops = (data(c.get(f"{USERS}/partners/operations", headers=LH)) or {}).get("items") or []
        team_ops = [o for o in lops if o.get("kind") == "team"]
        check("leader: the operation is listed as a commission from his member",
              len(team_ops) == 1 and abs(float(team_ops[0]["commission"]) - cut) < 0.001 and "عضو أ" in (team_ops[0].get("member_name") or "")
              and team_ops[0]["team_percent"] == "4", json.dumps(lops, ensure_ascii=False)[:400])
        notes = (data(c.get(f"{USERS}/partners/notifications", headers=LH)) or {}).get("items") or []
        share = [n for n in notes if n["kind"] == "team_share"]
        check("leader: «عمولة من العضو … في فريقك» notice with the money sound",
              len(share) == 1 and "عمولة من العضو" in share[0]["body"] and share[0]["sound"] == "money", json.dumps(share, ensure_ascii=False)[:300])
        if share:
            op = data(c.get(f"{USERS}/partners/operations/{share[0]['data']['referral_id']}", headers=LH))
            check("leader: tapping the notice opens the operation's details", (op or {}).get("kind") == "team"
                  and abs(float(op["gross_commission"]) - expect_c) < 0.001 and bool(op.get("customer_name")), json.dumps(op, ensure_ascii=False)[:300])
        mops = (data(c.get(f"{USERS}/partners/operations", headers=AH)) or {}).get("items") or []
        check("member: his operation shows gross, the leader's share and his net",
              len(mops) == 1 and mops[0]["kind"] == "own" and abs(float(mops[0]["commission"]) - (expect_c - cut)) < 0.001
              and abs(float(mops[0]["team_cut"]) - cut) < 0.001, json.dumps(mops, ensure_ascii=False)[:300])
        bops = (data(c.get(f"{USERS}/partners/operations", headers=BH)) or {}).get("items") or []
        check("another member sees nothing of it", bops == [], json.dumps(bops)[:200])
        t = data(c.get(f"{USERS}/partners/team", headers=LH))
        earned = [m for m in t["members"] if m["id"] == aid][0]["earned"]
        check("leader: the team page totals what the member brought him", earned == [{"currency": "USD", "amount": f"{cut:.2f}"}], json.dumps(earned))
        adm = data(c.get(f"{CONTROL}/partners/operations/{team_ops[0]['ref_no']}", headers=H)) if team_ops else {}
        check("control: the operation shows the full commission and the leader", abs(float(adm.get("commission", 0)) - expect_c) < 0.001
              and "قائد" in (adm.get("team_leader_name") or ""), json.dumps(adm, ensure_ascii=False)[:300])

        # ── one figure for all, and the network (a member's own member) ──
        r = c.put(f"{USERS}/partners/team/share", headers=LH, json={"keep_mobile": 100, "keep_desktop": 100})
        check("team: «100 % for everyone» applied at once", r.status_code == 200 and all(m["keep_mobile"] == "100" and m["keep_desktop"] == "100"
              for m in data(r)["members"]), r.text[:300])
        cid, _cphone, CH = new_marketer(c, run, "عضو العضو")
        r = c.put(f"{USERS}/partners/me/sponsor", headers=CH, json={"ref": acode})
        approve(c, H, cid, CH)
        ta = data(c.get(f"{USERS}/partners/team", headers=AH))
        tl = data(c.get(f"{USERS}/partners/team", headers=LH))
        check("network: the member has a team of his own; the leader's count is his direct members",
              ta["size"] == 1 and tl["size"] == 2 and [m for m in tl["members"] if m["id"] == aid][0]["team_size"] == 1,
              json.dumps([ta["size"], tl["size"]]))
        r = c.put(f"{CONTROL}/partners/{lid}/sponsor", headers=H, json={"ref": acode})
        check("control: a leader cannot be put under his own member", r.status_code == 400, r.text[:200])
        r = c.put(f"{CONTROL}/partners/{cid}/sponsor", headers=H, json={"ref": lcode})
        check("control: the administration moves a marketer to another team → level 3",
              r.status_code == 200 and data(c.get(f"{USERS}/partners/team", headers=LH))["current_tier"] == 3, r.text[:300])
        db = sqlite3.connect(E.CONTROL_DB)
        acts = {x[0] for x in db.execute("SELECT action FROM audit WHERE action IN ('partners.settings','partners.sponsor')")}
        db.close()
        check("control: audit log has the level change and the move", acts == {"partners.settings", "partners.sponsor"}, str(acts))
    finally:
        r = c.put(f"{CONTROL}/partners/settings", headers=H, json={"team_tiers": before.get("team_tiers") or []})
        check("control: team levels put back as they were", r.status_code == 200, r.text[:200])
        db = sqlite3.connect(E.CONTROL_DB)
        db.execute("DELETE FROM staff WHERE username IN ('e2e.team','e2e.teamview')")
        db.execute("DELETE FROM sessions WHERE staff_id NOT IN (SELECT id FROM staff)")
        db.commit()
        db.close()
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
