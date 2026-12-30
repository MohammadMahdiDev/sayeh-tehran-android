#!/usr/bin/env python3
"""Owner, 2026-12-27: "fill the empty ground between the streets and buildings with alleys and more
buildings".

Post-pass over assets/map/t_*.json (run after tools/build_map.py; deterministic, and running it twice
adds nothing the second time because the new boxes fill the free cells):
  1. Dead-end alleys (کوچه): from the primary and secondary streets into the block behind them, 6 m wide,
     30-75 m long. Each starts 4.5 m behind the street's kerb line (behind the sidewalk, the plane trees
     and the street kit, which are not moved or removed) and is a class-4 road (no sidewalk trees, lamps
     or walkers, so those counts stay as they were). Low houses line both sides.
  2. The remaining free ground in a 22 m grid gets smaller residential blocks (7-16 m high).
Nothing is placed in the square's clear ellipse, the parks and landmarks build_map keeps clear, the
airport, within 30 m of a mission point, or on any road; the game also skips any box that reaches into
a model's clear zone (Streamer.cleared). The graph and the GPS are unchanged (alleys are not routed).
Run from the repository root:  python3 tools/fill_blocks.py
"""
import glob, json, math, os, random, sys
from collections import defaultdict

sys.path.insert(0, os.path.dirname(__file__))
import build_map as bm

rng = random.Random(20261227)
OC = 4.0
CELL = 40.0
MARK = "fill_v1"   # stored in index.json so a second run does nothing


def main():
    idx = json.load(open("assets/map/index.json", encoding="utf-8"))
    if idx.get("filled") == MARK:
        print("fill_blocks: already applied")
        return
    lm = {l["id"]: l for l in idx["landmarks"]}
    ax, az, ahx, ahz = idx["airport"]
    CLEAR = {"laleh_park": 85.0, "eram_park": 110.0, "univ_tehran": 55.0, "azadi_stadium": 95.0,
             "science_research": 70.0, "enghelab_sq": 30.0, "milad_tower": 40.0}
    mpts = [tuple(v) for v in idx["missions"].values() if isinstance(v, list)]
    files = sorted(glob.glob("assets/map/t_*.json"))
    tiles = {f: json.load(open(f, encoding="utf-8")) for f in files}
    segs, grid = [], defaultdict(list)
    for t in tiles.values():
        for r in t["roads"]:
            w, p = float(r[1]), r[2]
            for k in range(0, len(p) - 2, 2):
                s = ((p[k], p[k + 1]), (p[k + 2], p[k + 3]), w, int(r[0]))
                segs.append(s)
                for c in cells(s[0], s[1], w * 0.5 + 8.0):
                    grid[c].append(len(segs) - 1)
    occ = set()
    tight = set()   # the existing boxes alone: an alley may pass 1 m from them
    for t in tiles.values():
        b = t["bld"]
        for i in range(0, len(b), 7):
            occ |= footprint(b[i], b[i + 1], b[i + 2] + 4.0, b[i + 3] + 4.0, b[i + 5])
            tight |= footprint(b[i], b[i + 1], b[i + 2] + 1.0, b[i + 3] + 1.0, b[i + 5])
    # the street kit, poles, rails, lights, bumps and park pieces keep a 4 m ring of their own
    for f in glob.glob("assets/map/k_*.json"):
        for kind, items in json.load(open(f, encoding="utf-8")).items():
            for it in items:
                occ |= footprint(it[0], it[1], 8.0, 8.0, 0.0)
                tight |= footprint(it[0], it[1], 8.0, 8.0, 0.0)

    def blocked(x, z, r):
        if not bm.in_box(x, z, 20.0 + r) or bm.in_clear(x, z, 1.08):
            return True
        for idk, rad in CLEAR.items():
            if idk in lm and math.hypot(x - lm[idk]["x"], z - lm[idk]["z"]) < rad + r + 10.0:
                return True
        if abs(x - ax) < ahx + r + 10.0 and abs(z - az) < ahz + r + 10.0:
            return True
        for mx, mz in mpts:
            if math.hypot(x - mx, z - mz) < 30.0 + r:
                return True
        if "milad_tower" in lm:
            mx, mz = lm["milad_tower"]["x"], lm["milad_tower"]["z"]
            if bm.seg_dist(x, z, bm.START[0], bm.START[1], mx, mz) < 45.0 + r:
                return True
        return False

    def road_clear(x, z, margin, skip=None):
        for si in grid[(int(math.floor(x / CELL)), int(math.floor(z / CELL)))]:
            if si == skip:
                continue
            a, b, w, _c = segs[si]
            if bm.seg_dist(x, z, a[0], a[1], b[0], b[1]) < w * 0.5 + margin:
                return False
        return True

    new_b, new_r = [], []

    def place(cx, cz, w, d, h, yaw, extra=frozenset()):
        if blocked(cx, cz, max(w, d) * 0.5):
            return False
        for (x, z) in corners(cx, cz, w, d, yaw):
            if not road_clear(x, z, 2.5):
                return False
        fp = footprint(cx, cz, w, d, yaw)
        if fp & occ:
            return False
        occ.update(footprint(cx, cz, w + 3.0, d + 3.0, yaw))
        tight.update(fp)
        new_b.append([round(cx, 1), round(cz, 1), round(w, 1), round(d, 1), round(h, 1), round(yaw, 3), rng.randrange(8)])
        return True

    # 1. alleys
    AW = 6.0
    for si, (a, b, w0, cls) in enumerate(list(segs)):
        if cls not in (2, 3):
            continue
        L = math.dist(a, b)
        if L < 40.0:
            continue
        dx, dz = (b[0] - a[0]) / L, (b[1] - a[1]) / L
        nx, nz = -dz, dx
        yaw_al = math.atan2(-dz, dx)
        for side in (-1.0, 1.0):
            t = rng.uniform(15.0, 45.0)
            while t < L - 15.0:
                start = w0 * 0.5 + bm_walk(cls) + 4.5
                ln = rng.uniform(30.0, 75.0)
                x0, z0 = a[0] + dx * t + nx * side * start, a[1] + dz * t + nz * side * start
                x1, z1 = x0 + nx * side * ln, z0 + nz * side * ln
                ok = not blocked((x0 + x1) / 2, (z0 + z1) / 2, ln / 2)
                steps = int(ln / 3.0) + 1
                fp = set()
                for k in range(steps + 1) if ok else []:
                    px, pz = x0 + (x1 - x0) * k / steps, z0 + (z1 - z0) * k / steps
                    if not road_clear(px, pz, AW * 0.5 + 2.0):
                        ok = False
                        break
                    fp |= footprint(px, pz, AW, AW, yaw_al)
                if ok and not (fp & tight):
                    occ.update(fp)
                    tight.update(fp)
                    new_r.append([4, AW, [round(x0, 1), round(z0, 1), round(x1, 1), round(z1, 1)], "کوچه", 0])   # 12-30: one-way flag 0 (two-way alley)
                    # houses on both sides of the alley, facing it
                    yaw_h = math.atan2(-(nz * side), nx * side)   # box x axis along the alley
                    for s2 in (-1.0, 1.0):
                        u = 2.0
                        while u < ln - 6.0:
                            hw = rng.uniform(9.0, 14.0)
                            hd = rng.uniform(9.0, 13.0)
                            off = AW * 0.5 + 1.5 + hd * 0.5
                            cx = x0 + nx * side * (u + hw / 2) + (-nz * side) * s2 * off
                            cz = z0 + nz * side * (u + hw / 2) + (nx * side) * s2 * off
                            place(cx, cz, hw, hd, rng.uniform(7.0, 15.0), yaw_h)
                            u += hw + rng.uniform(0.5, 2.0)
                    t += rng.uniform(70.0, 120.0)
                else:
                    t += rng.uniform(20.0, 35.0)
    # 2. the rest of the free ground
    gx = bm.BOX[0] + 25.0
    while gx < bm.BOX[1] - 25.0:
        gz = bm.BOX[2] + 25.0
        while gz < bm.BOX[3] - 25.0:
            x, z = gx + rng.uniform(-5, 5), gz + rng.uniform(-5, 5)
            place(x, z, rng.uniform(12.0, 20.0), rng.uniform(10.0, 16.0), rng.uniform(7.0, 16.0), rng.uniform(-0.12, 0.12))
            gz += 22.0
        gx += 22.0

    def tkey(x, z):
        return "assets/map/t_%d_%d.json" % (int(math.floor(x / bm.TILE)), int(math.floor(z / bm.TILE)))
    added_b, added_r = defaultdict(int), defaultdict(int)
    for b in new_b:
        f = tkey(b[0], b[1])
        if f in tiles:
            tiles[f]["bld"].extend(b)
            added_b[f] += 1
    for r in new_r:
        p = r[2]
        f = tkey((p[0] + p[2]) / 2, (p[1] + p[3]) / 2)
        if f in tiles:
            tiles[f]["roads"].append(r)
            added_r[f] += 1
    for f, t in tiles.items():
        if added_b[f] or added_r[f]:
            json.dump(t, open(f, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    for e in idx["tiles"]:
        f = "assets/map/" + e["file"]
        if f in tiles:
            e["roads"] = len(tiles[f]["roads"])
            e["bld"] = len(tiles[f]["bld"]) // 7
    idx["filled"] = MARK
    json.dump(idx, open("assets/map/index.json", "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    print("fill_blocks: %d alleys, %d buildings added" % (sum(added_r.values()), sum(added_b.values())))


def bm_walk(cls):
    return 4.0   # sidewalk and tree line behind the kerb


def cells(a, b, pad):
    x0, x1 = sorted((a[0], b[0]))
    z0, z1 = sorted((a[1], b[1]))
    for i in range(int(math.floor((x0 - pad) / CELL)), int(math.floor((x1 + pad) / CELL)) + 1):
        for j in range(int(math.floor((z0 - pad) / CELL)), int(math.floor((z1 + pad) / CELL)) + 1):
            yield (i, j)


def footprint(cx, cz, w, d, yaw):
    ca, sa = math.cos(yaw), math.sin(yaw)
    out = set()
    hw, hd = w * 0.5, d * 0.5
    n = max(2, int(w / OC) + 1), max(2, int(d / OC) + 1)
    for i in range(n[0] + 1):
        for j in range(n[1] + 1):
            u = -hw + w * i / n[0]
            v = -hd + d * j / n[1]
            out.add((int(math.floor((cx + u * ca + v * sa) / OC)), int(math.floor((cz - u * sa + v * ca) / OC))))
    return out


def corners(cx, cz, w, d, yaw, k=0.92):
    ca, sa = math.cos(yaw), math.sin(yaw)
    hw, hd = w * 0.5 * k, d * 0.5 * k
    return [(cx, cz)] + [(cx + u * ca + v * sa, cz - u * sa + v * ca) for u in (-hw, hw) for v in (-hd, hd)]


if __name__ == "__main__":
    main()
    # 12-30: the base map image (assets/map/overview.png) is drawn from the final tiles, so it runs
    # right after the blocks are filled (it used to be a coarse 1024 px picture from build_map)
    import map_overview
    map_overview.main()
