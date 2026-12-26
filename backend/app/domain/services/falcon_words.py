"""The Falcon's sentences (owner 26-12-2026): short, plain, drawn. Every
figure comes from falcon_engine; nothing here is written by the model.

A card's body uses the marks the apps already draw for Sara: `- ` points and
`:::kind title` blocks whose rows are table rows.
"""
from __future__ import annotations

import math
from datetime import date
from typing import Optional

from app.domain.services import falcon_engine as eng
from app.domain.services.falcon_identity import SECTORS
from app.domain.services.sara_presentation import currency_name

MONTHS = ("يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر")
MONTHS_EN = ("January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November",
             "December")


def q(v: float) -> str:
    """A quantity or an amount without needless decimals."""
    r = eng.half_up(v, 2)
    return f"{r:,.0f}" if r == int(r) else f"{r:,.2f}".rstrip("0")


def pct(v: float) -> str:
    p = eng.half_up(v * 100, 0 if abs(v) >= 0.1 else 1)
    return (f"{p:.0f}" if p == int(p) else f"{p:.1f}") + "%"


_PLURAL = {"حبة": "حبات", "كيس": "أكياس", "علبة": "علب", "كرتون": "كراتين", "كرتونة": "كراتين", "قطعة": "قطع", "لتر": "لترات",
           "متر": "أمتار", "شريط": "أشرطة", "زوج": "أزواج", "ربطة": "ربطات", "شدة": "شدات", "درزن": "درازن", "باكت": "باكتات",
           "صندوق": "صناديق", "وحدة": "وحدات", "قارورة": "قوارير", "طقم": "أطقم", "رول": "رولات", "طبق": "أطباق", "جالون": "جوالين"}
_THREE = {"KWD", "BHD", "OMR", "JOD", "TND", "LYD", "IQD"}


class Say:
    def __init__(self, lang: str, currency: str, today: date):
        self.ar, self.currency_code, self.today = lang != "en", currency, today
        self.cur = currency_name(currency, "ar" if self.ar else "en")

    def t(self, ar: str, en: str) -> str:
        return ar if self.ar else en

    def money(self, v: float) -> str:
        # Dinars of a thousand fils; and to the last piaster below ten
        # thousand, so that price - cost is the profit he reads.
        places = 3 if self.currency_code in _THREE and abs(v) < 1000 else 2
        r = eng.half_up(v, places)
        if 0 < abs(v) < 1 and abs(r - v) > abs(v) * 0.005:
            # A few old rials in dinars: 0.0043, never «0».
            digits = min(8, 2 - math.floor(math.log10(abs(v))))
            return f"{eng.half_up(v, digits):.{digits}f}".rstrip("0") + f" {self.cur}"
        return f"{r:,.0f} {self.cur}" if r == int(r) or abs(r) >= 10000 else f"{r:,.{places}f} {self.cur}"

    def currency(self, code: str) -> str:
        return currency_name(code, "ar" if self.ar else "en")

    def amount(self, v: float, code: str) -> str:
        from app.domain.services.sara_rates import figure
        return f"{figure(v)} {self.currency(code)}"

    def rate_rows(self, rates: dict, to: str = "") -> list[str]:
        """«1 دولار أمريكي = 3.75 ريال سعودي», the stronger one first: 1 old
        rial is 0.007 riyals, which says less than 1 riyal = 140 rials."""
        to, out = to or self.currency_code, []
        for code, r in rates.items():
            if code != to and r:
                out.append(f"1 {self.currency(code)} = {self.amount(r, to)}" if r >= 1 else
                           f"1 {self.currency(to)} = {self.amount(1 / r, code)}")
        return out

    def rates(self, rates: dict, to: str = "") -> str:
        rows = [r.split(" = ") for r in self.rate_rows(rates, to)][:12]
        return "\n".join([":::cards " + self.t("أسعار الصرف", "Exchange rates"), *(f"| {a} | {b} |" for a, b in rows), ":::"]) if rows else ""

    def day(self, value) -> str:
        d = value if isinstance(value, date) else date.fromisoformat(str(value)[:10])
        name = (MONTHS if self.ar else MONTHS_EN)[d.month - 1]
        return f"{d.day} {name}" + (f" {d.year}" if abs((d - self.today).days) > 300 else "")

    def unit(self, p: eng.Product) -> str:
        return p.unit or self.t("قطعة", "pcs")

    def qty(self, p: eng.Product, v: float) -> str:
        # A rate of whole pieces: «71», not «70.86»; below ten a tenth says it.
        if abs(v - round(v)) > 1e-6 and eng.whole(p):
            v = round(v) if v >= 10 else max(eng.half_up(v, 1), 0.1)
        u = self.unit(p)
        if self.ar and v == 2 and " " not in u and u[0] >= "ء":
            return u[:-1] + "تين" if u.endswith("ة") else f"2 {u}" if u in ("كيلو", "لتر") else u + "ين"
        if self.ar and v == 1 and " " not in u and u[0] >= "ء":
            return f"{u} " + ("واحدة" if u.endswith("ة") else "واحد")
        if self.ar and v == int(v) and int(v) % 100 in range(3, 11):
            u = _PLURAL.get(u, u)
        return f"{q(v)} {u}"

    def days(self, n: float) -> str:
        n = int(n)
        if not self.ar:
            return f"{n} day" + ("" if n == 1 else "s")
        return ("أقل من يوم" if n == 0 else "يوم واحد" if n == 1 else "يومين" if n == 2 else
                f"{n} أيام" if n % 100 in range(3, 11) else f"{n} يومًا")

    def goods(self, n: int) -> str:
        if not self.ar:
            return f"{n} product" + ("" if n == 1 else "s")
        return ("منتج واحد" if n == 1 else "منتجين" if n == 2 else f"{n} منتجات" if n % 100 in range(3, 11) else f"{n} منتجًا")

    # ── decisions ─────────────────────────────────────────────────────
    def action(self, a: dict) -> dict:
        p, m, k = a["p"], a["p"].m, a["kind"]
        t, qty = self.t, lambda v: self.qty(p, v)
        chip, tone = "", "warning"
        if k == "reorder_out":
            text = t(f"خلص وهو مطلوب. اطلب {qty(a['qty'])}.", f"Out of stock and in demand. Order {qty(a['qty'])}.")
            tone = "danger"
            if a["impact"] > 0:
                chip = t(f"يفوتك في الشهر ربح {self.money(a['impact'])}", f"Missed profit a month: {self.money(a['impact'])}")
        elif k == "reorder_low":
            left = date.fromisoformat(m["runs_out"])
            by = (left - self.today).days - eng.LEAD_DAYS
            when = (t("اليوم", "today") if by <= 0 else t(f"قبل {self.day(left.fromordinal(left.toordinal() - eng.LEAD_DAYS))}",
                                                           f"before {self.day(left.fromordinal(left.toordinal() - eng.LEAD_DAYS))}"))
            text = t(f"الباقي {qty(p.stock)} يكفي {self.days(m['cover'])}. اطلب {qty(a['qty'])} {when}.",
                     f"{qty(p.stock)} left, enough for {self.days(m['cover'])}. Order {qty(a['qty'])} {when}.")
            if a.get("cost"):
                chip = t(f"تكلفة الطلب {self.money(a['cost'])}", f"Order cost {self.money(a['cost'])}")
        elif k == "price_loss":
            tone = "danger"
            text = t(f"سعر بيعه {self.money(p.price)} أقل من تكلفته {self.money(p.cost)}. ارفعه فوق التكلفة.",
                     f"Priced at {self.money(p.price)}, below its cost of {self.money(p.cost)}. Raise it above cost.")
        elif k == "sold_loss":
            tone = "danger"
            text = t(f"بيعه خسّرك {self.money(-p.profit)}. راجع سعره وتكلفته.",
                     f"Selling it lost you {self.money(-p.profit)}. Check its price and cost.")
        elif k == "expired":
            tone = "danger"
            text = t(f"{qty(m['expired_qty'])} انتهت صلاحيتها. اسحبها من الرف.",
                     f"{qty(m['expired_qty'])} expired. Take them off the shelf.")
            chip = t(f"قيمتها {self.money(a['impact'])}", f"Worth {self.money(a['impact'])}")
        elif k == "expiring":
            tone = "danger"
            text = t(f"{qty(m['expiry_risk_qty'])} لن تُباع قبل انتهاء صلاحيتها بسرعة البيع الحالية. اعمل عليها عرضًا الآن.",
                     f"{qty(m['expiry_risk_qty'])} will not sell before expiring at today's pace. Put them on offer now.")
            chip = t(f"قيمتها {self.money(a['impact'])}", f"Worth {self.money(a['impact'])}")
        elif k == "dead":
            text = t(f"{qty(p.stock)} لم يُبع منها شيء منذ {self.days(m['quiet_days'])}. لا تشترِ منه، وصفِّ الموجود.",
                     f"{qty(p.stock)} with no sale for {self.days(m['quiet_days'])}. Buy no more and clear what is left.")
            text = self._season_part(p, text)
            chip = t(f"فلوس واقفة {self.money(a['impact'])}", f"Idle money {self.money(a['impact'])}")
        else:  # slow
            text = t(f"الموجود يكفي {self.days(m['cover'])}. أوقف شراءه، وصرّف {qty(m['excess_qty'])} زائدة.",
                     f"Stock covers {self.days(m['cover'])}. Stop buying and sell off {qty(m['excess_qty'])} extra.")
            text = self._season_part(p, text)
            chip = t(f"فلوس زائدة فيه {self.money(a['impact'])}", f"Extra money in it {self.money(a['impact'])}")
        return {"kind": k, "title": p.name, "text": text, "chip": chip, "tone": tone, "id": p.id}

    def _season_part(self, p: eng.Product, text: str) -> str:
        """More of it than its season takes: keep that much, clear the rest."""
        m = p.m
        if "season_takes" not in m:
            return text
        x = m["season"]
        return self.t(f"أكثر مما يأخذه موسمه: بعت في الماضي {self.qty(p, m['season_takes'])}. أبقِها لـ{self.season_name(x)} وصرّف {self.qty(p, m['excess_qty'])}.",
                      f"More than its season takes: last time you sold {self.qty(p, m['season_takes'])}. Keep those for {self.season_name(x)} and sell off {self.qty(p, m['excess_qty'])}.")

    def waiting(self, p: eng.Product) -> str:
        """Goods out of their season: keep, do not clear, do not buy yet."""
        t, x = self.t, p.m["season"]
        text = t(f"موسمه {self.season_name(x)} {self.season_when(x)}. احتفظ بالموجود ولا تخفّض سعره الآن.",
                 f"Its season is {self.season_name(x)}, {self.season_when(x)}. Keep what you have and do not cut the price now.")
        return text + (t(f" اشترِ له من {self.day(x.buy_from)}.", f" Buy for it from {self.day(x.buy_from)}.")
                       if x.buy_from > self.today else "")

    # ── one product ───────────────────────────────────────────────────
    def verdict(self, p: eng.Product) -> str:
        t = self.t
        return {"success": t("منتج ناجح عندك", "A successful product in your shop"),
                "steady": t("منتج رابح وبيعه متقطع", "Profitable, sells on and off"),
                "new": t("جديد، وبياناته لا تكفي للحكم", "New: too little data to judge"),
                "watch": t("يحتاج متابعة", "Needs watching"), "waiting": t("خارج موسمه الآن", "Out of its season now"), "slow": t("يُباع، لكن كميته أكثر من حاجتك", "Sells, but you hold too much"),
                "failed": t("منتج خاسر عندك", "A losing product in your shop") if p.m["loss"]
                else t("منتج لا يتحرك عندك", "A product that does not move in your shop"),
                "service": t("خدمة بلا مخزون", "A service, no stock")}[p.m["verdict"]]

    def evidence(self, p: eng.Product) -> list[str]:
        t, out = self.t, []
        for e in p.m["evidence"]:
            k = e[0]
            if k == "steady":
                out.append(t(f"بِيع في {e[1]} من آخر {e[2]} أسبوعًا", f"Sold in {e[1]} of the last {e[2]} weeks"))
            elif k == "margin" and e[1] is not None:
                out.append(t(f"ربحه {pct(e[1])} من سعر البيع", f"Profit is {pct(e[1])} of the price"))
            elif k == "trend":
                out.append(t("بيعه يزيد", "Sales are rising") if e[1] == "up" else t("بيعه ينقص", "Sales are falling"))
            elif k == "season_sold":
                out.append(t(f"بعت منه في موسمه الماضي {self.qty(p, e[1])}", f"You sold {self.qty(p, e[1])} in its last season"))
            elif k == "quiet":
                out.append(t(f"لم يُبع منذ {self.days(e[1])}", f"No sale for {self.days(e[1])}"))
            elif k == "tied" and e[1] > 0:
                out.append(t(f"فيه {self.money(e[1])} واقفة", f"{self.money(e[1])} tied up in it"))
            elif k == "loss":
                out.append(t(f"خسارته {self.money(-e[1])}", f"It lost {self.money(-e[1])}"))
            elif k == "cover":
                out.append(t(f"الموجود يكفي {self.days(e[1])}", f"Stock covers {self.days(e[1])}"))
            elif k == "history":
                out.append(t(f"بِيع في {e[2]} من {e[1]} أسبوع فقط" if e[1] else "لا يوجد سجل بيع بعد",
                             f"Sold in only {e[2]} of {e[1]} weeks" if e[1] else "No sales record yet"))
            elif k == "below_cost":
                out.append(t("سعره الحالي أقل من تكلفته", "Its price is below its cost"))
            elif k == "no_cost":
                out.append(t("تكلفته غير مسجلة، فلا يُعرف ربحه", "Its cost is not recorded, so profit is unknown"))
            elif k == "age" and e[1] >= 0:
                out.append(t(f"دخل المحل منذ {self.days(e[1])}", f"Added {self.days(e[1])} ago"))
        return out

    def product_figures(self, p: eng.Product) -> str:
        """The drawn summary of one product."""
        t, m, rows = self.t, p.m, []
        if p.service:
            return ""
        if m["cover"] is not None and p.stock > 0:
            rows.append((t("المخزون يكفي", "Stock lasts"), self.days(m["cover"]), self.qty(p, p.stock)))
        else:
            rows.append((t("المخزون", "Stock"), self.qty(p, p.stock), ""))
        if m["weekly"]:
            rows.append((t("يُباع في الأسبوع", "Sold a week"), self.qty(p, m["weekly"]), t("متوسط محسوب من بيعك", "measured from your sales")))
        if m["unit_profit"] is not None:
            rows.append((t("ربح الواحد", "Profit each"), self.money(m["unit_profit"]), pct(m["margin"]) if m["margin"] is not None else ""))
        o = m["order"]
        if o:
            rows.append((t("كمية الطلب الآن", "Order now"), self.qty(p, o["qty"]) if o["qty"] else t("لا تحتاج", "None needed"),
                         self.money(o["cost"]) if o["cost"] else ""))
        return ":::cards " + t("الأرقام المهمة", "Key figures") + "\n" + "\n".join(
            f"| {a} | {b} | {c} |" if c else f"| {a} | {b} |" for a, b, c in rows) + "\n:::"

    def weeks_line(self, p: eng.Product) -> str:
        """The last eight four-week periods (or weeks, while it is young)."""
        y = eng.series(p)
        if len(y) < 4 or not any(y):
            return ""
        t = self.t
        if len(y) >= 16:
            n = min(8, len(y) // 4)
            offset = min(p.weeks) if p.stock <= 0 and p.weeks else 0
            points = []
            for i in range(n - 1, -1, -1):
                total = sum(p.weeks.get(w, 0.0) for w in range(offset + i * 4, offset + i * 4 + 4))
                d = date.fromordinal(self.today.toordinal() - (offset + i * 4) * 7)
                points.append((f"{d.day}/{d.month}", total))
            title = t("الكمية المباعة كل أربعة أسابيع", "Quantity sold every four weeks")
        else:
            last = y[-8:]
            points = [(t(f"قبل {len(last) - 1 - i}", f"-{len(last) - 1 - i}w") if i < len(last) - 1 else t("هذا الأسبوع", "This week"), v)
                      for i, v in enumerate(last)]
            title = t("الكمية المباعة كل أسبوع", "Quantity sold every week")
        return f":::line {title}\n" + "\n".join(f"| {a} | {q(v)} |" for a, v in points) + "\n:::"

    # ── the shop ──────────────────────────────────────────────────────
    def headline(self, s: dict, title: str) -> str:
        t = self.t
        parts = []
        idle = s["states"]["dead"] + s["states"]["slow"]
        if s["profit90"] < 0:
            parts.append(t(f"خسرت في آخر 90 يومًا {self.money(-s['profit90'])}", f"You lost {self.money(-s['profit90'])} in the last 90 days"))
        elif s["profit90"]:
            parts.append(t(f"ربحك في آخر 90 يومًا {self.money(s['profit90'])}", f"Profit in the last 90 days: {self.money(s['profit90'])}"))
        elif s["profit"]:
            parts.append(t(f"ربحك المسجل {self.money(s['profit'])}، ولا بيع في آخر 90 يومًا",
                           f"Recorded profit {self.money(s['profit'])}; no sales in the last 90 days"))
        elif s["sales90"] and not s["value"]:      # an employee who may not see the cost
            parts.append(t(f"مبيعاتك في آخر 90 يومًا {self.money(s['sales90'])}، والتكلفة والربح غير ظاهرين هنا",
                           f"Sales in the last 90 days: {self.money(s['sales90'])}; cost and profit are not shown here"))
        if idle > 0 and s["value"] > 0:
            parts.append(t(f"و{self.money(idle)} من بضاعتك لا تتحرك كما يجب ({pct(idle / s['value'])})",
                           f"{self.money(idle)} of your stock is not moving well ({pct(idle / s['value'])})"))
        elif s["value"] > 0:
            parts.append(t("وبضاعتك تتحرك جيدًا" if s["states"]["moving"] >= s["value"] * 0.5 else f"وقيمة بضاعتك {self.money(s['value'])}",
                           "your stock is moving well" if s["states"]["moving"] >= s["value"] * 0.5 else f"stock is worth {self.money(s['value'])}"))
        text = t("، ", ", ").join(parts) if not self.ar else "، ".join(parts)
        return (text[1:] if self.ar and text.startswith("و") else text) + "." if text else t("لا توجد بيانات كافية بعد.", "Not enough data yet.")

    def money_donut(self, s: dict) -> str:
        t = self.t
        names = {"moving": t("بضاعة تتحرك", "Moving"), "slow": t("أكثر من الحاجة", "Too much of it"),
                 "dead": t("واقفة بلا بيع", "Not selling"), "waiting": t("تنتظر موسمها", "Waiting for its season"), "new": t("جديدة أو بلا سجل", "New or no record")}
        rows = [(names[k], v) for k, v in s["states"].items() if v > 0]
        if len(rows) < 2:
            return ""
        return ":::donut " + t("أين فلوس بضاعتك؟", "Where is your stock money?") + "\n" + "\n".join(
            f"| {a} | {self.money(v)} |" for a, v in rows) + "\n:::"

    def bars(self, title: str, rows: list[tuple[str, str]]) -> str:
        return f":::bars {title}\n" + "\n".join(f"| {a.replace('|', ' ')} | {b} |" for a, b in rows) + "\n:::" if rows else ""

    def profit_bars(self, s: dict, n: int = 5) -> str:
        recent = any(p.profit90 > 0 for p in s["top_profit"])
        rows = [(p.name, self.money(p.profit90 if recent else p.profit)) for p in s["top_profit"][:n]]
        title = (self.t("الأكثر ربحًا في آخر 90 يومًا", "Most profit in the last 90 days") if recent
                 else self.t("الأكثر ربحًا", "Most profit"))
        return self.bars(title, rows) if len(rows) >= 2 else ""

    # ── what it is, and what sources say ──────────────────────────────
    def identity(self, who: Optional[dict]) -> list[str]:
        if not who or not who.get("known"):
            return []
        t = self.t
        name = (who["ar"] if self.ar else who["en"]) or who["ar"] or who["en"]
        sector = SECTORS[who["sector"]][0 if self.ar else 1]
        out = [t(f"التعريف: {name}، من قسم {sector}", f"What it is: {name}, {sector}") if name
               else t(f"القسم: {sector}", f"Sector: {sector}")]
        if who.get("buyers") and self.ar:
            out.append(f"يشتريه: {who['buyers']}")
        return out

    def market(self, m: Optional[dict]) -> list[str]:
        if not m:
            return []
        t, out = self.t, []
        ch = m["change"]
        if abs(ch) >= 0.15:
            out.append(t(f"اهتمام الناس بهذا النوع {'زاد' if ch > 0 else 'قلّ'} {pct(abs(ch))} خلال سنة",
                         f"Public interest in this kind of goods {'rose' if ch > 0 else 'fell'} {pct(abs(ch))} in a year"))
        else:
            out.append(t("اهتمام الناس بهذا النوع ثابت خلال سنة", "Public interest in this kind of goods is steady over a year"))
        if m["peaks"]:
            names = [(MONTHS if self.ar else MONTHS_EN)[i - 1] for i in m["peaks"]]
            out.append(t("يبلغ ذروته في " + " و".join(names), "It peaks in " + ", ".join(names)))
        out.append(t("المصدر: قراءات صفحة «" + m["title"] + "» في ويكيبيديا، وهي مؤشر اهتمام لا مبيعات",
                     f"Source: readers of «{m['title']}» on Wikipedia; interest, not sales"))
        return out

    # ── seasons ───────────────────────────────────────────────────────
    def season_when(self, s) -> str:
        t, n = self.t, ((s.day or s.start) - self.today).days
        near = t(" تقريبًا", " or so") if s.moon else ""
        if n > 0:
            return t(f"بعد {self.days(n)}{near}", f"in {self.days(n)}{near}")
        return t(f"بدأ، ويستمر حتى {self.day(s.end)}", f"under way until {self.day(s.end)}")

    def season_name(self, s) -> str:
        return s.ar if self.ar else s.en
