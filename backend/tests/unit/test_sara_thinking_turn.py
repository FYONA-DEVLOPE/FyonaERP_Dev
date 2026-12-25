"""Monitoring #86 (25-12): «The reasoning_content in the thinking mode must
be passed back to the API». A turn that began without thought (a greeting)
and was sent back for correction looked like a form on its next step, so
thinking was switched on over an assistant message that had no reasoning."""
from app.domain.services.sara_model import options, thought_missing


def _mode(o):
    return o['extra_body']['thinking']['type']


def test_greeting_sent_back_for_correction_finishes_without_thinking():
    messages = [{'role': 'system', 'content': 'p'}, {'role': 'user', 'content': 'السلام عليكم'}]
    assert _mode(options('السلام عليكم', messages)) == 'disabled'
    # her plain reply (no reasoning: the step ran without thought) + the correction
    messages += [{'role': 'assistant', 'content': 'وعليكم السلام. كيف أقدر أساعدك؟'},
                 {'role': 'system', 'content': 'correction'}]
    assert thought_missing(messages)
    assert _mode(options('السلام عليكم', messages)) == 'disabled'   # was 'enabled' -> 400


def test_tool_call_made_without_thinking_keeps_the_turn_without_it():
    messages = [{'role': 'system', 'content': 'p'}, {'role': 'user', 'content': 'كم رصيدي 5؟'},
                {'role': 'assistant', 'content': '', 'tool_calls': [{'id': 'c1'}]},
                {'role': 'tool', 'tool_call_id': 'c1', 'content': '{}'}]
    assert _mode(options('كم رصيدي 5؟', messages)) == 'disabled'


def test_thinking_stays_on_when_the_reasoning_came_back():
    # an earlier turn's plain history has no reasoning and never needed it
    messages = [{'role': 'system', 'content': 'p'},
                {'role': 'user', 'content': 'أهلا'}, {'role': 'assistant', 'content': 'كم المبلغ؟'},
                {'role': 'user', 'content': '500'}]
    assert _mode(options('500', messages)) == 'enabled'
    messages += [{'role': 'assistant', 'content': '', 'reasoning_content': 'r', 'tool_calls': [{'id': 'c1'}]},
                 {'role': 'tool', 'tool_call_id': 'c1', 'content': '{}'}]
    assert not thought_missing(messages)
    o = options('500', messages)
    assert _mode(o) == 'enabled' and o['reasoning_effort'] == 'medium'
