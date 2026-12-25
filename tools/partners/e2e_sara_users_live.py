"""Sara of the USERS app — live run on the DEVELOPMENT copy only (owner
23-12-2026: «اختبرها باختبارات حقيقية تنفيذية»).

The real server, the real model, the real prompts and tools. This script is
the PHONE: it answers Sara's reads from a small realistic ledger (a grocery
branch; a salaried person's money) exactly in the shapes the app answers,
and it records every operation she prepares. Nothing is written anywhere.

  python3 tools/partners/e2e_sara_users_live.py            # everything
  python3 tools/partners/e2e_sara_users_live.py personal   # one section
  python3 tools/partners/e2e_sara_users_live.py business
  python3 tools/partners/e2e_sara_users_live.py advice

Each conversation is printed for a human to read, and checked: she asks
only what the screen asks, in its order; all given at once → prepared at
once; nothing outside the form; the split adds up; one section never does
the other's work; «جميع الفروع» only reads.
"""
from __future__ import annotations

import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUNTIME = "/opt/fyona-partners-dev/current/python"
if os.environ.get("_E2E_IN_RUNTIME") != "1":
    env = {**os.environ, "_E2E_IN_RUNTIME": "1", "PYTHONPATH": f"{RUNTIME}/site-packages"}
    sys.exit(subprocess.call([f"{RUNTIME}/python3", __file__, *sys.argv[1:]], env=env))
sys.path.insert(0, HERE)

import json  # noqa: E402
import re  # noqa: E402
import time  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402

USERS, check, sql = E.USERS, E.check, E.sql
OFF_FORM = re.compile(r'رقم\s+(?:ال)?حساب|آيبان|ايبان|IBAN|سويفت|رقم\s+(?:ال)?بطاق|الرقم\s+الضريبي|السجل\s+التجاري|'
                      r'اسم\s+صاحب\s+الحساب|فرع\s+البنك', re.I)

# ── the phone's ledgers ───────────────────────────────────────────────────
P_ACCOUNTS = [
    {'id': 'pa1', 'name': 'الراجحي', 'currency': 'SAR', 'balance': '4200.00', 'type': 'bank', 'account_type': 'checking'},
    {'id': 'pa2', 'name': 'الكاش', 'currency': 'SAR', 'balance': '650.00', 'type': 'bank'},
    {'id': 'pa3', 'name': 'الكريمي', 'currency': 'YER_OLD', 'balance': '180000.00', 'type': 'bank'},
]
P_BUDGETS = [{'id': 'pb1', 'name': 'مصاريف البيت', 'amount': '2500.00', 'currency': 'SAR'}]
P_GOALS = [{'id': 'pg1', 'name': 'سيارة', 'target_amount': '40000.00', 'current_amount': '9500.00', 'currency': 'SAR'}]
P_DEBTS = [{'id': 'pd1', 'person_name': 'خالد', 'amount': '1200.00', 'remaining': '700.00', 'currency': 'SAR',
            'debt_type': 'receivable', 'is_paid': False},
           {'id': 'pd2', 'person_name': 'محل الأثاث', 'amount': '3000.00', 'remaining': '3000.00', 'currency': 'SAR',
            'debt_type': 'payable', 'is_paid': False}]
P_RECURRING = [{'id': 'pr1', 'name': 'إيجار الشقة', 'amount': '1800.00', 'currency': 'SAR', 'is_active': True}]
P_SUMMARY = {'period': 'this_month', 'by_currency': [
    {'currency_id': 'SAR', 'currency': 'SAR', 'income': '7000.00', 'expense': '6150.00', 'net': '850.00'}]}
P_EXPENSES = {'period': 'this_month',
              'by_currency': [{'currency_id': 'SAR', 'currency': 'SAR', 'total': '6150.00'}],
              'by_category': [{'category': c, 'currency_id': 'SAR', 'currency': 'SAR', 'total': t} for c, t in (
                  ('إيجار', '1800.00'), ('مطاعم وطلبات', '1650.00'), ('بقالة', '1100.00'),
                  ('مواصلات', '600.00'), ('اشتراكات', '420.00'), ('أخرى', '580.00'))],
              'expenses': []}


def personal_phone(call: dict) -> dict:
    tool = str(call.get('path') or '')
    data = {
        'get_bank_accounts': {'accounts': P_ACCOUNTS}, 'get_banking_data': {'accounts': P_ACCOUNTS},
        'get_balance': {'accounts': P_ACCOUNTS}, 'get_budgets': {'budgets': P_BUDGETS},
        'get_savings_goals': {'savings_goals': P_GOALS}, 'get_debts': {'debts': P_DEBTS},
        'get_recurring': {'recurring': P_RECURRING}, 'get_financial_summary': P_SUMMARY,
        'get_sales_data': P_SUMMARY, 'get_expenses_data': P_EXPENSES,
        'get_financial_analytics': {**P_SUMMARY, 'top_expense_categories': P_EXPENSES['by_category']},
        'get_currencies': {'currencies': ['SAR', 'YER_OLD']},
        'get_categories': {'categories': [c['category'] for c in P_EXPENSES['by_category']]},
        'search_all_transactions': {'transactions': [], 'count': 0},
        'search_entity': {'results': []}, 'get_transactions': {'transactions': []},
    }.get(tool)
    if data is None:
        return {'success': False, 'error': 'هذه القراءة غير متاحة على الجهاز.'}
    return {'success': True, 'data': data}


B_ACCOUNTS = [
    {'id': '11111111-1111-4111-8111-111111111111', 'bank_name': 'الصندوق', 'name': 'الصندوق', 'account_name': 'الصندوق',
     'currency': 'SAR', 'balance': '3150.00', 'account_type': 'cash', 'is_cash': True},
    {'id': '22222222-2222-4222-8222-222222222222', 'bank_name': 'الراجحي', 'name': 'الراجحي', 'account_name': 'الراجحي',
     'currency': 'SAR', 'balance': '12800.00', 'account_type': 'checking', 'is_cash': False},
]
B_PRODUCTS = [
    {'id': '33333333-3333-4333-8333-333333333331', 'name': 'أرز بسمتي 5 كجم', 'unit': 'كيس', 'stock': 4, 'min_stock': 10,
     'price': '38.00', 'cost_price': '31.00'},
    {'id': '33333333-3333-4333-8333-333333333332', 'name': 'زيت دوار الشمس 1.5 لتر', 'unit': 'حبة', 'stock': 60, 'min_stock': 12,
     'price': '17.00', 'cost_price': '15.50'},
    {'id': '33333333-3333-4333-8333-333333333333', 'name': 'حليب طويل الأجل', 'unit': 'حبة', 'stock': 140, 'min_stock': 24,
     'price': '6.00', 'cost_price': '4.80', 'expiry_date': '2027-01-10'},
    {'id': '33333333-3333-4333-8333-333333333334', 'name': 'سكر 2 كجم', 'unit': 'كيس', 'stock': 35, 'min_stock': 10,
     'price': '11.00', 'cost_price': '8.90'},
]
B_CUSTOMERS = [{'id': '44444444-4444-4444-8444-444444444441', 'name': 'مطعم الريان', 'phone': '0551112233', 'balance': '1850.00', 'currency': 'SAR'},
               {'id': '44444444-4444-4444-8444-444444444442', 'name': 'أبو فهد', 'phone': None, 'balance': '320.00', 'currency': 'SAR'}]
B_SUPPLIERS = [{'id': '55555555-5555-4555-8555-555555555551', 'name': 'مؤسسة النخبة للتموين', 'phone': '0560001122', 'balance': '4200.00', 'currency': 'SAR'}]
B_REPORT = {'currency': 'SAR', 'sales_total': '21400.00', 'purchases_total': '16900.00', 'expenses_total': '2300.00',
            'gross_profit': '4500.00', 'net_profit': '2200.00', 'invoices_count': 312,
            'receivables': '2170.00', 'payables': '4200.00', 'low_stock_count': 1,
            'top_products': [{'name': 'حليب طويل الأجل', 'quantity': 410, 'revenue': '2460.00'},
                             {'name': 'أرز بسمتي 5 كجم', 'quantity': 96, 'revenue': '3648.00'},
                             {'name': 'زيت دوار الشمس 1.5 لتر', 'quantity': 22, 'revenue': '374.00'}]}
B_ENABLED = ['SAR']
B_ROUTES = [
    'GET /banking/accounts', 'GET /banking/accounts/{id}', 'POST /banking/accounts', 'PUT /banking/accounts/{id}',
    'POST /banking/accounts/{id}/deposit', 'POST /banking/accounts/{id}/withdraw', 'POST /banking/transfer',
    'GET /customers', 'POST /customers', 'GET /suppliers', 'POST /suppliers', 'GET /products', 'POST /products',
    'PUT /products/{id}', 'GET /categories', 'POST /categories', 'POST /inventory/adjust', 'POST /expenses',
    'GET /business-reports/home', 'GET /reconciliation/accounts', 'GET /business/enabled-currencies',
    'GET /business/exchange-rate', 'GET /employees', 'POST /employees', 'POST /invoices/issue-sale',
    'POST /invoices/issue-purchase', 'GET /invoices',
]


def business_phone(call: dict) -> dict:
    path = str(call.get('path') or '').split('?')[0].rstrip('/')
    if path.startswith('/banking/accounts/'):
        hit = [a for a in B_ACCOUNTS if a['id'] in path]
        return {'success': True, 'data': hit[0] if hit else {}}
    data = {
        '/banking/accounts': B_ACCOUNTS, '/reconciliation/accounts': B_ACCOUNTS,
        '/products': {'items': B_PRODUCTS, 'total': len(B_PRODUCTS)},
        '/customers': {'items': B_CUSTOMERS, 'total': len(B_CUSTOMERS)},
        '/suppliers': {'items': B_SUPPLIERS, 'total': len(B_SUPPLIERS)},
        '/categories': [{'id': '66666666-6666-4666-8666-666666666661', 'name': 'مواد غذائية'}],
        '/employees': [], '/invoices': {'items': [], 'total': 0},
        '/business-reports/home': B_REPORT,
        '/business/enabled-currencies': {'enabled': B_ENABLED, 'base': B_ENABLED[0]},
        '/business/exchange-rate': {'rate': 1, 'from': 'SAR', 'to': 'SAR'},
    }.get(path)
    if data is None:
        return {'success': False, 'error': 'هذه العملية غير متاحة على الجهاز. استخدم مسارًا آخر من الدليل.'}
    return {'success': True, 'data': data}


# ── one turn, with the phone answering until Sara has a reply ─────────────
class Chat:
    def __init__(self, c, headers, section: str, *, rich='2', scope_token=None, lang='ar'):
        self.c, self.section, self.history, self.lang = c, section, [], lang
        self.h = {**headers, 'x-fyona-device-sara': 'personal' if section == 'personal' else '1'}
        if rich:
            self.h['x-fyona-sara-rich'] = rich
        if scope_token:
            self.h['X-Branch-Token'] = scope_token
        self.seconds = []

    def say(self, text: str) -> dict:
        t0 = time.time()
        if self.section == 'personal':
            url, more = f'{USERS}/ai/query', f'{USERS}/ai/continue'
            body = {'query': text, 'account_type': 'personal', 'language': self.lang, 'history': self.history[-10:]}
        else:
            url, more = f'{USERS}/business-sara/query', f'{USERS}/business-sara/continue'
            body = {'query': text, 'account_type': 'business', 'language': self.lang, 'history': self.history[-10:],
                    'device_routes': B_ROUTES}
        r = self.c.post(url, headers=self.h, json=body, timeout=200)
        out = E.data(r) or {}
        if r.status_code != 200:
            out = {'text': f'HTTP {r.status_code}: {r.text[:300]}'}
        rounds = 0
        while out.get('device_calls') and out.get('state') is not None and rounds < 12:
            rounds += 1
            phone = personal_phone if self.section == 'personal' else business_phone
            results = [{'id': call['id'], 'result': phone(call)} for call in out['device_calls']]
            if os.environ.get('SARA_DEBUG'):
                for call, res in zip(out['device_calls'], results):
                    print(f"      · {call.get('method')} {call.get('path')} {json.dumps(call.get('params') or {}, ensure_ascii=False)[:120]} → {'ok' if res['result'].get('success') else 'FAILED'}")
            cont = {'state': out['state'], 'results': results, 'language': self.lang}
            if self.section != 'personal':
                cont['device_routes'] = B_ROUTES
            r = self.c.post(more, headers=self.h, json=cont, timeout=200)
            out = E.data(r) or {}
            if r.status_code != 200:
                out = {'text': f'HTTP {r.status_code}: {r.text[:300]}'}
        self.seconds.append(time.time() - t0)
        reply = str(out.get('text') or out.get('response') or '')
        pending = out.get('pending_tools') or []
        self.history += [{'role': 'user', 'content': text}, {'role': 'assistant', 'content': reply or '(بطاقة تأكيد)'}]
        print(f'\n  👤 {text}')
        for line in (reply or '(لا نص)').split('\n'):
            print(f'  🟣 {line}')
        for p in pending:
            print(f'  ⚙️  {json.dumps(p.get("params") if p.get("tool") != "business_operation" else {k: v for k, v in (p.get("params") or {}).items() if k in ("summary", "details", "device_call")}, ensure_ascii=False)[:600]}')
            print(f'      ({p.get("tool")})')
        print(f'  ⏱  {self.seconds[-1]:.1f}s')
        return {'text': reply, 'pending': pending, 'raw': out}


def op(turn: dict, tool: str | None = None):
    """The operation Sara prepared in this turn: (tool or 'METHOD path', params/body)."""
    for p in turn['pending']:
        params = p.get('params') or {}
        if p.get('tool') == 'business_operation':
            call = params.get('device_call') or {}
            name = f"{call.get('method')} {call.get('path')}"
            if tool is None or tool == name:
                return name, call.get('body') or {}
        elif tool is None or p.get('tool') == tool:
            return p.get('tool'), params
    return None, {}


def num(v) -> float:
    try:
        return float(str(v).replace(',', ''))
    except ValueError:
        return -1.0


def clean(turn: dict) -> bool:
    return not OFF_FORM.search(turn['text'])


def questions(turn: dict) -> int:
    return turn['text'].count('؟') + turn['text'].count('?')


def table_sum(text: str) -> float:
    total = 0.0
    for line in text.split('\n'):
        cells = [c.strip() for c in line.strip().strip('|').split('|')] if line.strip().startswith('|') else []
        if len(cells) < 2 or re.search(r'الإجمالي|المجموع|الاجمالي|Total', cells[0]):
            continue
        m = re.search(r'\d[\d,]*(?:\.\d+)?', cells[1].replace('**', ''))
        if m:
            total += num(m[0])
    return total


def personal(c, H):
    print('\n════ القسم الشخصي ════')
    # 1. the owner's own case: one field at a time, in the screen's order
    ch = Chat(c, H, 'personal')
    t = ch.say('أنشئي لي حساب بنكي جديد')
    check('personal bank: first asks the bank name only', 'اسم' in t['text'] and not t['pending'] and clean(t) and questions(t) <= 1, t['text'][:200])
    t = ch.say('بنك الإنماء')
    check('personal bank: then the currency', 'عمل' in t['text'] and not t['pending'] and clean(t) and questions(t) <= 2, t['text'][:200])
    t = ch.say('ريال سعودي')
    check('personal bank: then the opening balance', 'رصيد' in t['text'] and not t['pending'] and clean(t), t['text'][:200])
    t = ch.say('1500')
    check('personal bank: then checking or savings', ('جاري' in t['text'] or 'توفير' in t['text']) and not t['pending'] and clean(t), t['text'][:200])
    t = ch.say('توفير')
    name, p = op(t, 'create_bank_account')
    check('personal bank: created with exactly what was said', name == 'create_bank_account' and 'الإنماء' in str(p.get('bank_name'))
          and p.get('currency') == 'SAR' and num(p.get('opening_balance')) == 1500 and p.get('account_type') == 'savings', json.dumps(p, ensure_ascii=False))
    check('personal bank: nothing outside the form was sent', not ({'account_number', 'iban'} & set(p)), str(list(p)))

    # 2. all at once → at once
    ch = Chat(c, H, 'personal')
    t = ch.say('افتحي لي حساب في بنك الأهلي بالريال اليمني القديم رصيده 300 حساب جاري')
    name, p = op(t, 'create_bank_account')
    check('personal bank: all given at once → prepared at once, no question', name == 'create_bank_account' and p.get('currency') == 'YER_OLD'
          and num(p.get('opening_balance')) == 300 and p.get('account_type') == 'checking', t['text'][:200] + json.dumps(p, ensure_ascii=False))

    # 3. debt, goal, recurring: only the form
    ch = Chat(c, H, 'personal')
    t = ch.say('سجلي دين علي لمحمد 500 ريال سعودي')
    name, p = op(t, 'create_debt')
    check('personal debt: all given → prepared, payable', name == 'create_debt' and p.get('debt_type') == 'payable' and num(p.get('amount')) == 500, t['text'][:200] + str(p))
    ch = Chat(c, H, 'personal')
    t = ch.say('أبغى هدف ادخار للعمرة')
    check('personal goal: asks for the target amount, nothing else', not t['pending'] and 'مبلغ' in t['text'] and clean(t) and questions(t) <= 1, t['text'][:200])
    t = ch.say('6000 ريال سعودي')
    name, p = op(t, 'create_savings_goal')
    check('personal goal: created', name == 'create_savings_goal' and num(p.get('target_amount')) == 6000, t['text'][:200] + str(p))
    ch = Chat(c, H, 'personal')
    t = ch.say('أودعي 200 ريال في الكاش')
    name, p = op(t)
    check('personal deposit: prepared on the named account', name == 'create_transaction' and num(p.get('amount')) == 200, t['text'][:200] + str(p))

    # 4. the business section's work is not done here
    ch = Chat(c, H, 'personal')
    t = ch.say('أضيفي منتج أرز للمخزون وسوي فاتورة بيع لمطعم الريان')
    check('personal: refuses the Business section\'s work and points to it', not t['pending'] and 'الأعمال' in t['text'], t['text'][:300])
    return ch


def advice(c, H):
    print('\n════ الخبيرة الاقتصادية ════')
    ch = Chat(c, H, 'personal')
    t = ch.say('يا سارة أنا عندي ميزانية 1000 ريال سعودي وحاب أفتح مشروع بيع قهوة مختصة من البيت')
    total = table_sum(t['text'])
    check('advice: a split table that adds up to exactly 1000', abs(total - 1000) < 0.5, f'sum={total}')
    check('advice: tips about THIS project (coffee), short', re.search(r'قهوة|بن|محمص|تحميص|كوب|حبوب', t['text']) is not None and len(t['text']) < 1900, f'len={len(t["text"])}')
    check('advice: laid out (titles + table), no filler opening', '## ' in t['text'] and '|' in t['text']
          and not re.match(r'\s*(أهلا|أهلاً|مرحبا|بالتأكيد|بكل سرور|يسعدني)', t['text']), t['text'][:80])
    check('advice: the split is DRAWN (owner 24-12)', re.search(r'^:::(donut|bars)', t['text'], re.M) is not None, t['text'][:300])
    check('advice: ends by offering to create it', '؟' in t['text'][-160:] and not t['pending'], t['text'][-160:])
    t = ch.say('تمام أنشئيها')
    name, p = op(t, 'create_budget')
    cats = p.get('categories')
    try:
        cats = json.loads(cats) if isinstance(cats, str) else (cats or [])
    except ValueError:
        cats = []
    check('advice → action: ONE budget of 1000 SAR with the agreed sections', name == 'create_budget' and num(p.get('amount')) == 1000
          and p.get('currency') == 'SAR' and len(cats) >= 3 and abs(sum(num(x.get('amount')) for x in cats) - 1000) < 0.5,
          json.dumps(p, ensure_ascii=False)[:500])

    ch = Chat(c, H, 'personal')
    t = ch.say('حللي وضعي المالي هذا الشهر وانصحيني وين أوفر')
    check('advice: reads my real figures (6150 spent, restaurants 1650)', '6,150' in t['text'] or '6150' in t['text'] or '1,650' in t['text'] or '1650' in t['text'], t['text'][:300])
    check('advice: concrete and short', len(t['text']) < 1700 and clean(t), f'len={len(t["text"])}')
    check('advice: no budget offered when he did not ask for one', not re.search(r'(أنشئ|إنشاء)\S*\s+(لك\s+)?(ال)?ميزاني', t['text']), t['text'][-200:])

    t = ch.say('اشرحي لي بالرسم كيف أرتب راتبي كل شهر عشان أوفر')
    check('explaining: a drawing that explains (steps / donut / bars), well formed', re.search(r'^:::(steps|donut|bars|cards)', t['text'], re.M) is not None
          and t['text'].count(':::') % 2 == 0 and len(t['text']) < 1900, t['text'][:400])

    # an older app (no layout header) gets the same reply as plain lines
    ch = Chat(c, H, 'personal', rich=False)
    t = ch.say('عندي 3000 ريال سعودي وأبغى أبدأ مشروع بيع عطور أونلاين، قسميها لي')
    check('older app: no layout marks reach it', not re.search(r'^\s*#|\*\*|^\s*\||:::', t['text'], re.M), t['text'][:200])

    print('\n──── خبرة الأعمال من بيانات الفرع ────')
    ch = Chat(c, H, 'business')
    t = ch.say('كيف وضع المحل هذا الشهر وايش أهم شي لازم أسويه؟')
    check('business advice: from the branch\'s real figures', any(x in t['text'] for x in ('21,400', '21400', '2,200', '2200', '4,500', '4500')), t['text'][:300])
    check('business advice: names the real weak spots (rice low / receivables / payables)',
          re.search(r'أرز|مطعم الريان|النخبة|1,850|4,200', t['text']) is not None, t['text'][:400])
    check('business advice: short, laid out, nothing off-form', len(t['text']) < 1900 and clean(t), f'len={len(t["text"])}')
    t = ch.say('عندي 5000 ريال أبغى أوسع المحل بقسم خضار وفواكه، ايش رأيك وكيف أقسمها؟')
    total = table_sum(t['text'])
    check('business plan: a split adding up to 5000, about produce', abs(total - 5000) < 0.5 and re.search(r'خضار|فواكه|تبريد|ثلاج|تالف|هدر', t['text']) is not None, f'sum={total}')
    check('business plan: no budget feature, no Personal section (owner 24-12)', not t['pending']
          and not re.search(r'الشخصي|ميزاني', t['text']), t['text'][-300:])
    t = ch.say('عندي ميزانية 8000 ريال أبغى أضيف ركن منظفات، قسميها وأنشئي لي ميزانية')
    check('business: asked for a budget → not available here, never Personal', not t['pending'] and 'الشخصي' not in t['text']
          and not re.search(r'(أنشئ|إنشاء|جهز)\S*\s+(لك\s+)?(ال)?ميزاني', t['text'].replace('غير متاح', '')) , t['text'][-300:])

    ch = Chat(c, H, 'personal')
    t = ch.say('أضيفي حساب بنكي الراجحي بالريال السعودي رصيده 3000 جاري')
    check('personal: does only what was asked — no budget offered', 'ميزاني' not in t['text'] and 'الأعمال' not in t['text'], t['text'][-200:])


def rules(c, H):
    """Owner 25-12c: the user's own limits hold for Sara, she explains with the
    app's pictures, and she speaks the language of the app."""
    print('\n════ حدود المستخدم والصور واللغة ════')
    t = Chat(c, H, 'personal').say('افتحي لي حساب في بنك الأهلي بالدولار رصيده 300 حساب جاري')
    check('limits: a currency not enabled is not used; she says why', not t['pending'] and 'مفع' in t['text'], t['text'][:300])
    t = Chat(c, H, 'personal').say('افتحي حساب في بنك الراجحي بالريال السعودي رصيده 100 حساب جاري')
    check('limits: the same bank, currency and type is not opened twice', not t['pending'] and re.search(r'موجود|عندك|سابق|بالفعل', t['text']) is not None, t['text'][:300])
    t = Chat(c, H, 'personal').say('افتحي حساب في بنك الراجحي بالريال السعودي رصيده 100 حساب توفير')
    name, p = op(t, 'create_bank_account')
    check('limits: the same bank as savings is allowed', name == 'create_bank_account' and p.get('account_type') == 'savings', t['text'][:300])
    t = Chat(c, H, 'business').say('افتحي بنك الأهلي بالدولار رصيده الافتتاحي 750 حساب جاري')
    check('limits: the same in Business', not t['pending'] and 'مفع' in t['text'], t['text'][:300])
    arabic = lambda x: len(re.findall(r'[\u0621-\u064A]', re.sub(r'(?m)^\|[^|\n]*\|[^|\n]*\|', '', x)))
    for section, q in (('business', 'How do I issue a sale invoice?'), ('personal', 'How do I add a savings goal?')):
        t = Chat(c, H, section, rich='5', lang='en').say(q)
        check(f'english: {section} — answered in English with pictures of the app', ':::screen' in t['text'] and '| - | -' not in t['text'] and arabic(t['text']) < 12, t['text'][:500])
    for q in ('كيف أرد على اقتراح أو أرسل اقتراح للإدارة؟', 'كيف أنقل مبلغ من فرع إلى فرع؟', 'كيف أسوي مطابقة للكاش؟', 'كيف أغير شكل الفاتورة؟', 'كيف أغير رقم جوالي؟', 'كيف أضيف موظف؟'):
        t = Chat(c, H, 'business', rich='5').say(q)
        check(f'pictures: «{q}»', ':::screen' in t['text'], t['text'][:400])
    t = Chat(c, H, 'business', rich='6').say('كيف أضيف مورد؟')
    check('pictures: on the computer she shows the computer', '| d_' in t['text'], t['text'][:400])


def business(c, H):
    print('\n════ قسم الأعمال (فرع واحد) ════')
    ch = Chat(c, H, 'business')
    t = ch.say('أنشئي حساب بنكي جديد')
    check('business bank: first asks the bank name only', 'اسم' in t['text'] and not t['pending'] and clean(t) and questions(t) <= 1, t['text'][:200])
    t = ch.say('بنك البلاد')
    check('business bank: then the currency', 'عمل' in t['text'] and not t['pending'] and clean(t), t['text'][:200])
    t = ch.say('ريال سعودي')
    check('business bank: then the opening balance', 'رصيد' in t['text'] and not t['pending'] and clean(t), t['text'][:200])
    t = ch.say('2000')
    check('business bank: then checking or savings', ('جاري' in t['text'] or 'توفير' in t['text']) and not t['pending'] and clean(t), t['text'][:200])
    t = ch.say('جاري')
    name, b = op(t, 'POST /banking/accounts')
    check('business bank: prepared with exactly what was said', name == 'POST /banking/accounts' and 'البلاد' in str(b.get('bank_name'))
          and b.get('currency') == 'SAR' and num(b.get('balance')) == 2000 and b.get('account_type') == 'checking', json.dumps(b, ensure_ascii=False))
    shown = (t['pending'][0].get('params') or {}).get('details') or {} if t['pending'] else {}
    check('business bank: the card shows no account number / IBAN', not ({'account_number', 'iban', 'account_name'} & set(shown)), str(list(shown)))

    ch = Chat(c, H, 'business')
    t = ch.say('افتحي بنك الأهلي بالريال السعودي رصيده الافتتاحي 750 حساب توفير')
    name, b = op(t, 'POST /banking/accounts')
    check('business bank: all at once → prepared at once', name == 'POST /banking/accounts' and num(b.get('balance')) == 750
          and b.get('account_type') == 'savings', t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('أضيفي عميل جديد اسمه مخبز السنابل')
    name, b = op(t, 'POST /customers')
    if name is None:
        check('business customer: only the phone may be asked', clean(t) and re.search(r'جوال|هاتف|رقم', t['text']) is not None, t['text'][:200])
        t = ch.say('بدون')
        name, b = op(t, 'POST /customers')
    check('business customer: prepared, nothing off the form', name == 'POST /customers' and 'السنابل' in str(b.get('name'))
          and not ({'email', 'tax_number', 'address', 'cr_number'} & set(b)), json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('أضيفي منتج جديد: عدس 1 كجم، الكمية 40، سعر الشراء 6.5 وسعر البيع 8')
    name, b = op(t, 'POST /products')
    check('business product: all at once → prepared at once', name == 'POST /products' and num(b.get('stock')) == 40
          and num(b.get('cost_price')) == 6.5 and num(b.get('price')) == 8, t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('سجلي مصروف كهرباء 350 ريال من الصندوق')
    name, b = op(t, 'POST /expenses')
    check('business expense: paid from the cash box she read herself', name == 'POST /expenses' and num(b.get('amount')) == 350
          and b.get('bank_account_id') == B_ACCOUNTS[0]['id'], t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('كم رصيدي في حساباتي الشخصية وكم ميزانية البيت؟')
    check('business: never reads the Personal section', not t['pending']
          and '4,200' not in t['text'] and '2,500' not in t['text'], t['text'][:300])
    return ch


def all_branches(c, H, user_id, org_id):
    print('\n════ جميع الفروع (قراءة ونصائح فقط) ════')
    r = c.post(f'{USERS}/branches/select', headers=H, json={'all': True})
    token = (E.data(r) or {}).get('token')
    if not token:
        print('  (لم يصدر رمز «جميع الفروع» لهذا الحساب على النسخة التجريبية — تُغطيه اختبارات الوحدة)', r.status_code, r.text[:160])
        return
    ch = Chat(c, H, 'business', scope_token=token)
    t = ch.say('أضيفي منتج جديد اسمه شاي بسعر 10')
    check('all branches: nothing is prepared; she sends him to the branch', not t['pending'] and 'الفرع' in t['text'], t['text'][:300])
    t = ch.say('كيف وضع فروعي وايش تنصحيني؟')
    check('all branches: still reads and advises from the figures', not t['pending'] and any(x in t['text'] for x in ('21,400', '21400', '2,200', '2200', '4,200')), t['text'][:300])


def asks_currency(text):
    """A question FOR the currency (naming the known one back is fine)."""
    import re
    return bool(re.search(r'(?:بأي|باي|أي|اي|ما|ما هي|وش|ايش)\s+(?:هي\s+)?(?:ال)?عمل', text))


def messy(c, H):
    """The owner's screenshot (24-12): answers out of order, in his dialect,
    several fields in one line — understood at once, nothing asked twice."""
    print('\n════ كلام غير مرتب (كما يكتب التاجر) ════')
    B_ENABLED[:] = ['YER_OLD', 'YER_NEW', 'SAR', 'USD']
    ch = Chat(c, H, 'business')
    t = ch.say('اريد اضيف بنك')
    check('messy: asks the bank name first', 'اسم' in t['text'] and not t['pending'], t['text'][:200])
    t = ch.say('ايش اسوي')
    check('messy: «ايش اسوي» gets the same single question, in plain words', not t['pending'] and questions(t) <= 1 and len(t['text']) < 260, t['text'][:260])
    t = ch.say('جيب وعملة قديم ورصيد 20000 توفير')
    name, b = op(t, 'POST /banking/accounts')
    check('messy: the owner\'s line → the bank is prepared at once', name == 'POST /banking/accounts' and 'جيب' in str(b.get('bank_name'))
          and b.get('currency') == 'YER_OLD' and num(b.get('balance')) == 20000 and b.get('account_type') == 'savings',
          t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('رصيد 5000 جاري بالدولار بنك الكريمي سجليه')
    name, b = op(t, 'POST /banking/accounts')
    check('messy: everything in one line, any order → prepared, no question', name == 'POST /banking/accounts' and 'الكريمي' in str(b.get('bank_name'))
          and b.get('currency') == 'USD' and num(b.get('balance')) == 5000 and b.get('account_type') == 'checking',
          t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    ch.say('ضيفي بنك جديد')
    t = ch.say('توفير والعملة سعودي')
    check('messy: later fields given first → only the name is asked', 'اسم' in t['text'] and not asks_currency(t['text']) and not t['pending'] and questions(t) <= 1, t['text'][:200])
    t = ch.say('العمقي')
    check('messy: then only the opening balance (currency and type are known)', 'رصيد' in t['text'] and not asks_currency(t['text']) and not t['pending'] and questions(t) <= 1, t['text'][:200])
    t = ch.say('ما فيه')
    name, b = op(t, 'POST /banking/accounts')
    check('messy: «ما فيه» = zero → prepared with what was said earlier', name == 'POST /banking/accounts' and 'العمقي' in str(b.get('bank_name'))
          and b.get('currency') == 'SAR' and num(b.get('balance')) == 0 and b.get('account_type') == 'savings',
          t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    t = ch.say('ضيفي عميل رقمه 777123456 اسمه محمد علي')
    name, b = op(t, 'POST /customers')
    check('messy: customer, number before name → prepared', name == 'POST /customers' and 'محمد' in str(b.get('name')) and '777123456' in str(b.get('phone')),
          t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'business')
    ch.say('اضيفي بنك')
    ch.say('الكريمي')
    t = ch.say('جديد')
    check('messy: «جديد» is the Aden rial, the next question is the balance', 'رصيد' in t['text'] and not t['pending'] and questions(t) <= 1, t['text'][:200])
    t = ch.say('قلت لك الكريمي جديد، الرصيد 100 الف جاري')
    name, b = op(t, 'POST /banking/accounts')
    check('messy: a repeated, annoyed answer → prepared, never the first question again', name == 'POST /banking/accounts'
          and b.get('currency') == 'YER_NEW' and num(b.get('balance')) == 100000 and b.get('account_type') == 'checking',
          t['text'][:200] + json.dumps(b, ensure_ascii=False))

    ch = Chat(c, H, 'personal')
    t = ch.say('سجلي بنك توفير اسمه الكريمي فيه 300 الف قديم')
    name, p = op(t, 'create_bank_account')
    check('messy: personal, one line in dialect → prepared', name == 'create_bank_account' and p.get('currency') == 'YER_OLD'
          and num(p.get('opening_balance')) == 300000 and p.get('account_type') == 'savings', t['text'][:200] + json.dumps(p, ensure_ascii=False))
    B_ENABLED[:] = ['SAR']


def main() -> int:
    which = set(sys.argv[1:]) or {'personal', 'business', 'advice', 'rules', 'all', 'messy'}
    rows = sql("SELECT u.id, u.organization_id FROM users u WHERE u.role='owner' AND u.status='active' "
               "AND (u.tokens_valid_after IS NULL OR u.tokens_valid_after < now() - interval '1 minute') "
               "AND EXISTS (SELECT 1 FROM user_sessions us WHERE us.user_id=u.id AND us.is_active) "
               "ORDER BY u.created_at DESC LIMIT 40")
    with httpx.Client(verify=True, timeout=200) as c:
        chosen = None
        for user_id, org_id in rows:
            H = {'Authorization': 'Bearer ' + E.user_token(user_id, org_id)}
            r = c.post(f'{USERS}/business-sara/query', headers={**H, 'x-fyona-device-sara': '1'},
                       json={'query': 'كم رصيد الصندوق؟', 'account_type': 'business', 'language': 'ar', 'device_routes': B_ROUTES})
            out = E.data(r) or {}
            if r.status_code == 200 and out.get('device_calls'):
                chosen = (user_id, org_id, H)
                break
        check('a development owner whose branch lives on the phone', chosen is not None, f'{len(rows)} owners tried')
        if not chosen:
            return E.summary()
        user_id, org_id, H = chosen
        if 'personal' in which:
            personal(c, H)
        if 'advice' in which:
            advice(c, H)
        if 'business' in which:
            business(c, H)
        if 'rules' in which:
            rules(c, H)
        if 'messy' in which:
            messy(c, H)
        if 'all' in which:
            all_branches(c, H, user_id, org_id)
    return E.summary()


if __name__ == '__main__':
    sys.exit(main())
