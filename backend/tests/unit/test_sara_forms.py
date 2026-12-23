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
    assert 'ميزانية' in F.SECTION['business']['ar'] and 'القسم الشخصي' in F.SECTION['business']['ar']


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
