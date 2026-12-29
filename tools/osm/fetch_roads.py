#!/usr/bin/env python3
"""Fetch real Tehran road ways from OpenStreetMap (ODbL) with full tags, for the road rebuild.

Area: the game map (origin Azadi Square 35.6997, 51.3380), bbox 35.605,51.188 to 35.799,51.435.
Classes: motorway, trunk, primary, secondary and their _link ramps.
Output: {"origin": [lat, lon], "ways": [{"id", "tags", "geom": [[lat, lon], ...]}]}
Usage: fetch_roads.py OUT.json   |   fetch_roads.py --stats OUT.json
"""
import collections, json, sys, time, urllib.parse, urllib.request

Q = ('[out:json][timeout:300];way["highway"~"^(motorway|trunk|primary|secondary)(_link)?$"]'
     '(35.605,51.188,35.799,51.435);out tags geom;')
MIRRORS = ["https://overpass-api.de/api/interpreter",
           "https://overpass.kumi.systems/api/interpreter",
           "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
           "https://overpass.private.coffee/api/interpreter"]
KEYS = ("lanes", "lanes:forward", "lanes:backward", "width", "oneway", "bridge", "tunnel", "layer",
        "turn:lanes", "turn:lanes:forward", "turn:lanes:backward", "junction", "maxspeed", "divider")


def fetch(out):
    body = urllib.parse.urlencode({"data": Q}).encode()
    for attempt in range(3):
        for m in MIRRORS:
            try:
                with urllib.request.urlopen(urllib.request.Request(m, body), timeout=320) as r:
                    d = json.load(r)
                ways = [{"id": w["id"], "tags": {k: v for k, v in w.get("tags", {}).items()
                                                  if k in KEYS or k in ("highway", "name", "name:en")},
                         "geom": [[round(p["lat"], 7), round(p["lon"], 7)] for p in w.get("geometry", [])]}
                        for w in d.get("elements", []) if w.get("type") == "way"]
                if len(ways) < 1000:
                    raise RuntimeError("too few ways: %d" % len(ways))
                json.dump({"origin": [35.6997, 51.3380], "source": "OpenStreetMap contributors, ODbL",
                           "ways": ways}, open(out, "w"), ensure_ascii=False, separators=(",", ":"))
                print("OK", m, len(ways), "ways")
                return
            except Exception as e:
                print("FAIL", m, e)
        time.sleep(30)
    sys.exit("all mirrors failed")


def stats(out):
    ways = json.load(open(out))["ways"]
    by = collections.Counter(w["tags"].get("highway") for w in ways)
    tag = collections.Counter(k for w in ways for k in w["tags"] if k in KEYS)
    lanes = collections.Counter((w["tags"].get("highway"), w["tags"].get("lanes")) for w in ways)
    print("ways", len(ways)); print("by class", dict(by)); print("tag coverage", dict(tag))
    print("lanes by class", sorted(((k[0], k[1], n) for k, n in lanes.items()), key=lambda t: (str(t[0]), str(t[1]))))


if __name__ == "__main__":
    if sys.argv[1] == "--stats":
        stats(sys.argv[2])
    else:
        fetch(sys.argv[1])
