"""Sara of the marketers (owner 22-12c): she reads one marketer's figures
only, her drawings are cleaned, the settings keep the videos and her notes,
and the «وقت التسويق» reminders go once at 8:00 and 14:00 of his own clock.
Real PostgreSQL (fixture socket only)."""
import json
from datetime import datetime, timezone
from decimal import Decimal

from sqlalchemy import select

from test_partners_engine import S, _partner, _user, pg  # noqa: F401  (fixture)


async def _op(s, p, ref, *, product="mobile", plan="business", status="approved"):
    from app.domain.services.partners import core
    org, u = await _user(s, f"+9665{abs(hash(ref)) % 10**8:08d}")
    r = await core.record(s, p, core.Op(source="bank_transfer", source_ref=ref, product=product, plan_key=plan,
                                        amount=Decimal("100"), currency="USD"), org_id=org.id, user_id=u.id)
    r.status = status
    return r


def test_a_drawing_keeps_only_what_the_app_can_draw():
    from app.domain.services.partners import sara
    assert sara.clean_diagram({"kind": "video", "items": [{"title": "x"}, {"title": "y"}]}) is None
    assert sara.clean_diagram({"kind": "steps", "items": [{"title": "واحد"}]}) is None      # one step is no drawing
    d = sara.clean_diagram({"kind": "flow", "title": "t" * 200, "items": [
        {"icon": "rocket", "title": "افتح «الحساب»", "sub": "s" * 300}, {"icon": "team", "title": "«الفريق»"},
        "junk", {"title": ""}] + [{"title": f"x{i}"} for i in range(9)]})
    assert d["kind"] == "flow" and len(d["title"]) == 60 and len(d["items"]) == sara.MAX_ITEMS
    assert d["items"][0]["icon"] == "check" and len(d["items"][0]["sub"]) == 120     # unknown icon replaced
    assert d["items"][1]["icon"] == "team"
    c = sara.clean_diagram({"kind": "compare", "columns": [
        {"title": "غلط", "items": ["تتكلم كثير", {"title": "تستعجل"}]},
        {"title": "صح", "good": True, "items": ["تسأل التاجر"]}]})
    assert [x["good"] for x in c["columns"]] == [False, True] and c["columns"][0]["items"] == ["تتكلم كثير", "تستعجل"]
    assert sara.clean_diagram({"kind": "compare", "columns": [{"title": "a", "items": ["x"]}]}) is None
    st = sara.clean_diagram({"kind": "stats", "items": [{"title": "عمليات", "value": "12"}, {"title": "فريق", "value": "3"}]})
    assert st["items"][0]["value"] == "12"


def test_a_screen_is_drawn_from_the_apps_own_labels():
    from app.domain.services.partners import sara
    d = sara.clean_diagram({"kind": "screen", "screen": "lead_new", "highlight": "«قبول الطلب»", "title": "وين تضغط",
                            "rows": [{"type": "button", "label": "زر مخترع"}]})
    labels = [r.get("label") for r in d["rows"]]
    assert d["name"] == "طلب جديد" and "زر مخترع" not in labels              # the model cannot add a button
    assert [r["label"] for r in d["rows"] if r.get("hl")] == ["قبول الطلب"]
    home = sara.clean_diagram({"kind": "screen", "screen": "home", "highlight": "بنكي"})
    assert home["rows"][1] == {"type": "chips", "items": ["طلب الصرف", "طلبات الصرف", "بنكي"], "hl": 2}
    assert home["nav"] == sara.NAV and home["tab"] == 0 and home["nav_hl"] == -1
    assert sara.clean_diagram({"kind": "screen", "screen": "home", "highlight": "التقارير"})["nav_hl"] == 3
    pay = sara.clean_diagram({"kind": "screen", "screen": "pay_phone", "highlight": "كود المسوق"})
    assert pay["app"] == "users" and pay["nav"] == [] and [r["label"] for r in pay["rows"] if r.get("hl")] == ["كود المسوق"]
    assert sara.clean_diagram({"kind": "screen", "screen": "admin_panel"}) is None
    for name in sara.SCREENS:                                               # every screen is offered to her
        assert name in sara.STYLE


def test_an_answer_is_cleaned_and_a_broken_one_is_still_text():
    from app.domain.services.partners import sara
    ok = sara.clean_reply(json.dumps({"text": "تمام", "diagram": {"kind": "steps", "items": [{"title": "a"}, {"title": "b"}]},
                                      "tips": ["س1", "", "س2", "س3", "س4"], "extra": "x"}))
    assert ok["text"] == "تمام" and ok["diagram"]["kind"] == "steps" and ok["tips"] == ["س1", "س2", "س3"]
    wrapped = sara.clean_reply('كلام قبل {"text": "هلا", "diagram": null} كلام بعد')
    assert wrapped == {"text": "هلا", "diagram": None, "tips": []}
    assert sara.clean_reply("مجرد نص")["text"] == "مجرد نص"
    # Seen on the real model: the three parts written loosely, one after the other.
    loose = sara.clean_reply('{"text": "نسبتك 10٪"} diagram: {"kind":"stats","title":"عمولتك","items":['
                             '{"icon":"money","title":"السعر","value":"89$"},{"icon":"wallet","title":"عمولتك","value":"8.90$"}]}'
                             ' tips: ["متى أطلب الصرف؟", "وإذا تأخر؟"]')
    assert loose["text"] == "نسبتك 10٪" and loose["diagram"]["kind"] == "stats" and len(loose["tips"]) == 2
    assert "{" not in sara.clean_reply('{"text": ')["text"]                   # never raw JSON on his screen
    assert sara.clean_reply("")["text"]


def test_the_prompt_carries_the_real_button_names_and_forbids_inventing():
    from app.domain.services.partners import sara
    off = sara.system_prompt({"name": "أحمد", "notes": ""}, "")
    assert "«الشروحات التعليمية»" not in off                                 # hidden in his app → not in her guide
    hidden = sara.clean_reply(json.dumps({"text": "x", "diagram": {"kind": "screen", "screen": "account"}}), tutorials=False)
    assert "الشروحات التعليمية" not in [r.get("label") for r in hidden["diagram"]["rows"]]
    p = sara.system_prompt({"name": "أحمد", "notes": "سعر الكمبيوتر 89 دولار", "has_tutorials": True}, "")
    for label in ("«طلب الصرف»", "«طلبات التفعيل»", "«قبول الطلب»", "«رفض ونقل إلى مسوق آخر»", "«تم التنفيذ»",
                  "«إضافة عضو للفريق»", "«كود المسوق»", "«إرسال طلب الاشتراك»", "«إرسال الطلب للمراجعة»",
                  "«سارة»"):
        assert label in p, label
    assert "89 دولار" in p and "ممنوع اختراع" in p and "اللهجة اليمنية" in p
    assert "مستشارة للمسوق فقط" in p and "@@" not in p
    for label in ("«تصدير التقرير PDF»", "«إرسال طلب التغيير للإدارة»", "«عرض سند التحويل»", "«نسبة واحدة للكل»",
                  "«الشروحات التعليمية»", "«فشل التنفيذ»", "«إعادة للإدارة»"):
        assert label in p, label


def test_videos_and_notes_are_kept_clean():
    from app.domain.services.partners import config
    cfg = config.merged({})
    assert cfg["training_videos"] == [] and "89" in cfg["sara_notes"]
    cfg = config.merged({"sara_notes": "", "training_videos": [
        {"title_ar": "  مميزات   النظام ", "url": "https://example.com/1", "minutes": "4.6"},
        {"title_ar": "بدون رابط"}, {"title_ar": "رابط سيئ", "url": "javascript:alert(1)"}, "x",
        {"id": "v1", "title_ar": "كيف تقنع التاجر", "title_en": "Convince", "url": "http://example.com/2"}]})
    assert cfg["sara_notes"] == ""                         # the administration may empty it
    assert [(v["id"], v["title_ar"], v["minutes"]) for v in cfg["training_videos"]] == [
        ("v1", "مميزات النظام", 4), ("v1-5", "كيف تقنع التاجر", 0)]
    assert cfg["training_videos"][0]["title_en"] == "مميزات النظام"


def test_the_reminder_goes_by_his_own_clock():
    from app.domain.services.partners import sara

    class P:
        full_name, geo_country, tz_offset_min, rush_sent = "أحمد علي", "YE", None, None
    p = P()
    at = lambda h, m: datetime(2026, 12, 23, h, m, tzinfo=timezone.utc)  # noqa: E731
    assert sara.offset_of(p) == 180                                   # Yemen until his phone says otherwise
    assert sara.due_slot(p, at(4, 59)) is None                         # 7:59 there
    assert sara.due_slot(p, at(5, 0)) == ("2026-12-23:8", 8)
    assert sara.due_slot(p, at(5, 30)) is None                         # the window is over
    assert sara.due_slot(p, at(11, 5)) == ("2026-12-23:14", 14)
    p.rush_sent = "2026-12-23:14"
    assert sara.due_slot(p, at(11, 6)) is None                         # once
    p.tz_offset_min, p.rush_sent = 60, None                            # a phone in another country
    assert sara.due_slot(p, at(5, 0)) is None and sara.due_slot(p, at(7, 3)) == ("2026-12-23:8", 8)
    p.tz_offset_min = 5000                                             # nonsense is ignored
    assert sara.offset_of(p) == 180
    t, b = sara.rush_text(p, 8, 3, 2)
    assert "أحمد" in t + b and "«طلبات التفعيل»" in b and "2" in b
    assert all("{" not in x for pool in (sara.MORNING, sara.AFTERNOON) for i in range(len(pool))
               for x in sara.rush_text(p, 8 if pool is sara.MORNING else 14, i, 0))


async def test_sara_reads_only_her_own_marketer(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerLead
    from app.domain.services.partners import config, sara
    async with S(pg)() as s:
        await config.save(s, {"team_tiers": [{"members": 5, "rate_mobile": 13, "rate_desktop": 23}],
                              "rates": {"mobile": {"business": 10}, "desktop": {"desktop": 20}}})
        me = await _partner(s)
        other = await _partner(s)
        other.full_name = "خالد الغريب"
        await _op(s, me, "mine-1")
        await _op(s, me, "mine-2", product="desktop", plan="desktop")
        await _op(s, me, "mine-3", status="rejected")
        for i in range(7):
            await _op(s, other, f"other-{i}")
        s.add(PartnerLead(partner_id=me.id, merchant_name="محل", merchant_phone="+967770000009", status="new", country="YE", region_id="YE.25",
                          ref_no="AR-T-1"))
        for i in range(4):
            s.add(PartnerLead(partner_id=other.id, merchant_name="غيره", merchant_phone=f"+96777000010{i}",
                              status="failed", ref_no=f"AR-T-O{i}", country="YE", region_id="YE.25"))
        await s.flush()
        f = await sara.facts(s, me)
        assert f["code"] == me.code and f["operations"] == {
            "approved": 2, "pending_review": 0, "rejected": 1, "refunded": 0, "approved_mobile": 1,
            "approved_desktop": 1, "last_7_days": 3, "days_since_last": 0}
        assert f["leads"]["new"] == 1 and f["leads"]["failed"] == 0            # the other's four are not his
        assert f["rates"] == {"mobile": "10", "desktop": "20"} and f["team"]["to_next"] == 5
        blob = json.dumps(f, ensure_ascii=False)
        assert other.code not in blob and other.full_name not in blob and str(other.id) not in blob
        titles = " ".join(a["title"] for a in sara.advice(f))
        assert "1 طلب تفعيل جديد" in titles

        seen = {}

        async def fake(msgs, question):
            seen["msgs"] = msgs
            return json.dumps({"text": "اضغط «طلب الصرف»", "diagram": {"kind": "flow", "items": [
                {"icon": "wallet", "title": "«الرئيسية»"}, {"icon": "money", "title": "«طلب الصرف»"}]}})
        out = await sara.answer(s, me, "كيف أطلب الصرف؟", [{"role": "user", "text": "هلا"},
                                                          {"role": "assistant", "text": "هلا بك"}], ask=fake)
        assert out["diagram"]["kind"] == "flow" and "«طلب الصرف»" in out["text"]
        system = seen["msgs"][0]["content"]
        assert me.code in system and other.code not in system and other.full_name not in system
        assert [m["role"] for m in seen["msgs"]] == ["system", "user"]
        asked = seen["msgs"][1]["content"]
        assert "المسوق: هلا" in asked and "سارة: هلا بك" in asked and asked.endswith("كيف أطلب الصرف؟")
        for fact in ("بدون إنترنت", "قارئ الباركود", "المخزون"):          # the published description
            assert fact in system


async def test_the_two_reminders_are_sent_once_each(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import sara
    async with S(pg)() as s:
        p = await _partner(s)
        p.geo_country, p.tz_offset_min = "YE", 180
        waiting = await _partner(s, approved=False)
        await s.flush()
        morning = datetime(2026, 12, 23, 5, 2, tzinfo=timezone.utc)
        assert await sara.rush_tick(s, morning) == 1
        assert await sara.rush_tick(s, morning.replace(minute=9)) == 0
        assert await sara.rush_tick(s, datetime(2026, 12, 23, 8, 0, tzinfo=timezone.utc)) == 0
        assert await sara.rush_tick(s, datetime(2026, 12, 23, 11, 1, tzinfo=timezone.utc)) == 1
        assert await sara.rush_tick(s, datetime(2026, 12, 24, 5, 1, tzinfo=timezone.utc)) == 1
        rows = (await s.execute(select(PartnerNotification).where(
            PartnerNotification.kind == "sara_rush").order_by(PartnerNotification.created_at))).scalars().all()
        assert [r.partner_id for r in rows] == [p.id] * 3                 # never the one still waiting
        assert waiting.rush_sent is None
        assert json.loads(rows[0].data)["open"] == "sara" and json.loads(rows[1].data)["slot"] == "14"
