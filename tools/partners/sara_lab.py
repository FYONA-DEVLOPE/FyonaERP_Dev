"""Many live questions to Sara on the DEVELOPMENT copy, at once.

  python3 tools/partners/sara_lab.py FILE.txt [OUT.jsonl] [section] [workers]

One conversation a block (blank line between); one message a line:
  message ## regex the answer must hold ## regex it must not hold ## operation
`operation` = regex on "METHOD path body" / "tool params" of what she
prepared; `-` = nothing may be prepared; empty = not checked. The phone is
simulated with e2e_sara_users_live's ledgers. Nothing is written anywhere.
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

import contextlib  # noqa: E402
import io  # noqa: E402
import json  # noqa: E402
import re  # noqa: E402
import time  # noqa: E402
from concurrent.futures import ThreadPoolExecutor  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
import e2e_sara_users_live as U  # noqa: E402

BAD = re.compile(r"HTTP \d{3}|تعذر الاتصال بخدمة|حدث خطأ|get_\w+|app_read|prepare_operation|device_call|exchangerate|2dec|"
                 r"DeepSeek|OpenAI|\bAPI\b|undefined|None\b|null\b", re.I)


def ops(turn) -> list[str]:
    out = []
    for p in turn["pending"]:
        q = p.get("params") or {}
        call = q.get("device_call")
        out.append(f"{call['method']} {call['path']} {json.dumps(call.get('body') or {}, ensure_ascii=False)}" if call
                   else f"{p.get('tool')} {json.dumps(q, ensure_ascii=False)}")
    return out


def main() -> int:
    path, out = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else sys.argv[1] + ".out"
    section = sys.argv[3] if len(sys.argv) > 3 else "business"
    workers = int(sys.argv[4]) if len(sys.argv) > 4 else 6
    lang = os.environ.get("SARA_LANG", "ar")
    blocks = [[x for x in b.splitlines() if x.strip() and not x.startswith("//")]
              for b in re.split(r"\n\s*\n", open(path, encoding="utf-8").read())]
    blocks = [b for b in blocks if b]
    rows = E.sql("SELECT u.id, u.organization_id FROM users u WHERE u.role='owner' AND u.status='active' "
                 "AND (u.tokens_valid_after IS NULL OR u.tokens_valid_after < now() - interval '1 minute') "
                 "AND EXISTS (SELECT 1 FROM user_sessions us WHERE us.user_id=u.id AND us.is_active) "
                 "ORDER BY u.created_at DESC LIMIT 40")
    owners = []
    with httpx.Client(timeout=60) as c:
        for user_id, org_id in rows:
            H = {"Authorization": "Bearer " + E.user_token(user_id, org_id)}
            r = c.get(f"{E.USERS}/business-sara/workspace", headers=H) if False else c.post(
                f"{E.USERS}/business-sara/query", headers={**H, "x-fyona-device-sara": "1"},
                json={"query": "كم رصيد الصندوق؟", "account_type": "business", "language": "ar", "device_routes": U.B_ROUTES})
            if r.status_code == 200 and (E.data(r) or {}).get("device_calls"):
                owners.append(H)
            if len(owners) >= 4:
                break
    if not owners:
        print("no development owner"); return 1

    def talk(n_block):
        n, block = n_block
        got = []
        with httpx.Client(timeout=200) as c:
            chat = U.Chat(c, owners[n % len(owners)], section, lang=lang)
            for line in block:
                q, want, no, op = ([x.strip() for x in line.split("##")] + ["", "", ""])[:4]
                t0 = time.time()
                try:
                    turn = chat.say(q)
                except Exception as e:  # noqa: BLE001
                    turn = {"text": f"HTTP 000 {type(e).__name__}", "pending": [], "raw": {}}
                did, text, why = ops(turn), turn["text"], []
                if want and not re.search(want, text, re.I | re.S): why.append("missing " + want)
                if no and re.search(no, text, re.I | re.S): why.append("has " + no)
                if op == "-" and did: why.append("prepared something")
                elif op and op != "-" and not any(re.search(op, d, re.I | re.S) for d in did): why.append("no operation " + op)
                if m := BAD.search(text): why.append("bad word " + m[0])
                if not text.strip() and not did: why.append("empty")
                got.append({"n": n, "q": q, "a": text, "ops": did, "why": why, "s": round(time.time() - t0, 1),
                            "buttons": [a.get("label") for a in (turn["raw"].get("actions") or []) if isinstance(a, dict)]})
        return got

    t0 = time.time()
    with contextlib.redirect_stdout(io.StringIO()):
        with ThreadPoolExecutor(workers) as pool:
            done = [x for b in pool.map(talk, enumerate(blocks)) for x in b]
    with open(out, "w", encoding="utf-8") as f:
        for x in done:
            f.write(json.dumps(x, ensure_ascii=False) + "\n")
    bad = [x for x in done if x["why"]]
    print(f"{len(done)} questions, {len(bad)} to look at, {time.time() - t0:.0f}s, slowest {max(x['s'] for x in done)}s")
    for x in bad:
        print("✗", x["n"], x["q"][:90], "|", "; ".join(x["why"])[:140], "|", x["a"][:160].replace("\n", " ⏎ "), "|", str(x["ops"])[:200])
    return 0


if __name__ == "__main__":
    sys.exit(main())
