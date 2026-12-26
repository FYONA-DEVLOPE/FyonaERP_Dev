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
