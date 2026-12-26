#!/usr/bin/env python3
"""Traffic pass (owner, 2026-12-27: "at junctions all cars come into one lane"): a second lane on the
roads that are wide enough.

For each graph edge the drawn road under it (assets/map/t_*.json roads: [type, width, polyline, name])
gives the asphalt width. A divided avenue's carriageway (an edge with a right-hand shift either way in
assets/map/lanes.json) 9 m or wider gets its second lane 3.2 m to the LEFT of the usual one (the same
carriageway's fast lane); an undivided road 16 m or wider gets it 3.2 m to the RIGHT. Only cars that drew
lane 1 use it; the graph and the GPS are not changed.

Output assets/map/lane2.json  {"l2": [[a, b, off], ...]}  (both directions listed). Deterministic.
Run from the repository root:  python3 tools/lane2.py
"""
import collections, glob, json, math

CELL = 40.0
LANE_W = 3.2

def main():
    g = json.load(open("assets/map/graph.json", encoding="utf-8"))
    P, E = g["points"], g["edges"]
    divided = set()
    for a, b, _d in json.load(open("assets/map/lanes.json", encoding="utf-8"))["sides"]:
        divided.add((min(a, b), max(a, b)))
    segs = collections.defaultdict(list)
    for f in sorted(glob.glob("assets/map/t_*.json")):
        for r in json.load(open(f, encoding="utf-8")).get("roads", []):
            w, pl = float(r[1]), r[2]
            for k in range(0, len(pl) - 2, 2):
                ax, az, bx, bz = pl[k], pl[k + 1], pl[k + 2], pl[k + 3]
                L = math.hypot(bx - ax, bz - az)
                if L < 0.5:
                    continue
                mx, mz = (ax + bx) / 2, (az + bz) / 2
                segs[(int(mx // CELL), int(mz // CELL))].append((ax, az, (bx - ax) / L, (bz - az) / L, L, w))
    out = []
    for a, b in E:
        ax, az = P[a]; bx, bz = P[b]
        L = math.hypot(bx - ax, bz - az)
        if L < 3.0:
            continue
        dx, dz = (bx - ax) / L, (bz - az) / L
        mx, mz = (ax + bx) / 2, (az + bz) / 2
        best, bw = 3.0, 0.0
        cx, cz = int(mx // CELL), int(mz // CELL)
        for gx in (cx - 1, cx, cx + 1):
            for gz in (cz - 1, cz, cz + 1):
                for sx, sz, ux, uz, sl, w in segs[(gx, gz)]:
                    if abs(ux * dx + uz * dz) < 0.9:
                        continue
                    t = max(0.0, min(sl, (mx - sx) * ux + (mz - sz) * uz))
                    d = math.hypot(mx - (sx + ux * t), mz - (sz + uz * t))
                    if d < best:
                        best, bw = d, w
        if bw <= 0.0:
            continue
        if (min(a, b), max(a, b)) in divided:
            off = -LANE_W if bw >= 9.0 else 0.0
        else:
            off = LANE_W if bw >= 16.0 else 0.0
        if off != 0.0:
            out.append([a, b, off])
            out.append([b, a, off])
    json.dump({"l2": out}, open("assets/map/lane2.json", "w"), separators=(",", ":"))
    print("lane2: %d of %d edges have a second lane" % (len(out) // 2, len(E)))

if __name__ == "__main__":
    main()
