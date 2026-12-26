"""What a product IS, from its name in any language, dialect or trade spelling
(owner 26-12-2026), and what public sources say about it.

The model only recognises: it answers from closed lists (sector, season
marks) and says «unknown» when a name tells nothing. It is given product
names and nothing else — no shop, no figures. A public source is asked about
the common English name of the kind of goods, never the merchant's own text.
Answers live in this process' memory only.
"""
from __future__ import annotations

import asyncio
import re
import time
from collections import OrderedDict
from datetime import date
from typing import Iterable, Optional

from app.core.logging import get_logger
from app.domain.services import falcon_engine as eng
from app.domain.services.falcon_seasons import TAGS

logger = get_logger("falcon_identity")

SECTORS = {
    "grocery": ("مواد غذائية", "Groceries"), "fresh": ("خضار وفواكه", "Fresh produce"),
    "meat_fish": ("لحوم وأسماك", "Meat and fish"), "bakery_sweets": ("مخبوزات وحلويات", "Bakery and sweets"),
    "drinks": ("مشروبات", "Drinks"), "coffee_tea": ("قهوة وشاي", "Coffee and tea"),
    "dairy": ("ألبان ومجمدات", "Dairy and frozen"), "spices_nuts": ("بهارات ومكسرات", "Spices and nuts"),
    "cleaning": ("منظفات", "Cleaning"), "personal_care": ("عناية شخصية", "Personal care"),
    "beauty": ("تجميل", "Beauty"), "perfume": ("عطور وبخور", "Perfume and incense"),
    "pharmacy": ("أدوية وصحة", "Pharmacy and health"), "medical": ("مستلزمات طبية", "Medical supplies"),
    "baby": ("مستلزمات أطفال", "Baby care"), "toys": ("ألعاب", "Toys"), "men_wear": ("ملابس رجالية", "Men's wear"),
    "women_wear": ("ملابس نسائية", "Women's wear"), "kids_wear": ("ملابس أطفال", "Kids' wear"),
    "shoes_bags": ("أحذية وحقائب", "Shoes and bags"), "fabrics": ("أقمشة وخياطة", "Fabrics and tailoring"),
    "jewelry_watches": ("ذهب وساعات وإكسسوارات", "Jewellery and watches"), "phones": ("جوالات وملحقاتها", "Phones and accessories"),
    "computers": ("كمبيوتر وشبكات", "Computers and networks"), "electronics": ("إلكترونيات", "Electronics"),
    "appliances": ("أجهزة منزلية", "Home appliances"), "home_kitchen": ("أدوات منزلية", "Home and kitchen"),
    "furniture": ("أثاث ومفارش وسجاد", "Furniture, carpets and bedding"), "building": ("مواد بناء", "Building materials"),
    "plumbing_electric": ("سباكة وكهرباء", "Plumbing and electrical"), "tools": ("عدد وأدوات", "Tools"),
    "solar": ("طاقة شمسية وبطاريات", "Solar and batteries"), "auto_parts": ("قطع غيار وزيوت سيارات", "Auto parts and oils"),
    "farming": ("زراعة", "Farming"), "livestock": ("مواشي وأعلاف", "Livestock and feed"), "pets": ("حيوانات أليفة", "Pets"),
    "stationery": ("قرطاسية وكتب", "Stationery and books"), "sports": ("رياضة ورحلات", "Sports and outdoors"),
    "gifts_flowers": ("هدايا وورود", "Gifts and flowers"), "tobacco": ("تبغ", "Tobacco"), "qat": ("قات", "Qat"),
    "packaging": ("تغليف ومستهلكات", "Packaging"), "industrial": ("معدات ومواد صناعية", "Industrial"),
    "restaurant": ("وجبات ومطاعم", "Restaurant food"), "services": ("خدمات", "Services"), "other": ("أخرى", "Other"),
}

# Enough for the shop to work when the model is away: common words → sector,
# season marks. Whole words only.
_WORDS: list[tuple[str, str, str]] = [
    ("ارز رز بسمتي مندي عيش rice basmati", "grocery", "ramadan_food"),
    ("سكر دقيق طحين مكرونه معكرونه شعيريه شوربه شوفان عدس فول حمص زيت سمن صلصه تونه معلبات sugar flour pasta oil oats lentils tuna",
     "grocery", "ramadan_food"),
    ("تمر تمور عجوه سكري خلاص dates", "spices_nuts", "ramadan_food"),
    ("فيمتو تانج عصير عصاير شراب بيبسي كولا ميرندا سفن مويه مياه ماء juice cola pepsi water", "drinks", "cold_drinks,ramadan_food"),
    ("شاي شاهي قهوه بن نسكافيه كاكاو سحلب tea coffee cocoa", "coffee_tea", "hot_drinks,ramadan_food"),
    ("حليب لبن زبادي جبن جبنه قشطه milk yogurt cheese", "dairy", "ramadan_food"),
    ("ايسكريم مثلجات icecream", "dairy", "ice_cream"),
    ("بسكويت شوكولاته شوكولا كيك حلويات حلاوه بقلاوه كعك معمول biscuit chocolate cake candy sweets", "bakery_sweets", "sweets"),
    ("مكسرات لوز فستق كاجو زبيب بهارات كمون فلفل هيل كركم nuts almond spice", "spices_nuts", "sweets,spices"),
    ("طماطم بطاطس بطاط بصل خيار موز تفاح برتقال عنب مانجو tomato potato onion banana apple", "fresh", ""),
    ("لحم لحمه دجاج سمك تونه خروف meat chicken fish", "meat_fish", "meat"),
    ("صابون كلوركس ديتول تايد منظف معطر مناديل soap detergent bleach tissue", "cleaning", "cleaning"),
    ("شامبو معجون فرشاه مزيل shampoo toothpaste", "personal_care", ""),
    ("عطر عطور بخور عود مسك دهن perfume oud", "perfume", "perfume,gifts"),
    ("مكياج روج كحل حناء كريم makeup lipstick henna", "beauty", "beauty"),
    ("بنادول باراسيتامول فيتامين دواء حبوب panadol paracetamol vitamin", "pharmacy", "cold_remedy"),
    ("حفاض حفاضات بامبرز رضاعه diapers pampers", "baby", ""),
    ("لعبه العاب دميه toy toys doll lego", "toys", "toys"),
    ("ثوب ثياب قميص بنطلون فنيله شماغ غتره معوز shirt trousers jeans", "men_wear", "clothes"),
    ("عبايه عبايا فستان بلوزه تنوره حجاب جلابيه abaya dress skirt", "women_wear", "clothes"),
    ("بطانيه بطانيات لحاف blanket quilt", "home_kitchen", "winter_wear,home_textile"),
    ("جاكيت كوت معطف سويتر كنزه جوارب jacket coat sweater", "men_wear", "winter_wear,clothes"),
    ("حذاء احذيه جزمه جزم صندل شبشب شنطه حقيبه shoes sandal bag", "shoes_bags", "clothes"),
    ("مكيف مكيفات مروحه مراوح مبرد fan ac conditioner cooler", "appliances", "cooling"),
    ("دفايه دفايات سخان مدفاه heater", "appliances", "heating"),
    ("جوال جوالات هاتف موبايل ايفون سامسونج شاحن سماعه سماعات كفر phone iphone charger headphones earbuds", "phones", "electronics"),
    ("لابتوب كمبيوتر طابعه راوتر laptop computer printer router", "computers", "electronics"),
    ("قدر قدور صحن صحون كاسات ملاعق دله ترمس قلايه خلاط pot plate cups blender", "home_kitchen", "kitchen"),
    ("سجاد مفرش مفارش ستاره كنب carpet curtain sofa", "furniture", "home_textile"),
    ("اسمنت حديد دهان بويه طلاء بلاط رمل cement paint tile", "building", "building"),
    ("ماسوره حنفيه خلاطات سلك مفتاح لمبه لمبات pipe tap wire bulb", "plumbing_electric", "building"),
    ("بطاريه بطاريات لوح الواح انفرتر battery solar inverter", "solar", ""),
    ("كفرات فلتر اطار اطارات tyre tire filter brake", "auto_parts", ""),
    ("دفتر دفاتر قلم اقلام كراس ممحاه مسطره notebook pen pencil", "stationery", "school"),
    ("بذور سماد مبيد seeds fertilizer", "farming", "farming"),
    ("علف اعلاف شعير feed barley", "livestock", ""),
    ("قات qat", "qat", ""),
    ("سجاير سجائر دخان معسل cigarettes", "tobacco", ""),
]
_LOCAL = {w: (sector, tuple(t for t in tags.split(",") if t)) for words, sector, tags in _WORDS for w in words.split()}

_CACHE: "OrderedDict[str, dict]" = OrderedDict()
_CACHE_MAX = 20000
BATCH = 25


def local(name: str) -> dict:
    for w in eng.fold(name).split():
        hit = _LOCAL.get(w) or _LOCAL.get(eng._stem(w))
        if hit:
            return {"ar": "", "en": "", "sector": hit[0], "tags": list(hit[1]), "buyers": "", "names": [],
                    "known": True, "source": "words"}
    return {"ar": "", "en": "", "sector": "other", "tags": [], "buyers": "", "names": [], "known": False, "source": "words"}


_PROMPT = """You are an expert in goods sold everywhere, in every trade, with deep knowledge of Arab markets: dialect and folk names (Yemen, Gulf, Syria, Egypt, Iraq, Sudan, Maghreb), brand names, transliterations, abbreviations and misspellings, and names in any language.
You get numbered product names from a shop. For EACH number write exactly ONE line, fields separated by |

number|common Arabic name|common English name|sector|season marks|who buys it (Arabic, max 5 words)|other names, separated by ;|sure

- Common names: what the thing IS, generic, 1-4 words, no size, no brand (Indomie → شعيرية سريعة التحضير / instant noodles).
- sector: exactly one of: {sectors}
  (pulses, rice, flour, oil, sugar, canned food, honey → grocery; sunglasses, belts, daggers (جنبية), rings, watches → jewelry_watches; carpets, bed sheets, curtains → furniture; candles, decoration → gifts_flowers; animal feed → livestock; tents, camping, fishing gear → sports; chargers, cables and power banks for phones → phones; sewing and other machines → industrial)
- season marks, from: {tags}. Give a mark when the product IS one of the goods described by it (every garment, shoe, abaya or shemagh → clothes; every sweet or biscuit → sweets; a garment only for cold weather → winter_wear and clothes). Up to 3 marks. None for goods that belong to no mark. Never by loose association.
- other names: up to 4 real other names people use for it (dialect, English, a well known brand).
- sure: high when you are certain, low when it is a guess, unknown when the name tells nothing (then leave the other fields empty; NEVER guess).
Words that mislead: معوز = a Yemeni men's wrap garment (futa); عيش = rice in the Gulf and Yemen («عيش أبو كاس» is a rice brand), bread in Egypt; شملان, شميز, بز = garments; مقرمة, ستارة صنعانية, لثمة = women's head and face covers in Yemen; شمة = snuff tobacco; دبة = a cylinder or jerrycan; بطة, دجاجة may be a brand picture. A brand you do not know after a clear word (بطانية مورا) is still that thing.
No heading, no comment, nothing else."""


#: Season marks the model at times writes in the sector's place.
_SECTOR_ALIAS = {"home_textile": "furniture", "gifts": "gifts_flowers", "flowers": "gifts_flowers", "kitchen": "home_kitchen",
                 "clothes": "men_wear", "kids_clothes": "kids_wear", "sweets": "bakery_sweets", "meat": "meat_fish",
                 "spices": "spices_nuts", "school": "stationery", "cooling": "appliances", "heating": "appliances",
                 "jewelry": "jewelry_watches", "accessories": "jewelry_watches"}


def _parse_lines(text: str, names: list[str]) -> dict[str, dict]:
    out = {}
    for line in str(text or "").splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 4 or not re.fullmatch(r"\d+\.?", cells[0]):
            continue
        i = int(cells[0].rstrip(".")) - 1
        if not 0 <= i < len(names):
            continue
        cells += [""] * (8 - len(cells))
        sure = cells[7].lower() or "low"
        sector = cells[3].lower()
        sector = _SECTOR_ALIAS.get(sector, sector if sector in SECTORS else "other")
        known = sure != "unknown" and bool(cells[1] or cells[2])
        if not known:
            out[names[i]] = {"ar": "", "en": "", "sector": "other", "tags": [], "buyers": "", "names": [],
                             "known": False, "source": "model"}
            continue
        out[names[i]] = {
            "ar": cells[1][:60], "en": cells[2][:60], "sector": sector,
            "tags": [t for t in re.split(r"[,;\s]+", cells[4].lower()) if t in TAGS] if sure != "low" else [],
            "buyers": cells[5][:60], "names": [n.strip()[:40] for n in re.split(r"[;؛،,]", cells[6]) if n.strip()][:4],
            "known": True, "sure": sure, "source": "model"}
    return out


async def _ask(names: list[str], timeout: float, think: bool = False) -> dict[str, dict]:
    from app.core.config import settings
    from app.domain.services import sara_model
    if not (settings.SARA_API_KEY or settings.DEEPSEEK_API_KEY):
        return {}
    prompt = _PROMPT.format(sectors=", ".join(SECTORS), tags="; ".join(f"{k} ({v})" for k, v in TAGS.items()))
    try:
        res = await asyncio.wait_for(sara_model.client().with_options(timeout=timeout, max_retries=0).chat.completions.create(
            model=settings.SARA_MODEL, temperature=0, max_tokens=120 * len(names) + (3000 if think else 200),
            messages=[{"role": "system", "content": prompt},
                      {"role": "user", "content": "\n".join(f"{i}. {n}" for i, n in enumerate(names, 1))}],
            **({"reasoning_effort": "medium"} if think else {}),
            extra_body={"thinking": {"type": "enabled" if think else "disabled"}}), timeout)
        return _parse_lines(res.choices[0].message.content, names)
    except Exception as exc:  # noqa: BLE001 - the words above still work
        logger.warning("falcon_identity_failed", error=type(exc).__name__, names=len(names))
        return {}


async def identify(names: Iterable[str], *, limit: int = 200, timeout: float = 14.0,
                   careful: bool = False) -> dict[str, dict]:
    """{name: what it is} for every name; the first [limit] unknown ones are
    read by the model, the rest by the words above. [careful]: what it was
    not sure of is thought over a second time (one product, or a few)."""
    todo, out = [], {}
    for n in dict.fromkeys(names):
        key = eng.name_key(n)
        # What only the words above knew is asked again when it matters.
        if key in _CACHE and not (careful and _CACHE[key]["source"] == "words" and _readable(n)):
            _CACHE.move_to_end(key)
            out[n] = _CACHE[key]
        else:
            todo.append(n)
    ask = todo[:limit]
    parts = [ask[i:i + BATCH] for i in range(0, len(ask), BATCH)]
    found: dict[str, dict] = {}
    for part in await asyncio.gather(*(_ask([_one_line(n) for n in p], timeout) for p in parts)):
        found.update(part)
    unsure = [_one_line(n) for n in ask if (found.get(_one_line(n)) or {}).get("sure", "low") == "low"
              and _readable(n)]
    if careful and unsure and found:
        for n, v in (await _ask(unsure[:3], min(timeout, 9), think=True)).items():
            if v["known"]:
                found[n] = v
    for n in ask:
        v = found.get(_one_line(n))
        if v is None:
            continue
        if not v["known"]:
            v = {**local(n), "source": "words"}
        _CACHE[eng.name_key(n)] = v
        while len(_CACHE) > _CACHE_MAX:
            _CACHE.popitem(last=False)
    for n in todo:
        out[n] = _CACHE.get(eng.name_key(n)) or local(n)
    return out


def _readable(name: str) -> bool:
    return any(len(w) > 2 and not any(c.isdigit() for c in w) for w in eng.fold(name).split())


def _one_line(name: str) -> str:
    return re.sub(r"[|\n\r]+", " ", name)[:120]


# ── public sources ────────────────────────────────────────────────────────
_AGENT = {"User-Agent": "FYONA-Falcon/1.0 (product lookup)"}
_MARKET: "OrderedDict[str, tuple[float, dict]]" = OrderedDict()


async def _get(client, url: str, params: Optional[dict] = None) -> Optional[dict]:
    for wait in (0.6, None):
        try:
            r = await client.get(url, params=params)
            if r.status_code == 200:
                return r.json()
            if r.status_code == 404:
                return {}
        except Exception:  # noqa: BLE001 - a source that is away is simply not quoted
            pass
        if wait is None:
            break
        await asyncio.sleep(wait)
    raise ConnectionError(url.split("/")[2])


async def _views(client, project: str, title: str, today: date) -> list[tuple[str, int]]:
    from urllib.parse import quote
    end = date(today.year, today.month, 1)
    start = date(end.year - 2, end.month, 1)
    data = await _get(client, "https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/"
                              f"{project}/all-access/user/{quote(title.replace(' ', '_'), safe='')}/monthly/"
                              f"{start:%Y%m%d}00/{end:%Y%m%d}00")
    return [(i["timestamp"][:6], int(i["views"])) for i in (data or {}).get("items", [])
            if i["timestamp"][:6] < f"{end:%Y%m}"]


async def _all_views(client, project: str, today: date) -> list[int]:
    """Every page of the encyclopedia together: what a change is measured
    against (its whole traffic falls or grows from year to year)."""
    end = date(today.year, today.month, 1)
    data = await _get(client, "https://wikimedia.org/api/rest_v1/metrics/pageviews/aggregate/"
                              f"{project}/all-access/user/monthly/{end.year - 2}{end.month:02d}0100/{end:%Y%m%d}00")
    return [int(i["views"]) for i in (data or {}).get("items", []) if i["timestamp"][:6] < f"{end:%Y%m}"]


def _same_word(a: str, b: str) -> bool:
    return a.rstrip("s") == b.rstrip("s") or (len(a) > 5 and len(b) > 5 and a[:6] == b[:6])


async def market(english: str, sector: str, today: date, timeout: float = 9.0) -> Optional[dict]:
    """How many people look this kind of goods up, year on year, with links.
    A reading of public interest — never presented as sales."""
    import httpx
    key = eng.name_key(english)
    if not key:
        return None
    hit = _MARKET.get(key)
    if hit and time.time() - hit[0] < 86400:
        return hit[1] or None

    async def run() -> Optional[dict]:
        async with httpx.AsyncClient(timeout=timeout, headers=_AGENT, follow_redirects=True) as c:
            found = await _get(c, "https://en.wikipedia.org/w/api.php", {
                "action": "query", "format": "json", "generator": "search", "gsrsearch": english, "gsrlimit": 4,
                "prop": "langlinks|description", "lllang": "ar", "lllimit": 10})
            pages = sorted(((found or {}).get("query") or {}).get("pages", {}).values(), key=lambda p: p.get("index", 9))
            want = [w for w in eng.fold(english).split() if len(w) > 2]
            page = next((p for p in pages if any(_same_word(a, b) for a in want for b in eng.fold(p["title"]).split())), None)
            if page is None:
                return None
            arabic = next((x.get("*") for x in page.get("langlinks") or []), None)
            en, ar = await asyncio.gather(
                _views(c, "en.wikipedia", page["title"], today),
                _views(c, "ar.wikipedia", arabic, today) if arabic else asyncio.sleep(0, []))
            # A small readership proves nothing about a change.
            views = ar if len(ar) >= 24 and sum(v for _, v in ar[-24:]) >= 24000 else en
            whole = await _all_views(c, "ar.wikipedia" if views is ar else "en.wikipedia", today)
        if len(views) < 24 or len(whole) < 24 or sum(v for _, v in views[-24:]) < 12000:
            return None
        old, new = [v for _, v in views[-24:-12]], [v for _, v in views[-12:]]
        months = []
        for i, (stamp, _) in enumerate(views[-12:]):
            # A peak counts only when both years show it.
            if new[i] > 1.35 * sum(new) / 12 and old[i] > 1.35 * sum(old) / 12:
                months.append(int(stamp[4:]))
        from urllib.parse import quote
        arabic_used = views is ar
        title = arabic if arabic_used else page["title"]
        return {"title": title, "url": f"https://{'ar' if arabic_used else 'en'}.wikipedia.org/wiki/" + quote(title.replace(' ', '_')),
                "arabic": arabic_used, "yearly": sum(new), "change": (sum(new) / max(sum(old), 1)) / (sum(whole[-12:]) / max(sum(whole[-24:-12]), 1)) - 1, "peaks": months}
    try:
        out = await asyncio.wait_for(run(), timeout)
    except Exception:  # noqa: BLE001
        return None
    _MARKET[key] = (time.time(), out or {})
    while len(_MARKET) > 5000:
        _MARKET.popitem(last=False)
    return out
