#!/usr/bin/env python3
"""Cut the place names out of OpenStreetMap country extracts (Geofabrik) for
``build_geo_areas.py``: <geo-src>/osm/pbf/*.osm.pbf → <geo-src>/osm/<CC>.json
({"elements": [{type, id, lat, lon, tags}]}). A combined extract (the Gulf
states, Israel-and-Palestine) is split by the countries' outlines
(<geo-src>/osm/gb/<CC>.ADM1.geojson, geoBoundaries); a place outside every
listed country's outline — Israel — is dropped.

    PYTHONPATH=<dir with osmium, shapely> python3.12 tools/partners/osm_places.py <geo-src dir>
"""
import json
import os
import sys

import osmium
from shapely import STRtree
from shapely.geometry import Point, shape

SRC = os.path.join(sys.argv[1], "osm")
PLACES = {"city", "town", "village", "suburb", "neighbourhood", "quarter", "hamlet"}
KEEP = ("place", "name", "name:ar", "name:en", "int_name", "name:he", "population")
FILES = {"yemen": ["YE"], "gcc-states": ["SA", "AE", "OM", "QA", "BH", "KW"], "iraq": ["IQ"], "syria": ["SY"],
         "jordan": ["JO"], "lebanon": ["LB"], "israel-and-palestine": ["PS"], "egypt": ["EG"], "sudan": ["SD"],
         "libya": ["LY"], "tunisia": ["TN"], "algeria": ["DZ"], "morocco": ["MA"], "mauritania": ["MR"],
         "somalia": ["SO"], "djibouti": ["DJ"], "comores": ["KM"]}


class Places(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.rows = []

    def node(self, n):
        if n.tags.get("place") in PLACES and n.location.valid():
            self.rows.append({"type": "node", "id": n.id, "lat": n.location.lat, "lon": n.location.lon,
                              "tags": {k: n.tags[k] for k in KEEP if k in n.tags}})


def outline(cc):
    path = os.path.join(SRC, "gb", f"{cc}.ADM1.geojson")
    return [shape(f["geometry"]).buffer(0) for f in json.load(open(path, encoding="utf-8"))["features"]]


for name, codes in FILES.items():
    path = os.path.join(SRC, "pbf", f"{name}.osm.pbf")
    if not os.path.isfile(path):
        print("missing", path)
        continue
    h = Places()
    h.apply_file(path, locations=False)
    split = {cc: [] for cc in codes}
    if len(codes) == 1 and codes[0] != "PS":
        split[codes[0]] = h.rows
    else:
        shapes, owner = [], []
        for cc in codes:
            for s in outline(cc):
                shapes.append(s)
                owner.append(cc)
        tree = STRtree(shapes)
        for r in h.rows:
            hits = tree.query(Point(r["lon"], r["lat"]), predicate="within")
            if len(hits):
                split[owner[int(hits[0])]].append(r)
    for cc, rows in split.items():
        with open(os.path.join(SRC, f"{cc}.json"), "w", encoding="utf-8") as fh:
            json.dump({"elements": rows}, fh, ensure_ascii=False)
        print(cc, len(rows), flush=True)
