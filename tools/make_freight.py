#!/usr/bin/env python3
"""Make mod/freight.txt: truck loading and delivery points from Kerosene data/locations.txt (gtadb, CC BY 4.0).

Usage: python3 tools/make_freight.py <kerosene>/data/locations.txt mod/nogo.txt > mod/freight.txt

Each line: x y|types|name|area. Types (comma separated) say what the place ships or takes:
  warehouse  ships boxed goods          shop       takes boxed goods and food
  food       ships chilled food         super      takes chilled food (supermarkets, food stores, restaurants)
  fuelsrc    ships fuel                 gas        takes fuel
  heavy      ships heavy equipment      build      takes heavy equipment and aggregate
  quarry     ships aggregate            dealer     takes cars
  port       ships cars, goods, food    farm       ships livestock and food, takes livestock
Places in a no-go zone, unconfirmed, closed or demolished ones are left out.
"""
import math
import re
import sys

RULES = [  # (words in the name, category or None, types)
    (("distribution", "warehouse", "storage & shipping", "wholesale", "shipping terminal", "railyard", "containers"),
     None, "warehouse"),
    (("docks", "dry dock", "shipping terminal", "shipbuilding", "basin"), None, "port"),
    (("farm", "ranch", "orchard", "sugar mill", "sugar fields"), None, "farm,food"),
    (("cuban foods", "food depot", "seafood", "bakery"), "Industrial & Utilities", "food"),
    (("refinery", "power plant (1)", "goliath"), "Industrial & Utilities", "fuelsrc"),
    (("aggregates", "mining", "quarry"), None, "quarry"),
    (("construction", "lumber", "logging", "industrial services", "excavator"), None, "heavy"),
    (("under construction", "construction", "excavator parking"), None, "build"),
    (("gas station", "gas mart", "pump & go", "gas & general"), None, "gas"),
    (("supermarket", "super market", "food store", "groceries", "convenience", "market", "farmshop"), None, "super,shop"),
    (("mall", "department store", "hardware", "furniture", "thrift", "dollar", "99c", "store"), "Shops", "shop"),
    (("dealership", "auto scrap", "auto imports", "motorsports"), None, "dealer"),
]
SKIP_FLAGS = ("unconfirmed", "may-not-exist", "closed", "demolished")
SKIP_NAMES = ("abandoned", "petting zoo", "sports bar", "sign", "derelict", "bookstore", "tattoo", "skate", "surf", "gift", "jewel", "liquor")


def load_nogo(path):
    zones = []
    for line in open(path, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        x, y, r = line.split("|")[0].split()
        zones.append((float(x), float(y), float(r)))
    return zones


def main():
    locs, nogo = sys.argv[1], load_nogo(sys.argv[2])
    out = []
    for line in open(locs, encoding="utf-8"):
        if line.startswith("#"):
            continue
        f = line.rstrip("\n").split("|")
        if len(f) < 10:
            continue
        x, y, cat, flags, name, area = float(f[1]), float(f[2]), f[6], f[7], f[8], f[9]
        low = name.lower()
        if any(s in flags for s in SKIP_FLAGS) or any(s in low for s in SKIP_NAMES):
            continue
        if any(math.hypot(x - zx, y - zy) < zr for zx, zy, zr in nogo):
            continue
        types = []
        for words, need, t in RULES:
            if (need is None or need == cat) and any(re.search(r'\b' + re.escape(w) + r'\b', low) for w in words):
                for one in t.split(","):
                    if one not in types:
                        types.append(one)
        if "under-construction" in flags and cat == "Industrial & Utilities" and "build" not in types:
            types.append("build")
        if types:
            out.append("%.1f %.1f|%s|%s|%s" % (x, y, ",".join(types), name, area.split(",")[-1].strip()))
    print("# ViceJobs: truck loading and delivery points. One a line: x y|types|name|area (types: tools/make_freight.py).")
    print('# Positions: "GTA VI Landmarks Data" (CC BY 4.0) by gtadb.org and contributors, as collected in Kerosene\'s')
    print("# data/locations.txt (MIT). Approximate: the mod parks the trailer at the nearest known curb. Add your own lines.")
    for l in sorted(set(out)):
        print(l)
    print("%d points" % len(set(out)), file=sys.stderr)


main()
