"""Sara's «how / where» answers come from the app's own button help."""
import json
from pathlib import Path

from app.domain.services import sara_help


def test_the_right_button_is_found_in_each_section():
    assert 'تسجيل الدخول بالبصمة' in sara_help.note('كيف أفعل البصمة', 'p')
    assert '«طباعة»' in sara_help.note('كيف أطبع فاتورة', 'b')
    assert 'دعوة العميل / المورد' in sara_help.note('كيف أربط مع مورد', 'b')
    assert '«Print»' in sara_help.note('how do I print an invoice', 'b', 'en')


def test_only_how_and_where_questions_carry_it():
    assert sara_help.note('كم في الصندوق', 'b') == ''
    assert sara_help.note('سجل بيع 2 سكر', 'b') == ''
    assert sara_help.note('', 'p') == ''


def test_a_section_never_gets_the_other_ones_buttons():
    rows = json.loads((Path(sara_help._FILE)).read_text(encoding='utf-8'))
    assert len(rows) > 1000 and all(r['ar'] and r['say'] for r in rows)
    assert all(r['s'] in ('', 'p') for r in sara_help.find('كيف أضيف موظف', 'p'))


def test_a_closing_line_never_replaces_the_way():
    from app.domain.services import sara_forms
    way = 'من الملف الشخصي ← «تخصيص العملات» ← فعّل العملة التي تريدها ثم احفظ التغيير.'
    m = [{'role': 'user', 'content': 'كيف أغير العملة الأساسية'}, {'role': 'assistant', 'content': way, 'tool_calls': [{}]},
         {'role': 'tool', 'content': '{}'}]
    assert way in sara_forms.keep_answer(m, 'تقدر بعد تضيف عملة جديدة من نفس النافذة إذا احتجت.')
    assert 'البصمة' in sara_help.note('كيف أقفل التطبيق ببصمة', 'p')


def test_a_heading_row_is_not_a_card():
    from app.domain.services import sara_presentation as p
    p._rich.set(2)
    out = p.present(':::cards وضعك\n| البند | القيمة | ملاحظة\n| الكاش | 650 ريال سعودي | جاهز |\n:::', 'ar', 'personal')
    assert 'القيمة' not in out and '650' in out


def test_she_answers_in_the_language_he_writes():
    from app.domain.services.sara_names import spoken
    assert spoken('How much is the dollar today?') == 'en' and spoken('Hello') == 'en'
    assert spoken('كم سعر Coca Cola') == 'ar' and spoken('Coca Cola 330ml') == 'ar' and spoken('') == 'ar'
    assert spoken('كم في الصندوق', 'en') == 'ar' and spoken('Coca Cola', 'en') == 'en' and spoken('', 'en') == 'en'


def test_a_count_is_never_lost_behind_a_note():
    from app.domain.services import sara_forms
    def said(q, draft, end):
        return sara_forms.keep_answer([{'role': 'user', 'content': q}, {'role': 'assistant', 'content': draft, 'tool_calls': [{}]},
                                       {'role': 'tool', 'content': '{}'}], end)
    assert '4 أكياس' in said('كم عندي أرز', 'عندك 4 أكياس.', 'المنتج موجود في صفحة «المخزون».')
    assert '3.25' in said('كم ربحي في علبة الشاي', 'ربحك 3.25 في العلبة.', 'ملاحظة: الربح أعلاه متوقع.')
    assert said('كم عندي أرز', 'أقرأ المنتجات الآن.', 'عندك 4 أكياس.') == 'عندك 4 أكياس.'


def test_the_current_figure_is_the_one_called_current():
    import json
    from app.domain.services import sara_forms as f
    read = [{'role': 'system', 'content': json.dumps([{'id': 'a' * 8, 'name': 'الكاش', 'balance': 600, 'currency': 'SAR'}], ensure_ascii=False)},
            {'role': 'user', 'content': 'كم صار الكاش'}]
    bad = 'الكاش الحالي **600 ريال سعودي**. بعد مصروف الغداء **50 ريال سعودي**، صار المتبقي **550 ريال سعودي**.'
    assert f.stale_record('كم صار الكاش', bad, read) == ['550']
    assert f.stale_record('كم صار الكاش', 'كان 650 ريال سعودي، وصار الآن **600 ريال سعودي**.', read) == []
    assert f.stale_record('كم صار الكاش', 'الكاش الآن 600 ريال سعودي.', read) == []


def test_credit_is_not_a_dinar_and_a_balance_is_read():
    from app.domain.services import sara_forms as f
    chat = [{'role': 'user', 'content': 'اطلب من النخبة 24 صابون بـ 2.7 دين'}, {'role': 'user', 'content': 'وكم صار للنخبة'}]
    assert f.alien_currency('وكم صار للنخبة', 'رصيده عليك الآن **2.7 دينار**.', chat) == ['2.7']
    assert f.unread_figures('وكم صار للنخبة', 'رصيده عليك الآن 2.7 ريال سعودي.', chat) == ['2.7']
    kuwait = [*chat, {'role': 'tool', 'content': '{"currency": "KWD", "balance": 2.7}'}]
    assert f.alien_currency('كم رصيده', 'رصيده 2.7 دينار كويتي', kuwait) == []


def test_a_bare_call_mark_never_reaches_him():
    from app.domain.services import sara_forms as f
    for mark in ('<｜｜DSML｜｜ calls>', '<｜DSML｜function_calls>', '<invoke name="x">'):
        assert f.call_as_text(mark) and '<' not in f.without_calls(mark)
        assert f.without_calls('الفرع الرئيسي أعلى ربحًا.\n' + mark) == 'الفرع الرئيسي أعلى ربحًا.'
    assert not f.call_as_text('الربح < 5% من البيع')


def test_a_spending_is_never_taken_off_the_balance_twice():
    import json
    from app.domain.services import sara_forms as f
    read = [{'role': 'system', 'content': json.dumps([{'id': 'a' * 8, 'name': 'الكاش', 'balance': 600, 'currency': 'SAR'},
                                                      {'id': 'b' * 8, 'name': 'الراجحي', 'balance': 4200, 'currency': 'SAR'}], ensure_ascii=False)},
            {'role': 'user', 'content': 'سجل مصروف 50 غداء من الكاش'}, {'role': 'user', 'content': 'كم صار الكاش'}]
    q = 'كم صار الكاش'
    assert f.only_current(q, 'رصيد الكاش الحالي **600 ريال سعودي**.\n\nلو صرفت 50 ريال للغداء يصير **550 ريال سعودي**.', read) == 'رصيد الكاش الحالي **600 ريال سعودي**.'
    assert '600' in f.only_current(q, 'الكاش صار 550 ريال سعودي.', read) and '550' not in f.only_current(q, 'الكاش صار 550 ريال سعودي.', read)
    fine = 'الكاش الآن 600 ريال سعودي، كان 650 وصرفت منه 50.'
    assert f.only_current(q, fine, read) == fine
    assert f.only_current('كم أصرف في اليوم', 'اصرف 550.', read) == 'اصرف 550.'
