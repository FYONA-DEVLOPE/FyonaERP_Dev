#!/usr/bin/env python3
"""Every place of every governorate (owner 22-12-2026: «جميع المناطق بدون أي
قصور» — Amanat Al Asimah alone has hundreds of quarters, not ten districts).

    PYTHONPATH=<dir with shapely> python3.12 tools/partners/build_geo_areas.py <geo-src dir>

First cut GeoNames by country (allCountries.txt is 1.7 GB):
    awk -F'\t' '($7=="P"||$8=="ADM3"||$8=="ADM4") && $9!="IL" && $9!="" {print > ("gn/" $9 ".txt")}' allCountries.txt

Run after ``build_geo.py``. Reads the governorates it wrote
(backend/app/data/geo/<CC>.json.gz, whose district ids never change) and
writes beside them ``areas/<CC>/<region id>.json.gz`` = [[id, ar, en], …] in
reading order: the districts, then cities, towns, quarters, neighbourhoods,
villages and hamlets.

Sources:
* GeoNames allCountries.txt (CC-BY 4.0): every populated place of the world
  with its governorate, and the sub-districts (ADM3/ADM4).
* OpenStreetMap (ODbL), for the Arab countries, where its names are Arabic
  and it knows the quarters of the cities: <geo-src>/osm/<CC>.json (place
  nodes, cut from the Geofabrik extracts by osm_places.py) and the
  governorates' outlines of geoBoundaries (<geo-src>/osm/gb/<CC>.ADM1.geojson)
  — both downloaded by <geo-src>/osm/fetch2.sh.

Israel is never written, nor a settlement; Palestine keeps its own lists.
"""
import collections
import gzip
import json
import os
import re
import sys

from shapely import STRtree, prepare
from shapely.geometry import Point, shape

SRC = sys.argv[1]
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "backend", "app", "data", "geo")
ARAB = "YE SA AE OM QA BH KW IQ SY JO LB PS EG SD LY TN DZ MA MR SO DJ KM".split()
CAP = 1500                      # places per governorate outside the Arab countries

ARABIC = re.compile(r"^[\u0621-\u064A\u0660-\u0669 \-'’0-9()./]+$")
HEBREW = re.compile("[\u0590-\u05FF]")
MARKS = re.compile("[\u064B-\u0652\u0670\u0640\u200e\u200f\u202a-\u202e]")
FOLD = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي"})


def tidy(name):
    return re.sub(r"\s+", " ", MARKS.sub("", name or "").replace("ٱ", "ا").replace("ـ", "")).strip()


def fold(name):
    return tidy(name).lower().translate(FOLD)


ar_by_id = {}
for f in ("ar_wd.tsv", "ar_names.tsv"):
    path = os.path.join(SRC, f)
    if os.path.isfile(path):
        for line in open(path, encoding="utf-8"):
            p = line.rstrip("\n").split("\t")
            if len(p) == 2 and ARABIC.match(tidy(p[1])):
                ar_by_id[p[0]] = tidy(p[1])

a2_gid = {}
for line in open(os.path.join(SRC, "admin2Codes.txt"), encoding="utf-8"):
    p = line.rstrip("\n").split("\t")
    a2_gid[p[0]] = p[3]

# ── GeoNames, one country at a time ──
SKIP = {"PPLH", "PPLQ", "PPLW", "PPLCH", "STLMT", "PPLF", "PPLR"}
G_RANK = {"PPLC": 1, "PPLA": 1, "PPLA2": 2, "PPLA3": 2, "PPLA4": 2, "PPLX": 3, "ADM3": 2, "ADM4": 3}


def geonames(cc):
    """The country's populated places and sub-districts (<geo-src>/gn/<CC>.txt,
    cut from allCountries.txt: class P, ADM3, ADM4)."""
    path = os.path.join(SRC, "gn", f"{cc}.txt")
    rows = []
    if cc == "IL" or not os.path.isfile(path):
        return rows
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            p = line.split("\t")
            if p[7] in SKIP:
                continue
            name_ar = ar_by_id.get(p[0])
            if name_ar is None and cc in ARAB:
                for alt in p[3].split(","):
                    alt = tidy(alt)
                    if len(alt) >= 2 and ARABIC.match(alt):
                        name_ar = alt
                        break
            rows.append((p[0], p[1], name_ar, float(p[4]), float(p[5]), p[7], p[10], p[11], int(p[14] or 0)))
    return rows


def region_key(cc, row):
    """The governorate id (as build_geo.py wrote it) of a GeoNames row."""
    if cc == "PS":
        gid = a2_gid.get(f"PS.{row[6]}.{row[7]}")
        return f"PS.{gid}" if gid else None
    return f"{cc}.{row[6]}" if row[6] else None


# ── OpenStreetMap ──
O_RANK = {"city": 1, "town": 2, "suburb": 3, "quarter": 3, "neighbourhood": 4, "village": 5, "hamlet": 6}


def outlines(cc):
    """[(shape, level, name)] of the country's governorates (geoBoundaries:
    <geo-src>/osm/gb/<CC>.ADM1.geojson; Palestine's governorates are ADM2)."""
    out = []
    for level in ((2,) if cc == "PS" else (1, 2)):
        path = os.path.join(SRC, "osm", "gb", f"{cc}.ADM{level}.geojson")
        if not os.path.isfile(path):
            continue
        try:
            feats = json.load(open(path, encoding="utf-8"))["features"]
        except (ValueError, KeyError):
            continue
        for f in feats:
            try:
                out.append((shape(f["geometry"]).buffer(0), level, (f.get("properties") or {}).get("shapeName", "")))
            except Exception:
                continue
    return out


def osm_rows(cc, known, gn):
    """{region id: [(rank, -population, id, ar, en)]} of the OSM places."""
    path = os.path.join(SRC, "osm", f"{cc}.json")
    if not os.path.isfile(path):
        return {}
    nodes = [e for e in json.load(open(path, encoding="utf-8")).get("elements", [])
             if e.get("type") == "node" and "lat" in e and (e.get("tags") or {}).get("place") in O_RANK]
    gpts = [Point(r[4], r[3]) for r in gn]
    gtree = STRtree(gpts) if gpts else None
    # Each outline is the governorate most of its GeoNames places belong to.
    shapes = []
    for shape, level, name in outlines(cc):
        if gtree is None:
            continue
        inside = collections.Counter()
        for i in gtree.query(shape, predicate="contains"):
            k = region_key(cc, gn[int(i)])
            if k in known:
                inside[k] += 1
        if not inside:
            continue
        top, n = inside.most_common(1)[0]
        if n >= 0.8 * sum(inside.values()):
            prepare(shape)
            shapes.append((shape.area, shape, top))
    shapes.sort(key=lambda s: s[0])                       # the smallest outline decides
    stree = STRtree([s[1] for s in shapes]) if shapes else None
    out = collections.defaultdict(list)
    placed = 0
    for e in nodes:
        t = e["tags"]
        name = tidy(t.get("name:ar") or "")
        raw = tidy(t.get("name") or "")
        if not name and raw and ARABIC.match(raw):
            name = raw
        if cc == "PS" and (HEBREW.search(raw) or (t.get("name:he") and not name)):
            continue                                        # never a settlement
        en = tidy(t.get("name:en") or t.get("int_name") or "")
        if not name:
            name = raw or en
        if len(name) < 2 or len(name) > 80:
            continue
        pt = Point(e["lon"], e["lat"])
        rid = None
        if stree is not None:
            hits = sorted(int(i) for i in stree.query(pt, predicate="within"))
            if hits:
                rid = shapes[hits[0]][2]
        if rid is None and gtree is not None:
            near = gn[int(gtree.nearest(pt))]
            if abs(near[3] - e["lat"]) + abs(near[4] - e["lon"]) < 0.25:
                rid = region_key(cc, near)
        if rid not in known:
            continue
        try:
            pop = int(re.sub(r"\D", "", t.get("population", "")) or 0)
        except ValueError:
            pop = 0
        out[rid].append((O_RANK[t["place"]], -pop, f"o{e['id']}", name, en or name))
        placed += 1
    print(f"  osm {cc}: {len(nodes)} places, {placed} placed, {len(shapes)} outlines", flush=True)
    return out


# Well-known quarters written by hand, so they are there whatever the maps
# call them (id = "h" + the governorate + a number that never changes).
BY_HAND = {
    "YE.26": ["حدة", "الحصبة", "شميلة", "عصر", "حزيز", "دار سلم", "نقم", "الجراف", "السنينة", "مذبح", "هائل",
              "شارع الستين", "شارع الخمسين", "بيت بوس", "الأصبحي", "سعوان", "الروضة", "باب اليمن", "القاع",
              "شارع الزبيري", "الدائري", "شارع الرباط", "الحي السياسي", "فج عطان", "عطان", "باب شعوب",
              "باب السباح", "مسيك", "ظهر حمير", "السائلة", "المطار", "جدر", "الجامعة", "المدينة الليبية",
              "سواد حنش", "شارع تعز", "الحثيلي", "قاع القيضي", "بيت معياد", "دارس", "النهضة", "الرقاص", "هبرة",
              "شملان", "التحرير", "شارع هائل", "شارع القاهرة", "شارع مأرب", "شارع خولان", "الخفجي", "الزراعة",
              "حي الأندلس", "السبعين", "الحشيشية", "بير عبيد", "صرف", "الجرداء", "قاع العلفي", "باب القاع",
              "بير العزب", "القادسية", "المشهد", "الصياح", "سوق علي محسن", "جولة عمران", "جولة آية", "ذهبان"],
}

total = files = 0
for fn in sorted(os.listdir(OUT)):
    if not re.match(r"^[A-Z]{2}\.json\.gz$", fn):
        continue
    cc = fn[:2]
    with gzip.open(os.path.join(OUT, fn), "rt", encoding="utf-8") as fh:
        regions = json.load(fh)
    known = {r[0] for r in regions}
    extra = collections.defaultdict(list)
    gn = geonames(cc)
    if cc in ARAB:
        for rid, rows in osm_rows(cc, known, gn).items():
            extra[rid] += rows
    for row in gn:
        rid = region_key(cc, row)
        if rid in known:
            name = row[2] or tidy(row[1])
            rank = G_RANK.get(row[5], 5) + (0 if cc not in ARAB or row[2] else 1)   # an Arabic name reads first
            extra[rid].append((rank, -row[8], row[0], name, tidy(row[1])))
    if len(regions) == 1 and regions[0][0].endswith(".0"):            # a country with no governorates
        for row in gn:
            extra[regions[0][0]].append((G_RANK.get(row[5], 5), -row[8], row[0], row[2] or tidy(row[1]), tidy(row[1])))
    os.makedirs(os.path.join(OUT, "areas", cc), exist_ok=True)
    for r in regions:
        rows = [[a[0], a[1], a[2]] for a in r[3]]                      # the districts first, ids unchanged
        seen = {fold(a[1]) for a in rows} | {a[0] for a in rows}
        for n, name in enumerate(BY_HAND.get(r[0], []), 1):
            if fold(name) not in seen:
                seen.add(fold(name))
                rows.append([f"h{r[0].replace('.', '')}{n:03d}", name, name])
        more = sorted(extra.get(r[0], []), key=lambda x: (x[0], x[1], x[3]))
        cap = None if cc in ARAB else CAP
        for rank, _pop, pid, name, en in more:
            k = fold(name)
            if not k or k in seen or pid in seen:
                continue
            seen.add(k)
            seen.add(pid)
            rows.append([pid, name[:120], (en or name)[:120]])
            if cap and len(rows) >= cap:
                break
        del r[4:]
        r.append(len(rows))
        path = os.path.join(OUT, "areas", cc, f"{r[0]}.json.gz")
        if len(rows) > len(r[3]):
            with gzip.open(path, "wt", encoding="utf-8", compresslevel=9) as fh:
                json.dump(rows, fh, ensure_ascii=False, separators=(",", ":"))
            files += 1
        elif os.path.exists(path):
            os.remove(path)
        total += len(rows)
    with gzip.open(os.path.join(OUT, fn), "wt", encoding="utf-8", compresslevel=9) as fh:
        json.dump(regions, fh, ensure_ascii=False, separators=(",", ":"))
assert not os.path.exists(os.path.join(OUT, "IL.json.gz")) and not os.path.isdir(os.path.join(OUT, "areas", "IL"))
print(f"places {total} in {files} governorate files")
