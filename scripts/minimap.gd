class_name Minimap
extends Control
## v8 stage 5a: the corner minimap, the full-screen map and the yellow route.
## The map is baked once into a 1024 texture from the game's own road layout (Geo), never rendered live.
## The route is A* over a road graph (ring road centre line + the four avenues) and is recomputed at most
## once a second. Touch handling comes from TouchUI (it owns all multi-touch input).

## v9.3 gate 3: the map covers the playable box of the real-Tehran map (assets/map/index.json).
const BOX := Rect2(-2400.0, -3400.0, 4140.0, 5680.0)   # Phase 10j: map at 1:3   # x, z, width, depth in game metres
const MINI := 236.0                # minimap size in px (canvas units, 1280x720 base); 10al: about 18% of the width
const MINI_POS := Vector2(28, 112)
const MINI_M := 260.0              # metres across the minimap at walking speed

const C_BG := Color(0.20, 0.22, 0.20)
const C_GRASS := Color(0.33, 0.47, 0.30)
const C_WALK := Color(0.62, 0.60, 0.56)
const C_ROAD := Color(0.10, 0.10, 0.11)
const C_ROUTE := Color(1.0, 0.82, 0.12)
const C_GOAL := Color(0.93, 0.20, 0.18)   # 10al: red target star
const C_SUSPECT := Color(0.95, 0.20, 0.18)
const C_WAY := Color(0.35, 0.80, 1.0)

var tex: Texture2D
var astar := AStar3D.new()
var oneway := {}   # a * 65536 + b -> true: graph edge a-b may only be driven a->b (assets/map/oneway.json)
var font: Font

# set by Main every frame
var player_pos := Vector3.ZERO
var heading := 0.0                 # yaw: 0 = facing -Z (north)
var speed := 0.0
var goal := Vector3.INF            # mission target (yellow), INF = none
var goal_is_suspect := false
var waypoint := Vector3.INF        # the player's own point from the full map
var garage := Vector3.INF          # repair garage (wrench icon)
var missions: Array = []           # mission starts while roaming (blue icons)
var map_labels: Array = []         # [name, x, z, size] from assets/map/index.json
var car_pos := Vector3.INF         # the player's car while he is on foot (car icon)
var streamer: Node                 # Streamer: the baked top-down tiles (v9.3 part C)
var _metres := MINI_M              # smoothed minimap span
var _t := 0.0                      # clock for the pulsing target

var route := PackedVector3Array()
var _route_t := 0.0
var _route_from := Vector3.INF
var _route_to := Vector3.INF
var recomputes := 0                # counted for the smoke test

var full_open := false
var filter := 0                    # 0 همه, 1 مأموریت, 2 تعمیرگاه (header chips)
var clock_text := ""               # game clock shown in the dark-glass pill above the minimap (TouchUI)
var _pan := Vector2.ZERO           # full map centre in world x,z
var _zoom := 0.55                  # screen px per metre on the full map
var _touches := {}                 # index -> position, while the full map is open
var _tap_start := Vector2.ZERO
var _tap_moved := false
var _pinch_d := 0.0
var _redraw_t := 0.0
var _idx := -1                     # place among the HUD nodes before the full map opened
## v9.5 A2: the minimap (disc, tiles, route, icons, distance box) is drawn into a SubViewport only when
## something in it changes (position by a pixel, heading, zoom, route, icons, tiles, text); every other
## frame the HUD draws that one texture and the target's pulsing ring on top.
const CACHE_PAD := 26.0
const CACHE_W := MINI + CACHE_PAD * 2.0
## Half a texel of a baked tile (512 px per 640 m tile): a tile quad is drawn this much larger with
## clamped UVs so the edge texel repeats over the neighbour instead of leaving a seam.
const TILE_PAD := 640.0 / 512.0 * 0.5
var _cv: CanvasItem                # where the draw calls go: self, or the cache canvas
var _cache_vp: SubViewport
var _cache_cv: Control
var _cache_sig := []
var _cache_scale := 1.0
var _no_pulse := false
var _pulses: Array = []            # [position, size] of the target icons, for the live pulse
var cache_redraws := 0             # counted for the profiler and the smoke test
## 12-30 lag audit: the full map was redrawn every frame while open (60 Hz of 70 tiles + labels +
## StyleBoxFlat allocations). It is now redrawn at most 12 Hz (the pulse), on every input, and its
## StyleBoxFlat / clock-pill boxes are cached instead of being made on each draw.
var _full_t := 0.0
var _sb_cache := {}
var _clock_sb: StyleBoxFlat
var _dist_sb: StyleBoxFlat

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cv = self
	font = load("res://fonts/Vazirmatn-Bold.ttf")
	tex = load("res://assets/map/overview.png")
	_build_graph()

## Phase 10al: the map layer is drawn through the recolouring shader; the rim, arcs, route and icons
## are drawn by a child canvas on top, without it.
class CacheCanvas extends Control:
	var mm: Minimap
	var over: Control
	func _draw() -> void:
		mm._cv = self
		mm._draw_map()
		mm._cv = mm

class OverCanvas extends Control:
	var mm: Minimap
	func _draw() -> void:
		mm._cv = self
		mm._no_pulse = true
		mm._pulses = []
		mm._draw_overlay()
		mm._no_pulse = false
		mm._cv = mm

func _cache_origin() -> Vector2:
	return MINI_POS - Vector2(CACHE_PAD, CACHE_PAD)

func _make_cache() -> void:
	_cache_scale = maxf(get_viewport().get_final_transform().get_scale().x, 1.0)
	_cache_vp = SubViewport.new()
	_cache_vp.transparent_bg = true
	_cache_vp.disable_3d = true
	_cache_vp.size = Vector2i(ceili(CACHE_W * _cache_scale), ceili((MINI + CACHE_PAD * 2.0 + 40.0) * _cache_scale))
	_cache_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_cache_cv = CacheCanvas.new()
	_cache_cv.mm = self
	_cache_cv.scale = Vector2.ONE * _cache_scale
	_cache_cv.position = -_cache_origin() * _cache_scale
	_cache_cv.size = Vector2(1280, 720)
	_cache_cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 12-30: no recolouring shader any more. The baked tiles and the base image carry the map palette
	# themselves (Streamer.MAP_*), so the minimap, the full map and the tiles show the same colours.
	var ov := OverCanvas.new()
	ov.mm = self
	ov.size = Vector2(1280, 720)
	ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cache_cv.add_child(ov)
	_cache_cv.over = ov
	_cache_vp.add_child(_cache_cv)
	add_child(_cache_vp)

func _signature() -> Array:
	var ppm := MINI / _metres
	var q := ppm * _cache_scale
	var sig := [roundi(player_pos.x * q), roundi(player_pos.z * q), roundi(rad_to_deg(heading) * 2.0), roundi(_metres),
		recomputes, route.size(), car_pos, garage, goal, waypoint, goal_is_suspect, missions.size(), roundi(bar * 50.0), roundi(energy * 40.0), clock_text]
	if not missions.is_empty():
		sig.append(missions[0])
	if goal != Vector3.INF or waypoint != Vector3.INF:
		# 12-31 deep audit: distance_left walks the whole route; it was called up to three times a frame
		var dl := distance_left()
		sig.append(int(dl) if dl < 1000.0 else int(dl / 100.0))
	if streamer:
		sig.append(streamer.bake_count)
	return sig

# ---------------------------------------------------------------- bake

## Texture coordinate (0..1) of a world point on the whole-map image.
static func _uv(x: float, z: float) -> Vector2:
	return Vector2((x - BOX.position.x) / BOX.size.x, (z - BOX.position.y) / BOX.size.y)

## Texture coordinate (0..1) of a world point on a baked tile with map rect `r`.
static func tile_uv(r: Rect2, x: float, z: float) -> Vector2:
	return Vector2((x - r.position.x) / r.size.x, (z - r.position.y) / r.size.y)

## World point -> minimap disc offset from its centre (rot: heading in radians; the way ahead is up).
static func mini_pt(p: Vector3, player: Vector3, ppm: float, rot: float) -> Vector2:
	return (Vector2(p.x - player.x, p.z - player.z) * ppm).rotated(rot)

## The inverse of mini_pt: what the base image polygon uses for its UVs (what the player sees at screen
## vector `s` from the disc centre).
static func mini_world(s: Vector2, player: Vector3, ppm: float, rot: float) -> Vector3:
	var w := s.rotated(-rot) / ppm
	return Vector3(player.x + w.x, 0.0, player.z + w.y)

# ---------------------------------------------------------------- route

## Owner: the road round Azadi Square is one-way. A graph edge on the ring (both ends in the ring band,
## running along it) is +1 when a->b goes the way the ring traffic drives (Geo.ring_tangent), -1 when
## against it, 0 for every other edge (two-way). Street cars and the GPS route then follow the ring traffic.
static func ring_oneway(pa: Array, pb: Array) -> int:
	if not Geo.RING_ONE_WAY:
		return 0
	for p in [pa, pb]:
		var x: float = p[0]
		var z: float = p[1]
		var r := Vector2(x / Geo.PARK_RX, z / Geo.PARK_RZ).length()
		if r < 1.05 or r > 1.3 or Vector2(x, z).length() > 160.0:
			return 0
	var mx := (float(pa[0]) + float(pb[0])) * 0.5
	var mz := (float(pa[1]) + float(pb[1])) * 0.5
	var t := Geo.ring_tangent(atan2(-mz / Geo.PARK_RZ, mx / Geo.PARK_RX), 0.0)
	var d := Vector3(float(pb[0]) - float(pa[0]), 0.0, float(pb[1]) - float(pa[1]))
	if d.length_squared() < 0.0001:
		return 0
	var c := d.normalized().dot(t)
	if absf(c) < 0.7:
		return 0
	return 1 if c > 0.0 else -1

## The route graph made offline with the map (tools/build_map.py): ring road, the four avenues and the
## real network, already joined and split at crossings.
func _build_graph() -> void:
	var g: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/graph.json", FileAccess.READ).get_as_text())
	var pts: Array = g["points"]
	astar.reserve_space(pts.size())
	for i in pts.size():
		astar.add_point(i, Vector3(pts[i][0], 0, pts[i][1]))
	# Owner 2026-12-29 (one-way streets driven both ways): the real one-way streets (tools/oneway.py)
	if FileAccess.file_exists("res://assets/map/oneway.json"):
		var od: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/oneway.json", FileAccess.READ).get_as_text())
		for e in od["ow"]:
			oneway[int(e[0]) * 65536 + int(e[1])] = true
	for e in g["edges"]:
		var a := int(e[0])
		var b := int(e[1])
		var ow := ring_oneway(pts[a], pts[b])
		if ow == 0 and oneway.has(a * 65536 + b):
			ow = 1
		elif ow == 0 and oneway.has(b * 65536 + a):
			ow = -1
		if ow == 0:
			astar.connect_points(a, b)
		elif ow > 0:
			astar.connect_points(a, b, false)
		else:
			astar.connect_points(b, a, false)
	# v9.5 gate B: the graph stops short of the university gate model; one link from the nearest
	# street node to the courier's drop in front of the gate, so the GPS route ends there
	var drop := Places.UNIV_DROP
	var near := astar.get_closest_point(drop)
	var id := pts.size()
	astar.add_point(id, drop)
	astar.connect_points(near, id)
	# Phase 10z: right-hand lanes on the divided avenues (tools/lane_sides.py)
	if FileAccess.file_exists("res://assets/map/lanes.json"):
		var ln: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/lanes.json", FileAccess.READ).get_as_text())
		for e in ln["sides"]:
			_lanes[int(e[0]) * 65536 + int(e[1])] = float(e[2])
	if FileAccess.file_exists("res://assets/map/lane2.json"):
		var l2: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/lane2.json", FileAccess.READ).get_as_text())
		for e in l2["l2"]:
			_lanes2[int(e[0]) * 65536 + int(e[1])] = float(e[2])
			# Phase 10al: the divided avenues are drawn orange on the minimap (the reference's highways)
			var pa: Array = pts[int(e[0])]
			var pb: Array = pts[int(e[1])]
			var key := Vector2i(floori((float(pa[0]) + float(pb[0])) * 0.5 / HW_CELL), floori((float(pa[1]) + float(pb[1])) * 0.5 / HW_CELL))
			if not _hw.has(key):
				_hw[key] = PackedVector2Array()
			var l: PackedVector2Array = _hw[key]
			l.append(Vector2(pa[0], pa[1])); l.append(Vector2(pb[0], pb[1]))
			_hw[key] = l
	var idx: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/index.json", FileAccess.READ).get_as_text())
	for l in idx["labels"]:
		map_labels.append([l["name"], l["x"], l["z"], 18])
	for a in idx["areas"]:
		map_labels.append([a["name"], a["x"], a["z"], 24])

## Phase 10z: driving graph point a -> b, how many metres further right than LANE_OFF the car keeps
## (the other carriageway of a divided avenue); 0 on every other road.
var _lanes := {}
const HW_CELL := 200.0
var _hw := {}                      # cell -> segment pairs of the divided avenues
func lane_shift(a: int, b: int) -> float:
	return _lanes.get(a * 65536 + b, 0.0)

## Traffic pass: metres from the usual lane to the second lane of edge a->b (0: one lane; tools/lane2.py).
var _lanes2 := {}
func lane2(a: int, b: int) -> float:
	return _lanes2.get(a * 65536 + b, 0.0)

func target() -> Vector3:
	return waypoint if waypoint != Vector3.INF else goal

## At most once a second, and only when the player or the target moved.
func update_route(delta: float, force := false) -> void:
	_route_t -= delta
	if _route_t > 0.0 and not force:
		return
	var t := target()
	if t == Vector3.INF:
		route.clear()
		return
	if not force and _route_from != Vector3.INF and player_pos.distance_to(_route_from) < 6.0 \
			and t.distance_to(_route_to) < 4.0:
		return
	_route_t = 1.0
	_route_from = player_pos
	_route_to = t
	recomputes += 1
	var a := astar.get_closest_point(player_pos)
	var b := astar.get_closest_point(t)
	var path := astar.get_point_path(a, b)
	route = PackedVector3Array([player_pos])
	route.append_array(path)
	route.append(t)

func distance_left() -> float:
	if route.size() < 2:
		return player_pos.distance_to(target()) if target() != Vector3.INF else 0.0
	var d := 0.0
	for i in range(1, route.size()):
		d += route[i - 1].distance_to(route[i])
	return d

func _process_timed(delta: float) -> void:
	if not visible:
		return
	_t += delta
	# zoom follows speed, smoothly: 260 m across on foot, up to 560 m at 30 m/s
	var want := MINI_M * lerpf(1.0, 2.15, clampf(absf(speed) / 30.0, 0.0, 1.0))
	_metres = lerpf(_metres, want, 1.0 - exp(-delta * 1.8))
	update_route(delta)
	if full_open:
		_full_t -= delta
		if _full_t <= 0.0 and target() != Vector3.INF:
			_full_t = 1.0 / 12.0
			queue_redraw()
		return
	if _cache_vp == null:
		_make_cache()
	var sig := _signature()
	if sig != _cache_sig:
		_cache_sig = sig
		_cache_cv.queue_redraw()
		_cache_cv.over.queue_redraw()
		_cache_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		cache_redraws += 1
		queue_redraw()
	# the target's ring pulses: 30 redraws a second of the texture and the rings only
	_redraw_t -= delta
	if _redraw_t <= 0.0 and (goal != Vector3.INF or waypoint != Vector3.INF):
		_redraw_t = 1.0 / 30.0
		queue_redraw()

# ---------------------------------------------------------------- drawing

func mini_rect() -> Rect2:
	return Rect2(MINI_POS, Vector2(MINI, MINI))

func _draw() -> void:
	_cv = self
	if full_open:
		_draw_full()
	elif _cache_vp == null:
		_draw_mini()
	else:
		draw_texture_rect(_cache_vp.get_texture(), Rect2(_cache_origin(), Vector2(_cache_vp.size) / _cache_scale), false)
		_clock_pill()
		for pk in _pulses:
			_pulse(pk[0], pk[1])

## Phase 10al: the minimap after the owner's reference (docs/design/hud_reference_2_minimap.webp):
## a round map with a matte gold rim, dark navy ground, white streets, orange avenues, green parks
## (recolouring shader), a blue GPS line, a red star target, the white player arrow in the middle, the
## N mark on the rim, a green health arc and a blue arc round the left side, and the distance in a pill
## under it.
## 12-30 (owner 12-30: «مینی مپ و نقشه هنوز سبک قدیمی هستش»): the new Obsidian-Navy & Brushed
## Champagne-Gold style from downloads/sayeh-fullmap-light.jpg and sayeh-minimap-optimal-light.jpg.
const C_GOLD := Color(0.84, 0.75, 0.56)          # brushed champagne gold (hairlines, rings, active chip)
const C_GOLD_DEEP := Color(0.58, 0.47, 0.30)     # deep gold (ring body)
const C_GLASS := Color(0.045, 0.062, 0.088)      # obsidian navy smoked glass (cards, pills)
const C_INK := Color(0.99, 0.96, 0.90)           # warm white text
const C_HW := Color(0.95, 0.56, 0.16)
const C_GPS := Color(0.20, 0.92, 1.0)   # owner's map design (12-30): a glowing cyan route
const C_STAR := Color(0.93, 0.20, 0.18)
const C_HEALTH := Color(0.30, 0.82, 0.38)
const C_ENERGY := Color(0.20, 0.62, 1.0)
var bar := -1.0                    # the car's health 0..1 (green arc), -1 = on foot (set by Main)
var energy := 0.0                  # blue arc 0..1: the speed share of the car's top speed (set by Main)

func _disc(c: Vector2, R: float, n := 48) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		pts.append(c + Vector2.from_angle(TAU * i / n) * R)
	return pts

func _draw_mini() -> void:
	_draw_map()
	_draw_overlay()

## The map itself (whole-map image, then the baked tiles in view), rotated so the way Arash faces is
## up. Both layers use the map palette (Streamer.MAP_*), so there is no recolouring shader any more.
func _draw_map() -> void:
	var c := mini_rect().get_center()
	var R := MINI * 0.5
	var ppm := MINI / _metres
	var rot := heading
	var pts := _disc(c, R)
	var uvs := PackedVector2Array()
	for q in pts:
		var wpt := mini_world(q - c, player_pos, ppm, rot)
		uvs.append(_uv(wpt.x, wpt.z))
	_cv.draw_polygon(pts, PackedColorArray([Color(1, 1, 1, 1)]), uvs, tex)
	if streamer:
		var view := Rect2(player_pos.x - R / ppm * 1.42, player_pos.z - R / ppm * 1.42, R / ppm * 2.84, R / ppm * 2.84)
		for k in streamer.baked:
			var b: Dictionary = streamer.baked[k]
			var tr: Rect2 = b["rect"]
			if not tr.intersects(view):
				continue
			if tr.encloses(view):
				# 12-30: the tile under the player covers the whole view: the clipped tile polygon IS the
				# disc, so no Geometry2D.intersect_polygons call (and its allocations) is needed
				var all_uv := PackedVector2Array()
				for q in pts:
					var wq := mini_world(q - c, player_pos, ppm, rot)
					var tq := tile_uv(tr, wq.x, wq.z)
					all_uv.append(Vector2(clampf(tq.x, 0.0, 1.0), clampf(tq.y, 0.0, 1.0)))
				_cv.draw_polygon(pts, PackedColorArray([Color(1, 1, 1, 1)]), all_uv, b["tex"])
				continue
			# the quad is grown by half a texel; the UVs are clamped, so the edge texel is repeated into
			# the neighbour and no transparent seam shows between two tiles
			var quad := PackedVector2Array()
			for corner in [tr.position - Vector2(TILE_PAD, TILE_PAD), Vector2(tr.end.x + TILE_PAD, tr.position.y - TILE_PAD),
					tr.end + Vector2(TILE_PAD, TILE_PAD), Vector2(tr.position.x - TILE_PAD, tr.end.y + TILE_PAD)]:
				quad.append(c + _mini_pt(Vector3(corner.x, 0, corner.y), ppm, rot))
			for poly in Geometry2D.intersect_polygons(pts, quad):
				var puv := PackedVector2Array()
				for q in poly:
					var wpt := mini_world(q - c, player_pos, ppm, rot)
					var tuv := tile_uv(tr, wpt.x, wpt.z)
					puv.append(Vector2(clampf(tuv.x, 0.0, 1.0), clampf(tuv.y, 0.0, 1.0)))
				_cv.draw_polygon(poly, PackedColorArray([Color(1, 1, 1, 1)]), puv, b["tex"])

func _draw_overlay() -> void:
	var r := mini_rect()
	var c := r.get_center()
	var R := MINI * 0.5
	var ppm := MINI / _metres
	var rot := heading
	# avenues in orange, only the cells in view
	var span := R / ppm * 1.42
	var lines := PackedVector2Array()
	for cx in range(floori((player_pos.x - span) / HW_CELL), floori((player_pos.x + span) / HW_CELL) + 1):
		for cz in range(floori((player_pos.z - span) / HW_CELL), floori((player_pos.z + span) / HW_CELL) + 1):
			var segs: PackedVector2Array = _hw.get(Vector2i(cx, cz), PackedVector2Array())
			for i in range(0, segs.size(), 2):
				var a := (segs[i] - Vector2(player_pos.x, player_pos.z)) * ppm
				var b := (segs[i + 1] - Vector2(player_pos.x, player_pos.z)) * ppm
				var cl := _clip(a.rotated(rot), b.rotated(rot), R - 1.0)
				if cl.size() == 2:
					lines.append(c + cl[0]); lines.append(c + cl[1])
	if lines.size() > 0:
		_cv.draw_multiline(lines, C_HW, clampf(9.0 * ppm, 3.0, 7.0), true)
	# GPS route: glowing electric-cyan line (halo + core), clipped to the disc
	if route.size() >= 2:
		var rl := PackedVector2Array()
		for i in range(1, route.size()):
			var cl := _clip(_mini_pt(route[i - 1], ppm, rot), _mini_pt(route[i], ppm, rot), R - 2.0)
			if cl.size() == 2:
				rl.append(c + cl[0]); rl.append(c + cl[1])
		if rl.size() > 0:
			_cv.draw_multiline(rl, Color(C_GPS.r, C_GPS.g, C_GPS.b, 0.10), 15.0, true)
			_cv.draw_multiline(rl, Color(C_GPS.r, C_GPS.g, C_GPS.b, 0.24), 9.0, true)
			_cv.draw_multiline(rl, Color(0.74, 0.98, 1.0, 1.0), 3.4, true)
	# soft translucent forward view cone (a sector ahead of the white chevron)
	var cone := PackedVector2Array([c])
	for i in 15:
		cone.append(c + Vector2.from_angle(-PI * 0.5 + deg_to_rad(-24.0 + 48.0 * float(i) / 14.0)) * R * 0.80)
	_cv.draw_colored_polygon(cone, Color(0.72, 0.94, 1.0, 0.085))
	var cone2 := PackedVector2Array([c])
	for i in 15:
		cone2.append(c + Vector2.from_angle(-PI * 0.5 + deg_to_rad(-13.0 + 26.0 * float(i) / 14.0)) * R * 0.62)
	_cv.draw_colored_polygon(cone2, Color(0.80, 0.96, 1.0, 0.07))
	# rim: soft shadow, the dark track with micro compass ticks, the health/energy arcs, then the
	# brushed champagne-gold ring (deep gold band + bright highlight + soft glow)
	_cv.draw_arc(c + Vector2(0, 2), R + 13.5, 0, TAU, 64, Color(0, 0, 0, 0.30), 6.0, true)
	_cv.draw_arc(c, R + 5.0, 0, TAU, 64, Color(0.04, 0.05, 0.075, 0.88), 10.0, true)
	# 12-30: the 72 compass ticks were 72 draw_line calls on every cache redraw; now two batched calls
	var t_long := PackedVector2Array()
	var t_short := PackedVector2Array()
	var t_col := PackedColorArray()
	for k in 72:
		var tv := Vector2.from_angle(rot + TAU * k / 72.0 - PI * 0.5)
		if k % 18 == 0:
			t_long.append(c + tv * (R + 6.0)); t_long.append(c + tv * (R + 10.2))
		else:
			t_short.append(c + tv * (R + 8.0)); t_short.append(c + tv * (R + 10.2))
			t_col.append(Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.38))   # draw_multiline_colors: one colour per line
	if t_long.size() > 0:
		_cv.draw_multiline(t_long, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.85), 1.9, true)
	if t_short.size() > 0:
		_cv.draw_multiline_colors(t_short, t_col, 1.0, true)
	var hp := bar if bar >= 0.0 else 1.0
	var g0 := PI * 1.03
	var g1 := PI * 1.47
	_cv.draw_arc(c, R + 5.0, g0, g0 + (g1 - g0) * clampf(hp, 0.0, 1.0), 24, Color(C_HEALTH.r, C_HEALTH.g, C_HEALTH.b, 1.0 if bar >= 0.0 else 0.45), 6.0, true)
	var b0 := PI * 0.97
	var b1 := PI * 0.55
	_cv.draw_arc(c, R + 5.0, b0, b0 + (b1 - b0) * clampf(energy, 0.0, 1.0), 24, C_ENERGY, 6.0, true)
	_cv.draw_arc(c, R + 11.4, 0, TAU, 64, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.16), 7.0, true)
	_cv.draw_arc(c, R + 11.6, 0, TAU, 64, C_GOLD_DEEP, 2.4, true)
	_cv.draw_arc(c, R + 10.6, 0, TAU, 64, C_GOLD, 1.3, true)
	_cv.draw_arc(c, R + 0.5, 0, TAU, 64, Color(0, 0, 0, 0.55), 1.5, true)
	# crisp N badge on the rim (turns with the map)
	var nv := Vector2(0, -1).rotated(rot) * (R + 6.0)
	_cv.draw_circle(c + nv, 12.0, Color(0.04, 0.05, 0.075, 0.96))
	_cv.draw_arc(c + nv, 12.0, 0, TAU, 24, C_GOLD_DEEP, 2.4, true)
	_cv.draw_arc(c + nv, 10.6, 0, TAU, 24, C_GOLD, 1.2, true)
	_cv.draw_string(font, c + nv + Vector2(-12, 6), "N", HORIZONTAL_ALIGNMENT_CENTER, 24, 16, C_INK)
	# icons, kept inside the disc when off the map
	for mp in missions:
		_mission_icon(c + _rim(_mini_pt(mp, ppm, rot), R - 13.0), 1.0)
	if garage != Vector3.INF:
		_wrench(c + _rim(_mini_pt(garage, ppm, rot), R - 13.0), 1.0)
	if car_pos != Vector3.INF:
		_car_icon(c + _rim(_mini_pt(car_pos, ppm, rot), R - 12.0), 1.0)
	var t := target()
	if t != Vector3.INF:
		_goal_icon(c + _rim(_mini_pt(t, ppm, rot), R - 13.0), 1.0)
	# player: white chevron with a dark edge, always pointing up
	_cv.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -15), c + Vector2(11, 11), c + Vector2(0, 5), c + Vector2(-11, 11)]),
		Color(0, 0, 0, 0.7))
	_cv.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -12), c + Vector2(8, 8), c + Vector2(0, 3), c + Vector2(-8, 8)]),
		Color(1, 1, 1))
	# distance in a dark-glass pill with a champagne hairline under the map; the font shrinks to fit
	if t != Vector3.INF:
		var d := distance_left()
		var txt := ("%d متر" % int(d)) if d < 1000.0 else ("%.1f کیلومتر" % (d / 1000.0))
		var pill := Rect2(Vector2(c.x - 68.0, r.end.y + 28.0), Vector2(136, 30))   # below the ring (ends y 361.5)
		if _dist_sb == null:
			_dist_sb = StyleBoxFlat.new()
			_dist_sb.bg_color = Color(C_GLASS.r, C_GLASS.g, C_GLASS.b, 0.80)
			_dist_sb.set_corner_radius_all(15)
			_dist_sb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.55)
			_dist_sb.set_border_width_all(1)
		_cv.draw_style_box(_dist_sb, pill)
		# a small navigation arrow at the left of the pill, in the route's electric cyan
		var ap := pill.position + Vector2(20, 15)
		_cv.draw_colored_polygon(PackedVector2Array([ap + Vector2(6, -7), ap + Vector2(-1, 7), ap + Vector2(0, 1), ap + Vector2(-7, 0)]), C_GPS)
		var room := pill.size.x - 40.0
		var fs := 18
		while fs > 12 and font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_cv.draw_string(font, Vector2(pill.position.x + 32.0 + (room - tw) * 0.5, pill.position.y + 15.0 + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1))

## 12-30: the game clock in a dark-glass pill with a champagne hairline, centred above the disc (the old
## HudText label is hidden: the map canvas draws above it). Zero overlap with the disc (pill ends at y=108,
## the disc starts at y=112) and with the distance pill under the disc.
func _clock_pill() -> void:
	if clock_text == "":
		return
	var c := mini_rect().get_center()
	# sits in the free strip between the top bar (ends y 62) and the ring (top y 98.5): zero overlap
	var ck := Rect2(c.x - 50.0, 66.0, 100.0, 26.0)
	if _clock_sb == null:
		_clock_sb = StyleBoxFlat.new()
		_clock_sb.bg_color = Color(C_GLASS.r, C_GLASS.g, C_GLASS.b, 0.82)
		_clock_sb.set_corner_radius_all(13)
		_clock_sb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.5)
		_clock_sb.set_border_width_all(1)
	_cv.draw_style_box(_clock_sb, ck)
	_cv.draw_string(font, Vector2(ck.position.x, ck.position.y + 18.5), clock_text, HORIZONTAL_ALIGNMENT_CENTER, ck.size.x, 18, C_INK)

static func _rim(v: Vector2, lim: float) -> Vector2:
	return v.normalized() * lim if v.length() > lim else v

## Dashes along a screen polyline, kept inside a circle (radius R round c) when R > 0.
func _dashes(sp: PackedVector2Array, c: Vector2, R: float, width: float, dash: float, gap: float) -> void:
	var lines := PackedVector2Array()
	var phase := fmod(_t * 18.0, dash + gap)   # the dashes crawl toward the target
	var carry := -phase
	for i in range(1, sp.size()):
		var a := sp[i - 1]
		var b := sp[i]
		var L := a.distance_to(b)
		if L < 0.01:
			continue
		var d := (b - a) / L
		var s := carry
		while s < L:
			var s0 := maxf(s, 0.0)
			var s1 := minf(s + dash, L)
			if s1 > s0:
				var p0 := a + d * s0
				var p1 := a + d * s1
				if R > 0.0:
					var seg := _clip(p0 - c, p1 - c, R)
					if seg.size() == 2:
						lines.append(c + seg[0]); lines.append(c + seg[1])
				else:
					lines.append(p0); lines.append(p1)
			s += dash + gap
		carry = s - L
	if lines.size() > 0:
		_cv.draw_multiline(lines, Color(0, 0, 0, 0.55), width + 3.0)
		_cv.draw_multiline(lines, C_ROUTE, width)

## Target: yellow disc with a ring that pulses outward (red for a suspect, blue for the player's point).
func _goal_icon(p: Vector2, k: float) -> void:
	var col := C_WAY if waypoint != Vector3.INF else (C_SUSPECT if goal_is_suspect else C_GOAL)
	if _no_pulse:
		_pulses.append([p, k])
	else:
		_pulse(p, k)
	if waypoint == Vector3.INF:
		# Phase 10al: the target is a red star with a soft glow (owner's reference)
		_cv.draw_circle(p, 15.0 * k, Color(C_STAR.r, C_STAR.g, C_STAR.b, 0.22))
		_cv.draw_circle(p, 10.5 * k, Color(C_STAR.r, C_STAR.g, C_STAR.b, 0.30))
		var star := PackedVector2Array()
		for i in 10:
			star.append(p + Vector2.from_angle(-PI * 0.5 + PI * i / 5.0) * (8.5 if i % 2 == 0 else 3.6) * k)
		var edge := PackedVector2Array()
		for i in 10:
			edge.append(p + Vector2.from_angle(-PI * 0.5 + PI * i / 5.0) * (10.5 if i % 2 == 0 else 4.8) * k)
		_cv.draw_colored_polygon(edge, Color(1, 1, 1, 0.9))
		_cv.draw_colored_polygon(star, C_STAR)
		return
	_cv.draw_circle(p, 9.0 * k, Color(0, 0, 0, 0.85))
	_cv.draw_circle(p, 7.0 * k, col)
	_cv.draw_circle(p, 2.5 * k, Color(0, 0, 0, 0.7))

func _pulse(p: Vector2, k: float) -> void:
	var col := C_WAY if waypoint != Vector3.INF else (C_SUSPECT if goal_is_suspect else C_GOAL)
	var ph := fmod(_t * 1.3, 1.0)
	_cv.draw_arc(p, (9.0 + ph * 12.0) * k, 0, TAU, 24, Color(col.r, col.g, col.b, 1.0 - ph), 2.5 * k)

## Mission start: a sleek minimal glowing blue dot (owner's map design, 12-30).
func _mission_icon(p: Vector2, k: float) -> void:
	_cv.draw_circle(p, 15.0 * k, Color(0.22, 0.72, 1.0, 0.13))
	_cv.draw_circle(p, 11.0 * k, Color(0.22, 0.72, 1.0, 0.28))
	_cv.draw_circle(p, 6.4 * k, Color(0.30, 0.80, 1.0))
	_cv.draw_circle(p, 2.4 * k, Color(1, 1, 1, 0.95))

## The player's car (when on foot): a small white car seen from above on a dark disc.
func _car_icon(p: Vector2, k: float) -> void:
	_cv.draw_circle(p, 11.0 * k, Color(0, 0, 0, 0.85))
	_cv.draw_circle(p, 9.0 * k, Color(0.30, 0.34, 0.40))
	_cv.draw_rect(Rect2(p + Vector2(-3.5, -6.5) * k, Vector2(7, 13) * k), Color(1, 1, 1))
	_cv.draw_rect(Rect2(p + Vector2(-2.5, -3.5) * k, Vector2(5, 3) * k), Color(0.30, 0.34, 0.40))

## Wrench icon (repair garage): blue disc, white handle and open jaw.
func _wrench(p: Vector2, k: float) -> void:
	_cv.draw_circle(p, 11.0 * k, Color(0, 0, 0, 0.85))
	_cv.draw_circle(p, 9.0 * k, Color(0.25, 0.55, 0.95))
	var a := p + Vector2(-4, 4) * k
	var b := p + Vector2(3, -3) * k
	_cv.draw_line(a, b, Color(1, 1, 1), 2.5 * k)
	_cv.draw_arc(b + Vector2(1, -1) * k, 3.2 * k, PI * 0.9, PI * 2.4, 8, Color(1, 1, 1), 2.0 * k)

func _mini_pt(p: Vector3, ppm: float, rot: float) -> Vector2:
	return mini_pt(p, player_pos, ppm, rot)

## The part of segment a-b inside a circle of radius R around the origin (empty when outside).
static func _clip(a: Vector2, b: Vector2, R: float) -> PackedVector2Array:
	var d := b - a
	var A := d.dot(d)
	if A < 0.0001:
		return PackedVector2Array()
	var B := 2.0 * a.dot(d)
	var C := a.dot(a) - R * R
	var disc := B * B - 4.0 * A * C
	if disc <= 0.0:
		return PackedVector2Array()
	var sq := sqrt(disc)
	var t0 := maxf((-B - sq) / (2.0 * A), 0.0)
	var t1 := minf((-B + sq) / (2.0 * A), 1.0)
	if t0 >= t1:
		return PackedVector2Array()
	return PackedVector2Array([a + d * t0, a + d * t1])

## The canvas size (1280x720 base, wider on long phones). Read from the viewport so the full map never
## depends on this Control's own layout (CI shot 18 drew into a 0x0 rect).
func _vs() -> Vector2:
	return get_viewport_rect().size

func _w2s(p: Vector3) -> Vector2:
	return _vs() * 0.5 + (Vector2(p.x, p.z) - _pan) * _zoom

func _s2w(s: Vector2) -> Vector3:
	var v := (s - _vs() * 0.5) / _zoom + _pan
	return Vector3(v.x, 0, v.y)

func _draw_full() -> void:
	var vs := _vs()
	_cv.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.032, 0.045, 0.066, 0.97))
	var tl := _w2s(Vector3(BOX.position.x, 0, BOX.position.y))
	_cv.draw_texture_rect(tex, Rect2(tl, BOX.size * _zoom), false)
	if streamer:
		for k in streamer.baked:
			var b: Dictionary = streamer.baked[k]
			var tr: Rect2 = b["rect"]
			# half a texel of overlap all round (same as the minimap): no transparent seam between tiles
			var pad := Vector2(TILE_PAD, TILE_PAD) * _zoom
			_cv.draw_texture_rect(b["tex"], Rect2(_w2s(Vector3(tr.position.x, 0, tr.position.y)) - pad, tr.size * _zoom + pad * 2.0), false)
	if route.size() >= 2:
		var sp := PackedVector2Array()
		for q in route:
			sp.append(_w2s(q))
		# owner's map design (12-30): a glowing electric-cyan line (wide halo, mid glow, bright core)
		_cv.draw_polyline(sp, Color(C_GPS.r, C_GPS.g, C_GPS.b, 0.10), 18.0, true)
		_cv.draw_polyline(sp, Color(C_GPS.r, C_GPS.g, C_GPS.b, 0.24), 11.0, true)
		_cv.draw_polyline(sp, Color(0.74, 0.98, 1.0), 5.0, true)
	# icons first, names last so a name is never hidden under an icon (owner's v9.2 report)
	var icons: Array[Vector2] = []
	for mp in missions:
		if filter == 2:
			continue
		_mission_icon(_w2s(mp), 1.3)
		icons.append(_w2s(mp))
	if garage != Vector3.INF and filter != 1:
		_wrench(_w2s(garage), 1.3)
		icons.append(_w2s(garage))
	if car_pos != Vector3.INF:
		_car_icon(_w2s(car_pos), 1.3)
		icons.append(_w2s(car_pos))
	var t := target()
	if t != Vector3.INF:
		_goal_icon(_w2s(t), 1.3)
		icons.append(_w2s(t))
	var pc := _w2s(player_pos)
	# soft forward view cone of the player chevron
	var cone := PackedVector2Array([pc])
	for i in 13:
		cone.append(pc + Vector2.from_angle(-PI * 0.5 - heading + deg_to_rad(-24.0 + 48.0 * float(i) / 12.0)) * 90.0)
	_cv.draw_colored_polygon(cone, Color(0.72, 0.94, 1.0, 0.10))
	var tri := PackedVector2Array([Vector2(0, -14), Vector2(9, 10), Vector2(0, 5), Vector2(-9, 10)])
	var tri_edge := PackedVector2Array([Vector2(0, -17), Vector2(12, 13), Vector2(0, 7), Vector2(-12, 13)])
	for i in tri.size():
		tri[i] = pc + tri[i].rotated(-heading)
		tri_edge[i] = pc + tri_edge[i].rotated(-heading)
	_cv.draw_colored_polygon(tri_edge, Color(0, 0, 0, 0.72))
	_cv.draw_colored_polygon(tri, Color(1, 1, 1))
	icons.append(pc)
	var minor := _zoom < 0.45   # zoomed out: district names only
	for l in map_labels:
		if minor and int(l[3]) < 24:
			continue
		var s := _w2s(Vector3(l[1], 0, l[2]))
		if s.x < -200 or s.y < -20 or s.x > vs.x + 200 or s.y > vs.y + 20:
			continue
		# a name that would sit on an icon moves above it
		for ic in icons:
			if absf(ic.x - s.x) < 90.0 and absf(ic.y - s.y) < 22.0:
				s.y = ic.y - 26.0
		var at := s + Vector2(-200, 8)
		draw_string_outline(font, at, l[0], HORIZONTAL_ALIGNMENT_CENTER, 400, l[3], 6, Color(0, 0, 0, 0.9))
		_cv.draw_string(font, at, l[0], HORIZONTAL_ALIGNMENT_CENTER, 400, l[3], Color(1, 1, 1) if l[3] >= 24 else Color(0.85, 0.87, 0.9))
	# ---- top header bar: smoked glass, brushed champagne-gold hairline, title + round close (right),
	# filter/legend chips (left)
	var bar := _bar_rect()
	_glass_card(bar, 32, 0.86, 0.5, 2)
	var cr := close_rect()
	var cc := cr.get_center()
	_cv.draw_circle(cc, 22.0, Color(0.09, 0.115, 0.15, 0.95))
	_cv.draw_arc(cc, 22.0, 0, TAU, 32, C_GOLD, 1.6, true)
	_cv.draw_line(cc + Vector2(-7, -7), cc + Vector2(7, 7), C_INK, 2.4, true)
	_cv.draw_line(cc + Vector2(7, -7), cc + Vector2(-7, 7), C_INK, 2.4, true)
	_cv.draw_string(font, Vector2(cr.position.x - 300.0, bar.position.y + 42.0), "نقشه تهران", HORIZONTAL_ALIGNMENT_RIGHT, 290.0, 30, C_INK)
	var chips := _chip_rects()
	for i in chips.size():
		var rc: Rect2 = chips[i]
		var on := filter == i
		var ckey := "chip|%d|%s" % [i, str(on)]
		var sb2: StyleBoxFlat = _sb_cache.get(ckey, null)
		if sb2 == null:
			sb2 = StyleBoxFlat.new()
			sb2.set_corner_radius_all(18)
			sb2.anti_aliasing = true
			if on:
				sb2.bg_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.92)
			else:
				sb2.bg_color = Color(C_GLASS.r, C_GLASS.g, C_GLASS.b, 0.55)
				sb2.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.38)
				sb2.set_border_width_all(1)
			_sb_cache[ckey] = sb2
		_cv.draw_style_box(sb2, rc)
		_cv.draw_string(font, Vector2(rc.position.x, rc.position.y + 24.0), _chip_defs()[i][0], HORIZONTAL_ALIGNMENT_CENTER, rc.size.x, 18, Color(0.06, 0.07, 0.09) if on else C_INK)
	# ---- bottom-left translucent smoked-glass info card: active waypoint distance and time
	var card := Rect2(26.0, vs.y - 132.0, 300.0, 92.0)
	_glass_card(card, 18, 0.86, 0.45, 2)
	if t != Vector3.INF:
		var dl := distance_left()
		var txt := ("%.1f کیلومتر" % (dl / 1000.0)) if dl >= 1000.0 else ("%d متر" % int(dl))
		_cv.draw_string(font, Vector2(card.position.x + 18.0, card.position.y + 44.0), txt, HORIZONTAL_ALIGNMENT_RIGHT, card.size.x - 36.0, 30, C_INK)
		var mins := maxi(1, roundi(dl / 10.0 / 60.0))
		_cv.draw_string(font, Vector2(card.position.x + 18.0, card.position.y + 42.0), "≈ %d دقیقه" % mins, HORIZONTAL_ALIGNMENT_LEFT, 110.0, 17, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.95))
		_cv.draw_line(Vector2(card.position.x + 18.0, card.position.y + 58.0), Vector2(card.end.x - 18.0, card.position.y + 58.0), Color(1, 1, 1, 0.14), 5.0, true)
		_cv.draw_line(Vector2(card.position.x + 18.0, card.position.y + 58.0), Vector2(card.position.x + 18.0 + (card.size.x - 36.0) * 0.25, card.position.y + 58.0), C_GOLD, 5.0, true)
		_cv.draw_string(font, Vector2(card.position.x + 18.0, card.position.y + 80.0), "مسیر فعال  •  نقطهٔ مقصد", HORIZONTAL_ALIGNMENT_RIGHT, card.size.x - 36.0, 15, Color(C_INK.r, C_INK.g, C_INK.b, 0.72))
	else:
		_cv.draw_string(font, Vector2(card.position.x + 14.0, card.position.y + 42.0), "مسیری فعال نیست", HORIZONTAL_ALIGNMENT_CENTER, card.size.x - 28.0, 20, C_INK)
		_cv.draw_string(font, Vector2(card.position.x + 14.0, card.position.y + 70.0), "روی نقشه بزن تا مقصد علامت بخورد", HORIZONTAL_ALIGNMENT_CENTER, card.size.x - 28.0, 14, Color(C_INK.r, C_INK.g, C_INK.b, 0.68))
	# ---- bottom-right minimal zoom (+ / −) pill and recenter button
	var zr := _zoom_rects()
	_glass_card(Rect2(zr[0].position.x, zr[0].position.y, 46.0, 92.0), 23, 0.84, 0.45, 2)
	var p1: Vector2 = (zr[0] as Rect2).get_center()
	var p2: Vector2 = (zr[1] as Rect2).get_center()
	_cv.draw_line(p1 + Vector2(-9, 0), p1 + Vector2(9, 0), C_INK, 2.6, true)
	_cv.draw_line(p1 + Vector2(0, -9), p1 + Vector2(0, 9), C_INK, 2.6, true)
	_cv.draw_line(p2 + Vector2(-9, 0), p2 + Vector2(9, 0), C_INK, 2.6, true)
	_cv.draw_line(Vector2(zr[0].position.x + 12.0, zr[0].position.y + 46.0), Vector2(zr[0].position.x + 34.0, zr[0].position.y + 46.0), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.25), 1.2, true)
	var rr := _recenter_rect()
	_glass_card(rr, 23, 0.84, 0.45, 2)
	var rc2 := rr.get_center()
	_cv.draw_arc(rc2, 9.0, 0, TAU, 24, C_GOLD, 1.8, true)
	_cv.draw_circle(rc2, 2.8, C_GPS)
	for dd: Vector2 in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		_cv.draw_line(rc2 + dd * 10.0, rc2 + dd * 14.5, C_GOLD, 1.8, true)
	var hint := "کشیدن: جابه‌جایی  •  دو انگشت: زوم  •  لمس: نقطهٔ مسیر"
	draw_string_outline(font, Vector2(0, vs.y - 22), hint, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, 5, Color(0, 0, 0, 0.8))
	_cv.draw_string(font, Vector2(0, vs.y - 22), hint, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, Color(1, 1, 1, 0.80))

## Rounded smoked-glass card with a brushed champagne-gold hairline (new map style, 12-30).
func _glass_card(rc: Rect2, radius: int, alpha := 0.86, border := 0.5, bw := 2) -> void:
	var key := "g|%d|%.2f|%.2f|%d" % [radius, alpha, border, bw]
	var sb: StyleBoxFlat = _sb_cache.get(key, null)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = Color(C_GLASS.r, C_GLASS.g, C_GLASS.b, alpha)
		sb.set_corner_radius_all(radius)
		sb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, border)
		sb.set_border_width_all(bw)
		sb.anti_aliasing = true
		_sb_cache[key] = sb
	_cv.draw_style_box(sb, rc)

func _bar_rect() -> Rect2:
	return Rect2(20.0, 14.0, _vs().x - 40.0, 64.0)

func close_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.end.x - 62.0, b.position.y + 10.0, 44.0, 44.0)

func _chip_defs() -> Array:
	return [["همه", 0], ["مأموریت", 1], ["تعمیرگاه", 2]]

func _chip_rects() -> Array:
	var b := _bar_rect()
	var out: Array = []
	var x := b.position.x + 20.0
	for cd in _chip_defs():
		var tw := font.get_string_size(cd[0], HORIZONTAL_ALIGNMENT_RIGHT, -1, 18).x
		var w := maxf(tw + 34.0, 66.0)
		out.append(Rect2(x, b.position.y + 14.0, w, 36.0))
		x += w + 8.0
	return out

func _zoom_rects() -> Array:
	var vs := _vs()
	return [Rect2(vs.x - 84.0, vs.y - 212.0, 46.0, 46.0), Rect2(vs.x - 84.0, vs.y - 166.0, 46.0, 46.0)]

func _recenter_rect() -> Rect2:
	var vs := _vs()
	return Rect2(vs.x - 84.0, vs.y - 110.0, 46.0, 46.0)

# ---------------------------------------------------------------- full map input (from TouchUI)

func open_full(v: bool) -> void:
	full_open = v
	_cache_sig = []
	_full_t = 0.0
	_touches.clear()
	if v:
		_idx = get_index()
		move_to_front()   # above the touch buttons (the fire button showed through the full map)
	elif _idx >= 0:
		get_parent().move_child(self, _idx)   # back under the settings and credits screens
		_idx = -1
	if v:
		_pan = Vector2(player_pos.x, player_pos.z)
	queue_redraw()

## Returns true when the event was used by the full map.
func full_input(event: InputEvent) -> bool:
	if not full_open:
		return false
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_tap_start = e.position
				_tap_moved = false
			elif _touches.size() == 2:
				var k := _touches.values()
				_pinch_d = (k[0] as Vector2).distance_to(k[1])
				_tap_moved = true
		else:
			if _touches.size() == 1 and not _tap_moved:
				tap(e.position)
			_touches.erase(e.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if not _touches.has(d.index):
			return true
		_touches[d.index] = d.position
		if _touches.size() == 1:
			if d.position.distance_to(_tap_start) > 12.0:
				_tap_moved = true
			_pan -= d.relative / _zoom
		elif _touches.size() >= 2:
			var k := _touches.values()
			var nd := (k[0] as Vector2).distance_to(k[1])
			if _pinch_d > 1.0:
				_zoom = clampf(_zoom * nd / _pinch_d, 0.25, 4.0)
			_pinch_d = nd
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = clampf(_zoom * 1.15, 0.25, 4.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = clampf(_zoom / 1.15, 0.25, 4.0)
	queue_redraw()
	return true

## A tap on the full map: the close button, or a waypoint (a tap on the waypoint again clears it).
func tap(pos: Vector2) -> void:
	if close_rect().grow(10).has_point(pos):
		open_full(false)
		return
	var chips := _chip_rects()
	for i in chips.size():
		if (chips[i] as Rect2).grow(4).has_point(pos):
			filter = i
			queue_redraw()
			return
	var zr := _zoom_rects()
	if (zr[0] as Rect2).grow(4).has_point(pos):
		_zoom = clampf(_zoom * 1.25, 0.25, 4.0)
		queue_redraw()
		return
	if (zr[1] as Rect2).grow(4).has_point(pos):
		_zoom = clampf(_zoom / 1.25, 0.25, 4.0)
		queue_redraw()
		return
	if _recenter_rect().grow(4).has_point(pos):
		_pan = Vector2(player_pos.x, player_pos.z)
		queue_redraw()
		return
	if _bar_rect().has_point(pos):
		return
	var w := _s2w(pos)
	if waypoint != Vector3.INF and _w2s(waypoint).distance_to(pos) < 30.0:
		waypoint = Vector3.INF
	else:
		# snap to the nearest road point so the route ends on a street
		waypoint = astar.get_point_position(astar.get_closest_point(w)) if w.length() > 0.0 else w
		var direct := w
		if direct.distance_to(waypoint) < 40.0:
			waypoint = direct
	update_route(0.0, true)

## Phase 10aa: script time of this part for the HUD's cpu-by-part line (Profiler.part_line).
func _process(delta: float) -> void:
	if not Profiler.on:
		_process_timed(delta)
		return
	var t0 := Time.get_ticks_usec()
	_process_timed(delta)
	Profiler.add("map", Time.get_ticks_usec() - t0)
