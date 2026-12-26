"""What people call our features, and the features a merchant may have hidden
(owner 26-12).

One table for every Sara. An accountant, a cashier or a trader names a thing
in his own words («جرد», «أستاذ مساعد», «accounts receivable»): she answers
with the feature that does it here, by the name written in our app. And a
Business feature can be switched off by the merchant himself in «تخصيص
الأعمال»; then its button is not on his screen, which is not the same as a
feature we do not have.
"""
from __future__ import annotations

import re
from typing import Optional

# The switches of «تخصيص الأعمال» exactly as its page writes them:
# key: (Arabic, English, what the switch shows, English, words people use)
SWITCHES: dict = {
    "returns": ("المرتجعات", "Returns", "مرتجعات البيع والشراء", "sale and purchase returns",
                r"مرتجع|مردود|مسترجع|استرجاع|إرجاع|ارجاع|refund|return|credit note|debit note"),
    "purchases": ("فواتير الشراء", "Purchases", "فواتير الشراء والموردين وديونهم", "purchase invoices, suppliers and their debts",
                  r"مشتري|شراء|مورد|موزعين|purchas|supplier|vendor|payable"),
    "sales": ("فواتير البيع", "Sales", "فواتير البيع وصفحة الفواتير وتصميمها", "sale invoices, the invoices page and its design",
              r"مبيعات|بيع|فاتور|فواتير|كاشير|نقطة البيع|sale|invoice|\bpos\b|cashier"),
    "reconciliation": ("المطابقة", "Bank reconciliation", "مطابقة الحسابات البنكية والكاش", "bank and cash reconciliation",
                       r"(?<!م)جرد|مطابق|تسوية|reconcil|stock ?tak|stock ?count"),
    "inventory": ("المخزون", "Inventory", "المنتجات والتصنيفات وتحليل الصقر ومطابقة المخزون",
                  "products, categories, Falcon analysis and stock reconciliation",
                  r"مخزون|مخزن|مخازن|مستودع|منتج|بضاع|أصناف|اصناف|الصقر|باركود|inventory|stock|warehouse|product|barcode|falcon"),
    "debts": ("الديون", "Customers & debts", "العملاء وديونهم وكشوف حسابهم والتحصيل",
              "customers, their debts, statements and collections",
              r"ديون|دين |الدين|آجل|اجل |ذمم|مديون|تحصيل|سداد|دفتر الحساب|عملاء|زبائن|debt|receivable|customer|credit sale"),
    "incomeExpense": ("الدخل والمصروفات", "Income & expenses", "زر المصروف/المدخول", "the income and expense page",
                      r"مصروف|مصاريف|مدخول|الدخل|إيراد|ايراد|نثري|expense|income"),
    "employees": ("الموظفون", "Employees", "الموظفين وصلاحياتهم ورواتبهم وسلفهم", "employees, their permissions, salaries and advances",
                  r"موظف|رواتب|راتب|سلف|(?<![أا])عمال|employee|staff|payroll|salar"),
    "branches": ("الفروع", "Branches", "إدارة الفروع والتحويل بينها", "branches and transfers between them",
                 r"فرع|فروع|branch"),
}
_WORDS = {k: re.compile(v[4], re.I) for k, v in SWITCHES.items()}


def switches_of(text: str) -> list[str]:
    """The switches behind the feature [text] names. Stock counting is behind
    two: the banks' kind has its own, the goods' kind comes with the stock."""
    if _WORDS["reconciliation"].search(text or ""):
        goods, money = _WORDS["inventory"].search(text), re.search(r"بنك|بنوك|كاش|صندوق|bank|cash", text, re.I)
        return ["inventory"] if goods and not money else ["reconciliation"] if money and not goods else ["inventory", "reconciliation"]
    return next(([k] for k, rx in _WORDS.items() if rx.search(text or "")), [])


_MISSING = re.compile(
    r"(?:ما|مو|مش|مب|لم|غير|ماهو|مافي)\s*(?:هو\s*|هي\s*)?(?:في(?:ه)?\s|حصل|لقي|لقى|القى|ألقى|يلقى|ظهر|يظهر|تظهر|طلع|يطلع|تطلع|اشوف|أشوف|يشوف|شاف|شفت|"
    r"أجد|اجد|يجد|وجد|موجود|باين|ظاهر)|مافيش|مالقي|ماحصل|مختفي|اختف|مخفي|"
    r"(?:ما|مو|مش|ليس|لا يوجد)\s*(?:عند\w*|مع\w*|في\w*)?\s*(?:زر|أيقونة|ايقونة|ميزة|ميزه|خانة)|"
    r"(?:can(?:'|no)?t|couldn't|didn't|not)\s+(?:find|found|see|there|show|appear)|n't\s+(?:show|appear|see|find)|missing|hidden|disappear", re.I)


_EN_WORDS = re.compile(r"\b(?:the|is|are|do|does|did|how|what|when|where|which|who|why|much|many|my|me|i|we|you|to|of|in|for|from|and|can|please|"
                       r"show|add|delete|remove|give|tell|write|hello|hi|hey|thanks|record|create|pay|sell|sold|bought|buy|open|transfer|today)\b", re.I)


def spoken(text: str, chosen: str = "ar") -> str:
    """The language he writes in wins over the app's: an English question in
    an Arabic app is answered in English, and the other way round. A product
    or a name in Latin letters («Coca Cola») changes nothing."""
    text = str(text or "")
    arabic, latin = len(re.findall("[ء-ي]", text)), len(re.findall("[a-z]", text, re.I))
    if chosen != "en":
        return "en" if not arabic and _EN_WORDS.search(text) else "ar"
    return "ar" if arabic > latin else "en"


def says_missing(text: str) -> bool:
    """«ما حصلتها عند التاجر», «الزر ما يظهر», "I can't find it"."""
    return bool(_MISSING.search(text or ""))


CUSTOMIZE_RULE = {
    "ar": ("قاعدة تخصيص الأعمال: التاجر يختار المزايا التي تظهر في قسم الأعمال من صفحة «تخصيص الأعمال»، والميزة الموقفة تختفي أزرارها "
           "وصفحاتها من عنده كأنها غير موجودة، وبياناتها محفوظة كاملة. الطريق: صورة الحساب أعلى الشاشة (الملف الشخصي) ← «تخصيص الأعمال» "
           "← يشغّل مفتاح الميزة، فتظهر أزرارها وتشتغل مباشرة بلا حفظ. يغيّره صاحب الحساب فقط، ولكل فرع تخصيصه.\n"
           "المفاتيح وما يظهر مع كل واحد: " + "؛ ".join(f"«{v[0]}» ({v[2]})" for v in SWITCHES.values()) + ".\n"
           "دائماً ظاهرة ولا تُخفى: الرئيسية، البنوك، المعاملات، التقارير، سارة.\n"
           "إذا قال السائل إنه ما لقى ميزة أو زراً من مزايا قسم الأعمال، أو كرر السؤال عنها: لا تقولي إنها غير موجودة في النظام ولا تعيدي "
           "نفس الشرح؛ وضحي أنها على الأغلب غير مفعّلة في «تخصيص الأعمال» واشرحي كيف تُفعّل ومع أي مفتاح."),
    "en": ("Business customization rule: the merchant chooses which features show in the Business section on the page \"Business "
           "customization\". A feature switched off loses its buttons and pages on his screen as if it did not exist; its data is kept. "
           "The way: the account picture at the top (Profile) → \"Business customization\" → turn the feature's switch on; its buttons "
           "appear and work at once. Only the account owner can change it, and every branch has its own.\n"
           "The switches and what each one shows: " + "; ".join(f"\"{v[1]}\" ({v[3]})" for v in SWITCHES.values()) + ".\n"
           "Always shown: Home, Banks, Transactions, Reports, Sara.\n"
           "When someone says he cannot find a Business feature or button, or asks about it again: never say the system lacks it and do not "
           "repeat the same steps; explain that it is most likely switched off in \"Business customization\", how to turn it on and which switch."),
}

GLOSSARY = """مسميات الناس والمحاسبين وما يقابلها عندنا (افهمي المقصود من أي مسمى، عربي أو إنجليزي أو من برنامج آخر، وجاوبي باسم الزر المكتوب في تطبيقنا):
قسم الأعمال:
- جرد، جرد المخازن، جرد دوري، تسوية المخزون، stocktaking، stock count، inventory count، physical inventory، cycle count ← «المطابقة» ثم «مطابقة المخزون».
- تسوية البنك، مذكرة تسوية، جرد الصندوق أو الخزينة، تقفيل الكاشير، الدرج، bank reconciliation، cash count، till closing، Z report ← «المطابقة» ثم «مطابقة الحسابات البنكية والكاش».
- نقطة البيع، كاشير، بون، سند بيع، إيصال، POS، checkout، sales order، receipt ← «فاتورة بيع»؛ والفواتير السابقة في «الفواتير».
- أمر شراء، سند استلام بضاعة، توريد، purchase order، bill، GRN ← «فاتورة شراء».
- مردودات أو مسترجعات المبيعات والمشتريات، إشعار دائن أو مدين، credit note، debit note، refund ← «المرتجعات».
- ذمم مدينة، بيع آجل، دفتر الديون، شُكك، كريديت، accounts receivable (AR)، credit sales ← «الديون» ثم ديون العملاء.
- ذمم دائنة، حساب المورد، accounts payable (AP)، vendor balance ← «الديون» ثم ديون الموردين.
- دفتر الأستاذ، الأستاذ المساعد، كشف حساب عميل أو مورد، ledger، subledger، statement of account ← بطاقة العميل أو المورد: عملياته ورصيده وتقرير PDF.
- سند قبض، تحصيل، دفعة من عميل، receipt voucher، collection ← التحصيل من داخل دين العميل. سند صرف لمورد، payment voucher ← السداد من داخل دين المورد.
- زبائن، عملاء، clients، CRM ← «العملاء». موزعين، تجار الجملة، vendors ← «الموردين».
- مستودع، مخزن، أصناف، مواد، بضاعة، SKU، items، warehouse، stock ← «المخزون». مجموعات أو فئات الأصناف، categories ← التصنيفات داخل المخزون.
- كرت الصنف، بطاقة الصنف، حركة الصنف، item card، stock ledger ← صفحة المنتج وحركته. حد الطلب، reorder point ← الحد الأدنى للمنتج.
- تحليل المخزون، الأصناف الراكدة، الأكثر مبيعاً، slow moving، best sellers ← «تحليل الصقر» داخل المخزون.
- خزينة، صندوق، نقدية، محفظة، treasury، cash box، petty cash account ← «البنوك» (وفيها حساب الكاش). دفتر الصندوق أو البنك، cash book، bank statement ← كشف حساب البنك نفسه.
- مصارفة، صرافة، تحويل بين الحسابات، exchange، transfer ← «المصارفة» داخل البنوك.
- نثريات، مصاريف تشغيلية، إيرادات أخرى، petty cash، opex، other income ← «المصروف/المدخول».
- دفتر اليومية، سجل القيود، اليومية، journal، daybook، audit log ← «المعاملات» (تُسجَّل وحدها بلا قيود يدوية).
- قائمة الدخل، الأرباح والخسائر، صافي الربح، P&L، income statement، dashboard، KPI، cash flow ← «التقارير».
- مسير الرواتب، شؤون الموظفين، سلف، HR، payroll، users and roles، permissions ← «الموظفين».
- نقاط بيع أو معارض أو مستودعات متعددة، multi-branch، locations، stock transfer ← «الفروع» والتحويل بينها.
- قالب الفاتورة، ترويسة، شعار، letterhead، invoice template ← «تخصيص الفواتير» في الملف الشخصي.
- تفعيل أو إخفاء الأقسام، modules، features، settings of the menu ← «تخصيص الأعمال» في الملف الشخصي.
- نسخ، نقل البيانات، استيراد، تصدير، backup، import، export، migration ← «النسخ الاحتياطي» («الاستيراد الذكي» لإدخال ملف، و«تصدير البيانات» لإخراجه).
القسم الشخصي:
- محفظة، مدخرات، حصالة، savings، goals ← «الأهداف». موازنة، حد الصرف، budget ← «الميزانية». سلف وأقساط، loans ← «الديون».
- اشتراكات وفواتير شهرية، أقساط ثابتة، recurring، bills ← تبويب المتكررة في «المعاملات». حساباتي، بطاقاتي، wallets، accounts ← «البنوك».
لا يوجد في FYONA قيود يومية يدوية ولا شجرة حسابات محاسبية ولا ميزان مراجعة ولا أصول ثابتة ولا شيكات: النظام يسجّل كل شيء من الفواتير والعمليات نفسها. ولمن عنده محاسب يوجد «تصدير البيانات».
إذا كان المسمى يحتمل ميزتين فاذكري الاثنتين باختصار، وإذا لم يتضح المقصود فاسألي سؤالاً واحداً قصيراً."""


def customize_text(keys: list[str], lang: str = "ar", counting: bool = False) -> str:
    """[counting]: he looks for «الجرد», whose button carries another name."""
    if counting:
        lead = ("Counting is called «Reconciliation» in our app, a button on the Home page. If the button is not there: " if lang == "en" else
                "الجرد في تطبيقنا اسمه «المطابقة» وزرها في الشاشة الرئيسية. وإذا الزر ما يظهر: ")
        return lead + customize_text(keys, lang)
    if not keys:
        return ("Any Business feature whose button does not show is most likely switched off in «Business customization». The merchant taps his "
                "account picture at the top, opens «Business customization» and turns the feature's switch on. It shows and works at once, and his "
                "data is safe. Only the account owner can change it." if lang == "en" else
                "أي ميزة في قسم الأعمال ما يظهر زرها عند التاجر تكون على الأغلب موقفة في «تخصيص الأعمال». يضغط صورة حسابه فوق، ويفتح "
                "«تخصيص الأعمال»، ويشغّل مفتاح الميزة، فتظهر وتشتغل على طول وبياناته محفوظة. وصاحب الحساب فقط يقدر يغيّرها.")
    if lang == "en":
        names = " and ".join(f"«{SWITCHES[k][1]}»" for k in keys)
        what = f"turns on {names}"
        return ("It is not missing from the system: most likely it is switched off for this merchant in «Business customization». He taps his "
                f"account picture at the top, opens «Business customization» and {what}. It then shows and works at once, and his data is safe. "
                "Only the account owner can change it.")
    names = " و".join(f"«{SWITCHES[k][0]}»" for k in keys)
    what = f"يشغّل {names}"
    return ("الميزة موجودة في النظام، لكن على الأغلب موقفة عند التاجر في «تخصيص الأعمال» وعشان كذا زرها ما يظهر. يضغط صورة حسابه فوق، "
            f"ويفتح «تخصيص الأعمال»، و{what}، فتظهر عنده وتشتغل على طول وبياناته محفوظة. وصاحب الحساب فقط يقدر يغيّرها.")


def hidden_switch(route: str, hidden: list[str], routes: dict) -> Optional[str]:
    """The switch that hides [route] for this merchant, if any."""
    path = str(route or "").partition("?")[0]
    return next((f for f in hidden for p in routes.get(f, ()) if path == p or path.startswith(p + "/")), None)
