#!/usr/bin/env python3
"""Sara's pictures of the app (owner 25-12b): real screens, never drawings.

Reads the captures of the real app and writes, for the users' app, the
marketers' app and the server, the pictures and ONE list saying what each
picture shows and where every button is on it (in the picture's own points).

    build.py <marketers' captures folder> <users' captures root: phone-ar, phone-en, personal-ar, …>

A marketers' capture is 1116×2280 (372×760 points). «hide» covers a person's name,
code or number before the picture is saved.
"""
import hashlib
import io
import json
import os
import re
import sys

from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
W, H = 372, 760
NAV_M = {"الرئيسية": [285, 683, 66, 60], "العمليات": [219, 683, 66, 60], "العملاء": [153, 683, 66, 60], "التقارير": [87, 683, 66, 60], "الحساب": [21, 683, 66, 60]}


# id: (section, capture, title ar, title en, {button: [x, y, w, h]}, [hidden rects])
SHOTS = {
    # ── the marketers' app ──
    "home_m": ("partners", "mq_h2", "الرئيسية", "Home", {
        "ملخص أرباحك": [18, 0, 336, 118], "طلب الصرف": [249, 132, 106, 96], "طلبات الصرف": [133, 132, 106, 96], "بنكي": [18, 132, 106, 96],
        "طلبات التفعيل": [18, 240, 336, 72], "كودك التسويقي": [18, 398, 336, 117], "نسخ": [82, 443, 26, 28], "مشاركة": [42, 443, 26, 28],
        "عرض الكل": [28, 538, 64, 24], **NAV_M}, [[136, 438, 148, 28], [178, 580, 108, 22], [200, 604, 84, 20]]),
    "leads": ("partners", "mq_leads", "طلبات التفعيل", "Activation requests", {
        "قيد التنفيذ": [17, 163, 337, 92], "منقول": [17, 265, 337, 92], "فشل في التنفيذ": [17, 367, 337, 92], "تم التنفيذ": [17, 469, 337, 92]}, []),
    "operations": ("partners", "mq_ops", "العمليات", "Operations", {
        "بحث برقم العملية أو اسم العميل": [18, 66, 336, 44], "قيد المراجعة": [188, 120, 102, 36], "مقبولة": [110, 120, 70, 36], "مرفوضة": [25, 120, 78, 36],
        "جوال": [233, 166, 58, 36], "كمبيوتر": [152, 166, 74, 36], **NAV_M}, [[178, 230, 108, 24], [200, 256, 84, 20]]),
    "reports_m": ("partners", "mq_rep", "التقارير", "Reports", {
        "يوم محدد": [270, 64, 84, 36], "شهر": [208, 64, 55, 36], "بين تاريخين": [109, 64, 93, 36], "تصدير التقرير PDF": [18, 186, 336, 52], **NAV_M},
        [[178, 465, 108, 24], [200, 491, 84, 20]]),
    "account": ("partners", "mq_acc", "الحساب", "Account", {
        "سارة": [18, 276, 336, 72], "الفريق": [18, 358, 336, 67], "مناطق التسويق": [18, 435, 336, 54], "تسجيل الخروج": [18, 499, 336, 54],
        "اللغة": [128, 201, 214, 48], "المظهر": [30, 201, 88, 48], "الإشعارات": [18, 10, 46, 46], **NAV_M},
        [[154, 78, 118, 28], [48, 122, 224, 34]]),
    "team": ("partners", "mq_team2", "الفريق", "Team", {
        "إضافة عضو للفريق": [18, 678, 336, 52], "مزايا الفريق": [18, 105, 336, 325], "فريقك": [18, 484, 336, 176]}, []),
    "bank": ("partners", "mq_bank", "بنكي", "My bank", {
        "إجمالي رصيدك": [18, 62, 336, 208], "الطريق إلى الصرف": [18, 288, 336, 122], "العملات في حسابك": [18, 430, 336, 192]}, []),
    "payout": ("partners", "mq_pay", "طلب صرف المستحقات", "Request a payout", {
        "الرصيد المتاح": [18, 64, 336, 150]}, []),
    "payouts": ("partners", "mq_payr", "طلبات الصرف", "Payout requests", {
        "طلب الصرف": [16, 688, 137, 56], "تم التحويل": [34, 82, 78, 24]}, [[190, 112, 80, 20]]),
    "areas": ("partners", "mq_area", "مناطق التسويق", "Marketing areas", {
        "اختيار الدولة": [20, 184, 332, 104], "بحث": [20, 129, 332, 42]}, []),
    "lead_new": ("partners", "sara_lead_new", "طلب جديد", "New request", {
        "بيانات التاجر": [18, 166, 354, 324], "نسخ رقم التاجر": [32, 424, 326, 52], "قبول الطلب": [18, 506, 354, 52],
        "رفض ونقل إلى مسوق آخر": [18, 568, 354, 52]}, [[30, 243, 112, 22], [202, 690, 104, 18]], (390, 0, 760)),
    "lead_running": ("partners", "sara_lead_running", "قيد التنفيذ", "Request in progress", {
        "نسخ رقم التاجر": [32, 412, 326, 52], "تم التنفيذ": [18, 494, 354, 52], "فشل التنفيذ": [18, 556, 354, 52],
        "نقل إلى مسوق آخر": [18, 618, 354, 52]}, [[30, 231, 112, 22]], (390, 0, 760)),
    "member": ("partners", "sara_member", "عضو في فريقك", "A member of your team", {
        "يستلم من عمولة اشتراك الجوال": [20, 433, 320, 52], "يستلم من عمولة اشتراك الكمبيوتر": [20, 519, 320, 52], "حفظ": [20, 604, 156, 52]},
        [[36, 110, 110, 22], [36, 268, 160, 52]], (360, 1617, 2300)),
    "pay_pc": ("partners", "sara_pay_pc", "تفعيل اشتراك التاجر — الكمبيوتر", "Merchant activation — computer", {
        "تحويل بنكي": [50, 156, 812, 87], "اضغط لإرفاق صور الإشعار": [69, 578, 774, 96], "كود المسوق": [602, 711, 260, 36],
        "إرسال الطلب للمراجعة": [622, 765, 240, 52]}, [], (1280, 0, 900)),
    "pay_phone": ("partners", "mq_paycode", "طرق الدفع — تطبيق التاجر (الجوال)", "Payment — the merchant's app (phone)", {
        "اضغط هنا لرفع سند الدفع": [31, 470, 310, 66], "كود المسوق": [15, 568, 342, 80], "إرسال طلب الاشتراك": [15, 672, 342, 49]}, []),
}


# The users' app: every page is captured from the app itself in both languages
# (test/business_commerce_offline_screens_test.dart, «screens for Sara»), which
# writes beside each picture where every button really is. Here: the words that
# are a button's value and not its name, and the buttons drawn as a symbol only.
NAMES = {
    "عميل نقدي": ("العميل", "Customer"), "مورد نقدي": ("المورد", "Supplier"), "دفع كامل": ("طريقة الدفع", "Payment method"),
    "كاش-SAR": ("حساب الدفع", "Payment account"), "ساره": ("سارة", "Sara"), "🇸🇦 ريال سعودي": ("العملة", "Currency"),
    "دولار أمريكي": ("العملة", "Currency"), "ريال سعودي": ("العملة", "Currency"), "قطعة": ("الوحدة الأساسية", "Base unit"),
    "المبلغ المدفوع...": ("المبلغ المدفوع", "Amount paid"), "مصرف الراجحي": ("فتح البنك", "Open the bank"),
    "أحمد صالح": ("فتح العميل", "Open the customer"), "مؤسسة النور": ("فتح المورد", "Open the supplier"),
    "قهوة عربية 500 جرام": ("فتح المنتج", "Open the product"), "INV-1": ("فتح الفاتورة", "Open the invoice"),
}
# On these pages the words above are the button's own name.
OWN = {"pay_kind": {"دفع كامل"}, "sale_customer": {"عميل نقدي"}}
DROP = {"مساحة العمل", "بواسطة", "كاش", "حساب جاري", "رجوع", "فاتح", "العربية", "1 قطعة", "1 عملات", "الافتراضي", "Ctrl", "+", "N", "P", "Shift", "W",
        "تمر سكري 1 كيلو", "هيل أخضر 250 جرام", "زعفران 5 جرام", "كل تغيير يُحفظ على جهازك وفي سيرفر فيونا", "ارجاع منتجات من قبل العميل",
        "ارجاع منتجات للمورد", "مطابقة أرصدة البنوك والكاش مع الواقع", "جرد الكميات الفعلية وتسويتها", "كم بعت وكم اشتريت وكم دُفع",
        "دخل الحسابات وخرجها وأرصدتها", "حساب الكاش", "فرع اختبار مستقل", "قسم الأعمال", "القسم الشخصي", "رصيد البداية", "SAR", "PDF", "حدث خطأ",
        "غير مرتبط", "تجريبية", "نشط", "حالة الاشتراك", "إعادة المحاولة", "مستخدم", "لا توجد نسخة بعد", "آخر نسخة"}
NAV = {"الرئيسية", "البنوك", "الديون", "التقارير", "الأهداف", "الميزانية"}
NAV_HOME = {"home", "p_home"}
# Symbols of the phone's top bar and page bars, measured on the Arabic page;
# the English page is its mirror.
BAR = {"القائمة الجانبية": ("Side menu", [338, 14, 28, 28]), "الملف الشخصي": ("Profile", [10, 12, 32, 32]), "الإشعارات": ("Notifications", [52, 12, 32, 32])}
PLUS = [8, 60, 32, 32]
MORE = {
    "home": BAR, "p_home": BAR,
    "customers": {"إضافة عميل": ("Add a customer", PLUS)}, "suppliers": {"إضافة مورد": ("Add a supplier", PLUS)},
    "inventory": {"إضافة منتج": ("Add a product", [44, 60, 32, 32]), "المزيد": ("More", [6, 60, 28, 32]), "تحليل الصقر": ("Falcon analysis", [84, 58, 32, 34])},
    "employees": {"إضافة موظف": ("Add an employee", PLUS)},
    "product": {"تعديل المنتج": ("Edit the product", [44, 60, 32, 32]), "حذف المنتج": ("Delete the product", [8, 60, 32, 32])},
    "categories": {"إضافة تصنيف": ("Add a category", PLUS)},
}
DESK_MORE = {
    "customers": {"إضافة عميل": ("Add a customer", [6, 104, 36, 36])}, "suppliers": {"إضافة مورد": ("Add a supplier", [6, 104, 36, 36])},
    "home": {"الملف الشخصي": ("Profile", [8, 56, 36, 36]), "الإشعارات": ("Notifications", [50, 56, 36, 36])},
    "shortcuts": {"طباعة الفاتورة التي صدرت الآن": ("Print the invoice just issued", [80, 792, 872, 52])},
}


def clean(label):
    return ' '.join(re.sub(r'[\u200e\u200f\u2066-\u2069]', '', label or '').split()).strip(' :…')


def pairs(page, ar, en, words, desk):
    """{Arabic name: ([ar rect], English name, [en rect] or None)}: both
    languages build the same page, so the same place in the list is the same
    button; when the lists differ the app's own translation says which."""
    same = len(ar) == len(en)
    by = {}
    for e in en:
        if e:
            by.setdefault(clean(e[0]).lower(), e)
    out = {}
    for i, a in enumerate(ar):
        if not a:
            continue
        raw = clean(a[0])
        own = raw in OWN.get(page, ())
        if raw in DROP or (raw in NAV and not desk and page not in NAV_HOME) or (not own and raw not in NAMES and re.search(r'\d{3,}|\d/\d|[A-Z]{3}-', raw)):
            continue
        e = en[i] if same else None
        if e is None:
            e = next((by[t] for t in words.get(raw, ()) if t in by), None)
        name, named = (raw, None) if own or raw not in NAMES else NAMES[raw]
        if name in out:
            continue
        out[name] = (a[1:], named or (clean(e[0]) if e else next(iter(words.get(raw + '|text', ())), None)), e[1:] if e else None)
    return out


def translations():
    a, e = (json.load(open(os.path.join(ROOT, f'assets/l10n/app_{x}.arb'), encoding='utf-8')) for x in ('ar', 'en'))
    out = {}
    for k, v in a.items():
        if isinstance(v, str) and isinstance(e.get(k), str):
            out.setdefault(clean(v), []).append(clean(e[k]).lower())
            out.setdefault(clean(v) + '|text', []).append(clean(e[k]))
    return out


def users_pictures(root, folder, out):
    words = translations()
    for device, section in (('phone', 'business'), ('personal', 'personal'), ('desk', 'desktop')):
        desk = device == 'desk'
        src = {x: os.path.join(root, f'{device}-{x}') for x in ('ar', 'en')}
        shown = {}                         # a long page's later parts: only what the parts before did not show
        for f in sorted((f for f in os.listdir(src['ar']) if f.endswith('.json')), key=lambda f: (re.sub(r'_\d$', '', f[:-5]), f)):
            page = f[:-5]
            first = re.sub(r'_\d$', '', page)
            if first in SKIP or not os.path.exists(os.path.join(src['en'], f)):
                if first not in SKIP:
                    print('no English capture:', device, page)
                continue
            m, n = (json.load(open(os.path.join(src[x], f), encoding='utf-8')) for x in ('ar', 'en'))
            if len(m['spots']) != len(n['spots']):
                print('different lists:', device, page, len(m['spots']), len(n['spots']))
            found = {} if page == 'shortcuts' else pairs(first, m['spots'], n['spots'], words, desk)
            found = {k: v for k, v in found.items() if k not in shown.get(first, ())}
            if page == first:
                w = m['w']
                for k, (e, r) in (DESK_MORE if desk else MORE).get(page, {}).items():
                    found[k] = (r, e, [w - r[0] - r[2], *r[1:]])
            if not found:
                continue
            shown.setdefault(first, set()).update(found)
            sid = ('d_' if desk else '') + page
            files = []
            for x in ('ar', 'en'):
                im = Image.open(os.path.join(src[x], page + '.png')).convert('RGB')
                if not desk:
                    im = im.resize((round(m['w'] * 1.75), round(m['h'] * 1.75)), Image.LANCZOS)
                buf = io.BytesIO()
                im.save(buf, 'webp', quality=58, method=6)
                # The name follows the picture: an app keeps showing the one its
                # places were measured on, whatever is added later.
                files.append(f"{sid}{'' if x == 'ar' else '_en'}_{hashlib.sha256(buf.getvalue()).hexdigest()[:8]}.webp")
                with open(os.path.join(folder, files[-1]), 'wb') as h:
                    h.write(buf.getvalue())
            out[sid] = {"section": section, "files": files, "ar": m['ar'], "en": m['en'], "w": m['w'], "h": m['h'],
                        "spots": {k: v[0] for k, v in found.items()},
                        "names": {k: v[1] for k, v in found.items() if v[1]},
                        "spots_en": {k: v[2] for k, v in found.items() if v[2]}}


# Pages that need the server: nothing of them shows in a capture.
SKIP = {"sessions", "falcon", "report_sales", "suggestions", "p_report", "smart_import"}


def main(src, users=None):
    out = {}
    dirs = {"users": os.path.join(ROOT, 'assets/sara_shots'), "partners": os.path.join(ROOT, 'partners_app/assets/sara_shots')}
    # The users' pictures stay on the server (the app would grow by 6 MB) and
    # the app keeps what it showed. Old ones are never deleted: an older app
    # still asks for them.
    served = os.path.join(ROOT, 'backend/app/domain/data/sara_shots')
    os.makedirs(served, exist_ok=True)
    for d in dirs.values():
        os.makedirs(d, exist_ok=True)
        for f in os.listdir(d):
            os.remove(os.path.join(d, f))
    for sid, (section, cap, ar, en, spots, hide, *own) in SHOTS.items():
        im = Image.open(os.path.join(src, cap + '.png')).convert('RGB')
        w0, top, bottom = own[0] if own else (W, 0, H)
        k = im.width / w0
        im = im.crop((0, round(top * k), im.width, round(bottom * k)))
        h0 = bottom - top
        draw = ImageDraw.Draw(im)
        for x, y, w, h in hide:
            ink = im.getpixel((int((x + w / 2) * k), int((y - 2) * k)))
            draw.rectangle([x * k, y * k, (x + w) * k, (y + h) * k], fill=ink)
            soft = tuple(int(c + (128 - c) * .28) for c in ink)
            draw.rounded_rectangle([(x + 4) * k, (y + h * .28) * k, (x + w - 4) * k, (y + h * .72) * k], radius=h * .2 * k, fill=soft)
        (im.resize((w0 * 2, h0 * 2), Image.LANCZOS) if w0 < 500 else im).save(os.path.join(dirs['partners'], sid + '.webp'), quality=78, method=6)
        out[sid] = {"section": section, "ar": ar, "en": en, "w": w0, "h": h0, "spots": {n: [round(v) for v in r] for n, r in spots.items()}}
    if users:
        users_pictures(users, served, out)
    pick = lambda app: {k: v for k, v in out.items() if (v['section'] == 'partners') == (app == 'partners')}  # noqa: E731
    for app, d in dirs.items():
        json.dump(pick(app), open(os.path.join(d, 'shots.json'), 'w'), ensure_ascii=False, indent=0, separators=(',', ':'))
    json.dump(out, open(os.path.join(ROOT, 'backend/app/domain/data/sara_shots.json'), 'w'), ensure_ascii=False, indent=0, separators=(',', ':'))
    print(len(out), 'pictures')


if __name__ == '__main__':
    main(*sys.argv[1:])
