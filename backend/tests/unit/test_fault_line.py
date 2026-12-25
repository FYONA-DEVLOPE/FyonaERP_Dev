"""Owner 25-12: the monitor showed «0 affected» for a server fault he met
himself, and raised an incident for his own maintenance switch. Every answer
of 500+ now leaves one line: a one-way mark of who met it, and whether it was
maintenance."""
import base64
import json

from app.core.asgi_layers import fault_line


def _bearer(sub):
    body = base64.urlsafe_b64encode(json.dumps({"sub": sub}).encode()).decode().rstrip("=")
    return ("Bearer h." + body + ".s").encode()


def _line(capsys):
    out = capsys.readouterr().out.strip().splitlines()
    assert len(out) == 1 and out[0].startswith("fyona_fault ")
    return json.loads(out[0][len("fyona_fault "):])


def test_fault_names_the_request_and_marks_the_person_without_naming_them(capsys):
    scope = {"type": "http", "method": "POST", "path": "/api/v1/business-sara/query",
             "headers": [(b"authorization", _bearer("3f0c-user-1"))]}
    fault_line(scope, 500)
    row = _line(capsys)
    assert row["m"] == "POST" and row["p"] == "/api/v1/business-sara/query" and row["s"] == 500 and row["maint"] == 0
    assert len(row["u"]) == 20 and "3f0c" not in json.dumps(row)
    fault_line(scope, 500)
    assert _line(capsys)["u"] == row["u"]                      # the same person, the same mark
    fault_line({**scope, "headers": [(b"authorization", _bearer("other"))]}, 500)
    assert _line(capsys)["u"] != row["u"]


def test_maintenance_refusal_is_said_to_be_maintenance(capsys):
    fault_line({"type": "http", "method": "GET", "path": "/api/v1/personal/exchange-rates", "headers": [],
                "fyona_maintenance": True}, 503)
    row = _line(capsys)
    assert row["maint"] == 1 and row["u"] == "" and row["s"] == 503


def test_maintenance_guard_marks_the_request():
    from app.api.deps import _under_maintenance

    class R:
        scope = {}
    e = _under_maintenance(R, "القسم الشخصي تحت الصيانة حالياً")
    assert e.status_code == 503 and R.scope["fyona_maintenance"] is True
