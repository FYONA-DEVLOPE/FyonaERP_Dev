"""«الشروحات التعليمية» — live run on the DEVELOPMENT copies only (owner
22-12-2026). Same servers and rules as e2e_live.py.

The administration (FYONA Control copy) writes a section and a video in the
users' business-phone list and in the marketers' own list → nothing is seen
until the list is switched on → a user's phone sees its list (never the
computer's), a marketer sees his own (never the users') → the parts of the
video arrive in seconds → a deleted video is gone at once → the player page
is served with its own rules. Everything written is removed at the end.

  python3 tools/partners/e2e_tutorials_live.py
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
import uuid  # noqa: E402

import bcrypt  # noqa: E402
import httpx  # noqa: E402

import e2e_live as E  # noqa: E402

USERS, CONTROL, check, sql, data = E.USERS, E.CONTROL, E.check, E.sql, E.data
YT = "https://youtu.be/aqz-KE-bpKQ"          # Big Buck Bunny, public


def tracks(tree, audience):
    return {t["track"]: t for t in tree[audience]}


def main() -> int:
    c = httpx.Client(timeout=30)
    run = secrets.token_hex(2)
    u, pw = E.staff("e2e.tutorials", ["banners:read", "banners:update"])
    H = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": u, "password": pw}))["token"]}
    v, vpw = E.staff("e2e.tutorials.view", ["banners:read"])
    HV = {"Authorization": "Bearer " + data(c.post(f"{CONTROL}/auth/login", json={"username": v, "password": vpw}))["token"]}

    # a marketer and a user
    phone = "+96771" + str(secrets.randbelow(10 ** 7)).zfill(7)
    ppw = "Partner-" + secrets.token_urlsafe(8)
    hashed = bcrypt.hashpw(ppw.encode(), bcrypt.gensalt()).decode()
    sql(f"INSERT INTO partners(id, full_name, phone_e164, password_hash, status, code, locale, token_version, created_at, approved_at) "
        f"VALUES('{uuid.uuid4()}', 'شروحات تجربة{run}', '{phone}', '{hashed}', 'approved', 'FYT{secrets.token_hex(3).upper()}', 'ar', 1, now(), now())")
    PH = {"Authorization": "Bearer " + data(c.post(f"{USERS}/partners/auth/login", json={"phone": phone, "password": ppw}))["access_token"]}
    row = sql("SELECT u.id, u.organization_id FROM users u WHERE u.role='owner' AND u.status='active' AND "
              "(u.tokens_valid_after IS NULL OR u.tokens_valid_after < now() - interval '1 minute') AND EXISTS "
              "(SELECT 1 FROM user_sessions us WHERE us.user_id=u.id AND us.is_active) ORDER BY u.created_at DESC LIMIT 1")[0]
    UH = {"Authorization": "Bearer " + E.user_token(row[0], row[1])}

    r = c.get(f"{CONTROL}/tutorials", headers=H)
    check("control: the tree opens", r.status_code == 200 and set(data(r)) >= {"users", "partners"}, r.text[:200])
    before = data(r)
    was = {(a, t["track"]): t["enabled"] for a in ("users", "partners") for t in before[a]}
    check("control: marketers have their own «تطبيق المسوقين» list, users do not",
          "partners_app" in tracks(before, "partners") and "partners_app" not in tracks(before, "users"))
    r = c.post(f"{CONTROL}/tutorials/sections", headers=HV, json={"audience": "users", "track": "business_mobile", "title_ar": "x"})
    check("control: a read-only staff member cannot write", r.status_code == 403, f"{r.status_code}")

    made = []
    try:
        ids = {}
        for audience, track, title in (("users", "business_mobile", f"شرح الفواتير {run}"), ("partners", "partners_app", f"شرح طلبات التفعيل {run}")):
            r = c.post(f"{CONTROL}/tutorials/sections", headers=H, json={"audience": audience, "track": track, "title_ar": title})
            check(f"control: section added ({audience})", r.status_code == 200, r.text[:200])
            sec = next(s for s in tracks(data(r), audience)[track]["sections"] if s["title_ar"] == title)
            made.append(sec["id"])
            r = c.post(f"{CONTROL}/tutorials/sections/{sec['id']}/videos", headers=H, json={
                "url": YT, "title_ar": f"فيديو {run}", "about_ar": "وصف قصير", "duration_sec": "9:56",
                "chapters": [{"t": "0:00", "title_ar": "فواتير البيع"}, {"t": "2:10", "title_ar": "فواتير الشراء"}, {"t": "1:02:03", "title_ar": "العملاء"}]})
            check(f"control: video added from a YouTube link ({audience})", r.status_code == 200, r.text[:300])
            sec = next(s for s in tracks(data(r), audience)[track]["sections"] if s["id"] == sec["id"])
            vid = sec["videos"][0]
            check(f"control: id, picture, length and parts in seconds ({audience})",
                  vid["youtube_id"] == "aqz-KE-bpKQ" and "aqz-KE-bpKQ" in vid["thumb"] and vid["duration_sec"] == 596
                  and [p["t"] for p in vid["chapters"]] == [0, 130, 3723], str(vid)[:300])
            ids[audience] = (sec["id"], vid["id"], track, title)
        r = c.post(f"{CONTROL}/tutorials/sections/{ids['users'][0]}/videos", headers=H, json={"url": "https://example.com/video.mp4", "title_ar": "x"})
        check("control: a link that is not YouTube is refused with a clear message", r.status_code in (400, 422) and "يوتيوب" in r.text, r.text[:200])

        # hidden until switched on
        for audience, track in (("users", "business_mobile"), ("partners", "partners_app")):
            c.put(f"{CONTROL}/tutorials/switch", headers=H, json={"audience": audience, "track": track, "enabled": False})
        r = c.get(f"{USERS}/tutorials", headers=UH, params={"platform": "mobile"})
        check("user: nothing while the list is hidden", r.status_code == 200 and all(l["track"] != "business_mobile" for l in data(r)["lists"]), r.text[:200])
        r = c.get(f"{USERS}/partners/tutorials", headers=PH)
        check("marketer: nothing while the list is hidden", r.status_code == 200 and all(l["track"] != "partners_app" for l in data(r)["lists"]), r.text[:200])

        for audience, track in (("users", "business_mobile"), ("partners", "partners_app")):
            r = c.put(f"{CONTROL}/tutorials/switch", headers=H, json={"audience": audience, "track": track, "enabled": True})
            check(f"control: list switched on ({audience})", r.status_code == 200 and tracks(data(r), audience)[track]["enabled"], r.text[:200])

        def titles(lists, track):
            return [s["title_ar"] for l in lists if l["track"] == track for s in l["sections"]]

        r = c.get(f"{USERS}/tutorials", headers=UH, params={"platform": "mobile"})
        lists = data(r)["lists"]
        check("user (phone): sees the business-phone section with its video", ids["users"][3] in titles(lists, "business_mobile"), r.text[:300])
        check("user (phone): never the computer's or the marketers' lists", all(l["track"] in ("personal", "business_mobile") for l in lists))
        check("user: never the marketers' section", ids["partners"][3] not in str(lists))
        r = c.get(f"{USERS}/tutorials", headers=UH, params={"platform": "desktop"})
        check("user (computer): the phone's business list is not there", all(l["track"] != "business_mobile" for l in data(r)["lists"]), r.text[:200])
        r = c.get(f"{USERS}/tutorials", params={"platform": "mobile"})
        check("tutorials need a signed-in user", r.status_code in (401, 403), f"{r.status_code}")

        r = c.get(f"{USERS}/partners/tutorials", headers=PH)
        lists = data(r)["lists"]
        check("marketer: sees his own list", ids["partners"][3] in titles(lists, "partners_app"), r.text[:300])
        check("marketer: never the users' section", ids["users"][3] not in str(lists))
        me = data(c.get(f"{USERS}/partners/me", headers=PH))
        check("marketer: «الشروحات التعليمية» shows in his account", me.get("tutorials") is True, str(me.get("tutorials")))

        # edit, then delete → gone at once
        r = c.put(f"{CONTROL}/tutorials/videos/{ids['users'][1]}", headers=H, json={"title_ar": f"عنوان جديد {run}", "chapters": [{"t": "0:30", "title_ar": "جزء واحد"}]})
        check("control: title and parts edited", r.status_code == 200, r.text[:200])
        r = c.get(f"{USERS}/tutorials", headers=UH, params={"platform": "mobile"})
        vids = [v for l in data(r)["lists"] for s in l["sections"] for v in s["videos"] if v["id"] == ids["users"][1]]
        check("user: sees the new title and parts at once", bool(vids) and vids[0]["title_ar"] == f"عنوان جديد {run}" and [p["t"] for p in vids[0]["chapters"]] == [30], str(vids)[:200])
        r = c.delete(f"{CONTROL}/tutorials/videos/{ids['users'][1]}", headers=H)
        check("control: video deleted", r.status_code == 200, r.text[:200])
        r = c.get(f"{USERS}/tutorials", headers=UH, params={"platform": "mobile"})
        check("user: the deleted video (and its now-empty section) is gone at once", ids["users"][1] not in r.text and ids["users"][3] not in r.text)

        r = c.get(f"{USERS}/tutorials/player", params={"v": "aqz-KE-bpKQ"})
        csp = r.headers.get("content-security-policy", "")
        check("player page: served, its own rules (YouTube only), cached", r.status_code == 200 and "youtube-nocookie.com" in csp
              and "default-src 'none'" in csp and "max-age" in r.headers.get("cache-control", ""), csp[:200])
    finally:
        for sid in made:
            c.delete(f"{CONTROL}/tutorials/sections/{sid}", headers=H)
        for (audience, track), on in was.items():
            c.put(f"{CONTROL}/tutorials/switch", headers=H, json={"audience": audience, "track": track, "enabled": on})
        after = data(c.get(f"{CONTROL}/tutorials", headers=H))
        check("cleanup: the trial's sections are removed and the switches are as before",
              all(s["id"] not in made for a in ("users", "partners") for t in after[a] for s in t["sections"])
              and {(a, t["track"]): t["enabled"] for a in ("users", "partners") for t in after[a]} == was)
        sql(f"DELETE FROM partners WHERE phone_e164='{phone}'")
    return E.summary()


if __name__ == "__main__":
    sys.exit(main())
