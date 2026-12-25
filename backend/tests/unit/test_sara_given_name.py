"""Only the given name reaches Sara's provider (owner 25-12)."""
from app.api.v1.ai import _given_name


def test_only_the_given_name_is_kept():
    assert _given_name("أحمد علي محمد الصلاحي") == "أحمد"
    assert _given_name("  عبد الله سالم ") == "عبد الله"
    assert _given_name("Abu Bakr Salem") == "Abu Bakr"
    assert _given_name("Sara Smith") == "Sara"
    assert _given_name(None) == ""
    assert _given_name("   ") == ""
    assert len(_given_name("x" * 200)) == 40
