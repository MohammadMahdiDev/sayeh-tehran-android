class_name StreetLamp
extends RefCounted
## 12-31 evening (owner: «لگ دور میدون ازادی»): the ring lamps and every street lamp of the streamed
## tiles were the owner's Poly Haven street_lamp_01 model: ONE lamp is 30,610 triangles. Around the
## square 851 lamp instances (76 on the ring in City._lamps + 775 in the streamed tiles) put
## 26,049,110 triangles in the frame within 250 m — by far the heaviest geometry of the whole game
## (the next one, every building, car and tree together is ~13 M). MultiMesh instances are not
## culled one by one and the ring's MultiMesh AABB covers the whole square, so all of it was drawn
## every frame. This is the same lamp (same 3.87 m silhouette measured from the model: 0.30 m
## plinth, slim tapered post with a 0.70 m cross bar at 2.6 m, collar, tapered lantern 3.14-3.51 m,
## roof to 3.79 m) in ~350 flat-shaded triangles, one surface, vertex colours (no alpha-blended
## glass surface, so no sorting and one draw per MultiMesh instead of three). The night light pool
## under every lamp (Streamer.LampPools) is unchanged.

const HEIGHT := 3.87
const SIDES := 8
const METAL := Color(0.13, 0.13, 0.14)
const METAL_HI := Color(0.25, 0.25, 0.27)
const GLASS := Color(0.84, 0.81, 0.70)
const BULB := Color(0.98, 0.95, 0.85)

static var _mesh: ArrayMesh
static var _mat: StandardMaterial3D
static var tris := 0   # smoke: triangles of the one lamp

static func shared_mat() -> StandardMaterial3D:
	if _mat == null:
		_mat = MeshKit.material(0.55, 0.35)
	return _mat

static func shared_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# post: [y, radius] rings from the plinth to the collar under the lantern
	var post := [[0.0, 0.15], [0.14, 0.15], [0.16, 0.10], [0.42, 0.075], [0.70, 0.105], [0.84, 0.068],
		[2.50, 0.046], [2.72, 0.046], [3.00, 0.10], [3.13, 0.115]]
	_bands(st, post, METAL)
	_cap(st, 0.0, 0.15, false, METAL)
	_cap(st, 0.14, 0.15, true, METAL)
	# cross bar at 2.60-2.70 m along x (the model's only arm: x +-0.35, z +-0.055)
	MeshKit.box(st, Vector3(-0.35, 2.60, -0.055), Vector3(0.35, 2.70, 0.055), METAL_HI)
	for sx in [-1.0, 1.0]:
		MeshKit.box(st, Vector3(sx * 0.35 - 0.03, 2.56, -0.07), Vector3(sx * 0.35 + 0.03, 2.74, 0.07), METAL_HI)
	# lantern glass 3.13-3.51 m (tapered 0.115 -> 0.17 -> 0.12) and the roof above it
	_bands(st, [[3.13, 0.115], [3.22, 0.17], [3.44, 0.17], [3.51, 0.12]], GLASS)
	_bands(st, [[3.51, 0.19], [3.56, 0.19], [3.72, 0.075], [3.79, 0.05], [3.87, 0.02]], METAL)
	_cap(st, 3.87, 0.02, true, METAL)
	# bulb inside the lantern
	_bands(st, [[3.20, 0.02], [3.255, 0.035], [3.31, 0.02]], BULB)
	_cap(st, 3.31, 0.02, true, BULB)
	_mesh = st.commit()
	tris = int((_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
	return _mesh

static func _pt(k: int, r: float) -> Vector3:
	var a := TAU * (float(k) + 0.5) / float(SIDES)
	return Vector3(cos(a) * r, 0.0, sin(a) * r)

static func _bands(st: SurfaceTool, rings: Array, col: Color) -> void:
	for i in rings.size() - 1:
		var y0: float = rings[i][0]
		var r0: float = rings[i][1]
		var y1: float = rings[i + 1][0]
		var r1: float = rings[i + 1][1]
		for k in SIDES:
			var a := TAU * (float(k) + 0.5) / float(SIDES)
			var out := Vector3(cos(a), 0.12, sin(a))
			var p0 := _pt(k, r0) + Vector3(0, y0, 0)
			var p1 := _pt(k + 1, r0) + Vector3(0, y0, 0)
			var q1 := _pt(k + 1, r1) + Vector3(0, y1, 0)
			var q0 := _pt(k, r1) + Vector3(0, y1, 0)
			MeshKit.quad(st, p0, p1, q1, q0, out, col)

static func _cap(st: SurfaceTool, y: float, r: float, up: bool, col: Color) -> void:
	var c := Vector3(0.0, y, 0.0)
	var out := Vector3.UP if up else Vector3.DOWN
	for k in SIDES:
		MeshKit.tri(st, c, _pt(k, r) + Vector3(0, y, 0), _pt(k + 1, r) + Vector3(0, y, 0), out, col)
