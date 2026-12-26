"""The phone of a test user: a small ledger that really changes when Sara's
operation is confirmed, and refuses what the app refuses (an unknown id, a
sale above the stock, a withdrawal above the balance, a missing field)."""
from __future__ import annotations

import re
import uuid


class Refused(Exception):
    pass


def f(v, name="amount"):
    try:
        return round(float(str(v).replace(",", "")), 4)
    except (TypeError, ValueError):
        raise Refused(f"{name} is not a number: {v!r}")


def need(b, *keys):
    for k in keys:
        if b.get(k) in (None, "", []):
            raise Refused(f"missing {k}")


def new():
    return str(uuid.uuid4())


class Business:
    ROUTES = [x.strip() for x in """
GET /customers|GET /customers/{id}|DELETE /customers/{id}|POST /customers|PUT /customers/{id}|GET /customers/{id}/balance|POST /customers/{id}/payments
GET /suppliers|GET /suppliers/{id}|DELETE /suppliers/{id}|POST /suppliers|PUT /suppliers/{id}|GET /suppliers/{id}/balance|POST /suppliers/{id}/payments
GET /invoices|GET /invoices/{id}|POST /invoices/issue-sale|POST /invoices/issue-purchase|POST /invoices/{id}/returns
GET /returns|GET /returns/{kind}/{id}|GET /business/payment-options
GET /products|GET /products/resolve-barcode|GET /products/{id}|POST /products|PUT /products/{id}|DELETE /products/{id}
GET /products/{id}/units|POST /products/{id}/units|DELETE /products/units/{id}|POST /products/{id}/barcodes
DELETE /products/barcodes/{id}|GET /products/{id}/prices|PUT /products/{id}/prices|GET /products/{id}/lots
GET /products/{id}/stats|GET /inventory/movements/product/{id}|POST /inventory/adjust|PUT /inventory/warehouse-settings
GET /categories|POST /categories|PUT /categories/{id}|DELETE /categories/{id}
GET /banking/accounts|GET /banking/accounts/{id}|GET /banking/accounts/{id}/transactions|POST /banking/accounts
PUT /banking/accounts/{id}|DELETE /banking/accounts/{id}|POST /banking/accounts/{id}/deposit
POST /banking/accounts/{id}/withdraw|POST /banking/transfer|GET /expenses|POST /expenses|GET /business/transactions
GET /business/transactions/{type}/{id}|GET /reconciliation/accounts|GET /reconciliation|POST /reconciliation/bank/check
GET /business-reports/home|GET /business-reports/sales-purchases|GET /business-reports/money|GET /business-reports/inventory
GET /business-reports/debts|GET /business-reports/overview|GET /employees|POST /employees|PUT /employees/{id}
DELETE /employees/{id}|GET /employees/{id}/salary|POST /employees/{id}/salary|GET /employees/{id}/debts
POST /employees/{id}/debts|GET /business/project-settings|PUT /business/project-settings|GET /business/exchange-rate
GET /business/enabled-currencies""".replace("\n", "|").split("|") if x.strip()]

    def __init__(self):
        a = lambda n, c, b, t="checking": {"id": new(), "bank_name": n, "name": n, "account_name": n, "currency": c,
                                           "balance": b, "account_type": t, "is_cash": t == "cash"}
        self.accounts = [a("الصندوق", "SAR", 3150.0, "cash"), a("الراجحي", "SAR", 12800.0), a("الكريمي", "YER_OLD", 540000.0),
                         a("جيب", "USD", 900.0)]
        p = lambda n, u, s, m, price, cost, cat=None, exp=None, code=None: {
            "id": new(), "name": n, "unit": u, "stock": s, "min_stock": m, "price": price, "cost_price": cost,
            "category_id": cat, "expiry_date": exp, "barcode": code, "is_service": False}
        self.categories = [{"id": new(), "name": n} for n in ("مواد غذائية", "مشروبات", "منظفات")]
        f1, f2, f3 = (c["id"] for c in self.categories)
        self.products = [p("أرز بسمتي 5 كجم", "كيس", 4, 10, 38.0, 31.0, f1, None, "6281000000011"),
                         p("زيت دوار الشمس 1.5 لتر", "حبة", 60, 12, 17.0, 15.5, f1), p("حليب طويل الأجل", "حبة", 140, 24, 6.0, 4.8, f2, "2027-01-10"),
                         p("سكر 2 كجم", "كيس", 35, 10, 11.0, 8.9, f1), p("بيبسي 330 مل", "حبة", 96, 48, 2.5, 1.9, f2),
                         p("صابون لوكس", "حبة", 0, 12, 4.0, 2.75, f3), p("شاي ليبتون 100 كيس", "علبة", 18, 6, 14.5, 11.25, f2)]
        c = lambda n, ph, b: {"id": new(), "name": n, "phone": ph, "balance": b, "currency": "SAR"}
        self.customers = [c("مطعم الريان", "0551112233", 1850.0), c("أبو فهد", None, 320.0), c("محمد أحمد", "0550001111", 0.0),
                          c("محمد سالم", "0550002222", 75.0)]
        self.suppliers = [c("مؤسسة النخبة للتموين", "0560001122", 4200.0), c("شركة البركة", None, 0.0)]
        self.employees = [{"id": new(), "full_name": "ياسر علي", "salary": 1800.0, "salary_currency": "SAR", "phone": "0570001111", "advance": 200.0, "paid_this_month": 0.0},
                          {"id": new(), "full_name": "سعيد", "salary": 1500.0, "salary_currency": "SAR", "phone": None, "advance": 0.0, "paid_this_month": 1500.0}]
        self.enabled = ["SAR", "USD", "YER_OLD"]
        r, m = self.products[0], self.products[2]
        self.invoices = [{"id": new(), "invoice_number": "INV-1042", "invoice_type": "sale", "party_name": "مطعم الريان", "currency": "SAR",
                          "total": 190.0, "paid": 100.0, "remaining": 90.0, "status": "partial", "date": "2026-12-24",
                          "items": [{"id": new(), "product_id": r["id"], "description": r["name"], "quantity": 5, "unit_price": 38.0}]},
                         {"id": new(), "invoice_number": "INV-1043", "invoice_type": "sale", "party_name": "نقدي", "currency": "SAR",
                          "total": 60.0, "paid": 60.0, "remaining": 0.0, "status": "paid", "date": "2026-12-25",
                          "items": [{"id": new(), "product_id": m["id"], "description": m["name"], "quantity": 10, "unit_price": 6.0}]},
                         {"id": new(), "invoice_number": "PUR-0311", "invoice_type": "purchase", "party_name": "مؤسسة النخبة للتموين", "currency": "SAR",
                          "total": 960.0, "paid": 0.0, "remaining": 960.0, "status": "unpaid", "date": "2026-12-20",
                          "items": [{"id": new(), "product_id": m["id"], "description": m["name"], "quantity": 200, "unit_price": 4.8}]}]
        self.expenses = [{"id": new(), "category": "إيجار", "amount": 1500.0, "currency": "SAR", "date": "2026-12-01", "description": "إيجار المحل"},
                         {"id": new(), "category": "كهرباء", "amount": 420.0, "currency": "SAR", "date": "2026-12-15"},
                         {"id": new(), "category": "نقل", "amount": 380.0, "currency": "SAR", "date": "2026-12-18"}]
        self.settings = {"enabled_currencies": self.enabled, "base_currency": "SAR"}

    def report(self):
        worth = sum(p["stock"] * p["cost_price"] for p in self.products)
        return {"currency": "SAR", "sales_total": "21400.00", "purchases_total": "16900.00", "expenses_total": "2300.00",
                "gross_profit": "4500.00", "net_profit": "2200.00", "invoices_count": 312,
                "receivables": f"{sum(c['balance'] for c in self.customers):.2f}", "payables": f"{sum(c['balance'] for c in self.suppliers):.2f}",
                "inventory_value": f"{worth:.2f}", "low_stock_count": sum(p["stock"] <= p["min_stock"] for p in self.products),
                "top_products": [{"name": "حليب طويل الأجل", "quantity": 410, "revenue": "2460.00", "profit": "492.00"},
                                 {"name": "أرز بسمتي 5 كجم", "quantity": 96, "revenue": "3648.00", "profit": "672.00"},
                                 {"name": "زيت دوار الشمس 1.5 لتر", "quantity": 22, "revenue": "374.00", "profit": "33.00"}]}

    def _by(self, rows, key):
        for r in rows:
            if r["id"] == key:
                return r
        raise Refused(f"unknown id {key}")

    def read(self, call):
        path, q = str(call.get("path") or "").split("?")[0].rstrip("/"), call.get("params") or {}
        parts = path.strip("/").split("/")
        search = str(q.get("search") or "").strip()
        def rows(xs, *keys):
            if not search:
                return xs
            return [x for x in xs if any(search in str(x.get(k) or "") for k in keys)]
        try:
            top = parts[0]
            if top in ("customers", "suppliers", "employees") and len(parts) > 1:
                return self.ok(self._by(getattr(self, top), parts[1]))
            if top == "customers": return self.ok({"items": rows(self.customers, "name", "phone")})
            if top == "suppliers": return self.ok({"items": rows(self.suppliers, "name", "phone")})
            if top == "employees": return self.ok(self.employees)
            if path == "/products/resolve-barcode":
                hit = [p for p in self.products if p["barcode"] and p["barcode"] == str(q.get("code"))]
                return self.ok(hit[0]) if hit else {"success": False, "error": "لا يوجد منتج بهذا الباركود"}
            if top == "products" and len(parts) > 1:
                p = self._by(self.products, parts[1])
                if parts[-1] == "stats":
                    t = next((x for x in self.report()["top_products"] if x["name"] == p["name"]), {"quantity": 0, "revenue": "0", "profit": "0"})
                    return self.ok({"sales_quantity": t["quantity"], "sales_total": t["revenue"], "profit": t["profit"], "stock": p["stock"]})
                if parts[-1] in ("units", "lots", "prices"):
                    return self.ok([{"currency": "SAR", "price": p["price"]}] if parts[-1] == "prices" else [])
                return self.ok(p)
            if top == "products":
                xs = rows(self.products, "name", "barcode")
                if q.get("stock_status") in ("low", "low_stock"): xs = [p for p in xs if 0 < p["stock"] <= p["min_stock"]]
                if q.get("stock_status") in ("out", "out_of_stock"): xs = [p for p in xs if p["stock"] <= 0]
                if q.get("category_id"): xs = [p for p in xs if p["category_id"] == q["category_id"]]
                return self.ok({"items": xs, "total": len(xs)})
            if top == "categories": return self.ok(self.categories)
            if top == "invoices" and len(parts) > 1: return self.ok(self._by(self.invoices, parts[1]))
            if top == "invoices":
                xs = [i for i in rows(self.invoices, "invoice_number", "party_name") if q.get("invoice_type") in (None, "", "all", i["invoice_type"])]
                return self.ok({"items": xs, "total": len(xs)})
            if top == "returns": return self.ok({"items": []})
            if path.startswith("/banking/accounts/") and parts[-1] == "transactions": return self.ok([])
            if path.startswith("/banking/accounts/"): return self.ok(self._by(self.accounts, parts[2]))
            if path in ("/banking/accounts", "/reconciliation/accounts", "/business/payment-options"): return self.ok(self.accounts)
            if path == "/expenses": return self.ok({"items": self.expenses, "total": sum(e["amount"] for e in self.expenses)})
            if path == "/business/transactions": return self.ok({"items": self.expenses})
            if path == "/business-reports/debts":
                return self.ok({"receivables": self.customers, "payables": self.suppliers})
            if path == "/business-reports/inventory": return self.ok({"products": self.products, "value": self.report()["inventory_value"]})
            if path == "/business-reports/money": return self.ok({"accounts": self.accounts, "in": "21400.00", "out": "19200.00", "currency": "SAR"})
            if top == "business-reports": return self.ok(self.report())
            if path == "/business/enabled-currencies": return self.ok({"enabled_branch_currencies": self.enabled})
            if path == "/business/project-settings": return self.ok(self.settings)
            if path == "/reconciliation": return self.ok({"items": []})
        except Refused as e:
            return {"success": False, "error": str(e)}
        return {"success": False, "error": "هذه القراءة غير متاحة على الجهاز."}

    @staticmethod
    def ok(d):
        return {"success": True, "data": d}

    def _acc(self, key, money=None):
        a = self._by(self.accounts, key)
        if money is not None and a["balance"] < money - 1e-9:
            raise Refused(f"balance of {a['name']} is {a['balance']}")
        return a

    def run(self, params):
        """A confirmed operation, as the app's own screens would do it."""
        call = params.get("device_call") or params
        verb, path, b = call["method"], call["path"].split("?")[0].rstrip("/"), call.get("body") or {}
        parts = path.strip("/").split("/")
        top, k = parts[0], parts[1] if len(parts) > 1 else None
        if top in ("customers", "suppliers"):
            rows = getattr(self, top)
            if verb == "POST" and not k:
                need(b, "name"); rows.append({"id": new(), "name": b["name"], "phone": b.get("phone"), "balance": 0.0, "currency": "SAR"})
            elif verb == "DELETE" and len(parts) == 2: rows.remove(self._by(rows, k))
            elif verb == "POST" and parts[-1] == "payments":
                need(b, "bank_account_id"); m, party = f(b.get("amount")), self._by(rows, k)
                if m <= 0 or m > party["balance"] + .01: raise Refused(f"{party['name']} owes {party['balance']}")
                a = self._acc(b["bank_account_id"], m if top == "suppliers" else None)
                if a["currency"] != "SAR": raise Refused("currency of the account")
                a["balance"] += m if top == "customers" else -m
                party["balance"] = round(party["balance"] - m, 2)
            elif verb == "PUT": self._by(rows, k).update({x: v for x, v in b.items() if x in ("name", "phone") and v})
            else: raise Refused(f"{verb} {path}")
        elif path == "/invoices/issue-sale" or path == "/invoices/issue-purchase":
            sale = path.endswith("sale")
            need(b, "items")
            if (key := b.get("customer_id" if sale else "supplier_id")): party = self._by(self.customers if sale else self.suppliers, key)
            else: party = None
            total = 0.0
            for i in b["items"]:
                q = f(i.get("quantity"), "quantity")
                if i.get("product_id"):
                    p = self._by(self.products, i["product_id"])
                    if sale and p["stock"] < q: raise Refused(f"stock of {p['name']} is {p['stock']}")
                    price = f(i.get("unit_price", i.get("price")) or (p["price"] if sale else p["cost_price"]))
                    p["stock"] += -q if sale else q
                else:
                    price = f(i.get("unit_price", i.get("price")))
                total += q * price
            d = f(b.get("discount_value") or 0)
            total -= total * d / 100 if str(b.get("discount_type")) in ("percent", "percentage") else d
            total += total * f(b.get("tax_rate") or 0) / 100
            paid = 0.0
            for x in b.get("payments") or []:
                m = f(x.get("amount"))
                a = self._acc(x.get("bank_account_id") or x.get("account_id"), None if sale else m)
                a["balance"] += m if sale else -m
                paid += m
            if paid > total + .01: raise Refused(f"paid {paid} above total {total}")
            if paid < total - .01:
                if not party: raise Refused("credit without a party")
                party["balance"] += total - paid
            self.last_total = round(total, 2)
        elif top == "invoices" and parts[-1] == "returns":
            inv = self._by(self.invoices, k)
            lines = b.get("lines") or b.get("items") or []
            if not lines: raise Refused("missing lines")
            for x in lines:
                it = next((i for i in inv["items"] if i["id"] == (x.get("item_id") or x.get("invoice_item_id") or x.get("id"))), None)
                if not it: raise Refused("unknown line")
                if f(x.get("quantity")) > it["quantity"]: raise Refused("more than sold")
        elif top == "products":
            if verb == "POST" and not k:
                need(b, "name"); price = f(b.get("price"), "price")
                self.products.append({"id": new(), "name": b["name"], "unit": b.get("unit") or "حبة", "stock": f(b.get("stock") or 0), "min_stock": f(b.get("min_stock") or 0),
                                      "price": price, "cost_price": f(b.get("cost_price") or 0), "category_id": b.get("category_id"), "expiry_date": b.get("expiry_date"), "barcode": b.get("barcode")})
            elif verb == "PUT" and len(parts) == 2:
                p = self._by(self.products, k)
                if not b: raise Refused("nothing to change")
                p.update({x: (f(v) if x in ("price", "cost_price", "min_stock") else v) for x, v in b.items() if v is not None and x in p})
            elif verb == "DELETE" and len(parts) == 2: self.products.remove(self._by(self.products, k))
            elif parts[-1] == "prices" and verb == "PUT":
                first = (b.get("prices") or [{}])[0]
                if first.get("price") is not None: self._by(self.products, k)["price"] = first["price"]
            elif parts[-1] in ("units", "barcodes", "prices"): self._by(self.products, k)
            else: raise Refused(f"{verb} {path}")
        elif path == "/inventory/adjust":
            need(b, "product_id", "mode"); p, n = self._by(self.products, b["product_id"]), f(b.get("amount"))
            m = b["mode"]
            if m not in ("increase", "decrease", "set", "add", "remove"): raise Refused(f"mode {m}")
            p["stock"] = n if m == "set" else p["stock"] + n if m in ("increase", "add") else p["stock"] - n
            if p["stock"] < 0: raise Refused("negative stock")
        elif top == "inventory": pass
        elif top == "categories":
            if verb == "POST": need(b, "name"); self.categories.append({"id": new(), "name": b["name"]})
            elif verb == "PUT": need(b, "name"); self._by(self.categories, k)["name"] = b["name"]
            else: self.categories.remove(self._by(self.categories, k))
        elif path == "/banking/transfer":
            m = f(b.get("amount")); s, t = self._acc(b.get("from_account_id"), m), self._acc(b.get("to_account_id"))
            if s is t: raise Refused("same account")
            s["balance"] -= m
            t["balance"] += m if s["currency"] == t["currency"] else f(b.get("to_amount") or m * float(b.get("exchange_rate") or 1))
        elif path == "/banking/accounts" and verb == "POST":
            need(b, "bank_name", "currency")
            if b["currency"] not in self.enabled: raise Refused(f"{b['currency']} is not enabled")
            self.accounts.append({"id": new(), "bank_name": b["bank_name"], "name": b["bank_name"], "currency": b["currency"], "balance": f(b.get("balance") or 0), "account_type": b.get("account_type") or "checking"})
        elif top == "banking" and len(parts) == 3:
            a = self._by(self.accounts, parts[2])
            if verb == "DELETE": self.accounts.remove(a)
            elif verb == "PUT": a.update({x: v for x, v in b.items() if v is not None}); a["name"] = a["bank_name"]
        elif top == "banking" and parts[-1] in ("deposit", "withdraw"):
            m = f(b.get("amount"))
            if m <= 0: raise Refused("amount")
            a = self._acc(parts[2], m if parts[-1] == "withdraw" else None)
            a["balance"] += m if parts[-1] == "deposit" else -m
        elif path == "/expenses":
            m = f(b.get("amount")); need(b, "category", "bank_account_id")
            self._acc(b["bank_account_id"], m)["balance"] -= m
            self.expenses.append({"id": new(), "category": b["category"], "amount": m, "currency": "SAR", "date": "2026-12-26", "description": b.get("description")})
        elif top == "employees":
            if verb == "POST" and not k:
                need(b, "full_name"); self.employees.append({"id": new(), "full_name": b["full_name"], "salary": f(b.get("salary") or 0), "salary_currency": b.get("salary_currency") or "SAR", "phone": b.get("phone"), "advance": 0.0, "paid_this_month": 0.0})
            else:
                e = self._by(self.employees, k)
                if verb == "DELETE": self.employees.remove(e)
                elif verb == "PUT": e.update({x: v for x, v in b.items() if v is not None})
                else:
                    m = f(b.get("amount")); need(b, "bank_account_id")
                    out = parts[-1] == "salary" or str(b.get("direction")) not in ("repay", "repayment", "in", "collect")
                    a = self._acc(b["bank_account_id"], m if out else None); a["balance"] += -m if out else m
                    if parts[-1] == "salary": e["paid_this_month"] += m
                    else: e["advance"] += m if out else -m
        elif path == "/business/project-settings":
            codes = b.get("enabled_currencies")
            if codes is not None:
                if not isinstance(codes, list) or "SAR" not in codes: raise Refused(f"currencies {codes}")
                self.enabled[:] = codes
        elif top == "reconciliation":
            if not (b.get("actuals") or b.get("entries")): raise Refused("nothing counted")
        else:
            raise Refused(f"{verb} {path}")


class Personal:
    def __init__(self):
        a = lambda n, c, b, t="checking": {"id": new(), "name": n, "bank_name": n, "currency": c, "balance": b, "account_type": t}
        self.accounts = [a("الراجحي", "SAR", 4200.0), a("الكاش", "SAR", 650.0), a("الكريمي", "YER_OLD", 180000.0), a("جيب", "USD", 300.0)]
        self.budgets = [{"id": new(), "name": "مصاريف البيت", "amount": 2500.0, "spent": 1900.0, "remaining": 600.0, "currency": "SAR", "period": "monthly"}]
        self.savings_goals = [{"id": new(), "name": "سيارة", "target_amount": 40000.0, "current_amount": 9500.0, "currency": "SAR"}]
        self.debts = [{"id": new(), "person_name": "خالد", "amount": 1200.0, "remaining": 700.0, "currency": "SAR", "debt_type": "receivable", "is_paid": False},
                      {"id": new(), "person_name": "محل الأثاث", "amount": 3000.0, "remaining": 3000.0, "currency": "SAR", "debt_type": "payable", "is_paid": False}]
        self.recurring = [{"id": new(), "name": "إيجار الشقة", "amount": 1800.0, "currency": "SAR", "tx_type": "expense", "frequency": "monthly", "is_active": True, "next_date": "2027-01-01"},
                          {"id": new(), "name": "اشتراك النادي", "amount": 200.0, "currency": "SAR", "tx_type": "expense", "frequency": "monthly", "is_active": True, "next_date": "2027-01-05"}]
        self.transactions = [{"id": new(), "tx_type": "expense", "amount": 85.0, "category": "مطاعم", "description": "عشاء", "currency": "SAR", "date": "2026-12-25", "account": "الكاش"},
                             {"id": new(), "tx_type": "income", "amount": 7000.0, "category": "راتب", "description": "راتب ديسمبر", "currency": "SAR", "date": "2026-12-01", "account": "الراجحي"}]
        self.categories, self.currencies, self.rates = ["مطاعم", "بقالة", "مواصلات", "راتب", "فواتير", "صحة"], ["SAR", "USD", "YER_OLD"], {}
        self.trees: list = []

    LISTS = {"debt_id": "debts", "goal_id": "savings_goals", "budget_id": "budgets", "recurring_id": "recurring", "transaction_id": "transactions", "account_id": "accounts",
             "from_account_id": "accounts", "to_account_id": "accounts", "bank_account_id": "accounts"}

    def read(self, call):
        tool, q = str(call.get("path") or ""), call.get("params") or {}
        summary = {"period": "this_month", "by_currency": [{"currency_id": "SAR", "currency": "SAR", "income": "7000.00", "expense": "6150.00", "net": "850.00"}]}
        cats = [{"category": "إيجار", "total": "1800.00", "currency": "SAR"}, {"category": "مطاعم", "total": "1450.00", "currency": "SAR"},
                {"category": "بقالة", "total": "1300.00", "currency": "SAR"}, {"category": "مواصلات", "total": "900.00", "currency": "SAR"}, {"category": "فواتير", "total": "700.00", "currency": "SAR"}]
        d = {"get_bank_accounts": {"accounts": self.accounts}, "get_banking_data": {"accounts": self.accounts}, "get_balance": {"accounts": self.accounts},
             "get_budgets": {"budgets": self.budgets}, "get_savings_goals": {"savings_goals": self.savings_goals}, "get_debts": {"debts": self.debts},
             "get_recurring": {"recurring": self.recurring}, "get_financial_summary": summary, "get_sales_data": summary,
             "get_expenses_data": {"period": "this_month", "by_currency": [{"currency": "SAR", "total": "6150.00"}], "by_category": cats},
             "get_financial_analytics": {**summary, "top_expense_categories": cats}, "get_currencies": {"currencies": [{"currency_code": c, "currency_id": c, "enabled": c in self.currencies, "has_account": c in {a["currency"] for a in self.accounts}} for c in ("AED", "EGP", "EUR", "SAR", "USD", "YER_NEW", "YER_OLD")]},
             "get_categories": {"categories": self.categories}, "search_all_transactions": {"transactions": self.transactions, "count": len(self.transactions)},
             "get_transactions": {"transactions": self.transactions}, "get_debt_payments": {"payments": [{"amount": round(d["amount"] - d["remaining"], 2), "date": "2026-12-10"} for d in self.debts
                                                   if d["id"] == q.get("debt_id") and d["amount"] > d["remaining"]]}}.get(tool)
        if tool == "search_entity":
            s = str(q.get("query") or "").strip()
            d = {"results": [x for l in ("debts", "savings_goals", "budgets", "recurring", "accounts", "transactions") for x in getattr(self, l) if s and s in str(x)]}
        return {"success": True, "data": d} if d is not None else {"success": False, "error": "هذه القراءة غير متاحة على الجهاز."}

    def _find(self, key, value):
        rows = getattr(self, self.LISTS[key])
        for r in rows:
            if r["id"] == value or value in (r.get("name"), r.get("person_name")):
                return rows, r
        raise Refused(f"unknown {key} {value}")

    def run(self, tool, p):
        p = {k: v for k, v in p.items() if v is not None}
        hit = None
        for k in self.LISTS:
            if p.get(k):
                hit = self._find(k, p[k])
        if m := re.match(r"delete_(debt|budget|recurring|savings_goal|transaction|bank_account)$", tool):
            key = {"savings_goal": "goal_id", "bank_account": "account_id"}.get(m[1], m[1] + "_id")
            need(p, key); rows, r = self._find(key, p[key]); rows.remove(r)
        elif tool == "delete_bank":
            need(p, "bank_name"); left = [a for a in self.accounts if a["bank_name"] != p["bank_name"]]
            if len(left) == len(self.accounts): raise Refused("unknown bank")
            self.accounts[:] = left
        elif tool == "create_transaction":
            m, kind = f(p.get("amount")), str(p.get("operation") or p.get("type"))
            need(p, "account_id") if kind != "transfer" else None
            if kind in ("transfer",):
                s, t = self._find("account_id", p.get("from_account_id") or p.get("account_id"))[1], self._find("account_id", p.get("to_account_id"))[1]
                if s["balance"] < m: raise Refused("balance")
                s["balance"] -= m; t["balance"] += f(p.get("destination_amount") or m)
            else:
                a = hit[1]; out = kind in ("withdraw", "withdrawal", "expense", "سحب")
                if out and a["balance"] < m: raise Refused("balance")
                a["balance"] += -m if out else m
        elif tool == "create_transfer":
            m, s, t = f(p.get("amount")), self._find("account_id", p.get("from_account_id"))[1], self._find("account_id", p.get("to_account_id"))[1]
            if s is t: raise Refused("same account")
            if s["balance"] < m: raise Refused("balance")
            s["balance"] -= m; t["balance"] += f(p.get("destination_amount") or m)
        elif tool == "create_debt":
            need(p, "person_name", "amount", "debt_type")
            if p["debt_type"] not in ("receivable", "payable"): raise Refused(p["debt_type"])
            self.debts.append({"id": new(), **p, "amount": f(p["amount"]), "remaining": f(p["amount"]), "is_paid": False})
        elif tool == "pay_debt":
            need(p, "debt_id"); d, m = hit[1], f(p.get("amount"))
            if m > d["remaining"] + .001: raise Refused("more than what is left")
            d["remaining"] -= m
        elif tool == "contribute_to_goal": need(p, "goal_id"); hit[1]["current_amount"] += f(p.get("amount"))
        elif tool == "create_savings_goal": need(p, "name"); self.savings_goals.append({"id": new(), "name": p["name"], "target_amount": f(p.get("target_amount")), "current_amount": f(p.get("current_amount") or 0), "currency": p.get("currency") or "SAR"})
        elif tool == "create_budget":
            need(p, "name"); t = f(p.get("amount"))
            parts = p.get("categories")
            if isinstance(parts, list) and sum(f(c.get("amount") or 0) for c in parts if isinstance(c, dict)) > t + .01: raise Refused("sections above the total")
            self.budgets.append({"id": new(), "name": p["name"], "amount": t, "spent": 0.0, "currency": p.get("currency") or "SAR"})
        elif tool == "create_recurring":
            need(p, "name", "frequency", "tx_type")
            if p["tx_type"] not in ("income", "expense") or p["frequency"] not in ("daily", "weekly", "monthly", "yearly"): raise Refused(str(p))
            self.recurring.append({"id": new(), "name": p["name"], "amount": f(p.get("amount")), "currency": "SAR", "tx_type": p["tx_type"], "frequency": p["frequency"], "is_active": True})
        elif tool == "create_bank_account":
            need(p, "bank_name", "currency")
            if p["currency"] not in self.currencies: raise Refused("currency not enabled")
            self.accounts.append({"id": new(), "name": p["bank_name"], "bank_name": p["bank_name"], "currency": p["currency"], "balance": f(p.get("opening_balance") or 0), "account_type": p.get("account_type") or "checking"})
        elif re.match(r"update_(debt|budget|recurring|savings_goal|bank_account)$", tool):
            if not hit: raise Refused("nothing named")
            if len(p) < 2: raise Refused("nothing to change")
            hit[1].update({k: v for k, v in p.items() if k not in self.LISTS})
        elif re.match(r"(execute_recurring_now|skip_recurring|postpone_recurring|activate_recurring|deactivate_recurring)$", tool):
            if not p.get("recurring_id"): raise Refused("missing recurring_id")
            if "activate" in tool: hit[1]["is_active"] = tool.startswith("activate")
        elif tool == "add_currency": need(p, "currency_code"); self.currencies.append(p["currency_code"])
        elif tool == "delete_currency":
            if p.get("currency_code") not in self.currencies: raise Refused("not enabled")
            self.currencies.remove(p["currency_code"])
        elif tool in ("add_exchange_rate", "update_exchange_rate"): need(p, "from_currency", "to_currency"); f(p.get("rate"), "rate")
        elif tool == "add_category": self.categories.append(p.get("name_ar") or p.get("name_en"))
        elif tool in ("update_category", "delete_category"):
            if p.get("category_name") not in self.categories: raise Refused(f"category {p.get('category_name')}")
            if tool == "delete_category": self.categories.remove(p["category_name"])
        elif tool.endswith("financial_tree") or tool.endswith("tree_node"): self.trees.append((tool, p))
        elif tool.endswith("merchant_invite") or tool == "unlink_merchant": pass
        elif tool in ("add_gold", "sell_gold"): need(p, "karat", "grams")
        else: raise Refused(f"unknown operation {tool}")
