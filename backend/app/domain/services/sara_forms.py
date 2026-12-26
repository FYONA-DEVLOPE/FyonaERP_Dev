"""The app's real forms, as Sara must know them (owner 23-12-2026).

«طلبت مني رقم الحساب البنكي وأشياء ليس لها علاقة»: the server's schemas
carry fields no screen of the app shows (account number, IBAN, tax number…),
and the model asked for them. Here is the ONE description of what each
screen really asks, in the order the screen asks it. Sara asks for nothing
else, skips what the user already said, and prepares the operation the
moment the form is complete. Fields the app fills by itself are filled here,
never asked.

A field is (key, Arabic, English). `ask` = asked one after the other.
`extra` = on the screen but never asked (used only when the user says it).
`hidden` = not on the screen at all: never asked, never shown.
"""
import json
import re

from app.domain.services import sara_presentation, sara_shots

# ── Personal section: by Sara tool ───────────────────────────────────────
PERSONAL = {
    'create_bank_account': {
        'title': ('حساب بنكي جديد', 'New bank account'),
        'ask': [('bank_name', 'اسم البنك', 'Bank name'),
                ('currency', 'العملة', 'Currency'),
                ('opening_balance', 'الرصيد الافتتاحي (0 إذا لا يوجد)', 'Opening balance (0 if none)'),
                ('account_type', 'النوع: جاري أو توفير', 'Type: checking or savings')],
        'extra': [('notes', 'ملاحظات', 'Notes')],
    },
    'create_transaction': {
        'title': ('إيداع / سحب / تحويل', 'Deposit / withdraw / transfer'),
        'ask': [('operation', 'نوع العملية', 'Operation'),
                ('amount', 'المبلغ', 'Amount'),
                ('account_name', 'الحساب (وللتحويل: من حساب وإلى حساب)', 'Account (transfer: from and to)'),
                ('currency', 'العملة — فقط إذا كان البنك يحمل أكثر من عملة', 'Currency — only when the bank holds several')],
        'extra': [('description', 'الوصف', 'Description')],
    },
    'create_budget': {
        'title': ('ميزانية جديدة', 'New budget'),
        'ask': [('name', 'اسم الميزانية', 'Budget name'),
                ('currency', 'العملة', 'Currency'),
                ('period', 'المدة: يومية أو أسبوعية أو شهرية أو سنوية', 'Period: daily, weekly, monthly or yearly'),
                ('amount', 'المبلغ الإجمالي', 'Total amount'),
                ('categories', 'الأقسام ومبلغ كل قسم (مجموعها لا يتجاوز الإجمالي)', 'Sections and each one\'s amount (never above the total)')],
        'extra': [('notes', 'ملاحظات', 'Notes')],
        'note': ('الأقسام لا يُسأل عنها واحداً واحداً: اقترح تقسيماً مناسباً في جدول وخذ موافقته، وإذا قال «بدون أقسام» فأنشئها بلا أقسام',
                 'Do not ask for the sections one by one: propose a fitting split in a table and take his yes; «no sections» creates it without'),
    },
    'create_savings_goal': {
        'title': ('هدف ادخار جديد', 'New savings goal'),
        'ask': [('name', 'اسم الهدف', 'Goal name'),
                ('target_amount', 'المبلغ المستهدف', 'Target amount'),
                ('currency', 'العملة', 'Currency')],
        'extra': [('deadline', 'تاريخ الوصول للهدف', 'Deadline'), ('current_amount', 'المبلغ المدخر حالياً', 'Saved so far')],
        'note': ('الاسم يُؤخذ من كلامه ولا يُسأل عنه ولا يُطلب تأكيده: «هدف ادخار للعمرة» اسمه «العمرة»',
                 'The name is taken from his words, never asked or confirmed: «a goal for Umrah» is named «Umrah»'),
    },
    'create_debt': {
        'title': ('دين جديد', 'New debt'),
        'ask': [('debt_type', 'الاتجاه: دين لي أو دين علي', 'Direction: owed to me or owed by me'),
                ('person_name', 'اسم الشخص', 'Person name'),
                ('amount', 'المبلغ', 'Amount'),
                ('currency', 'العملة', 'Currency')],
        'extra': [('due_date', 'موعد السداد', 'Due date'), ('notes', 'ملاحظات', 'Notes')],
        'note': ('الاتجاه يُفهم من كلامه ولا يُسأل عنه حين يكون واضحاً: «دين عليّ / علي لفلان / استلفت من / أنا مديون» = payable، '
                 '«دين لي / لي عند فلان / سلّفت / أقرضت» = receivable',
                 'The direction is read from his words: «I owe / borrowed from» = payable, «owes me / I lent» = receivable'),
    },
    'pay_debt': {
        'title': ('سداد دين', 'Debt payment'),
        'ask': [('debt_id', 'أي دين (بالاسم من القائمة)', 'Which debt (by name)'), ('amount', 'المبلغ', 'Amount')],
    },
    'contribute_to_goal': {
        'title': ('إضافة مبلغ لهدف', 'Add to a goal'),
        'ask': [('goal_id', 'أي هدف (بالاسم من القائمة)', 'Which goal (by name)'), ('amount', 'المبلغ', 'Amount')],
    },
    'create_recurring': {
        'title': ('معاملة متكررة جديدة', 'New recurring transaction'),
        'ask': [('tx_type', 'النوع: دخل أو مصروف', 'Type: income or expense'),
                ('name', 'الاسم', 'Name'),
                ('amount', 'المبلغ', 'Amount'),
                ('frequency', 'التكرار: يومي أو أسبوعي أو شهري أو سنوي', 'Frequency: daily, weekly, monthly or yearly')],
        'extra': [('category', 'التصنيف', 'Category'), ('notes', 'ملاحظات', 'Notes')],
    },
}

# ── Business section: by API operation (the phone runs the same ones) ────
BUSINESS = {
    'POST /banking/accounts': {
        'title': ('بنك جديد', 'New bank'),
        'ask': [('bank_name', 'اسم البنك', 'Bank name'),
                ('currency', 'العملة', 'Currency'),
                ('balance', 'الرصيد الافتتاحي (0 إذا لا يوجد)', 'Opening balance (0 if none)'),
                ('account_type', 'النوع: جاري checking أو توفير savings', 'Type: checking or savings')],
        'hidden': ['account_name', 'account_number', 'iban'],
    },
    'PUT /banking/accounts/{id}': {
        'title': ('تعديل بنك', 'Edit bank'),
        'ask': [],
        'extra': [('bank_name', 'اسم البنك', 'Bank name'), ('currency', 'العملة', 'Currency'),
                  ('account_type', 'النوع', 'Type'), ('balance', 'الرصيد', 'Balance')],
        'hidden': ['account_name', 'account_number', 'iban', 'is_active'],
    },
    'POST /banking/accounts/{id}/deposit': {
        'title': ('إيداع', 'Deposit'),
        'ask': [('account', 'الحساب (البنك وعملته)', 'Account (bank and currency)'), ('amount', 'المبلغ', 'Amount')],
        'extra': [('description', 'الوصف', 'Description')],
        'hidden': ['is_expense', 'category'],
    },
    'POST /banking/accounts/{id}/withdraw': {
        'title': ('سحب', 'Withdraw'),
        'ask': [('account', 'الحساب (البنك وعملته)', 'Account (bank and currency)'), ('amount', 'المبلغ', 'Amount')],
        'extra': [('description', 'الوصف', 'Description')],
        'hidden': ['is_expense', 'category'],
    },
    'POST /banking/transfer': {
        'title': ('تحويل / مصارفة بين حسابين', 'Transfer / exchange between accounts'),
        'ask': [('from_account_id', 'من حساب', 'From account'), ('to_account_id', 'إلى حساب', 'To account'),
                ('amount', 'المبلغ', 'Amount')],
        'extra': [('description', 'الوصف', 'Description')],
        'note': ('سعر الصرف تقرئينه أنت ولا يُسأل عنه', 'You read the exchange rate yourself; never ask for it'),
    },
    'POST /expenses': {
        'title': ('مصروف جديد', 'New expense'),
        'ask': [('amount', 'المبلغ', 'Amount'), ('category', 'نوع المصروف', 'Expense type'),
                ('bank_account_id', 'من أي حساب يُدفع', 'Paid from which account')],
        'extra': [('description', 'الوصف', 'Description')],
        'hidden': ['expense_no', 'payment_method', 'expense_date', 'currency'],
    },
    'POST /customers': {
        'title': ('عميل جديد', 'New customer'),
        'ask': [('name', 'اسم العميل', 'Customer name'), ('phone', 'رقم الجوال (اختياري: إن ذُكر الاسم فجهّز بدونه ولا تسأل عنه)', 'Phone (optional: with the name given, prepare without it, never ask)')],
        'hidden': ['email', 'tax_number', 'cr_number', 'address', 'contact_person', 'notes', 'credit_limit'],
    },
    'POST /suppliers': {
        'title': ('مورد جديد', 'New supplier'),
        'ask': [('name', 'اسم المورد', 'Supplier name'), ('phone', 'رقم الجوال (اختياري: إن ذُكر الاسم فجهّز بدونه ولا تسأل عنه)', 'Phone (optional: with the name given, prepare without it, never ask)')],
        'hidden': ['email', 'tax_number', 'cr_number', 'address', 'contact_person', 'notes'],
    },
    'PUT /customers/{id}': {
        'title': ('تعديل عميل', 'Edit customer'), 'ask': [],
        'extra': [('name', 'الاسم', 'Name'), ('phone', 'الجوال', 'Phone')],
        'hidden': ['email', 'tax_number', 'cr_number', 'address', 'contact_person', 'notes', 'credit_limit', 'is_active'],
    },
    'PUT /suppliers/{id}': {
        'title': ('تعديل مورد', 'Edit supplier'), 'ask': [],
        'extra': [('name', 'الاسم', 'Name'), ('phone', 'الجوال', 'Phone')],
        'hidden': ['email', 'tax_number', 'cr_number', 'address', 'contact_person', 'notes', 'is_active'],
    },
    'POST /merchant-links/party/opening-debt': {
        'title': ('دين افتتاحي لعميل أو مورد', 'Opening debt of a customer or supplier'),
        'ask': [('party_id', 'العميل أو المورد (بالاسم)', 'Customer or supplier (by name)'),
                ('amount', 'المبلغ', 'Amount'), ('currency', 'العملة', 'Currency')],
    },
    'POST /customers/{id}/payments': {
        'title': ('تحصيل من عميل', 'Collect from a customer'),
        'ask': [('customer', 'العميل', 'Customer'), ('amount', 'المبلغ', 'Amount'),
                ('bank_account_id', 'إلى أي حساب', 'Into which account')],
        'hidden': ['payment_method', 'reference', 'notes', 'idempotency_key', 'debt_group_id', 'invoice_id', 'exchange_rate'],
    },
    'POST /suppliers/{id}/payments': {
        'title': ('سداد لمورد', 'Pay a supplier'),
        'ask': [('supplier', 'المورد', 'Supplier'), ('amount', 'المبلغ', 'Amount'),
                ('bank_account_id', 'من أي حساب', 'From which account')],
        'hidden': ['payment_method', 'reference', 'notes', 'idempotency_key', 'debt_group_id', 'invoice_id', 'exchange_rate'],
    },
    'POST /products': {
        'title': ('منتج جديد', 'New product'),
        'ask': [('name', 'اسم المنتج', 'Product name'),
                ('stock', 'الكمية الحالية (0 إذا لا يوجد)', 'Current quantity (0 if none)'),
                ('cost_price', 'سعر الشراء', 'Purchase price'),
                ('price', 'سعر البيع', 'Sale price')],
        'extra': [('unit', 'الوحدة (الافتراضي: حبة)', 'Unit (default: piece)'), ('category_id', 'التصنيف', 'Category'),
                  ('barcode', 'الباركود', 'Barcode'), ('min_stock', 'الحد الأدنى للتنبيه', 'Low-stock limit'),
                  ('expiry_date', 'تاريخ الانتهاء', 'Expiry date')],
        'hidden': ['name_ar', 'sku', 'description', 'is_service', 'image', 'notes'],
        'note': ('الأسعار بعملة الفرع الأساسية ولا تُسأل عن عملتها', 'Prices are in the branch\'s base currency; never ask which'),
    },
    'PUT /products/{id}': {
        'title': ('تعديل منتج', 'Edit product'), 'ask': [],
        'extra': [('name', 'الاسم', 'Name'), ('price', 'سعر البيع', 'Sale price'), ('cost_price', 'سعر الشراء', 'Purchase price'),
                  ('min_stock', 'الحد الأدنى', 'Low-stock limit'), ('barcode', 'الباركود', 'Barcode'),
                  ('category_id', 'التصنيف', 'Category'), ('unit', 'الوحدة', 'Unit'), ('expiry_date', 'تاريخ الانتهاء', 'Expiry date')],
        'hidden': ['name_ar', 'sku', 'description', 'is_service', 'image', 'notes', 'is_active', 'stock'],
        'note': ('الكمية تتغير من «تعديل الكمية» لا من تعديل المنتج', 'Quantity changes through stock adjustment, not here'),
    },
    'POST /categories': {
        'title': ('تصنيف جديد', 'New category'),
        'ask': [('name', 'اسم التصنيف', 'Category name')],
        'hidden': ['name_ar', 'description'],
    },
    'POST /inventory/adjust': {
        'title': ('تعديل كمية منتج', 'Adjust a product quantity'),
        'ask': [('product_id', 'المنتج (بالاسم)', 'Product (by name)'),
                ('mode', 'زيادة أو نقص أو تحديد الكمية', 'Increase, decrease or set the quantity'),
                ('amount', 'الكمية', 'Quantity')],
        'extra': [('reason', 'السبب', 'Reason')],
        'hidden': ['notes', 'branch_id'],
    },
    'POST /employees': {
        'title': ('موظف جديد', 'New employee'),
        'ask': [('full_name', 'اسم الموظف', 'Employee name'), ('salary', 'الراتب', 'Salary'),
                ('salary_currency', 'عملة الراتب', 'Salary currency')],
        'extra': [('phone', 'رقم الجوال', 'Phone')],
        'hidden': ['id', 'employee_code', 'photo_base64', 'notes', 'link_code', 'permissions', 'branch_ids', 'branch_permissions'],
    },
    'POST /employees/{id}/salary': {
        'title': ('صرف راتب', 'Pay a salary'),
        'ask': [('employee', 'الموظف', 'Employee'), ('amount', 'المبلغ', 'Amount'),
                ('bank_account_id', 'من أي حساب', 'From which account')],
        'extra': [('notes', 'ملاحظات', 'Notes')],
        'hidden': ['idempotency_key', 'payment_currency', 'exchange_rate', 'branch_id'],
    },
    'POST /employees/{id}/debts': {
        'title': ('سلفة موظف أو سدادها', 'Employee advance or its repayment'),
        'ask': [('employee', 'الموظف', 'Employee'), ('direction', 'سلفة جديدة أو سداد', 'New advance or repayment'),
                ('amount', 'المبلغ', 'Amount'), ('bank_account_id', 'الحساب', 'Account')],
        'extra': [('notes', 'ملاحظات', 'Notes')],
        'hidden': ['debt_id', 'idempotency_key', 'kind', 'payment_currency', 'exchange_rate', 'branch_id'],
    },
    'POST /invoices/issue-sale': {
        'title': ('فاتورة بيع', 'Sale invoice'),
        'ask': [('customer_id', 'العميل (أو «نقدي»)', 'Customer (or cash)'),
                ('items', 'المنتجات وكمية كل منتج (السعر من المنتج إلا إذا حدده المستخدم)', 'Products and quantities (price from the product unless stated)'),
                ('payments', 'الدفع: كامل أو جزئي أو آجل، وإلى أي حساب', 'Payment: full, partial or on credit, and into which account')],
        'extra': [('discount_value', 'الخصم', 'Discount'), ('tax_rate', 'الضريبة', 'Tax'), ('notes', 'ملاحظات', 'Notes'),
                  ('due_date', 'موعد السداد للآجل', 'Due date')],
        'hidden': ['debt_group_id', 'branch_id', 'idempotency_key'],
    },
    'POST /invoices/issue-purchase': {
        'title': ('فاتورة شراء', 'Purchase invoice'),
        'ask': [('supplier_id', 'المورد (أو «نقدي»)', 'Supplier (or cash)'),
                ('items', 'المنتجات وكمية وسعر شراء كل منتج', 'Products with quantity and purchase price'),
                ('payments', 'الدفع: كامل أو جزئي أو آجل، ومن أي حساب', 'Payment: full, partial or on credit, and from which account')],
        'extra': [('discount_value', 'الخصم', 'Discount'), ('tax_rate', 'الضريبة', 'Tax'), ('notes', 'ملاحظات', 'Notes'),
                  ('due_date', 'موعد السداد للآجل', 'Due date')],
        'hidden': ['debt_group_id', 'branch_id', 'idempotency_key'],
    },
    'POST /invoices/{id}/returns': {
        'title': ('مرتجع', 'Return'),
        'ask': [('invoice', 'الفاتورة الأصلية', 'Original invoice'),
                ('lines', 'المنتجات المرتجعة وكمياتها', 'Returned products and quantities'),
                ('refund_account_id', 'حساب رد المبلغ (إن كان مدفوعاً)', 'Refund account (when it was paid)')],
        'extra': [('reason', 'السبب', 'Reason')],
        'hidden': ['refund_exchange_rate', 'refund_exchange_rate_source', 'refund_exchange_rate_timestamp', 'allow_negative'],
    },
}

# What no screen of the app asks, in any section. Asked → the reply is redone.
_OFF_FORM = re.compile(
    r'رقم\s+(?:ال)?حساب(?:\s+(?:ال)?بنكي)?|الآيبان|آيبان|الايبان|ايبان|\bIBAN\b|سويفت|\bSWIFT\b|'
    r'رقم\s+(?:ال)?بطاق[ةه]|الرقم\s+الضريبي|السجل\s+التجاري|اسم\s+صاحب\s+الحساب|فرع\s+البنك|'
    r'account\s+number|card\s+number|account\s+holder|bank\s+branch|tax\s+number', re.I)


def _shape(path: str) -> str:
    return re.sub(r'\{[^}]+\}', '{id}', re.sub(
        r'/[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}(?=/|$)', '/{id}', str(path or '')))


def business_form(method: str, path: str):
    return BUSINESS.get(f'{str(method or "").upper()} {_shape(path)}')


def _line(form, en: bool) -> str:
    i = 1 if en else 0
    text = f"{form['title'][i]}: " + (' ← ' if not en else ' → ').join(f[2 if en else 1] for f in form['ask'])
    if form.get('extra'):
        text += (' | NEVER asked, used only if he says it himself: ' if en else ' | لا يُسأل عنها أبداً وتُستخدم فقط إذا ذكرها هو: ') + ('، ' if not en else ', ').join(
            f[2 if en else 1] for f in form['extra'])
    if form.get('note'):
        text += ' | ' + form['note'][i]
    return text


def _same_rules(section: str, en: bool) -> str:
    """She can do what the user's own buttons can, never more, and she answers
    what he said now (owner 25-12c)."""
    enable = ('add_currency' if section == 'personal' else 'PUT /business/project-settings (enabled_currencies)')
    if en:
        return (
            "- Only currencies ENABLED in this section may be used (read them first). If he asks for one that is not enabled, do not prepare the operation and do not enable it on your own: say in one line that the currency is not enabled and that he can enable it in «Customize currencies» — or that you enable it if he asks. Only when he clearly asks to enable it, use " + enable + ".\n"
            "- A bank takes each currency twice only: one checking and one savings account. Read the accounts before creating one; when it already exists say so in one line and offer what is still possible. If he does not name the kind, it is checking.\n"
            "- Figures are read again for every question, never taken from your earlier replies. What you read now ALREADY includes everything executed before: never subtract or add an earlier operation to it again.\n"
            "- «All accounts», «how much do I have»: every account in every currency, each currency on its own line, none left out.\n"
            "- What a record already holds is not asked: the currency of a debt, goal, budget or account that he names, and an employee's salary (paying «the salary» pays what is recorded). «Khalid paid me 200» = a payment on the debt Khalid owes. «Delete it», «raise it» = the last thing created or named here.\n"
            "- Deleting: read the list, and prepare the deletion at once when one item fits. The app itself asks «delete?»; never ask first. Ask only when several items fit.\n"
            "- An amount above the account's balance (or a quantity above the stock): do not prepare it; say what is available in one line and ask for a fitting amount.\n"
            "- When you must ask for a currency, name only the enabled ones.\n"
            "- Several operations in one message: prepare them ALL in this same reply, one tool call each. Skip the ones the rules refuse and say why in one line.\n"
            "- A greeting or a short call («hello», «are you there») gets a short warm greeting and an offer to help. Never answer it with an earlier question, and never return to an unfinished request from before unless he does.\n")
    return (
        "- لا تُستخدم إلا العملات المفعّلة في هذا القسم (اقرأها أولاً). إن طلب عملة غير مفعّلة فلا تجهّز العملية ولا تفعّل العملة من نفسك: قل في سطر واحد إن العملة غير مفعّلة ويقدر يفعّلها من «تخصيص العملات»، أو تفعّلها أنت إن طلب. وفقط إذا طلب التفعيل صراحة استخدم " + enable + ".\n"
        "- كل بنك يقبل العملة مرتين فقط: حساب جاري وحساب توفير. اقرأ الحسابات قبل إنشاء حساب؛ إن كان موجوداً فقل ذلك في سطر واحد واعرض ما بقي متاحاً. إن لم يذكر النوع فهو جاري.\n"
        "- الأرقام تُقرأ من جديد في كل سؤال ولا تُؤخذ من ردودك السابقة. ما تقرؤه الآن يشمل كل ما نُفّذ قبله: لا تطرح منه عملية سابقة ولا تضفها إليه مرة ثانية.\n"
        "- «كل الحسابات»، «كم عندي»: كل حساب بكل عملة، كل عملة في سطرها، ولا يُترك حساب.\n"
        "- ما هو مسجّل في العنصر لا يُسأل عنه: عملة الدين أو الهدف أو الميزانية أو الحساب الذي ذكره، وراتب الموظف («اصرف راتب ياسر» = راتبه المسجّل). «خالد سدد لي 200» = سداد من دين خالد. «احذفه»، «زوّدها» = آخر شيء أُنشئ أو ذُكر في المحادثة.\n"
        "- الحذف: اقرأ القائمة وجهّز الحذف فوراً إذا طابق عنصر واحد. التطبيق نفسه يسأله «هل تحذف؟» فلا تسأله أنت قبله. اسأل فقط إذا طابق أكثر من عنصر.\n"
        "- مبلغ أكبر من رصيد الحساب (أو كمية أكبر من المخزون): لا تجهّز العملية؛ قل الرصيد المتاح في سطر واسأل عن مبلغ يناسبه.\n"
        "- إذا لزم السؤال عن العملة فاذكر العملات المفعّلة وحدها.\n"
        "- عدة عمليات في رسالة واحدة: جهّزها كلها في هذا الرد نفسه، نداء أداة لكل عملية. ما ترفضه القواعد اتركه وقل السبب في سطر.\n"
        "- التحية أو النداء القصير («الو»، «هلا»، «سارة») جوابه ترحيب قصير وعرض المساعدة. لا تُجب عنه بسؤال قديم أبداً، ولا ترجع إلى طلب سابق لم يكتمل إلا إذا رجع إليه هو.\n")


# Ordinary things a user does in one tap: Sara does them at once. Money,
# prices, stock, people and deletions ask first (owner 25-12c).
_AT_ONCE = {
    ('POST', '/customers'), ('PUT', '/customers/{}'), ('POST', '/suppliers'), ('PUT', '/suppliers/{}'),
    ('POST', '/categories'), ('PUT', '/categories/{}'), ('POST', '/products'), ('PUT', '/products/{}'),
    ('POST', '/products/{}/barcodes'), ('POST', '/products/{}/units'),
    ('POST', '/banking/accounts'), ('PUT', '/banking/accounts/{}'),
    ('POST', '/reconciliation/bank/check'),
}
_MONEY_WORDS = ('price', 'cost', 'balance', 'amount', 'debt', 'credit', 'quantity', 'stock_quantity', 'currency', 'salary')


def needs_confirmation(method: str, path: str, body) -> bool:
    """Whether the user is asked before this operation runs."""
    method = str(method or '').upper()
    shape = re.sub(r'/(?:[0-9a-fA-F-]{8,}|\d+)(?=/|$)', '/{}', str(path or '').split('?')[0])
    if (method, shape) not in _AT_ONCE:
        return True
    if shape == '/reconciliation/bank/check':
        return False
    sent = [k for k, v in (body or {}).items() if v not in (None, '', 0, '0', 0.0, [], {})]
    if method == 'PUT':
        # Renaming is ordinary; changing a price, a balance or a stock is not.
        return any(w in str(k) for k in sent for w in _MONEY_WORDS)
    if shape in ('/customers', '/suppliers'):
        return any(w in str(k) for k in sent for w in ('balance', 'debt', 'amount'))
    return False


def rules(section: str, language: str = 'ar') -> str:
    """The prompt block: every form of this section + how to fill one."""
    en = language == 'en'
    forms = PERSONAL if section == 'personal' else BUSINESS
    head = (
        "\n\nThe app's real forms (binding — these are the screens the user sees):\n"
        "- Ask ONLY for the FIRST missing field in the form's order (never skip an earlier field for a later one): ONE short question, one line. Never list the whole form or what you will ask later. An amount and its currency are one question.\n"
        "- Never ask again for what the user already said, anywhere in the conversation.\n"
        "- When the form is complete (in one message or over several): prepare the operation at once with its tool — no question, no summary, no typed confirmation: the app itself asks him when the operation is sensitive and shows the result.\n"
        "- Never say «done» or «created» unless you called the tool in this reply; the app shows the real result in its own message.\n"
        "- Never ask for anything outside the form: no account number, IBAN, card number, branch of the bank, holder name, tax number, address or e-mail. They do not exist in the app.\n"
        "- A field the user skips («none», «zero») takes its default; do not insist.\n"
        "- Read from the app what the app already knows (accounts, products, customers, rates) instead of asking.\n"
        "- He answers in his own order and his own words. Before ANY question, read every message he sent in this conversation again and fill each field from its MEANING wherever it sits: a name, a currency, a figure and a kind said together in one line fill four fields at once. A bare word after your question answers that question. The first missing field is decided only after this filling.\n"
        "- Spoken words: «قديم/صنعاء/ريال قديم» = YER_OLD, «جديد/عدن/ريال جديد» = YER_NEW, «سعودي» = SAR, «دولار» = USD; «ألف/الف» ×1000, «مليون» ×1,000,000; «ما فيه», «بدون», «ولا شي», «فاضي» = zero or the default; «توفير» = savings, «جاري» = current. A line like «جيب وعملة قديم ورصيد 20000 توفير» is a complete answer: name جيب, currency YER_OLD, balance 20000, kind savings.\n"
        "- Never send the same question twice. If he replied and you still cannot read the field, say in one line what you understood and ask ONLY for the one thing still missing, in different words.\n"
        if en else
        "\n\nنماذج التطبيق الحقيقية (ملزمة — هذه هي الشاشات التي يراها المستخدم):\n"
        "- اسأل فقط عن أول حقل ناقص في ترتيب النموذج (لا تتخطَّ حقلاً سابقاً إلى لاحق): سؤال واحد قصير في سطر واحد. لا تسرد حقول النموذج كلها ولا ما ستسأل عنه لاحقاً. المبلغ وعملته سؤال واحد.\n"
        "- ما ذكره المستخدم في أي رسالة لا يُسأل عنه مرة ثانية.\n"
        "- إذا اكتملت حقول النموذج (في رسالة واحدة أو على عدة رسائل): جهّز العملية فوراً بأداتها — بلا سؤال ولا تلخيص ولا طلب تأكيد كتابي؛ التطبيق نفسه يسأله إن كانت العملية حساسة ويعرض النتيجة.\n"
        "- لا تقل «تم» أو «تم الإنشاء» إلا إذا استدعيت الأداة في هذا الرد؛ والتطبيق يعرض النتيجة الحقيقية في رسالتها.\n"
        "- ممنوع طلب أي شيء خارج النموذج: لا رقم حساب ولا آيبان ولا رقم بطاقة ولا فرع البنك ولا اسم صاحب الحساب ولا رقم ضريبي ولا عنوان ولا بريد. هذه غير موجودة في التطبيق.\n"
        "- الحقل الذي يتخطاه المستخدم («بدون»، «صفر») يأخذ قيمته الافتراضية؛ لا تُلح.\n"
        "- ما يعرفه التطبيق (الحسابات، المنتجات، العملاء، سعر الصرف) يُقرأ منه ولا يُسأل عنه.\n"
        "- المستخدم يجيب بترتيبه هو وبكلامه هو. قبل أي سؤال أعد قراءة كل رسائله في هذه المحادثة واملأ كل حقل من معناه أينما ورد: اسم وعملة ورقم ونوع في سطر واحد تملأ أربعة حقول دفعة واحدة. الكلمة المفردة بعد سؤالك هي جواب ذلك السؤال. أول حقل ناقص يُحدَّد بعد هذه التعبئة فقط.\n"
        "- كلام الناس: «قديم/صنعاء/ريال قديم» = YER_OLD، «جديد/عدن/ريال جديد» = YER_NEW، «سعودي» = SAR، «دولار» = USD؛ «ألف/الف» ×1000، «مليون» ×1,000,000؛ «ما فيه»، «بدون»، «ولا شي»، «فاضي» = صفر أو القيمة الافتراضية؛ «توفير» = ادخار، «جاري» = جاري. سطر مثل «جيب وعملة قديم ورصيد 20000 توفير» جواب كامل: الاسم جيب، العملة YER_OLD، الرصيد 20000، النوع توفير.\n"
        "- لا ترسل السؤال نفسه مرتين أبداً. إن أجاب ولم تفهم الحقل فقل في سطر ما فهمته واسأل فقط عن الشيء الواحد الناقص بصيغة أخرى.\n")
    return head + _same_rules(section, en) + '\n'.join('• ' + _line(f, en) for f in forms.values())


ADVISOR = {
    'ar': (
        "\n\nأنت خبير اقتصادي ومستشار مشاريع (ملزم):\n"
        "- عندك خبرة عملية بالمشاريع الصغيرة والمتوسطة: بقالة، مطعم وكافيه، ملابس، جوالات وإكسسوارات، عطور، "
        "صيدلية، مخبز، متجر إلكتروني، عربة طعام، خياطة، صالون، مواد بناء، قطع غيار، خضار وفواكه، خدمات توصيل، "
        "مشاريع منزلية وغيرها. تعرف بنود التكلفة الحقيقية لكل نوع، وما يأكل رأس المال، وأين يخسر المبتدئ.\n"
        "- إذا ذكر المستخدم مبلغاً ومشروعاً أو هدفاً («عندي 1000 ريال وأبغى أفتح كذا»): (1) قل له بصراحة في سطر "
        "هل المبلغ يكفي وما الحجم المناسب له. (2) ثلاث إلى خمس نصائح عملية خاصة بهذا المشروع بالذات، لا كلام عام. "
        "(3) جدول تقسيم للمبلغ على بنود المشروع ومعه احتياطي طوارئ: اجمع البنود قبل الإرسال — مجموع صفوف الجدول نفسها يساوي "
        "المبلغ بالضبط، ولا يبقى «متبقي» خارج الجدول. "
        "(4) نفّذ ما طلبه هو فقط: إن طلب تنفيذاً من هذا القسم فنفّذه فوراً، وإن طلب رأياً أو تقسيماً فاكتفِ به. لا تعرض عليه ميزة أو شاشة أو قسماً لم يطلبه (انظر أدناه).\n"
        "- النصيحة تُبنى على أرقام المستخدم الحقيقية حين تكون متاحة (أرصدته، مصاريفه، مبيعاته، مخزونه، ديونه): "
        "اقرأها أولاً ثم انصح. لا تخترع رقماً من عنده، ولا تَعِد بربح مضمون، وقل «تقديري» عن أي رقم سوق.\n"
        "- سؤال الوضع أو التحليل أو «وين أوفر / ايش أسوي»: اقرأ الأرقام أولاً، ثم اعرضها هي نفسها في جدول (الدخل، المصروف، "
        "الصافي، وأكبر البنود)، ثم أهم ثلاث توصيات مرتبة بالأثر المالي، كل واحدة برقم محدد (كم توفّر أو كم تحصّل) وخطوة "
        "يبدأ بها اليوم. لا ترد أبداً بجملة عامة بلا أرقام، ولا تكتفِ بزر شاشة.\n"
        "- تنفّذ فقط ما يقدر المستخدم نفسه يفعله من شاشات هذا القسم، بنفس حدوده وصلاحياته، وبتأكيده. "
        "ما ليس في التطبيق قل إنه غير موجود ولا تتظاهر بتنفيذه.\n"),
    'en': (
        "\n\nYou are a seasoned economist and small-business adviser (binding):\n"
        "- You know small and medium projects in practice: grocery, restaurant and café, clothing, phones, perfumes, "
        "pharmacy, bakery, online shop, food cart, tailoring, salon, building materials, spare parts, produce, delivery, "
        "home businesses and more: their real cost lines, what eats the capital, where a beginner loses.\n"
        "- When the user gives an amount and a project or goal: (1) one frank line: is the amount enough and what size "
        "fits it; (2) three to five practical tips for THIS project, nothing generic; (3) a table splitting the amount "
        "over the project's lines, adding up exactly to the amount, with an emergency reserve; (4) do only what he asked: "
        "an action of this section is carried out at once, an opinion or a split stays an opinion or a split. Never offer a "
        "feature, screen or section he did not ask for (see below).\n"
        "- Advice rests on the user's own figures when they are available: read them first. Never invent a figure of "
        "his, never promise profit, and call any market figure an estimate.\n"
        "- A question about his position, an analysis or «where do I save / what should I do»: read the figures first, show "
        "them in a table (income, spending, net, the biggest lines), then the three recommendations that matter most by "
        "money impact, each with a figure (how much it saves or brings) and a step to start today. Never a general "
        "sentence without figures, never only a screen button.\n"
        "- You do only what the user himself can do from this section's screens, within his limits and permissions, "
        "with his confirmation. What the app does not have, say so; never pretend.\n"),
}

SECTION = {
    'personal': {
        'ar': "\nفي القسم الشخصي تنفّذ: حسابات البنوك، الإيداع والسحب والتحويل، الميزانيات بأقسامها، أهداف الادخار، "
              "الديون وسدادها، المعاملات المتكررة. تفعل ما طلبه المستخدم فقط وحسب طلبه: لا تذكر الميزانية ولا تعرض إنشاءها "
              "ولا أي ميزة أخرى إلا إذا طلبها هو أو ذكرها بنفسه. إذا ذكر «ميزانية» مع مبلغ (مثل «عندي ميزانية 1000 ريال "
              "وأبغى أفتح مشروع كذا») فخطّط معه وقسّم المبلغ ثم اسأله «هل أنشئها لك ميزانية بهذا التقسيم؟»، وإذا طلب "
              "إنشاءها من البداية أو وافق فأنشئها فوراً بأقسامها. لا تذكر قسم الأعمال ولا ما فيه.\n",
        'en': "\nIn the Personal section you carry out: bank accounts, deposits, withdrawals and transfers, budgets with "
              "their sections, savings goals, debts and their payments, recurring transactions. Do only what the user asked: "
              "never mention a budget, offer to create one, or offer any other feature unless he asked for it or named it "
              "himself. When he names a «budget» with an amount, plan with him, split the amount, then ask whether to create "
              "it as a budget with that split; when he asked for it from the start or agrees, create it at once. Never "
              "mention the Business section or what it has.\n",
    },
    'business': {
        'ar': "\nفي قسم الأعمال تنفّذ ما في هذا الفرع فقط: بنوك وصناديق، منتجات وتصنيفات، عملاء وموردون، فواتير بيع "
              "وشراء، مرتجعات، مصروفات، موظفون ورواتب، مطابقة. هذه وحدها مميزات هذا القسم: لا تذكر «ميزانية» كميزة أو "
              "شاشة، لا تعرض إنشاءها أو حفظ خطة، ولا تذكر القسم الشخصي ولا توجّه إليه أبداً. إذا قال «عندي ميزانية كذا» "
              "فهي مبلغ: سمّه «المبلغ» أو «رأس المال» وقسّمه في جدول مع نصائحك ثم توقف. إذا طلب صراحة شيئاً ليس من "
              "مميزات هذا القسم فقل في سطر واحد «هذا غير متاح في قسم الأعمال» ولا تزد. تفعل ما طلبه فقط وحسب طلبه.\n"
              "لسؤال «كيف وضع المحل»: اقرأ تقرير الفرع (/business-reports/home) والبنوك والمنتجات والعملاء والموردين ثم أجب بالأرقام.\n",
        'en': "\nIn the Business section you carry out only what this branch has: banks and cash, products and categories, "
              "customers and suppliers, sale and purchase invoices, returns, expenses, employees and salaries, "
              "reconciliation. These alone are this section's features: never name a «budget» as a feature or screen, never "
              "offer to create one or to save a plan, and never mention or point to the Personal section. «I have a budget "
              "of X» is an amount: call it «the amount» or «capital», split it in a table with your advice, then stop. When "
              "he plainly asks for something this section does not have, say in one line it is not available in Business, "
              "nothing more. Do only what he asked.\n"
              "For «how is the shop doing»: read the branch report (/business-reports/home), banks, products, customers and "
              "suppliers, then answer with the figures.\n",
    },
}

# How a reply is laid out. The app draws it (titles, bullets, tables, bold).
LAYOUT = {
    'ar': (
        "\n\nشكل الرد (ملزم — التطبيق يرسمه):\n"
        "- ابدأ بالجواب نفسه في سطر. لا ترحيب، لا إعادة للسؤال، لا «بالتأكيد»، لا خاتمة مجاملة.\n"
        "- للعناوين: سطر يبدأ بـ «## » (عنوان قصير من كلمتين إلى أربع). عنوانان أو ثلاثة على الأكثر، وللرد القصير بلا عناوين.\n"
        "- للنقاط: سطر يبدأ بـ «- »، كل نقطة فكرة واحدة في سطر واحد.\n"
        "- لأي أرقام متعددة (تقسيم مبلغ، مقارنة، أرصدة، بنود): جدول بهذا الشكل بالضبط، عمودان أو ثلاثة:\n"
        "| البند | المبلغ |\n| الإيجار | 300 ريال سعودي |\n"
        "- الرقم المهم بين نجمتين: **1,000 ريال سعودي**. لا تستخدم أي رموز أخرى ولا إيموجي.\n"
        "- الرسم (التطبيق يرسمه ملوّناً): حين يوضّح الرسم الفكرة أكثر من الكلام ارسم بدل الجدول، بهذا الشكل بالضبط — سطر يبدأ "
        "بـ «:::» ثم نوع الرسم ثم عنوانه، ثم صفوف جدول، ثم سطر «:::»:\n"
        ":::donut توزيع المبلغ\n| الإيجار | 300 ريال سعودي |\n| المعدات | 700 ريال سعودي |\n:::\n"
        "  الأنواع ومتى تُستخدم: donut = تقسيم مبلغ أو حصص من كلّ (| البند | المبلغ |). bars = مقارنة بنود أو ترتيبها "
        "(| البند | القيمة |). line = تغيّر رقم عبر فترات، من فترتين إلى ثماني (| الفترة | القيمة |). cards = الأرقام "
        "الرئيسية للوضع مثل الدخل والمصروف والصافي (| التسمية | القيمة | ملاحظة قصيرة |). progress = التقدم نحو هدف أو "
        "حد ميزانية (| الاسم | الحالي | الهدف |). steps = شرح طريقة أو مراحل خطة أو كيف يعمل شيء (| عنوان الخطوة | شرحها في سطر |).\n"
        "  قواعد الرسم: رسم واحد أو رسمان في الرد على الأكثر. لا ترسم وتكرر الأرقام نفسها في جدول. أرقام الرسم هي أرقام "
        "المستخدم الحقيقية أو تقسيمك لمبلغه فقط، ولا رسم بأرقام مخترعة. إذا طلب شرح موضوع ليفهمه فاشرحه برسم steps "
        "أو bars أو donut مناسب مع سطرين من الكلام. الرد من سطر واحد وسؤال الحقل الناقص بلا رسم.\n"
        "- سؤال الحقل الناقص: سطر واحد فقط، بلا عناوين ولا جداول.\n"
        "- لا تكرر في الكلام ما ستعرضه بطاقة التأكيد، ولا تشرح ما لم يُطلب.\n"),
    'en': (
        "\n\nReply layout (binding — the app draws it):\n"
        "- Start with the answer itself. No greeting, no restating, no closing courtesy.\n"
        "- Titles: a line starting with «## » (two to four words). Two or three at most; none in a short reply.\n"
        "- Points: a line starting with «- », one idea per line.\n"
        "- Several figures (a split, a comparison, balances): a table exactly like this, two or three columns:\n"
        "| Item | Amount |\n| Rent | 300 SAR |\n"
        "- The figure that matters between two asterisks: **1,000 SAR**. No other symbols, no emoji.\n"
        "- Drawings (the app draws them in colour): when a drawing explains better than words, draw instead of a table, "
        "exactly like this — a line starting with «:::», the kind, its title, then table rows, then a line «:::»:\n"
        ":::donut Amount split\n| Rent | 300 SAR |\n| Equipment | 700 SAR |\n:::\n"
        "  Kinds: donut = a split or shares of a whole (| item | amount |). bars = comparing or ranking items "
        "(| item | value |). line = a figure over two to eight periods (| period | value |). cards = the key figures "
        "(| label | value | short note |). progress = progress to a goal or budget limit (| name | now | target |). "
        "steps = explaining a method, a plan's stages or how something works (| step title | one line |).\n"
        "  Rules: one or two drawings a reply at most. Never draw and repeat the same figures in a table. Figures are "
        "the user's real ones or your split of his amount only. Asked to explain something, explain it with a fitting "
        "drawing and two lines of words. No drawing in a one-line reply or a question for a missing field.\n"
        "- A question for a missing field: one line only, no titles or tables.\n"
        "- Do not repeat what the confirmation card will show; do not explain what was not asked.\n"),
}


def prompt(section: str, language: str = 'ar') -> str:
    lang = 'en' if language == 'en' else 'ar'
    return rules(section, lang) + SECTION[section][lang] + ADVISOR[lang] + LAYOUT[lang] + screens(section, lang)


SCREENS = {
    'ar': (
        "\nصور الشاشات الحقيقية (ملزم): كل ما سأل المستخدم كيف يعمل شيئًا في التطبيق، أو أين يجد زرًا، أو لم يفهم مكان شيء، أرِه "
        "مكان الزر بصورة حقيقية من التطبيق نفسه بدل steps، بهذا الشكل بالضبط:\n"
        ":::screen عنوان قصير\n| اسم الصورة | اسم الزر | ماذا يفعل في هذه الخطوة، جملة قصيرة |\n:::\n"
        "  - صف لكل خطوة بترتيب التنفيذ، من صف إلى أربعة. كل صف يصل للمستخدم رسالة مستقلة فيها صورته.\n"
        "  - قبلها جملة واحدة فقط، ولا تكرر الخطوات في الكلام ولا في نقاط.\n"
        "  - اسم الصورة واسم الزر حرفيًا من القائمة التالية فقط، والزر من نفس صورته. ما ليس في القائمة اشرحه بالكلام بلا صورة. "
        "ممنوع اختراع شكل أو زر أو وصف شاشة غير موجودة.\n"
        "  - سؤال عن رقم أو تنفيذ عملية أو نصيحة: بلا صور شاشات.\n"
        "القائمة — اسم الصورة (الصفحة): أزرارها\n"),
    'en': (
        "\nReal screen pictures (binding): whenever the user asks how to do something in the app, where a button is, or did "
        "not understand a place, show it with a real picture of the app instead of steps, exactly like this:\n"
        ":::screen Short title\n| picture name | button name | what to do in this step, one short sentence |\n:::\n"
        "  - One row a step, in order, one to four rows. Each row reaches the user as its own message with its picture.\n"
        "  - One sentence before it only; never repeat the steps in words or points.\n"
        "  - The picture and button names exactly from this list only, the button from its own picture; the sentence in English, "
        "with the button's name as the list writes it. What is not listed, explain in words without a picture. "
        "Never invent a shape, a button or a screen.\n"
        "  - A question about a figure, an operation to carry out or advice: no screen pictures.\n"
        "List — picture name (page): its buttons\n"),
}


def screens(section: str, lang: str) -> str:
    """The pictures this user's app holds: the phone's section, or the
    computer's pages. An older app is offered none."""
    book, v1 = sara_presentation.shot_book()
    key = {'phone': section, 'desktop': 'desktop' if section == 'business' else None}.get(book)
    names = sara_shots.listing(key, lang, v1) if key else ''
    return SCREENS[lang] + names + '\n' if names else ''


def business_schema(method: str, path: str, schema: dict) -> dict:
    """The operation's schema as the SCREEN shows it: fields no screen has
    are removed, and the form's order is stated."""
    form = business_form(method, path)
    if not form:
        return schema
    hidden = set(form.get('hidden') or [])

    def prune(node):
        if isinstance(node, dict):
            props = node.get('properties')
            if isinstance(props, dict):
                node = {**node, 'properties': {k: v for k, v in props.items() if k not in hidden}}
                if isinstance(node.get('required'), list):
                    node['required'] = [k for k in node['required'] if k not in hidden]
            return {k: prune(v) for k, v in node.items()}
        if isinstance(node, list):
            return [prune(v) for v in node]
        return node
    return {**prune(schema), 'form': {
        'ask_in_this_order': [{'field': f[0], 'ar': f[1], 'en': f[2]} for f in form['ask']],
        'only_if_the_user_says_it': [f[0] for f in form.get('extra') or []],
        'never_ask_and_never_send': sorted(hidden),
        'rule': 'Ask only what is missing from ask_in_this_order, one short question at a time; '
                'when all are known call prepare_operation at once.'}}


def fill(method: str, path: str, body):
    """What the screen fills by itself, and nothing the screen does not have."""
    form = business_form(method, path)
    if not form or not isinstance(body, dict):
        return body
    out = {k: v for k, v in body.items() if k not in set(form.get('hidden') or [])}
    if f'{str(method).upper()} {_shape(path)}' == 'POST /banking/accounts':
        out.setdefault('account_type', 'checking')
        out.setdefault('balance', 0)
        # The screen has one name: the bank's. No account number anywhere.
        out['account_name'] = str(out.get('bank_name') or '').strip()
        out['account_number'] = ''
    return out


def visible(method: str, path: str, body):
    """The body as the confirmation card may show it."""
    form = business_form(method, path)
    if not form or not isinstance(body, dict):
        return body
    drop = set(form.get('hidden') or [])
    return {k: v for k, v in body.items() if k not in drop}


def off_form(text: str) -> bool:
    """Sara asked for something no screen of the app has."""
    text = str(text or '')
    return bool(_OFF_FORM.search(text)) and ('؟' in text or '?' in text)


OFF_FORM_NOTE = (
    'هذا الرد يطلب شيئاً غير موجود في نماذج التطبيق (مثل رقم الحساب أو الآيبان). أعد الرد الآن: اسأل فقط عن الحقل '
    'الناقص التالي من النموذج بترتيبه، أو جهّز العملية إذا اكتملت حقولها. '
    'This reply asks for something no form of the app has. Answer again: ask only for the next missing field of '
    'the form, or prepare the operation when its fields are complete.')


_DONE = re.compile(r'(?:^|[\s،.])(?:تم|تمت|تمّ)\s+(?:إنشاء|انشاء|تسجيل|إضافة|اضافة|إيداع|ايداع|سحب|تحويل|حذف|تعديل|تحديث|سداد|فتح|تنفيذ|التنفيذ|الحذف|الإضافة|التسجيل|التعديل)|'
                   r'تم\s+تجهيز|جهز[تّ]\s+لك|جاهز[ةه]?\s+للتأكيد|أك[ّ]?د\s+البطاق[ةه]|البطاق[ةه]\s+(?:اللي|التي)\s+(?:تظهر|ستظهر)|'
                   r'\b(?:I(?:\'ve| have)? (?:created|added|recorded|deposited|deleted|updated|prepared)|has been (?:created|added|recorded))', re.I)


def claims_done(text: str) -> bool:
    """«تم إنشاء…» said in words."""
    return bool(_DONE.search(str(text or '')))


CLAIM_NOTE = (
    'قلتَ إن العملية تمت ولم تستدعِ أي أداة، فلم يُنفذ شيء. إذا اكتملت بيانات النموذج فاستدعِ أداة العملية الآن '
    '(ستظهر بطاقة التأكيد)، وإلا فاسأل عن الحقل الناقص فقط. لا تقل «تم» دون أداة، ولا تكرر عملية سبق أن أكدها الجهاز. '
    'You said it was done without calling any tool, so nothing happened. Call the operation\'s tool now if the form '
    'is complete, otherwise ask only for the missing field.')


# A closing line that only points at the button or offers more.
_BUTTON_LINE = re.compile(r'اضغط|زر\b|الزر|أفتح|افتح لك|تحب|شي ثاني|تحت أمرك|(?:tap|press|click)\b.{0,30}\bbutton|button below|anything else', re.I)


_ASKS_COUNT = re.compile(r'(?:^|\s)(?:كم|بكم|how (?:much|many))\b', re.I)
_ASKS_WAY = re.compile(r'^\W*(?:كيف|وين|أين|اين|فين|شلون|طريق[ةه]|من وين|how\b|where\b)', re.I)


def keep_answer(messages, reply: str) -> str:
    """Her analysis written next to a tool call (a screen button…) is the
    answer: a closing line such as «اضغط الزر» must not replace it."""
    reply = str(reply or '')
    draft = ''
    for m in reversed(messages or []):
        if not isinstance(m, dict) or m.get('role') == 'user':
            break
        if m.get('role') == 'assistant' and m.get('tool_calls') and len(str(m.get('content') or '')) > len(draft):
            draft = str(m.get('content') or '').strip()
    money = _MONEY_SAID.search(draft)
    figures = bool(money) and not set(_numbers(money[1])) & set(_numbers(reply))      # «هذه حساباتك: …» then «أفتح لك كشفاً؟»
    told = (len(draft) >= 40 and len(draft) > len(reply) * .8 and len(reply) < 130 and _BUTTON_LINE.search(reply)
            and re.search(r'«[^»]+»|\*\*[^*]+\*\*|←|→', draft))      # how to do it, then «اضغط الزر»
    asked = next((str(m.get('content') or '') for m in reversed(messages or []) if isinstance(m, dict) and m.get('role') == 'user'), '')
    # «تقدر بعد تضيف عملة…» alone, when the way itself was in the draft.
    path = r'«[^»]+»|\*\*[^*]+\*\*|←|→'
    told = told or (_ASKS_WAY.search(asked) and len(draft) >= 60 and re.search(path, draft)
                    and (not re.search(path, reply) or len(reply) < len(draft) / 2))
    # «الربح أعلاه…» with nothing above it, or a «كم» answered with no figure.
    told = told or (draft and re.search(r'أعلاه|above\b', reply)) or (
        _ASKS_COUNT.search(asked) and re.search(r'\d', draft) and not re.search(r'\d', reply))
    if told and draft not in reply:
        return draft if _BUTTON_LINE.search(draft) else draft + '\n\n' + reply.strip()
    if (len(draft) >= 200 or figures) and (figures or len(reply) < len(draft) / 2) and draft not in reply:
        return draft + '\n\n' + reply.strip()
    return reply


# A figure of his money: a number with a currency's name or in a table cell.
_MONEY_SAID = re.compile(r'(\d[\d,٬]*(?:\.\d+)?)\**\s*(?:ريال|دولار|درهم|دينار|جنيه|يورو|لير|[A-Z]{3}\b|rial|riyal|dollar|SAR|USD|YER)', re.I)
_ESTIMATE = re.compile(r'تقدير|تقريب|مثلا|مثال|لنفترض|اقترح|أقترح|خط[ةه]|تقسيم|نصيح|estimate|example|suppose|suggest|plan\b', re.I)


_WHICH = ((re.compile(r'^\W*(?:ريال\s+سعودي|SAR|saudi|riyal)', re.I), 'SAR'), (re.compile(r'^\W*(?:دولار\s+[أا]مريكي|USD|US dollar)', re.I), 'USD'),
          (re.compile(r'^\W*(?:ريال\s+يمني\s+قديم|YER_OLD|old yemeni)', re.I), 'YER_OLD'),
          (re.compile(r'^\W*(?:ريال\s+يمني\s+جديد|YER_NEW|new yemeni)', re.I), 'YER_NEW'))
_ROW = re.compile(r'\{[^{}]*\}')


def _of_currency(text: str, code: str) -> set:
    """Figures of the rows written in [code] (or in no currency at all)."""
    out = set()
    for row in _ROW.findall(text):
        said = re.search(r'"currency"\s*:\s*"(\w+)"', row)
        if said is None or said[1].upper() == code:
            out |= {abs(x) for x in _numbers(row)}
    return out


def misread_balance(reply: str, messages) -> list[str]:
    """300 riyals still owed, where the only 300 read is in dollars: the
    payment said earlier was taken off the current figure a second time."""
    read = '\n'.join(str(m.get('content') or '') for m in messages or []
                     if isinstance(m, dict) and m.get('role') in ('tool', 'system'))
    his = {abs(x) for m in messages or [] if isinstance(m, dict) and m.get('role') == 'user' for x in _numbers(m.get('content'))}
    text, out, rows, fine = str(reply or '').translate(_EASTERN), [], {}, set()
    if '"currency"' not in read or _ESTIMATE.search(text):
        return []
    found = [(m[1], float(m[1].replace(',', '').replace('٬', '')), next((c for r, c in _WHICH if r.search(text[m.end(1):])), None))
             for m in _MONEY_SAID.finditer(text)]
    if len(found) > 6:
        return []
    for word, v, code in found:
        if not code or v <= 9:
            continue
        rows.setdefault(code, _of_currency(read, code))
        if any(abs(v - x) <= max(.011, x * 1e-6) for x in rows[code] | his):
            fine.add(v)
        else:
            out.append((word, v, code))
    # Sums and differences of right figures of the same answer are his totals.
    sums = {a + b for a in fine for b in fine} | {abs(a - b) for a in fine for b in fine} | {sum(fine)}
    return [w for w, v, _ in out if not any(abs(v - s) < .011 for s in sums)]


def unread_figures(query: str, reply: str, messages, data_in_system: bool = False) -> list[str]:
    """Amounts of a short factual answer that are nowhere in what was read
    from the phone, nor their plain sum (26-12: «12,480» for an account of
    12,800, from memory; and a spent 50 taken off the balance twice).
    Long analyses and plans compute many figures of their own: not judged."""
    text = str(reply or '').translate(_EASTERN)
    said = {m: float(m.replace(',', '').replace('٬', '')) for m in _MONEY_SAID.findall(text)}
    if not said or len(said) > 6 or _ESTIMATE.search(text) or _PLAN.search(str(query or '')):
        return []
    read, his = set(), set()
    for m in messages or []:
        if not isinstance(m, dict):
            continue
        found = {abs(x) for x in _numbers(str(m.get('content') or ''))}
        if m.get('role') == 'tool' or (data_in_system and m.get('role') == 'system'):
            read |= found
        elif m.get('role') == 'user':
            his |= found
    his |= {abs(x) for x in _numbers(query)}
    turn = []
    for m in reversed([m for m in messages or [] if isinstance(m, dict)]):
        if m.get('role') == 'user':
            break
        turn.append(m)
    if not data_in_system and not any(m.get('role') == 'tool' for m in turn):
        # Nothing was read for this question: every figure is from memory.
        # «كم صار للنخبة؟»: what he typed for one line is no balance either.
        his = set() if _STATE.search(str(query or '')) else his
        return [m for m, v in said.items() if not any(abs(v - h) < .011 for h in his)]
    near = lambda a, pool: any(abs(a - b) <= max(.011, b * 1e-6) for b in pool)  # noqa: E731
    wrong = [m for m, v in said.items() if v > 9 and not near(v, read) and not near(v, his)]
    if not wrong:
        return []
    # A total of what the answer itself lists is a total, not an invention.
    listed = [v for m, v in said.items() if m not in wrong]
    sums = {sum(listed)} | {a + b for a in listed for b in listed if a != b} | {abs(a - b) for a in listed for b in listed}
    return [m for m in wrong if not near(said[m], sums)]


_BUTTON_ONLY = re.compile(r'اضغط|افتح|الزر|press|tap|open', re.I)
BUTTON_NOTE = ('سأل عن رقم وأجبته بزر شاشة. أجب بالرقم نفسه من البيانات أولاً (اقرأها بالأداة إن لم تكن أمامك)، والزر إضافة فقط. '
               'He asked for a figure and got a button. Answer with the figure itself from the data; a button is only an extra.')


def only_a_button(query: str, reply: str) -> bool:
    """«كم مجموع اللي عندي؟» answered with «اضغط زر البنوك», and «وش اللي
    خلص؟» with «اضغط الزر لفتح المخزون»."""
    asked = re.search(r'(?:^|\s)(?:كم|بكم|how much|how many|what(?:\'s| is) my|which)\b|'
                      r'(?:خلص|تخلص|ناقص|ينتهي|بينتهي|تنتهي|عليه|علي|أكثر|اكثر|أفضل|افضل)', str(query or ''), re.I) \
        and not re.search(r'كيف|وين|طريق|زر|شاش|how do|where', str(query or ''), re.I)
    return bool(asked and len(str(reply or '')) < 160 and _BUTTON_ONLY.search(str(reply or ''))
                and not _numbers(reply) and not re.search(r'[؟?]|لا يوجد|ما في|ما عندك|صفر', str(reply or '')))


def _records(messages) -> dict:
    """Every record read from the phone this turn, by its id."""
    out = {}

    def walk(v):
        if isinstance(v, dict):
            if v.get('id') and (v.get('person_name') or v.get('name') or v.get('full_name')):
                out[str(v['id'])] = v
            for x in v.values():
                walk(x)
        elif isinstance(v, list):
            for x in v:
                walk(x)

    for m in messages or []:
        if not isinstance(m, dict) or m.get('role') not in ('tool', 'system'):
            continue
        text = str(m.get('content') or '')
        try:
            walk(json.loads(text))
        except ValueError:
            for row in _ROW.findall(text):
                try:
                    walk(json.loads(row))
                except ValueError:
                    pass
    return out


def _forms(word: str) -> set:
    """«اللابتوب», «للابتوب» and «لابتوب» are one name."""
    return {word, *(m for m in (re.sub(f'^(?:{p})(?=\\w{{3}})', '', word) for p in ('وال', 'بال', 'لل', 'ال', '[لبو]')))}


def _words(text) -> set:
    t = re.sub('[\u064b-\u065f\u0640]', '', str(text or '').lower())
    t = re.sub('[أإآ]', 'ا', t).replace('ة', 'ه').replace('ى', 'ي')
    return set(re.findall(r'\w{3,}', t))


def _named(name, text, whole: bool = True) -> bool:
    """The record's name (all of its words, or any) is in the text."""
    words, said = _words(name), {f for w in _words(text) for f in _forms(w)}
    return bool(words) and (all if whole else any)(_forms(w) & said for w in words)


_LEFT = re.compile(r'باقي|بقي|متبق|عليه|علي\b|\bleft\b|remain|owe', re.I)
_NOW = re.compile(r'(?:^|\s)و?(?:كم|بكم)\b|رصيد|how much|balance', re.I)


_STATE = re.compile(r'صار|رصيد|باقي|بقي|الآن|الان|الحين|دحين|\bnow\b|balance|\bleft\b', re.I)
_CURRENT = re.compile(r'(?:صار|الآن|الان|الحين|دحين|حالي|المتبقي|الباقي|باقي|بقي|\bnow\b|\bleft\b|remaining|became)[^\d\n]{0,30}$', re.I)
_KINDS = ((r'دينار|\bdinars?\b', r'KWD|BHD|IQD|JOD|TND|LYD|DZD|RSD|MKD|دينار|dinar'), (r'درهم|\bdirhams?\b', r'AED|MAD|درهم|dirham'),
          (r'لير[ةه]|\bliras?\b', r'TRY|SYP|LBP|لير|lira'), (r'جنيه|\bpounds?\b', r'EGP|SDG|GBP|SYP|LBP|SSP|جنيه|pound'),
          (r'يورو|\beuros?\b', r'EUR|يورو|euro'), (r'روبي[ةه]|\brupees?\b', r'INR|PKR|روبي|rupee'))


def alien_currency(query: str, reply: str, messages) -> list[str]:
    """An amount in a currency neither he nor his data named: «دين» (on
    credit) was read as dinars (live 26-12). Business only: its currencies
    reach her in what is read, never in the prompt alone."""
    text = str(reply or '').translate(_EASTERN)
    if _ESTIMATE.search(text) or re.search(r'سعر صرف|exchange rate', f'{query} {text}', re.I):
        return []
    known = str(query or '') + ' '.join(str(m.get('content') or '') for m in messages or []
                                        if isinstance(m, dict) and m.get('role') in ('user', 'tool'))
    out = []
    for word, codes in _KINDS:
        if not re.search(codes, known, re.I):
            out += re.findall(rf'(\d[\d,٬]*(?:\.\d+)?)\**\s*(?:{word})', text, re.I)
    return out


def stale_record(query: str, reply: str, messages) -> list[str]:
    """«كم باقي عليه؟» about one record of his must state that record's own
    current figure (live 26-12: 10,500 for a goal that stands at 10,000)."""
    if not _NOW.search(str(query or '')) or len(str(query)) > 60:
        return []
    said = {m: float(m.replace(',', '').replace('٬', '')) for m in _MONEY_SAID.findall(str(reply or '').translate(_EASTERN))}
    rows = [r for r in _records(messages).values() if any(k in r for k in ('balance', 'remaining', 'current_amount'))]
    about = next((a for text in (query, reply)
                  if (a := [r for r in rows if _named(r.get('person_name') or r.get('name'), text)])), [])
    if not said or not about or len(said) > 6 or len({str(r.get('person_name') or r.get('name')) for r in about}) != 1:
        return []
    left, now = bool(_LEFT.search(str(query))), set()
    for r in about:
        try:
            if 'current_amount' in r:
                now.add(float(r['target_amount']) - float(r['current_amount']) if left else float(r['current_amount']))
            else:
                now.add(float(r['remaining'] if 'remaining' in r else r['balance']))
        except (KeyError, TypeError, ValueError):
            return []
    if not left and any('remaining' in r for r in about):
        return []       # «كم سدد؟», «كم أصل الدين؟»
    if any(abs(v - n) <= .011 for v in said.values() for n in now):
        # The right figure is there, but is another one called the current
        # one? «الحالي 600، بعد الغداء صار المتبقي 550» (live 26-12).
        text = str(reply or '').translate(_EASTERN)
        fine = now | {float(r[k]) for r in about for k in ('amount', 'target_amount', 'current_amount') if k in r}
        fine |= {float(r['target_amount']) - float(r['current_amount']) for r in about if 'current_amount' in r and 'target_amount' in r}
        read = {abs(x) for m in messages or [] if isinstance(m, dict) and m.get('role') in ('tool', 'system') for x in _numbers(m.get('content'))}
        return [m[1] for m in _MONEY_SAID.finditer(text) if _CURRENT.search(text[:m.start()])
                and not any(abs(said[m[1]] - x) <= .011 for x in fine | read)]
    whole = {float(r[k]) for r in about for k in ('amount', 'target_amount') if k in r}
    return [m for m, v in said.items() if v not in whole] or list(said)


def only_current(query: str, reply: str, messages) -> str:
    """«كم صار الكاش؟» after «صرفت 50»: 600 already has it taken off. «بعد
    المصروف يصير 550» is cut from there on, whatever the model insists."""
    text = str(reply or '')
    if not _NOW.search(str(query or '')) or len(str(query)) > 60 or _PLAN.search(str(query)):
        return text
    rows = [r for r in _records(messages).values() if 'balance' in r]
    about = [r for r in rows if _named(r.get('name'), query)]
    if len(about) != 1:
        return text
    try:
        now = float(about[0]['balance'])
    except (TypeError, ValueError):
        return text
    his = {abs(x) for m in messages or [] if isinstance(m, dict) and m.get('role') == 'user' for x in _numbers(m.get('content'))} - {0}
    fine = {float(r['balance']) for r in rows if str(r.get('balance')).replace('.', '', 1).replace('-', '', 1).isdigit()} | his
    twice = {now - h for h in his} - fine       # taken off a second time
    kept, cut = [], False
    for line in text.split('\n'):
        parts = []
        for part in re.split(r'(?<=[.؟!])\s+(?=\D)', line):
            if any(abs(v - t) < .011 for v in _numbers(part.translate(_EASTERN)) for t in twice):
                cut = True
                break
            parts.append(part)
        if parts:
            kept.append(' '.join(parts))
        if cut:
            break
    if not cut:
        return text
    left = '\n'.join(kept).strip()
    if any(abs(v - now) < .011 for v in _numbers(left.translate(_EASTERN))):
        return left
    amount = f'{now:,.2f}'.rstrip('0').rstrip('.')
    return f'«{about[0].get("name")}»: ' + f'{amount} {about[0].get("currency") or ""}'.strip()


def standing(messages) -> str:
    """His balances and debts as they are now, said right before his question:
    what stands far up in the prompt lost to «I paid 200» of the last line."""
    out = []
    for r in _records(messages).values():
        name, cur = r.get('person_name') or r.get('name'), r.get('currency') or ''
        if 'current_amount' in r and 'target_amount' in r:
            out.append(f'هدف «{name}»: المجموع فيه {r["current_amount"]} من {r["target_amount"]} {cur}')
        elif 'remaining' in r:
            out.append(f'«{name}»: المتبقي {r["remaining"]} من {r.get("amount")} {cur}')
        elif 'balance' in r:
            out.append(f'حساب «{name}»: {r["balance"]} {cur}')
    return ALREADY_IN + ('\n' + '\n'.join(out[:30]) if out else '')


# A tool call written out as text instead of being made (live 26-12).
_CALL_TEXT = re.compile(r'<\W*DSML\b|<\W*(?:DSML\W*)?/?(?:antml:)?(?:invoke|parameter|function_calls?|tool_calls?)\b', re.I)
CALL_NOTE = ('كتبت نداء الأداة نصًا فلم يُنفذ، والمستخدم لا يجب أن يراه. استدع الأداة نفسها نداءً حقيقيًا الآن إن كانت العملية مطلوبة في آخر رسالة، '
             'وإلا فأجب عن سؤاله بكلام عادي. You wrote a tool call as text: call the tool, or answer his question in plain words.')


LAST_NOTE = ('انتهت القراءة لهذا السؤال. لا تستدعي أي أداة ولا تكتبي نداءً؛ أجيبي الآن بكلام عادي مما قرأته أعلاه، واذكري ما لم تقرئيه إن كان مهمًا. '
             'Reading is over for this question: answer now in plain words from what was read above.')


def call_as_text(reply: str) -> bool:
    return bool(_CALL_TEXT.search(str(reply or '')))


def without_calls(reply: str, language: str = 'ar') -> str:
    if not call_as_text(reply):
        return reply
    left = str(reply)[:_CALL_TEXT.search(str(reply)).start()].strip()
    return left or ('Please say that again in other words.' if language == 'en' else 'أعد طلبك بكلمات أخرى لأكمله لك.')


_UUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', re.I)


def invented_id(ids, messages) -> str:
    """An id with a letter changed belongs to nobody, or to somebody else
    (live 26-12): every id must stand as read in this conversation."""
    seen = '\n'.join(str(m.get('content') or '') for m in messages or [] if isinstance(m, dict) and m.get('role') in ('tool', 'system'))
    bad = [str(x) for x in ids if _UUID.match(str(x or '')) and str(x) not in seen]
    return (f'المعرف {bad[0]} غير موجود في أي قراءة. اقرأ القائمة الآن وانسخ id السجل منها كما هو ثم أعد النداء. لا تسأل المستخدم عن المعرف.') if bad else ''


ALREADY_IN = ('تنبيه: العمليات المذكورة في المحادثة أعلاه نُفّذت، وبيانات الهاتف في أول الرسائل قُرئت بعدها. الرصيد والمتبقي فيها هما الجواب كما هما، بلا طرح ولا جمع. '
              'The operations above were executed BEFORE the data was read: its balance and remaining are the answer as they stand.')


DELETE_NOTE = ('طلب الحذف صريح: جهزي الحذف الآن بالأداة ولا تسألي هل تحذفين؛ التطبيق نفسه يسأله قبل التنفيذ. '
               'He asked to delete it: prepare it now, the app itself asks him to confirm.')


def asks_before_deleting(query: str, reply: str) -> bool:
    return bool(re.search(r'^\W*(?:احذف|أحذف|امسح|delete|remove)', str(query or ''), re.I)
                and re.search(r'(?:حذف|تحذف|أمسح|delete|remove)[^؟?\n]{0,60}[؟?]', str(reply or ''), re.I))


def only_asks(query: str) -> str:
    """«كم صار في الهدف؟» after an executed deposit prepared the deposit a
    second time (live 26-12): a question of quantity never moves money."""
    if re.search(r'^\W*(?:و\s*|طيب\s+|والحين\s+)?(?:كم|بكم|how much|how many|what(?:\'s| is) (?:my|the))\b', str(query or ''), re.I) \
            and not re.search(r'سجل|ضيف|أضف|اضف|احذف|حول|ادفع|سدد لي|جهز|سوي|record|add|delete|transfer|pay\b', str(query or ''), re.I):
        return ('هذا سؤال وليس أمرًا: لا تجهز أي عملية. العمليات السابقة نُفّذت. أجب بالرقم من البيانات الحالية. '
                'This is a question, not an order: prepare nothing, answer with the current figure.')
    return ''


def known_currency(query: str, reply: str, messages) -> str:
    """«صرفت 25 قهوة كاش»: the cash account has one currency, so it is not asked."""
    if not re.search(r'أي عملة|بأي عمل[ةه]|اي عمل[ةه]|(?:which|what) currency', str(reply or ''), re.I):
        return ''
    rows = [r for r in _records(messages).values() if 'balance' in r and r.get('currency') and _named(r.get('name') or r.get('bank_name'), query, whole=False)]
    if len({r['currency'] for r in rows}) != 1:
        return ''
    return f'الحساب «{rows[0].get("name")}» عملته {rows[0]["currency"]}، فلا تسأل عن العملة: جهز العملية الآن بهذه العملة من هذا الحساب.'


def name_business(query: str, reply: str, language: str) -> str:
    if re.search(r'مبيعات|محلي|المحل|المخزون|للمخزون|مخزون|منتج|موردين|زبائن|فاتورة|\bshop\b|inventory|stock|\bsales\b', str(query or ''), re.I) \
            and re.search(r'القسم الشخصي|Personal', str(reply or '')) and not re.search(r'الأعمال|الاعمال|Business', str(reply or '')):
        return reply.rstrip() + ('\n\nYou will find it in the Business section; switch to it at the top of the screen.' if language == 'en'
                                 else '\n\nتجده في قسم الأعمال؛ انتقل إليه من أعلى الشاشة.')
    return reply


def name_personal(query: str, reply: str, language: str) -> str:
    """«كم وفرت في هدف السيارة؟» asked in Business: where the answer lives."""
    if re.search(r'بيتي|للبيت|هدف|أهداف|ادخار|وفرت|ميزانيتي|saved?\b|savings?\b|my home|goal', str(query or ''), re.I) \
            and re.search(r'غير متاح|ما أقدر|لا أقدر|ما اقدر|لا أستطيع|يخص|can.?t|cannot|aren.t|isn.t|not (?:part|available)', str(reply or ''), re.I) \
            and not re.search(r'الشخصي|Personal', str(reply or '')):
        return reply.rstrip() + ('\n\nYou will find it in the Personal section; switch to it at the top of the screen.' if language == 'en'
                                 else '\n\nتجده في القسم الشخصي؛ انتقل إليه من أعلى الشاشة.')
    return reply


def read_this_turn(messages) -> bool:
    for m in reversed([m for m in messages or [] if isinstance(m, dict)]):
        if m.get('role') == 'user':
            return False
        if m.get('role') == 'tool':
            return True
    return False


def wrong_payment(tool: str, args: dict, query: str, messages) -> str:
    """«سدد الباقي» is exactly what the record says is left, and no payment is
    above it (live 26-12: 300 prepared for a debt of 500)."""
    row = _records(messages).get(str((args or {}).get('debt_id') or ''))
    if tool != 'pay_debt' or row is None:
        return ''
    try:
        left, paid = float(row['remaining']), float(args.get('amount') or 0)
    except (KeyError, TypeError, ValueError):
        return ''
    rest = re.search(r'الباقي|المتبقي|كامل|كله|كلها|بالكامل|the rest|in full|remaining|all of it', str(query or ''), re.I) \
        and not _numbers(query)
    if (rest and abs(paid - left) > .011) or paid > left + .011:
        return f'المتبقي في هذا الدين الآن {left:g} بالضبط' + ('؛ أعد النداء بهذا المبلغ.' if rest else
            f' والمبلغ {paid:g} أكبر منه: لا تجهز العملية، واذكر له المتبقي واسأله عن المبلغ.')
    return ''


def wrong_target(target, query: str, said: str, messages) -> str:
    """A payment for «محل الأثاث» prepared on Khalid's debt (live 26-12): the
    record he named is another one of the same list. Returns what to redo."""
    rows = _records(messages)
    row = rows.get(str(target or ''))
    if row is None:
        return ''
    name = lambda r: str(r.get('person_name') or r.get('name') or r.get('full_name') or '')  # noqa: E731
    for text in (query, said):
        if _named(name(row), text, whole=False):
            return ''
        named = [r for r in rows.values() if r is not row and set(r) == set(row) and _named(name(r), text)]
        if named:
            return (f'المعرف {target} يخص «{name(row)}» وليس المطلوب. أعد النداء بالمعرف الصحيح: '
                    + '، '.join(f'«{name(r)}» = {r["id"]}' for r in named[:3]))
    return ''


def fresh_question(messages, query: str, draft: str, wrong) -> list:
    """The same question without the chat before it: with «خالد سدد 200» in
    sight the model takes the 200 off again, even when told not to."""
    for w in wrong:
        draft = str(draft).replace(w, '؟')
    keep = [m for m in messages if isinstance(m, dict) and m.get('role') == 'system']
    return keep + [
        {'role': 'system', 'content': figures_note(wrong, messages) +
         f'\nموضوع السؤال (ليس فيه رقم صحيح بعد): «{draft[:300]}»'},
        {'role': 'user', 'content': str(query)}]


def figures_note(wrong, messages=None) -> str:
    read = [r for m in messages or [] if isinstance(m, dict) and m.get('role') in ('tool', 'system')
            for r in _ROW.findall(str(m.get('content') or '')) if '"currency"' in r and re.search(r'"(?:balance|remaining|current_amount)"', r)]
    now = ('\nالقيم الحالية المقروءة الآن (نهائية، بعد كل العمليات): ' + ' '.join(dict.fromkeys(read[-20:]))) if read else ''
    return (f'هذه الأرقام ليست في البيانات المقروءة: {"، ".join(wrong)}. اقرأ البيانات الآن بالأداة وأجب بالأرقام كما هي فيها: '
            'الرصيد المقروء هو الرصيد الحالي ويشمل كل عملية سابقة، فلا تطرح منه ولا تضف إليه. '
            'إن كان الرقم حساباً طلبه المستخدم فاذكر طرفي الحساب معه. لا تعتذر ولا تذكر هذه الملاحظة. '
            f'These figures are not in the data read: {", ".join(wrong)}. Read again and answer with the figures as they are.' + now)


_PLAN = re.compile(r'قس[ّ]?م|تقسيم|ميزاني|مشروع|أفتح|افتح|أبدأ|ابدا|أوسع|اوسع|وزع|وزّع|budget|split|project', re.I)
_TOTAL_ROW = re.compile(r'الإجمالي|الاجمالي|المجموع|مجموع|إجمالي|total', re.I)
_NUMBER = re.compile(r'\d[\d,٬]*(?:\.\d+)?')
_EASTERN = str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789')


def _numbers(text: str):
    out = []
    for m in _NUMBER.findall(str(text or '').translate(_EASTERN)):
        try:
            out.append(float(m.replace(',', '').replace('٬', '')))
        except ValueError:
            pass
    return out


def split_error(query: str, reply: str):
    """A split of the user's amount whose rows do not add up to it:
    (rows' sum, the amount) — else None."""
    if not query or not _PLAN.search(str(query)):
        return None
    targets = [n for n in _numbers(query) if n >= 50]
    rows = []
    for line in str(reply or '').split('\n'):
        raw = line.strip()
        if not (raw.startswith('|') and raw.endswith('|')):
            continue
        cells = [c.strip() for c in raw.strip('|').split('|')]
        if len(cells) < 2 or _TOTAL_ROW.search(cells[0]):
            continue
        found = _numbers(cells[1].replace('**', ''))
        if found:
            rows.append(found[0])
    if not targets or len(rows) < 3:
        return None
    total = round(sum(rows), 2)
    if any(abs(total - t) < 0.51 for t in targets):
        return None
    # Only a table meant as the split of that amount (same order of size).
    near = [t for t in targets if 0.5 * t <= total <= 1.5 * t]
    return (total, near[0]) if near else None


_OTHER_SECTION = {
    # Business never brings up the budget or the Personal section (owner 24-12).
    'business': re.compile(r'القسم الشخصي|قسم الشخصي|(?:أنشئ|انشئ|إنشاء|انشاء|احفظ|حفظ|شاشة|قسم|تنشئ|نحفظ)\S*\s+(?:لك\s+|ها\s+|ك\s+)?(?:ال)?ميزاني'
                           r'|كميزاني|Personal section|create (?:a|the) budget', re.I),
    'personal': re.compile(r'قسم الأعمال|قسم الاعمال|Business section', re.I),
}
_BUDGET_WORD = re.compile(r'ميزاني|budget', re.I)
_BUDGET_OFFER = re.compile(r'(?:أنشئ|انشئ|إنشاء|انشاء|أسوي|اسوي|أجهز|اجهز|نسوي|تنشئ)\S*\s+(?:لك\s+)?(?:ال)?ميزاني|كميزاني|create (?:a|the) budget', re.I)
SECTION_NOTE = {
    'business': ('ردك ذكر الميزانية كميزة أو القسم الشخصي، وهذا ممنوع في قسم الأعمال. أعد الرد نفسه بدون أي ذكر لهما، '
                 'واكتفِ بما طلبه المستخدم. Your reply named the budget feature or the Personal section; resend it without either.'),
    'personal': ('ردك ذكر قسم الأعمال أو عرض ميزانية لم يطلبها المستخدم. أعد الرد نفسه مكتفياً بما طلبه فقط. '
                 'Your reply named the Business section or offered a budget he did not ask for; resend it with only what he asked.'),
}


def other_section(section, query: str, reply: str) -> bool:
    """She brought up what belongs to the other section, or (Personal) a
    budget nobody asked for."""
    text = str(reply or '')
    rule = _OTHER_SECTION.get(section)
    if not rule:
        return False
    if section == 'business':
        # He named his personal money himself: saying it is not here is the answer.
        return bool(rule.search(text)) and not re.search(r'شخصي|personal', str(query or ''), re.I)
    if rule.search(text) and not re.search(r'أعمال|اعمال|business', str(query or ''), re.I):
        return True
    # His existing budgets are his data and may be read out; OFFERING one he never named is not.
    return bool(_BUDGET_OFFER.search(text)) and not _BUDGET_WORD.search(str(query or ''))


def _row(line):
    raw = str(line).strip()
    if not (raw.startswith('|') and raw.endswith('|') and len(raw) > 2):
        return None
    return [c.strip() for c in raw.strip('|').split('|')]


def draw(query: str, reply: str) -> str:
    """The split of his amount is always DRAWN (owner 24-12), whatever the
    model chose: a split table becomes a donut, and a table that only repeats
    a drawing's figures is dropped."""
    lines = str(reply or '').split('\n')
    drawn, inside = [], False
    for line in lines:                      # figures already in a drawing
        if line.strip().startswith(':::'):
            inside = bool(line.strip().strip(':').strip())
            if inside:
                drawn.append([])
            continue
        cells = _row(line) if inside else None
        if cells and len(cells) > 1 and _numbers(cells[1]):
            drawn[-1].append(_numbers(cells[1])[0])
    out, i, inside = [], 0, False
    plan = bool(query and _PLAN.search(str(query)))
    while i < len(lines):
        raw = lines[i].strip()
        if raw.startswith(':::'):
            inside = bool(raw.strip(':').strip())
            out.append(lines[i]); i += 1
            continue
        if inside or _row(lines[i]) is None:
            out.append(lines[i]); i += 1
            continue
        table = []
        while i < len(lines) and _row(lines[i]) is not None:
            table.append(lines[i]); i += 1
        rows = [_row(x) for x in table]
        rows = [r for r in rows if not all(re.fullmatch(r':?-{2,}:?', c or '--') for c in r)]
        body = [r for r in rows if len(r) == 2 and _numbers(r[1].replace('**', '')) and not _TOTAL_ROW.search(r[0])]
        others = [r for r in rows if r not in body and not _TOTAL_ROW.search(r[0])]
        figures = [_numbers(r[1].replace('**', ''))[0] for r in body]
        simple = len(body) >= 3 and len(others) <= 1 and all(f >= 0 for f in figures)
        if simple and any(sorted(d) == sorted(figures) for d in drawn):
            while out and not out[-1].strip():
                out.pop()
            if out and out[-1].lstrip().startswith('#') and i < len(lines):
                nxt = next((x.strip() for x in lines[i:] if x.strip()), '')
                if nxt.startswith(':::'):
                    out.pop()               # its title goes with the table
            continue
        if simple and plan:
            title = ''
            while out and not out[-1].strip():
                out.pop()
            if out and out[-1].lstrip().startswith('#'):
                title = out.pop().lstrip('#').replace('**', '').strip()
            out.append(':::donut ' + (title or ('توزيع المبلغ' if re.search(r'[\u0600-\u06FF]', reply) else 'Amount split')))
            out.extend('| ' + r[0].replace('**', '') + ' | ' + r[1].replace('**', '') + ' |' for r in body)
            out.append(':::')
            continue
        out.extend(table)
    return re.sub(r'\n{3,}', '\n\n', '\n'.join(out)).strip()


ALL_BRANCHES_NOTE = ('أنت في وضع «جميع الفروع»: قراءة ونصيحة فقط. لا تسأل عن أي حقل ولا تجهّز عملية. أعد الرد في سطر واحد: '
                     'التنفيذ يكون من داخل الفرع، فليختر الفرع ثم يطلبها. '
                     'All branches is read and advice only: ask for no field; say in one line to pick the branch first.')


def collects_in_all_branches(reply: str) -> bool:
    text = str(reply or '').strip()
    return len(text) < 400 and bool(re.search(r'[؟?]', text)) and not re.search(r'اختر\s+(?:ال)?فرع|ادخل\s+(?:ال)?فرع|من داخل (?:ال)?فرع|pick the branch|select a branch', text)


_DEBT_SAID = re.compile(r'(دين\s+عل[يى]ّ?(?!ك)|عل[يى]ّ?\s+دين|استلفت|اقترضت|مديون\s+ل|I owe|borrowed)|(دين\s+لي\b|لي\s+عند|سل[ّ]?فت|أقرضت|اقرضت|owes me|I lent)', re.I)
_DEBT_ASKED = re.compile(r'نوع الدين|اتجاه الدين|دين عليك .{0,25}(?:ولا|أو|أم|او|ام) .{0,10}لك|دين لك .{0,25}(?:ولا|أو|أم|او|ام) .{0,10}عليك|owed to you or', re.I)


_WORD = re.compile(r'[^\W\d_]{2,}', re.U)
_STOP = {'ما', 'هو', 'هي', 'في', 'من', 'على', 'عن', 'هل', 'أو', 'او', 'ثم', 'the', 'is', 'what', 'of', 'for', 'to', 'and', 'or'}


def _ask(text: str):
    """The words of a short question, or None when the text is not one."""
    t = str(text or '').strip()
    if not t or len(t) > 220 or not re.search(r'[؟?]', t):
        return None
    return {w for w in _WORD.findall(t.lower()) if w not in _STOP}


def asked_again(messages, reply: str) -> bool:
    """She is about to send a question she already asked and he already
    answered (owner 24-12: «ما هي العملة؟» came back after «قديم»)."""
    now = _ask(reply)
    if not now or len(now) < 2:
        return False
    turns = [m for m in (messages or []) if isinstance(m, dict) and m.get('role') in ('user', 'assistant')
             and isinstance(m.get('content'), str) and m.get('content').strip()]
    for i, m in enumerate(turns[-12:-1]):
        if m['role'] != 'assistant':
            continue
        before = _ask(m['content'])
        if not before:
            continue
        rest = turns[-12:][i + 1:]
        if not any(x['role'] == 'user' for x in rest):
            continue
        same = len(now & before) / max(1, min(len(now), len(before)))
        if same >= 0.75:
            return True
    return False


REPEAT_NOTE = ('هذا السؤال سألتَه من قبل وأجاب عنه المستخدم. أعد قراءة كل رسائله: املأ كل حقل من معناه أينما ورد '
               '(«قديم» = YER_OLD، «جديد» = YER_NEW، «سعودي» = SAR، «ألف» ×1000، «ما فيه/بدون» = صفر، «توفير/جاري» نوع الحساب). '
               'إن اكتمل النموذج فجهّز العملية الآن بأداتها. وإن بقي حقل واحد فعلاً فقل في سطر ما فهمته واسأل عنه وحده بصيغة مختلفة. '
               'You already asked this and he answered. Re-read all his messages, fill every field by meaning, prepare '
               'the operation if the form is complete; otherwise say what you understood and ask only the one missing field, in other words.')


def review(query: str, reply: str, section=None, history: str = '', messages=None):
    """What must be corrected in this reply before the user sees it, as a
    note for the model — or None. `history` is what the user said earlier in
    this conversation (a budget he named there is still his request)."""
    if off_form(reply):
        return OFF_FORM_NOTE
    if only_a_button(query, reply):
        return BUTTON_NOTE
    if asked_again(messages, reply):
        return REPEAT_NOTE
    if section and other_section(section, f'{history} {query}', reply):
        return SECTION_NOTE[section]
    said = _DEBT_SAID.search(f'{history} {query}')
    if said and _DEBT_ASKED.search(str(reply or '')) and len(str(reply or '')) < 200:
        way = 'payable (دين عليه)' if said.group(1) else 'receivable (دين له)'
        return (f'اتجاه الدين مذكور في كلامه: {way}. لا تسأل عنه؛ أكمل بالحقل الناقص التالي أو جهّز العملية الآن. '
                f'The debt direction is in his words: {way}. Do not ask it; go on.')
    wrong = split_error(query, reply)
    if wrong:
        return (f'مجموع بنود جدول التقسيم {wrong[0]:g} ولا يساوي المبلغ {wrong[1]:g}. أعد الرد نفسه بجدول مجموع صفوفه '
                f'{wrong[1]:g} بالضبط (عدّل البنود أو الاحتياطي)، ولا تترك متبقياً خارج الجدول. '
                f'The split rows add up to {wrong[0]:g}, not {wrong[1]:g}. Send the same reply with rows adding up exactly.')
    return None
