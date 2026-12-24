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
