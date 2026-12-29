#!/usr/bin/env python3
"""Stage 1 of the road rebuild: turn the osm-roads artifact into compact game-coordinate data.

Input  tehran-roads-full.json (artifact of .github/workflows/osm-roads.yml, OpenStreetMap, ODbL)
Output tools/data/tehran-roads-full.json
       {"origin", "scale", "tol_real_m", "source", "ways": [[osm_id, class, name, tags, [x0, z0, x1, z1, ...]]]}
Game coordinates: scale 1:3, origin Azadi Square (35.6997, 51.3380), x east, z south, 0.1 m.
Lines are simplified with Douglas-Peucker at 3 real metres (the old file used 10 m, which broke the arcs).
tags keeps only what the road builder needs: lanes, lanes:forward/backward, width, oneway (1 / -1 / 0),
bridge, tunnel, layer, junction, maxspeed, divider, turn:lanes*.
Usage: convert_roads.py IN.json [OUT.json]
"""
import json, math, sys

S = 1.0 / 3.0
TOL = 3.0
KEEP = ("lanes", "lanes:forward", "lanes:backward", "width", "bridge", "tunnel", "layer", "junction",
        "maxspeed", "divider", "turn:lanes", "turn:lanes:forward", "turn:lanes:backward")


def project(lat, lon, lat0, lon0):
    # local equirectangular in real metres, same frame as tools/data/tehran-roads.geojson
    x = math.radians(lon - lon0) * 6378137.0 * math.cos(math.radians(lat0))
    z = -math.radians(lat - lat0) * 6378137.0
    return x, z


def rdp(pts, tol):
    if len(pts) < 3:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        ax, az = pts[i]
        bx, bz = pts[j]
        dx, dz = bx - ax, bz - az
        L = math.hypot(dx, dz)
        best, bi = -1.0, -1
        for k in range(i + 1, j):
            px, pz = pts[k]
            if L < 1e-9:
                d = math.hypot(px - ax, pz - az)
            else:
                d = abs(dx * (az - pz) - dz * (ax - px)) / L
            if d > best:
                best, bi = d, k
        if best > tol:
            keep[bi] = True
            stack += [(i, bi), (bi, j)]
    return [p for p, k in zip(pts, keep) if k]


def oneway(t):
    v = t.get("oneway", "")
    if v in ("yes", "true", "1"):
        return 1
    if v in ("-1", "reverse"):
        return -1
    if v == "no":
        return 0
    # OSM implies oneway on motorways and roundabouts
    if t.get("highway") == "motorway" or t.get("junction") in ("roundabout", "circular"):
        return 1
    return 0


def main():
    src = json.load(open(sys.argv[1], encoding="utf-8"))
    out = sys.argv[2] if len(sys.argv) > 2 else "tools/data/tehran-roads-full.json"
    lat0, lon0 = src["origin"]
    ways, before, after = [], 0, 0
    for w in src["ways"]:
        g = w["geom"]
        if len(g) < 2:
            continue
        t = w["tags"]
        real = [project(a, b, lat0, lon0) for a, b in g]
        simp = rdp(real, TOL)
        before += len(real)
        after += len(simp)
        tags = {k: t[k] for k in KEEP if k in t}
        ow = oneway(t)
        if ow:
            tags["oneway"] = ow
        flat = [round(c * S, 1) for p in simp for c in p]
        ways.append([w["id"], t.get("highway", ""), t.get("name", ""), tags, flat])
    json.dump({"origin": [lat0, lon0], "scale": S, "tol_real_m": TOL, "x": "east", "z": "south",
               "source": "OpenStreetMap contributors, ODbL", "ways": ways},
              open(out, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    print("ways %d  points %d -> %d (tol %.1f m real)" % (len(ways), before, after, TOL))


if __name__ == "__main__":
    main()
