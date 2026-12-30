#!/usr/bin/env python3
"""Roundabout / square islands for the game (12-31, owner: «میدان ها اکثرا فقط دایره خالی هستن»).

Reads assets/map/t_*.json (named roundabout roads: میدان ... or فلکه ...), clusters the points of
one name that lie near each other (some names repeat across Tehran), and for every roundabout whose
ring is enclosed by asphalt all round and leaves a free circular island of radius >= MIN_R metres
writes one entry to assets/map/squares.json:
    [name, x, z, radius, kind]   kind: enghelab | fountain | monument

The free radius at a candidate point is the smaller of its distance to every road's asphalt edge
and to every building box, minus CLEAR.  The game (scripts/square_islands.gd) builds one merged
low-poly mesh for all of them: stone curb, green lawn, a tiered fountain (radius >= FOUNT_R), a
small stepped geometric monument (smaller islands), and for میدان انقلاب the white/ivory sweeping
dome on a stepped plinth with a flower ring.  میدان آزادی is the hand-built park and is skipped.
Deterministic.  Run from the repo root: python3 tools/square_place.py
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from street_kit_place import load, Index, kit_free  # noqa: E402

OUT = "assets/map/squares.json"
MIN_R = 1.25
CLEAR = 0.45
FOUNT_R = 3.5
CLUSTER = 60.0


def main():
    tiles = load()
    ix = Index(tiles)
    groups = {}
    for t in tiles.values():
        for r in t["roads"]:
            nm = str(r[3]) if len(r) > 3 else ""
            if "میدان آزادی" in nm or not ("میدان" in nm or nm.startswith("فلکه")):
                continue
            p = r[2]
            groups.setdefault(nm, []).append([(p[i], p[i + 1]) for i in range(0, len(p), 2)])
    clusters = []
    for name, lines in groups.items():
        pts = [p for ln in lines for p in ln]
        used = [False] * len(pts)
        for i in range(len(pts)):
            if used[i]:
                continue
            stack = [i]
            used[i] = True
            grp = []
            while stack:
                k = stack.pop()
                grp.append(pts[k])
                for j in range(len(pts)):
                    if not used[j] and math.hypot(pts[j][0] - pts[k][0], pts[j][1] - pts[k][1]) < CLUSTER:
                        used[j] = True
                        stack.append(j)
            if len(grp) >= 3:
                clusters.append((name, grp))
    out = []
    for name, pts in sorted(clusters, key=lambda c: (c[0], round(sum(p[0] for p in c[1])), round(sum(p[1] for p in c[1])))):
        cx = sum(a for a, b in pts) / len(pts)
        cz = sum(b for a, b in pts) / len(pts)
        R = sum(math.hypot(a - cx, b - cz) for a, b in pts) / len(pts)
        if R < 2.0 or not (-2400 <= cx <= 1740 and -3400 <= cz <= 2280):
            continue
        if (cx / 190.0) ** 2 + (cz / 170.0) ** 2 < 1.0:     # Azadi's hand-built park and avenues
            continue

        def free(x, z):
            return min(ix.asphalt_gap(x, z), ix.building_gap(x, z))

        best = (-1.0, cx, cz)
        step = R / 14.0
        for i in range(-14, 15):
            for j in range(-14, 15):
                x, z = cx + i * step, cz + j * step
                if math.hypot(x - cx, z - cz) > 0.72 * R or not kit_free(x, z):
                    continue
                g = free(x, z)
                if g > best[0]:
                    best = (g, x, z)
        if best[0] <= 0.0:
            continue
        bx, bz = best[1], best[2]
        for sc in (4.0, 1.0, 0.25):                       # refine the free centre
            st = step / sc
            for i in range(-4, 5):
                for j in range(-4, 5):
                    x, z = bx + i * st, bz + j * st
                    if math.hypot(x - cx, z - cz) > 0.72 * R or not kit_free(x, z):
                        continue
                    g = free(x, z)
                    if g > best[0]:
                        best = (g, x, z)
            bx, bz = best[1], best[2]
        g = best[0]
        rad = round(min(g - CLEAR, R * 0.75), 2)
        if rad < MIN_R:
            continue
        # enclosed by asphalt all round (a real roundabout island, not a verge)
        enc = 0
        for d in range(8):
            an = d * math.pi / 4.0
            for st in range(1, int(1.5 * R) + 3):
                if ix.asphalt_gap(bx + math.cos(an) * st, bz + math.sin(an) * st) < 0.0:
                    enc += 1
                    break
        if enc < 8:
            continue
        kind = "enghelab" if "انقلاب" in name else ("fountain" if rad >= FOUNT_R else "monument")
        out.append([name, round(bx, 2), round(bz, 2), rad, kind])
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    kinds = {}
    for e in out:
        kinds[e[4]] = kinds.get(e[4], 0) + 1
    print("SQUARES", len(out), json.dumps(kinds, ensure_ascii=False), "bytes", os.path.getsize(OUT))
    for e in out:
        print(" ", e)


if __name__ == "__main__":
    main()
