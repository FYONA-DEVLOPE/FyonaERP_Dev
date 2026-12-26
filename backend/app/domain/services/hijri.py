"""The Muslim calendar and the seasons, for Sara's reminders (owner 25-12b).

Umm al-Qura months, 1448–1464; the app's own copy is
lib/features/personal/services/smart_insights/sara_calendar.dart. A country
that sights the moon may be a day apart, so no text promises an exact day.
"""
from __future__ import annotations

from datetime import date
from typing import Optional

_START = date(2026, 6, 16)          # 1 Muharram 1448
_FIRST_YEAR = 1448
_YEARS = ("010110110101", "001010110110", "101001010110", "111001001101", "101100100101", "101101010010",
          "101101101010", "010110101101", "001010101110", "100100101111", "010010010111", "011001001011",
          "011010100101", "011010101100", "101011010110", "010101011101", "010010011101")
MONTHS = ("محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة", "رجب", "شعبان", "رمضان",
          "شوال", "ذو القعدة", "ذو الحجة")
DAYS = ("الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت", "الأحد")


def of(day: date) -> Optional[tuple[int, int, int]]:
    """(year, month, day) of a local day; None outside the table."""
    left = (day - _START).days
    if left < 0:
        return None
    for y, months in enumerate(_YEARS):
        for m, c in enumerate(months):
            size = 29 + int(c)
            if left < size:
                return _FIRST_YEAR + y, m + 1, left + 1
            left -= size
    return None


def occasion(day: date) -> Optional[str]:
    """The Muslim occasion of the day, by the same days as the app."""
    h = of(day)
    if h is None:
        return None
    _, m, d = h
    if m == 1:
        return "hijri_year" if d <= 3 else "ashura" if 8 <= d <= 10 else None
    if m == 8 and d >= 20:
        return "ramadan_soon"
    if m == 9:
        return "ramadan_start" if d <= 2 else "ramadan" if d <= 19 else "last_ten"
    if m == 10 and d <= 3:
        return "eid"
    if m == 10 and d <= 9:
        return "after_eid"
    if m == 12:
        return "before_adha" if d <= 9 else "eid" if d <= 13 else None
    return None


def season(day: date) -> str:
    return {12: "winter", 1: "winter", 2: "winter", 3: "spring", 4: "spring", 5: "spring",
            6: "summer", 7: "summer", 8: "summer"}.get(day.month, "autumn")


def describe(day: date) -> str:
    """One line for a prompt: weekday, both dates, the season."""
    h = of(day)
    hijri = f"، {h[2]} {MONTHS[h[1] - 1]} {h[0]} هـ" if h else ""
    ar = {"winter": "الشتاء", "spring": "الربيع", "summer": "الصيف", "autumn": "الخريف"}[season(day)]
    return f"{DAYS[day.weekday()]} {day.isoformat()}{hijri}، فصل {ar}"


def coming(day: date, lang: str = "ar") -> str:
    """The next Ramadan, both Eids and the new year by date (she guessed 20
    March for an Eid of 9 March, 26-12)."""
    marks = {(9, 1): ("بداية رمضان", "Ramadan starts"), (10, 1): ("عيد الفطر", "Eid al-Fitr"), (12, 9): ("يوم عرفة", "Day of Arafah"),
             (12, 10): ("عيد الأضحى", "Eid al-Adha"), (1, 1): ("رأس السنة الهجرية", "Hijri new year"), (1, 10): ("عاشوراء", "Ashura")}
    out = {}
    for n in range(370):
        at = date.fromordinal(day.toordinal() + n)
        h = of(at)
        if h and (names := marks.get((h[1], h[2]))) and names[0] not in out:
            out[names[0]] = f"{names[1] if lang == 'en' else names[0]}: {at.isoformat()}" + (
                "" if lang == "en" else f" ({DAYS[at.weekday()]})")
    return ("\nComing occasions by the calendar (sighting may move them a day; never state another date): " if lang == "en" else
            "\nالمناسبات القادمة حسب التقويم (قد تختلف يوماً بحسب الرؤية، ولا تذكري تاريخاً غيرها): ") + "؛ ".join(out.values()) + "."


def today_line(tz_name: str, lang: str = "ar") -> str:
    """The user's own day for Sara's prompt: weekday, both calendars, season
    and the Muslim occasion if any."""
    from datetime import datetime
    from zoneinfo import ZoneInfo
    try:
        day = datetime.now(ZoneInfo(tz_name)).date()
    except Exception:  # noqa: BLE001 - an unknown zone never stops her
        day = datetime.utcnow().date()
    what = OCCASIONS.get(occasion(day) or "")
    text = describe(day) + (f"، المناسبة: {what}" if what else "")
    ahead = coming(day, lang)
    if lang == "en":
        return (ahead + "\nThe user's day now: " + text + ". Use the day, season and Muslim occasions when they help the "
                "advice; the Hijri date may differ by a day in some countries.")
    return (ahead + "\nيوم المستخدم الآن: " + text + ". راعي اليوم والموسم ومناسبات المسلمين في نصائحك حين تفيد، "
            "والتاريخ الهجري قد يختلف يوماً في بعض البلدان.")


OCCASIONS = {"hijri_year": "بداية السنة الهجرية", "ashura": "أيام عاشوراء", "ramadan_soon": "قرب رمضان",
             "ramadan_start": "بداية رمضان", "ramadan": "رمضان", "last_ten": "العشر الأواخر من رمضان", "eid": "العيد",
             "after_eid": "بعد عيد الفطر", "before_adha": "عشر ذي الحجة وقرب عيد الأضحى"}
