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
    assert 'التطبيق نفسه يسأله إن كانت العملية حساسة' in ar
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


# Owner 24-12-2026: «ما هي العملة التي تريدها للحساب؟» came back although he
# had answered, and «جيب وعملة قديم ورصيد 20000 توفير» was not read as the
# whole form.
def test_a_question_already_answered_is_caught():
    talk = [
        {'role': 'user', 'content': 'افتح حساب بنك'},
        {'role': 'assistant', 'content': 'ما هي العملة التي تريدها للحساب؟'},
        {'role': 'user', 'content': 'قديم'},
    ]
    assert F.asked_again(talk, 'ما هي العملة التي تريدها للحساب؟')
    assert F.asked_again(talk, 'ما العملة التي تريدها لهذا الحساب؟')
    assert F.review('قديم', 'ما هي العملة التي تريدها للحساب؟', 'business', '', talk) == F.REPEAT_NOTE
    # the next field is a new question, and a long answer is not a question
    assert not F.asked_again(talk, 'كم الرصيد الافتتاحي؟')
    assert F.review('قديم', 'كم الرصيد الافتتاحي؟', 'business', '', talk) is None
    # asked once and not yet answered: nothing to catch
    assert not F.asked_again(talk[:2], 'ما هي العملة التي تريدها للحساب؟')


def test_the_rules_teach_unordered_answers_and_spoken_words():
    for section in ('personal', 'business'):
        ar = F.rules(section, 'ar')
        assert 'جيب وعملة قديم ورصيد 20000 توفير' in ar and 'YER_OLD' in ar and 'لا ترسل السؤال نفسه مرتين' in ar
        assert 'Never send the same question twice' in F.rules(section, 'en')


def test_an_answer_to_her_question_is_read_with_thought():
    from app.domain.services import sara_model
    asked = [{'role': 'system', 'content': 's'}, {'role': 'user', 'content': 'افتح حساب'},
             {'role': 'assistant', 'content': 'ما اسم البنك؟'}, {'role': 'user', 'content': 'جيب'}]
    assert sara_model.options('جيب', asked)['extra_body']['thinking']['type'] == 'enabled'
    # a later round of the same turn (her tool call has no text) keeps thinking
    later = asked + [{'role': 'assistant', 'content': None, 'reasoning_content': 'r', 'tool_calls': [{}]}, {'role': 'tool', 'content': '{}'}]
    assert sara_model.options('جيب', later)['extra_body']['thinking']['type'] == 'enabled'
    assert sara_model.options('رصيد 20000', [])['extra_body']['thinking']['type'] == 'enabled'
    assert sara_model.options('مرحبا', [{'role': 'user', 'content': 'مرحبا'}])['extra_body']['thinking']['type'] == 'disabled'


def test_sara_has_the_users_own_limits():
    """Owner 25-12c: enabled currencies, one account per kind, no old
    question in answer to a greeting — in both sections and languages."""
    for section, tool in (('personal', 'add_currency'), ('business', '/business/project-settings')):
        ar, en = F.prompt(section, 'ar'), F.prompt(section, 'en')
        assert 'العملات المفعّلة في هذا القسم' in ar and tool in ar and tool in en
        assert 'حساب جاري وحساب توفير' in ar and 'one checking and one savings' in en
        assert '«الو»' in ar and 'greeting' in en


def test_only_sensitive_business_operations_ask_first():
    uid = 'a' * 8 + '-' + 'b' * 4
    for method, path, body in (
            ('POST', '/customers', {'name': 'قاسم', 'phone': '777'}), ('PUT', f'/customers/{uid}', {'name': 'x'}),
            ('POST', '/banking/accounts', {'bank_name': 'جيب', 'currency': 'SAR'}),
            ('PUT', f'/banking/accounts/{uid}', {'bank_name': 'جديد'}),
            ('POST', '/products', {'name': 'تمر', 'sale_price': 5}), ('PUT', f'/products/{uid}', {'name': 'x'})):
        assert not F.needs_confirmation(method, path, body), path
    for method, path, body in (
            ('POST', '/banking/transfer', {}), ('POST', '/invoices/issue-sale', {}), ('POST', '/expenses', {}),
            ('DELETE', f'/customers/{uid}', {}), ('PUT', f'/products/{uid}', {'sale_price': 9}),
            ('PUT', f'/banking/accounts/{uid}', {'balance': 9}), ('POST', '/employees', {'name': 'x'}),
            ('POST', '/customers', {'name': 'x', 'opening_balance': 10}),
            ('PUT', '/business/project-settings', {'enabled_currencies': ['EGP']}), ('POST', '/unknown', {})):
        assert F.needs_confirmation(method, path, body), path


def test_a_figure_nowhere_in_what_was_read_is_caught():
    from app.domain.services import sara_forms as f
    read = [{'role': 'system', 'content': 'x'}, {'role': 'user', 'content': 'سجل مصروف 50 من الكاش'},
            {'role': 'tool', 'content': '{"accounts":[{"name":"الكاش","balance":600.0},{"name":"الراجحي","balance":"12800.00"}]}'}]
    assert f.unread_figures('كم الكاش', 'الكاش صار **550 ريال سعودي**.', read) == ['550']
    assert f.unread_figures('كم الراجحي', 'رصيده 12,480 ريال سعودي', read) == ['12,480']
    assert f.unread_figures('كم الكاش', 'الكاش 600 ريال سعودي', read) == []
    assert f.unread_figures('كم المجموع', '600 ريال سعودي و12,800 ريال سعودي، المجموع 13,400 ريال سعودي', read) == []
    assert f.unread_figures('أبغى خطة', 'خطة تقديرية: 900 ريال للأكل', read) == []
    assert f.unread_figures('هلا', 'أهلاً', read) == []
    assert f.unread_figures('كم على خالد', 'عليه 700 ريال سعودي', [{'role': 'user', 'content': 'كم على خالد'}]) == ['700']


def test_a_button_is_not_the_answer_to_how_much():
    from app.domain.services import sara_forms as f
    assert f.only_a_button('كم مجموع اللي عندي', 'اضغط زر **البنوك** تشوف كل حساباتك.')
    assert not f.only_a_button('كم مجموع اللي عندي', 'عندك 4,850 ريال. اضغط زر البنوك للتفاصيل.')
    assert not f.only_a_button('كيف أشوف البنوك', 'اضغط زر البنوك')
    assert f.claims_done('تم التنفيذ.')


def test_a_payment_taken_off_twice_is_caught_by_the_currency():
    """Live 26-12: 700 owed, 200 paid, 500 read, «300 riyals» answered; the
    only 300 in his data were dollars."""
    from app.domain.services import sara_forms as f
    data = [{'role': 'system', 'content': '{"name": "جيب", "currency": "USD", "balance": 300.0}\n'
             '{"person_name": "خالد", "amount": 1200.0, "remaining": 500.0, "currency": "SAR"}'},
            {'role': 'user', 'content': 'كم باقي عليه'}]
    assert f.misread_balance('باقي على خالد **300 ريال سعودي** من أصل 1,200 ريال سعودي', data) == ['300']
    assert f.misread_balance('Khalid still owes 300 SAR', data) == ['300']
    assert f.misread_balance('باقي 500 ريال سعودي من أصل 1,200 ريال سعودي، سدد 700 ريال سعودي', data) == []
    assert f.misread_balance('عندك 300 دولار أمريكي', data) == []
    assert f.keep_answer([{'role': 'user', 'content': 'x'}, {'role': 'assistant', 'tool_calls': [1], 'content': 'رصيدك **4,200 ريال سعودي**.'}],
                         'تحب شيء ثاني؟').startswith('رصيدك')


def test_a_payment_on_another_persons_debt_is_sent_back():
    from app.domain.services import sara_forms as f
    import json
    a = {'id': 'k1', 'person_name': 'خالد', 'remaining': 700.0}
    b = {'id': 'f1', 'person_name': 'محل الأثاث', 'remaining': 3000.0}
    data = [{'role': 'system', 'content': '\n'.join(json.dumps(x, ensure_ascii=False) for x in (a, b))}]
    assert 'f1' in f.wrong_target('k1', 'دفعت 1000 من دين محل الأثاث', 'سداد', data)
    assert f.wrong_target('f1', 'دفعت 1000 من دين محل الأثاث', 'سداد', data) == ''
    assert f.wrong_target('k1', 'سدد الباقي', 'سداد باقي دين خالد', data) == ''
    assert 'f1' in f.wrong_target('k1', 'سدده كامل', 'سداد دين محل الأثاث', data)
    assert f.wrong_target('new', 'أي شيء', '', data) == ''
    read = [{'role': 'tool', 'content': json.dumps({'items': [{'id': 'p1', 'name': 'شاي', 'prices': [{'x': 1}]}, {'id': 'p2', 'name': 'زيت', 'prices': []}]})}]
    assert 'p1' in f.wrong_target('p2', 'احذف الشاي', '', read)


def test_the_second_try_never_sees_the_earlier_payment():
    from app.domain.services import sara_forms as f
    m = [{'role': 'system', 'content': '{"person_name": "خالد", "remaining": 500.0, "currency": "SAR"}'},
         {'role': 'user', 'content': 'خالد سدد 200'}, {'role': 'assistant', 'content': 'تم التنفيذ.'}, {'role': 'user', 'content': 'كم باقي عليه'}]
    out = f.fresh_question(m, 'كم باقي عليه', 'باقي على خالد 300 ريال سعودي', ['300'])
    assert [x['role'] for x in out] == ['system', 'system', 'user'] and 'خالد سدد' not in str(out)
    assert 'باقي على خالد ؟ ريال' in out[1]['content'] and '500.0' in out[1]['content']


def test_the_records_own_figure_must_be_the_answer():
    from app.domain.services import sara_forms as f
    data = [{'role': 'system', 'content': '{"id": "g", "name": "سيارة", "target_amount": 40000.0, "current_amount": 10000.0}\n'
             '{"id": "d", "person_name": "محل الأثاث", "amount": 3000.0, "remaining": 2000.0}'},
            {'role': 'user', 'content': 'دفعت 1000'}]
    assert f.stale_record('كم صار في الهدف', 'صار في هدف **سيارة** **10,500 ريال** من أصل 40,000 ريال، ربعه تقريباً', data) == ['10,500']
    assert f.stale_record('كم صار في الهدف', 'صار في هدف السيارة 10,000 ريال', data) == []
    assert f.stale_record('كم باقي على هدف السيارة', 'باقي على السيارة 30,000 ريال', data) == []
    assert f.stale_record('كم باقي لمحل الأثاث', 'باقي لمحل الأثاث **1,000 ريال** من أصل 3,000 ريال', data) == ['1,000']
    assert f.stale_record('كم باقي لمحل الأثاث', 'باقي **1,000 ريال سعودي** — سددت 1,000 من أصل 3,000', data) == ['1,000']
    assert f.stale_record('كم سددت لمحل الأثاث', 'سددت لمحل الأثاث 1,000 ريال', data) == []


def test_the_rest_of_a_debt_is_what_the_record_says():
    from app.domain.services import sara_forms as f
    data = [{'role': 'system', 'content': '{"id": "d", "person_name": "خالد", "amount": 1200.0, "remaining": 500.0}'}]
    assert '500' in f.wrong_payment('pay_debt', {'debt_id': 'd', 'amount': 300}, 'سدد الباقي', data)
    assert f.wrong_payment('pay_debt', {'debt_id': 'd', 'amount': 500}, 'سدد الباقي', data) == ''
    assert f.wrong_payment('pay_debt', {'debt_id': 'd', 'amount': 300}, 'سدد 300', data) == ''
    assert 'أكبر' in f.wrong_payment('pay_debt', {'debt_id': 'd', 'amount': 900}, 'سدد 900', data)


def test_an_id_nobody_read_is_refused():
    from app.domain.services import sara_forms as f
    x = '8ebaaeea-2c5c-4158-8561-1f9e32a0e69e'
    read = [{'role': 'tool', 'content': '{"id": "%s"}' % x}]
    assert f.invented_id([x, None, 'SAR'], read) == ''
    assert x[:-1] in f.invented_id([x[:-1] + 'f'], read)


def test_a_plain_delete_is_not_asked_twice_and_personal_is_named():
    from app.domain.services import sara_forms as f
    assert f.asks_before_deleting('احذفه', 'المنتج موجود.\n\nهل تحذفه الآن؟')
    assert not f.asks_before_deleting('كيف أحذف منتج', 'هل تريد حذف منتج؟')
    assert not f.asks_before_deleting('احذف محمد', 'أي محمد تقصد: محمد أحمد أم محمد سالم؟')
    assert 'القسم الشخصي' in f.name_personal('كم وفرت في هدف السيارة', 'هذا غير متاح في قسم الأعمال.', 'ar')
    assert f.name_personal('كم بعت', 'غير متاح', 'ar') == 'غير متاح'


def test_a_call_written_as_text_never_reaches_him():
    from app.domain.services import sara_forms as f
    from app.domain.services.sara_presentation import present
    leaked = 'تم.\n<invoke name="create_transaction">\n<parameter name="amount">300</parameter>'
    assert f.call_as_text(leaked) and f.call_as_text('<｜DSML｜tool_calls>') and not f.call_as_text('الربح < 5 والمبيعات > 3')
    assert present(leaked, 'ar', 'personal').strip() == 'تم.'
    assert 'parameter' not in present('<parameter name="x">1', 'ar', 'business')


def test_the_goal_is_known_with_or_without_its_article():
    from app.domain.services import sara_forms as f
    data = [{'role': 'system', 'content': '{"id": "g", "name": "لابتوب", "target_amount": 4000.0, "current_amount": 1500.0, "currency": "SAR"}'}]
    assert f.stale_record('كم صار؟', 'هدف اللابتوب صار فيه **3,000 ريال سعودي** من أصل 4,000 ريال سعودي', data) == ['3,000']
    assert f.stale_record('كم صار؟', 'هدف اللابتوب صار فيه 1,500 ريال سعودي', data) == []
    assert '«لابتوب»: المجموع فيه 1500.0 من 4000.0' in f.standing(data)


def test_a_question_never_moves_money():
    from app.domain.services import sara_forms as f
    for q in ('كم صار في الهدف', 'وكم الكاش', 'كم باقي عليه؟', 'how much is in it now?'):
        assert f.only_asks(q), q
    for q in ('حط 500 في الهدف', 'سدد الباقي', 'كم عليه؟ وسجل 50 مصروف', 'بيع 2 زيت'):
        assert not f.only_asks(q), q
    assert 'قسم الأعمال' in f.name_business('كم مبيعات محلي', 'ما عندي مبيعات في القسم الشخصي.', 'ar')


def test_the_currency_of_a_named_account_is_known():
    from app.domain.services import sara_forms as f
    data = [{'role': 'system', 'content': '{"id": "a", "name": "الكاش", "currency": "SAR", "balance": 1}\n{"id": "b", "name": "جيب", "currency": "USD", "balance": 1}'}]
    assert 'SAR' in f.known_currency('صرفت 25 قهوة كاش', 'بأي عملة؟', data)
    assert f.known_currency('صرفت 25 قهوة', 'بأي عملة؟', data) == ''


def test_how_to_is_not_replaced_by_press_the_button():
    from app.domain.services import sara_forms
    how = 'من صفحة المورد زر «دعوة للمتابعة»، تكتب رقم جواله، فيوافق من عنده.'
    m = [{'role': 'user', 'content': 'كيف أربط مع مورد'}, {'role': 'assistant', 'content': how, 'tool_calls': [{}]},
         {'role': 'tool', 'content': '{}'}]
    assert how in sara_forms.keep_answer(m, 'اضغط الزر لفتح صفحة الموردين.')
    m[1]['content'] = 'أقرأ بياناتك الآن وأرجع لك بالجواب بعد لحظات'
    assert sara_forms.keep_answer(m, 'اضغط الزر لفتح الموردين.') == 'اضغط الزر لفتح الموردين.'
