"""What the system is RIGHT NOW, read from its own live data (owner 23-12).

Sara — the marketers' and the users' — never answers about plans, prices,
discounts, the free trial or a section under maintenance from memory: she is
handed this snapshot with every question. It is built from the same rows
the apps read (the plans table, the administration's controls, the computer
plan and the maintenance catalog), so a price the administration changes, a
discount it opens, a trial it lengthens or a button it stops reaches her by
itself, with no code change. The catalog of sections is the one the
administration's maintenance page uses: a section added to it or removed
from it is added to or removed from what Sara knows.

Nothing here belongs to a user: only the administration's public settings.
"""
from __future__ import annotations

import json
import time
from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.logging import get_logger

from . import desktop_edition as desk
from . import maintenance_catalog as mcat

logger = get_logger(__name__)

# Refreshed by itself: a change by the administration is known within this.
TTL_SECONDS = 60.0
_CACHE: dict = {"at": 0.0, "data": None}

PLAN_ORDER = ("personal", "business", "premium")
PLAN_AR = {"personal": "الباقة الشخصية", "business": "باقة الأعمال", "premium": "الباقة الشاملة (شخصي + أعمال)"}
PLAN_OPENS = {
    "personal": "تفتح القسم الشخصي على الجوال",
    "business": "تفتح قسم الأعمال على الجوال",
    "premium": "تفتح القسمين معاً على الجوال: الشخصي والأعمال",
}

# Same on the phone and on the computer (owner 23-12): one Business section.
FEATURES = """أقسام النظام وما يفعله كل قسم (هذه هي المزايا الحقيقية — لا تزيدي عليها):
القسم الشخصي (لأي شخص يدير فلوسه): البنوك والمحافظ بأكثر من عملة مع أسعار صرف محدّثة (ومنها الريال اليمني القديم والجديد)؛ الدخل والمصروفات والتحويلات بين الحسابات؛ الديون «لي» و«عليّ» مع جدولة السداد والتذكير؛ الأهداف والادخار؛ الميزانية الشهرية؛ المعاملات المتكررة؛ «حساباتي مع التجار» (يتابع حسابه عند كل تاجر من جواله)؛ تقارير وكشوف حساب تُطبع وتُشارك PDF؛ «سارة» المساعدة.
قسم الأعمال (للتاجر — بقالة، محل، صيدلية، جملة، شركة بفروع):
- فواتير البيع والشراء، والمرتجعات، وتصميم الفاتورة وطباعتها (ورق عادي وحراري) ومشاركتها PDF.
- العملاء والموردون: بطاقة لكل واحد فيها عملياته وديونه، وربط العميل بالتطبيق ليتابع حسابه من جواله، ومحادثة معه.
- الديون: لك وعليك، أقسام للديون، تقارير الديون PDF، إشعارات وتذكير بالسداد.
- المخزون: المنتجات والتصنيفات، أكثر من وحدة للمنتج (حبة/كرتون) بسعر لكل وحدة، باركود، تواريخ الانتهاء والتشغيلات، حد أدنى للتنبيه، «تحليل الصقر» (محلل المخزون)، وحركة كل منتج.
- البنوك والصناديق: أكثر من حساب وأكثر من عملة، كشف حساب لكل بنك/صندوق، إيداع وسحب وتحويل.
- «المطابقة» (هي الجرد عندنا، زرها في الرئيسية) نوعان: «مطابقة المخزون» لجرد البضاعة، و«مطابقة الحسابات البنكية والكاش» لجرد البنوك والصندوق (المسجَّل مقابل الفعلي).
- الدخل والمصروفات والمعاملات.
- التقارير: المبيعات، الأرباح، الديون، المخزون… مع تصدير PDF.
- الموظفون: صلاحيات لكل موظف، رواتب، سُلف، وكل موظف يدخل بحسابه.
- الفروع: إنشاء فروع، التبديل بينها أو عرضها كلها معاً، والتحويل بين الفروع.
- النسخ الاحتياطي والاستعادة على جهاز جديد.
- نقل البيانات (داخل صفحة «النسخ الاحتياطي») زران مختلفان تماماً، لا تخلطي بينهما: «تصدير البيانات» يُخرج بيانات التاجر من النظام في ملف، و«الاستيراد الذكي» يُدخل بيانات من ملف إلى النظام (عملاء، موردين، منتجات، أرصدة). من يريد إخراج بياناته أو تنزيلها في ملف فزره «تصدير البيانات»، وليس «الاستيراد الذكي» أبداً. والقسم الشخصي فيه «تصدير البيانات» فقط.
- «سارة» المساعدة داخل القسم، وشروحات تعليمية بالفيديو داخل التطبيق.
- يعمل بدون إنترنت ثم يتزامن تلقائياً بين الأجهزة عند رجوع الاتصال، بالعربية والإنجليزية، وبعملات العالم.

الجوال والكمبيوتر (حقيقة ثابتة — لا تخالفيها أبداً):
- قسم الأعمال هو نفسه بنفس المزايا على الجوال (أندرويد وآيفون) وعلى الكمبيوتر (ويندوز). كلاهما يعمل بدون إنترنت، وكلاهما يقرأ الباركود (الجوال بالكاميرا، والكمبيوتر بقارئ الباركود). لا تقولي إن ميزة موجودة في واحد وناقصة في الثاني.
- الفرق الوحيد في المناسب لكل تاجر: الجوال يناسب المشاريع البسيطة والبقالات والشركات المتوسطة التي ليس عندها عدد ضخم من المنتجات. الكمبيوتر يناسب الكاشير والمشاريع المتوسطة والكبيرة لأن العمل عليه أسرع (شاشة كبيرة، لوحة مفاتيح واختصارات، أكثر من فاتورة مفتوحة في نفس الوقت، قارئ باركود).
- القسم الشخصي على الجوال فقط. الكمبيوتر فيه قسم الأعمال فقط."""


# Owner 25-12b: she sent a merchant who asked to export to «الاستيراد الذكي».
MOVE_DATA_RULE = {
    "ar": ("قاعدة نقل البيانات: التصدير (إخراج البيانات من النظام في ملف) = صفحة «النسخ الاحتياطي» /business/backup ثم زر "
           "«تصدير البيانات». «الاستيراد الذكي» /data-import/smart-import لإدخال بيانات من ملف إلى النظام فقط. "
           "لا توجّهي أبداً من يريد التصدير إلى «الاستيراد الذكي»، ولا من يريد الإدخال إلى التصدير."),
    "en": ("Moving data: exporting (taking data OUT as a file) = the Backup page /business/backup, button \"Export data\". "
           "\"Smart import\" /data-import/smart-import only brings data IN from a file. Never send someone who wants to "
           "export to Smart import, nor the other way round."),
}


# Owner 26-12: she sent a merchant to «الجرد السريع» inside the stock's menu,
# a button the app does not have.
RECON_RULE = {
    "ar": ("قاعدة الجرد: الجرد في تطبيقنا اسمه «المطابقة»، وزرها في الرئيسية، وليس في صفحة «المخزون» ولا في نقاطها الثلاث "
           "ولا في إعدادات المخزن. بعد الضغط عليها يظهر نوعان: «مطابقة المخزون» لجرد البضاعة (منتج معين أو المخزون بالكامل)، "
           "و«مطابقة الحسابات البنكية والكاش» لجرد البنوك والصندوق. إذا لم يحدد السائل فاذكري النوعين. "
           "لا يوجد زر اسمه «الجرد» ولا «الجرد السريع»، فلا تذكريه أبداً حتى لو ورد في كلام سابق."),
    "en": ("Stock count rule: counting is called \"Reconciliation\" in our app and its button is on the Home page, never inside "
           "Inventory, its three-dots menu or the stock settings. It opens two kinds: \"Inventory Reconciliation\" for goods (one "
           "product or the whole stock) and \"Bank & Cash Reconciliation\" for banks and the cash box. If the user does not say "
           "which, name both. There is no button called \"Quick count\": never mention it, even if an earlier message did."),
}


def _num(v) -> str:
    try:
        f = float(v or 0)
    except (TypeError, ValueError):
        return "0"
    return str(int(f)) if f == int(f) else f"{f:.2f}".rstrip("0").rstrip(".")


def _day(v) -> str:
    return str(v or "").strip()[:10]


def _discount_now(cfg, now: datetime) -> Optional[dict]:
    """The administration's discount on a phone plan, only while it runs.

    The same window the payment itself uses (PaymentService._apply_plan_discount).
    """
    if not isinstance(cfg, dict):
        return None
    try:
        percent = int(float(cfg.get("percent") or 0))
    except (TypeError, ValueError):
        return None
    if percent <= 0 or percent >= 100:
        return None
    out = {"percent": percent}
    for key in ("starts_on", "ends_on"):
        raw = cfg.get(key)
        raw = raw.strip() if isinstance(raw, str) else ""
        if not raw:
            continue
        try:
            at = datetime.fromisoformat(raw)
        except (ValueError, TypeError):
            continue
        if at.tzinfo is None:
            at = at.replace(tzinfo=timezone.utc)
        if key == "starts_on" and now < at:
            return None
        if key == "ends_on" and now > at:
            return None
        out[key] = _day(raw)
    return out


def _features(raw) -> list[str]:
    try:
        feats = json.loads(raw) if isinstance(raw, str) else (raw or [])
    except (ValueError, TypeError):
        return []
    out = []
    for f in feats if isinstance(feats, list) else []:
        text = (f.get("ar") or f.get("text") or f.get("name") or "") if isinstance(f, dict) else f
        text = str(text or "").strip()
        if text:
            out.append(text[:90])
    return out[:8]


def trial_label(cfg: dict) -> str:
    from app.api.v1.subscription import _trial_value, _AR_TRIAL_WORD
    unit, value = _trial_value(cfg or {})
    word = _AR_TRIAL_WORD[unit](value)
    return word if value == 1 else f"{value} {word}"


def maintenance_of(controls: dict) -> dict:
    """Which sections and buttons the administration has stopped, by name."""
    maint = controls.get("maintenance") if isinstance(controls.get("maintenance"), dict) else {}
    stopped = controls.get("disabled_buttons") if isinstance(controls.get("disabled_buttons"), dict) else {}
    everything = bool(maint.get("all"))
    out = {"message": str(maint.get("message") or "").strip()[:300], "sections": {}}
    for sec, (ar, en, _items) in mcat.SECTIONS.items():
        keys = [k for k in (stopped.get(sec) or []) if isinstance(k, str)]
        out["sections"][sec] = {
            "ar": ar, "en": en,
            "stopped": everything or bool(maint.get(sec)),
            "buttons": [{"key": k, "ar": mcat.label(k, "ar"), "en": mcat.label(k, "en")} for k in keys],
        }
    return out


async def snapshot(db: AsyncSession, *, fresh: bool = False) -> dict:
    """Plans, prices, discounts, trial and maintenance as they are now."""
    at = time.monotonic()
    if not fresh and _CACHE["data"] is not None and at - _CACHE["at"] < TTL_SECONDS:
        return _CACHE["data"]
    from app.domain.entities.admin_entities import Plan
    from .admin_settings_service import AdminSettingsService
    from .payment_service import PaymentService
    now = datetime.now(timezone.utc)
    # Each read in its own savepoint: a read that fails never spoils the
    # caller's transaction, and Sara still answers without that part.
    try:
        async with db.begin_nested():
            controls = await AdminSettingsService(db).get_controls()
    except Exception as exc:  # noqa: BLE001
        logger.warning("system_now_controls_failed", error=str(exc)[:200])
        controls = {}
    discounts = controls.get("discounts") if isinstance(controls.get("discounts"), dict) else {}
    plans = []
    try:
        async with db.begin_nested():
            rows = (await db.execute(select(Plan).where(Plan.is_active.is_(True)))).scalars().all()
    except Exception as exc:  # noqa: BLE001
        logger.warning("system_now_plans_failed", error=str(exc)[:200])
        rows = []
    for row in rows:
        key = PaymentService._plan_package_key(row)
        if key not in PLAN_ORDER:
            continue
        price = float(row.price_yearly or 0)
        if price <= 0:
            continue
        item = {"key": key, "name": row.name or PLAN_AR[key], "opens": PLAN_OPENS[key],
                "price": price, "currency": (row.currency or "USD").upper(),
                "days": int(row.duration_days or 365), "features": _features(row.features)}
        off = _discount_now(discounts.get(key), now)
        if off:
            item["discount"] = off
            item["price_now"] = round(price * (1 - off["percent"] / 100.0), 2)
        plans.append(item)
    plans.sort(key=lambda p: PLAN_ORDER.index(p["key"]))
    trial = controls.get("trial") if isinstance(controls.get("trial"), dict) else {}
    cfg = desk.with_discount(desk.merged(controls.get("desktop")), desk.discount_percent(controls))
    desk_off = (discounts.get("desktop") or {}) if cfg.get("discount_percent") else {}
    data = {
        "plans": plans,
        "trial": {"enabled": bool(trial.get("enabled", True)) and not controls.get("force_paid_subscription"),
                  "label": trial_label(trial)},
        "desktop": {"name": cfg.get("name_ar") or "اشتراك التاجر", "price": cfg.get("price"),
                    "base_price": cfg.get("base_price") or cfg.get("price"),
                    "discount_percent": int(cfg.get("discount_percent") or 0),
                    "discount_ends": _day(desk_off.get("ends_on")),
                    "currency": cfg.get("currency") or "USD", "days": int(cfg.get("duration_days") or 365),
                    "features": [str(f)[:90] for f in (cfg.get("features_ar") or [])][:8],
                    "trial_days": int((cfg.get("trial") or {}).get("days") or 0)
                    if (cfg.get("trial") or {}).get("enabled") else 0},
        "maintenance": maintenance_of(controls),
    }
    _CACHE.update(at=at, data=data)
    return data


def forget() -> None:
    _CACHE.update(at=0.0, data=None)


def _period(days: int) -> str:
    if days in (365, 366):
        return "سنة"
    if days % 30 == 0 and days < 365:
        n = days // 30
        return "شهر" if n == 1 else f"{n} أشهر"
    return f"{days} يوماً"


def plans_text(snap: dict) -> str:
    """The plans and their prices now, in the words Sara repeats."""
    lines = ["الباقات والأسعار الآن (من بيانات النظام الحيّة هذه اللحظة — هذه هي الأسعار الصحيحة، استخدميها كما هي):"]
    for p in snap.get("plans") or []:
        line = f"- {p['name']} ({p['opens']}): "
        if p.get("discount"):
            line += (f"{_num(p['price_now'])} {p['currency']} لمدة {_period(p['days'])} بعد خصم {p['discount']['percent']}% "
                     f"(السعر قبل الخصم {_num(p['price'])} {p['currency']})")
            if p["discount"].get("ends_on"):
                line += f"، والخصم ينتهي يوم {p['discount']['ends_on']}"
        else:
            line += f"{_num(p['price'])} {p['currency']} لمدة {_period(p['days'])}، لا يوجد عليها خصم الآن"
        if p.get("features"):
            line += ". تشمل: " + "؛ ".join(p["features"])
        lines.append(line + ".")
    if not snap.get("plans"):
        lines.append("- أسعار باقات الجوال تظهر للتاجر داخل التطبيق في صفحة الاشتراك.")
    d = snap.get("desktop") or {}
    if d.get("price") is not None:
        line = f"- {d['name']} (اشتراك الكمبيوتر — ويندوز، يُشترى من داخل تطبيق الكمبيوتر): "
        if d.get("discount_percent"):
            line += (f"{_num(d['price'])} {d['currency']} لمدة {_period(d['days'])} بعد خصم {d['discount_percent']}% "
                     f"(السعر قبل الخصم {_num(d['base_price'])} {d['currency']})")
            if d.get("discount_ends"):
                line += f"، والخصم ينتهي يوم {d['discount_ends']}"
        else:
            line += f"{_num(d['price'])} {d['currency']} لمدة {_period(d['days'])}، لا يوجد عليه خصم الآن"
        if d.get("features"):
            line += ". يشمل: " + "؛ ".join(d["features"])
        lines.append(line + ".")
        lines.append("- تجربة الكمبيوتر المجانية: " + (f"{d['trial_days']} يوماً." if d.get("trial_days")
                     else "غير مفتوحة الآن (الكمبيوتر يبدأ بالاشتراك)."))
    t = snap.get("trial") or {}
    if t.get("enabled"):
        lines.append(f"- الخطة المجانية (التجربة) على الجوال: مفتوحة الآن ومدتها {t['label']} لكل حساب جديد مرة واحدة، "
                     "يجرّب فيها النظام كاملاً بدون دفع، وبعدها يختار باقة ليكمل وبياناته تبقى كما هي.")
    else:
        lines.append("- الخطة المجانية (التجربة) على الجوال: مقفلة الآن من الإدارة؛ التاجر يبدأ بباقة مدفوعة.")
    lines.append("- العمولة تُحسب من المبلغ الذي دفعه التاجر فعلاً (بعد الخصم إن وُجد)، وأي تغيير في السعر من الإدارة يسري تلقائياً.")
    return "\n".join(lines)


def maintenance_text(snap: dict, *, section: Optional[str] = None, lang: str = "ar") -> str:
    """What is under maintenance now. [section]: only that section's part."""
    m = snap.get("maintenance") or {}
    en = lang == "en"
    lines = []
    for sec, info in (m.get("sections") or {}).items():
        if section and sec != section:
            continue
        name = info["en"] if en else info["ar"]
        if info.get("stopped"):
            lines.append(f"- {name}: the whole section is under maintenance now." if en
                         else f"- {name}: القسم كله تحت الصيانة الآن.")
        elif info.get("buttons"):
            names = "، ".join(f"«{b['en' if en else 'ar']}»" for b in info["buttons"])
            lines.append(f"- {name}: under maintenance now: {names}. Everything else works." if en
                         else f"- {name}: تحت الصيانة الآن: {names}. وباقي القسم يعمل.")
        else:
            lines.append(f"- {name}: everything works, nothing under maintenance." if en
                         else f"- {name}: كله يعمل، لا شيء تحت الصيانة.")
    if not section:
        lines.append("- The computer (Windows) has the Business section: what is stopped in Business is stopped there too."
                     if en else "- الكمبيوتر (ويندوز) فيه قسم الأعمال نفسه: ما هو متوقف في قسم الأعمال متوقف فيه أيضاً.")
    if m.get("message"):
        lines.append(("- The administration's note: " if en else "- رسالة الإدارة عن الصيانة: ") + m["message"])
    head = ("Maintenance state now (live from the system):" if en
            else "حالة الصيانة الآن (من بيانات النظام الحيّة هذه اللحظة):")
    return head + "\n" + "\n".join(lines)


def catalog_text() -> str:
    """Every section and button of the users' app, from the maintenance catalog."""
    lines = ["كل أزرار تطبيق التاجر (القائمة الحالية الكاملة — ما ليس فيها ولا في المزايا أعلاه غير موجود):"]
    for _sec, (ar, _en, items) in mcat.SECTIONS.items():
        parts = []
        for _k, name, _e, subs in items:
            parts.append(name + (" (" + "، ".join(s[1] for s in subs) + ")" if subs else ""))
        lines.append(f"- {ar}: " + "؛ ".join(parts) + ".")
    return "\n".join(lines)


async def user_maintenance_rule(db: AsyncSession, section: str, lang: str = "ar") -> str:
    """For the users' Sara: what is stopped in the section she is answering in."""
    try:
        snap = await snapshot(db)
    except Exception as exc:  # noqa: BLE001 - never breaks an answer
        logger.warning("system_now_user_rule_failed", error=str(exc)[:200])
        return ""
    text = maintenance_text(snap, section=section, lang=lang)
    if lang == "en":
        return ("\n\n" + text + "\nIf the user asks for something under maintenance, tell them plainly that it is under "
                "maintenance for now and will be back, and do not try to open or run it. Never say something is under "
                "maintenance unless it is listed here.")
    return ("\n\n" + text + "\nإذا طلب المستخدم شيئاً تحت الصيانة فقولي له بوضوح إنه تحت الصيانة حالياً وسيرجع قريباً، "
            "ولا تحاولي فتحه أو تنفيذه. ولا تقولي عن شيء إنه تحت الصيانة إلا إذا كان مذكوراً هنا.")
