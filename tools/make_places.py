#!/usr/bin/env python3
"""Builds mod/places.txt: the map places ViceJobs sends you to (accident scenes, taxi fares and destinations).

    python3 tools/make_places.py LOCATIONS.txt [SPAWNLIST.h]

LOCATIONS.txt is Kerosene's data/locations.txt (https://github.com/ACDevkit/Kerosene): "GTA VI Landmarks Data" (CC BY 4.0)
by gtadb.org and contributors, https://map.gtadb.org. The positions are community-placed and approximate, so the mod
uses generous arrival radii and, where the game answers it, snaps a place to the nearest road.

Kept: towns and the two cities (not the countryside, not the islands: their places may be off the road), places that
usually face a street (shops, food, hotels, services, homes, businesses, petrol stations, leisure, public buildings),
nothing flagged unconfirmed / may-not-exist / closed / demolished / under construction, and no nicknames in quotes.

With SPAWNLIST.h (ViceHook's menu/spawnlist.h) it also checks that the model keys main.lua uses are the low 64 bits of
MurmurHash3 x64_128 of the model names, as ViceHook computes them.
"""
import struct
import sys

REGIONS = {"Vice City", "Vice Beach", "Towns"}
CATEGORIES = {"Shops", "Food & Drink", "Hotels & Motels", "Services", "Homes & Apartments", "Businesses & Other",
              "Gas Stations", "Entertainment & Leisure", "Emergency & Government"}
BAD_FLAGS = {"unconfirmed", "may-not-exist", "closed", "demolished", "under-construction"}
MEDICAL = ("medical center", "hospital", "health care", "health clinic")

HEADER = """# ViceJobs: places on the map (accident scenes, taxi fares and destinations). One place a line: x y|name|area
# Positions: "GTA VI Landmarks Data" (CC BY 4.0) by gtadb.org and contributors, https://map.gtadb.org, as collected in
# Kerosene's data/locations.txt (MIT): reformatted and filtered by tools/make_places.py. Approximate: the mod snaps them
# to a road where it can. Lines starting with # are ignored; add your own places in the same format.
"""


def murmur3_x64_128_low64(data: bytes) -> int:
    """The low 64 bits (h1) of MurmurHash3 x64_128 with seed 0."""
    mask = (1 << 64) - 1
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F

    def rotl(x, r):
        return ((x << r) | (x >> (64 - r))) & mask

    def fmix(k):
        k ^= k >> 33
        k = (k * 0xFF51AFD7ED558CCD) & mask
        k ^= k >> 33
        k = (k * 0xC4CEB9FE1A85EC53) & mask
        k ^= k >> 33
        return k

    h1 = h2 = 0
    n = len(data)
    nblocks = n // 16
    for i in range(nblocks):
        k1, k2 = struct.unpack_from("<QQ", data, i * 16)
        k1 = (k1 * c1) & mask
        k1 = rotl(k1, 31)
        k1 = (k1 * c2) & mask
        h1 ^= k1
        h1 = rotl(h1, 27)
        h1 = (h1 + h2) & mask
        h1 = (h1 * 5 + 0x52DCE729) & mask
        k2 = (k2 * c2) & mask
        k2 = rotl(k2, 33)
        k2 = (k2 * c1) & mask
        h2 ^= k2
        h2 = rotl(h2, 31)
        h2 = (h2 + h1) & mask
        h2 = (h2 * 5 + 0x38495AB5) & mask
    tail = data[nblocks * 16:]
    k1 = k2 = 0
    t = len(tail)
    for i in range(t - 1, 7, -1):
        k2 ^= tail[i] << ((i - 8) * 8)
    if t > 8:
        k2 = (k2 * c2) & mask
        k2 = rotl(k2, 33)
        k2 = (k2 * c1) & mask
        h2 ^= k2
    for i in range(min(t, 8) - 1, -1, -1):
        k1 ^= tail[i] << (i * 8)
    if t > 0:
        k1 = (k1 * c1) & mask
        k1 = rotl(k1, 31)
        k1 = (k1 * c2) & mask
        h1 ^= k1
    h1 ^= n
    h2 ^= n
    h1 = (h1 + h2) & mask
    h2 = (h2 + h1) & mask
    h1 = fmix(h1)
    h2 = fmix(h2)
    h1 = (h1 + h2) & mask
    return h1


# The models main.lua names (keep in step with MODELS / PEDS there).
MODEL_NAMES = [
    "ambulance", "ambulance2",
    "a_m_x_aa_genpop_casual_mixed_mid_00", "a_f_x_aa_genpop_casual_mixed_mid_00",
    "a_m_x_aa_daywear_casual_mixed_mid_00", "a_f_x_aa_daywear_casual_mixed_mid_00",
    "a_m_x_aa_activewear_casual_mixed_mid_00", "a_f_x_aa_activewear_casual_mixed_mid_00",
    "a_m_o_aa_tourist_mixed_mixed_high_00", "a_f_o_aa_tourist_mixed_mixed_high_00",
    "a_m_x_aa_genpop_casual_mixed_low_00", "a_f_x_aa_genpop_casual_mixed_low_00",
]


def check_models(spawnlist):
    import re
    text = open(spawnlist, encoding="utf-8").read()
    listed = {n: int(k, 16) for n, k in re.findall(r'\{"([^"]+)", (0x[0-9A-Fa-f]+)ull\}', text)}
    bad = 0
    for name in MODEL_NAMES:
        mine = murmur3_x64_128_low64(name.lower().encode())
        theirs = listed.get(name)
        state = "ok" if theirs == mine else ("NOT IN SPAWN LIST" if theirs is None else "MISMATCH")
        if state != "ok":
            bad += 1
        print(f"  {name:45s} 0x{mine:016X} {state}")
    return bad


def main(locations, spawnlist=None):
    rows, hospitals = [], []
    for line in open(locations, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        f = line.rstrip("\n").split("|")
        if len(f) < 10:
            continue
        _id, x, y, _z, region, district, category, flags, name, area = f[:10]
        flags = set(filter(None, flags.split(",")))
        name = name.strip()
        if name.startswith('"'):
            continue
        if any(m in name.lower() for m in MEDICAL) and not flags & {"may-not-exist", "closed", "demolished"}:
            hospitals.append((float(x), float(y), name, district))
        if region not in REGIONS or category not in CATEGORIES or flags & BAD_FLAGS:
            continue
        place = district if district and "unspecified" not in district else region
        rows.append(f"{float(x):.1f} {float(y):.1f}|{name.replace('|', '/')}|{place}")
    rows = sorted(set(rows), key=lambda r: (r.split("|")[2], r.split("|")[1]))
    with open("mod/places.txt", "w", encoding="utf-8", newline="\n") as out:
        out.write(HEADER)
        out.write("\n".join(rows) + "\n")
    print(f"mod/places.txt: {len(rows)} places")
    print("medical places seen (for HOSPITALS in main.lua):")
    for h in hospitals:
        print(f"  {{x = {h[0]:.1f}, y = {h[1]:.1f}, name = \"{h[2]}\", area = \"{h[3]}\"}},")
    if spawnlist:
        print("model keys:")
        if check_models(spawnlist):
            sys.exit("model key check failed")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(*sys.argv[1:3])
