"""FYONA Partners areas, activation requests and deduction — live end-to-end
run on the DEVELOPMENT copies only (owner 21-12-2026). Same servers and
rules as e2e_live.py.

World lists without Israel → a new marketer chooses his country, governorate
and several areas → two pictures are needed for approval → the admin finds
him by the area filter → «طلب تفعيل نظام جديد» → he rejects it and passes it
to the marketer of the same area («منقول» / «منقول إليك») → accepted →
failed with a reason → the administration's failure notes and alert →
deduction above the balance leaves a debt that the next money covers.

  python3 tools/partners/e2e_leads_live.py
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

import json  # noqa: E402
import secrets  # noqa: E402
import sqlite3  # noqa: E402
import time  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
from e2e_team_live import APPROVE, JPG, new_marketer  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data


def main() -> int:
    c = httpx.Client(timeout=30)
    run = secrets.token_hex(3)
    u, pw = E.staff("e2e.leads", ["partners:read", "partners:update", "partners:settings", "partners:payout"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    v, vpw = E.staff("e2e.leadsview", ["partners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}
    try:
        # ── the world lists (public: asked before the marketer is approved) ──
        cs = data(c.get(f"{USERS}/partners/geo/countries"))["items"]
        codes = {x["code"] for x in cs}
        check("geo: every country of the world, with Palestine and never Israel",
              len(cs) >= 240 and "PS" in codes and "IL" not in codes and not any("إسرائيل" in x["ar"] for x in cs), str(len(cs)))
        check("geo: Israel cannot be opened", c.get(f"{USERS}/partners/geo/countries/IL").status_code == 404)
        ye = data(c.get(f"{USERS}/partners/geo/countries/YE"))["regions"]
        taiz = next(r for r in ye if r["id"] == "YE.25")
        aden = next(r for r in ye if r["id"] == "YE.02")
        check("geo: Yemen has its 22 governorates and their districts in Arabic",
              len(ye) == 22 and taiz["ar"] == "تعز" and len(taiz["areas"]) >= 20 and all(a["ar"] for a in taiz["areas"]), str(len(ye)))
        check("geo: the admin reads the same lists through control",
              len(data(c.get(f"{CONTROL}/partners/geo/countries", headers=H))["items"]) == len(cs)
              and data(c.get(f"{CONTROL}/partners/geo/countries/YE", headers=H))["regions"][0]["id"] == ye[0]["id"])
        a1, a2, a3 = (x["id"] for x in taiz["areas"][:3])

        # ── a new marketer: the location step, then two pictures ──
        # Owner 22-12b: one who only verified his number, and never goes on.
        nid, _nphone, _NH = new_marketer(c, run, "ناقص")
        pid, _phone, PH = new_marketer(c, run, "مناطق أ")

        def waiting():
            got = data(c.get(f"{CONTROL}/partners", headers=H, params={"status": "pending", "limit": 500}))
            return {x["id"] for x in got["items"]}

        def unfinished():
            got = data(c.get(f"{CONTROL}/partners", headers=H, params={"status": "incomplete", "limit": 500}))
            return {x["id"]: x for x in got["items"]}
        check("sign-up: the number alone is not a request to approve — «لم يكمل التسجيل»",
              pid not in waiting() and nid not in waiting() and unfinished().get(pid, {}).get("incomplete") is True and nid in unfinished())
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("sign-up: no location yet, no agreement page yet", not me.get("location") and me.get("agreement_pages") == 0, json.dumps(me, ensure_ascii=False)[:300])
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.25", "areas": []})
        check("location: at least one area is required", r.status_code == 422, r.text[:200])
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "IL", "region": "IL.01", "areas": ["1"]})
        check("location: Israel is refused", r.status_code == 422, r.text[:200])
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.25", "areas": [a1, a2, a3]})
        loc = (data(r) or {}).get("location") or {}
        check("location: country, governorate and THREE areas saved",
              r.status_code == 200 and loc["country"]["code"] == "YE" and loc["region"]["ar"] == "تعز" and len(loc["areas"]) == 3, r.text[:300])
        up = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "1"}, files={"file": ("a.jpg", JPG, "image/jpeg")})
        check("agreement: first picture uploaded", up.status_code == 200, up.text[:200])
        check("sign-up: his place and one page of two — still not a request", pid not in waiting() and pid in unfinished())
        sql(f"UPDATE partners SET created_at = '2026-12-22 00:00:01+00' WHERE id = '{pid}'")     # a sign-up under the two-picture rule
        r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE)
        check("control: one picture is not enough for a new sign-up", r.status_code in (400, 409, 422), r.text[:200])
        up = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "2"}, files={"file": ("b.jpg", JPG, "image/jpeg")})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("agreement: second picture uploaded → two pages", up.status_code == 200 and me.get("agreement_pages") == 2, str(me.get("agreement_pages")))
        # Owner 24-12b: on paper too, his identity document is part of the sign-up.
        check("sign-up: two pages but no identity picture — still not a request",
              me.get("identity") is False and pid not in waiting() and pid in unfinished())
        up = c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "3", "id_type": "جواز سفر"}, files={"file": ("id.jpg", JPG, "image/jpeg")})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("identity: its picture uploaded, the document's kind kept", up.status_code == 200 and me.get("identity") is True
              and me.get("agreement_pages") == 2, json.dumps(me)[:200])
        check("sign-up: «قيد الانتظار» on his screen → now it waits at the administration",
              pid in waiting() and pid not in unfinished() and nid not in waiting())
        t_end, ready = time.time() + 150, None
        while time.time() < t_end and not ready:
            time.sleep(6)
            ready = sqlite3.connect(E.CONTROL_DB).execute(
                "SELECT title, body, sound FROM alerts WHERE link=? AND kind='partner'", (f"partner:{pid}",)).fetchone()
        check("sign-up: the administration is told then — once, with the marketers' own sound",
              bool(ready) and "بانتظار الموافقة" in ready[0] and "رفع الاتفاقية" in ready[1] and ready[2] == "partner_new", str(ready))
        early = sqlite3.connect(E.CONTROL_DB).execute(
            "SELECT COUNT(*) FROM alerts WHERE link=? AND kind='partner'", (f"partner:{nid}",)).fetchone()[0]
        check("sign-up: no notice for the one who only verified his number", early == 0, str(early))
        r = c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE)
        check("control: approved with two pictures", r.status_code == 200 and data(r)["code"], r.text[:200])

        # the second marketer of the same area, a third of the same governorate, a fourth elsewhere
        def placed(label, region, areas):
            i, ph, h = new_marketer(c, run, label)
            rr = c.put(f"{USERS}/partners/me/location", headers=h, json={"country": "YE", "region": region, "areas": areas})
            assert rr.status_code == 200, rr.text
            for slot in ("3", "1", "2"):
                assert c.post(f"{USERS}/partners/me/documents", headers=h, data={"slot": slot},
                              files={"file": ("a.jpg", JPG, "image/jpeg")}).status_code == 200
            assert c.post(f"{CONTROL}/partners/{i}/approve", headers=H, json=APPROVE).status_code == 200
            return i, h
        bid, BH = placed("مناطق ب", "YE.25", [a1])
        gid, GH = placed("مناطق ج", "YE.25", [taiz["areas"][5]["id"]])
        fid, _FH = placed("مناطق د", "YE.02", [aden["areas"][0]["id"]])

        # ── admin: the marketer's file and the area filter ──
        det = data(c.get(f"{CONTROL}/partners/{pid}", headers=H))
        check("control: the marketer's file shows his country, governorate and areas",
              (det.get("location") or {}).get("region", {}).get("id") == "YE.25" and len(det["location"]["areas"]) == 3,
              json.dumps(det.get("location"), ensure_ascii=False)[:300])

        def ids(**q):
            return {x["id"] for x in data(c.get(f"{CONTROL}/partners", headers=H, params={**q, "limit": 200}))["items"]}
        mine = {pid, bid, gid, fid}
        check("filter: by area → only the marketers responsible for it", ids(country="YE", region="YE.25", area=a1) & mine == {pid, bid})
        check("filter: by governorate", ids(country="YE", region="YE.25") & mine == {pid, bid, gid})
        check("filter: by typing the area's name", ids(place=taiz["areas"][0]["ar"]) & mine >= {pid, bid} and fid not in ids(place=taiz["areas"][0]["ar"]))
        check("filter: by typing the governorate's name", ids(place="عدن") & mine == {fid})
        row = next(x for x in data(c.get(f"{CONTROL}/partners", headers=H, params={"area": a2, "limit": 200}))["items"] if x["id"] == pid)
        check("filter: each row carries the marketer's place", row["location"]["country"]["code"] == "YE" and len(row["location"]["areas"]) == 3)

        # ── «طلب جديد» from the requests section: the closest marketers by themselves (owner 22-12b) ──
        near = data(c.get(f"{CONTROL}/partners/leads/nearest", headers=H, params={"country": "YE", "region": "YE.25", "area": a1}))["items"]
        where = {x["id"]: (i, x["near"]) for i, x in enumerate(near)}
        check("nearest: who covers the merchant's area, then his governorate, then his country — never the unfinished",
              where[pid][1] == "area" and where[bid][1] == "area" and where[gid][1] == "region" and where[fid][1] == "country"
              and max(where[pid][0], where[bid][0]) < where[gid][0] < where[fid][0] and nid not in where
              and all(x["rank"] <= y["rank"] for x, y in zip(near, near[1:])), json.dumps({k: where.get(k) for k in (pid, bid, gid, fid)}))
        check("nearest: each one comes with his place and the requests in his hand",
              near[0]["location"]["region"]["id"] == "YE.25" and isinstance(near[0]["open_leads"], int))
        check("nearest: read-only staff may look", c.get(f"{CONTROL}/partners/leads/nearest", headers=HV, params={"country": "YE"}).status_code == 200)

        # ── «طلب تفعيل نظام جديد» ──
        lead_body = {"merchant_name": f"محل النور {run}", "merchant_phone": "+967771234567", "country": "YE", "region": "YE.25",
                     "area": a1, "address_note": "جوار الجامع", "system": "both", "idem_key": f"e2e-lead-{run}"}
        r = c.post(f"{CONTROL}/partners/{pid}/leads", headers=HV, json=lead_body)
        check("control: read-only staff cannot send a request", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/{pid}/leads", headers=H, json={**lead_body, "region": "YE.99"})
        check("control: an address outside the lists is refused", r.status_code == 422, r.text[:200])
        r = c.post(f"{CONTROL}/partners/{pid}/leads", headers=H, json=lead_body)
        lead = (data(r) or {}).get("lead") or data(r) or {}
        lid = lead.get("id")
        check("control: the request reaches the marketer", r.status_code == 200 and lead.get("ref_no", "").startswith("AR") and lead.get("status") == "new", r.text[:300])
        r2 = c.post(f"{CONTROL}/partners/{pid}/leads", headers=H, json=lead_body)
        check("control: a repeated tap sends it once", ((data(r2) or {}).get("lead") or data(r2)).get("id") == lid)
        notes = data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"]
        n = next((x for x in notes if x["kind"] == "lead_new"), None)
        check("marketer: told at once, with the request's sound", n is not None and n.get("sound") == "lead" and (n.get("data") or {}).get("lead_id") == lid,
              json.dumps(notes[:1], ensure_ascii=False)[:300])
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("marketer: the home button counts one new request", (me.get("leads") or {}).get("new") == 1, json.dumps(me.get("leads")))
        items = data(c.get(f"{USERS}/partners/leads", headers=PH))["items"]
        check("marketer: «طلبات التفعيل» lists it with the merchant's data",
              len(items) == 1 and items[0]["merchant_name"] == lead_body["merchant_name"] and "تعز" in items[0]["address_ar"]
              and items[0]["system_ar"] == "جوال وكمبيوتر", json.dumps(items, ensure_ascii=False)[:300])
        r = c.post(f"{USERS}/partners/leads/{lid}/status", headers=PH, json={"status": "done"})
        check("marketer: nothing before accepting", r.status_code == 409, r.text[:200])
        r = c.get(f"{USERS}/partners/leads/{lid}", headers=BH)
        check("another marketer cannot open it", r.status_code == 404, r.text[:200])

        # rejects → the marketers of the same area appear, the same area first
        cand = data(c.get(f"{USERS}/partners/leads/{lid}/candidates", headers=PH))["items"]
        cid_ = [x["id"] for x in cand]
        check("reject: the marketers of the same area, then of the governorate — never another governorate",
              # Marketers left by earlier runs share the area: the same-area
              # ones come first as a group, ours among them.
              cand[0]["same_area"] is True and bid in [x["id"] for x in cand if x["same_area"]]
              and all(x["same_area"] for x in cand[:cid_.index(bid) + 1])
              and gid in cid_ and fid not in cid_ and pid not in cid_, json.dumps(cid_))
        r = c.post(f"{USERS}/partners/leads/{lid}/transfer", headers=PH, json={"to": fid})
        check("reject: cannot be passed outside the area", r.status_code == 422, r.text[:200])
        r = c.post(f"{USERS}/partners/leads/{lid}/return", headers=PH, json={})
        check("reject: not back to the administration while a marketer covers the area", r.status_code == 409, r.text[:200])
        r = c.post(f"{USERS}/partners/leads/{lid}/transfer", headers=PH, json={"to": bid})
        check("reject: passed → «منقول» for the first marketer", r.status_code == 200 and data(r)["status"] == "transferred"
              and data(r)["to_partner"]["id"] == bid, r.text[:300])
        got = data(c.get(f"{USERS}/partners/leads/{lid}", headers=BH))
        check("second marketer: «منقول إليك» with the details and who passed it",
              got["status"] == "new" and got.get("transferred_to_me") is True and got["from_partner"]["id"] == pid
              and got["merchant_phone"] == "+967771234567", json.dumps(got, ensure_ascii=False)[:300])
        nb = data(c.get(f"{USERS}/partners/notifications", headers=BH))["items"]
        check("second marketer: told at once", any(x["kind"] == "lead_transfer" and x.get("sound") == "lead" for x in nb))
        r = c.post(f"{USERS}/partners/leads/{lid}/accept", headers=PH)
        check("first marketer can no longer act on it", r.status_code == 404, r.text[:200])
        mine_a = data(c.get(f"{USERS}/partners/leads", headers=PH))["items"]
        check("first marketer still sees it as «منقول»", len(mine_a) == 1 and mine_a[0]["status"] == "transferred")

        r = c.post(f"{USERS}/partners/leads/{lid}/accept", headers=BH)
        check("accept → «قيد التنفيذ»", r.status_code == 200 and data(r)["status"] == "in_progress", r.text[:200])
        r = c.post(f"{USERS}/partners/leads/{lid}/status", headers=BH, json={"status": "failed", "reason": " "})
        check("failed: the reason is required", r.status_code == 422, r.text[:200])
        r = c.post(f"{USERS}/partners/leads/{lid}/status", headers=BH, json={"status": "failed", "reason": "التاجر لا يرد على الهاتف"})
        check("failed with its reason → «فشل في التنفيذ»", r.status_code == 200 and data(r)["status"] == "failed", r.text[:200])

        # the administration: failure notes
        lst = data(c.get(f"{CONTROL}/partners", headers=H, params={"limit": 1}))
        check("control: the failure-notes button counts it", int(lst.get("failed_leads") or 0) >= 1, str(lst.get("failed_leads")))
        notes_ = data(c.get(f"{CONTROL}/partners/leads", headers=H, params={"notes": "true"}))
        mine_n = next((x for x in notes_["items"] if x["id"] == lid), None)
        check("control: «ملاحظات الفشل» shows the reason, the marketer and the transfer",
              mine_n is not None and mine_n["fail_reason"] == "التاجر لا يرد على الهاتف" and mine_n["partner"]["id"] == bid and mine_n["transfers"] == 1,
              json.dumps(mine_n, ensure_ascii=False)[:300])
        one = data(c.get(f"{CONTROL}/partners/leads/{lid}", headers=H))
        acts = [e["action"] for e in (one.get("events") or [])]
        check("control: the request's history is kept", acts[:1] == ["sent"] and {"transferred", "accepted", "failed"} <= set(acts), str(acts))

        def tab(name=None, **q):
            got = data(c.get(f"{CONTROL}/partners/leads", headers=H, params={**({"status": name} if name else {}), "limit": 300, **q}))
            return {x["id"] for x in got["items"]}, got.get("counts") or {}
        check("section: «لم تُنفّذ» and «المنقولة» list it, «الجارية» and «نُفّذت» do not",
              lid in tab("failed")[0] and lid in tab("transferred")[0] and lid not in tab("open")[0] and lid not in tab("done")[0])
        everything, n = tab()
        check("section: «الكل» lists it, and every filter carries its count",
              lid in everything and {"open", "new", "in_progress", "done", "failed", "returned", "transferred", "all"} <= set(n)
              and n["failed"] >= 1 and n["transferred"] >= 1 and n["all"] >= n["failed"], json.dumps(n))
        check("section: found by the merchant's name, hamza or not", tab(q=f"محل النور {run}")[0] == {lid} and tab(q=lead_body["merchant_phone"][-7:])[0] >= {lid})
        t_end, alert, steps = time.time() + 150, None, {}
        while time.time() < t_end and not (alert and len(steps) >= 2):
            time.sleep(6)
            db_ = sqlite3.connect(E.CONTROL_DB)
            alert = db_.execute(
                "SELECT title, sound FROM alerts WHERE ref=? AND kind='partner_lead'", (f"partner_lead:{lid}",)).fetchone()
            steps = {r_[0].split(":")[-1]: (r_[1], r_[2]) for r_ in db_.execute(
                "SELECT ref, title, body FROM alerts WHERE link=? AND kind='partner_lead' AND ref LIKE ?",
                (f"partner_lead:{lid}", f"partner_lead:{lid}:%"))}
            db_.close()
        check("section: the administration hears of each step — «نُقل» (from whom, to whom) and «وافق»",
              set(steps) >= {"transferred", "accepted"} and "نُقل" in steps["transferred"][0] and "وافق" in steps["accepted"][0]
              and "إلى" in steps["transferred"][1], json.dumps(steps, ensure_ascii=False)[:400])
        check("control: the failure alerts the administration at once, with its own sound",
              bool(alert) and "فشل" in alert[0] and alert[1] == "lead_note", str(alert))
        r = c.post(f"{CONTROL}/partners/leads/notes/seen", headers=H)
        after = data(c.get(f"{CONTROL}/partners", headers=H, params={"limit": 1}))
        check("control: opening the notes marks them read", r.status_code == 200 and int(after.get("failed_leads") or 0) == 0, str(after.get("failed_leads")))

        # a second request: accepted and done
        r = c.post(f"{CONTROL}/partners/{gid}/leads", headers=H, json={**lead_body, "area": None, "idem_key": f"e2e-lead2-{run}"})
        l2 = ((data(r) or {}).get("lead") or data(r))["id"]
        c.post(f"{USERS}/partners/leads/{l2}/accept", headers=GH)
        r = c.post(f"{USERS}/partners/leads/{l2}/status", headers=GH, json={"status": "done"})
        check("accepted → «تم التنفيذ»", r.status_code == 200 and data(r)["status"] == "done", r.text[:200])

        # ── deduction ──
        look = data(c.get(f"{CONTROL}/partners/lookup", headers=H, params={"q": f"مناطق أ {run}"}))["items"]
        check("deduct: found by typing his NAME, with his bank and each currency's balance",
              len(look) == 1 and look[0]["id"] == pid and look[0]["bank"]["name"] == APPROVE["bank_name"] and look[0]["balances"],
              json.dumps(look, ensure_ascii=False)[:300])
        cur = look[0]["balances"][0]["currency"]
        r = c.post(f"{CONTROL}/partners/{pid}/gift", headers=H, json={"amount": 20, "currency": cur, "message": "اختبار", "idem_key": f"e2e-g-{run}"})
        assert r.status_code == 200, r.text
        r = c.post(f"{CONTROL}/partners/{pid}/deduct", headers=HV, json={"amount": 5, "currency": cur, "idem_key": f"e2e-d0-{run}"})
        check("deduct: read-only staff cannot", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/{pid}/deduct", headers=H, json={"amount": 5, "currency": "ZZZ", "idem_key": f"e2e-d0-{run}"})
        check("deduct: only a currency of his bank", r.status_code == 400, r.text[:200])
        body = {"amount": 50, "currency": cur, "reason": "سلفة سابقة", "idem_key": f"e2e-d1-{run}"}
        r = c.post(f"{CONTROL}/partners/{pid}/deduct", headers=H, json=body)
        c.post(f"{CONTROL}/partners/{pid}/deduct", headers=H, json=body)          # the same tap again

        def avail():
            b = data(c.get(f"{USERS}/partners/me", headers=PH))["balances"]["currencies"]
            return float(next(x["available"] for x in b if x["currency"] == cur))
        check("deduct: taken at once, once; more than the balance → a debt (below zero)", r.status_code == 200 and avail() == -30.0, f"{r.text[:200]} {avail()}")
        nd = next((x for x in data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"] if x["kind"] == "deduction"), None)
        check("deduct: the marketer is told, with the reason and the debt", nd is not None and "سلفة سابقة" in nd["body"] and "مديونية" in nd["body"],
              json.dumps(nd, ensure_ascii=False)[:300])
        r = c.post(f"{CONTROL}/partners/{pid}/gift", headers=H, json={"amount": 45, "currency": cur, "message": "اختبار", "idem_key": f"e2e-g2-{run}"})
        check("deduct: the next money covers the debt first", r.status_code == 200 and avail() == 15.0, str(avail()))
        ded = data(c.get(f"{CONTROL}/partners/{pid}/deductions", headers=H))["items"]
        check("deduct: listed in the marketer's file", len(ded) == 1 and float(ded[0]["amount"]) == 50.0 and ded[0]["reason"] == "سلفة سابقة",
              json.dumps(ded, ensure_ascii=False)[:200])
        db = sqlite3.connect(E.CONTROL_DB)
        acts = {x[0] for x in db.execute("SELECT action FROM audit WHERE action IN ('partners.lead','partners.deduct')")}
        db.close()
        check("control: audit log has the request and the deduction", acts == {"partners.lead", "partners.deduct"}, str(acts))
    finally:
        db = sqlite3.connect(E.CONTROL_DB)
        db.execute("DELETE FROM staff WHERE username IN ('e2e.leads','e2e.leadsview')")
        db.execute("DELETE FROM sessions WHERE staff_id NOT IN (SELECT id FROM staff)")
        db.commit()
        db.close()
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
