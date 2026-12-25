"""Sara's real pictures of the app (owner 25-12b)."""
import json
import os

import pytest

from app.domain.services import sara_forms, sara_presentation, sara_shots

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))


@pytest.fixture
def level():
    token = sara_presentation._rich.set(0)
    yield sara_presentation._rich.set
    sara_presentation._rich.reset(token)


def test_every_name_has_its_picture_in_the_right_app():
    for folder, mine in (('assets/sara_shots', lambda s: s != 'partners'), ('partners_app/assets/sara_shots', lambda s: s == 'partners')):
        with open(os.path.join(ROOT, folder, 'shots.json'), encoding='utf-8') as f:
            app = json.load(f)
        assert app == {k: v for k, v in sara_shots.catalog().items() if mine(v['section'])}
        inside = {n for n in os.listdir(os.path.join(ROOT, folder)) if n.endswith('.webp')}
        if 'partners_app' in folder:
            assert {f'{k}.webp' for k in app} == inside
        else:                                       # the users' app loads them from here, both languages
            assert not inside
            served = set(os.listdir(sara_shots.PICTURES))
            assert all(len(v['files']) == 2 and set(v['files']) <= served for v in app.values())
        for k, v in app.items():
            assert v['spots'], k
            for name, (x, y, w, h) in v['spots'].items():
                assert x >= 0 and y >= 0 and w > 8 and h > 8 and x + w <= v['w'] + 1 and y + h <= v['h'] + 1, (k, name)


REPLY = ('افتح فاتورة البيع:\n:::screen فاتورة بيع\n| home | فاتورة بيع | اضغط «فاتورة بيع» |\n'
         '| sale | زر مخترع | خطوة بلا صورة |\n| d_sale | إصدار الفاتورة | أصدر الفاتورة |\n:::\nبالتوفيق')


def test_phone_computer_and_older_apps(level):
    level(3)
    phone = sara_presentation.present(REPLY, 'ar', 'business')
    assert '| home | فاتورة بيع |' in phone and 'مخترع' not in phone and 'd_sale' not in phone
    assert '| - | - | خطوة بلا صورة |' in phone
    level(4)
    pc = sara_presentation.present(REPLY, 'ar', 'business')
    assert '| d_sale | إصدار الفاتورة |' in pc and '| home |' not in pc
    for old in (0, 1, 2):
        level(old)
        text = sara_presentation.present(REPLY, 'ar', 'business')
        assert ':::' not in text and '| home' not in text and '1. اضغط «فاتورة بيع»' in text and 'بالتوفيق' in text
    level(3)                                       # Personal never shows a Business page
    assert ':::' not in sara_presentation.present(REPLY, 'ar', 'personal')


def test_an_open_block_and_plain_text_survive(level):
    level(3)
    assert sara_presentation.present('كلام عادي', 'ar', 'business') == 'كلام عادي'
    assert '| home | العملاء |' in sara_presentation.present(':::screen\n| home | العملاء | افتح |', 'ar', 'business')


def test_the_prompt_offers_only_what_this_app_holds(level):
    level(2)
    assert ':::screen' not in sara_forms.prompt('business', 'ar')
    level(3)
    p = sara_forms.prompt('business', 'ar')
    assert ':::screen' in p and 'إضافة منتجات البيع' in p and 'd_home' not in p and 'p_home' not in p
    assert 'p_home' in sara_forms.prompt('personal', 'en')
    level(4)
    assert 'd_sale' in sara_forms.prompt('business', 'ar')
    assert ':::screen' not in sara_forms.prompt('personal', 'ar')
