"""Owner 24-12-2026: «مركز الإدارة والمراقبة» (posts with files, a push to
every marketer at once, a discussion) and the requests to change the bank.
On real PostgreSQL (fixture socket only)."""
import json

import pytest
from sqlalchemy import select

from test_partners_engine import S, _partner, pg  # noqa: F401  (fixture)

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 64
PDF = b"%PDF-1.7\n" + b"0" * 64
MP4 = b"\x00\x00\x00\x18ftypmp42" + b"0" * 64


def _queued(s):
    from app.domain.services.partners import notify
    return list(s.info.get(notify._PENDING_KEY, []))


async def test_a_post_reaches_every_marketer_once_and_only_when_published(pg, tmp_path, monkeypatch):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import centre, notify
    monkeypatch.setattr(centre, "files_dir", lambda: str(tmp_path))
    async with S(pg)() as s:
        a, b = await _partner(s), await _partner(s)
        waiting = await _partner(s, approved=False)
        post = await centre.save_post(s, None, kind="plan", title="  خطة   يناير ", body="سطر أول\n\n\n\nسطر ثانٍ  ",
                                      link="https://youtu.be/abc", comments_on=True, pinned=False, actor="المدير")
        assert post.title == "خطة يناير" and post.body == "سطر أول\n\nسطر ثانٍ"
        pic = await centre.add_file(s, post, name="C:\\x\\صورة.png", data=PNG)
        doc = await centre.add_file(s, post, name="الخطة.pdf", data=PDF)
        film = await centre.add_file(s, post, name="شرح.mp4", data=MP4)
        assert (pic["kind"], doc["kind"], film["kind"]) == ("image", "pdf", "video") and pic["name"] == "صورة.png"
        with pytest.raises(centre.core.PartnerError):
            await centre.add_file(s, post, name="x.exe", data=b"MZ" + b"0" * 40)
        with pytest.raises(centre.core.PartnerError):
            await centre.add_file(s, post, name="big.pdf", data=PDF + b"0" * centre.FILE_MAX)
        # a draft: nobody sees it, nobody is rung
        assert await centre.list_posts(s) == [] and await centre.unread(s, a) == 0 and _queued(s) == []
        assert (await centre.list_posts(s, admin=True))[0]["draft"] is True
        assert await centre.publish(s, post) == 2
        rung = _queued(s)
        assert {r[0] for r in rung} == {a.id, b.id} and waiting.id not in {r[0] for r in rung}
        assert rung[0][1] == "centre_plan" and "خطة يناير" in rung[0][2] and rung[0][4]["post_id"] == str(post.id)
        assert notify.sound_of("centre_plan") == "c_plan" and notify.CHANNEL["c_plan"] == "partners_centre_plan"
        assert await centre.publish(s, post) == 0 and len(_queued(s)) == 2          # once
        # his ordinary notification list is untouched
        assert (await s.execute(select(PartnerNotification))).scalars().all() == []
        seen = (await centre.list_posts(s, seen_at=a.centre_seen_at))[0]
        assert seen["new"] is True and [f["kind"] for f in seen["files"]] == ["image", "pdf", "video"]
        assert "file" not in seen["files"][0] and seen["link"] == "https://youtu.be/abc"
        assert await centre.unread(s, a) == 1
        a.centre_seen_at = centre.core.now()
        assert await centre.unread(s, a) == 0
        assert centre.file_path(centre.file_of(post, doc["id"])["file"]).endswith(".pdf")
        assert centre.file_path("../etc/passwd") is None
        gone = await centre.remove_file(s, post, pic["id"])
        assert gone and len(centre.post_view(post)["files"]) == 2
        with pytest.raises(centre.core.PartnerError):
            await centre.save_post(s, post, kind="plan", title="خطة", body="", link="javascript:alert(1)",
                                   comments_on=True, pinned=False, actor=None)
        assert len(await centre.delete_post(s, post)) == 2 and await centre.list_posts(s) == []
        for kind in centre.KINDS:
            assert notify.sound_of(f"centre_{kind}") in notify.CHANNEL and notify.sound_of(f"centre_{kind}") in notify.RES


async def test_the_discussion_under_a_post(pg):  # noqa: F811
    from app.domain.services.partners import centre
    async with S(pg)() as s:
        a, b = await _partner(s), await _partner(s)
        post = await centre.save_post(s, None, kind="news", title="خبر", body="تفاصيل", link=None,
                                      comments_on=True, pinned=True, actor=None)
        await centre.publish(s, post)
        s.info.clear()
        c1 = await centre.add_comment(s, post, partner=a, author=a.full_name, body="  متى   تبدأ؟ ")
        assert c1.body == "متى تبدأ؟" and _queued(s) == []
        with pytest.raises(centre.core.PartnerError):
            await centre.add_comment(s, post, partner=a, author=a.full_name, body="   ")
        # the administration answers: only those in the discussion hear it
        await centre.add_comment(s, post, partner=None, author="إدارة FYONA", body="غداً")
        rung = _queued(s)
        assert [r[0] for r in rung] == [a.id] and rung[0][1] == "centre_reply"
        seen = await centre.comments(s, post, viewer=a.id)
        assert [(c["admin"], c["mine"]) for c in seen] == [(False, True), (True, False)]
        assert (await centre.list_posts(s))[0]["comments"] == 2
        assert [c["post_title"] for c in await centre.comments_since(s, post.created_at)] == ["خبر"]
        # only his own comment can be deleted by him
        assert await centre.delete_comment(s, str(c1.id), partner=b) is False
        assert await centre.delete_comment(s, str(c1.id), partner=a) is True
        assert len(await centre.comments(s, post)) == 1
        post.comments_on = False
        with pytest.raises(centre.core.PartnerError) as closed:
            await centre.add_comment(s, post, partner=b, author=b.full_name, body="تعليق")
        assert closed.value.code == "centre_closed"
        await centre.add_comment(s, post, partner=None, author="إدارة FYONA", body="للتوضيح")   # the administration still can


async def test_each_template_keeps_only_what_the_centre_knows(pg):  # noqa: F811
    """Owner 25-12c: distinct templates chosen by the administration."""
    from app.domain.services.partners import centre
    async with S(pg)() as s:
        async def post(kind="news", **opt):
            return await centre.save_post(s, None, kind=kind, title="منشور", body="", link=None, comments_on=True,
                                          pinned=False, actor=None, options=opt)
        opt = centre.options_of(await post(template="offer", junk=1, slow=7, level="boom", features={"images": True, "x": True},
                                           offer={"price": " 20% ", "code": "FYONA20", "ends_at": "2027-01-31T20:00:00Z"}))
        assert opt["template"] == "offer" and "junk" not in opt and opt["slow"] == 0 and opt["level"] == "info"
        assert opt["features"]["images"] is True and "x" not in opt["features"] and set(opt["features"]) == set(centre.FEATURES)
        assert opt["offer"]["price"] == "20%" and opt["offer"]["ends_at"].startswith("2027-01-31T20:00")
        assert centre.options_of(await post(template="nothing"))["template"] in centre.TEMPLATES
        with pytest.raises(centre.core.PartnerError):
            await post(template="poll")
        with pytest.raises(centre.core.PartnerError):
            await post(template="poll", poll={"choices": ["واحد"]})
        # an old administration app sends no options: what was chosen stays
        kept = await post(template="alert", level="urgent", ack=True)
        await centre.save_post(s, kept, kind="news", title="منشور آخر", body="", link=None, comments_on=True, pinned=False, actor=None)
        assert centre.options_of(kept)["level"] == "urgent" and centre.options_of(kept)["ack"] is True
        with pytest.raises(centre.core.PartnerError):
            await centre.save_post(s, kept, kind=centre.ROOM, title="مركز", body="", link=None, comments_on=True, pinned=False, actor=None)


async def test_one_tap_marks_of_a_marketer(pg):  # noqa: F811
    from app.domain.services.partners import centre
    async with S(pg)() as s:
        a, b = await _partner(s), await _partner(s)
        post = await centre.save_post(s, None, kind="event", title="ورشة", body="", link=None, comments_on=True, pinned=False, actor=None,
                                      options={"template": "poll", "ack": True, "steps": ["زيارة", "متابعة"], "event": {"place": "صنعاء"},
                                               "poll": {"question": "متى؟", "choices": ["السبت", "الأحد"]}})
        await centre.publish(s, post)
        sat, sun = [c["id"] for c in centre.options_of(post)["poll"]["choices"]]

        async def view(p):
            return (await centre.full_post(s, post, viewer=p))["post"]
        assert "votes" not in await view(a)                          # the result only after his vote
        await centre.mark(s, post, a, "vote", sat)
        await centre.mark(s, post, a, "vote", sun)                   # changed his mind: one vote
        await centre.mark(s, post, b, "vote", sun)
        seen = await view(a)
        assert seen["votes"] == {sun: 2} and seen["voters"] == 2 and seen["my"]["vote"] == [sun]
        await centre.mark(s, post, a, "react", "🔥")
        assert (await view(b))["reactions"] == {"🔥": 1} and (await view(b))["my"]["react"] is None
        await centre.mark(s, post, a, "react", "🔥")                 # the same tap takes it back
        assert (await view(a))["reactions"] == {}
        await centre.mark(s, post, a, "ack")
        await centre.mark(s, post, a, "ack")                         # «قرأت» is never taken back
        await centre.mark(s, post, a, "rsvp", "yes")
        await centre.mark(s, post, a, "step", "0")
        await centre.mark(s, post, a, "step", "1")
        mine = (await view(a))["my"]
        assert mine["ack"] is True and mine["rsvp"] == "yes" and mine["steps"] == [0, 1]
        for kind, value in (("vote", "zz"), ("step", "9"), ("react", "💩"), ("rsvp", "x"), ("boom", "")):
            with pytest.raises(centre.core.PartnerError):
                await centre.mark(s, post, a, kind, value)
        await centre.see(s, post, a)
        people = {x["id"]: x for x in (await centre.insight(s, post))["people"]}
        assert people[str(a.id)]["seen_at"] and people[str(b.id)]["seen_at"] is None and people[str(a.id)]["steps"] == 2


async def test_a_discussion_centre_of_one_governorate_and_its_rules(pg):  # noqa: F811
    """Independent centres per governorate; the administration decides what
    marketers may do there and stops it any time."""
    from app.domain.services.partners import centre
    async with S(pg)() as s:
        a, b, far = await _partner(s), await _partner(s), await _partner(s)
        a.geo_country = b.geo_country = far.geo_country = "YE"
        a.geo_region = b.geo_region = "11"
        far.geo_region = "12"
        opts = {"regions": [{"country": "ye", "id": "11", "ar": "صنعاء", "en": "Sanaa"}]}

        async def room(comments_on=True, post=None, **more):
            return await centre.save_post(s, post, kind=centre.ROOM, title="مركز صنعاء", body="", link=None,
                                          comments_on=comments_on, pinned=False, actor=None, options={**opts, **more})
        r = await room()
        assert await centre.publish(s, r) == 2 and {x[0] for x in _queued(s)} == {a.id, b.id}
        assert [x["id"] for x in await centre.list_posts(s, viewer=a, rooms=True)] == [str(r.id)]
        assert await centre.list_posts(s, viewer=far, rooms=True) == [] and await centre.list_posts(s, viewer=a) == []

        async def say(p, text, **k):
            return await centre.add_comment(s, r, partner=p, author=p.full_name if p else "إدارة FYONA", body=text, **k)
        m1 = await say(a, "السلام عليكم")
        m2 = await say(b, "وعليكم السلام", reply_to=str(m1.id))
        assert m2.reply_to == m1.id and (await centre.list_posts(s, viewer=a, rooms=True))[0]["unread"] == 1
        await centre.see(s, r, a)
        assert (await centre.list_posts(s, viewer=a, rooms=True))[0]["unread"] == 0
        # the administration rings everybody except who silenced it
        await centre.mark(s, r, b, "mute")
        s.info.clear()
        await say(None, "اجتماع اليوم")
        assert [x[0] for x in _queued(s)] == [a.id]
        # reported, pinned
        await centre.mark(s, r, b, "report", comment_id=str(m1.id))
        assert (await centre.insight(s, r))["reported"] == {str(m1.id): 1}
        await centre.moderate(s, r, str(m1.id), "clear")
        await centre.moderate(s, r, str(m1.id), "pin")
        assert (await centre.insight(s, r))["reported"] == {} and m1.pinned is True
        # what is switched off is off
        await room(post=r, features={"links": False, "edit": False, "delete": False, "reactions": False, "names": False, "approval": True})
        with pytest.raises(centre.core.PartnerError):
            await say(a, "شاهد https://example.com")
        with pytest.raises(centre.core.PartnerError):
            await centre.edit_comment(s, str(m1.id), partner=a, body="تعديل")
        with pytest.raises(centre.core.PartnerError):
            await centre.delete_comment(s, str(m1.id), partner=a)
        with pytest.raises(centre.core.PartnerError):
            await centre.mark(s, r, a, "react", "👍", comment_id=str(m2.id))
        wait = await say(a, "رسالة تنتظر")
        ids = [c["id"] for c in (await centre.full_post(s, r, viewer=b))["comments"]]
        assert wait.waiting is True and str(wait.id) not in ids
        assert {c["author"] for c in (await centre.full_post(s, r, viewer=b))["comments"] if not c["mine"] and not c["admin"]} == {"مسوق"}
        await centre.moderate(s, r, str(wait.id), "approve")
        assert str(wait.id) in [c["id"] for c in (await centre.full_post(s, r, viewer=b))["comments"]]
        # one marketer silenced; slow mode; the whole centre stopped
        await room(post=r)
        await centre.ban(s, r, str(b.id), True)
        with pytest.raises(centre.core.PartnerError):
            await say(b, "أنا هنا")
        await centre.ban(s, r, str(b.id), False)
        await say(b, "عدت")
        await room(post=r, slow=3600)
        with pytest.raises(centre.core.PartnerError):
            await say(b, "بسرعة")
        await room(post=r, comments_on=False)
        with pytest.raises(centre.core.PartnerError) as closed:
            await say(a, "متاح؟")
        assert closed.value.code == "centre_closed"
        await say(None, "نعود غداً")


async def test_a_bank_change_waits_for_the_administration(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerAccount, PartnerNotification
    from app.domain.services.partners import centre, core
    async with S(pg)() as s:
        p = await _partner(s)
        p.payout_method, p.bank_name, p.payout_account_no, p.payout_holder = core.BANK_TEXT, "جيب", "111222", "أحمد علي"
        await core.bank_account(s, p)
        ask = dict(holder="أحمد علي محمد", bank_name="الكريمي", account_no=" 3000 555 ", reason="أغلقت حسابي القديم")
        for bad in ({"holder": "ا"}, {"bank_name": ""}, {"account_no": "رقم"}, {"reason": " "}):
            with pytest.raises(core.PartnerError):
                await centre.request_bank(s, p, **{**ask, **bad})
        with pytest.raises(core.PartnerError) as same:
            await centre.request_bank(s, p, holder="أحمد علي", bank_name="جيب", account_no="111222", reason="نفس البيانات")
        assert same.value.code == "bank_same"
        r1 = await centre.request_bank(s, p, **ask)
        assert r1.account_no == "3000555" and json.loads(r1.old)["name"] == "جيب"
        assert (p.bank_name, p.payout_account_no) == ("جيب", "111222")                 # nothing changed yet
        assert (await centre.bank_request_of(s, p.id))["status"] == "pending"
        assert await centre.bank_requests_waiting(s) == 1
        # a second request replaces the waiting one
        r2 = await centre.request_bank(s, p, **{**ask, "account_no": "3000556"})
        assert [x["id"] for x in await centre.bank_requests(s)] == [str(r2.id)]
        assert (await centre.bank_requests(s))[0]["partner"]["full_name"] == p.full_name
        # refused, with a reason he reads; his bank stays
        await centre.decide_bank_request(s, str(r2.id), approve=False, note="  الاسم لا   يطابق الهوية ", actor="الإدارة")
        seen = await centre.bank_request_of(s, p.id)
        assert seen["status"] == "rejected" and seen["note"] == "الاسم لا يطابق الهوية"
        assert (p.bank_name, p.payout_account_no, p.payout_holder) == ("جيب", "111222", "أحمد علي")
        with pytest.raises(core.PartnerError):
            await centre.decide_bank_request(s, str(r2.id), approve=True, note=None, actor="x")   # decided once
        # refused without a reason is fine too
        r3 = await centre.request_bank(s, p, **ask)
        await centre.decide_bank_request(s, str(r3.id), approve=False, note=None, actor="الإدارة")
        assert (await centre.bank_request_of(s, p.id))["note"] is None
        # approved: the bank changes at that moment, and so does his receiving account
        r4 = await centre.request_bank(s, p, **ask)
        _, after = await centre.decide_bank_request(s, str(r4.id), approve=True, note=None, actor="الإدارة")
        assert (after.payout_method, after.bank_name, after.payout_account_no, after.payout_holder) == (
            core.BANK_TEXT, "الكريمي", "3000555", "أحمد علي محمد")
        assert core.partner_view(after)["bank"] == {"method": "bank", "name": "الكريمي", "account_no": "3000555",
                                                    "holder_name": "أحمد علي محمد"}
        live = (await s.execute(select(PartnerAccount).where(PartnerAccount.partner_id == p.id,
                                                             PartnerAccount.deleted.is_(False)))).scalars().all()
        assert [(x.provider_name, x.account_no, x.holder_name) for x in live] == [("الكريمي", "3000555", "أحمد علي محمد")]
        assert await centre.bank_request_of(s, p.id) is None and await centre.bank_requests_waiting(s) == 0
        kinds = [k for (k,) in (await s.execute(select(PartnerNotification.kind).where(
            PartnerNotification.partner_id == p.id))).all()]
        assert kinds.count("bank_rejected") == 2 and kinds.count("bank_approved") == 1


def test_the_centre_routes_answer_before_the_marketer_by_id_route():
    """«/admin/partners/{partner_id}» must not swallow the new addresses."""
    from starlette.routing import Match
    from app.main import app

    def first(method, path):
        for r in app.router.routes:
            m, _ = r.matches({"type": "http", "method": method, "path": path})
            if m == Match.FULL:
                return r.endpoint.__name__
    base = "/api/v1/admin/partners"
    assert first("GET", f"{base}/bank-requests") == "admin_bank_requests"
    assert first("POST", f"{base}/bank-requests/x/approve") == "admin_bank_decide"
    assert first("GET", f"{base}/centre/posts") == "admin_posts"
    assert first("POST", f"{base}/centre/posts") == "admin_post_create"
    assert first("POST", f"{base}/centre/posts/x/files") == "admin_post_file"
    assert first("DELETE", f"{base}/centre/posts/x") == "admin_post_delete"
    assert first("GET", "/api/v1/partners/centre") == "centre_posts"
    assert first("POST", "/api/v1/partners/me/bank-request") == "ask_bank_change"
    assert first("GET", "/api/v1/partners/centre/posts/x/files/y") == "centre_file"
