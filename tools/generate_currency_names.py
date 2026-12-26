#!/usr/bin/env python3
"""The app's own currency names (currency_formatter.dart) for the server, so
Sara and the Falcon write a currency exactly as every screen does."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
text = (root / 'lib/core/utils/currency_formatter.dart').read_text(encoding='utf-8')


def names(mark: str) -> dict:
    at = text.index(mark)
    body = text[text.rindex('{', 0, at):text.index('};', at)]
    return dict(re.findall(r"""'([A-Z_]+)':\s*['"]([^'"]+)['"]""", body))


out = {'ar': names("'SYP': 'ليرة سورية جديدة'"), 'en': names("'SYP': 'New Syrian Pound'")}
(root / 'backend/app/domain/services/currency_names.json').write_text(
    json.dumps(out, ensure_ascii=False, indent=0, sort_keys=True) + '\n', encoding='utf-8')
print({k: len(v) for k, v in out.items()})
