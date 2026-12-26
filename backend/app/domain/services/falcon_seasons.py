"""The trade seasons the Falcon knows (owner 26-12-2026): when each begins and
ends, when to buy for it, and which kinds of goods it moves.

Dates come from two calendars: the Umm al-Qura months (hijri.py; a country
that sights the moon may be a day apart) and the civil year, with the weather
seasons turned round south of the equator. What a season does to ONE shop's
product is never taken from here: that is read in the shop's own sales
(falcon_engine.season_history).
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta
from typing import Optional

from app.domain.services import hijri

# 1 Ramadan, 1 Shawwal, 10 Dhu al-Hijjah, 1 Muharram before the table begins.
_PAST = {
    1444: (date(2023, 3, 23), date(2023, 4, 21), date(2023, 6, 28), date(2022, 7, 30)),
    1445: (date(2024, 3, 11), date(2024, 4, 10), date(2024, 6, 16), date(2023, 7, 19)),
    1446: (date(2025, 3, 1), date(2025, 3, 30), date(2025, 6, 6), date(2024, 7, 7)),
    1447: (date(2026, 2, 18), date(2026, 3, 20), date(2026, 5, 27), date(2025, 6, 26)),
}

# What a product may be bought for. The words tell the model (and a reader)
# exactly what each mark means.
TAGS = {
    "ramadan_food": "أغذية ومشروبات سفرة رمضان (شوربة، سمبوسة، عصير مركز، تمر، دقيق، زيت، سكر، أرز، مكرونة…)",
    "ramadan_decor": "زينة وفوانيس وهلال رمضان",
    "kitchen": "أواني وأدوات وأجهزة مطبخ ومائدة",
    "cleaning": "منظفات وأدوات تنظيف",
    "clothes": "ملابس وأحذية وحقائب وعبايات",
    "kids_clothes": "ملابس وأحذية أطفال",
    "sweets": "حلويات ومكسرات وشوكولاتة وبسكويت وكعك وما تُصنع منه",
    "gifts": "هدايا وساعات وإكسسوارات وتغليف",
    "perfume": "عطور وبخور وعود",
    "beauty": "تجميل وعناية وحناء",
    "toys": "ألعاب أطفال",
    "meat": "لحوم ومواشي ومستلزمات ذبح وشواء وفحم",
    "spices": "بهارات",
    "home_textile": "مفارش وستائر وسجاد وأثاث",
    "hajj": "إحرام ومستلزمات حج وعمرة",
    "school": "قرطاسية وحقائب وزي مدرسي ومستلزمات دراسة",
    "winter_wear": "ملابس شتوية وبطانيات وجوارب",
    "heating": "دفايات وسخانات وحطب وغاز تدفئة",
    "cold_remedy": "أدوية زكام وكحة وفيتامين سي وعسل",
    "hot_drinks": "شاي وقهوة وحليب وكاكاو وسحلب",
    "summer_wear": "ملابس صيفية ونظارات وقبعات وملابس سباحة",
    "cooling": "مكيفات ومراوح ومبردات وقطعها",
    "cold_drinks": "ماء وعصائر ومشروبات باردة",
    "ice_cream": "آيسكريم ومثلجات",
    "sun_care": "واقي شمس وعناية صيفية ومبيد حشرات",
    "travel": "حقائب سفر ورحلات وتخييم",
    "wedding": "أعراس ومناسبات وذهب وفساتين وضيافة",
    "electronics": "جوالات وإلكترونيات وأجهزة",
    "flowers": "ورود ونباتات",
    "national": "أعلام وزينة وطنية",
    "rain": "مظلات وملابس مطر وعوازل",
    "farming": "بذور وأسمدة ومبيدات وأدوات زراعة",
    "building": "مواد وأدوات بناء ودهانات",
    "christmas": "زينة وهدايا عيد الميلاد ورأس السنة",
}


@dataclass(frozen=True)
class Season:
    key: str
    ar: str
    en: str
    start: date
    end: date
    buy_from: date       # when the merchant should start buying for it
    tags: frozenset
    moon: bool = False   # its day follows the crescent
    #: (start, end) of the same season one year before
    previous: Optional[tuple] = None
    #: the day people name (1 Ramadan, the feast, the first school day); None
    #: for a stretch such as summer
    day: Optional[date] = None


MUSLIM = frozenset("""SA YE AE KW QA BH OM EG SY JO LB PS IQ SD LY TN DZ MA MR SO DJ KM TR IR AF PK BD ID MY BN MV
 UZ TM TJ KG AZ KZ AL XK BA SN GM GN ML NE NG TD SL BF""".split())
SOUTH = frozenset("AR AU BO BR BW CL FJ LS MG MW MZ NA NZ PE PY SZ UY ZA ZM ZW AO ID".split())
# Warm all year: a winter season would be bad advice.
TROPICAL = frozenset("MY SG ID BN MV LK PH TH KH VN LA SO DJ KM SN GM GN ML NE NG TD SL BF GH CI TG BJ CM GA CG CD KE UG "
                     "TZ RW BI SS ER CU DO HT JM PR PA CR NI HN GT SV CO VE EC GY SR TT BB".split())
_NATIONAL = {"SA": (9, 23, "اليوم الوطني السعودي", "Saudi National Day"),
             "AE": (12, 2, "عيد الاتحاد الإماراتي", "UAE National Day"),
             "KW": (2, 25, "العيد الوطني الكويتي", "Kuwait National Day"),
             "QA": (12, 18, "اليوم الوطني القطري", "Qatar National Day"),
             "BH": (12, 16, "العيد الوطني البحريني", "Bahrain National Day"),
             "OM": (11, 20, "العيد الوطني العُماني", "Oman National Day"),
             "YE": (9, 26, "عيد ثورة 26 سبتمبر", "Yemen 26 September"),
             "JO": (5, 25, "عيد الاستقلال الأردني", "Jordan Independence Day"),
             "EG": (10, 6, "ذكرى نصر أكتوبر", "Egypt 6 October"),
             "TR": (10, 29, "عيد الجمهورية التركي", "Türkiye Republic Day"),
             "US": (7, 4, "عيد الاستقلال الأمريكي", "US Independence Day")}
#: first school day, near enough for buying: (month, day)
_SCHOOL = {"SA": (8, 23), "AE": (8, 31), "KW": (9, 7), "QA": (8, 31), "BH": (9, 6), "OM": (8, 31), "YE": (8, 15),
           "EG": (9, 19), "SY": (9, 6), "JO": (8, 23), "IQ": (9, 20), "MA": (9, 7), "DZ": (9, 15), "TN": (9, 15),
           "SD": (7, 15), "LB": (9, 20), "PS": (9, 1), "LY": (9, 6), "TR": (9, 7), "PK": (8, 10), "US": (8, 20),
           "GB": (9, 2)}


def _hijri_start(year: int, month: int) -> Optional[date]:
    left = hijri._START
    for i, months in enumerate(hijri._YEARS):
        for m, c in enumerate(months):
            if hijri._FIRST_YEAR + i == year and m + 1 == month:
                return left
            left += timedelta(days=29 + int(c))
    return None


def moon_dates(year: int) -> Optional[tuple]:
    """(1 Ramadan, 1 Shawwal, 10 Dhu al-Hijjah, 1 Muharram) of a Hijri year."""
    if year in _PAST:
        return _PAST[year]
    r, s, z, m = (_hijri_start(year, k) for k in (9, 10, 12, 1))
    return (r, s, z + timedelta(days=9), m) if r and s and z and m else None


def _f(*tags) -> frozenset:
    assert all(t in TAGS for t in tags), tags
    return frozenset(tags)


def _moon(year: int) -> list[Season]:
    now, before = moon_dates(year), moon_dates(year - 1)
    if not now:
        return []
    d = timedelta

    def make(key, ar, en, start, end, lead, tags, at):
        prev = None
        if before:
            shift = at(before) - at(now)
            prev = (start + shift, end + shift)
        return Season(key, ar, en, start, end, start - d(days=lead), tags, True, prev, at(now) if key != "weddings_shawwal" else None)

    ram, fitr, adha, muh = now
    return [
        make("ramadan", "رمضان", "Ramadan", ram - d(days=14), fitr - d(days=1), 30,
             _f("ramadan_food", "ramadan_decor", "kitchen", "cleaning", "cold_drinks", "spices", "sweets", "hot_drinks"),
             lambda x: x[0]),
        make("eid_fitr", "عيد الفطر", "Eid al-Fitr", fitr - d(days=15), fitr + d(days=3), 40,
             _f("clothes", "kids_clothes", "sweets", "gifts", "perfume", "beauty", "toys", "home_textile"),
             lambda x: x[1]),
        make("weddings_shawwal", "أعراس شوال", "Weddings after Eid", fitr + d(days=5), fitr + d(days=35), 30,
             _f("wedding", "perfume", "beauty", "gifts"), lambda x: x[1]),
        make("hajj", "موسم الحج", "Hajj", adha - d(days=35), adha - d(days=2), 30, _f("hajj", "travel"), lambda x: x[2]),
        make("eid_adha", "عيد الأضحى", "Eid al-Adha", adha - d(days=12), adha + d(days=3), 30,
             _f("meat", "spices", "clothes", "kids_clothes", "sweets", "perfume", "gifts", "kitchen"), lambda x: x[2]),
    ]


def _civil(year: int, country: str) -> list[Season]:
    d = timedelta
    south, muslim = country in SOUTH, country in MUSLIM or not country

    def make(key, ar, en, start, end, lead, tags, day=None):
        def back(x):
            return x.replace(year=x.year - 1) if (x.month, x.day) != (2, 29) else x.replace(year=x.year - 1, day=28)
        return Season(key, ar, en, start, end, start - d(days=lead), tags, False, (back(start), back(end)), day)

    winter = (date(year, 6, 1), date(year, 8, 31)) if south else (date(year, 11, 15), date(year + 1, 2, 28))
    summer = (date(year, 11, 15), date(year + 1, 2, 28)) if south else (date(year, 5, 15), date(year, 9, 10))
    out = [make("summer", "الصيف", "Summer", *summer, 45,
                _f("cooling", "summer_wear", "cold_drinks", "ice_cream", "sun_care", "travel"))]
    if country not in TROPICAL:
        out.append(make("winter", "الشتاء", "Winter", *winter, 45,
                        _f("winter_wear", "heating", "cold_remedy", "hot_drinks", "rain")))
    if not south:
        out.append(make("summer_weddings", "أعراس الصيف", "Summer weddings", date(year, 6, 15), date(year, 9, 5), 30,
                        _f("wedding", "gifts", "perfume", "beauty")))
    m, day = _SCHOOL.get(country, (1, 25) if south else (9, 1))
    first = date(year, m, day)
    out.append(make("school", "العودة إلى المدارس", "Back to school", first - d(days=21), first + d(days=14), 35, _f("school"), first))
    nov = date(year, 11, 1)
    friday = nov + d(days=(4 - nov.weekday()) % 7 + 21)
    out.append(make("november_deals", "تخفيضات نوفمبر", "November deals", friday - d(days=7), friday + d(days=3), 30,
                    _f("electronics", "clothes", "kitchen"), friday))
    if country in _NATIONAL:
        m, day, ar, en = _NATIONAL[country]
        out.append(make("national", ar, en, date(year, m, day) - d(days=10), date(year, m, day), 25, _f("national"), date(year, m, day)))
    if muslim:
        out.append(make("mothers_day", "عيد الأم", "Mother's Day", date(year, 3, 11), date(year, 3, 21), 20,
                        _f("gifts", "flowers", "perfume"), date(year, 3, 21)))
    else:
        out.append(make("christmas", "عيد الميلاد ورأس السنة", "Christmas and New Year", date(year, 12, 1), date(year, 12, 31),
                        45, _f("christmas", "gifts", "toys", "sweets", "perfume", "electronics")))
        out.append(make("valentine", "عيد الحب", "Valentine's Day", date(year, 2, 4), date(year, 2, 14), 20,
                        _f("flowers", "gifts", "sweets"), date(year, 2, 14)))
    return out


def calendar(today: date, country: str = "", ahead: int = 150) -> list[Season]:
    """Seasons running now or beginning within [ahead] days, nearest first.
    The Muslim seasons are left out where they move no market."""
    country = (country or "").upper()
    out = []
    h = hijri.of(today)
    if h and (country in MUSLIM or not country):
        out += _moon(h[0]) + _moon(h[0] + 1)
    for y in (today.year - 1, today.year, today.year + 1):
        out += _civil(y, country)
    seen, keep = set(), []
    for s in sorted(out, key=lambda s: (max(s.start, today), s.end)):
        if s.end < today or (s.start - today).days > ahead or s.key in seen:
            continue
        seen.add(s.key)
        keep.append(s)
    return keep


def next_of(key: str, today: date, country: str = "") -> Optional[Season]:
    """The running or next season of this name, however far it is."""
    country = (country or "").upper()
    h = hijri.of(today)
    pool = [*(_moon(h[0]) + _moon(h[0] + 1) if h else []),
            *(s for y in (today.year - 1, today.year, today.year + 1) for s in _civil(y, country))]
    pool = [s for s in pool if s.key == key and s.end >= today]
    return min(pool, key=lambda s: s.start) if pool else None


def of_tags(tags, seasons: list[Season]) -> list[Season]:
    tags = set(tags or ())
    return [s for s in seasons if tags & s.tags]


#: Goods that belong to one season and stand still outside it.
ONE_SEASON = {"cooling": "summer", "summer_wear": "summer", "heating": "winter", "winter_wear": "winter",
              "school": "school", "ramadan_decor": "ramadan", "hajj": "hajj", "national": "national"}


def only_season(tags, today: date, country: str = "") -> Optional[Season]:
    """The one season these goods wait for (running or next), if they have one."""
    keys = {ONE_SEASON[t] for t in tags or () if t in ONE_SEASON}
    return next_of(keys.pop(), today, country) if len(keys) == 1 else None


KEYS = {"ramadan": "رمضان", "eid_fitr": "عيد الفطر", "eid_adha": "عيد الأضحى", "hajj": "الحج",
        "weddings_shawwal": "أعراس شوال", "summer": "الصيف", "winter": "الشتاء", "summer_weddings": "أعراس الصيف",
        "school": "المدارس", "november_deals": "تخفيضات نوفمبر", "national": "اليوم الوطني", "mothers_day": "عيد الأم",
        "christmas": "عيد الميلاد ورأس السنة", "valentine": "عيد الحب"}
