"""«سارة» for the marketers (owner 22-12).

One assistant per marketer: it reads ONLY the signed-in marketer's own
figures (never another marketer's), knows the programme's real rules and the
exact names of the buttons, answers in simple everyday Arabic, and explains
with a drawing the app renders (steps, a flow, two columns, figures).

Also here: the two daily «وقت التسويق» reminders, sent at 8:00 and 14:00 by
each marketer's own clock.
"""
from __future__ import annotations

import json
import re
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Optional

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import get_logger
from app.domain.entities.partner_entities import Partner, PartnerLead, PartnerLeadEvent, PartnerReferral
from app.domain.services.partners import config, core, notify

logger = get_logger("partners_sara")

# ── the drawing the app can render ──
ICONS = ("store", "phone", "pc", "code", "money", "pin", "user", "team", "bank", "check", "close", "swap",
         "bell", "doc", "wallet", "walk", "star", "chart", "chat", "play", "time", "gift", "search", "up")
KINDS = ("steps", "flow", "compare", "stats")
MAX_ITEMS = 6


def _txt(v, limit: int) -> str:
    return " ".join(str(v or "").split())[:limit]


def clean_diagram(raw) -> Optional[dict]:
    """Only what the app can draw; anything else is dropped (never trusted)."""
    if not isinstance(raw, dict) or raw.get("kind") not in KINDS:
        return None
    kind = raw["kind"]
    out: dict = {"kind": kind, "title": _txt(raw.get("title"), 60)}

    def items(src) -> list:
        rows = []
        for it in src if isinstance(src, list) else []:
            if not isinstance(it, dict):
                continue
            title = _txt(it.get("title"), 60)
            if not title:
                continue
            icon = it.get("icon") if it.get("icon") in ICONS else "check"
            row = {"icon": icon, "title": title, "sub": _txt(it.get("sub"), 120)}
            if kind == "stats":
                row["value"] = _txt(it.get("value"), 16)
            rows.append(row)
        return rows[:MAX_ITEMS]

    if kind == "compare":
        cols = []
        for col in (raw.get("columns") if isinstance(raw.get("columns"), list) else [])[:2]:
            if isinstance(col, dict) and _txt(col.get("title"), 30):
                cols.append({"title": _txt(col.get("title"), 30), "good": bool(col.get("good")),
                             "items": [r["title"] for r in items([{"title": x} if isinstance(x, str) else x
                                                                  for x in (col.get("items") or [])])][:5]})
        if len(cols) != 2 or not all(c["items"] for c in cols):
            return None
        out["columns"] = cols
        return out
    rows = items(raw.get("items"))
    if len(rows) < 2:
        return None
    out["items"] = rows
    return out


def _loose(raw: str) -> Optional[dict]:
    """The answer as a dict, also when the model wrote it loosely:
    text around the JSON, or `{"text": …} diagram: {…} tips: […]`."""
    raw = raw or ""
    start = raw.find("{")
    if start < 0:
        return None
    dec = json.JSONDecoder()
    try:
        data, end = dec.raw_decode(raw[start:])
    except ValueError:
        return None
    if not isinstance(data, dict):
        return None
    rest = raw[start + end:]
    for key in ("diagram", "tips"):
        if key in data:
            continue
        m = re.search(r'"?%s"?\s*:\s*(?=[\[{])' % key, rest)
        if m:
            try:
                data[key], _ = dec.raw_decode(rest[m.end():])
            except ValueError:
                pass
    return data


def clean_reply(raw: str) -> dict:
    """The model's answer → {text, diagram, tips}. A broken answer is still shown as text."""
    data = _loose(raw)
    if data is None or not str(data.get("text") or "").strip():
        text = _txt(raw, 900) if data is None and "{" not in (raw or "") else ""
        return {"text": text or "ما قدرت أجاوب الآن، جرّب مرة ثانية.", "diagram": None, "tips": []}
    text = str(data.get("text") or "").strip()[:900]
    tips = [_txt(t, 60) for t in (data.get("tips") if isinstance(data.get("tips"), list) else []) if _txt(t, 60)][:3]
    return {"text": text, "diagram": clean_diagram(data.get("diagram")), "tips": tips}


# ── the marketer's own figures ──

def _f(v) -> str:
    return format(Decimal(str(v or 0)).normalize(), "f")


async def facts(db: AsyncSession, p: Partner) -> dict:
    """Everything Sara may know about THIS marketer. Every query is bound to p.id."""
    cfg = await config.load(db)
    size = await core.team_size(db, p.id)
    ops = dict((await db.execute(select(PartnerReferral.status, func.count()).where(
        PartnerReferral.partner_id == p.id).group_by(PartnerReferral.status))).all())
    by_product = dict((await db.execute(select(PartnerReferral.product, func.count()).where(
        PartnerReferral.partner_id == p.id, PartnerReferral.status == "approved")
        .group_by(PartnerReferral.product))).all())
    last_op = (await db.execute(select(func.max(PartnerReferral.created_at)).where(
        PartnerReferral.partner_id == p.id))).scalar()
    week = datetime.now(timezone.utc) - timedelta(days=7)
    week_ops = (await db.execute(select(func.count()).where(
        PartnerReferral.partner_id == p.id, PartnerReferral.created_at >= week))).scalar() or 0
    leads = dict((await db.execute(select(PartnerLead.status, func.count()).where(
        PartnerLead.partner_id == p.id).group_by(PartnerLead.status))).all())
    passed = (await db.execute(select(func.count()).where(
        PartnerLeadEvent.partner_id == p.id, PartnerLeadEvent.action == "transferred"))).scalar() or 0
    bal = await core.balances(db, p.id)
    usd = bal.get("usd") or {}
    cur_t, nxt_t = config.tier_for(cfg, size), config.next_tier(cfg, size)
    now = datetime.now(timezone.utc)
    return {
        "name": p.full_name, "code": p.code,
        "days_since_approval": (now - p.approved_at).days if p.approved_at else None,
        "rates": {"mobile": _f(core.rate_of(cfg, p, "mobile", "business", size)),
                  "desktop": _f(core.rate_of(cfg, p, "desktop", "desktop", size))},
        "base_rates": {"mobile": _f(core.rate_of(cfg, p, "mobile", "business")),
                       "desktop": _f(core.rate_of(cfg, p, "desktop", "desktop"))},
        "team": {"size": size,
                 "levels": [{"members": t["members"], "mobile": _f(t["rate_mobile"]), "desktop": _f(t["rate_desktop"])}
                            for t in cfg.get("team_tiers") or []],
                 "current_level": cur_t["members"] if cur_t else None,
                 "next_level": nxt_t["members"] if nxt_t else None,
                 "to_next": (nxt_t["members"] - size) if nxt_t else None,
                 "has_leader": p.sponsor_id is not None},
        "operations": {"approved": int(ops.get("approved", 0)), "pending_review": int(ops.get("pending_review", 0)),
                       "rejected": int(ops.get("rejected", 0)), "refunded": int(ops.get("refunded", 0)),
                       "approved_mobile": int(by_product.get("mobile", 0)),
                       "approved_desktop": int(by_product.get("desktop", 0)),
                       "last_7_days": int(week_ops),
                       "days_since_last": (now - last_op).days if last_op else None},
        "leads": {"new": int(leads.get("new", 0)), "in_progress": int(leads.get("in_progress", 0)),
                  "done": int(leads.get("done", 0)), "failed": int(leads.get("failed", 0)),
                  "passed_to_others": int(passed)},
        "balance_usd": {"available": str(usd.get("available", "0")), "pending": str(usd.get("pending", "0")),
                        "paid": str(usd.get("paid", "0"))},
        "min_payout_usd": str(bal.get("min_payout_usd") or cfg["min_payout_usd"]),
        "can_request_payout": bool(bal.get("can_request_payout")),
        "has_location": bool(p.geo_country),
        "notes": cfg.get("sara_notes") or "",
    }


def advice(f: dict) -> list[dict]:
    """Plain rules on his own figures: what the «نصيحة اليوم» cards say (no model)."""
    out = []
    lead, ops, team = f["leads"], f["operations"], f["team"]
    if lead["new"]:
        out.append({"icon": "bell", "title": f"معك {lead['new']} طلب تفعيل جديد",
                    "sub": "افتح «طلبات التفعيل» واضغط «قبول الطلب» قبل ما يتأخر التاجر."})
    if lead["in_progress"]:
        out.append({"icon": "walk", "title": f"{lead['in_progress']} طلب قيد التنفيذ",
                    "sub": "زور التاجر اليوم، وبعد التفعيل اضغط «تم التنفيذ»."})
    if not f["has_location"]:
        out.append({"icon": "pin", "title": "حدّد مناطق التسويق",
                    "sub": "من «الحساب» ← «مناطق التسويق» عشان توصلك طلبات التجار القريبين منك."})
    if ops["approved"] == 0 and ops["pending_review"] == 0:
        out.append({"icon": "store", "title": "ابدأ بأول تاجر اليوم",
                    "sub": "زور ٥ محلات قريبة منك، وخلّي التاجر يكتب كودك في «كود المسوق» وقت الدفع."})
    elif ops["days_since_last"] is not None and ops["days_since_last"] >= 3:
        out.append({"icon": "time", "title": f"لك {ops['days_since_last']} يوم بدون عملية",
                    "sub": "ارجع لتاجر زرته قبل وما اشترك، كثير منهم يشترك في الزيارة الثانية."})
    if ops["rejected"] >= 2 and ops["rejected"] >= ops["approved"]:
        out.append({"icon": "doc", "title": "عملياتك المرفوضة كثيرة",
                    "sub": "خلّيك جنب التاجر وقت الدفع وتأكد إن صورة السند واضحة قبل الإرسال."})
    if lead["failed"] >= 2 and lead["failed"] > lead["done"]:
        out.append({"icon": "chat", "title": "طلبات كثيرة ما تنفذت",
                    "sub": "اسألني «كيف أقنع التاجر» وأعطيك طريقة مجرّبة."})
    if ops["approved"] and ops["approved_desktop"] == 0:
        out.append({"icon": "pc", "title": "جرّب تبيع نسخة الكمبيوتر",
                    "sub": f"نسبتك فيها {f['rates']['desktop']}% — أعلى من الجوال."})
    if team["to_next"]:
        out.append({"icon": "team", "title": f"باقي {team['to_next']} أعضاء لمستوى {team['next_level']}",
                    "sub": "من «الفريق» اضغط «إضافة عضو للفريق» وشارك رقمك."})
    if f["can_request_payout"]:
        out.append({"icon": "wallet", "title": "رصيدك جاهز للصرف",
                    "sub": "من «الرئيسية» اضغط «طلب الصرف»."})
    if not out:
        out.append({"icon": "star", "title": "شغلك ماشي تمام",
                    "sub": "كمّل بنفس الهمة وزد زيارة تاجرين جدد اليوم."})
    return out[:3]


# ── what Sara is told ──

LABELS = """أسماء الأزرار والشاشات — اكتبها حرفياً كما هي بين «» ولا تغيّر أي حرف ولا تخترع اسماً غير موجود هنا:
تطبيق المسوقين (FYONA Partners):
- الشريط السفلي: «الرئيسية» «العمليات» «العملاء» «التقارير» «الحساب».
- في «الرئيسية»: «ملخص أرباحك» (فيه «صافي الربح» «المصروف» «الرصيد المتاح» «قيد المراجعة»)، والأزرار «طلب الصرف» «طلبات الصرف» «بنكي»، وبطاقة «طلبات التفعيل».
- في «طلبات التفعيل»: حالات الطلب «طلب جديد» «قيد التنفيذ» «تم التنفيذ» «فشل في التنفيذ» «منقول» «منقول إليك». أزرار الطلب: «قبول الطلب»، «رفض ونقل إلى مسوق آخر»، «تم التنفيذ»، «فشل التنفيذ» (يطلب «سبب فشل التنفيذ» ثم «إرسال للإدارة»)، «نقل إلى مسوق آخر»، «نسخ رقم التاجر».
- في «الحساب»: «كودك التسويقي»، «سارة»، «الفيديوهات التعليمية»، «الفريق»، «مناطق التسويق»، «تسجيل الخروج».
- في «الفريق»: «مزايا الفريق»، «نسبتك بدون فريق»، «فريقك»، «إضافة عضو للفريق»، «نسبة واحدة للكل»، ولكل عضو «يستلم من عمولة اشتراك الجوال» و«يستلم من عمولة اشتراك الكمبيوتر» ثم «حفظ».
تطبيق المستخدمين (التاجر) — مكان الكود:
- في الجوال: صفحة «طرق الدفع» ← بطاقة حمراء «كود المسوق» (مكتوب جنبها «اختياري») يفتحها التاجر ويكتب الكود ← «إرسال طلب الاشتراك». وقبلها يرفع السند من «اضغط هنا لرفع سند الدفع».
- في الكمبيوتر (ويندوز): صفحة «تفعيل اشتراك التاجر» ← «تحويل بنكي» ← «اضغط لإرفاق صور الإشعار» ← خانة «كود المسوق» ← «إرسال الطلب للمراجعة»."""

RULES = """قواعد البرنامج (حقائق ثابتة — لا تزد عليها ولا تنقص):
- المسوق يربح نسبة من المبلغ الذي دفعه التاجر فعلاً في اشتراكه، بشرط أن يكتب التاجر كود المسوق في خانة «كود المسوق» وقت الدفع. بدون الكود لا تُحسب العملية للمسوق.
- للجوال نسبة وللكمبيوتر نسبة. نسب هذا المسوق مكتوبة في بياناته بالأسفل — استخدمها هي فقط.
- العملية تظهر في «العمليات» «قيد المراجعة» ثم تُقبل أو تُرفض من الإدارة؛ العمولة تدخل الرصيد بعد القبول.
- الصرف: من «طلب الصرف» عند وصول الرصيد المتاح إلى الحد الأدنى للصرف (مكتوب في بياناته)، ويُحوَّل إلى حسابه البنكي المسجّل في «بنكي».
- طلبات التفعيل: تجار ترسلهم الإدارة للمسوق الأقرب. المسوق يقبل الطلب ثم يزور التاجر ثم يضغط «تم التنفيذ»، أو «فشل التنفيذ» مع السبب. من لا يستطيع يضغط «رفض ونقل إلى مسوق آخر» ويختار مسوقاً من نفس المنطقة.
- الفريق: المسوق الجديد يكتب كود أو رقم المسوق عند التسجيل فيصير عضواً في فريقه بعد اعتماد الإدارة. كلما زاد عدد الأعضاء المعتمدين ارتفعت نسبة القائد حسب المستويات (مكتوبة في بياناته). والقائد يحدد لكل عضو كم يستلم من عمولة الجوال وكم من عمولة الكمبيوتر، والباقي حصة القائد تدخل رصيده تلقائياً.
- تغيير مناطق التسويق بعد أول اختيار يُرفع طلباً للإدارة."""

# What the system does — the description published for the users' app
# (store/play/metadata/ar/full_description.txt), nothing added.
SYSTEM = """ما يقدمه نظام FYONA للتاجر (حقائق منشورة — لا تزيدي عليها):
- تطبيق واحد يجمع الحسابات الشخصية وإدارة النشاط التجاري، بالعربية والإنجليزية، ويعمل حتى بدون إنترنت: يسجّل التاجر عملياته في أي وقت وتتزامن تلقائياً بين أجهزته عند عودة الاتصال دون فقدان أو تكرار.
- قسم الأعمال: فواتير البيع والشراء والمرتجعات؛ العملاء والموردون مع ربطهم بالتطبيق لمتابعة الديون والعمليات مباشرة؛ المخزون والأصناف لكل فرع والتحويل بين الفروع؛ البنوك والصناديق والمطابقة؛ إدارة الفروع (إنشاء الفروع والتبديل بينها أو عرضها كلها معاً)؛ إدارة الموظفين (صلاحيات لكل موظف، ورواتب)؛ تقارير المبيعات والأرباح والديون.
- القسم الشخصي: البنوك والمحافظ بأكثر من عملة مع أسعار صرف محدّثة بينها الريال اليمني القديم والجديد؛ الدخل والمصروفات والتحويلات؛ الديون لك وعليك مع جدولة السداد والتذكير؛ الأهداف والادخار والميزانيات الشهرية والمعاملات المتكررة؛ «حساباتي مع التجار»: كل طرف يتابع حسابه من جواله أولاً بأول؛ تقارير وكشوف حساب تُطبع وتُشارك.
- نسخ احتياطي واستعادة: يحتفظ التاجر بنسخة من بياناته ويستعيدها على جهاز جديد.
- الاشتراك بباقات سنوية مع فترة تجربة، وطرق الدفع المتاحة تظهر داخل التطبيق.
- يوجد النظام على الجوال (أندرويد وآيفون) وعلى الكمبيوتر (ويندوز)، ونسخة الكمبيوتر تدعم قارئ الباركود في البيع."""

STYLE = """أنتِ «سارة»، مسوّقة محترفة ومدرّبة مسوقي FYONA. تكلّمي باللهجة اليمنية الشعبية البسيطة (مثل: ايش، تشتي، عشان، خلّيك، دحين، تمام)، لا فصحى ولا كلام رسمي.
- الجواب قصير جداً: سطرين إلى أربعة. لا قوائم طويلة ولا مقدمات.
- الشرح بالرسم أولاً: في أغلب الأجوبة ارسمي رسمة في diagram (خطوات، مسار، مقارنة، أرقام) واجعلي النص سطرين فقط. اتركي diagram فارغاً (null) فقط في السلام أو الاعتذار أو جواب من كلمة.
- الرسمة تكمل النص ولا تكرره، وعناوينها قصيرة.
- لا تذكري أي معلومة عن النظام غير موجودة في «ما يقدمه نظام FYONA» أو «قواعد البرنامج» أو «معلومات النظام» أو «ملاحظات الإدارة». إذا ما عندك المعلومة قولي: «هذي ما عندي فيها معلومة أكيدة، اسأل الإدارة» ولا تخمّني. ممنوع اختراع أسعار أو نسب أو عروض أو مميزات.
- الأسعار والعروض: فقط إن كانت مكتوبة في «ملاحظات الإدارة».
- عند ذكر زر أو شاشة: الاسم الحرفي من «أسماء الأزرار» بين «».
- انصحيه بناءً على بياناته هو فقط (أرقامه بالأسفل). لا تتكلمي عن أي مسوق آخر ولا عن بيانات غيره، وإن سأل عن بيانات غيره اعتذري.
- في الإقناع: علّميه أسلوب مهذب وصادق؛ يسأل التاجر عن مشكلته (ديون ضايعة، جرد، موظفين) ثم يريه الحل في النظام. ممنوع وعود كاذبة للتاجر.
- إن كتب بالإنجليزية أجيبي بإنجليزية بسيطة.

أعيدي JSON فقط بهذا الشكل:
{"text": "الجواب القصير", "diagram": null أو رسمة, "tips": ["سؤال قصير", "..."]}
tips: سؤالان قصيران يسألهما المسوق لكِ أنتِ بعد هذا الجواب (ليست جملاً يقولها للتاجر).
أنواع الرسمة:
- خطوات مرقمة: {"kind":"steps","title":"…","items":[{"icon":"…","title":"…","sub":"…"}]}
- مسار بأسهم (من ← إلى): {"kind":"flow","title":"…","items":[{"icon":"…","title":"…","sub":"…"}]}
- مقارنة عمودين: {"kind":"compare","title":"…","columns":[{"title":"…","good":false,"items":["…"]},{"title":"…","good":true,"items":["…"]}]}
- أرقام: {"kind":"stats","title":"…","items":[{"icon":"…","title":"…","value":"…","sub":"…"}]}
العناوين قصيرة (٤ كلمات تقريباً)، والعناصر من ٢ إلى ٥. الأيقونات المسموحة فقط: """ + " ".join(ICONS)


def system_prompt(f: dict, knowledge: str) -> str:
    mine = json.dumps({k: v for k, v in f.items() if k != "notes"}, ensure_ascii=False)
    parts = [STYLE, SYSTEM, RULES, LABELS, "بيانات هذا المسوق فقط (JSON):\n" + mine]
    if f.get("notes"):
        parts.append("ملاحظات الإدارة (حقائق معتمدة):\n" + f["notes"])
    if knowledge:
        parts.append("معلومات النظام (تطبيق التاجر) المتعلقة بالسؤال:\n" + knowledge)
    return "\n\n".join(parts)


def knowledge_for(question: str) -> str:
    """What the users' system really does, from the same knowledge Sara of the users' app reads."""
    try:
        from app.domain.services import knowledge_base as kb
        hits = kb.search_knowledge(question, account_type="business")[:4]
        names = [h["name"] for h in hits if h.get("score", 0) >= 3 and h.get("name") in kb.APP_KNOWLEDGE]
        return kb.format_knowledge_for_prompt(names)[:3500]
    except Exception as exc:  # noqa: BLE001 - knowledge never breaks an answer
        logger.warning("partner_sara_knowledge_failed", error=str(exc))
        return ""


class SaraUnavailable(Exception):
    pass


async def answer(db: AsyncSession, p: Partner, message: str, history: list[dict], *, ask=None) -> dict:
    """One answer for this marketer. [ask] replaces the model in tests."""
    f = await facts(db, p)
    # One system message and one user message: the talk so far is quoted
    # inside the question, so every answer comes in the same shape (with a
    # drawing) and never copies the shape of an earlier turn.
    said = []
    for h in history[-8:]:
        text = _txt(h.get("text"), 600)
        if text:
            said.append(("سارة: " if h.get("role") == "assistant" else "المسوق: ") + text)
    ask_now = message.strip()[:1200]
    if said:
        ask_now = "المحادثة السابقة:\n" + "\n".join(said) + "\n\nسؤال المسوق الآن: " + ask_now
    msgs = [{"role": "system", "content": system_prompt(f, knowledge_for(message))},
            {"role": "user", "content": ask_now}]
    try:
        raw = await (ask or _ask_model)(msgs, message)
    except SaraUnavailable:
        raise
    except Exception as exc:  # noqa: BLE001
        logger.warning("partner_sara_model_failed", error=str(exc)[:300])
        raise SaraUnavailable() from exc
    return clean_reply(raw)


async def _ask_model(msgs: list[dict], question: str) -> str:
    from app.core.config import settings
    from app.domain.services import sara_model
    if not (settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY):
        raise SaraUnavailable()
    opts = sara_model.options(question)
    client = sara_model.client()
    res = await client.chat.completions.create(messages=msgs, response_format={"type": "json_object"}, **opts)
    raw = (res.choices[0].message.content or "").strip()
    if not raw:
        # The JSON mode sometimes answers with nothing: once more, plainly.
        logger.warning("partner_sara_empty_answer", finish=str(res.choices[0].finish_reason))
        opts = {**opts, "reasoning_effort": "low", "extra_body": {"thinking": {"type": "disabled"}}}
        res = await client.chat.completions.create(messages=msgs, response_format={"type": "json_object"}, **opts)
        raw = (res.choices[0].message.content or "").strip()
    if not raw:
        raise SaraUnavailable()
    return raw


# ── «وقت التسويق»: 8:00 and 14:00 by the marketer's own clock ──

SLOTS = (8, 14)
WINDOW_MIN = 25
# Where the app has not told its clock yet: the countries' usual offsets.
COUNTRY_OFFSET = {"YE": 180, "SA": 180, "SY": 180, "IQ": 180, "KW": 180, "QA": 180, "BH": 180, "JO": 180,
                  "PS": 120, "LB": 120, "EG": 120, "LY": 120, "SD": 120, "AE": 240, "OM": 240,
                  "TN": 60, "DZ": 60, "MA": 60, "TR": 180}

MORNING = (
    ("صباح الرزق يا {name} ☀️", "الساعة ٨ والمحلات تفتح دحين — انطلق وابدأ بأول تاجر."),
    ("يلا يا {name} وقت التسويق", "التاجر الصبح رايق ويسمعك. زور ٥ محلات قبل الظهر."),
    ("قم يا بطل، الرزق يشتي حركة", "أول زيارة أصعب وحدة، وبعدها تمشي لحالها. توكل على الله."),
    ("صباح الهمة يا {name}", "خذ جوالك وكودك وانزل السوق، اليوم يومك."),
    ("السوق فتح يا {name}", "كل تاجر تزوره اليوم ممكن يكون عمولة بكرة. لا تأجّل."),
    ("ابدأ يومك صح", "حدّد ٣ محلات قريبة منك وامشِ عليها وحدة وحدة."),
    ("يا {name} الصباح للشطّار", "اللي ينزل بدري يلقى التاجر فاضي. يلا تحرّك."),
)
AFTERNOON = (
    ("الساعة ٢ يا {name} — الجولة الثانية", "بعد الظهر التاجر مرتاح، ارجع للي قال لك «بفكر» وخلّص معه."),
    ("وقت الذروة الثاني دحين", "لا تخلّي اليوم يروح، باقي معك وقت لتاجرين على الأقل."),
    ("يلا يا {name} كمّل شغلك", "اللي زرتهم الصبح وما اشتركوا، مرّ عليهم مرة ثانية."),
    ("العصر وقت الصفقات", "التاجر دحين يحسب مبيعاته — وقت مناسب تريه كيف النظام يرتب له حسابه."),
    ("لا توقف يا بطل", "زيارة وحدة زيادة اليوم تفرق في رصيدك آخر الشهر."),
    ("الجولة الثانية يا {name}", "ابدأ بأقرب محل لك دحين، وخلّي كودك جاهز."),
    ("باقي في اليوم رزق", "انزل ساعتين بعد الظهر وشوف الفرق بنفسك."),
)


def offset_of(p: Partner) -> int:
    v = getattr(p, "tz_offset_min", None)
    if v is not None and -720 <= int(v) <= 840:
        return int(v)
    return COUNTRY_OFFSET.get((p.geo_country or "").upper(), 180)


def due_slot(p: Partner, now_utc: datetime) -> Optional[tuple[str, int]]:
    """(stamp, hour) when one of his two reminders is due right now and not sent yet."""
    local = now_utc + timedelta(minutes=offset_of(p))
    for hour in SLOTS:
        if local.hour == hour and local.minute < WINDOW_MIN:
            stamp = f"{local.date().isoformat()}:{hour}"
            return None if (p.rush_sent or "") == stamp else (stamp, hour)
    return None


def rush_text(p: Partner, hour: int, day: int, new_leads: int) -> tuple[str, str]:
    pool = MORNING if hour == 8 else AFTERNOON
    title, body = pool[day % len(pool)]
    first = (p.full_name or "").split()[0] if (p.full_name or "").strip() else "بطل"
    if new_leads:
        body = f"معك {new_leads} طلب تفعيل جديد ينتظرك في «طلبات التفعيل» — ابدأ به. " + body
    return title.format(name=first), body.format(name=first)


async def rush_tick(db: AsyncSession, now_utc: Optional[datetime] = None) -> int:
    """Send the reminders that became due. Called every minute; each one goes once."""
    now_utc = now_utc or datetime.now(timezone.utc)
    rows = (await db.execute(select(Partner).where(Partner.status == "approved"))).scalars().all()
    due = [(p, d) for p in rows if (d := due_slot(p, now_utc))]
    if not due:
        return 0
    new = dict((await db.execute(select(PartnerLead.partner_id, func.count()).where(
        PartnerLead.status == "new", PartnerLead.partner_id.in_([p.id for p, _ in due]))
        .group_by(PartnerLead.partner_id))).all())
    for p, (stamp, hour) in due:
        p.rush_sent = stamp
        local = now_utc + timedelta(minutes=offset_of(p))
        title, body = rush_text(p, hour, local.toordinal(), int(new.get(p.id, 0)))
        await notify.add(db, p, "sara_rush", ar=(title, body), data={"open": "sara", "slot": str(hour)})
    return len(due)
