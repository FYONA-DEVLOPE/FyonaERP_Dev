"""Sara of the marketers (owner 22-12c): she reads one marketer's figures
only, her drawings are cleaned, the settings keep the videos and her notes,
and the «وقت التسويق» reminders go once at 8:00 and 14:00 of his own clock.
Real PostgreSQL (fixture socket only)."""
import json
from datetime import datetime, timezone
from decimal import Decimal

import pytest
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


def test_a_screen_is_a_real_picture_and_never_invented():
    from app.domain.services import sara_shots
    from app.domain.services.partners import sara
    d = sara.clean_diagram({"kind": "screen", "title": "كيف تقبل الطلب", "shots": [
        {"screen": "home_m", "button": "طلبات التفعيل", "text": "افتح الطلبات"},
        {"screen": "lead_new", "button": "«قبول الطلب»", "text": "اضغط قبول"},
        {"screen": "lead_new", "button": "زر مخترع", "text": "x"},
        {"screen": "admin_panel", "button": "حفظ", "text": "x"}]})
    assert [(s["shot"], s["spot"]) for s in d["shots"]] == [("home_m", "طلبات التفعيل"), ("lead_new", "قبول الطلب")]
    assert d["shots"][1]["text"] == "اضغط قبول" and "زر مخترع" not in json.dumps(d, ensure_ascii=False)
    # an app older than 1.0.20 still finds the first step's rows
    assert [r["label"] for r in d["rows"] if r.get("hl") is True] == ["طلبات التفعيل"] and d["nav"] == sara.NAV
    old = sara.clean_diagram({"kind": "screen", "screen": "lead_new", "highlight": "قبول الطلب"})
    assert old["shots"][0]["shot"] == "lead_new"
    pay = sara.clean_diagram({"kind": "screen", "shots": [{"screen": "pay_pc", "button": "كود المسوق"}]})
    assert pay["app"] == "users" and pay["shots"][0]["spot"] == "كود المسوق"
    assert sara.clean_diagram({"kind": "screen", "screen": "admin_panel"}) is None
    assert sara.clean_diagram({"kind": "screen", "shots": [{"screen": "home", "button": "ما هو موجود"}]}) is None
    # the users' app pictures are not the marketer's app
    assert sara.clean_diagram({"kind": "screen", "shots": [{"screen": "sale", "button": "العميل"}]}) is None
    for name, v in sara_shots.of("partners").items():                       # every picture is offered to her
        assert name in sara.STYLE and all(b in sara.STYLE for b in v["spots"])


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
    hidden = sara.clean_reply(json.dumps({"text": "x", "diagram": {"kind": "screen", "screen": "account", "highlight": "الفريق"}}), tutorials=False)
    assert "الشروحات التعليمية" not in [r.get("label") for r in hidden["diagram"]["rows"]]
    p = sara.system_prompt({"name": "أحمد", "notes": "سعر الكمبيوتر 89 دولار", "has_tutorials": True}, "")
    assert "فالصحيح هو «الباقات والأسعار الآن»" in p                        # a live price wins over a note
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
    assert cfg["training_videos"] == [] and cfg["sara_notes"] == ""      # prices come live, never by hand
    old = config.merged({"sara_notes": config.LEGACY_SARA_NOTES + "\nعرض رمضان"})
    assert old["sara_notes"] == "عرض رمضان"                              # the old fixed price list is dropped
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


def _facts(**over):
    f = {"name": "أحمد علي", "days_since_approval": 40, "has_location": True, "can_request_payout": False,
         "rates": {"mobile": "10", "desktop": "20"}, "areas": ["التحرير", "حدة"], "region": "صنعاء",
         "operations": {"approved": 4, "pending_review": 1, "rejected": 0, "refunded": 0, "approved_mobile": 4,
                        "approved_desktop": 0, "last_7_days": 1, "days_since_last": 5},
         "leads": {"new": 0, "in_progress": 0, "done": 1, "failed": 0, "passed_to_others": 0},
         "team": {"size": 2, "to_next": 3, "next_level": 5}}
    for k, v in over.items():
        f[k] = {**f[k], **v} if isinstance(v, dict) else v
    return f


def test_the_reminders_are_many_and_his_own():
    from datetime import date, timedelta
    from app.domain.services.partners import rush
    day, seen, titles = date(2027, 1, 3), [], set()
    for i in range(365):                                               # one marketer, a whole year
        d = day + timedelta(days=i)
        for hour in (8, 14):
            t, b = rush.compose(_facts(), "me", hour, d, frozenset(seen[-80:]))
            assert "{" not in t + b and len(b) <= 260 and len(t) <= 48, b
            assert rush.is_eid(d) or b not in seen[-80:]
            seen.append(b)
            titles.add(t)
    assert len(set(seen)) >= 500 and len(titles) >= 20
    assert sum("أصحاب" in b or "صديق" in b or "أهلك" in b or "معارف" in b for b in seen) >= 25     # not only shops
    assert sum("«حدة»" in b or "«التحرير»" in b for b in seen) >= 25                                  # his own areas
    assert rush.count_words("لك 5 يوم و1 عملية و2 طلب و12 أيام") == "لك 5 أيام وعملية واحدة وطلبين و12 يوم"
    # What waits for him comes before anything else.
    for i in range(10):
        assert "طلب" in rush.compose(_facts(leads={"new": 2}), "me", 8, day + timedelta(days=i))[1]
    # Two marketers on one day read different words.
    assert len({rush.compose(_facts(), f"p{i}", 14, date(2027, 1, 5))[1] for i in range(40)}) >= 25


def test_the_days_and_the_feasts():
    from datetime import date
    from app.domain.services import hijri
    from app.domain.services.partners import rush
    assert hijri.of(date(2026, 12, 25)) == (1448, 7, 16) and hijri.of(date(2027, 2, 8)) == (1448, 9, 1)
    assert hijri.of(date(2026, 6, 15)) is None
    assert hijri.occasion(date(2027, 3, 9)) == "eid" == hijri.occasion(date(2027, 5, 16))
    assert "رجب" in hijri.describe(date(2026, 12, 25)) and "الجمعة" in hijri.describe(date(2026, 12, 25))
    assert "عيد" in rush.compose(_facts(), "x", 8, date(2027, 3, 9))[0] or "العايدين" in rush.compose(_facts(), "x", 8, date(2027, 3, 9))[0]
    assert "مع" in rush.compose(_facts(), "x", 8, date(2027, 1, 8))[1] and rush.day_key(date(2027, 1, 8)) == "friday"
    named = {hijri.occasion(date.fromordinal(o)) for o in range(date(2026, 7, 1).toordinal(), date(2042, 1, 1).toordinal())}
    assert named - {None, "eid"} <= set(rush.DAY)


def test_what_the_model_writes_is_checked():
    from datetime import date
    from app.domain.services.partners import rush
    mine = json.dumps(rush.brief(_facts(), 14, date(2027, 1, 5)), ensure_ascii=False)
    assert "أحمد" not in mine                                             # never his name
    w = lambda body, title="فكرة لليوم": rush.checked(json.dumps({"title": title, "body": body}), mine, frozenset())  # noqa: E731
    good = "لك 5 أيام بدون عملية. كلّم اليوم صاحبك اللي فتح محل جديد وخذ منه موعد."
    assert w(good) == ("فكرة لليوم", good)
    assert w("بتكسب 900 دولار هالأسبوع لو زرت محلات كثيرة اليوم.") is None      # a figure of its own
    assert w("ادخل على https://x.y وشوف الشرح الكامل هناك يا بطل") is None
    assert w("Go and visit five shops today my friend, good luck") is None
    assert w("قصير") is None and rush.checked("مو JSON", mine, frozenset()) is None
    assert rush.checked(json.dumps({"title": "فكرة لليوم", "body": good}), mine, frozenset({good})) is None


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
        for fact in ("بدون إنترنت", "قارئ الباركود", "المخزن"):           # the real features
            assert fact in system
        # the live part reaches her with every question
        assert "الباقات والأسعار الآن" in system and "حالة الصيانة الآن" in system
        assert f["system"] is not None and other.code not in json.dumps(f["system"], ensure_ascii=False)


async def test_the_two_reminders_are_sent_once_each(pg):  # noqa: F811
    from app.domain.entities.partner_entities import PartnerNotification
    from app.domain.services.partners import sara
    async with S(pg)() as s:
        p = await _partner(s)
        p.geo_country, p.tz_offset_min = "YE", 180
        waiting = await _partner(s, approved=False)
        await s.flush()
        morning = datetime(2026, 12, 23, 5, 2, tzinfo=timezone.utc)
        told = []

        async def write(f, hour, day, seen, last):
            told.append((hour, day.isoformat(), len(last)))
            return "من سارة", "هذي رسالة كتبتها لك على وضعك اليوم."
        assert await sara.rush_tick(s, morning, write=write) == 1
        assert await sara.rush_tick(s, morning.replace(minute=9), write=write) == 0
        assert await sara.rush_tick(s, datetime(2026, 12, 23, 8, 0, tzinfo=timezone.utc), write=write) == 0
        assert await sara.rush_tick(s, datetime(2026, 12, 23, 11, 1, tzinfo=timezone.utc), write=write) == 1
        assert await sara.rush_tick(s, datetime(2026, 12, 24, 5, 1, tzinfo=timezone.utc), write=write) == 1
        rows = (await s.execute(select(PartnerNotification).where(
            PartnerNotification.kind == "sara_rush").order_by(PartnerNotification.created_at))).scalars().all()
        assert [r.partner_id for r in rows] == [p.id] * 3                 # never the one still waiting
        assert waiting.rush_sent is None
        # The model writes the afternoon only; the morning is composed from his facts.
        assert told == [(14, "2026-12-23", 1)] and rows[1].title == "من سارة"
        assert len({r.body for r in rows}) == 3
        # Friday afternoon is left to him; a model that fails or hangs never stops the reminder.
        assert await sara.rush_tick(s, datetime(2026, 12, 25, 11, 1, tzinfo=timezone.utc), write=write) == 0

        async def broken(*_):
            raise RuntimeError("down")
        assert await sara.rush_tick(s, datetime(2026, 12, 26, 11, 1, tzinfo=timezone.utc), write=broken) == 1
        assert json.loads(rows[0].data)["open"] == "sara" and json.loads(rows[1].data)["slot"] == "14"


def test_phone_and_computer_are_told_as_the_owner_said():
    """Owner 23-12: one Business section on both; only the fit differs."""
    from app.domain.services import system_now
    from app.domain.services.partners import sara
    p = sara.system_prompt({"name": "أحمد", "notes": "", "has_tutorials": True}, "")
    assert "قسم الأعمال هو نفسه بنفس المزايا على الجوال" in p
    assert "كلاهما يعمل بدون إنترنت" in p and "كلاهما يقرأ الباركود" in p
    assert "الجوال يناسب المشاريع البسيطة والبقالات" in p and "الكمبيوتر يناسب الكاشير" in p
    assert "نسخة الكمبيوتر تدعم قارئ الباركود" not in p                   # the old, one-sided line is gone
    # an accountant's word is answered with the feature that does its job
    assert "«دفتر الأستاذ»" in p and "بطاقة العميل أو المورد" in p
    assert "ولا تقولي «ما عندي معلومة»" in p and "اسأل الإدارة" not in p
    # every button of the users' app, from the administration's own catalog
    for name in ("فاتورة بيع", "المرتجعات", "المطابقة", "تحليل الصقر", "الميزانية", "الأهداف"):
        assert name in system_now.catalog_text() and name in p


def test_plans_discounts_trial_and_maintenance_are_worded_from_the_live_data():
    from app.domain.services import system_now
    from app.domain.services.partners import sara
    controls = {"maintenance": {"personal": False, "business": False, "all": False, "message": "تحديث قصير"},
                "disabled_buttons": {"personal": ["personal/budget"], "business": ["business/returns/add"]}}
    snap = {"plans": [
                {"key": "personal", "name": "الباقة الشخصية", "opens": system_now.PLAN_OPENS["personal"], "price": 13.0,
                 "currency": "USD", "days": 365, "features": []},
                {"key": "business", "name": "باقة الأعمال", "opens": system_now.PLAN_OPENS["business"], "price": 20.0,
                 "price_now": 15.0, "currency": "USD", "days": 365, "features": ["فواتير بلا حدود"],
                 "discount": {"percent": 25, "ends_on": "2026-12-31"}}],
            "trial": {"enabled": True, "label": "7 أيام"},
            "desktop": {"name": "اشتراك التاجر", "price": 96.0, "base_price": 120.0, "discount_percent": 20,
                        "discount_ends": "2027-01-05", "currency": "USD", "days": 365, "features": [], "trial_days": 0},
            "maintenance": system_now.maintenance_of(controls)}
    plans = system_now.plans_text(snap)
    assert "الباقة الشخصية" in plans and "13 USD لمدة سنة، لا يوجد عليها خصم الآن" in plans
    assert "15 USD لمدة سنة بعد خصم 25% (السعر قبل الخصم 20 USD)، والخصم ينتهي يوم 2026-12-31" in plans
    assert "96 USD لمدة سنة بعد خصم 20% (السعر قبل الخصم 120 USD)، والخصم ينتهي يوم 2027-01-05" in plans
    assert "مفتوحة الآن ومدتها 7 أيام" in plans and "بعد الخصم إن وُجد" in plans
    m = system_now.maintenance_text(snap)
    assert "القسم الشخصي: تحت الصيانة الآن: «الميزانية». وباقي القسم يعمل." in m
    assert "قسم الأعمال: تحت الصيانة الآن: «المرتجعات — إنشاء مرتجع». وباقي القسم يعمل." in m
    assert "رسالة الإدارة عن الصيانة: تحديث قصير" in m and "الكمبيوتر (ويندوز)" in m
    only = system_now.maintenance_text(snap, section="personal")
    assert "الميزانية" in only and "المرتجعات" not in only
    assert "Budget" in system_now.maintenance_text(snap, section="personal", lang="en")
    # a whole section stopped; a trial closed
    stopped = system_now.maintenance_of({"maintenance": {"all": True}})
    assert all(sec["stopped"] for sec in stopped["sections"].values())
    assert "القسم كله تحت الصيانة الآن" in system_now.maintenance_text({"maintenance": stopped})
    assert "مقفلة الآن من الإدارة" in system_now.plans_text({**snap, "trial": {"enabled": False, "label": ""}})
    p = sara.system_prompt({"name": "أحمد", "notes": "", "has_tutorials": True, "system": snap}, "")
    assert "15 USD" in p and "«الميزانية»" in p and "مدتها 7 أيام" in p
    assert '"system"' not in p                                              # worded, never dumped raw


async def test_the_live_snapshot_follows_the_administration(pg):  # noqa: F811
    """A price, a discount, the trial or a stopped button changed by the
    administration is what Sara is handed next — no code change."""
    from datetime import timedelta
    from app.domain.entities.admin_entities import Plan
    from app.domain.services import system_now
    from app.domain.services.admin_settings_service import AdminSettingsService
    from app.domain.entities.payment_entities import AppSetting
    today = datetime.now(timezone.utc).date()
    async with pg.begin() as conn:
        await conn.run_sync(lambda c: [t.__table__.create(c, checkfirst=True) for t in (Plan, AppSetting)])
    system_now.forget()
    async with S(pg)() as s:
        for row in (await s.execute(select(Plan))).scalars().all():
            row.is_active = False
        s.add(Plan(name="باقة الأعمال", name_en="Business", package_type="business", price_yearly=20, currency="USD",
                   duration_days=365, is_active=True, features=json.dumps(["فواتير بلا حدود"], ensure_ascii=False)))
        s.add(Plan(name="الباقة الشخصية", name_en="Personal", package_type="personal", price_yearly=13, currency="USD",
                   duration_days=365, is_active=True))
        s.add(Plan(name="Free plan", name_en="Free plan", package_type="free", price_yearly=0, is_active=True))
        await s.flush()
        svc = AdminSettingsService(s)
        await svc.save_controls({
            "trial": {"enabled": True, "unit": "days", "value": 7},
            "discounts": {"business": {"percent": 25, "starts_on": str(today - timedelta(days=1)),
                                       "ends_on": str(today + timedelta(days=3))},
                          "personal": {"percent": 50, "starts_on": str(today + timedelta(days=2)),
                                       "ends_on": str(today + timedelta(days=9))},
                          "desktop": {"percent": 20, "starts_on": str(today), "ends_on": str(today + timedelta(days=5))}},
            "disabled_buttons": {"personal": [], "business": ["business/returns"]},
            "desktop": {"price": 120}})
        snap = await system_now.snapshot(s, fresh=True)
        assert [p["key"] for p in snap["plans"]] == ["personal", "business"]            # the free row is not a plan to sell
        personal, business = snap["plans"]
        assert "discount" not in personal and personal["price"] == 13                    # its discount has not started
        assert business["price_now"] == 15 and business["discount"]["percent"] == 25
        assert business["discount"]["ends_on"] == str(today + timedelta(days=3)) and business["features"] == ["فواتير بلا حدود"]
        assert snap["trial"] == {"enabled": True, "label": "7 أيام"}
        assert snap["desktop"]["price"] == 96 and snap["desktop"]["base_price"] == 120
        assert snap["desktop"]["discount_percent"] == 20
        assert [b["ar"] for b in snap["maintenance"]["sections"]["business"]["buttons"]] == ["المرتجعات"]
        # the administration changes its mind: the next snapshot says so
        await svc.save_controls({"trial": {"enabled": False, "unit": "days", "value": 7}, "discounts": {},
                                 "maintenance": {"personal": True, "business": False, "all": False, "message": ""},
                                 "disabled_buttons": {"personal": [], "business": []}})
        assert (await system_now.snapshot(s))["trial"]["enabled"] is True                # within the minute: the kept copy
        snap = await system_now.snapshot(s, fresh=True)
        assert snap["trial"]["enabled"] is False and "discount" not in snap["plans"][1]
        assert snap["desktop"]["price"] == 120 and snap["desktop"]["discount_percent"] == 0
        assert snap["maintenance"]["sections"]["personal"]["stopped"] is True
        assert snap["maintenance"]["sections"]["business"]["buttons"] == []
        # the users' Sara: told about her own section only
        rule = await system_now.user_maintenance_rule(s, "personal")
        assert "القسم الشخصي: القسم كله تحت الصيانة الآن" in rule and "قسم الأعمال" not in rule
        assert "everything works" in await system_now.user_maintenance_rule(s, "business", "en")
        system_now.forget()


def test_counting_is_reconciliation_with_its_real_pictures():
    """Owner 26-12: «من وين يدخل التاجر للجرد» was sent to a «الجرد السريع» the
    app does not have. It is «المطابقة» on the Home page, in two kinds."""
    from app.domain.services import system_now
    from app.domain.services.partners import sara

    def spots(q, lang="ar"):
        view = sara.count_shots(q, lang)
        return [(s["shot"], s["spot"]) for s in view["shots"]] if view else None

    home = ("u_home", "المطابقة")
    stock, cash = ("u_reconciliation", "مطابقة المخزون"), ("u_reconciliation", "مطابقة الحسابات البنكية والكاش")
    assert spots("من وين يدخل التاجر للجرد") == [home, stock, cash]
    assert spots("where does the merchant do the stock count?", "en")[:2] == [home, stock]
    assert spots("كيف يسوي جرد المخزون")[:2] == [home, stock] and cash not in spots("كيف يسوي جرد المخزون")
    assert spots("وين جرد الكاش والبنوك") == [home, cash, ("u_recon_bank", "بدء المطابقة")]
    assert spots("كيف الجرد في الكمبيوتر") == [("u_d_home", "المطابقة"), ("u_d_reconciliation", "مطابقة المخزون"),
                                              ("u_d_reconciliation", "مطابقة الحسابات البنكية والكاش")]
    for q in ("كيف أشرح للتاجر فايدة الجرد؟", "كيف أضيف منتج", "مجرد سؤال: كيف أطلب الصرف", "السلام عليكم"):
        assert spots(q) is None, q
    for lang in ("ar", "en"):
        assert "مكتوب عليه «المطابقة»" in sara.count_shots("وين الجرد")["shots"][0]["text"]
        assert system_now.RECON_RULE[lang] in sara.system_prompt({"name": "أ", "notes": "", "has_tutorials": True}, "", lang)
    everything = system_now.FEATURES + system_now.catalog_text()
    assert "الجرد السريع" not in everything and "المخزن:" not in everything
    assert sara._no_quick_count("افتح «الجرد السريع» أو «مطابقة المخزون»") == "افتح «مطابقة المخزون»"
    assert sara._no_quick_count("ما عندنا شيء اسمه «الجرد السريع»") == "ما عندنا شيء اسمه «الجرد السريع»"
    assert "المطابقة" in sara.knowledge_for("من وين يدخل التاجر للجرد")


def test_a_feature_not_found_at_the_merchant_is_switched_off_in_customization():
    """Owner 26-12: a feature the merchant switched off is not a feature the
    system lacks — she says where its switch is, with the real pictures."""
    from app.domain.services import sara_names, sara_shots
    from app.domain.services.partners import sara

    def ask(q, *earlier, lang="ar"):
        out = sara.customize_shots(q, list(earlier), lang)
        return (out[0], [(s["shot"], s["spot"]) for s in out[1]["shots"]]) if out else None

    way = [("u_home", "الملف الشخصي"), ("u_settings_2", "تخصيص الأعمال")]
    text, shots = ask("ما لقيت المرتجعات عند التاجر")
    assert shots == way + [("u_customize", "المرتجعات")] and "«تخصيص الأعمال»" in text and "«المرتجعات»" in text
    assert ask("قال لي ما حصلها", "وين التاجر يدخل الموظفين؟")[1] == way + [("u_customize_2", "الموظفون")]
    assert ask("ما ظهر له زر الجرد")[1] == way + [("u_customize", "المخزون"), ("u_customize_2", "المطابقة")]
    assert ask("I can't find the suppliers button at the merchant", lang="en")[1] == way + [("u_customize", "فواتير الشراء")]
    assert ask("الديون مش موجودة عند التاجر")[1] == way + [("u_customize", "الديون")]
    assert ask("ما لقيت الفروع عند التاجر في الكمبيوتر")[1][-1] == ("u_d_customize_2", "الفروع")
    assert ask("كيف يفتح التاجر تخصيص الأعمال")[1] == way
    assert ask("التاجر ما عنده زر المطابقة")[1][:2] == way
    assert ask("ما ظهر له زر الجرد")[0].startswith("الجرد في تطبيقنا اسمه «المطابقة»")
    assert ask("ما لقيت الجرد السريع عند التاجر") is None and sara.count_shots("ما لقيت الجرد السريع عند التاجر", "ar")
    for q in ("التاجر ما عنده موظفين كيف أقنعه", "ما لقيت طلب الصرف", "ما لقيت العملاء", "كيف أضيف منتج", "ما حصلت كود المسوق عند التاجر", "السلام عليكم"):
        assert ask(q) is None, q
    # every switch has its real picture, on the phone and on the computer
    for key, v in sara_names.SWITCHES.items():
        for pre in ("", "d_"):
            assert any(v[0] in sara_shots.catalog()[pre + n]["spots"] for n in ("customize", "customize_2")), (pre, key)
    p = sara.system_prompt({"name": "أ", "notes": "", "has_tutorials": True}, "")
    assert sara_names.CUSTOMIZE_RULE["ar"] in p and sara_names.GLOSSARY in p


@pytest.mark.parametrize("words,switch", [
    ("stocktaking", "inventory"), ("جرد المستودع", "inventory"), ("accounts receivable", "debts"), ("بيع آجل", "sales"),
    ("ذمم", "debts"), ("مردودات المبيعات", "returns"), ("credit note", "returns"), ("vendors", "purchases"),
    ("payroll", "employees"), ("نثريات", "incomeExpense"), ("bank reconciliation", "reconciliation"), ("الصقر", "inventory"),
])
def test_other_names_reach_our_feature(words, switch):
    from app.domain.services import sara_names
    assert switch in sara_names.switches_of(words)


def test_a_switched_off_page_gets_the_button_to_its_switch():
    from app.api.v1 import business_sara as b
    on = b.with_screen_button([], "افتح المخزون", "اضغط الزر", "ar", [])
    off = b.with_screen_button([], "افتح المخزون", "اضغط الزر", "ar", ["inventory"])
    assert on[0]["params"]["route"] == "/inventory" and off[0]["params"]["route"] == "/business/workspace"
    assert "غير مفعّل" in b.workspace_rule(["returns"], "ar") and "المرتجعات" in b.workspace_rule(["returns"], "ar")


def test_the_switches_are_the_ones_the_page_writes():
    from pathlib import Path
    from app.api.v1.business_sara import WORKSPACE_ROUTES
    from app.domain.services import sara_names
    dart = (Path(__file__).resolve().parents[3] / "lib/features/workspace/presentation/workspace_strings.dart").read_text(encoding="utf-8")
    assert set(sara_names.SWITCHES) == set(WORKSPACE_ROUTES)
    for key, v in sara_names.SWITCHES.items():
        assert f"'f_{key}': '{v[0]}'" in dart and f"'f_{key}': '{v[1]}'" in dart, key
