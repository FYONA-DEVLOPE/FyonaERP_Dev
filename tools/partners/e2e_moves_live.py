"""FYONA Partners — every place, area change by approval, search from the
first letters, and deleting a marketer for good: live end-to-end run on the
DEVELOPMENT copies only (owner 22-12-2026). Same servers and rules as
e2e_live.py.

Amanat Al Asimah lists hundreds of places (paged, searched without hamza) →
a marketer chooses a quarter → his later change is only a request → the
admin is alerted, refuses with a note, then approves a second one → the
admin's one search box finds him by the first letters of «امانه» → the
filter's short lists hold only places with marketers → «حذف نهائي»: gone from
every list, signed out, his number signs up again from the start.

  python3 tools/partners/e2e_moves_live.py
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

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
from e2e_team_live import APPROVE, JPG, new_marketer  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data


def main() -> int:
    c = httpx.Client(timeout=30)
    run = secrets.token_hex(3)
    u, pw = E.staff("e2e.moves", ["partners:read", "partners:update", "partners:settings", "partners:payout"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    v, vpw = E.staff("e2e.movesview", ["partners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}
    try:
        # ── every place of a governorate ──
        ye = data(c.get(f"{USERS}/partners/geo/countries/YE"))["regions"]
        sanaa = next(r for r in ye if r["id"] == "YE.26")
        check("geo: Amanat Al Asimah keeps its ten districts and counts all its places",
              len(sanaa["areas"]) == 10 and sanaa["places"] >= 300, f"{len(sanaa['areas'])} {sanaa.get('places')}")
        p1 = data(c.get(f"{USERS}/partners/geo/regions/YE.26/areas", params={"limit": 50}))
        p2 = data(c.get(f"{USERS}/partners/geo/regions/YE.26/areas", params={"limit": 50, "offset": 50}))
        check("geo: its places come a page at a time, districts first",
              p1["total"] == sanaa["places"] and len(p1["items"]) == 50 and len(p2["items"]) == 50
              and [a["id"] for a in p1["items"][:10]] == [a["id"] for a in sanaa["areas"]]
              and not {a["id"] for a in p1["items"]} & {a["id"] for a in p2["items"]}, str(p1["total"]))
        found = {}
        for word in ("حده", "الحصبه", "شميله", "مذبح", "السنينه", "حزيز", "بيت بوس", "دار سلم", "الجراف", "نقم"):
            got = data(c.get(f"{USERS}/partners/geo/regions/YE.26/areas", params={"q": word}))
            found[word] = got["items"][0]["ar"] if got["items"] else None
        check("geo: the well-known quarters are found as people type them (no ة, no hamza)", all(found.values()),
              json.dumps(found, ensure_ascii=False))
        hadda = data(c.get(f"{USERS}/partners/geo/regions/YE.26/areas", params={"q": "حده"}))["items"][0]
        hasaba = data(c.get(f"{USERS}/partners/geo/regions/YE.26/areas", params={"q": "الحصبه"}))["items"][0]
        via = data(c.get(f"{CONTROL}/partners/geo/regions/YE.26/areas", headers=H, params={"q": "حده"}))
        check("geo: the admin searches the same places through control", via["items"][0]["id"] == hadda["id"], str(via)[:200])
        check("geo: no place of Israel", data(c.get(f"{USERS}/partners/geo/regions/IL.01/areas"))["total"] == 0)
        world = {cc: sum(r["places"] for r in data(c.get(f"{USERS}/partners/geo/countries/{cc}"))["regions"])
                 for cc in ("SA", "EG", "SY", "IQ", "PS", "TR", "FR", "US", "IN")}
        check("geo: the other countries list their places too", all(n >= 900 for n in world.values()), str(world))

        # ── first choice is his; a later change waits for the administration ──
        pid, phone, PH = new_marketer(c, run, "نقل")
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.26", "areas": [hadda["id"]]})
        d = data(r)
        check("location: the first choice (a quarter, not a district) is saved at once",
              r.status_code == 200 and d["pending"] is False and d["location"]["areas"][0]["ar"] == hadda["ar"], r.text[:300])
        for slot in ("1", "2"):
            assert c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": slot}, files={"file": ("a.jpg", JPG, "image/jpeg")}).status_code == 200
        assert c.post(f"{CONTROL}/partners/{pid}/approve", headers=H, json=APPROVE).status_code == 200
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.26", "areas": [hadda["id"]]})
        check("location: saving the same place is not a request", r.status_code == 409, r.text[:200])
        taiz = next(x for x in ye if x["id"] == "YE.25")
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.25", "areas": [taiz["areas"][0]["id"]]})
        d = data(r)
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("location: a later change is only a request — he stays where he is",
              r.status_code == 200 and d["pending"] is True and d["request"]["status"] == "pending"
              and me["location"]["region"]["id"] == "YE.26" and me["location_request"]["region"]["id"] == "YE.25", r.text[:300])
        rid = d["request"]["id"]
        lst = data(c.get(f"{CONTROL}/partners", headers=H, params={"status": "approved", "limit": 1}))
        reqs = data(c.get(f"{CONTROL}/partners/location-requests", headers=H))["items"]
        mine = next((x for x in reqs if x["id"] == rid), None)
        check("control: the request is listed with where he is and where he asks to be",
              lst["location_requests"] >= 1 and mine is not None and mine["partner"]["id"] == pid
              and mine["current"]["region"]["id"] == "YE.26" and mine["region"]["id"] == "YE.25", json.dumps(mine, ensure_ascii=False)[:300])
        det = data(c.get(f"{CONTROL}/partners/{pid}", headers=H))
        check("control: his file shows the waiting request", (det.get("location_request") or {}).get("id") == rid)
        r = c.post(f"{CONTROL}/partners/location-requests/{rid}/approve", headers=HV, json={})
        check("control: read-only staff cannot decide", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/location-requests/{rid}/reject", headers=H, json={"reason": "المنطقة مغطاة"})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        note = next((x for x in data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"] if x["kind"] == "location_rejected"), None)
        check("control: refused with a note → he stays, reads the note and is notified",
              r.status_code == 200 and me["location"]["region"]["id"] == "YE.26" and me["location_request"]["status"] == "rejected"
              and me["location_request"]["note"] == "المنطقة مغطاة" and note is not None and "المنطقة مغطاة" in note["body"], r.text[:300])
        r = c.post(f"{CONTROL}/partners/location-requests/{rid}/approve", headers=H, json={})
        check("control: a request is decided once", r.status_code == 409, r.text[:200])
        r = c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.26", "areas": [hadda["id"], hasaba["id"]]})
        rid2 = data(r)["request"]["id"]
        r = c.post(f"{CONTROL}/partners/location-requests/{rid2}/approve", headers=H, json={})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        okn = any(x["kind"] == "location_approved" for x in data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"])
        check("control: approved → his areas change at that moment and he is notified",
              r.status_code == 200 and {a["id"] for a in me["location"]["areas"]} == {hadda["id"], hasaba["id"]}
              and me["location_request"] is None and okn, r.text[:300])

        # ── the admin's one search box, from the first letters ──
        def ids(**q):
            return {x["id"] for x in data(c.get(f"{CONTROL}/partners", headers=H, params={"status": "approved", **q, "limit": 300}))["items"]}
        got = {w: pid in ids(q=w) for w in ("اما", "امانه", "امانه العاصمه", "أمانة العاصمة", "حده", "الحص", phone[-6:], f"نقل {run}")}
        check("search: first letters of the governorate / the quarter / the phone / the name find him, hamza or not",
              all(got.values()) and pid not in ids(q="حضرموت"), json.dumps(got, ensure_ascii=False))
        used = data(c.get(f"{CONTROL}/partners/geo/used", headers=H))["items"]
        y = next(x for x in used if x["code"] == "YE")
        s26 = next(x for x in y["regions"] if x["id"] == "YE.26")
        check("filter lists: only places that have marketers, with their counts",
              any(a["id"] == hadda["id"] and a["marketers"] >= 1 for a in s26["areas"]) and "FR" not in {x["code"] for x in used}, str(s26)[:300])
        check("filter: by the quarter itself", pid in ids(country="YE", region="YE.26", area=hasaba["id"]))

        # ── «حذف المسوق نهائياً» ──
        lead = c.post(f"{CONTROL}/partners/{pid}/leads", headers=H, json={
            "merchant_name": f"محل الحذف {run}", "merchant_phone": "+967771234567", "country": "YE", "region": "YE.26",
            "area": hadda["id"], "system": "mobile", "idem_key": f"e2e-del-{run}"})
        check("lead: a merchant in a quarter is sent to him", lead.status_code == 200, lead.text[:200])
        r = c.post(f"{CONTROL}/partners/{pid}/delete", headers=HV, json={})
        check("delete: read-only staff cannot", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/{pid}/delete", headers=H, json={})
        check("delete: done", r.status_code == 200 and data(r)["deleted"] is True, r.text[:200])
        everywhere = (pid in ids() or pid in ids(status="all") or pid in ids(q=phone[-6:])
                      or c.get(f"{CONTROL}/partners/{pid}", headers=H).status_code != 404
                      or any(x["id"] == pid for x in data(c.get(f"{CONTROL}/partners/lookup", headers=H, params={"q": phone[-7:]}))["items"])
                      or any((x.get("partner") or {}).get("id") == pid for x in data(c.get(f"{CONTROL}/partners/leads", headers=H, params={"limit": 300}))["items"]))
        check("delete: he is in no list — marketers, search, lookup, his file, activation requests", not everywhere)
        check("delete: his session is cut at once", c.get(f"{USERS}/partners/me", headers=PH).status_code == 401)
        check("delete: his old password no longer signs in",
              c.post(f"{USERS}/partners/auth/login", json={"phone": phone, "password": "Partner-x"}).status_code in (400, 401, 404))
        row = sql(f"SELECT status, deleted_phone FROM partners WHERE id = '{pid}'")
        docs = sql(f"SELECT count(*) FROM partner_documents WHERE partner_id = '{pid}'")
        check("delete: the row is kept hidden for the money records, his agreement is removed",
              row[0][0] == "deleted" and row[0][1] == phone and docs[0][0] == "0", f"{row} {docs}")
        again = sql(f"SELECT count(*) FROM partners WHERE phone_e164 = '{phone}'")
        check("delete: his number is free — he signs up again from the start", again[0][0] == "0", str(again))
        db = sqlite3.connect(E.CONTROL_DB)
        acts = {x[0] for x in db.execute("SELECT action FROM audit WHERE action IN ('partners.delete','partners.location_approve','partners.location_reject')")}
        db.close()
        check("control: audit log has the decisions and the deletion", acts == {"partners.delete", "partners.location_approve", "partners.location_reject"}, str(acts))
    finally:
        db = sqlite3.connect(E.CONTROL_DB)
        db.execute("DELETE FROM staff WHERE username IN ('e2e.moves','e2e.movesview')")
        db.execute("DELETE FROM sessions WHERE staff_id NOT IN (SELECT id FROM staff)")
        db.commit()
        db.close()
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
