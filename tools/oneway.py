#!/usr/bin/env python3
"""Owner, 2026-12-29: "the street is painted one-way but cars drive both ways on it".

The route graph (assets/map/graph.json) was two-way everywhere except the Azadi ring. This tool reads the
real one-way streets (tools/data/tehran-oneway.json: OpenStreetMap ways tagged oneway, highway motorway
to secondary and their links, ODbL, in game coordinates x east z south at 1:3, each way in its direction
of travel) and, for every graph edge that lies along one of them (3 samples within MATCH_M and near-
parallel), keeps only the direction the street allows.

Dead ends are not allowed: a node that one-way edges would leave without a way in or out of the main
network (not in the largest strongly connected component) gets its one-way edges back to two-way, and
this repeats until every node of the network is in one component. The hand-built square (ring, avenues)
is left alone (the ring has its own one-way rule in minimap.gd).

Output assets/map/oneway.json  {"ow": [[a, b], ...]}  edge a-b may only be driven a->b.
Run from the repository root:  python3 tools/oneway.py   (deterministic)
"""
import collections, json, math, os, sys

MATCH_M = 4.5        # game metres (the source lines were simplified at 10 real m = 3.3 game m)
PARALLEL = 0.9
SQUARE_R = 400.0
CELL = 30.0
sys.setrecursionlimit(100000)


def seg_d(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    L = dx * dx + dz * dz
    t = 0.0 if L < 1e-9 else max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / L))
    return math.hypot(px - ax - t * dx, pz - az - t * dz)


def scc(n, adj):
    """Tarjan, iterative. Returns the component id of each node."""
    index = [-1] * n; low = [0] * n; on = [False] * n; comp = [-1] * n
    st = []; idx = 0; cid = 0
    for s in range(n):
        if index[s] != -1:
            continue
        work = [(s, 0)]
        while work:
            v, i = work.pop()
            if i == 0:
                index[v] = low[v] = idx; idx += 1; st.append(v); on[v] = True
            recurse = False
            nb = adj[v]
            while i < len(nb):
                w = nb[i]; i += 1
                if index[w] == -1:
                    work.append((v, i)); work.append((w, 0)); recurse = True
                    break
                elif on[w]:
                    low[v] = min(low[v], index[w])
            if recurse:
                continue
            if low[v] == index[v]:
                while True:
                    w = st.pop(); on[w] = False; comp[w] = cid
                    if w == v:
                        break
                cid += 1
            if work:
                u = work[-1][0]
                low[u] = min(low[u], low[v])
    return comp


FULL = "tools/data/tehran-roads-full.json"
_CLEAR = None


def in_square(x, z):
    """Roads stage 3: only the hand-built square (inside build_map's clear ellipse, assets/map/index.json
    "clear") is left alone. The old fixed SQUARE_R circle left every real one-way road between the smaller
    ellipse and 400 m two-way, so street cars met head-on at the new avenue mouths."""
    global _CLEAR
    if _CLEAR is None:
        try:
            _CLEAR = json.load(open("assets/map/index.json", encoding="utf-8"))["clear"]
        except (OSError, KeyError, ValueError):
            _CLEAR = [SQUARE_R, SQUARE_R]
    return (x / _CLEAR[0]) ** 2 + (z / _CLEAR[1]) ** 2 < 1.0


def load_ways():
    """Roads stage 5 (2026-12-29): the graph is built from the real OSM ways themselves (stage 2), so read
    their own oneway tags (1 forward, -1 reverse) from the same file and match tightly (the lines are the
    graph edges, so a 2 m match never picks up the opposite carriageway). Old file as fallback."""
    global MATCH_M
    if not os.path.exists(FULL):
        return json.load(open("tools/data/tehran-oneway.json", encoding="utf-8"))["ways"]
    MATCH_M = 2.0
    out = []
    for _id, _hw, _name, tags, flat in json.load(open(FULL, encoding="utf-8"))["ways"]:
        ow = int(tags.get("oneway", 0))
        if ow == 0:
            continue
        pts = [[flat[i], flat[i + 1]] for i in range(0, len(flat) - 1, 2)]
        out.append(pts if ow > 0 else pts[::-1])
    return out


def main():
    g = json.load(open("assets/map/graph.json", encoding="utf-8"))
    P, E = g["points"], g["edges"]
    ways = load_ways()
    grid = collections.defaultdict(list)
    for w in ways:
        for k in range(len(w) - 1):
            ax, az = w[k]; bx, bz = w[k + 1]
            L = math.hypot(bx - ax, bz - az)
            if L < 0.3:
                continue
            seg = (ax, az, bx, bz, (bx - ax) / L, (bz - az) / L)
            for cx in range(int(min(ax, bx) // CELL) - 1, int(max(ax, bx) // CELL) + 2):
                for cz in range(int(min(az, bz) // CELL) - 1, int(max(az, bz) // CELL) + 2):
                    grid[(cx, cz)].append(seg)
    ow = {}   # edge index -> +1 (a->b) / -1 (b->a)
    for ei, (a, b) in enumerate(E):
        ax, az = P[a]; bx, bz = P[b]
        L = math.hypot(bx - ax, bz - az)
        mx, mz = (ax + bx) / 2, (az + bz) / 2
        if L < 1.0 or in_square(mx, mz):
            continue
        ux, uz = (bx - ax) / L, (bz - az) / L
        votes = []
        for t in (0.2, 0.5, 0.8):
            px, pz = ax + (bx - ax) * t, az + (bz - az) * t
            best = None
            for s in grid.get((int(px // CELL), int(pz // CELL)), []):
                c = s[4] * ux + s[5] * uz
                if abs(c) < PARALLEL:
                    continue
                d = seg_d(px, pz, s[0], s[1], s[2], s[3])
                if d < MATCH_M and (best is None or d < best[0]):
                    best = (d, 1 if c > 0 else -1)
            votes.append(best[1] if best else 0)
        if votes.count(1) >= 2 and -1 not in votes:
            ow[ei] = 1
        elif votes.count(-1) >= 2 and 1 not in votes:
            ow[ei] = -1
    matched = len(ow)
    # the network's nodes: everything an edge touches
    used = set()
    for a, b in E:
        used.add(a); used.add(b)
    reverted = 0
    for _round in range(2000):
        adj = [[] for _ in P]
        for ei, (a, b) in enumerate(E):
            s = ow.get(ei, 0)
            if s >= 0:
                adj[a].append(b)
            if s <= 0:
                adj[b].append(a)
        comp = scc(len(P), adj)
        size = collections.Counter(comp[v] for v in used)
        main_c = size.most_common(1)[0][0]
        bad = {v for v in used if comp[v] != main_c}
        if not bad:
            break
        n0 = len(ow)
        # only the one-way edges on the border of a stranded part go back to two-way (the fewest needed)
        for ei, (a, b) in enumerate(E):
            if ei in ow and ((a in bad) != (b in bad)):
                del ow[ei]
        if len(ow) == n0:
            for ei, (a, b) in enumerate(E):
                if ei in ow and (a in bad or b in bad):
                    del ow[ei]
        reverted += n0 - len(ow)
        if len(ow) == n0:
            break   # left over: parts of the graph that were never joined (not caused by one-way)
    out = []
    for ei in sorted(ow):
        a, b = E[ei]
        out.append([a, b] if ow[ei] > 0 else [b, a])
    json.dump({"ow": out}, open("assets/map/oneway.json", "w", encoding="utf-8"), separators=(",", ":"))
    print("edges=%d matched_oneway=%d reverted_for_dead_ends=%d kept=%d bad_nodes_left=%d" % (
        len(E), matched, reverted, len(out), len(bad)))


if __name__ == "__main__":
    main()
