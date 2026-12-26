#!/usr/bin/env python3
"""The English name of every short Arabic label of both apps, for Sara's
English answers: she knows the buttons by their Arabic names.

  python3 tools/generate_button_names.py
"""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "backend/app/domain/data/button_names.json"


def dart_table(text: str, name: str) -> dict:
    body = text[text.index(f"const {name} = "):]
    body = body[:body.index("\n};")]
    return {k: v.replace("\\'", "'") for k, v in re.findall(r"'(\w+)':\s*'((?:[^'\\]|\\.)*)'", body)}


def main() -> None:
    out: dict = {}
    ar, en = (json.loads((ROOT / f"assets/l10n/app_{x}.arb").read_text(encoding="utf-8")) for x in ("ar", "en"))
    l10n = (ROOT / "partners_app/lib/core/l10n.dart").read_text(encoding="utf-8")
    # The marketers' own app last: its names win.
    for a, e in ((ar, en), (dart_table(l10n, "_ar"), dart_table(l10n, "_en"))):
        for key, value in a.items():
            other = e.get(key)
            if (isinstance(value, str) and isinstance(other, str) and 1 < len(value.strip()) <= 36 and other.strip()
                    and re.search("[ء-ي]", value) and not re.search(r"[{}\n]", value + other) and not re.search("[ء-ي]", other)):
                out[value.strip()] = other.strip()
    OUT.write_text(json.dumps(dict(sorted(out.items())), ensure_ascii=False, indent=0) + "\n", encoding="utf-8")
    print(len(out), OUT.stat().st_size)


if __name__ == "__main__":
    main()
