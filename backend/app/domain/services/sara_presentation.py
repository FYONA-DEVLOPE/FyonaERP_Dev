"""Presentation policy only: never translate monetary payloads or identifiers."""
import contextvars
import json
import re
from pathlib import Path
from babel.core import get_global
from fastapi import Request
from app.domain.services import sara_shots
from babel.numbers import get_currency_name


# The names every screen of the app writes (tools/generate_currency_names.py).
_NAMES = json.loads((Path(__file__).parent / 'currency_names.json').read_text(encoding='utf-8'))


def currency_catalog():
    codes = {item[0] for rows in get_global('territory_currencies').values()
             for item in rows if item[2] is None and item[3] and item[0] != 'YER'}
    return sorted((codes - {'ILS'}) | {'YER_OLD', 'YER_NEW', 'SYP_OLD', 'SYP_NEW', 'HRK', 'PSS'})


def currency_name(code, language='ar'):
    code = {'ILS': 'PSS'}.get(str(code).upper(), str(code).upper())
    if own := _NAMES['en' if language == 'en' else 'ar'].get(code):
        return own
    if code == 'PSS':
        return 'شيكل فلسطيني' if language != 'en' else 'Palestinian shekel'
    if code in ('SYP_OLD', 'SYP_NEW'):
        return ({'SYP_OLD': 'ليرة سورية قديمة', 'SYP_NEW': 'ليرة سورية جديدة'}[code]
                if language != 'en' else {'SYP_OLD': 'Old Syrian pound', 'SYP_NEW': 'New Syrian pound'}[code])
    if code in ('YER_OLD', 'YER_NEW'):
        return ({'YER_OLD': 'ريال يمني قديم', 'YER_NEW': 'ريال يمني جديد'}[code]
                if language != 'en' else {'YER_OLD': 'Old Yemeni rial', 'YER_NEW': 'New Yemeni rial'}[code])
    return get_currency_name(code, locale='en' if language == 'en' else 'ar')


# An app that draws Sara's layout (titles, bullets, tables, bold) says so
# with this header; an older app gets the same reply as plain lines.
RICH_HEADER = 'x-fyona-sara-rich'
# 0 = plain lines · 1 = titles, points, tables · 2 = drawings too.
_rich = contextvars.ContextVar('sara_rich', default=0)
DRAWINGS = ('bars', 'donut', 'line', 'steps', 'cards', 'progress')
# 3 = pictures of the phone's screens too · 4 = pictures of the computer's.
_DRAW = re.compile(r'^:{3,}\s*([A-Za-z]+)?\s*(.*)$')


async def mark_rich(request: Request):
    value = (request.headers.get(RICH_HEADER) or '').strip()
    _rich.set(int(value) if value in ('1', '2', '3', '4', '5', '6') else 0)


def rich_level() -> int:
    return _rich.get()


def shot_book():
    """(whose pictures, v1) of this app: 3/4 the phone and the computer of
    25-12b, 5/6 the ones holding every page in both languages."""
    level = _rich.get()
    return {3: 'phone', 5: 'phone', 4: 'desktop', 6: 'desktop'}.get(level), level < 5


def _shot_rows(raw_rows, section, v1=False):
    """[(picture, button, words)] — the pictures and buttons that exist, by
    the names the app writes; anything else keeps its words only."""
    out = []
    for cells in raw_rows:
        cells = (cells + ['', '', ''])[:3]
        found = sara_shots.find(cells[0], cells[1], section, v1)
        words = cells[2] or cells[1]
        out.append((*found, words) if found else (None, None, words))
    return [r for r in out if r[2]]


def shots(text, section=None):
    """Checks every `:::screen` block: a picture that does not exist is never
    sent. Without a picture the row is a plain numbered step. An app that
    shows no pictures gets the steps."""
    if ':::' not in str(text or ''):
        return text
    book, v1 = shot_book()
    lines, out, i = str(text).split('\n'), [], 0
    while i < len(lines):
        m = _DRAW.match(lines[i].strip())
        if not m or (m[1] or '').lower() != 'screen':
            out.append(lines[i])
            i += 1
            continue
        title, rows, i = (m[2] or '').replace('**', '').strip(), [], i + 1
        while i < len(lines):
            raw = lines[i].strip()
            if raw and not (raw.startswith('|') and raw.endswith('|') and len(raw) > 1):
                break
            if raw:
                cells = [c.replace('**', '').strip() for c in raw.strip('|').split('|')]
                if not all(re.fullmatch(r':?-{2,}:?', c or '--') for c in cells):
                    rows.append(cells)
            i += 1
        if i < len(lines) and re.fullmatch(r':{3,}', lines[i].strip()):
            i += 1
        rows = _shot_rows(rows, {'desktop': 'desktop', 'phone': section}.get(book, 'none'), v1)[:5]
        if not rows:
            continue
        if any(r[0] for r in rows):
            out.append(':::screen ' + title)
            out += [f"| {r[0] or '-'} | {r[1] or '-'} | {r[2]} |" for r in rows]
            out.append(':::')
        else:
            if title:
                out.append('## ' + title)
            out += [f'{n}. {r[2]}' for n, r in enumerate(rows, 1)]
    return '\n'.join(out)


def undrawn(text):
    """A drawing as its title and a table (steps as numbered lines), for an
    app that draws tables but not drawings."""
    out, kind, step, headed = [], None, 0, False
    arabic = bool(re.search(r'[\u0600-\u06FF]', str(text or '')))
    for line in str(text or '').split('\n'):
        raw = line.strip()
        m = _DRAW.match(raw)
        if m:
            kind, step, headed = (m[1] or '').lower() or None, 0, False
            title = (m[2] or '').replace('**', '').strip()
            if kind and title:
                out.append('## ' + title)
            continue
        if kind and raw.startswith('|') and raw.endswith('|') and len(raw) > 1:
            cells = [c.strip() for c in raw.strip('|').split('|')]
            if all(re.fullmatch(r':?-{2,}:?', c or '--') for c in cells):
                continue
            if kind == 'steps':
                step += 1
                rest = ' — '.join(c for c in cells[1:] if c)
                out.append(f'{step}. **{cells[0]}**' + (f': {rest}' if rest else ''))
                continue
            if not headed:
                headed = True
                head = (['البند', 'الحالي', 'الهدف'] if arabic else ['Item', 'Now', 'Target']) if kind == 'progress' \
                    else (['البند', 'القيمة'] if arabic else ['Item', 'Value'])
                head += [''] * (len(cells) - len(head))
                out.append('| ' + ' | '.join(head[:max(len(cells), 2)]) + ' |')
            out.append(raw)
            continue
        if raw:
            kind = None
        out.append(line)
    return '\n'.join(out)


def plain(text):
    """Sara's layout marks as plain lines, for an app that cannot draw them."""
    out, table = [], 0
    for line in undrawn(text).split('\n'):
        raw = line.strip()
        if raw.startswith('|') and raw.endswith('|') and len(raw) > 1:
            cells = [c.replace('**', '').strip() for c in raw.strip('|').split('|')]
            if all(re.fullmatch(r':?-{2,}:?', c or '--') for c in cells):
                continue
            table += 1
            if table == 1:
                continue  # the heading row: its words are in the title above
            cells = [c for c in cells if c]
            if cells:
                out.append('• ' + cells[0] + (': ' + ' — '.join(cells[1:]) if len(cells) > 1 else ''))
            continue
        table = 0
        raw = re.sub(r'^#{1,4}\s*', '', raw)
        raw = re.sub(r'^[-*]\s+', '• ', raw)
        out.append(raw.replace('**', ''))
    return re.sub(r'\n{3,}', '\n\n', '\n'.join(out)).strip()


# The user is always spoken to as a man (owner): her own feminine slips.
_MASCULINE = {'قولي': 'قل', 'اختاري': 'اختر', 'خليكي': 'خليك', 'أنتِ': 'أنت', 'انتي': 'أنت', 'أنتي': 'أنت', **{w + 'ي': w for w in (
    'راجع أكد تأكد افتح استخدم ابدأ ابدئ اسأل اسمع اضغط اكتب شوف روح تكلم حاول جرب أرسل ارسل اطلب انتظر ركز حدد احسب اعرض جهز تابع انسخ أضف اضف '
    'علم وضح ذكر أعد اقرأ ادخل ارجع اتصل زور صور شارك لاحظ انتبه احذر استمر تقدر قدرت تتكلم تختار تكتب تضغط تفتح تسأل تعرف تروح تحتاج تجرب تبدأ '
    'تستخدم تراجع تتأكد تشوف تحاول تتابع تركز تقول تطلب ترسل').split()}}
_FEMININE = re.compile(r'(?<!\w)([وف]?)(' + '|'.join(sorted(map(re.escape, _MASCULINE), key=len, reverse=True)) + r')(?!\w)')


def masculine(text: str) -> str:
    return _FEMININE.sub(lambda m: m[1] + _MASCULINE[m[2]], str(text or ''))


def present(text, language='ar', section=None):
    from app.domain.services.sara_forms import without_calls
    level = _rich.get()
    # «::donut» with a colon short would be shown as it is written.
    text = re.sub(r'(?m)^[ \t]*:{2,5}[ \t]*(?=(?:bars|donut|line|steps|cards|progress|screen)\b)', ':::', str(text or ''))
    text = re.sub(r'(?m)^[ \t]*:{2,5}[ \t]*$', ':::', text)
    # A table's heading row inside a drawing would be drawn as a card of its own.
    text = re.sub(r'(?m)^(:::(?:cards|bars|donut|line|progress)[^\n]*\n)[ \t]*\|\s*(?:البند|الاسم|العنصر|item|name)\s*\|[^\d\n]*\n', r'\1', text, flags=re.I)
    text = shots(without_calls(text, language), section)
    if not level:
        text = plain(text)
    elif level < 2:
        text = undrawn(text)
    if language == 'en':
        return text
    text = re.sub(r'(?<![\w-])(?:[A-Z]{3}|YER_OLD|YER_NEW)(?![\w-])',
                  lambda m: currency_name(m[0]) if m[0] in currency_catalog() else m[0], text)
    return masculine(text)


def conversation_policy(language='ar'):
    return ("Respond in English only. Address the user as male. Be concise: answer the requested question, "
        "no repeated welcome, no filler or unsolicited tutorials. One account per heading, one amount and "
        "currency per line. Never sum different currencies. Use all currencies in the provided catalog, "
        "not a memorized eight-currency list. Distinguish available currencies from enabled currencies."
        if language == 'en' else
        'أجب بالعربية فقط وخاطب المستخدم بصيغة المذكر دائمًا. استخدم أسماء العملات العربية دون رموزها الإنجليزية، '
        'ولا تعرض أسماء أدوات أو حقول تقنية أو معرّفات داخلية. أجب على المطلوب باختصار دون ترحيب متكرر أو حشو، '
        'عادة ثلاث إلى ست أسطر، إلا التحليل والنصيحة والخطة والقوائم فتأخذ حقها مرتبةً بعناوين وجدول. عنوان لكل حساب، وتحت الحساب سطر مستقل لكل مبلغ '
        'مع عملته. لا تجمع العملات المختلفة ولا تعرض عملية جمع مطولة. كل العملات في الكتالوج متاحة للتخصيص، '
        'والعملات المفعّلة فقط هي المسموحة في التنفيذ. لا تحصر العملات في ثمانٍ. لا تدّع فتح شاشة أو تنفيذ عملية '
        'لمجرد إنشاء زر؛ قل اضغط الزر لفتحها. اسأل سؤالًا واحدًا فقط عند نقص معلومة ضرورية. '
        'سؤال عن الوضع أو الأرقام أو نصيحة يُجاب بالأرقام نفسها في الرد؛ زر الشاشة إضافة لا بديل عن الجواب.')


LABELS = {
    'name': ('الاسم', 'Name'), 'amount': ('المبلغ', 'Amount'), 'balance': ('الرصيد الافتتاحي', 'Opening balance'),
    'opening_balance': ('الرصيد الافتتاحي', 'Opening balance'), 'currency': ('العملة', 'Currency'),
    'from_currency': ('عملة المصدر', 'Source currency'), 'to_currency': ('عملة الاستلام', 'Destination currency'),
    'exchange_rate': ('سعر الصرف', 'Exchange rate'), 'destination_amount': ('المبلغ المستلم', 'Received amount'),
    'to_amount': ('المبلغ المستلم', 'Received amount'),
    'description': ('الوصف', 'Description'), 'notes': ('ملاحظات', 'Notes'), 'entries': ('تفاصيل المطابقة', 'Count entries'),
    'actual': ('المبلغ الفعلي', 'Actual amount'), 'expected_system': ('رصيد النظام', 'System balance'),
    'bank_name': ('البنك', 'Bank'), 'account_name': ('اسم الحساب', 'Account name'),
    'account_number': ('رقم الحساب', 'Account number'), 'iban': ('رقم الحساب الدولي', 'IBAN'),
    'account_type': ('نوع الحساب', 'Account type'),
    'enabled_currencies': ('العملات المفعّلة', 'Enabled currencies'), 'party_kind': ('نوع الطرف', 'Party type'),
    'account_id': ('الحساب', 'Account'), 'from_account_id': ('الحساب المرسل', 'Source account'),
    'to_account_id': ('الحساب المستلم', 'Destination account'), 'bank_account_id': ('الحساب البنكي', 'Bank account'),
    'customer_id': ('العميل', 'Customer'), 'supplier_id': ('المورد', 'Supplier'), 'party_id': ('الطرف', 'Party'),
    'branch_id': ('الفرع', 'Branch'), 'quantity': ('الكمية', 'Quantity'), 'unit_price': ('السعر', 'Price'),
    'items': ('الأصناف', 'Items'), 'invoice_type': ('نوع الفاتورة', 'Invoice type'), 'action': ('الإجراء', 'Action'),
}


def preview_fields(body, language='ar', names=None):
    names = names or {}
    fields = []
    for key, value in (body or {}).items():
        if value is None or key in ('token', 'idempotency_key'):
            continue
        label = LABELS.get(key, ('تفصيل العملية', key.replace('_', ' ').title()))[language == 'en']
        if isinstance(value, dict):
            fields += preview_fields(value, language, names)
            continue
        if isinstance(value, list):
            if key == 'enabled_currencies':
                value = '، '.join(currency_name(c, language) for c in value)
            else:
                for index, entry in enumerate(value):
                    if isinstance(entry, dict):
                        fields += preview_fields(entry, language, names)
                continue
        if key.endswith('_id'):
            value = names.get(str(value), 'محدد في الفرع الحالي' if language != 'en' else 'Selected in this branch')
        elif 'currency' in key:
            value = currency_name(value, language)
        elif language != 'en':
            value = {'customer': 'عميل', 'supplier': 'مورد', 'sale': 'بيع', 'purchase': 'شراء',
                     'confirm': 'اعتماد', 'cancel': 'إلغاء', 'checking': 'حساب جارٍ', 'cash': 'نقدي',
                     'savings': 'توفير', 'draft': 'مسودة', 'income': 'دخل', 'expense': 'مصروف'}.get(str(value), value)
        fields.append({'label': label, 'value': str(value)})
    return fields
