#!/usr/bin/env python3
"""The app's own button help (lib/core/help/catalog) as data for Sara, so a
«how / where» answer names the real buttons and steps.

  python3 tools/generate_help_index.py
"""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "backend/app/domain/data/help_index.json"
SECTIONS = {"personal": "p", "business": "b", "operations": "b", "settings": "", "backup": "", "gaps": "", "common": ""}
STR = r"'((?:[^'\\]|\\.)*)'"


def _strings(text: str) -> list:
    return [s.replace("\\'", "'") for s in re.findall(STR, text)]


def _field(body: str, name: str) -> str:
    m = re.search(rf"\n    {name}:\s*((?:{STR}\s*)+),", body)
    return "".join(_strings(m[1])) if m else ""


PAGES = {
    "/personal/banks": "البنوك|Banks", "/personal/all-banks-report": "البنوك|Banks", "/personal/bank-statement": "كشف حساب البنك|Bank statement",
    "/personal/budget": "الميزانية|Budget", "/personal/debts": "الديون|Debts", "/personal/savings": "الأهداف|Goals", "/personal/savings-detail": "الهدف|The goal",
    "/personal/transactions": "المعاملات|Transactions", "/personal/recurring": "المتكررة في المعاملات|Recurring in Transactions",
    "/personal/reports": "التقارير|Reports", "/personal/backup": "النسخ الاحتياطي|Backup", "/personal/transfer": "التحويل|Transfer",
    "/personal/merchant-accounts": "حسابات التجار|Merchant accounts", "/personal/receipt-design": "تخصيص الإيصال|Receipt design",
    "/personal/categories": "التصنيفات|Categories", "/personal": "الرئيسية|Home",
    "/employees": "الموظفين|Employees", "/reports": "التقارير|Reports", "/sales/add": "فاتورة بيع|Sale invoice", "/sales": "الفواتير|Invoices",
    "/subscription": "الاشتراك|Subscription", "/business/backup": "النسخ الاحتياطي|Backup", "/invoices/design": "تخصيص الفواتير|Invoice design",
    "/branches": "الفروع|Branches", "/inventory/product": "صفحة المنتج|The product's page", "/inventory/falcon": "تحليل الصقر|Falcon analysis",
    "/inventory": "المخزون|Inventory", "/customers/detail": "صفحة العميل|The customer's page", "/customers": "العملاء|Customers",
    "/suppliers": "الموردين|Suppliers", "/debts": "الديون|Debts", "/reconciliation": "المطابقة|Reconciliation", "/returns": "المرتجعات|Returns",
    "/settings/currencies": "تخصيص العملات|Currencies", "/notifications": "الإشعارات|Notifications", "/purchases": "فاتورة شراء|Purchase invoice",
}


def _page(body: str, consts: dict) -> str:
    m = re.search(r"\n    scopes:\s*(.*?),\n", body, re.S)
    if not m:
        return ""
    routes = re.findall(r"'(/[^']*)'", m[1])
    for name in re.findall(r"_k\w+", m[1]):
        routes += consts.get(name, [])
    for route in routes:
        for at in sorted(PAGES, key=len, reverse=True):
            if route == at or route.startswith(at + "/"):
                return PAGES[at]
    return ""


def _list(body: str, name: str) -> list:
    m = re.search(rf"\n    {name}:\s*(?:const )?\[(.*?)\],\n", body, re.S)
    return _strings(m[1]) if m else []


def main() -> None:
    ar, en = (json.loads((ROOT / f"assets/l10n/app_{x}.arb").read_text(encoding="utf-8")) for x in ("ar", "en"))
    out, missed = [], 0
    for name, side in SECTIONS.items():
        text = (ROOT / f"lib/core/help/catalog/help_catalog_{name}.dart").read_text(encoding="utf-8")
        consts = {n: re.findall(r"'(/[^']*)'", v) for n, v in re.findall(r"const (_k\w+) = (\[.*?\]);", text, re.S)}
        for body in re.split(r"\n  (?:const )?HelpEntry\(", text)[1:]:
            keys, texts = _list(body, "keys"), _list(body, "texts")
            title = _field(body, "arTitle") or next((ar[k] for k in keys if isinstance(ar.get(k), str)), "") or next(iter(texts), "")
            other = _field(body, "enTitle") or next((en[k] for k in keys if isinstance(en.get(k), str)), "") or (texts[1] if len(texts) > 1 else "")
            say = _field(body, "ar")
            if not title or not say:
                missed += 1
                continue
            out.append({"s": side, "ar": title, "en": other, "say": say, "say_en": _field(body, "en"),
                        "how": _list(body, "arHow"), "how_en": _list(body, "enHow"),
                        "at": _page(body, consts)})
    OUT.write_text("[\n" + ",\n".join(json.dumps(x, ensure_ascii=False) for x in out) + "\n]\n", encoding="utf-8")
    print(len(out), "entries,", missed, "without a name,", OUT.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
