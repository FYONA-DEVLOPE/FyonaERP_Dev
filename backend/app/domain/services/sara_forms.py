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
        'ask': [('name', 'اسم العميل', 'Customer name'), ('phone', 'رقم الجوال (اختياري — يكفي «بدون»)', 'Phone (optional)')],
        'hidden': ['email', 'tax_number', 'cr_number', 'address', 'contact_person', 'notes', 'credit_limit'],
    },
    'POST /suppliers': {
        'title': ('مورد جديد', 'New supplier'),
        'ask': [('name', 'اسم المورد', 'Supplier name'), ('phone', 'رقم الجوال (اختياري — يكفي «بدون»)', 'Phone (optional)')],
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
            "- Several operations in one message: prepare them ALL in this same reply, one tool call each. Skip the ones the rules refuse and say why in one line.\n"
            "- A greeting or a short call («hello», «are you there») gets a short warm greeting and an offer to help. Never answer it with an earlier question, and never return to an unfinished request from before unless he does.\n")
    return (
        "- لا تُستخدم إلا العملات المفعّلة في هذا القسم (اقرأها أولاً). إن طلب عملة غير مفعّلة فلا تجهّز العملية ولا تفعّل العملة من نفسك: قل في سطر واحد إن العملة غير مفعّلة ويقدر يفعّلها من «تخصيص العملات»، أو تفعّلها أنت إن طلب. وفقط إذا طلب التفعيل صراحة استخدم " + enable + ".\n"
        "- كل بنك يقبل العملة مرتين فقط: حساب جاري وحساب توفير. اقرأ الحسابات قبل إنشاء حساب؛ إن كان موجوداً فقل ذلك في سطر واحد واعرض ما بقي متاحاً. إن لم يذكر النوع فهو جاري.\n"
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


_DONE = re.compile(r'(?:^|[\s،.])(?:تم|تمت|تمّ)\s+(?:إنشاء|انشاء|تسجيل|إضافة|اضافة|إيداع|ايداع|سحب|تحويل|حذف|تعديل|تحديث|سداد|فتح)|'
                   r'جهز[تّ]\s+لك|جاهز[ةه]?\s+للتأكيد|أك[ّ]?د\s+البطاق[ةه]|البطاق[ةه]\s+(?:اللي|التي)\s+(?:تظهر|ستظهر)|'
                   r'\b(?:I(?:\'ve| have)? (?:created|added|recorded|deposited|deleted|updated|prepared)|has been (?:created|added|recorded))', re.I)


def claims_done(text: str) -> bool:
    """«تم إنشاء…» said in words."""
    return bool(_DONE.search(str(text or '')))


CLAIM_NOTE = (
    'قلتَ إن العملية تمت ولم تستدعِ أي أداة، فلم يُنفذ شيء. إذا اكتملت بيانات النموذج فاستدعِ أداة العملية الآن '
    '(ستظهر بطاقة التأكيد)، وإلا فاسأل عن الحقل الناقص فقط. لا تقل «تم» دون أداة، ولا تكرر عملية سبق أن أكدها الجهاز. '
    'You said it was done without calling any tool, so nothing happened. Call the operation\'s tool now if the form '
    'is complete, otherwise ask only for the missing field.')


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
    if len(draft) >= 200 and len(reply) < len(draft) / 2 and draft not in reply:
        return draft + '\n\n' + reply.strip()
    return reply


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
