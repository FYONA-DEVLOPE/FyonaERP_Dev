#!/usr/bin/env python3
"""Build the marketers' geography files (owner 21-12-2026).

    python tools/partners/build_geo.py <geo-src dir>

Input (GeoNames dumps, CC-BY 4.0): countryInfo.txt, admin1CodesASCII.txt,
admin2Codes.txt, cities500.txt; Arabic names: ar_names.tsv (GeoNames
alternate names) and ar_wd.tsv (Wikidata labels by GeoNames id).
Output: backend/app/data/geo/countries.json and <CC>.json.gz —
country → governorate (admin1) → areas (admin2, or the governorate's towns
where the country has no second level).

Rules: Israel is never written. Palestine has its sixteen governorates with
their towns, and the Palestinian cities of the 1948 interior as a region.
"""
import gzip
import json
import math
import os
import re
import sys

SRC = sys.argv[1]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "backend", "app", "data", "geo")
os.makedirs(OUT, exist_ok=True)

ARABIC = re.compile(r"^[\u0621-\u064A\u0660-\u0669 \-'’0-9()]+$")


def tsv(name):
    with open(os.path.join(SRC, name), encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("#") or not line.strip():
                continue
            yield line.rstrip("\n").split("\t")


MARKS = re.compile("[\u064B-\u0652\u0670\u0640\u200e\u200f\u202a-\u202e]")


def tidy(name):
    """Arabic as people type it: no vowel marks, no stretching, no hidden marks."""
    return re.sub(r"\s+", " ", MARKS.sub("", name).replace("ٱ", "ا")).strip()


ar = {}
for f in ("ar_wd.tsv", "ar_names.tsv"):          # GeoNames' own name wins
    if os.path.isfile(os.path.join(SRC, f)):
        for p in tsv(f):
            if len(p) == 2 and ARABIC.match(tidy(p[1])):
                ar[p[0]] = tidy(p[1])


def key(name):
    """An English place name reduced to what two spellings share."""
    import unicodedata
    n = unicodedata.normalize("NFKD", name.lower())
    n = "".join(ch for ch in n if ch.isalnum() or ch == " ")
    n = re.sub(r"\b(district|governorate|city|directorate)\b", "", n)
    n = re.sub(r"\b(al|ash|as|at|ad|adh|az|ar|an|el)\s+", "", " " + n)
    return re.sub(r"[aeiou\s]", "", n.replace("ee", "i").replace("oo", "u").replace("q", "k").replace("dh", "d"))


# Second-level names by the divisions' English names (Wikidata lists of a
# country's districts): adm_<CC>.tsv = en, ar, parent en, geonames id.
BY_NAME = {}
for f in sorted(os.listdir(SRC)):
    if f.startswith("adm_") and f.endswith(".tsv"):
        cc = f[4:6]
        for p in tsv(f):
            p += [""] * (4 - len(p))
            if not ARABIC.match(tidy(p[1])):
                continue
            if p[3]:
                ar.setdefault(p[3], tidy(p[1]))
            if p[0]:
                BY_NAME.setdefault(cc, {}).setdefault(key(p[0]), tidy(p[1]))


def named(cc, gid, en):
    if gid in ar:
        return ar[gid]
    table = BY_NAME.get(cc)
    if not table:
        return None
    k = key(en)
    if k in table:
        return table[k]
    import difflib
    near = difflib.get_close_matches(k, list(table), n=1, cutoff=0.84)
    return table[near[0]] if near else None

# Country names the users' app already shows (hand-checked Arabic).
dart = open(os.path.join(ROOT, "lib", "core", "utils", "country_names.dart"), encoding="utf-8").read()
ar_part, en_part = dart.split("_countryNamesEn", 1) if "_countryNamesEn" in dart else (dart, "")
C_AR = dict(re.findall(r"'([A-Z]{2})':\s*'([^']+)'", ar_part))
C_EN = dict(re.findall(r"'([A-Z]{2})':\s*'([^']+)'", en_part))
C_AR.update({"PS": "فلسطين", "SY": "سوريا"})
C_EN.update({"PS": "Palestine"})

PREFIX = ("محافظة ", "مديرية ", "منطقة ", "قضاء ", "ولاية ", "إمارة ", "مقاطعة ", "إقليم ", "مركز ", "قسم ")


def clean(name, strip=True):
    name = re.sub(r"\s+", " ", name).strip()
    if strip:
        for p in PREFIX:
            if name.startswith(p) and len(name) - len(p) >= 2:
                return name[len(p):]
    return name


def en_clean(name):
    return re.sub(r"\s+(Governorate|District|Province|Region|Municipality)$", "", name).strip() or name


def city_ar(p):
    if p[0] in ar:
        return ar[p[0]]
    for alt in p[3].split(","):
        alt = tidy(alt)
        if len(alt) >= 2 and ARABIC.match(alt):
            return alt
    return None


countries = {}
for p in tsv("countryInfo.txt"):
    code = p[0]
    if code == "IL" or int(p[7] or 0) <= 0:
        continue
    gid = p[16]
    countries[code] = {"code": code, "ar": C_AR.get(code) or ar.get(gid) or p[4], "en": C_EN.get(code) or p[4]}

admin1 = {}
for p in tsv("admin1CodesASCII.txt"):
    cc, a1 = p[0].split(".", 1)
    admin1.setdefault(cc, []).append((a1, p[1], p[3]))
admin2 = {}
for p in tsv("admin2Codes.txt"):
    cc, a1, a2 = p[0].split(".", 2)
    admin2.setdefault((cc, a1), []).append((a2, p[1], p[3]))
cities = {}
ps_cities = []
for p in tsv("cities500.txt"):
    if p[8] == "PS":
        ps_cities.append(p)
    cities.setdefault((p[8], p[10]), []).append(p)


def uniq(rows):
    """[id, ar, en] rows, no two with the same Arabic name."""
    seen, out = set(), []
    for r in rows:
        k = r[1]
        if k in seen:
            continue
        seen.add(k)
        out.append(r)
    return out


def towns(cc, a1, cap=400):
    rows = sorted(cities.get((cc, a1), []), key=lambda p: -int(p[14] or 0))[:cap]
    return [[p[0], clean(city_ar(p) or p[1], False), p[1]] for p in rows]


# Governorates whose source spelling is poor: written by hand.
R_AR = {"YE.01": "أبين", "YE.02": "عدن", "YE.03": "المهرة", "YE.04": "حضرموت", "YE.05": "شبوة",
        "YE.08": "الحديدة", "YE.10": "المحويت", "YE.11": "ذمار", "YE.14": "مأرب", "YE.15": "صعدة",
        "YE.16": "صنعاء", "YE.18": "الضالع", "YE.19": "عمران", "YE.20": "البيضاء", "YE.21": "الجوف",
        "YE.22": "حجة", "YE.23": "إب", "YE.24": "لحج", "YE.25": "تعز", "YE.26": "أمانة العاصمة",
        "YE.27": "ريمة", "YE.28": "أرخبيل سقطرى", "SA.13": "حائل"}


def build(cc):
    regs = []
    for a1, en, gid in admin1.get(cc, []):
        areas = [[g, clean(named(cc, g, n) or n), en_clean(n)] for _, n, g in admin2.get((cc, a1), [])]
        if len(areas) < 3:
            areas += towns(cc, a1)
        regs.append([f"{cc}.{a1}", R_AR.get(f"{cc}.{a1}") or clean(ar.get(gid) or en), en_clean(en), uniq(areas)])
    if not regs:      # a small country with no divisions: itself, with its towns
        rows = [p for (c, _), ps in cities.items() if c == cc for p in ps]
        rows.sort(key=lambda p: -int(p[14] or 0))
        regs.append([f"{cc}.0", countries[cc]["ar"], countries[cc]["en"],
                     uniq([[p[0], clean(city_ar(p) or p[1], False), p[1]] for p in rows[:400]])])
    return regs


INTERIOR = [("القدس الغربية", "West Jerusalem"), ("حيفا", "Haifa"), ("يافا", "Jaffa"), ("عكا", "Acre"),
            ("الناصرة", "Nazareth"), ("صفد", "Safad"), ("طبريا", "Tiberias"), ("بيسان", "Beisan"),
            ("اللد", "Lydda"), ("الرملة", "Ramla"), ("بئر السبع", "Beersheba"), ("عسقلان (المجدل)", "Asqalan"),
            ("أسدود", "Isdud"), ("أم الفحم", "Umm al-Fahm"), ("الطيبة", "Taybeh"), ("الطيرة", "Tira"),
            ("شفاعمرو", "Shefa-Amr"), ("سخنين", "Sakhnin"), ("طمرة", "Tamra"), ("عرابة البطوف", "Arraba"),
            ("باقة الغربية", "Baqa al-Gharbiyye"), ("قلنسوة", "Qalansawe"), ("كفر قاسم", "Kafr Qasim"),
            ("رهط", "Rahat"), ("المغار", "Maghar"), ("كفر كنا", "Kafr Kanna"), ("الطنطورة", "Tantura"),
            ("قيسارية", "Qisarya"), ("أم الرشراش", "Umm al-Rashrash"), ("النقب", "Naqab")]
PS_AR = {"7828733": "جنين", "7870260": "رفح", "7870263": "شمال غزة", "7870268": "دير البلح",
         "7870463": "بيت لحم", "7870555": "نابلس", "7870644": "طولكرم", "7870648": "طوباس",
         "7870649": "قلقيلية", "7870652": "سلفيت", "7870653": "أريحا", "7870654": "القدس",
         "7870657": "رام الله والبيرة", "7870658": "الخليل", "7871092": "خان يونس", "11184609": "غزة"}
TRANSLIT = re.compile("[āīūḩţşḑ‘’z̧]")


def dist(a, b):
    return math.hypot(float(a[4]) - float(b[4]), (float(a[5]) - float(b[5])) * 0.85)


def palestine():
    govs = {}
    for a1 in ("WE", "GZ"):
        for a2, en, gid in admin2.get(("PS", a1), []):
            govs[a2] = {"a1": a1, "en": en, "gid": gid, "rows": []}
    placed = [p for p in ps_cities if p[11] in govs]
    for p in placed:
        govs[p[11]]["rows"].append(p)
    for p in ps_cities:
        # Unplaced towns: only Arab towns (never a settlement), by the nearest placed town.
        if p[11] in govs or p[7] == "STLMT" or not (TRANSLIT.search(p[1]) and city_ar(p)):
            continue
        near = min((q for q in placed if q[10] == p[10]), key=lambda q: dist(p, q), default=None)
        if near is not None:
            govs[near[11]]["rows"].append(p)
    order = ["7870654", "7870657", "7870555", "7870658", "7870463", "7828733", "7870644", "7870649",
             "7870648", "7870652", "7870653", "11184609", "7870263", "7870268", "7871092", "7870260"]
    regs = []
    for a2 in order:
        g = govs[a2]
        rows = sorted(g["rows"], key=lambda p: -int(p[14] or 0))
        regs.append([f"PS.{a2}", PS_AR[a2], en_clean(g["en"]),
                     uniq([[p[0], clean(city_ar(p), False), p[1]] for p in rows if city_ar(p)])])
    regs.append(["PS.48", "الداخل الفلسطيني (48)", "Palestinian interior (1948)",
                 [[f"PS48{i:02d}", a, e] for i, (a, e) in enumerate(INTERIOR, 1)]])
    return regs


total_r = total_a = no_ar = 0
for cc in sorted(countries):
    regs = palestine() if cc == "PS" else build(cc)
    regs = [r for r in regs if r[1]]
    total_r += len(regs)
    total_a += sum(len(r[3]) for r in regs)
    no_ar += sum(1 for r in regs for a in r[3] if not ARABIC.match(a[1]))
    with gzip.open(os.path.join(OUT, f"{cc}.json.gz"), "wt", encoding="utf-8", compresslevel=9) as fh:
        json.dump(regs, fh, ensure_ascii=False, separators=(",", ":"))
assert "IL" not in countries and not os.path.exists(os.path.join(OUT, "IL.json.gz"))
with open(os.path.join(OUT, "countries.json"), "w", encoding="utf-8") as fh:
    json.dump(sorted(countries.values(), key=lambda c: c["ar"]), fh, ensure_ascii=False, separators=(",", ":"))
print(f"countries {len(countries)} · governorates {total_r} · areas {total_a} · areas without Arabic {no_ar}")
