"""Sara asks what the app's screens ask — nothing more (owner 23-12-2026:
«طلبت مني رقم الحساب البنكي وأشياء ليس لها علاقة»)."""
from app.domain.services import sara_forms as F
from app.domain.services import sara_presentation as P


def test_bank_form_is_name_currency_opening_balance_type_in_both_sections():
    assert [f[0] for f in F.PERSONAL['create_bank_account']['ask']] == [
        'bank_name', 'currency', 'opening_balance', 'account_type']
    assert [f[0] for f in F.BUSINESS['POST /banking/accounts']['ask']] == [
        'bank_name', 'currency', 'balance', 'account_type']
    assert {'account_number', 'iban', 'account_name'} <= set(F.BUSINESS['POST /banking/accounts']['hidden'])


def test_the_prompt_carries_every_form_and_the_rules():
    for section, forms in (('personal', F.PERSONAL), ('business', F.BUSINESS)):
        for lang in ('ar', 'en'):
            text = F.prompt(section, lang)
            for form in forms.values():
                assert form['title'][lang == 'en'] in text
    ar = F.prompt('personal', 'ar')
    assert 'اسم البنك ← العملة ← الرصيد الافتتاحي' in ar
    assert 'رقم حساب' in ar and 'آيبان' in ar           # named as forbidden
    assert 'بطاقة التأكيد في التطبيق هي التأكيد' in ar
    assert '| البند | المبلغ |' in ar and '## ' in ar   # the layout the app draws
    assert 'ولا تذكر القسم الشخصي' in F.SECTION['business']['ar']
    assert 'إلا إذا طلبها هو' in F.SECTION['personal']['ar']


def test_each_section_keeps_to_itself():
    # Business: the budget feature and the Personal section are never brought up.
    assert F.review('عندي 5000 أوسع المحل', 'الخطة جاهزة، ولحفظها كميزانية افتح القسم الشخصي', 'business') == F.SECTION_NOTE['business']
    assert F.review('عندي ميزانية 5000 أوسع المحل', 'هل أنشئ لك ميزانية بهذا التقسيم؟', 'business') == F.SECTION_NOTE['business']
    assert F.review('عندي ميزانية 5000 أوسع المحل', '## رأيي\nالمبلغ 5000 يكفي لركن صغير.', 'business') is None
    # Personal: a budget only when he named it, now or earlier in the chat.
    assert F.review('حللي وضعي المالي', 'مصروفك 6150. هل أنشئ لك ميزانية؟', 'personal') == F.SECTION_NOTE['personal']
    assert F.review('عندي ميزانية 1000 وأفتح مشروع قهوة', 'هل أنشئها لك ميزانية بهذا التقسيم؟', 'personal') is None
    assert F.review('تمام أنشئيها', 'جهزت الميزانية، أكد البطاقة.', 'personal', history='عندي ميزانية 1000') is None
    assert F.review('كم رصيدي', 'رصيدك 4200. فواتيرك في قسم الأعمال.', 'personal') == F.SECTION_NOTE['personal']
    assert F.review('حللي وضعي', 'ميزانية البيت تجاوزت حدها بـ 300.', 'personal') is None   # his own data


def test_schema_as_the_screen_shows_it():
    schema = {'operation': {'requestBody': {}}, 'schemas': {'BankAccountCreate': {
        'properties': {'bank_name': {}, 'account_name': {}, 'account_number': {}, 'iban': {},
                       'currency': {}, 'account_type': {}, 'balance': {}},
        'required': ['bank_name', 'account_name', 'account_number']}}}
    out = F.business_schema('POST', '/banking/accounts', schema)
    model = out['schemas']['BankAccountCreate']
    assert set(model['properties']) == {'bank_name', 'currency', 'account_type', 'balance'}
    assert model['required'] == ['bank_name']
    assert [f['field'] for f in out['form']['ask_in_this_order']] == ['bank_name', 'currency', 'balance', 'account_type']
    assert F.business_schema('GET', '/nothing', schema) is schema


def test_the_screen_fills_what_it_fills_and_a_record_path_is_its_form():
    body = F.fill('POST', '/banking/accounts', {'bank_name': ' البلاد ', 'currency': 'SAR', 'balance': 2000,
                                               'account_type': 'savings', 'account_number': '123', 'iban': 'SA00'})
    assert body == {'bank_name': ' البلاد ', 'currency': 'SAR', 'balance': 2000, 'account_type': 'savings',
                    'account_name': 'البلاد', 'account_number': ''}
    assert F.visible('POST', '/banking/accounts', body) == {
        'bank_name': ' البلاد ', 'currency': 'SAR', 'balance': 2000, 'account_type': 'savings'}
    rid = '11111111-1111-4111-8111-111111111111'
    assert F.business_form('put', f'/banking/accounts/{rid}') is F.BUSINESS['PUT /banking/accounts/{id}']
    assert F.business_form('POST', f'/banking/accounts/{rid}/deposit')['title'][0] == 'إيداع'
    assert F.fill('POST', '/customers', {'name': 'x', 'tax_number': '1', 'email': 'a@b'}) == {'name': 'x'}
    assert F.fill('POST', '/unknown', {'a': 1}) == {'a': 1}


def test_a_question_outside_the_form_is_caught():
    assert F.off_form('ما رقم الحساب البنكي؟')
    assert F.off_form('أحتاج الآيبان، ممكن ترسله؟')
    assert F.off_form('What is the account number?')
    assert not F.off_form('ما اسم البنك؟')
    assert not F.off_form('ما رقم جوال العميل؟ (اختياري)')
    assert not F.off_form('لا أطلب رقم الحساب أبداً.')      # not a question
    assert F.review('افتح حساب', 'ما رقم الحساب؟') == F.OFF_FORM_NOTE
    assert F.review('افتح حساب', 'ما اسم البنك؟') is None


def test_a_split_that_does_not_add_up_is_caught():
    table = '| البند | المبلغ |\n|---|---|\n| ثلاجة | 1,400 ريال |\n| رفوف | 700 |\n| بضاعة | 2,500 |\n| **المجموع** | **4,600** |'
    assert F.split_error('عندي 5000 ريال أبغى أوسع المحل', table) == (4600.0, 5000.0)
    assert '5000' in F.review('عندي 5000 ريال أبغى أوسع المحل', table)
    assert F.split_error('عندي ٤٦٠٠ ريال لمشروع', table) is None            # adds up (eastern digits)
    assert F.split_error('كيف وضع المحل هذا الشهر', table) is None           # not a split request
    report = '| البند | المبلغ |\n| مبيعات | 21,400 |\n| مشتريات | 16,900 |\n| مصروفات | 2,300 |'
    assert F.split_error('عندي 5000 وأبغى مشروع', report) is None            # another table, not his amount


def test_a_claim_without_the_tool_is_caught():
    for text in ('تم إنشاء هدف ادخار العمرة', 'تم. جهزت لك دين جديد', 'أكد البطاقة اللي تظهر لك', 'تمت إضافة المنتج'):
        assert F.claims_done(text), text
    for text in ('ما اسم البنك؟', 'كم المبلغ المستهدف؟', 'رصيدك 500'):
        assert not F.claims_done(text), text


def test_her_analysis_is_kept_when_a_button_line_follows():
    long = '## وضع الشهر\n' + 'المبيعات 21,400 ريال والصافي 2,200 ريال. ' * 8
    messages = [{'role': 'system', 'content': 'x'}, {'role': 'user', 'content': 'كيف الوضع'},
                {'role': 'assistant', 'content': long, 'tool_calls': [{}]}, {'role': 'tool', 'content': '{}'}]
    out = F.keep_answer(messages, 'اضغط الزر لفتح شاشة التقارير.')
    assert out.startswith('## وضع الشهر') and out.endswith('اضغط الزر لفتح شاشة التقارير.')
    assert F.keep_answer(messages, long + '\nخاتمة') == long + '\nخاتمة'
    older = [{'role': 'assistant', 'content': long, 'tool_calls': [{}]}, {'role': 'user', 'content': 'سؤال جديد'}]
    assert F.keep_answer(older, 'جواب قصير') == 'جواب قصير'                  # an earlier turn is not this answer


def test_an_older_app_gets_plain_lines_and_a_new_one_the_layout():
    reply = ('## تقسيم المبلغ\n\n| البند | المبلغ |\n|---|---|\n| إيجار | 300 SAR |\n| **الإجمالي** | **1,000 SAR** |\n\n'
             '- نقطة **مهمة**\n1. خطوة')
    token = P._rich.set(False)
    try:
        plain = P.present(reply, 'ar')
        assert '#' not in plain and '**' not in plain and '|' not in plain
        assert '• إيجار: 300 ريال سعودي' in plain and '• نقطة مهمة' in plain and 'تقسيم المبلغ' in plain
        P._rich.set(True)
        rich = P.present(reply, 'ar')
        assert '## تقسيم المبلغ' in rich and '| إيجار | 300 ريال سعودي |' in rich and '**مهمة**' in rich
    finally:
        P._rich.reset(token)


def test_drawings_reach_each_app_as_it_can_show_them():
    from app.domain.services import sara_presentation as P
    reply = ('يكفي.\n:::donut توزيع المبلغ\n| الإيجار | 300 ريال |\n| المعدات | 700 ريال |\n:::\n'
             ':::steps الطريقة\n| افتح البنوك | اضغط إضافة |\n| اكتب الاسم | |\n:::\nتمام.')
    for lang in ('ar', 'en'):
        assert ':::donut' in F.LAYOUT[lang] and 'steps' in F.LAYOUT[lang]
    # level 2: as written
    token = P._rich.set(2)
    assert P.present(reply) == reply
    # level 1 (an app that draws tables only): a title and a table, steps as numbered lines
    P._rich.set(1)
    one = P.present(reply)
    assert ':::' not in one and '## توزيع المبلغ' in one and '| البند | القيمة |' in one and '| الإيجار | 300 ريال |' in one
    assert '1. **افتح البنوك**: اضغط إضافة' in one and '2. **اكتب الاسم**' in one
    # level 0: plain lines, every row kept
    P._rich.set(0)
    zero = P.present(reply)
    assert not any(m in zero for m in (':::', '|', '##', '**'))
    assert '• الإيجار: 300 ريال' in zero and '• المعدات: 700 ريال' in zero and 'افتح البنوك' in zero
    P._rich.reset(token)
    # the split guard still reads a drawing's rows
    assert F.split_error('عندي 1000 قسمها لمشروع', ':::donut x\n| أ | 300 |\n| ب | 300 |\n| ج | 300 |\n:::') == (900.0, 1000.0)


def test_the_split_is_always_drawn():
    table = '## تقسيم المبلغ\n| البند | المبلغ |\n| حبوب | 400 ريال |\n| مطحنة | 400 ريال |\n| احتياطي | 200 ريال |\n| **المجموع** | **1,000 ريال** |\nتمام؟'
    out = F.draw('عندي 1000 أفتح مشروع قهوة', table)
    assert out.startswith(':::donut تقسيم المبلغ\n| حبوب | 400 ريال |') and '| احتياطي | 200 ريال |\n:::\nتمام؟' in out
    assert 'المجموع' not in out and '## ' not in out
    # a table that only repeats the drawing is dropped, the drawing stays once
    both = table.replace('تمام؟', '') + '\n:::donut توزيع\n| حبوب | 400 ريال |\n| مطحنة | 400 ريال |\n| احتياطي | 200 ريال |\n:::\nتمام؟'
    out = F.draw('عندي 1000 أفتح مشروع قهوة', both)
    assert out.count('| حبوب | 400 ريال |') == 1 and out.count(':::donut') == 1 and '## تقسيم' not in out
    assert F.split_error('عندي 1000 أفتح مشروع قهوة', out) is None
    # not a split: balances stay a table; three columns stay a table
    balances = '| الحساب | الرصيد |\n| الراجحي | 4,200 |\n| الكاش | 650 |\n| الأهلي | 100 |'
    assert F.draw('كم رصيدي', balances) == balances
    wide = '| أ | ب | ج |\n| x | 1 | 2 |\n| y | 3 | 4 |\n| z | 5 | 6 |'
    assert F.draw('قسم المبلغ 1000', wide) == wide
    assert F.collects_in_all_branches('سعر الشراء للمنتج؟') and not F.collects_in_all_branches('اختر الفرع أولاً ثم اطلبها، تمام؟')


def test_debt_direction_said_is_never_asked():
    note = F.review('سجلي دين علي لمحمد 500 ريال سعودي', 'وش نوع الدين؟ دين عليك لمحمد ولا دين لك عنده؟', 'personal')
    assert note and 'payable' in note
    assert 'receivable' in F.review('سجلي دين لي عند خالد 200', 'اتجاه الدين؟', 'personal')
    assert F.review('سجلي دين 500', 'وش نوع الدين؟ دين عليك ولا لك؟', 'personal') is None
