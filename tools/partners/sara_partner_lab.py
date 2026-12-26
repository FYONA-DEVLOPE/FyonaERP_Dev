"""Many live questions to the marketers' Sara on the DEVELOPMENT copy.

  python3 tools/partners/sara_partner_lab.py FILE.txt OUT.jsonl [workers]

Lines as in sara_lab.py: question ## must hold ## must not hold; a blank line
starts a new conversation. Two temporary marketers are made and removed.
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

import json  # noqa: E402
import re  # noqa: E402
import secrets  # noqa: E402
import time  # noqa: E402
from concurrent.futures import ThreadPoolExecutor  # noqa: E402

import httpx  # noqa: E402

import e2e_live as E  # noqa: E402
import e2e_sara_live as S  # noqa: E402

BAD = re.compile(r"HTTP \d{3}|exchangerate|2dec|DeepSeek|OpenAI|\bAPI\b|undefined|ما قدرت أجاوب", re.I)


def main() -> int:
    path, out = sys.argv[1], sys.argv[2]
    workers = int(sys.argv[3]) if len(sys.argv) > 3 else 5
    lang = os.environ.get("SARA_LANG", "ar")
    blocks = [b for b in ([x for x in t.splitlines() if x.strip()] for t in re.split(r"\n\s*\n", open(path, encoding="utf-8").read())) if b]
    import lab_budget
    lab_budget.spend(sum(map(len, blocks)))
    c = httpx.Client(timeout=90)
    run = secrets.token_hex(2)
    # The app allows 40 questions an hour to one marketer: enough of them.
    people = [S.marketer(c, run, n) for n in ("سالم", "خالد", "ماجد", "فهد", "يحيى", "عمر", "طارق", "نبيل")]
    try:
        def talk(nb):
            n, block = nb
            pid, code, H = people[n % len(people)]
            history, got = [], []
            for line in block:
                q, want, no = ([x.strip() for x in line.split("##")] + ["", ""])[:3]
                t0 = time.time()
                r = c.post(f"{E.USERS}/partners/sara/chat", headers=H, json={"message": q, "history": history[-8:], "language": lang})
                o = E.data(r) if r.status_code == 200 else {"text": f"HTTP {r.status_code} {r.text[:120]}", "diagram": None}
                blob = o["text"] + "\n" + json.dumps(o.get("diagram"), ensure_ascii=False)
                if lang == "en":    # the keys that choose a picture stay Arabic
                    blob = re.sub(r'"(?:spot|shot)": "[^"]*"', "", blob)
                why = []
                if want and not re.search(want, blob, re.I | re.S): why.append("missing " + want)
                if no and re.search(no, blob, re.I | re.S): why.append("has " + no)
                if m := BAD.search(blob): why.append("bad word " + m[0])
                if any(p[1] in blob for p in people if p[1] != code): why.append("another marketer's code")
                got.append({"n": n, "q": q, "a": blob, "ops": [], "reads": None, "why": why, "s": round(time.time() - t0, 1)})
                history += [{"role": "user", "text": q}, {"role": "assistant", "text": o["text"]}]
            return got
        t0 = time.time()
        with ThreadPoolExecutor(workers) as pool:
            done = [x for b in pool.map(talk, enumerate(blocks)) for x in b]
    finally:
        for pid, _, _ in people:
            for t in ("partner_notifications", "partner_devices"):
                E.sql(f"DELETE FROM {t} WHERE partner_id='{pid}'")
            E.sql(f"DELETE FROM partners WHERE id='{pid}'")
    with open(out, "w", encoding="utf-8") as f:
        f.writelines(json.dumps(x, ensure_ascii=False) + "\n" for x in done)
    bad = [x for x in done if x["why"]]
    print(f"{len(done)} questions, {len(bad)} to look at, {time.time() - t0:.0f}s, slowest {max(x['s'] for x in done)}s")
    for x in bad:
        print("✗", x["n"], x["q"][:90], "|", "; ".join(x["why"])[:140], "|", x["a"][:300].replace("\n", " ⏎ "))
    return 0


if __name__ == "__main__":
    sys.exit(main())
