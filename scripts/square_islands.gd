class_name SquareIslands
extends RefCounted
## 12-31 (owner's screenshot of میدان انقلاب: «میدان‌ها اکثراً فقط دایرهٔ خالی هستن بدون نماد واقعی»):
## every named roundabout that has a real enclosed island (assets/map/squares.json, written offline by
## tools/square_place.py) gets a low-poly landscaped island: raised stone kerb, lush green lawn, and
##  - a tiered low-poly fountain (radius >= 3.5 m),
##  - a small stepped geometric monument (smaller islands),
##  - میدان انقلاب: an iconic white/ivory sweeping dome on a stepped stone plinth with a flower ring.
## Everything is ONE merged vertex-coloured mesh (one draw call, no shadow) plus simple central
## collision (layers stay 1: the player's car and Arash; traffic ignores it).

static var planned := 0
static var built := 0
static var tris := 0
static var fountains := 0
static var monuments := 0
static var enghelab_h := 0.0
static var enghelab_ok := false
static var min_r := 1e9
static var max_h := 0.0
static var empty := 0

const STONE := Color(0.82, 0.80, 0.75)
const STONE_D := Color(0.62, 0.60, 0.56)
const STONE_L := Color(0.90, 0.88, 0.83)
const GRASS := Color(0.23, 0.49, 0.17)
const GRASS_L := Color(0.31, 0.58, 0.22)
const BUSH := Color(0.16, 0.38, 0.15)
const WATER := Color(0.28, 0.55, 0.68)
const IVORY := Color(0.97, 0.95, 0.88)
const IVORY_D := Color(0.86, 0.83, 0.74)
const GOLD := Color(0.88, 0.70, 0.28)
const BRONZE := Color(0.42, 0.36, 0.24)
const TEAL := Color(0.16, 0.38, 0.40)
const FLOWERS := [Color(0.86, 0.24, 0.26), Color(0.94, 0.74, 0.22), Color(0.90, 0.48, 0.62), Color(0.93, 0.90, 0.84)]

## Ring from (r0, y0) to (r1, y1) around `o`. mode: "out" outer wall/slope, "in" inner wall, "up" top ring.
static func _ring(st: SurfaceTool, o: Vector3, r0: float, y0: float, r1: float, y1: float, col: Color, seg: int, mode := "out") -> void:
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var mid := (d0 + d1) * 0.5
		var p0 := o + d0 * r0 + Vector3(0, y0, 0)
		var p1 := o + d1 * r0 + Vector3(0, y0, 0)
		var q0 := o + d1 * r1 + Vector3(0, y1, 0)
		var q1 := o + d0 * r1 + Vector3(0, y1, 0)
		var hint: Vector3
		match mode:
			"up": hint = Vector3(mid.x * 0.05, 1.0, mid.z * 0.05)
			"in": hint = -mid + Vector3(0, (y0 - y1) * 0.4, 0)
			"down": hint = Vector3(0, -1, 0)
			_: hint = mid + Vector3(0, (y0 - y1) * 0.4, 0)
		MeshKit.quad(st, p0, p1, q0, q1, hint, col)

static func _disc(st: SurfaceTool, o: Vector3, r: float, y: float, col: Color, seg: int, up := true) -> void:
	var c := o + Vector3(0, y, 0)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		MeshKit.tri(st, c, o + Vector3(cos(a0) * r, y, sin(a0) * r), o + Vector3(cos(a1) * r, y, sin(a1) * r),
			Vector3.UP if up else Vector3.DOWN, col)

## A low-poly cone/sphere-ish bush at p.
static func _bush(st: SurfaceTool, p: Vector3, r: float, h: float, col: Color) -> void:
	var seg := 6
	_ring(st, p, r, 0.24, r * 0.72, 0.24 + h * 0.55, col, seg, "out")
	_ring(st, p, r * 0.72, 0.24 + h * 0.55, 0.02, 0.24 + h, col, seg, "out")
	_disc(st, p, r * 0.72, 0.24 + h * 0.55, col, seg)

static func _fountain(st: SurfaceTool, o: Vector3, r: float) -> float:
	var br := clampf(r * 0.46, 1.25, 4.2)
	var seg := 16 if br > 2.0 else 12
	_ring(st, o, br, 0.20, br, 0.52, STONE, seg, "out")          # basin wall
	_ring(st, o, br, 0.52, br - 0.28, 0.52, STONE_L, seg, "up")   # rim
	_ring(st, o, br - 0.28, 0.52, br - 0.32, 0.40, STONE_D, seg, "in")
	_disc(st, o, br - 0.32, 0.42, WATER, seg)                    # water
	_ring(st, o, 0.34, 0.42, 0.24, 1.30, STONE_D, 10, "out")      # pedestal
	_ring(st, o, 0.24, 1.30, 0.95, 1.62, STONE, 12, "out")        # lower bowl underside
	_ring(st, o, 0.95, 1.62, 0.95, 1.70, STONE_L, 12, "out")
	_ring(st, o, 0.95, 1.70, 0.86, 1.70, STONE_L, 12, "up")
	_disc(st, o, 0.86, 1.66, WATER, 12)
	_ring(st, o, 0.14, 1.66, 0.09, 2.42, STONE_D, 8, "out")
	_ring(st, o, 0.09, 2.42, 0.56, 2.68, STONE, 12, "out")
	_ring(st, o, 0.56, 2.68, 0.56, 2.76, STONE_L, 12, "out")
	_ring(st, o, 0.56, 2.76, 0.50, 2.76, STONE_L, 12, "up")
	_disc(st, o, 0.50, 2.72, WATER, 12)
	_ring(st, o, 0.08, 2.72, 0.03, 3.12, GOLD, 6, "out")
	if r >= 5.5:   # cypress ring on the bigger islands (low-poly cones)
		var n := 6 if r < 9.0 else 8
		for k in n:
			var a := TAU * float(k) / float(n) + 0.3
			var p := o + Vector3(cos(a), 0, sin(a)) * (r * 0.70)
			_bush(st, p, 0.55, 2.4, BUSH)
	return 3.12

static func _monument(st: SurfaceTool, o: Vector3, r: float) -> float:
	var seg := 12
	var p0 := r * 0.52
	_ring(st, o, p0, 0.20, p0, 0.58, STONE, seg, "out")
	_ring(st, o, p0, 0.58, p0 - 0.14, 0.58, STONE_L, seg, "up")
	_ring(st, o, p0 - 0.14, 0.58, p0 - 0.14, 0.88, STONE, seg, "out")
	_ring(st, o, p0 - 0.14, 0.88, p0 - 0.26, 0.88, STONE_L, seg, "up")
	# geometric bronze/teal prism with a pointed gold tip
	var w := maxf(0.22, r * 0.20)
	var top := 1.35 + r * 0.55
	_ring(st, o, w, 0.88, w * 0.72, top, TEAL, 6, "out")
	_ring(st, o, w * 0.72, top, 0.02, top + 0.55 + r * 0.22, GOLD, 6, "out")
	_disc(st, o, w * 0.72, top, BRONZE, 6)
	return top + 0.55 + r * 0.22

static func _enghelab(st: SurfaceTool, o: Vector3, r: float) -> float:
	var seg := 24
	# flower / accent ring on the lawn
	for k in 24:
		var a0 := TAU * float(k) / 24.0
		var a1 := TAU * float(k + 1) / 24.0
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var rr0 := r * 0.70
		var rr1 := r * 0.76
		var p0 := o + d0 * rr0 + Vector3(0, 0.29, 0)
		var p1 := o + d1 * rr0 + Vector3(0, 0.29, 0)
		var q0 := o + d1 * rr1 + Vector3(0, 0.29, 0)
		var q1 := o + d0 * rr1 + Vector3(0, 0.29, 0)
		MeshKit.quad(st, p0, p1, q0, q1, Vector3.UP, FLOWERS[k % FLOWERS.size()])
	# stepped stone plinth
	var pr := r * 0.50
	_ring(st, o, pr, 0.20, pr, 0.58, STONE, 16, "out")
	_ring(st, o, pr, 0.58, pr - 0.18, 0.58, STONE_L, 16, "up")
	var pr2 := pr - 0.32
	_ring(st, o, pr2, 0.58, pr2, 0.94, STONE, 16, "out")
	_ring(st, o, pr2, 0.94, pr2 - 0.16, 0.94, STONE_L, 16, "up")
	var pr3 := pr2 - 0.28
	_ring(st, o, pr3, 0.94, pr3, 1.28, STONE, 16, "out")
	_disc(st, o, pr3, 1.30, STONE_L, 16)
	# ivory sweeping dome (faceted profile, flat-shaded)
	var prof := [[pr3 * 0.82, 1.30], [pr3 * 0.84, 1.62], [pr3 * 0.82, 2.20], [pr3 * 0.72, 2.80], [pr3 * 0.56, 3.34], [pr3 * 0.36, 3.76], [pr3 * 0.16, 4.02]]
	for i in range(1, prof.size()):
		var r0: float = prof[i - 1][0]
		var y0: float = prof[i - 1][1]
		var r1: float = prof[i][0]
		var y1: float = prof[i][1]
		_ring(st, o, r0, y0, r1, y1, IVORY if i % 2 == 1 else IVORY_D, 20, "out")
	_ring(st, o, pr3 * 0.16, 4.02, 0.03, 4.20, IVORY, 20, "out")
	# four thin ivory ribs up the dome (book-page ribs)
	for k in 4:
		var ang := TAU * float(k) / 4.0 + PI * 0.25
		var dir := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-dir.z, 0, dir.x) * 0.11
		for i in range(1, prof.size()):
			var a0: Vector3 = o + dir * (float(prof[i - 1][0]) + 0.07) + Vector3(0, float(prof[i - 1][1]), 0)
			var a1: Vector3 = o + dir * (float(prof[i][0]) + 0.07) + Vector3(0, float(prof[i][1]), 0)
			MeshKit.quad(st, a0 - side, a0 + side, a1 + side, a1 - side, dir + Vector3(0, 0.4, 0), IVORY_D)
	# gold finial
	_ring(st, o, 0.14, 4.18, 0.10, 4.48, GOLD, 8, "out")
	_ring(st, o, 0.10, 4.48, 0.02, 4.80, GOLD, 8, "out")
	return 4.80

## Builds one island and returns its tallest point.
static func _island(st: SurfaceTool, x: float, z: float, r: float, kind: String) -> float:
	var o := Vector3(x, 0.0, z)
	var seg := 12 if r < 2.5 else (16 if r < 5.0 else 24)
	_ring(st, o, r, 0.02, r, 0.30, STONE, seg, "out")             # stone kerb
	_ring(st, o, r, 0.30, r - 0.30, 0.30, STONE_L, seg, "up")
	_ring(st, o, r - 0.30, 0.30, r - 0.30, 0.25, STONE_D, seg, "in")
	_disc(st, o, r - 0.30, 0.27, GRASS, seg)                      # lush lawn
	_disc(st, o, (r - 0.30) * 0.62, 0.282, GRASS_L, seg)
	# a few low bushes on the lawn of the larger islands
	if r >= 4.5 and kind != "enghelab":
		for k in 4:
			var a := TAU * float(k) / 4.0 + 0.55
			_bush(st, o + Vector3(cos(a), 0, sin(a)) * (r * 0.66), 0.42, 0.85, BUSH)
	match kind:
		"enghelab":
			return _enghelab(st, o, r)
		"fountain":
			fountains += 1
			return _fountain(st, o, r)
		_:
			monuments += 1
			return _monument(st, o, r)

static func build(root: Node3D) -> void:
	planned = 0
	built = 0
	tris = 0
	fountains = 0
	monuments = 0
	enghelab_h = 0.0
	enghelab_ok = false
	min_r = 1e9
	max_h = 0.0
	empty = 0
	var f := FileAccess.open("res://assets/map/squares.json", FileAccess.READ)
	if f == null:
		empty = -1
		return
	var data = JSON.parse_string(f.get_as_text())
	if not (data is Array):
		empty = -1
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "SquareIslandsBody"
	body.collision_layer = 1
	body.collision_mask = 0
	for e in data:
		if not (e is Array) or (e as Array).size() < 5:
			continue
		planned += 1
		var name := String(e[0])
		var x := float(e[1])
		var z := float(e[2])
		var r := float(e[3])
		var kind := String(e[4])
		var h := _island(st, x, z, r, kind)
		built += 1
		min_r = minf(min_r, r)
		max_h = maxf(max_h, h)
		if kind == "enghelab":
			enghelab_h = h
			enghelab_ok = h >= 4.0 and r >= 4.0
		var o := Vector3(x, 0, z)
		var cs := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		cy.radius = r
		cy.height = 0.34
		cs.shape = cy
		cs.position = o + Vector3(0, 0.17, 0)
		body.add_child(cs)
		var cs2 := CollisionShape3D.new()
		var cy2 := CylinderShape3D.new()
		cy2.radius = clampf(r * 0.50, 0.45, 3.0)
		cy2.height = clampf(h, 0.7, 3.6)
		cs2.shape = cy2
		cs2.position = o + Vector3(0, cy2.height * 0.5, 0)
		body.add_child(cs2)
	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var arr := mesh.surface_get_arrays(0)
		if not arr.is_empty() and arr[Mesh.ARRAY_VERTEX] != null:
			tris = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	var mi := MeshInstance3D.new()
	mi.name = "SquareIslands"
	mi.mesh = mesh
	mi.material_override = MeshKit.material(0.78)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	root.add_child(body)
	if built == 0:
		empty = 1
