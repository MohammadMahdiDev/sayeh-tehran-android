#!/usr/bin/env python3
"""The base map image assets/map/overview.png: the whole playable box drawn from the final tile files.

Owner's map report (2026-12-30): the full map's baked tiles and the base layer showed seams and
different colours, and the minimap did not match the street in front of the car. The old overview was
1024 px for 5.7 km (5.5 m a pixel), drew every road 1 to 3 px wide without sidewalks and every
building as an axis-aligned square: wherever a tile had not been baked yet the map showed that coarse
picture instead of the city.

This tool reads assets/map/index.json and every assets/map/t_*.json (after fill_blocks) and draws
what the game's map layer draws, with the same palette and the same geometry rules:
  * roads from the tiles, asphalt width = the tile width, sidewalk strip WALK_EXTRA = 7 m each side
    (Streamer._roads / _commit_asphalt), road tone only on the asphalt
  * buildings from the tiles: rotated boxes w x d (24h, the same boxes the bake sees)
  * the hand-built Azadi square from city.gd: ring road, outer sidewalk (open at the avenue mouths),
    park grass, park edge ring, park footpaths, four avenues with their median and side walks
  * places.gd: Laleh and Eram park lawns, the Azadi stadium bowl, the Mehrabad field
The palette bytes are the same as Streamer.MAP_BG / MAP_ROAD / MAP_WALK / MAP_BLOCK / MAP_GRASS /
MAP_FIELD; SMOKE MAPALIGN compares this image with those constants in the game.

0.35 px per metre (12-30, owner: lag then the app quit near Azadi: 0.5 px/m was a 2070x2840 RGBA8
image = 23.5 MB; 0.35 is 1449x1988 = 11.5 MB and still crisp on the minimap). A 640 m tile is exactly
224 px and the box starts on a whole pixel, so every tile boundary falls on the base image's pixel grid.
It runs at the end of tools/fill_blocks.py (map-rebuild) and can be run by hand after the tiles exist:
  python3 tools/map_overview.py
"""
import json, math, os

OUT = "assets/map"
PPM = 0.35
TILE = 640.0
WALK_EXTRA = 7.0                      # Streamer.WALK_EXTRA: sidewalk strip beyond the asphalt, each side
ROAD_Y = [0.030, 0.028, 0.026, 0.024, 0.022]   # Streamer.ROAD_Y: motorway..link; the higher one is on top
# city.gd / Geo (the hand-built Azadi square)
PARK_RX, PARK_RZ = 100.0, 76.0
ROAD_W, WALK_W, AVENUE_W = 26.0, 9.0, 30.0
AVENUE_LEN = 140.0
AVENUES = (2.0, 95.0, 181.0, 289.0)
# places.gd
PARK_R = {"laleh_park": 80.0, "eram_park": 105.0}
STADIUM_RX, STADIUM_RZ = 85.0, 68.0
AIRPORT_HX, AIRPORT_HZ = 330.0, 120.0

# Streamer.MAP_* (keep the bytes identical)
MAP_BG = (18, 23, 33)        # ground between buildings
MAP_BLOCK = (38, 46, 61)     # buildings
MAP_WALK = (66, 77, 97)      # sidewalk strips, plazas, park paths: NOT a road
MAP_ROAD = (219, 224, 235)   # asphalt: the only bright tone
MAP_GRASS = (43, 84, 51)     # parks
MAP_FIELD = (52, 78, 58)     # Mehrabad field


def ring_point(a, grow):
    return ((PARK_RX + grow) * math.cos(a), -(PARK_RZ + grow) * math.sin(a))


def main():
    from PIL import Image, ImageDraw
    idx = json.load(open(os.path.join(OUT, "index.json")))
    box = idx["box"]                                   # x0, x1, z0, z1
    W = int(round((box[1] - box[0]) * PPM))
    H = int(round((box[3] - box[2]) * PPM))
    img = Image.new("RGB", (W, H), MAP_BG)
    dr = ImageDraw.Draw(img)

    def px(x, z):
        return ((x - box[0]) * PPM, (z - box[2]) * PPM)

    def line(pts, half, col):
        """Thick polyline of half width `half` metres with round joins (discs at the vertices)."""
        xy = [px(*p) for p in pts]
        w = max(1, int(round(2.0 * half * PPM)))
        if len(xy) > 1:
            dr.line(xy, fill=col, width=w)
        if w > 2:
            r = w * 0.5
            for q in xy:
                dr.ellipse([q[0] - r, q[1] - r, q[0] + r, q[1] + r], fill=col)

    def disc(cx, cz, rx, rz, col, n=128):
        dr.polygon([px(cx + rx * math.cos(math.tau * k / n), cz - rz * math.sin(math.tau * k / n)) for k in range(n)], fill=col)

    def ring(g0, g1, col, gap_avenues=False, n=128):
        """Elliptical band between grow g0 and g1 (city.gd _ring: quads between the two ellipses)."""
        for k in range(n):
            a0 = math.tau * k / n
            a1 = math.tau * (k + 1) / n
            if gap_avenues and (near_avenue(a0) or near_avenue(a1)):
                continue
            dr.polygon([px(*ring_point(a0, g0)), px(*ring_point(a1, g0)), px(*ring_point(a1, g1)), px(*ring_point(a0, g1))], fill=col)

    def near_avenue(a):
        """Geo.near_avenue(a, AVENUE_W / 2, r) at the inner edge of the sidewalk ring (grow ROAD_W)."""
        deg = math.degrees(a) % 360.0
        p = ring_point(a, ROAD_W)
        half = math.degrees(math.atan2(AVENUE_W * 0.5, math.hypot(p[0], p[1])))
        for av in AVENUES:
            if abs((deg - av + 180.0) % 360.0 - 180.0) < half:
                return True
        return False

    def quad(a, b, c, d, col):
        dr.polygon([px(*a), px(*b), px(*c), px(*d)], fill=col)

    # ---- read the final tiles
    tiles = []
    for t in idx["tiles"]:
        d = json.load(open(os.path.join(OUT, t["file"])))
        tiles.append((t["rect"], d))
    roads_by_cls = [[] for _ in ROAD_Y]     # class -> [(w, pts)]
    blocks = []                             # (x, z, w, d, yaw)
    for rect, d in tiles:
        for r in d.get("roads", []):
            cls, w, flat = int(r[0]), float(r[1]), r[2]
            roads_by_cls[cls].append((w, [(flat[i], flat[i + 1]) for i in range(0, len(flat), 2)]))
        b = d.get("bld", [])
        for k in range(0, len(b) - 6, 7):
            blocks.append((b[k], b[k + 1], b[k + 2], b[k + 3], b[k + 5]))

    # ---- 1. sidewalk strips of the real roads (height 0.012, the lowest map-layer ground)
    for cls in range(len(ROAD_Y)):
        for w, pts in roads_by_cls[cls]:
            line(pts, w * 0.5 + WALK_EXTRA * 0.5, MAP_WALK)
    # ---- 2. Azadi ring road (0.02), the real roads by height, then the hand-built avenues (0.025)
    ring(0.0, ROAD_W, MAP_ROAD)
    for cls in range(len(ROAD_Y) - 1, -1, -1):        # link (0.022) first, motorway (0.030) last and on top
        if ROAD_Y[cls] > 0.025:
            continue
        for w, pts in roads_by_cls[cls]:
            line(pts, w * 0.5, MAP_ROAD)
    avenues = []
    for deg in AVENUES:
        a = math.radians(deg)
        d = (math.cos(a), -math.sin(a))
        s = ring_point(a, ROAD_W - 2.0)
        e = (s[0] + d[0] * AVENUE_LEN, s[1] + d[1] * AVENUE_LEN)
        sd = (-d[1], d[0])
        hw = AVENUE_W * 0.5
        avenues.append((s, e, d, sd, hw))
        quad((s[0] - sd[0] * hw, s[1] - sd[1] * hw), (e[0] - sd[0] * hw, e[1] - sd[1] * hw),
             (e[0] + sd[0] * hw, e[1] + sd[1] * hw), (s[0] + sd[0] * hw, s[1] + sd[1] * hw), MAP_ROAD)
    for cls in range(len(ROAD_Y) - 1, -1, -1):
        if ROAD_Y[cls] <= 0.025:
            continue
        for w, pts in roads_by_cls[cls]:
            line(pts, w * 0.5, MAP_ROAD)
    # ---- 3. Azadi park: grass (0.03), edge ring (0.04), footpaths (0.05)
    disc(0.0, 0.0, PARK_RX + 0.0, PARK_RZ + 0.0, MAP_WALK)
    disc(0.0, 0.0, PARK_RX - 3.0, PARK_RZ - 3.0, MAP_GRASS)
    ring(-40.0, -36.0, MAP_WALK)
    for deg in (0.0, 90.0):
        a = math.radians(deg)
        d = (math.cos(a), -math.sin(a))
        sd = (-d[1], d[0])
        L = PARK_RX if deg == 0.0 else PARK_RZ
        quad((-d[0] * L - sd[0] * 3.0, -d[1] * L - sd[1] * 3.0), (d[0] * L - sd[0] * 3.0, d[1] * L - sd[1] * 3.0),
             (d[0] * L + sd[0] * 3.0, d[1] * L + sd[1] * 3.0), (-d[0] * L + sd[0] * 3.0, -d[1] * L + sd[1] * 3.0), MAP_WALK)
    # ---- 4. avenue median (0.10) and side walks (0.15), ring outer sidewalk (0.15), open at the mouths
    for (s, e, d, sd, hw) in avenues:
        # city.gd: 2.4 m median strip, a parallelogram from 12 m past the ring to the end of the mouth
        quad((s[0] - sd[0] * 1.2 + d[0] * 12.0, s[1] - sd[1] * 1.2 + d[1] * 12.0), (e[0] - sd[0] * 1.2, e[1] - sd[1] * 1.2),
             (e[0] + sd[0] * 1.2, e[1] + sd[1] * 1.2), (s[0] + sd[0] * 1.2 + d[0] * 12.0, s[1] + sd[1] * 1.2 + d[1] * 12.0), MAP_WALK)
        for sg in (-1.0, 1.0):
            w0 = (s[0] + sd[0] * sg * hw + d[0] * 6.0, s[1] + sd[1] * sg * hw + d[1] * 6.0)
            w1 = (e[0] + sd[0] * sg * hw, e[1] + sd[1] * sg * hw)
            w2 = (e[0] + sd[0] * sg * (hw + 6.0), e[1] + sd[1] * sg * (hw + 6.0))
            w3 = (s[0] + sd[0] * sg * (hw + 6.0) + d[0] * 6.0, s[1] + sd[1] * sg * (hw + 6.0) + d[1] * 6.0)
            quad(w0, w1, w2, w3, MAP_WALK)
    ring(ROAD_W, ROAD_W + WALK_W, MAP_WALK, gap_avenues=True)
    # ---- 5. places: park lawns, stadium bowl, Mehrabad field
    lm = {l["id"]: l for l in idx["landmarks"]}
    for idk, r in PARK_R.items():
        disc(lm[idk]["x"], lm[idk]["z"], r, r, MAP_GRASS, 48)
    if "azadi_stadium" in lm:
        disc(lm["azadi_stadium"]["x"], lm["azadi_stadium"]["z"], STADIUM_RX, STADIUM_RZ, MAP_WALK, 48)
    if "mehrabad_airport" in lm:
        ax, az = lm["mehrabad_airport"]["x"], lm["mehrabad_airport"]["z"]
        quad((ax - AIRPORT_HX, az - AIRPORT_HZ), (ax + AIRPORT_HX, az - AIRPORT_HZ),
             (ax + AIRPORT_HX, az + AIRPORT_HZ), (ax - AIRPORT_HX, az + AIRPORT_HZ), MAP_FIELD)
    # ---- 6. buildings: the same rotated boxes the bake sees (Basis(UP, yaw), w along x, d along z)
    for (x, z, w, d, yaw) in blocks:
        c, s = math.cos(yaw), math.sin(yaw)
        pts = []
        for (u, v) in ((-w * 0.5, -d * 0.5), (w * 0.5, -d * 0.5), (w * 0.5, d * 0.5), (-w * 0.5, d * 0.5)):
            pts.append(px(x + c * u + s * v, z - s * u + c * v))
        dr.polygon(pts, fill=MAP_BLOCK)
    out = os.path.join(OUT, "overview.png")
    img.save(out)
    print("overview %dx%d (%.2f px/m), %d roads in %d tiles, %d boxes, %d bytes" % (W, H, PPM, sum(len(v) for v in roads_by_cls), len(tiles), len(blocks), os.path.getsize(out)))


if __name__ == "__main__":
    main()
