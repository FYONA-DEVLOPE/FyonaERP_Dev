"""FYONA Partners — «مركز الإدارة والمراقبة» and the bank-change requests:
live end-to-end run on the DEVELOPMENT copies only (owner 24-12-2026). Same
servers and rules as e2e_live.py.

The administration writes a post, attaches a picture, a PDF and a video,
publishes it → every approved marketer has it (and only then) → a marketer
opens the files, comments, the administration answers → a marketer asks to
change his bank → refused with a reason, then approved: his bank changes on
both sides.

  python3 tools/partners/e2e_centre_live.py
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

import secrets  # noqa: E402
import sqlite3  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
from e2e_team_live import JPG, approve, new_marketer  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 200
PDF = b"%PDF-1.7\n" + b"0" * 5000
MP4 = b"\x00\x00\x00\x18ftypmp42" + b"0" * 300000


def main() -> int:
    c = httpx.Client(timeout=60)
    run = secrets.token_hex(3)
    u, pw = E.staff("e2e.centre", ["partners:read", "partners:money", "partners:approve", "partners:suspend", "partners:delete", "partners:operations", "partners:leads", "partners:payout", "partners:bank", "partners:notify", "partners:posts"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    v, vpw = E.staff("e2e.centreview", ["partners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}
    post_id, extra = None, []
    try:
        pid, phone, PH = new_marketer(c, run, "مركز")
        c.put(f"{USERS}/partners/me/location", headers=PH, json={"country": "YE", "region": "YE.25", "areas": [
            data(c.get(f"{USERS}/partners/geo/countries/YE"))["regions"][0]["areas"][0]["id"]]})
        r = c.get(f"{USERS}/partners/centre", headers=PH)
        check("centre: a marketer still waiting cannot open it", r.status_code == 403, r.text[:200])
        c.post(f"{USERS}/partners/me/documents", headers=PH, data={"slot": "3", "id_type": "ضمانة تجارية"}, files={"file": ("a.jpg", JPG, "image/jpeg")})
        approve(c, H, pid, PH)
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("identity: «ضمانة تجارية» is kept as his document", me["partner"]["id_type"] == "ضمانة تجارية", str(me["partner"].get("id_type")))
        seen0 = me.get("centre_unread", 0)

        # ── the administration writes, attaches, publishes ──
        r = c.post(f"{CONTROL}/partners/centre/posts", headers=HV, json={"kind": "plan", "title": "x"})
        check("control: read-only staff cannot write a post", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/centre/posts", headers=H, json={
            "kind": "plan", "title": f"خطة تجربة {run}", "body": "المرحلة الأولى: الزيارة.\n\nالمرحلة الثانية: المتابعة.",
            "link": "https://www.youtube.com/watch?v=abc", "comments_on": True, "pinned": False})
        d = data(r)
        post_id = d["post"]["id"]
        check("control: the post is saved as a draft", r.status_code == 200 and d["post"]["draft"] is True and d["sent"] == 0, r.text[:300])
        for name, blob, ctype in (("غلاف.png", PNG, "image/png"), ("الخطة.pdf", PDF, "application/pdf"), ("شرح.mp4", MP4, "video/mp4")):
            r = c.post(f"{CONTROL}/partners/centre/posts/{post_id}/files", headers=H, files={"file": (name, blob, ctype)}, data={"name": name})
            assert r.status_code == 200, r.text[:300]
        files = data(r)["post"]["files"]
        check("control: a picture, a PDF and a video are attached", [f["kind"] for f in files] == ["image", "pdf", "video"]
              and files[1]["name"] == "الخطة.pdf", str(files)[:300])
        r = c.post(f"{CONTROL}/partners/centre/posts/{post_id}/files", headers=H, files={"file": ("x.exe", b"MZ" + b"0" * 100, "application/octet-stream")})
        check("control: any other kind of file is refused", r.status_code == 415, r.text[:200])
        mine = [x for x in data(c.get(f"{USERS}/partners/centre", headers=PH))["items"] if x["id"] == post_id]
        check("centre: a draft is seen by nobody", mine == [])
        approved = int(sql("SELECT count(*) FROM partners WHERE status = 'approved'")[0][0])
        r = c.post(f"{CONTROL}/partners/centre/posts/{post_id}/publish", headers=H)
        d = data(r)
        check("control: publishing rings every approved marketer at once", r.status_code == 200 and d["sent"] == approved and d["post"]["draft"] is False,
              f"sent {d.get('sent')} of {approved}")
        check("control: a second publish rings nobody", data(c.post(f"{CONTROL}/partners/centre/posts/{post_id}/publish", headers=H))["sent"] == 0)
        notes = data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"]
        check("notifications: his ordinary list is untouched by the post", not any(f"خطة تجربة {run}" in (n["title"] + n["body"]) for n in notes))

        # ── the marketer reads it ──
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("home: the button counts what is new", me["centre_unread"] == seen0 + 1, str(me.get("centre_unread")))
        lst = data(c.get(f"{USERS}/partners/centre", headers=PH))
        mine = next(x for x in lst["items"] if x["id"] == post_id)
        check("centre: the post is there, marked new, with its details and files",
              mine["new"] is True and mine["kind_ar"] == "خطة تسويقية" and "المرحلة الثانية" in mine["body"]
              and len(mine["files"]) == 3 and mine["link"].startswith("https://") and len(lst["kinds"]) == 6, str(mine)[:300])
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("home: after opening the centre nothing is new", me["centre_unread"] == 0, str(me.get("centre_unread")))
        only = data(c.get(f"{USERS}/partners/centre", headers=PH, params={"kind": "news"}))["items"]
        check("centre: the kind filter", all(x["kind"] == "news" for x in only) and post_id not in {x["id"] for x in only})
        pdf = next(f for f in mine["files"] if f["kind"] == "pdf")
        r = c.get(f"{USERS}/partners/centre/posts/{post_id}/files/{pdf['id']}", headers=PH)
        check("centre: he opens the PDF", r.status_code == 200 and r.content == PDF and r.headers["content-type"] == "application/pdf", str(r.status_code))
        film = next(f for f in mine["files"] if f["kind"] == "video")
        tok = data(c.post(f"{USERS}/partners/centre/file-token", headers=PH))["token"]
        r = c.get(f"{USERS}/partners/centre/posts/{post_id}/files/{film['id']}", params={"t": tok}, headers={"Range": "bytes=0-99"})
        check("centre: the video plays with a short pass and in parts (seeking)", r.status_code == 206 and len(r.content) == 100
              and r.headers["content-type"] == "video/mp4", f"{r.status_code} {len(r.content)}")
        check("centre: no pass, no file", c.get(f"{USERS}/partners/centre/posts/{post_id}/files/{film['id']}").status_code == 401
              and c.get(f"{USERS}/partners/centre/posts/{post_id}/files/{film['id']}", params={"t": "x.y.z"}).status_code == 401)
        r = c.get(f"{CONTROL}/partners/centre/posts/{post_id}/files/{pdf['id']}", headers=H)
        check("control: the administration opens the file too", r.status_code == 200 and r.content == PDF, str(r.status_code))

        # ── the discussion ──
        r = c.post(f"{USERS}/partners/centre/posts/{post_id}/comments", headers=PH, json={"body": "  متى   نبدأ؟ "})
        check("discussion: he comments", r.status_code == 200 and data(r)["body"] == "متى نبدأ؟" and data(r)["mine"] is True, r.text[:200])
        r = c.post(f"{CONTROL}/partners/centre/posts/{post_id}/comments", headers=H, json={"body": "غداً بإذن الله"})
        got = data(c.get(f"{USERS}/partners/centre/posts/{post_id}", headers=PH))
        check("discussion: the administration answers and he reads it",
              r.status_code == 200 and [(x["admin"], x["body"]) for x in got["comments"]] == [(False, "متى نبدأ؟"), (True, "غداً بإذن الله")],
              str(got["comments"])[:300])
        r = c.put(f"{CONTROL}/partners/centre/posts/{post_id}", headers=H, json={
            "kind": "plan", "title": f"خطة تجربة {run}", "body": "محدّثة", "comments_on": False})
        r2 = c.post(f"{USERS}/partners/centre/posts/{post_id}/comments", headers=PH, json={"body": "تعليق آخر"})
        check("discussion: closed by the administration → no more comments", r.status_code == 200 and r2.status_code == 403, r2.text[:200])

        # ── templates and discussion centres (owner 25-12c) ──
        def make(**k):
            return data(c.post(f"{CONTROL}/partners/centre/posts", headers=H, json={"body": "", "comments_on": True, "publish": True, **k}))["post"]

        def act(pid_, **k):
            return c.post(f"{USERS}/partners/centre/posts/{pid_}/mark", headers=PH, json=k)

        here = {"country": "YE", "id": "YE.25", "ar": "صنعاء", "en": "Sanaa"}
        poll = make(kind="announcement", title=f"تصويت {run}", options={"template": "poll", "poll": {"question": "متى؟", "choices": [{"text": "صباحاً"}, {"text": "مساءً"}]}, "ack": True})
        extra.append(poll["id"])
        ids = [x["id"] for x in poll["options"]["poll"]["choices"]]
        r = act(poll["id"], kind="vote", value=ids[1])
        r2 = act(poll["id"], kind="ack")
        got = data(c.get(f"{USERS}/partners/centre/posts/{poll['id']}", headers=PH))["post"]
        ins = data(c.get(f"{CONTROL}/partners/centre/posts/{poll['id']}/insight", headers=H))["people"]
        me_in = next(x for x in ins if x["id"] == pid)
        check("templates: he votes and confirms he read; the administration sees who", r.status_code == 200 and r2.status_code == 200
              and got["votes"].get(ids[1]) == 1 and me_in["vote"] == [ids[1]] and me_in["ack"] is True and me_in["seen_at"], f"{r.text[:200]} {str(me_in)[:200]}")
        far = make(kind="room", title=f"مركز بعيد {run}", options={"regions": [{**here, "id": "YE.99"}]})
        room = make(kind="room", title=f"مركز {run}", options={"regions": [here], "rules": "الاحترام أولاً", "features": {"links": False}})
        extra += [far["id"], room["id"]]
        rooms = {x["id"] for x in data(c.get(f"{USERS}/partners/centre", headers=PH))["rooms"]}
        check("centres: he has the centre of his governorate only", room["id"] in rooms and far["id"] not in rooms
              and c.get(f"{USERS}/partners/centre/posts/{far['id']}", headers=PH).status_code == 404, str(rooms))
        say = lambda **k: c.post(f"{USERS}/partners/centre/posts/{room['id']}/comments", headers=PH, json=k)
        m1 = data(say(body="السلام عليكم"))
        r = say(body="شوفوا https://x.com")
        check("centres: a power switched off is refused with its reason", r.status_code in (400, 403, 422) and "الروابط" in r.text, r.text[:200])
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/comments", headers=H, json={"body": "وعليكم السلام", "reply_to": m1["id"]})
        r = c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/pictures", headers=H, files={"file": ("p.jpg", JPG, "image/jpeg")}, data={"body": "صورة"})
        got = data(c.get(f"{USERS}/partners/centre/posts/{room['id']}", headers=PH))["comments"]
        pic = got[-1].get("file") or {}
        check("centres: the administration answers his message and sends a picture he opens", r.status_code == 200 and got[1]["reply_to"] == m1["id"]
              and c.get(f"{USERS}/partners/centre/posts/{room['id']}/files/{pic.get('id')}", headers=PH).status_code == 200, str(got)[:300])
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/messages/{m1['id']}/pin", headers=H)
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/ban", headers=H, json={"partner_id": pid, "on": True})
        r = say(body="هل أستطيع؟")
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/ban", headers=H, json={"partner_id": pid, "on": False})
        r2 = say(body="رجعت")
        check("centres: silenced he cannot write, allowed again he can", r.status_code == 403 and r2.status_code == 200, f"{r.text[:150]} {r2.text[:150]}")
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/state", headers=H, json={"open": False})
        r = say(body="مغلق")
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/state", headers=H, json={"open": True})
        c.put(f"{CONTROL}/partners/centre/posts/{room['id']}", headers=H, json={"kind": "room", "title": room["title"], "body": "", "comments_on": True,
              "options": {**room["options"], "features": {**room["options"]["features"], "approval": True}}})
        m2 = data(say(body="تنتظر الموافقة"))
        c.post(f"{CONTROL}/partners/centre/posts/{room['id']}/messages/{m2['id']}/approve", headers=H)
        after = data(c.get(f"{USERS}/partners/centre/posts/{room['id']}", headers=PH))["comments"]
        check("centres: stopped at once, reopened, and a message shows after approval", r.status_code == 403 and m2["waiting"] is True
              and next(x for x in after if x["id"] == m2["id"])["waiting"] is False and any(x["pinned"] for x in after), r.text[:200])

        # ── the bank ──
        bank0 = data(c.get(f"{USERS}/partners/me", headers=PH))["partner"]["bank"]
        ask = {"holder_name": f"مستلم {run}", "bank_name": "بنك التجربة الجديد", "account_no": "9000 111", "reason": "أغلقت حسابي القديم"}
        r = c.post(f"{USERS}/partners/me/bank-request", headers=PH, json={**ask, "account_no": "رقم"})
        check("bank: a bad account number is refused", r.status_code == 422, r.text[:200])
        r = c.post(f"{USERS}/partners/me/bank-request", headers=PH, json=ask)
        rid = data(r)["request"]["id"]
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("bank: the request waits — his bank is unchanged",
              r.status_code == 200 and me["bank_request"]["status"] == "pending" and me["partner"]["bank"] == bank0, r.text[:300])
        lst = data(c.get(f"{CONTROL}/partners", headers=H, params={"status": "approved", "limit": 1}))
        reqs = data(c.get(f"{CONTROL}/partners/bank-requests", headers=H, params={"status": "pending"}))["items"]
        mine = next((x for x in reqs if x["id"] == rid), None)
        check("control: it is listed with his bank now, the bank he asks for and why",
              lst["bank_requests"] >= 1 and mine is not None and mine["partner"]["id"] == pid and mine["account_no"] == "9000111"
              and mine["old"]["name"] == bank0["name"] and mine["reason"] == "أغلقت حسابي القديم", str(mine)[:300])
        r = c.post(f"{CONTROL}/partners/bank-requests/{rid}/approve", headers=HV, json={})
        check("control: read-only staff cannot decide", r.status_code == 403, r.text[:200])
        r = c.post(f"{CONTROL}/partners/bank-requests/{rid}/reject", headers=H, json={"reason": "الاسم لا يطابق الهوية"})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        note = next((x for x in data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"] if x["kind"] == "bank_rejected"), None)
        check("bank: refused with a reason → unchanged, he reads the reason and is notified",
              r.status_code == 200 and me["partner"]["bank"] == bank0 and me["bank_request"]["status"] == "rejected"
              and me["bank_request"]["note"] == "الاسم لا يطابق الهوية" and note is not None and "الاسم لا يطابق" in note["body"], r.text[:300])
        check("control: a request is decided once", c.post(f"{CONTROL}/partners/bank-requests/{rid}/approve", headers=H, json={}).status_code == 409)
        rid2 = data(c.post(f"{USERS}/partners/me/bank-request", headers=PH, json=ask))["request"]["id"]
        r = c.post(f"{CONTROL}/partners/bank-requests/{rid2}/approve", headers=H, json={})
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        det = data(c.get(f"{CONTROL}/partners/{pid}", headers=H))
        acc = data(c.get(f"{USERS}/partners/accounts", headers=PH))
        okn = any(x["kind"] == "bank_approved" for x in data(c.get(f"{USERS}/partners/notifications", headers=PH))["items"])
        want = {"method": "bank", "name": "بنك التجربة الجديد", "account_no": "9000111", "holder_name": f"مستلم {run}"}
        check("bank: approved → changed at that moment in his app and at the administration, and he is notified",
              r.status_code == 200 and me["partner"]["bank"] == want and det["partner"]["bank"] == want
              and (acc.get("bank") or {}).get("account_no") == "9000111" and me["bank_request"] is None and okn,
              f"{me['partner']['bank']} {str(acc.get('bank'))[:120]}")

        # ── the administration removes the post ──
        r = c.delete(f"{CONTROL}/partners/centre/posts/{post_id}", headers=H)
        gone = post_id not in {x["id"] for x in data(c.get(f"{USERS}/partners/centre", headers=PH))["items"]}
        check("control: a deleted post leaves the centre with its files",
              r.status_code == 200 and gone and c.get(f"{USERS}/partners/centre/posts/{post_id}/files/{pdf['id']}", headers=PH).status_code == 404)
        post_id = None
        db = sqlite3.connect(E.CONTROL_DB)
        acts = {x[0] for x in db.execute("SELECT action FROM audit WHERE action LIKE 'partners.centre.%' OR action LIKE 'partners.bank_%'")}
        db.close()
        check("control: the audit log has the post, its files, the comment, the decisions",
              {"partners.centre.draft", "partners.centre.file", "partners.centre.publish", "partners.centre.comment", "partners.centre.delete",
               "partners.bank_reject", "partners.bank_approve"} <= acts, str(acts))
    finally:
        for x in extra:
            c.delete(f"{CONTROL}/partners/centre/posts/{x}", headers=H)
        if post_id:
            c.delete(f"{CONTROL}/partners/centre/posts/{post_id}", headers=H)
        db = sqlite3.connect(E.CONTROL_DB)
        db.execute("DELETE FROM staff WHERE username IN ('e2e.centre','e2e.centreview')")
        db.execute("DELETE FROM sessions WHERE staff_id NOT IN (SELECT id FROM staff)")
        db.commit()
        db.close()
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
