"""The app's own help for its buttons, for Sara's «how / where» answers.

The entries are the ones the app itself shows on a long press, exported by
tools/generate_help_index.py. Only the few that fit the question are given to
her, so she names real buttons and real steps and never makes one up.
"""
from __future__ import annotations

import json
import math
import re
from functools import lru_cache
from pathlib import Path

_FILE = Path(__file__).resolve().parents[1] / "data" / "help_index.json"
_HOW = re.compile(r"كيف|وين|أين|اين|فين|شلون|طريق[ةه]|من وين|ازاي|إزاي|\bhow\b|\bwhere\b|steps", re.I)
_STOP = {"كيف", "وين", "اين", "فين", "شلون", "طريقه", "اسوي", "سوي", "اعمل", "اقدر", "ابغي", "ابي", "علي", "الي", "في", "من", "عن", "مع", "هذا",
         "هل", "انا", "لي", "عندي", "القي", "الاقي", "اللي", "التطبيق", "تطبيق", "جديد", "how", "where", "do", "the", "to", "can", "my", "is", "in", "of", "an", "it"}


def _root(word: str) -> str:
    """A rough consonant skeleton: طباعة / أطبع / تطبع → طبع."""
    if re.fullmatch(r"[a-z0-9]+", word):
        return re.sub(r"(ing|es|s|ed)$", "", word) if len(word) > 4 else word
    w = re.sub(r"^(?:وال|بال|لل|ال)", "", word) if len(word) > 4 else word
    w = re.sub(r"(?:ات|ين|ون|ها|ه|ي)$", "", w) if len(w) > 3 else w
    if len(w) > 3:
        w = re.sub(r"^[اتين]", "", w)
    short = re.sub(r"[اوي]", "", w)
    return short if len(short) >= 2 else w


def _roots(text: str) -> set:
    t = re.sub(r"[\u064b-\u0652\u0640]", "", str(text or "").lower())
    t = re.sub(r"[إأآ]", "ا", t).replace("ة", "ه").replace("ى", "ي").replace("ئ", "ي").replace("ؤ", "و")
    words = [w for w in re.findall(r"[ء-ي]+|[a-z0-9]+", t) if w not in _STOP and len(w) > 1]
    # «ببصمة», «بباركود»: the joined letter is not part of the word.
    words += [w[1:] for w in words if len(w) > 4 and w[0] in "بلك"]
    return {_root(w) for w in words}


@lru_cache(maxsize=1)
def _index():
    rows = json.loads(_FILE.read_text(encoding="utf-8"))
    ready, seen = [], {}
    for r in rows:
        title = _roots(r["ar"]) | _roots(r["en"])
        body = _roots(" ".join([r["say"], *r["how"], r["say_en"], *r["how_en"]])) - title
        ready.append((r, title, body))
        for w in title | body:
            seen[w] = seen.get(w, 0) + 1
    return ready, {w: math.log(1 + len(rows) / n) for w, n in seen.items()}


def find(question: str, side: str, limit: int = 7) -> list:
    """Entries of [side] ('p' personal, 'b' business) that fit the question."""
    asked = _roots(question)
    if not asked:
        return []
    ready, weight = _index()
    scored = []
    for r, title, body in ready:
        if r["s"] and r["s"] != side:
            continue
        hit = sum(weight[w] * 2.5 for w in asked & title) + sum(weight[w] for w in asked & body)
        if hit:
            scored.append((hit / (1 + .06 * len(title)) + (.5 if r["how"] else 0), r))
    scored.sort(key=lambda x: -x[0])
    out, names = [], set()
    for score, r in scored:
        if len(out) >= limit or score < scored[0][0] * .4:
            break
        if (r["ar"], r["say"]) not in names:
            names.add((r["ar"], r["say"]))
            out.append(r)
    return out


def note(question: str, side: str, lang: str = "ar") -> str:
    """A line for the prompt when he asks how or where; '' otherwise."""
    if not _HOW.search(question or ""):
        return ""
    en = lang == "en"
    rows = find(question, side)
    if not rows:
        return ""
    page = lambda r: f" ({'page' if en else 'في'} {r['at'].split('|')[en]})" if r.get("at") else ""
    lines = [f"- «{r['en'] or r['ar'] if en else r['ar']}»{page(r)}: {r['say_en'] if en else r['say']}"
             + (" " + " ← ".join(r["how_en"] if en else r["how"]) if r["how"] else "") for r in rows]
    lead = ("\nThe app's own help for its buttons near this question. Use what fits, with the button names exactly as written, and ignore the rest; "
            "if a button's name or place is not written here or above, describe the page only and never invent a name:\n" if en else
            "\nشرح التطبيق نفسه لأزراره القريبة من هذا السؤال. خذي المناسب بأسماء الأزرار كما هي مكتوبة واتركي الباقي؛ "
            "وإذا لم يكن اسم الزر أو مكانه مكتوبًا هنا أو أعلاه فاذكري الصفحة فقط ولا تخترعي اسم زر:\n")
    return lead + "\n".join(lines)
