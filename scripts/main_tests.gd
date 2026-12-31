extends "res://scripts/main_bench.gd"
## Phase 10aq: split out of main.gd (no change in behaviour): the smoke test (--smoke, which must print
## SMOKE OK in CI) and every check it runs. main.tscn runs this script; the game itself is main.gd.

## 12-31 deep audit: start of _smoke in milliseconds, printed as SMOKE TIME at the end (the CI job
## kills the smoke at 300 s: this line tells at a glance how much headroom a runner had).
var smoke_t0 := 0

## Physics acceptance (v6 stage 1), simulated at 60 Hz without rendering: 3 minutes of hard
## driving round the ring and up the avenues must never put the car's centre on a kerb-guarded
## zone; a car aimed at a trunk and at a lamp pole must stop in front of it.
func _drive_test() -> String:
	var c := cars[3]
	var dt := 1.0 / 60.0
	var a0 := deg_to_rad(-60.0)
	c.global_transform = Transform3D(Basis.looking_at(Geo.ring_tangent(a0, 13.0), Vector3.UP), Geo.ring_point(a0, 13.0))
	c.speed = 0.0
	var bad := 0
	var worst := ""
	var hits := 0
	var path := 0.0
	var last := c.global_position
	# A driver that follows the road but keeps swerving into the kerbs on purpose: 150 s round
	# the ring (target lane swings from the park kerb to the sidewalk kerb), then 30 s up the
	# west avenue weaving from sidewalk to median.
	var av := deg_to_rad(180.0)
	var av_dir := Vector3(cos(av), 0, -sin(av))
	var av_side := Vector3(-av_dir.z, 0, av_dir.x)
	var av_start := Geo.ring_point(av, Geo.ROAD_W - 2.0)
	for i in 180 * 60:
		var t := i * dt
		if i == 150 * 60:
			c.global_transform = Transform3D(Basis.looking_at(av_dir, Vector3.UP), av_start + av_dir * 20.0 + av_side * 7.0)
			c.speed = 0.0
			last = c.global_position
		var p := c.global_position
		var want: Vector3
		if t < 150.0:
			var g := _grow_of(p)
			var ang := atan2(-p.z / (Geo.PARK_RZ + g), p.x / (Geo.PARK_RX + g))
			var target := Geo.ROAD_W * 0.5 + sin(t * 0.45) * (Geo.ROAD_W * 0.5 - 2.0)   # v8: no kerb walls, so swerve lane to lane
			var n := Vector3(p.x / pow(Geo.PARK_RX + g, 2), 0, p.z / pow(Geo.PARK_RZ + g, 2)).normalized()
			want = (Geo.ring_tangent(ang, g) + n * clampf((target - g) * 0.08, -0.8, 0.8)).normalized()
		else:
			var lat := (p - av_start).dot(av_side)
			var tl := 3.0 + (sin(t * 0.6) * 0.5 + 0.5) * (Geo.AVENUE_W * 0.5 - 5.0)
			want = (av_dir + av_side * clampf((tl - lat) * 0.1, -0.8, 0.8)).normalized()
		var f := -c.global_transform.basis.z
		var st := clampf(-atan2(f.cross(want).y, f.dot(want)) * 2.5, -1.0, 1.0)
		var thr := 1.0 if c.speed < 16.0 else 0.0
		c.drive(thr, st, dt)
		if c.get_slide_collision_count() > 0:
			hits += 1
		path += c.global_position.distance_to(last)
		last = c.global_position
		var z := _zone(c.global_position)
		if z != "road":
			bad += 1
			worst = "%s at %s t=%.1f" % [z, str(c.global_position), t]
		if absf(c.global_rotation.x) > 0.01 or absf(c.global_rotation.z) > 0.01 or absf(c.global_position.y) > 0.01:
			return "car tipped at t=%.1f" % t
	print("DRIVE 180s: %.0f m driven, frames touching an obstacle=%d, frames off the road (kerb/flowers/lawn, now allowed)=%d" % [path, hits, bad])
	if path < 400.0:
		return "drive test car got stuck (%.0f m)" % path
	print("DRIVE damage after 180 s: level %d, health %.0f" % [c.damage_level, c.health])
	c.repair()
	# trunk and pole: aim at them from 8 m inside the park / on the sidewalk
	var targets := {}
	for n in ["TrunkBodies", "LampPoles"]:
		var b := find_child(n, true, false) as StaticBody3D
		if b == null or b.get_child_count() == 0:
			return "no " + n
		targets[n] = (b.get_child(b.get_child_count() / 2) as CollisionShape3D).global_position
	# kerbs off for this part, so only the trunk or pole itself can stop the car
	c.collision_mask = 1 | 2
	for n in targets:
		var tp: Vector3 = targets[n]
		tp.y = 0.0
		var ang := atan2(-tp.z / Geo.PARK_RZ, tp.x / Geo.PARK_RX)
		var from := tp + Geo.ring_tangent(ang, 0.0) * 8.0  # along the row, away from walls
		c.global_transform = Transform3D(Basis.looking_at(tp - from, Vector3.UP), from)
		c.speed = 0.0
		c.repair()
		for i in 240:
			c.drive(1.0, 0.0, dt)
		var d := Vector2(c.global_position.x - tp.x, c.global_position.z - tp.z).length()
		var need: float = CarModels.spec(c.model)["len"] * 0.5
		print("DRIVE %s: stopped %.2f m from it (half length %.2f)" % [n, d, need])
		if d < need or d > need + 1.0:
			return "%s: stopped at %.2f m, expected just in front of it" % [n, d]
	c.collision_mask = 1 | 2 | City.LAYER_KERB
	# v8 acceptance 1: a medium-speed hit on the park-edge flower bed slows the car, never stops it.
	c.repair()
	var fa := deg_to_rad(-100.0)
	var fp := Geo.ring_point(fa, 3.0)
	var inward := -Vector3(fp.x / pow(Geo.PARK_RX + 3.0, 2), 0, fp.z / pow(Geo.PARK_RZ + 3.0, 2)).normalized()
	var fdir := (Geo.ring_tangent(fa, 3.0) * 0.8 + inward * 0.6).normalized()
	c.global_transform = Transform3D(Basis.looking_at(fdir, Vector3.UP), fp)
	c.speed = 12.0
	var on_flowers := 0
	var min_sp := 99.0
	var f0 := c.global_position
	for i in 90:
		c.drive(0.4, 0.0, dt)
		if c.surf == 3:
			on_flowers += 1
			min_sp = minf(min_sp, c.speed)
	var fmoved := c.global_position.distance_to(f0)
	print("FLOWERBED: 12 m/s at 37 deg: %d frames on flowers, slowest %.1f m/s there, moved %.1f m in 1.5 s, end %.1f m/s" % [on_flowers, min_sp, fmoved, c.speed])
	if on_flowers == 0:
		return "flowerbed test never reached the bed"
	if min_sp < 3.0 or fmoved < 8.0:
		return "flowerbed stopped the car"
	# v9: light hits never kill the engine: twelve 6 m/s bumps leave the car at stage 2 or less.
	c.repair()
	for k in 12:
		c.take_hit(6.0, c.global_transform * Vector3(0.6, 0.7, -c.half_l))
	print("DAMAGE: twelve light hits -> stage %d, health %.0f, %d vertices dented" % [c.damage_level, c.health, c.dents])
	if c.damage_level > 2 or c.dents == 0:
		return "light hits killed the engine or made no dent"
	c.repair()
	if c.damage_level != 0 or (c.visual.get_node("Body") as MeshInstance3D).has_meta("orig_mesh"):
		return "repair did not restore the car"
	# Hard hits in a row (lamp pole, 13 m/s, head-on) take the car through the stages to a dead engine.
	var pole := find_child("LampPoles", true, false) as StaticBody3D
	var pp := (pole.get_child(pole.get_child_count() / 3) as CollisionShape3D).global_position
	pp.y = 0.0
	var pang := atan2(-pp.z / Geo.PARK_RZ, pp.x / Geo.PARK_RX)
	var levels := []
	for k in 5:
		if c.dead:
			break
		var from := pp + Geo.ring_tangent(pang, 0.0) * 6.0
		c.global_transform = Transform3D(Basis.looking_at(pp - from, Vector3.UP), from)
		c.speed = 13.0
		for i in 60:
			c.drive(0.0, 0.0, dt)
		levels.append(c.damage_level)
	c.global_transform = Transform3D(Basis.looking_at(Geo.ring_tangent(a0, 13.0), Vector3.UP), Geo.ring_point(a0, 13.0))
	c.speed = 0.0
	for i in 60:
		c.drive(1.0, 0.0, dt)
	print("DAMAGE: levels after hits %s, health %.0f, speed after 1 s full throttle %.2f m/s" % [str(levels), c.health, c.speed])
	# owner 12-30: hard pole hits take the car through stage 3 to stage 4 (wrecked, dark smoke); the
	# stage-4 message says «موتور خاموش شد» and the engine must really be off: holding throttle gives no
	# drive (nor reverse). repair() brings it back.
	# (a heavy hit may jump stage 3 straight to 4: the stages must only climb and reach 4)
	if levels.size() < 3 or levels[-1] < 4 or levels.max() < 3 or c.dead or absf(c.speed) > 0.05:
		return "hard hits did not reach stage 4, or a stage-4 engine still drives"
	c.repair()
	c.speed = 0.0
	for i in 60:
		c.drive(1.0, 0.0, dt)
	if c.speed < 0.3:
		return "repair did not bring the engine back after stage 4"
	c.repair()
	c.speed = 0.0
	# v9.3: every model at stage 2+: windscreen found and cracked, one headlight broken; dent time
	var seen := {}
	for pc: Car in cars:
		if seen.has(pc.model):
			continue
		seen[pc.model] = true
		pc.repair()
		for k in 4:
			pc.take_hit(12.0, pc.global_transform * Vector3(-0.6, 0.7, -pc.half_l))
		print("DAMAGE93 %s: stage %d, windscreen triangles cracked %d, headlight triangles broken %d, slowest dent %.2f ms (CI CPU), bent wheel %s" % [
			pc.model, pc.damage_level, pc.cracked, pc.lamp_broken, pc.dent_ms, pc.visual.has_meta("bent")])
		pc.repair()
		if pc.lamp_broken != 0 or pc.cracked != 0:
			return "repair left glass or lamp broken"
	return ""

## Phase 10v2: a ring car eases in behind a stopped one in its lane and waits in the queue
## (stops 5-10 m from its centre, never touches it).
func _queue_test() -> String:
	var lead: Car = null
	var fol: Car = null
	for t in traffic:
		if t.path.size() < 2 and not street_cars.has(t) and t.mode == Car.Mode.TRAFFIC:
			if lead == null:
				lead = t
			elif t.lane_grow == lead.lane_grow:
				fol = t
				break
	if lead == null or fol == null:
		return "queue test: no two ring cars in one lane"
	var keep_cruise := lead.cruise
	var lg := lead.lane_grow
	var r := (Geo.PARK_RX + lg + Geo.PARK_RZ + lg) * 0.5
	lead.cruise = 0.0
	lead.speed = 0.0
	fol.lane_angle = lead.lane_angle - 32.0 / r
	fol.global_transform = Transform3D(Basis.looking_at(Geo.ring_tangent(fol.lane_angle, lg), Vector3.UP), Geo.ring_point(fol.lane_angle, lg))
	fol.speed = fol.cruise
	fol.rejoin = 1.0
	var others: Array[Car] = []
	for t in traffic:
		if t != lead and t != fol:
			others.append(t)
			fol.add_collision_exception_with(t)
			lead.add_collision_exception_with(t)
	var closest := 99.0
	# Phase 10am: up to 3 s more while the follower is still creeping in (with the 2 s shorter
	# get-out the ring pair picked here changed and one still rolled at 0.6 m/s at frame 360)
	# 12-31 deep audit (smoke time: CI's 300 s): the floor before an early stop is 8 s instead of 12 s;
	# a follower that is still creeping in runs to the same 540-frame cap as before
	for i in 540:
		await get_tree().physics_frame
		lead.speed = 0.0
		closest = minf(closest, fol.global_position.distance_to(lead.global_position))
		if i >= 240 and fol.speed <= 0.3:
			break
	var gap := fol.global_position.distance_to(lead.global_position)
	print("QUEUE: follower stopped %.1f m behind (closest %.1f), speed %.1f m/s" % [gap, closest, fol.speed])
	for t in others:
		fol.remove_collision_exception_with(t)
		lead.remove_collision_exception_with(t)
	lead.cruise = keep_cruise
	if gap < 5.0 or gap > 10.0 or closest < 5.0 or fol.speed > 0.5:
		return "queue test: follower did not line up (gap %.1f m)" % gap
	return ""

## Car-vs-car impact (v6 stage 1, owner: "when I hit cars they just stop"): the 405 rams a parked
## car at full throttle; the parked car must be shoved and turned, the 405 must lose speed and not
## pass through. Then a shoved traffic car must ease back into its lane.
## Phase 10bg: speed-dependent steering. No frame awaits (they shifted the crash test's timing):
## the car is stepped by hand on a straight, then put back where it was.
func _steer_test() -> String:
	var c: Car = cars[3]
	var keep := c.global_transform
	var keep_dmg: int = c.damage_level
	c.damage_level = 0   # a bent wheel from the crash test would pull and shake the steering
	var keep_mode := c.mode
	c.mode = Car.Mode.PLAYER   # a parked or traffic car's wheels follow its turn rate instead
	c.no_tip = true
	var dt := 1.0 / 60.0
	var out := ""
	# slow: full lock reached within about a sixth of a second
	c.speed = 3.0
	c.steer = 0.0
	c.yaw_rate = 0.0
	for i in 12:
		c.drive(0.0, 1.0, dt)
		c.speed = 3.0
		c.global_transform = keep   # stay put: no kerb or car hit (they bend the wheel) during the test
		c.damage_level = 0
	var slow := c.steer
	# fast: one frame moves the wheel at most 4/60 plus a little, and the lock stops near 80%
	c.speed = c.MAX_SPEED
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.drive(0.0, 1.0, dt)
	c.speed = c.MAX_SPEED
	var first := c.steer
	for i in 90:
		c.drive(0.0, 1.0, dt)
		c.speed = c.MAX_SPEED
		c.global_transform = keep
		c.damage_level = 0
	var fast := c.steer
	# release: back to centre at 8/s
	for i in 30:
		c.drive(0.0, 0.0, dt)
		c.speed = c.MAX_SPEED
		c.global_transform = keep
		c.damage_level = 0
	var back := c.steer
	# 10bh: one second of handbrake from 20 m/s, coasting, takes off about 9 m/s (plus drag)
	c.global_transform = keep
	c.velocity = Vector3.ZERO
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.speed = 20.0
	c.handbrake = true
	for i in 60:
		c.drive(0.0, 0.0, dt)
	c.handbrake = false
	var hb := 20.0 - c.speed
	print("SMOKE STEER slow=%.2f first_fast=%.3f fast_lock=%.2f released=%.2f handbrake_drop=%.1f" % [slow, first, fast, back, hb])
	if hb < 8.5:
		out = "handbrake took off %.1f m/s in 1 s" % hb
	if slow < 0.95 or first > 0.08 or fast > 0.85 or fast < 0.75 or absf(back) > 0.02:   # 10bl: lock 80% at top speed, 4/s
		out = "steering (slow %.2f, first %.3f, lock %.2f, back %.2f)" % [slow, first, fast, back]
	c.speed = 0.0
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.global_transform = keep
	c.velocity = Vector3.ZERO
	c.damage_level = keep_dmg
	c.mode = keep_mode
	c.no_tip = false
	return out

## 12-31 deep audit: the «برگرداندن» (reset) button of the HUD calls Car.reset_to_road. Checked here for
## the first time: a car nose-to-tail 0.5 m behind a parked car is backed off 2 m (the ray ahead hits
## that car), its speed, knock and spin are cleared, it sits on the ground from the downward ray (not
## sunk into the road and not on a stale y) — and the transform written from outside the physics tick
## (the button's signal runs in _process) resets the physics interpolation, so the interpolated body
## cannot glide over the map for a frame.
func _reset_test() -> String:
	var c: Car = cars[2]
	var tgt: Car = cars[0]
	var keep := c.global_transform
	var keep_mode := c.mode
	var keep_speed := c.speed
	var keep_knock := c.knock
	var keep_spin := c.knock_spin
	var keep_flipped := c.flipped
	var tb := tgt.global_transform
	var fwd := -tb.basis.z
	var gap := c.half_l + tgt.half_l + 0.5
	c.mode = Car.Mode.PARKED
	c.flipped = false
	c.global_transform = Transform3D(tb.basis, tb.origin - fwd * gap)
	c.speed = 14.0
	c.knock = Vector3(2.0, 0.0, 1.0)
	c.knock_spin = 0.5
	c.velocity = Vector3.ZERO
	await get_tree().physics_frame   # the physics server sees the placed car before the rays
	var p0 := c.global_position
	c.reset_to_road()
	var moved := c.global_position.distance_to(p0)
	var back := (c.global_position - p0).dot(-fwd)
	var y := c.global_position.y
	var ok: bool = absf(moved - 2.0) < 0.15 and absf(back - 2.0) < 0.15 and absf(y) < 1.0 \
		and c.speed == 0.0 and c.knock == Vector3.ZERO and c.knock_spin == 0.0 and not c.flipped and not c.fallen \
		and is_zero_approx(c.visual.position.y)
	print("SMOKE RESET moved=%.2f back=%.2f y=%.2f speed=%.1f knock=%.1f spin=%.1f flipped=%s ok=%s" % [moved, back, y, c.speed, c.knock.length(), c.knock_spin, c.flipped, ok])
	c.mode = keep_mode
	c.global_transform = keep
	c.reset_physics_interpolation()
	c.speed = keep_speed
	c.knock = keep_knock
	c.knock_spin = keep_spin
	c.flipped = keep_flipped
	await get_tree().physics_frame
	if not ok:
		return "reset: moved %.2f m (back %.2f m), y %.2f, speed %.1f, knock %.1f, spin %.2f, flipped %s" % [moved, back, y, c.speed, c.knock.length(), c.knock_spin, c.flipped]
	return ""

## 12-31 (owner: «206 داخلش معلوم نیست» + the faceted blue roof of screenshot 1000103045): the 206's
## Windows surface is dark translucent glass (alpha blend), the body normals are smoothed (no flat
## faceted triangles) and a simple interior (seats, headrests, dash) sits behind the glass.
func _car206_test() -> String:
	var c := Car.new()
	add_child(c)
	c.setup("206", Color(0.3, 0.45, 0.75), false)
	c.mode = Car.Mode.PARKED
	var body := c.visual.find_child("Body", true, false) as MeshInstance3D
	var glass_s := -1
	var glass_mat: StandardMaterial3D = null
	var flat := 0
	var tris := 0
	if body != null and body.mesh != null:
		for s in body.mesh.get_surface_count():
			var m := body.mesh.surface_get_material(s)
			if m is StandardMaterial3D and (m as StandardMaterial3D).resource_name == "car_glass_206":
				glass_s = s
				glass_mat = m as StandardMaterial3D
			var a := body.mesh.surface_get_arrays(s)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if ns.size() != vs.size() or idx.is_empty():
				continue
			for t in range(0, idx.size(), 3):
				var fn := (vs[idx[t + 1]] - vs[idx[t]]).cross(vs[idx[t + 2]] - vs[idx[t]])
				if fn.length() < 0.00000001:
					continue
				fn = fn.normalized()
				tris += 1
				if fn.dot(ns[idx[t]]) > 0.999 and fn.dot(ns[idx[t + 1]]) > 0.999 and fn.dot(ns[idx[t + 2]]) > 0.999:
					flat += 1
	var glass_ok: bool = glass_mat != null and glass_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA \
		and glass_mat.albedo_color.a > 0.2 and glass_mat.albedo_color.a < 0.8 and glass_s >= 0
	# the raw GLB was 93% flat-shaded triangles; smoothed normals leave only a few coplanar ones
	var smooth_ok: bool = tris > 100 and flat * 2 < tris
	var inter := c.visual.find_child("Interior", true, false) as MeshInstance3D
	var interior_ok: bool = inter != null and inter.mesh != null and inter.mesh.get_surface_count() >= 1 and inter.is_visible_in_tree()
	if interior_ok:
		var iv: PackedVector3Array = inter.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var ibox: AABB = body.get_aabb().grow(0.05) if body != null else AABB()
		interior_ok = iv.size() >= 24 and body != null
		for v in iv:
			if not ibox.has_point(v):
				interior_ok = false
				break
	var ok: bool = glass_ok and smooth_ok and interior_ok
	print("SMOKE CAR206 glass=%s alpha=%.2f surf=%d flat=%d/%d interior=%s ok=%s" % [str(glass_ok), glass_mat.albedo_color.a if glass_mat != null else -1.0, glass_s, flat, tris, str(interior_ok), str(ok)])
	remove_child(c)
	c.queue_free()
	if not ok:
		return "car 206: glass=%s smooth=%s (flat %d/%d) interior=%s" % [str(glass_ok), str(smooth_ok), flat, tris, str(interior_ok)]
	return ""

## 12-31 (owner: «موقع تصادف ماشینی ک بهش میخوری اول کمی عقب میره بعد برمیگرده سرجاش ک خیلی مصنوعی ب نظر میرسه»):
## a knocked traffic car keeps the place the hit left it in. A stopped ring car shoved off its lane
## stays off it (the old rejoin branch slid it back to the lane point within 2 s even at speed 0), and
## once it drives again it recentres only as far as it drives.
func _crash_stay_test() -> String:
	var t: Car = null
	for c in traffic:
		if c.mode == Car.Mode.TRAFFIC and c.path.size() < 2 and not street_cars.has(c):
			t = c
			break
	if t == null:
		return "crash stay: no ring traffic car"
	var keep_tr := t.global_transform
	var keep_angle := t.lane_angle
	var keep_grow := t.lane_grow
	var keep_cruise := t.cruise
	var keep_speed := t.speed
	var keep_rejoin := t.rejoin
	var keep_knock := t.knock
	var keep_spin := t.knock_spin
	var keep_rec := t._recover
	var keep_pend := t._recover_pending
	var keep_hold: bool = t.has_meta("test_hold")
	var others: Array[Car] = []
	for o in traffic:
		if o != t:
			others.append(o)
			t.add_collision_exception_with(o)
	t.add_collision_exception_with(player)
	t.set_meta("test_hold", true)
	t.cruise = 0.0
	t.speed = 0.0
	t.knock = Vector3.ZERO
	t.knock_spin = 0.0
	t.rejoin = 1.0
	t._recover = Vector3.ZERO
	t._recover_pending = false
	t.global_transform = Transform3D(Basis.looking_at(Geo.ring_tangent(t.lane_angle, t.lane_grow), Vector3.UP), Geo.ring_point(t.lane_angle, t.lane_grow))
	t.reset_physics_interpolation()
	await get_tree().physics_frame
	var radial := Vector3(t.global_position.x, 0.0, t.global_position.z)
	radial = radial.normalized() if radial.length() > 0.01 else Vector3.RIGHT
	t.shove(radial * 7.0, t.global_position - radial * 1.5)
	var knocked := 0.0
	for i in 120:
		await get_tree().physics_frame
		knocked = maxf(knocked, _grow_of(t.global_position) - t.lane_grow)
		if i > 10 and t.knock == Vector3.ZERO:
			break
	var off_a := _grow_of(t.global_position) - t.lane_grow
	for i in 180:   # standing still for 3 s: the displaced spot must not slide back
		await get_tree().physics_frame
	var off_b := _grow_of(t.global_position) - t.lane_grow
	t.cruise = keep_cruise
	t.set_meta("test_hold", false)
	var merged_at := -1.0
	for i in 600:
		await get_tree().physics_frame
		if absf(_grow_of(t.global_position) - t.lane_grow) <= 0.5:
			merged_at = (i + 1) / float(Engine.physics_ticks_per_second)
			break
	var stay_ok: bool = knocked > 0.8 and off_a > 0.5 and absf(off_b - off_a) < 0.15 and off_b > 0.5
	var merge_ok: bool = merged_at >= 0.0
	var ok: bool = stay_ok and merge_ok
	print("SMOKE CRASHSTAY knocked=%.2f off_stand=%.2f off_later=%.2f merged_in=%.1f s ok=%s" % [knocked, off_a, off_b, merged_at, str(ok)])
	if keep_hold:
		t.set_meta("test_hold", true)
	else:
		t.remove_meta("test_hold")
	t.global_transform = keep_tr
	t.lane_angle = keep_angle
	t.lane_grow = keep_grow
	t.cruise = keep_cruise
	t.speed = keep_speed
	t.rejoin = keep_rejoin
	t.knock = keep_knock
	t.knock_spin = keep_spin
	t._recover = keep_rec
	t._recover_pending = keep_pend
	t.reset_physics_interpolation()
	for o in others:
		t.remove_collision_exception_with(o)
	t.remove_collision_exception_with(player)
	if not ok:
		return "crash stay: knocked %.2f, off at rest %.2f then %.2f, merge %.1f s" % [knocked, off_a, off_b, merged_at]
	return ""

func _crash_test() -> String:
	var c := cars[3]
	var tgt := cars[0]  # first in the parked row: nothing behind it
	var tb := tgt.global_transform
	var fwd := -tb.basis.z
	c.global_transform = Transform3D(tb.basis, tb.origin - fwd * 13.0 - tb.basis.x * 0.9)
	c.speed = 0.0
	# 10bg: start clean; a knock or spin left from the drive test's last kerb hit turned the 405 off its line
	c.knock = Vector3.ZERO
	c.knock_spin = 0.0
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.velocity = Vector3.ZERO
	var p0 := tgt.global_position
	var yaw0 := tgt.global_rotation.y
	var hit_speed := 0.0
	var crashes := [0.0]
	var on_crash := func(strength: float): crashes[0] = maxf(crashes[0], strength)
	c.crashed.connect(on_crash)
	# ring traffic passing behind the parked row could clip the 405 first (CI runs 88/89: an early
	# 4 m/s contact turned it past the target); the ram is about the parked car only
	# Phase 10t: street cars (10p) roam near the player and could stop the 405 before the ram
	# (CI: "no impact registered" with the 405 standing short of the target); same exception
	var others: Array[Car] = []
	others.append_array(traffic)
	others.append_array(street_cars)
	others.append_array(cars)   # 10bg: the rest of the parked row too (one stood on the 405's start)
	others.erase(tgt)
	others.erase(c)
	for t0 in others:
		c.add_collision_exception_with(t0)
	c.add_collision_exception_with(player)
	var hit_ms := 0.0
	var tgt_v := 0.0
	var own_v := 0.0
	for i in 150:
		var t0 := Time.get_ticks_usec()
		var before_hit: bool = float(crashes[0]) == 0.0
		c.drive(1.0, 0.0, 1.0 / 60.0)
		if before_hit and float(crashes[0]) > 0.0:
			hit_ms = (Time.get_ticks_usec() - t0) / 1000.0
		if crashes[0] == 0.0:
			hit_speed = c.speed
		else:
			tgt_v = maxf(tgt_v, tgt.knock.length())
		own_v = maxf(own_v, c.knock.length())
		await get_tree().physics_frame
	c.crashed.disconnect(on_crash)
	for t0 in others:
		c.remove_collision_exception_with(t0)
	c.remove_collision_exception_with(player)
	var moved := tgt.global_position.distance_to(p0)
	var turned := absf(angle_difference(tgt.global_rotation.y, yaw0))
	var ahead := (c.global_position - tgt.global_position).dot(fwd)
	print("CRASH: hit at %.1f m/s (impact %.1f), parked car shoved %.2f m, turned %.0f deg; 405 now %.1f m/s, %.1f m behind its centre"
		% [hit_speed, crashes[0], moved, rad_to_deg(turned), c.speed, -ahead])
	# Phase 10cj 4b: the frame of the hit stays short (no hit-stop, no first-time build) and the parked
	# car is pushed at a believable speed
	print("SMOKE CRASH hit_frame_ms=%.1f other_v=%.1f max=%.1f time_scale=%.2f" % [hit_ms, tgt_v, Car.KNOCK_MAX, Engine.time_scale])
	if crashes[0] < 3.0:
		return "crash test: no impact registered"
	# owner 12-30: 20 crashes back to back on the same car stay cheap: pooled emitters, capped particles,
	# the engine still runs, and the hit-stop has let go
	var made0: int = CarFx.created
	var t_burst := Time.get_ticks_usec()
	var worst_hit_ms := 0.0
	for k in 20:
		var th := Time.get_ticks_usec()
		tgt.take_hit(14.0, tgt.global_position + Vector3(0.8, 0.6, -1.8).rotated(Vector3.UP, tgt.global_rotation.y))
		worst_hit_ms = maxf(worst_hit_ms, (Time.get_ticks_usec() - th) / 1000.0)
	var burst_ms := (Time.get_ticks_usec() - t_burst) / 1000.0
	print("SMOKE CRASHFX hits=20 total_ms=%.1f worst_hit_ms=%.2f emitters_made=%d (pool %d per kind) live_particles=%d health=%.0f dead=%s lamp_broken=%d" % [burst_ms, worst_hit_ms, CarFx.created - made0, CarFx.POOL, CarFx.live_particles(), tgt.health, tgt.dead, tgt.lamp_broken])
	if tgt.dead or CarFx.created > CarFx.POOL * 3 or CarFx.live_particles() > CarFx.POOL * 66:
		return "crash fx: dead=%s emitters=%d particles=%d" % [tgt.dead, CarFx.created, CarFx.live_particles()]
	tgt.repair()
	print("SMOKE CRASHFLING own_knock=%.1f shoved=%.1f m (owner: a car flew 65 m)" % [own_v, moved])
	if own_v > Car.KNOCK_MAX + 0.01 or moved > 15.0:
		return "crash test: fling (own knock %.1f m/s, shoved %.1f m)" % [own_v, moved]
	if tgt_v > Car.KNOCK_MAX + 0.01 or Engine.time_scale != 1.0 or hit_ms > 60.0:
		return "crash test: hit frame %.1f ms, other car %.1f m/s, time scale %.2f" % [hit_ms, tgt_v, Engine.time_scale]
	if moved < 1.0:
		return "crash test: parked car was not shoved"
	if ahead > 0.0:
		return "crash test: 405 passed through the parked car"
	var t := traffic[0]
	t.shove(Vector3(-t.global_position.x, 0, -t.global_position.z).normalized() * 7.0, t.global_transform * Vector3(0.5, 0, -1.8))
	await _wait(2)
	var off_max := 0.0
	# 12-31 deep audit (smoke time): the 7 s loop ends as soon as the car is back in its lane (off <= 0.5 m,
	# the same limit checked below), which is usually by about 4 s
	var off := 99.0
	var off_ticks := 0
	for i in 420:
		await get_tree().physics_frame
		off = absf(_grow_of(t.global_position) - t.lane_grow)
		off_ticks = i + 1
		if i <= 2 * Engine.physics_ticks_per_second:   # H2: the most it got off its lane in the first 2 s
			off_max = maxf(off_max, off)
		elif i > 4 * Engine.physics_ticks_per_second and off <= 0.5:
			break
	print("CRASH: traffic car knocked %.1f m off its lane, %.2f m off after %.1f s" % [off_max, off, off_ticks / float(Engine.physics_ticks_per_second)])
	if off_max < 1.0:
		return "crash test: traffic car was not knocked"
	if off > 0.5:
		return "crash test: traffic car did not rejoin its lane"
	return ""

## v8 stage 3: a walker dodges a fast car coming at him; a stunned one is run over, falls and the
## mission fails.
func _pedestrian_test() -> String:
	var c := cars[3]
	c.repair()
	test_car = c
	var n: Npc = null
	for k in npcs:
		if k != suspect and k.state == Npc.State.WALK and absf(k.grow - (Geo.ROAD_W + Geo.WALK_W * 0.5)) < 3.0:
			n = k
			break
	var results := []
	# Phase 10f: the parked row by the square is longer now (five new cars); the test car must not
	# stop against a parked car on its way to the walker
	for pc in cars + traffic:
		if pc != c:
			c.add_collision_exception_with(pc)
	# the walker may stand just past a lamp post on the walk: the test car must reach him
	var poles := get_node_or_null("LampPoles") as PhysicsBody3D
	if poles:
		c.add_collision_exception_with(poles)
	for pass_i in 2:
		if pass_i == 1:
			n.stun(30.0)
		player.global_position = n.global_position + Vector3(0, 0, 0.1)
		await _wait(3)
		var np := n.global_position
		var t := Geo.ring_tangent(n.ang, n.grow) * n.dir
		c.global_transform = Transform3D(Basis.looking_at(t, Vector3.UP), np - t * 16.0)
		c.speed = 12.0
		var min_gap := 99.0
		# 12-31 deep audit (smoke time): the car passes the walker in about 1.3 s; once the walker is 3 m
		# behind the car (or down) the rest of the pass cannot change min_gap or the state
		var laps := 120
		for i in 120:
			c.drive(0.3, 0.0, 1.0 / 60.0)
			await get_tree().physics_frame
			var l := c.global_transform.affine_inverse() * n.global_position
			min_gap = minf(min_gap, maxf(absf(l.x) - c.half_w, absf(l.z) - c.half_l))
			if i > 20 and (l.z > 3.0 or n.state == Npc.State.DOWN):
				laps = i + 1
				break
		results.append([n.state, min_gap, laps])
		if pass_i == 1 and n.state != Npc.State.DOWN:
			var col := c.get_last_slide_collision()
			var who: Object = col.get_collider() if col else null
			print("PEDESTRIAN debug: car at %s speed %.1f, walker at %s, last hit %s %s" % [c.global_position, c.speed, n.global_position,
				who, (who as Node).get_path() if who is Node else ""])
		# B2: "phase" is the job's phase, not the test's result. Pass 1 runs a stunned walker over on purpose,
		# and a run-over must fail the job, so FAILED there is the expected outcome (it was read as a test failure).
		var want := "GOTO (dodged, job goes on)" if pass_i == 0 else "FAILED (run over: the job must fail)"
		print("PEDESTRIAN pass %d: walker %s, closest gap to the car box %.2f m, job phase %s, expected %s (%.1f s driven)" % [pass_i, Npc.State.keys()[n.state], min_gap, Phase.keys()[phase], want, laps / float(Engine.physics_ticks_per_second)])
	test_car = null
	c.speed = 0.0
	for pc in cars + traffic:
		if pc != c:
			c.remove_collision_exception_with(pc)
	if poles:
		c.remove_collision_exception_with(poles)
	if results[0][0] == Npc.State.DOWN or results[0][1] < 0.0:
		return "walker did not dodge the car"
	if results[1][0] != Npc.State.DOWN:
		return "stunned walker was not run over"
	if phase != Phase.FAILED:
		return "run-over did not fail the job"
	print("PEDESTRIAN OK: pass 0 dodged (gap %.2f m), pass 1 run over and the job failed as it must" % results[0][1])
	return ""

## Minimap route: A* finds a route from the start to the marker, and walking along it recomputes it
## at most once a second.
## 12-30 (new Obsidian-Navy & Brushed Champagne-Gold map UI): the full map opens and draws, its header
## chips filter (همه / مأموریت / تعمیرگاه), the on-screen + / − / recenter buttons work, and the round close
## button closes it. Minimap clock pill follows the HUD (hidden on the title screen).
func _fullmap_ui_test() -> String:
	var m := ui.map
	m.open_full(true)
	await _wait(2)
	var chips: Array = m._chip_rects()
	if chips.size() != 3:
		m.open_full(false)
		return "fullmap: %d chips" % chips.size()
	m.tap((chips[1] as Rect2).get_center())
	var f1: bool = m.filter == 1
	m.tap((chips[2] as Rect2).get_center())
	var f2: bool = m.filter == 2
	m.tap((chips[0] as Rect2).get_center())
	var f0: bool = m.filter == 0
	var z0: float = m._zoom
	m.tap((m._zoom_rects()[0] as Rect2).get_center())
	var z_in: bool = m._zoom > z0 + 0.001
	m.tap((m._zoom_rects()[1] as Rect2).get_center())
	var z_out: bool = absf(m._zoom - z0) < 0.001
	m._pan = Vector2(500.0, 500.0)
	m.tap(m._recenter_rect().get_center())
	var rec: bool = m._pan.distance_to(Vector2(m.player_pos.x, m.player_pos.z)) < 0.01
	await _wait(1)
	var was_open := m.full_open
	m.tap(m.close_rect().get_center())
	var closed: bool = was_open and not m.full_open
	var ok: bool = f1 and f2 and f0 and z_in and z_out and rec and closed
	print("SMOKE FULLMAP chips=%d filter=%s/%s/%s zoom_in=%s zoom_out=%s recenter=%s close=%s ok=%s" % [chips.size(), f1, f2, f0, z_in, z_out, rec, closed, ok])
	if not ok:
		return "fullmap: chips=%d filter=%s/%s/%s zoom=%s/%s recenter=%s close=%s" % [chips.size(), f1, f2, f0, z_in, z_out, rec, closed]
	return ""

func _map_test() -> String:
	_feed_map()
	var m := ui.map
	m.update_route(0.0, true)
	if m.route.size() < 3:
		return "map: no route to the marker"
	var d0 := m.distance_left()
	var n0 := m.recomputes
	var p0 := player.global_position
	for i in 120:   # two seconds, the player moving 20 m/s toward the marker
		player.global_position = p0.move_toward(marker.global_position, 20.0 * (i + 1) / 60.0)
		_feed_map()
		m.update_route(1.0 / 60.0)
		await get_tree().process_frame
	var n := m.recomputes - n0
	player.global_position = p0
	print("MAP route %d points, %.0f m to the marker; %d recomputes in 2 s of movement" % [m.route.size(), d0, n])
	if n > 3 or n < 1:
		return "map: %d route recomputes in 2 s (want 1 to 3)" % n
	return ""

## 12-30 (owner's map report: the baked tiles and the base layer did not agree and the minimap did not
## match the street in front of the car). One palette for the base image assets/map/overview.png and
## the map-layer materials; the road centre of every tile and of the route graph lies on road pixels,
## a building centre on a block pixel, only road pixels are bright (sidewalk and plaza stay dark), the
## tile rects sit on the base image's pixel grid, and the projection puts the way ahead up. No shots.
func _map_align_test() -> String:
	var m := ui.map
	var img: Image = m.tex.get_image()
	if img == null or img.is_empty():
		return "mapalign: no base image"
	img.convert(Image.FORMAT_RGB8)
	var iw := img.get_width()
	var ih := img.get_height()
	var names := ["bg", "road", "walk", "block", "grass", "field"]
	var cols := [Streamer.MAP_BG, Streamer.MAP_ROAD, Streamer.MAP_WALK, Streamer.MAP_BLOCK, Streamer.MAP_GRASS, Streamer.MAP_FIELD]
	# the imported base texture is lossy webp (compress/mode=1 in its .import from before): the palette
	# bytes may drift by a few levels, so a pixel counts as a class when it is within MAP_TOL of it
	var count := {"bg": 0, "road": 0, "walk": 0, "block": 0, "grass": 0, "field": 0}
	var other := 0
	var drift := 0.0
	for y in range(0, ih, 11):
		for x in range(0, iw, 11):
			var pi := _map_near(img.get_pixel(x, y), cols)
			if pi < 0:
				other += 1
			else:
				count[names[pi]] += 1
				drift += _map_dist
	drift = drift / float(maxi((iw / 11 + 1) * (ih / 11 + 1), 1)) / 255.0
	var l_road := Streamer.MAP_ROAD.get_luminance()
	var l_walk := Streamer.MAP_WALK.get_luminance()
	var l_block := Streamer.MAP_BLOCK.get_luminance()
	if other > 0:
		return "mapalign: %d sampled base pixels are not a palette colour" % other
	if count["road"] < 500 or count["block"] < 500 or count["walk"] < 100 or count["grass"] < 20:
		return "mapalign: base image is missing a map class %s" % str(count)
	if l_road < 0.75 or l_walk > 0.45 or l_walk - l_block < 0.05:
		return "mapalign: road/sidewalk tones not separated (road %.2f walk %.2f block %.2f)" % [l_road, l_walk, l_block]
	# 2) the image covers the map box and every tile rect sits on its pixel grid (no half-pixel seams)
	var aberr := absf(float(iw) / float(ih) - Minimap.BOX.size.x / Minimap.BOX.size.y)
	if aberr > 0.002:
		return "mapalign: base aspect %.4f off the map box" % aberr
	var ib: Array = streamer.index["box"]
	if absf(float(ib[0]) - Minimap.BOX.position.x) > 0.01 or absf(float(ib[2]) - Minimap.BOX.position.y) > 0.01 \
			or absf(float(ib[1]) - (Minimap.BOX.position.x + Minimap.BOX.size.x)) > 0.01 or absf(float(ib[3]) - (Minimap.BOX.position.y + Minimap.BOX.size.y)) > 0.01:
		return "mapalign: Minimap.BOX does not match index.json box %s" % str(ib)
	var sm := Vector2(iw, ih) / Minimap.BOX.size
	var tile_n := 0
	var off_grid := 0
	for t in streamer.index["tiles"]:
		var r: Array = t["rect"]
		var p0 := Minimap._uv(float(r[0]), float(r[1])) * Vector2(iw, ih)
		var p1 := Minimap._uv(float(r[2]), float(r[3])) * Vector2(iw, ih)
		if absf(p1.x - p0.x - 640.0 * sm.x) > 0.02 or absf(p1.y - p0.y - 640.0 * sm.y) > 0.02:
			return "mapalign: tile %s rect is not 640 m on the map" % str(t["file"])
		if absf(p0.x - roundf(p0.x)) > 0.01 or absf(p0.y - roundf(p0.y)) > 0.01 or absf(p1.x - roundf(p1.x)) > 0.01 or absf(p1.y - roundf(p1.y)) > 0.01:
			off_grid += 1
		tile_n += 1
	if tile_n < 10 or off_grid > 0:
		return "mapalign: %d of %d tile rects off the base pixel grid" % [off_grid, tile_n]
	# 3) the real streets: tile road centres on road pixels, building centres on block pixels
	var road_hit := 0
	var road_n := 0
	var block_hit := 0
	var block_n := 0
	for t in streamer.index["tiles"]:
		var f := FileAccess.open("res://assets/map/" + String(t["file"]), FileAccess.READ)
		var d: Dictionary = JSON.parse_string(f.get_as_text())
		var roads: Array = d.get("roads", [])
		for ri in range(0, roads.size(), 3):
			var flat: Array = roads[ri][2]
			for i in range(0, flat.size() - 3, 6):
				var mx := (float(flat[i]) + float(flat[i + 2])) * 0.5
				var mz := (float(flat[i + 1]) + float(flat[i + 3])) * 0.5
				if not Minimap.BOX.has_point(Vector2(mx, mz)):
					continue
				road_n += 1
				if _map_class(img, cols, names, mx, mz) == "road":
					road_hit += 1
		var bld: Array = d.get("bld", [])
		for k in range(0, bld.size() - 6, 35):
			block_n += 1
			if _map_class(img, cols, names, float(bld[k]), float(bld[k + 1])) == "block":
				block_hit += 1
	var road_pct := float(road_hit) / float(maxi(road_n, 1))
	var block_pct := float(block_hit) / float(maxi(block_n, 1))
	if road_n < 200 or road_pct < 0.95:
		return "mapalign: tile roads on road pixels %.3f (%d of %d)" % [road_pct, road_hit, road_n]
	if block_n < 100 or block_pct < 0.98:
		return "mapalign: buildings on block pixels %.3f (%d of %d)" % [block_pct, block_hit, block_n]
	# 4) the route graph (the line the car really drives on) on road pixels
	var ids := m.astar.get_point_ids()
	var g_hit := 0
	var g_walk := 0
	var g_n := 0
	var pj := Vector3.INF
	for k in range(0, ids.size(), 5):
		var p := m.astar.get_point_position(ids[k])
		if not Minimap.BOX.has_point(Vector2(p.x, p.z)):
			continue
		if pj == Vector3.INF:
			pj = p
		g_n += 1
		match _map_class(img, cols, names, p.x, p.z):
			"road": g_hit += 1
			"walk": g_walk += 1
	var g_pct := float(g_hit) / float(maxi(g_n, 1))
	if g_n < 100 or g_pct < 0.95 or float(g_hit + g_walk) / float(maxi(g_n, 1)) < 0.98:
		return "mapalign: route graph on road pixels %.3f (walk %d of %d)" % [g_pct, g_walk, g_n]
	# 5) the bake source: map-layer materials of a loaded tile use the palette, and the road twin draws its
	# sidewalk strip (surface 0) in the walk tone and its asphalt (surface 1) in the road tone
	var mats: Array = []
	for file in streamer.tiles:
		if streamer.tiles[file]["state"] == "ready":
			_map_layer_materials(streamer.tiles[file]["node"], mats)
	if mats.is_empty():
		streamer.stream_now(player.global_position)
		for file in streamer.tiles:
			if streamer.tiles[file]["state"] == "ready":
				_map_layer_materials(streamer.tiles[file]["node"], mats)
	var bad_mat := 0
	var has_walk := false
	var has_road := false
	var pal32 := {}
	for c in cols:
		pal32[c.to_rgba32()] = true
	for e in mats:
		var c: Color = e[0]
		if not pal32.has(c.to_rgba32()):
			bad_mat += 1
		if int(e[1]) == 2 and int(e[2]) == 0 and c.to_rgba32() == Streamer.MAP_WALK.to_rgba32():
			has_walk = true
		if int(e[1]) == 2 and int(e[2]) == 1 and c.to_rgba32() == Streamer.MAP_ROAD.to_rgba32():
			has_road = true
	if mats.is_empty() or bad_mat > 0 or not has_walk or not has_road:
		return "mapalign: map layer materials mats=%d off_palette=%d sidewalk_first=%s asphalt_second=%s" % [mats.size(), bad_mat, has_walk, has_road]
	# 6) projection: the way the car faces is up on the minimap, 20 m right is right, the inverse (base
	# polygon UVs) returns the same world point, and the full map's _w2s/_s2w round trip
	var ppm := Minimap.MINI / Minimap.MINI_M
	var perr := 0.0
	for deg in [0.0, 37.0, 90.0, 143.0, 180.0, 271.0]:
		var th := deg_to_rad(deg)
		var fwd := Vector3(-sin(th), 0.0, -cos(th))
		var rgt := Vector3(cos(th), 0.0, -sin(th))
		perr = maxf(perr, Minimap.mini_pt(pj + fwd * 20.0, pj, ppm, th).distance_to(Vector2(0.0, -20.0 * ppm)))
		perr = maxf(perr, Minimap.mini_pt(pj + rgt * 20.0, pj, ppm, th).distance_to(Vector2(20.0 * ppm, 0.0)))
		var q := pj + rgt * 13.0 - fwd * 7.0
		perr = maxf(perr, Minimap.mini_world(Minimap.mini_pt(q, pj, ppm, th), pj, ppm, th).distance_to(q))
	if perr > 0.01:
		return "mapalign: minimap projection error %.3f m" % perr
	var tuv_err := Minimap.tile_uv(Rect2(0.0, 0.0, 640.0, 640.0), 640.0, 0.0).distance_to(Vector2(1.0, 0.0))
	var pan0 := m._pan
	var zoom0 := m._zoom
	m._pan = Vector2(pj.x, pj.z)
	var wpt := pj + Vector3(30.0, 0.0, -20.0)
	var fs := m._w2s(wpt)
	var fs_err := fs.distance_to(m._vs() * 0.5 + Vector2(30.0, -20.0) * m._zoom)
	var fb_err := m._s2w(fs).distance_to(wpt)
	m._pan = pan0
	m._zoom = zoom0
	if tuv_err > 0.0001 or fs_err > 0.01 or fb_err > 0.01:
		return "mapalign: full map uv %.4f w2s %.3f s2w %.3f" % [tuv_err, fs_err, fb_err]
	# 7) the tile bake camera (no render in headless): straight down, east right and north up, so the tile
	# pixels a world point (x,z) lands on are tile_uv; and physics interpolation OFF - with the project's
	# physics_interpolation on, the hopping bake camera was drawn between physics ticks and tiles baked
	# shifted (owner's 12-30 full map: Azadi square copied into a neighbour tile, seams at every edge)
	var bcam := Streamer.new_bake_cam()
	var br := [640.0, -1280.0, 1280.0, -640.0]
	var bx := Streamer.bake_xf(br)
	var binv := bx.affine_inverse()
	var cam_err := 0.0
	for wp: Vector2 in [Vector2(700.0, -1200.0), Vector2(1270.0, -650.0), Vector2(660.0, -690.0), Vector2(960.0, -960.0)]:
		var loc := binv * Vector3(wp.x, 0.0, wp.y)
		var uv := Vector2(loc.x / 640.0 + 0.5, 0.5 - loc.y / 640.0)
		cam_err = maxf(cam_err, uv.distance_to(Minimap.tile_uv(Rect2(640.0, -1280.0, 640.0, 640.0), wp.x, wp.y)))
	# a point 100 m north of the tile centre must land above it on the texture (v smaller) and a point
	# 100 m east to the right (u larger): the same axes as the base image
	var north := binv * Vector3(960.0, 0.0, -1060.0)
	var east := binv * Vector3(1060.0, 0.0, -960.0)
	var dirs_ok := north.y > 0.0 and east.x > 0.0 and absf(north.x) < 0.001 and absf(east.y) < 0.001
	var interp_mode := bcam.physics_interpolation_mode
	var cam_ok := cam_err < 0.0001 and dirs_ok and bx.origin.x == 960.0 and bx.origin.z == -960.0 \
		and absf(bx.origin.y - 500.0) < 0.001 and bx.basis.determinant() > 0.999 \
		and bcam.projection == Camera3D.PROJECTION_ORTHOGONAL and is_equal_approx(bcam.size, 640.0) \
		and bcam.cull_mask == Streamer.MAP_LAYER and interp_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF
	bcam.free()
	if not cam_ok:
		return "mapalign: bake camera err=%.4f dirs=%s interp=%d" % [cam_err, dirs_ok, interp_mode]
	print("SMOKE MAPALIGN base=%dx%d px_per_m=%.2f palette=%s drift=%.3f tile_road=%.3f block=%.3f graph=%.3f (walk %d/%d) tiles=%d off_grid=%d mats=%d road_lum=%.2f walk_lum=%.2f proj_err=%.3f bake_cam=%.4f" % [
		iw, ih, sm.x, str(count), drift, road_pct, block_pct, g_pct, g_walk, g_n, tile_n, off_grid, mats.size(), l_road, l_walk, maxf(perr, maxf(fs_err, fb_err)), cam_err])
	return ""

## How far a pixel may be from a palette colour and still count as that class (8-bit levels).
const MAP_TOL := 32
var _map_dist := 0.0

## Index of the palette colour nearest to `c` (max channel difference), or -1 when further than MAP_TOL.
## Sets _map_dist to that difference in 8-bit levels.
func _map_near(c: Color, cols: Array) -> int:
	var best := -1
	var bd := 999
	for i in cols.size():
		var p: Color = cols[i]
		var d: int = maxi(absi(int(c.r8) - int(p.r8)), maxi(absi(int(c.g8) - int(p.g8)), absi(int(c.b8) - int(p.b8))))
		if d < bd:
			bd = d
			best = i
	_map_dist = float(bd)
	return best if bd <= MAP_TOL else -1

## The palette class of the base image pixel under world point (x, z), or "" off the palette.
func _map_class(img: Image, cols: Array, names: Array, x: float, z: float) -> String:
	var uv := Minimap._uv(x, z)
	var px := clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1)
	var py := clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1)
	var pi := _map_near(img.get_pixel(px, py), cols)
	return names[pi] if pi >= 0 else ""

## Materials of the map-layer twins under `n`: [albedo colour, mesh surface count, surface index].
func _map_layer_materials(n: Node, out: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).layers & Streamer.MAP_LAYER != 0:
		var mi := n as MeshInstance3D
		var sc := mi.mesh.get_surface_count() if mi.mesh != null else 0
		for s in mini(mi.get_surface_override_material_count(), sc):
			var mat := mi.get_surface_override_material(s)
			if mat is StandardMaterial3D:
				out.append([(mat as StandardMaterial3D).albedo_color, sc, s])
	elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).layers & Streamer.MAP_LAYER != 0:
		var mm := n as MultiMeshInstance3D
		if mm.material_override is StandardMaterial3D:
			out.append([(mm.material_override as StandardMaterial3D).albedo_color, 0, -1])
	for c in n.get_children():
		_map_layer_materials(c, out)

## v9.3: a car parked tight against the driver's side: Arash must use the passenger door, slide across,
## and nothing of him may pass through either car.
func _passenger_door_test() -> String:
	var c := cars[0]
	var o := cars[2]
	var keep := o.global_transform
	o.global_transform = Transform3D(c.global_transform.basis, c.global_transform * Vector3(-(c.half_w + o.half_w + 0.35), 0.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var side := player.door_side(c)
	player.global_position = c.global_transform * Vector3(c.half_w + 1.6, 0.0, 1.0)
	player.enter(c)
	var through := 0
	var n := 0
	while player.busy > 0.0 and n < 900:
		await get_tree().physics_frame
		through += player.through_body(c) + player.through_body(o)
		n += 1
	print("PASSENGER DOOR: side %s, %d frames, joints through a shell %d, in the car %s" % [side, n, through, player.car == c])
	player.leave(true)
	o.global_transform = keep
	if side != "R" or through > 0 or player.car != null:
		return "passenger door: side %s, %d joints through" % [side, through]
	return ""

## v9.3 engine sound: full throttle from rest to top speed, then off the throttle. The rev counter must
## climb through the gears without jumps, and each layer's pitch must stay in its band.
func _engine_test() -> String:
	var c := cars[0]
	var keep := c.global_transform
	c.mode = Car.Mode.PLAYER
	c.speed = 0.0
	c._start_t = 0.0
	var dt := 1.0 / 60.0
	var last := -1.0
	var max_jump := 0.0
	var gears := {}
	var pmin := [9.0, 9.0, 9.0]
	var pmax := [0.0, 0.0, 0.0]
	for i in 900:
		var thr := 1.0 if i < 720 else 0.0
		c.drive(thr, 0.0, dt)
		c.global_position = keep.origin   # stays put: only the speed matters here
		c._engine_sound(dt)
		if last >= 0.0:
			max_jump = maxf(max_jump, absf(c.rpm - last))
		last = c.rpm
		gears[c.gear] = true
		for k in 3:
			pmin[k] = minf(pmin[k], c._eng[k].pitch_scale)
			pmax[k] = maxf(pmax[k], c._eng[k].pitch_scale)
	var bp := c.base_pitch()
	print("ENGINE %s: base pitch %.2f, top %.1f m/s, gears %s, rpm now %.0f, biggest step %.0f rpm/frame, pitch idle %.2f-%.2f mid %.2f-%.2f high %.2f-%.2f" % [
		c.model, bp, c.speed, str(gears.keys()), c.rpm, max_jump, pmin[0], pmax[0], pmin[1], pmax[1], pmin[2], pmax[2]])
	c._engine_stop()
	c.mode = Car.Mode.PARKED
	c.speed = 0.0
	c.global_transform = keep
	if max_jump > 160.0 or gears.size() < 4:
		return "engine rpm jumps (%.0f) or too few gears" % max_jump
	if pmin[0] < 0.899 * bp or pmax[0] > 1.151 * bp or pmin[1] < 0.949 * bp or pmax[1] > 1.201 * bp or absf(pmax[2] - bp) > 0.001:
		return "engine pitch out of its band"
	return ""

## v9.3 gate 3: tiles load and free with the focus, the route graph reaches every mission, the edge wall
## stops a car, and each of the four jobs can be won (the chase suspect really drives its route).
## v9.5 gate B: the three landmark models load (no build step over the budget is checked by BENCH),
## the city is cleared round them, the motorbike is got on with the animation, rolls its wheels, turns
## its handlebar and leans in a turn, the rider sits on the seat, and gets off again.
func _gate_b_test() -> String:
	for i in 900:
		if streamer.extra_steps.is_empty():
			break
		await get_tree().process_frame
	if find_child("Place_univ_tehran", true, false) == null:   # Phase 10h: the gate is code-built now
		return "university gate missing"
	for id in ["mehrabad_terminal", "azadi_stadium"]:
		var m := find_child("Model_" + id, true, false) as ModelsV2
		if m == null or not m.loaded:
			return "model %s not loaded" % id
		if m.get_node_or_null("LOD0") == null or m.get_node_or_null("LOD1") == null:
			return "model %s has no LOD0/LOD1" % id
		if not is_equal_approx(m.scale.x, 1.0):
			return "model %s scale %.2f" % [id, m.scale.x]
	if Streamer.clear_zones.size() != 7 + StoryProps.zones:   # the owner's three models, Enghelab Square (10h), the Science and Research campus (10ar), the Saeidi metro viaduct (10av), the Punak mall (10ba) + the story props
		return "clear zones %d" % Streamer.clear_zones.size()
	if bicycles.size() < 8:
		return "bicycles %d" % bicycles.size()
	var bk := bike
	player.global_position = bk.global_transform * Vector3(-2.5, 0.1, 0.0)
	await _wait(2)
	player.enter(bk)
	for i in 600:
		if player.car == bk:
			break
		await get_tree().physics_frame
	if player.car != bk:
		return "did not get on the motorbike"
	if not player.body.visible:
		return "rider hidden on the motorbike"
	var wf := bk.visual.find_child("wheel_front", true, false) as Node3D
	var hb := bk.visual.find_child("handlebar", true, false) as Node3D
	var w0 := wf.transform
	var h0 := hb.transform
	var maxlean := 0.0
	# Phase 10u: busier streets by the square (density by place) can put a car in the bike's circle
	# (local smoke: a parked 206sd stopped it at 0.4 m/s); the lean check is about the bike alone
	var near: Array[Car] = []
	near.append_array(traffic)
	near.append_array(cars)
	near.erase(bk)
	for t0 in near:
		bk.add_collision_exception_with(t0)
	# 10bg: the rider's own drive call (steer 0) would pull the rate-limited steering back to centre
	# every frame, so the bike ran straight into the kerb; only the test steers here
	player.set_physics_process(false)
	for i in 180:
		bk.drive(0.8 if bk.speed < 9.0 else 0.0, 0.6, 1.0 / 60.0)
		await get_tree().physics_frame
		maxlean = maxf(maxlean, absf(bk.lean))
	player.set_physics_process(true)
	for t0 in near:
		bk.remove_collision_exception_with(t0)
	if wf.transform.is_equal_approx(w0):
		return "motorbike wheel did not roll"
	if hb.transform.is_equal_approx(h0):
		return "handlebar did not turn"
	if maxlean < deg_to_rad(5.0) or maxlean > deg_to_rad(21.0):
		return "motorbike lean %.1f deg" % rad_to_deg(maxlean)
	var hips := player.body.bone_world("Hips")
	var seat := bk.global_transform * Vector3(0, float(CarModels.spec(bk.model)["seat_y"]), 0)
	print("BIKE lean max %.1f deg, hips %.2f m over the ground (seat %.2f), speed %.1f" % [rad_to_deg(maxlean), hips.y - bk.global_position.y, seat.y - bk.global_position.y, bk.speed])
	if hips.y < seat.y:
		return "rider sinks into the motorbike (hips %.2f, seat %.2f)" % [hips.y, seat.y]
	# 12-31 deep audit (smoke time): the bike brakes from 5.9 m/s to a stop in 0.3 s (BRAKE 22); 1 s is enough
	for i in 60:
		bk.drive(-1.0, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
	player.leave()
	for i in 600:
		if player.busy <= 0.0:
			break
		await get_tree().physics_frame
	if player.car != null or not player.body.visible:
		return "did not get off the motorbike"
	return ""

## 12-31 deep audit (smoke time): if a red or amber stop line lies just ahead of a hand-driven car (the
## lead van of a follow job), turn the traffic light clock to just after that line's green, so the
## test is not held for the whole red (up to 15.5 s) by a phase that depends on how long the smoke ran
## before it. The lights themselves are checked in _lights_test. True when a line was found ahead.
func _green_light_ahead(c: Car) -> bool:
	var astar: AStar3D = ui.map.astar
	var ji := TrafficLights.junction_near(c.global_position, 60.0)
	if ji < 0 or astar == null:
		return false
	var ff := -c.global_transform.basis.z
	var f2 := Vector2(ff.x, ff.z).normalized()
	var q := Vector2(c.global_position.x, c.global_position.z)
	for l: Array in TrafficLights._stop_lines(ji, astar):
		var dir: Vector2 = l[1]
		if f2.dot(dir) < 0.7:
			continue
		var sp: Vector2 = l[0]
		var d := (sp - q).dot(dir)
		if d < 0.5 or d > 45.0 or absf((q - sp).cross(dir)) >= 7.0:
			continue
		if TrafficLights.state(ji, int(l[2])) != 0:
			TrafficLights.clock = fposmod(0.8 - TrafficLights.offsets[ji] + int(l[2]) * TrafficLights.HALF, TrafficLights.CYCLE)
		return true
	return false

func _gate3_test() -> String:
	var near0 := streamer.ready_count()
	var blocks := 0
	for t in streamer.tiles:
		blocks += streamer.block_count(t)
	if near0 < 4 or blocks < 300:
		return "streaming: %d tiles, %d blocks around the start" % [near0, blocks]
	var far := missions.points["student_pickup"] as Vector3
	streamer.stream_now(far)
	var left_near := 0
	for t in streamer.tiles:
		if Streamer._rect_dist(_tile_rect(t), far) > Streamer.FREE_M:
			left_near += 1
	print("STREAM %d tiles round the start (%d blocks); at Punak %d tiles; slowest build step %.1f ms (stage %d); tiles built %d" % [
		near0, blocks, streamer.ready_count(), streamer.slowest_step_ms, streamer.slowest_stage, streamer.built_total])
	if left_near > 0:
		return "streaming: %d tiles beyond the free distance stayed loaded" % left_near
	var an := streamer.area_at(START_POS)
	var rn := streamer.road_at(Vector3(missions.points["chase_start"].x, 0, missions.points["chase_start"].z))
	street_walkers.focus = far
	for i in 60:
		street_walkers._process(0.3)
	print("FURNITURE trees, lamps, benches and bus stops on streamed streets: %d; parked cars %d (skipped overlaps %d); street walkers placed %d" % [streamer.furniture_total, streamer.parked_total, streamer.parked_skipped, street_walkers.placed_total])
	if streamer.parked_total == 0 or street_walkers.placed_total == 0:
		return "street props: no parked cars or no street walkers"
	# Phase 10v: a sidewalk walker steps aside from the player's car coming at it
	var dw: Dictionary = {}
	for w0 in street_walkers.walkers:
		var ln: PackedVector3Array = w0["line"]
		var j0: int = int(w0["i"]) + int(w0["dir"])
		if ln.size() >= 2 and (w0["body"] as Person).visible and j0 >= 0 and j0 < ln.size() and ln[w0["i"]].distance_to(ln[j0]) > 4.0:
			dw = w0
			break
	if not dw.is_empty():
		dw["s"] = 0.0   # from the start of a segment over 4 m, so the walker stays on it for the test
		var dcar: Car = cars[3]
		var keep := dcar.global_transform
		var wp: Vector3 = (dw["line"] as PackedVector3Array)[dw["i"]]
		dcar.global_transform = Transform3D(Basis.looking_at(Vector3(1, 0, 0), Vector3.UP), wp - Vector3(8, 0, 0))
		var keep_speed := dcar.speed
		dcar.speed = 10.0
		StreetWalkers.player_car = dcar
		for i in 30:
			street_walkers._walk(dw, 1.0 / 30.0, false)
		var off_len := (dw["off"] as Vector3).length()
		print("WALKER DODGE: stepped %.2f m aside, dodges %d" % [off_len, street_walkers.dodges])
		dcar.speed = keep_speed
		dcar.global_transform = keep
		StreetWalkers.player_car = null
		if off_len < 0.5:
			return "street walker did not step out of the car's way"
	var err10aj := _test_walker_life()
	if err10aj != "":
		return err10aj
	for i in 4:
		_street_t = 0.0
		_update_street_traffic(0.1)
	var placed := 0
	for c in street_cars:
		if c.path.size() >= 2:
			placed += 1
	var c0: Car = street_cars[0]
	var p0 := c0.global_position
	for i in 60:
		c0._traffic(1.0 / 30.0)
	print("STREET traffic: %d of %d cars on routes; first moved %.1f m in 2 s" % [placed, street_cars.size(), p0.distance_to(c0.global_position)])
	# Phase 10cj task 13: no sudden hops along a route (corners, route changes). 40 s of driving,
	# once the old way and once with the corner blend: the worst step beyond speed x dt and the worst
	# heading change in one 1/30 s step.
	var jr := []
	for blend in [false, true]:
		Car.corner_blend = blend
		seed(77)
		c0.global_position = p0
		c0._prev_d = Vector3.ZERO
		next_route(c0)
		c0.path_s = 0.0
		c0._side = -1.0
		var keep_cruise := c0.cruise
		c0.cruise = 11.0
		c0.speed = 11.0
		c0._follow_path(0.0, false)
		# task 11: start on the new route's heading (a car held at a red light may face another way at
		# p0; the first steps then measured that turn-in, not a hop along the route)
		var d0 := c0._seg_dir(c0.path_i)
		if d0 != Vector3.ZERO:
			c0.global_transform = Transform3D(Basis.looking_at(d0, Vector3.UP), c0.global_position)
		var worst := 0.0
		var worst_yaw := 0.0
		var worst_at := -1
		var corners := 0
		var last_i := c0.path_i
		var re_placed := false   # the test placed the car on a new route itself: its next step is a placement, not a hop
		var shown := 0
		for i in 1200:
			var q0 := c0.global_position
			var f0 := -c0.global_transform.basis.z
			c0.speed = 11.0
			var route_was := c0.path
			c0._follow_path(1.0 / 30.0, false)
			if c0.path.size() < 2 or route_was.size() < 2:
				# Review fix 1: no route from here (the game's street update re-places such a car); not a hop
				if c0.path.size() < 2:
					next_route(c0)
					c0._side = -1.0
					re_placed = true
				continue
			var step := Vector2(c0.global_position.x - q0.x, c0.global_position.z - q0.z).length()
			if re_placed:
				re_placed = false
				continue
			if step - 11.0 / 30.0 > 0.35 and shown < 3:
				shown += 1
				print("TRAFFICJUMP hop %.2f at step %d path_i=%d/%d new_route=%s carry=%.2f side=%.2f want=%.2f" % [step, i, c0.path_i, c0.path.size(), route_was != c0.path, c0._carry.length(), c0._side, c0._side_want])
			worst = maxf(worst, step - 11.0 / 30.0)
			var f1 := -c0.global_transform.basis.z
			var yw := absf(Vector2(f0.x, f0.z).angle_to(Vector2(f1.x, f1.z)))
			if yw > worst_yaw:
				worst_yaw = yw
				worst_at = i
			if c0.path_i != last_i:
				corners += 1
				last_i = c0.path_i
		c0.cruise = keep_cruise
		jr.append([worst, worst_yaw, corners, worst_at])
	Car.corner_blend = true
	print("SMOKE TRAFFICJUMP old_hop=%.2f old_yaw=%.2f new_hop=%.2f new_yaw=%.2f nodes=%d worst_yaw_step=%d" % [jr[0][0], jr[0][1], jr[1][0], jr[1][1], jr[1][2], jr[1][3]])
	if jr[1][0] > 0.35 or jr[1][1] > 0.30:
		return "traffic jump: hop %.2f m, yaw step %.2f rad" % [jr[1][0], jr[1][1]]
	# Phase 10z: on a divided avenue's wrong carriageway the car keeps to the right of the other one
	var lk: Array = ui.map._lanes.keys()
	if lk.size() < 500:
		return "lanes: only %d right-hand shifts loaded" % lk.size()
	var la := int(lk[0]) / 65536
	var lb := int(lk[0]) % 65536
	var pa: Vector3 = ui.map.astar.get_point_position(la)
	var pb: Vector3 = ui.map.astar.get_point_position(lb)
	var keep_path := c0.path
	var keep_side := c0.path_side
	var keep_l2 := c0.path_lane2
	c0.path_lane2 = PackedFloat32Array()
	c0.path = PackedVector3Array([pa, pb])
	c0.path_side = PackedFloat32Array([ui.map.lane_shift(la, lb)])
	c0.path_i = 0
	c0.path_s = 0.5
	c0._side = -1.0
	c0._prev_d = Vector3.ZERO
	c0._follow_path(0.0, false)
	var ld := (pb - pa).normalized()
	var lat := (c0.global_position - pa).dot(Vector3(-ld.z, 0, ld.x))
	print("LANES: %d shifts; car %.1f m right of its line (shift %.1f)" % [lk.size(), lat, ui.map.lane_shift(la, lb)])
	c0.path = keep_path
	c0.path_side = keep_side
	c0.path_lane2 = keep_l2
	# traffic pass: second lanes loaded; the curve round a right-angle corner meets both lanes, the inside
	# (right) turn is tighter than the outside (left) one, and a car slows before a corner
	var l2n: int = ui.map._lanes2.size()
	var ce: Array = Car._corner(Vector3.ZERO, Vector3(0, 0, -1), Vector3(1, 0, 0), 6.0, 6.0, 2.6, 0.0)
	var cx: Array = Car._corner(Vector3.ZERO, Vector3(0, 0, -1), Vector3(1, 0, 0), 6.0, 6.0, 2.6, 1.0)
	var cm: Array = Car._corner(Vector3.ZERO, Vector3(0, 0, -1), Vector3(1, 0, 0), 6.0, 6.0, 2.6, 0.5)
	var cl: Array = Car._corner(Vector3.ZERO, Vector3(0, 0, -1), Vector3(-1, 0, 0), 6.0, 6.0, 2.6, 0.5)
	var ends_ok: bool = (ce[0] as Vector3).distance_to(Vector3(2.6, 0, 6.0)) < 0.01 and (cx[0] as Vector3).distance_to(Vector3(6.0, 0, 2.6)) < 0.01
	var clx: Array = Car._corner(Vector3.ZERO, Vector3(0, 0, -1), Vector3(-1, 0, 0), 6.0, 6.0, 2.6, 1.0)
	var arc_ok: bool = (cx[0] as Vector3).distance_to(ce[0]) < (clx[0] as Vector3).distance_to(ce[0]) and (cl[0] as Vector3).z < (cm[0] as Vector3).z and absf((cm[1] as Vector3).dot(Vector3(1, 0, -1).normalized()) - 1.0) < 0.05
	var tc := Car.new()
	tc.cruise = 11.0
	tc.path = PackedVector3Array([Vector3(0, 0, 60), Vector3(0, 0, 0), Vector3(40, 0, 0)])
	tc.path_i = 0
	tc.path_s = 52.0
	var slow_near := tc._turn_cap()
	tc.path_s = 0.0
	var slow_far := tc._turn_cap()
	tc.free()
	var slow_ok := slow_near < 9.0 and slow_far > slow_near
	# Review fix 1: lane before a turn. North (-z) 40 m then right (+x) / left (-x); lane 1 left (l2 < 0) and right (l2 > 0)
	var rt := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -40), Vector3(30, 0, -40)])
	var lt := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -40), Vector3(-30, 0, -40)])
	var neg := PackedFloat32Array([-3.2, -3.2])
	var pos := PackedFloat32Array([3.2, 3.2])
	var lp_ok := lane_plan(rt, neg, 1)[0] == 0 and lane_plan(lt, neg, 0)[0] == 1 \
		and lane_plan(rt, pos, 0)[0] == 1 and lane_plan(lt, pos, 1)[0] == 0
	print("SMOKE TRAFFICLANEPLAN right_turn_right_lane_left_turn_left_lane=%s" % lp_ok)
	if not lp_ok:
		return "traffic: lane before a turn is not on the turn's side"
	# Owner 2026-12-29: no driver's head (or cap) through the roof
	var hf_after := -9.0
	var hf_models := {}
	for look: Dictionary in DRIVER_LOOKS:
		var hb := Person.new()
		add_child(hb)
		hb.build(look)
		var hd := {"body": hb, "hip": _hip_of(hb), "car": null, "busy": false}
		var seen := {}
		for hc: Car in cars:
			if seen.has(hc.model) or seen.size() >= 8:
				continue
			seen[hc.model] = true
			hf_models[hc.model] = true
			_seat_driver(hd, hc)   # seats and fits the head under the roof
			hf_after = maxf(hf_after, _driver_head_fit(hd, hc))   # what is still over after the fit
		if hb.get_parent():
			hb.get_parent().remove_child(hb)
		hb.queue_free()
	print("SMOKE DRIVERHEAD models=%d head_over_roof_after_fit=%.2f m" % [hf_models.size(), hf_after])
	if hf_after > 0.01:
		return "drivers: head through the roof (%.2f m)" % hf_after
	# Owner 2026-12-29: one-way streets are one-way for the route graph (street cars and the GPS)
	var ow_n: int = ui.map.oneway.size()
	var ow_wrong := 0
	var ow_steps := 0
	var ow_rng := RandomNumberGenerator.new()
	ow_rng.seed = 7
	var ow_ids := ui.map.astar.get_point_ids()
	for k in 60:
		var ia: int = ow_ids[ow_rng.randi() % ow_ids.size()]
		var ib: int = ow_ids[ow_rng.randi() % ow_ids.size()]
		var ip := ui.map.astar.get_id_path(ia, ib)
		for q in range(1, ip.size()):
			ow_steps += 1
			if ui.map.oneway.has(int(ip[q]) * 65536 + int(ip[q - 1])):
				ow_wrong += 1
	print("SMOKE TRAFFICONEWAY edges=%d route_steps=%d against_oneway=%d" % [ow_n, ow_steps, ow_wrong])
	if ow_n < 1000 or ow_wrong > 0 or ow_steps < 200:
		return "traffic: one-way streets"
	print("SMOKE TRAFFICLANES lane2=%d curve_ends=%s curve_shape=%s turn_cap near=%.1f far=%.1f" % [l2n, ends_ok, arc_ok, slow_near, slow_far])
	if l2n < 500 or not (ends_ok and arc_ok and slow_ok):
		return "traffic lanes / corner curves"
	var ta := _traffic_audit()
	if ta != "":
		return ta
	await _road_block_audit()   # owner 2026-12-29 (trees and walls in the middle of the street): report only
	if absf(lat - Car.LANE_OFF - ui.map.lane_shift(la, lb)) > 0.3:
		return "lanes: car not on the right-hand carriageway"
	if placed < 4:
		return "street traffic: only %d cars on routes" % placed
	print("AREA at the start: %s; street at the chase start: %s" % [an, rn])
	if an != "میدان آزادی":
		return "area name at the start is '%s'" % an
	# route graph: from the square to every mission point
	var m := ui.map
	for k in missions.points:
		var p: Vector3 = missions.points[k]
		var path := m.astar.get_point_path(m.astar.get_closest_point(START_POS), m.astar.get_closest_point(p))
		if path.size() < 2 or path[path.size() - 1].distance_to(p) > 30.0:
			return "graph: no route to " + k
	# the four jobs
	var c := cars[1]
	missions.force_enabled["chase"] = true   # phase 2: the old chase is off in the story, still tested
	var money0 := Progress.money
	_start_free()
	player.global_position = c.global_position + Vector3(2, 0, 0)
	player.enter(c, true)
	for i in Missions.DEFS.size():
		var d: Dictionary = Missions.DEFS[i]
		var sp: Vector3 = missions.points[d["start"]]
		streamer.stream_now(sp)
		c.global_transform = Transform3D(Basis.IDENTITY, sp + Vector3(0, 0, 1.5))
		c.speed = 0.0
		await _wait(2)   # phase 2: the player is at the new start before the markers open (two share spots)
		missions.open()
		await _wait(3)
		if missions.current != i:   # A3 (run 316): a14 once missed by timing on CI; one more open after 3 s, logged
			print("SMOKE MISSION RETRY %s cur=%d vis=%s avail=%s state=%d dist=%.1f" % [d["id"], missions.current, missions.starts[i].visible, missions.available(d), missions.state, c.global_position.distance_to(sp)])
			await _wait(3)
			missions.open()
			await _wait(3)
		if missions.current != i:
			return "mission %s did not start at its marker" % d["id"]
		if d["id"] == "chase":
			var s0: Vector3 = missions.suspect_car.global_position
			# 12-31 deep audit (smoke time: CI's 300 s): 8 s -> 5 s; the suspect covers 60-100 m in 5 s and
			# the route is 1.3 km, so the check (25 m driven) still holds
			for k in 150:
				await get_tree().physics_frame
			var moved := missions.suspect_car.global_position.distance_to(s0)
			print("MISSION chase: suspect drove %.0f m in 5 s, route %d points" % [moved, missions._route.size()])
			if moved < 10.0:   # v9.5: what held the suspect (one local run in six stopped at 4 m)
				var sc: Node3D = missions.suspect_car
				print("CHASE-HELD suspect at ", sc.global_position, " player car at ", c.global_position, " speed ", sc.get("speed"))
				for o in cars + traffic:
					if o != sc and o.global_position.distance_to(sc.global_position) < 10.0:
						print("CHASE-HELD near car ", o.name, " ", o.global_position.distance_to(sc.global_position))

			if moved < 25.0:
				return "chase suspect did not drive (%.0f m)" % moved
			for k in 260:
				var sc := missions.suspect_car
				if sc == null:
					break
				c.global_transform = Transform3D(sc.global_transform.basis, sc.global_position + sc.global_transform.basis.z * 8.0)
				c.speed = 0.0
				await get_tree().physics_frame
		elif d["kind"] == "photo":
			var gp: Vector3 = missions.points[d["goal"]]
			streamer.stream_now(gp)
			player.leave(true)
			player.global_position = gp + Vector3(3, 0, 0)
			await _wait(3)
			missions.take_photo()
			await _wait(2)
			c.global_transform = Transform3D(Basis.IDENTITY, gp + Vector3(0, 0, 4))
			player.global_position = c.global_position + Vector3(2, 0, 0)
			player.enter(c, true)
			await _wait(2)
		elif d["kind"] == "follow":
			# Phase 10aq: the lead pickup drives, waits while Arash is far behind, and the job ends behind it
			var lc: Car = missions.lead_car
			if lc == null:
				return "follow %s: no lead car" % d["id"]
			var l0 := lc.global_position
			# one-way streets (2026-12-29): a route may now start at a red light; give it up to 30 s to get going
			# 12-31 deep audit (smoke time: CI's 300 s): the lead reaches 15 m in about 2.5 s and brakes to a
			# stop in about 0.5 s (BRAKE 22 m/s2), so the old 8 s + 5 s waits were far longer than needed
			# The light clock is the absolute game time, so after any change earlier in the smoke the lead
			# can start at a red: switch the line ahead of it to just-green so the test measures the lead's
			# driving, not the light (the lights themselves are checked in _lights_test).
			var green_line := _green_light_ahead(lc)
			var l_ticks := 0
			for k in 900:
				c.global_transform = Transform3D(lc.global_transform.basis, lc.global_position + lc.global_transform.basis.z * 9.0)
				c.speed = 0.0
				await get_tree().physics_frame
				l_ticks = k + 1
				if k >= 150 and lc.global_position.distance_to(l0) >= 15.0:
					break
			var lmoved := lc.global_position.distance_to(l0)
			c.global_transform = Transform3D(Basis.IDENTITY, lc.global_position + Vector3(0, 0, 90.0))
			c.speed = 0.0
			for k in 90:
				await get_tree().physics_frame
			var lspeed := absf(lc.speed)
			if l_ticks > 300:
				print("MISSION follow %s slow start: green_line=%s lead speed %.1f at %s held_light=%s" % [d["id"], green_line, lc.speed, lc.global_position, lc.held_light])
			print("MISSION follow %s: lead drove %.0f m in %.0f s, speed %.1f m/s while Arash was 90 m behind, route %d points" % [d["id"], lmoved, l_ticks / float(Engine.physics_ticks_per_second), lspeed, missions._route.size()])
			if lmoved < 15.0 or lspeed > 1.5:
				return "follow %s: lead moved %.0f m, did not wait (%.1f m/s)" % [d["id"], lmoved, lspeed]
			var endp: Vector3 = missions._route[missions._route.size() - 1]
			streamer.stream_now(endp)
			missions._route_i = missions._route.size() - 1
			lc.global_transform = Transform3D(Basis.IDENTITY, endp + Vector3(0, 0.3, 0))
			lc.speed = 0.0
			c.global_transform = Transform3D(Basis.IDENTITY, endp + Vector3(0, 0, 14.0))
			c.speed = 0.0
			await _wait(4)
		elif d["kind"] == "smooth":
			# Phase 10aq: a sudden jolt costs comfort, the load still arrives
			await _wait(2)
			c.speed = 0.0
			await _wait(2)
			var cf0 := missions.comfort
			c.speed = 9.0
			await get_tree().process_frame
			await get_tree().process_frame
			c.speed = 0.0
			await _wait(2)
			var cf1 := missions.comfort
			var gp2: Vector3 = missions.points[d["goal"]]
			streamer.stream_now(gp2)
			c.global_transform = Transform3D(Basis.IDENTITY, gp2 + Vector3(0, 0, 1.5))
			c.speed = 0.0
			await _wait(4)
			print("MISSION smooth %s: comfort %.0f -> %.0f after a jolt" % [d["id"], cf0, cf1])
			if cf1 >= cf0 or cf1 <= 0.0:
				return "smooth %s: comfort %.0f -> %.0f" % [d["id"], cf0, cf1]
		elif d["kind"] == "multi":
			# Phase 10ak: each drop in turn
			for k in d["stops"].size():
				var sp2: Vector3 = missions.points[String(d["stops"][k])]
				streamer.stream_now(sp2)
				c.global_transform = Transform3D(Basis.IDENTITY, sp2 + Vector3(0, 0, 1.5))
				c.speed = 0.0
				await _wait(3)
			print("MISSION multi: %d drops" % missions.stop_i)
		elif d["kind"] == "race":
			print("MISSION race: %d checkpoints" % missions.cps_total)
			if missions.cps_total < 3:
				return "race: only %d checkpoints" % missions.cps_total
			var guard := 0
			while missions.state == Missions.State.RUN and not missions.cps.is_empty() and guard < 60:
				guard += 1
				var cp: Vector3 = missions.cps[0]
				streamer.stream_now(cp)
				c.global_transform = Transform3D(Basis.IDENTITY, cp + Vector3(0, 0, 1.5))
				c.speed = 0.0
				await _wait(2)
		else:
			await _wait(3)
			var pg := 0   # H2: the rider boards in seconds; wait up to 3 s of ticks for it
			while missions.state == Missions.State.PICKUP and pg < 3 * Engine.physics_ticks_per_second:
				await get_tree().physics_frame
				pg += 1
			var gp: Vector3 = missions.points["rush_goal"] if d["kind"] == "rush" else missions.points[d["goal"]]
			if d["kind"] == "rush":
				print("MISSION rush: drop %.0f m away" % missions._flat(missions.points[d["start"]], gp))
			streamer.stream_now(gp)
			c.global_transform = Transform3D(Basis.IDENTITY, gp + Vector3(0, 0, 1.5))
			c.speed = 0.0
			await _wait(4)
		print("MISSION %s: %s" % [d["id"], missions.result])
		if missions.result != "ok:" + String(d["id"]):
			print("DBG car speed %.2f pos %s goal %s player_car %s" % [c.speed, c.global_position, missions.points.get(d.get("goal", ""), Vector3.ZERO), player.car == c])
			return "mission %s not won (%s, state %d)" % [d["id"], missions.result, missions.state]
	missions.force_enabled.clear()
	var cd := await _smoke_clean_driving(c)
	if cd != "":
		return cd
	day_night.set_hour(23.0)
	var night_sun := day_night._sun.light_energy
	var night_shadow := day_night._sun.shadow_enabled
	day_night.set_hour(12.0)
	print("DAYNIGHT 23:00 sun %.2f shadow %s, 12:00 sun %.2f shadow %s, clock %s" % [night_sun, night_shadow, day_night._sun.light_energy, day_night._sun.shadow_enabled, day_night.clock_fa()])
	if night_sun > 0.4 or night_shadow or day_night._sun.light_energy < 1.0 or not day_night._sun.shadow_enabled:
		return "day/night does not change the light"
	# Phase 10ao: golden hour. At 18:00 the sun is lower and more orange than at noon, and the windows glow a little.
	var noon_up := -day_night._sun.rotation_degrees.x
	var noon_g := day_night._sun.light_color.g
	day_night.set_hour(18.0)
	var dusk_up := -day_night._sun.rotation_degrees.x
	var dusk_g := day_night._sun.light_color.g
	var win: float = City.facade_mat().get_shader_parameter("night")
	print("GOLDEN noon sun %.1f deg green %.2f, 18:00 sun %.1f deg green %.2f windows %.2f" % [noon_up, noon_g, dusk_up, dusk_g, win])
	if not (dusk_up < noon_up and dusk_g < noon_g and win > 0.2 and win < 0.6):
		return "golden hour light"
	day_night.set_hour(DayNight.START_HOUR)
	var m0 := Progress.money
	var got := collectibles.collect_near(collectibles.points[0])
	print("MARKS %d placed, picked %d, +%d, found %d" % [collectibles.points.size(), got, Progress.money - m0, collectibles.found()])
	if collectibles.points.size() < 20 or got != 0 or Progress.money - m0 != Collectibles.REWARD:
		return "hidden marks: %d placed, picked %d" % [collectibles.points.size(), got]
	var nvan := 0
	for sc in street_cars:
		if sc.model == CarModels.VAN:
			nvan += 1
	var v0: Car = vans[0] if vans.size() > 0 else null
	var wheel_moved := false
	if v0:
		var spin: Array = v0.visual.get_meta("spin")
		var wn := (spin[0] as Dictionary)["node"] as Node3D
		var b0 := wn.transform
		CarModels.roll_wheels(v0.visual, 1.0, 0.3)
		wheel_moved = not wn.transform.is_equal_approx(b0)
		CarModels.roll_wheels(v0.visual, 0.0, 0.0)
	day_night.set_hour(23.0)
	var lamp_night := CarModels.van_lamp.emission_energy_multiplier if CarModels.van_lamp else 0.0
	day_night.set_hour(DayNight.START_HOUR)
	print("VANS street %d, parked %d, wheels turn %s, lamps at 23:00 %.1f" % [nvan, vans.size(), wheel_moved, lamp_night])
	if nvan < 1 or vans.size() < 2 or not wheel_moved or (CarModels.VAN == "van_pickup" and lamp_night < 1.0):
		return "vans: street %d parked %d wheels %s lamps %.1f" % [nvan, vans.size(), wheel_moved, lamp_night]
	print("CHAPTER 2 end: %s, univ contract %s; CHAPTER 3 end: %s, stadium %s, letters %s" % [missions.chapter2_end, Progress.flags.get("univ_contract", false), missions.chapter3_end, Progress.flags.get("stadium_contract", false), Progress.flags.get("letters_home", false)])
	if not missions.chapter2_end or not Progress.flags.get("chapter2_done", false):
		return "chapter 2 did not end"
	if not missions.chapter3_end or not Progress.flags.get("chapter3_done", false):
		return "chapter 3 did not end"
	# Phase 10ak: the debug test switch opens chapter 4's first jobs without chapter 3
	var keep_done: Dictionary = Progress.get("done") if Progress.get("done") is Dictionary else {}
	var a13d: Dictionary = {}
	for dd in Missions.DEFS:
		if dd["id"] == "b5":
			a13d = dd
	var saved := keep_done.duplicate()
	for k in ["a12", "b4", "c6"]:
		keep_done.erase(k)
	var locked := not missions.available(a13d)
	Missions.test_unlock_ch4 = true
	var opened := missions.available(a13d)
	Missions.test_unlock_ch4 = false
	for k in saved:
		keep_done[k] = saved[k]
	print("CH4 TEST SWITCH: locked without chapter 3 %s, open with the switch %s" % [locked, opened])
	if not opened:
		return "chapter 4 test switch did not open b5"
	print("CHAPTER 4 end: %s, mehdi %s" % [missions.chapter4_end, Progress.flags.get("mehdi_joined", false)])
	if not missions.chapter4_end or not Progress.flags.get("chapter4_done", false):
		return "chapter 4 did not end"
	print("CHAPTER 1 end: %s, office %s; story props %d, office sign '%s'" % [missions.chapter_end, Progress.flags.get("office", false), missions.props_total, StoryProps.office_sign.text])
	for i in 900:
		if streamer.extra_steps.is_empty():
			break
		await get_tree().process_frame
	var story_models := 0   # pack v3 models loaded with both LODs
	for sm in find_children("Model_*", "ModelsV2", true, false):
		if (sm as ModelsV2).model in ["office_shop", "post_depot", "cargo_board", "race_arch"] and (sm as ModelsV2).loaded and sm.get_node_or_null("LOD1") != null:
			story_models += 1
	print("STORY MODELS loaded %d" % story_models)
	if story_models < 7:
		return "story models loaded %d" % story_models
	if missions.props_total < 5 or StoryProps.office_sign.text != "پیک آرش":
		return "story props: %d placed, sign '%s'" % [missions.props_total, StoryProps.office_sign.text]
	if not missions.chapter_end or not Progress.flags.get("office", false):
		return "chapter 1 did not end (or no office)"
	print("PROGRESS after the jobs: money %d (was %d), rep %d, done %s" % [Progress.money, money0, Progress.rep, str(Progress.done)])
	if Progress.money <= money0:
		return "progress: the jobs paid nothing"
	var perr := _progress_test()
	if perr != "":
		return perr
	missions.open()
	for i in Missions.DEFS.size():
		if Missions.DEFS[i]["id"] == "chase" and missions.starts[i].visible:
			return "phase 2: the old chase is still on the map"
	# edge of the world: drive at the west wall
	var b := streamer.box()
	var wp := Vector3(b.position.x + 30.0, 0, missions.points["taxi_pickup"].z)
	streamer.stream_now(wp)
	c.global_transform = Transform3D(Basis.looking_at(Vector3.LEFT, Vector3.UP), wp)
	c.speed = 0.0
	for i in 240:
		c.drive(1.0, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
	print("EDGE: car stopped at x=%.1f (wall at %.1f)" % [c.global_position.x, b.position.x])
	if c.global_position.x < b.position.x:
		return "edge wall: car got out at x=%.1f" % c.global_position.x
	player.leave(true)
	streamer.stream_now(START_POS)
	return ""

## Phase 2: save file round trip, a broken file and a newer version both start a new game.
func _progress_test() -> String:
	var path := "user://sayeh_save_test.json"
	var m := Progress.money
	var r := Progress.rep
	var d := Progress.done.duplicate()
	for e in ["", ".bak", ".bad"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + e))
	if not Progress.save(path):
		return "progress: cannot save"
	Progress.reset()
	if not Progress.load_game(path) or Progress.money != m or Progress.rep != r or Progress.done.size() != d.size():
		return "progress: load did not give back the saved game"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	if Progress.load_game(path) or Progress.money != Progress.START_MONEY:
		return "progress: a broken file was not a new game"
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": Progress.VERSION + 1, "money": 5}))
	f.close()
	if Progress.load_game(path):
		return "progress: a newer save version was accepted"
	for e in ["", ".bak", ".bad"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + e))
	var safe_err := _savesafe_test()
	if safe_err != "":
		return safe_err
	var back_err := _backbtn_test()
	if back_err != "":
		return back_err
	var log_err := _filelog_test()
	if log_err != "":
		return log_err
	var icon_err := _icon_test()
	if icon_err != "":
		return icon_err
	var piece_err := _road_piece_test()
	if piece_err != "":
		return piece_err
	# put the played game back for the rest of the test
	Progress.money = m
	Progress.rep = r
	Progress.done = d
	print("PROGRESS save/load ok (v%d)" % Progress.VERSION)
	return ""

## C1: the repair bay charges by stage and health and gives a whole car back; running a walker over
## outside a job costs 20 thousand toman and 3 reputation (no chase).
func _repair_test(c: Car) -> String:
	var m0 := Progress.money
	Progress.money = 1000
	var keep := c.global_transform
	c.global_position = GARAGE_POS
	c.speed = 0.0
	c.health = 40.0
	c.damage_level = 2
	var cost := repair_cost(c)
	var cost_ok := cost == 15 * 2 + 18
	_repair_t = 0.0
	var r0 := repairs_done
	for i in 20:
		_garage(0.1)
	var fixed := c.health >= 100.0 and c.damage_level == 0 and repairs_done == r0 + 1
	var paid := Progress.money == 1000 - cost
	# a car that only lost health is taken in too
	c.health = 80.0
	var light := repair_cost(c)
	_repair_t = 0.0
	for i in 20:
		_garage(0.1)
	var light_ok := light == 15 + 6 and c.health >= 100.0
	# the fine
	var mon := Progress.money
	var rep := Progress.rep
	missions.on_run_over()
	var fine_ok := Progress.money == mon - 20 and Progress.rep == maxi(rep - 3, 0)
	print("SMOKE REPAIR cost=%d (stage 2, 40%% health) light=%d fixed=%s paid=%s light_ok=%s fine_ok=%s" % [cost, light, fixed, paid, light_ok, fine_ok])
	Progress.money = m0
	Progress.rep = maxi(rep, 0)
	c.global_transform = keep
	if not (cost_ok and fixed and paid and light_ok and fine_ok):
		return "repair/fine economy"
	return ""

## C2: the garage. Buying needs the money and the reputation in Progress.GARAGE_CARS; an owned car is a
## save flag (old saves load with none); releasing hands a car over by the repair bay, one at a time.
func _garage_test() -> String:
	var m0 := Progress.money
	var r0 := Progress.rep
	var f0 := Progress.flags.duplicate()
	Progress.money = 5000
	Progress.rep = 30
	var rows := garage_rows()
	var rows_ok: bool = rows.size() == Progress.GARAGE_CARS.size() and rows[0][2] == true and rows[1][2] == false
	var rep_block := Progress.buy_car("405") == "rep" and not Progress.owns("405")
	var bought := Progress.buy_car("pride") == "" and Progress.owns("pride") and Progress.money == 5000 - int(Progress.garage_row("pride")["price"])
	var twice := Progress.buy_car("pride") == "owned"
	Progress.money = 10
	Progress.rep = 100
	var money_block := Progress.buy_car("tara") == "money"
	# the save keeps it; an old save (no own_ flags) loads with no cars
	var d := Progress.to_dict()
	var kept := Progress.from_dict(JSON.parse_string(JSON.stringify(d))) and Progress.owns("pride")
	var old_ok := Progress.from_dict({"version": 1, "money": 50, "rep": 40, "done": {}, "flags": {"office": true}}) and not Progress.owns("pride") and Progress.money == 50
	Progress.flags["own_pride"] = true
	var n0 := cars.size()
	var a := release_car("pride")
	var first_ok := a != null and a.model == "pride" and cars.size() == n0 + 1 and a.global_position.distance_to(OWNED_POS) < 1.5
	var b := release_car("pride")
	var one_ok := b != null and b != a and cars.size() == n0 + 1 and not cars.has(a)
	var none := release_car("tara") == null
	# F3: Iranian cars only, market ratios (Pride cheapest ... Tara top), first buy in 1-2 hours of play
	var prices: Array = []
	var iranian := true
	for r in Progress.GARAGE_CARS:
		prices.append(int(r["price"]))
		if not Progress.GARAGE_IRANIAN.has(r["model"]):
			iranian = false
	var sorted_ok := true
	for i in range(1, prices.size()):
		if prices[i] <= prices[i - 1]:
			sorted_ok = false
	var ratio_top := float(prices[-1]) / float(prices[0])
	var early := 0.0
	var early_n := 0
	for dd in Missions.DEFS:
		if ["a1", "a2", "a3", "a4", "a6", "b1", "b2"].has(String(dd["id"]).split("_")[0]):
			early += float(dd["reward"])
			early_n += 1
	# a job takes about 7 minutes with the drive to its start
	var per_min := early / maxf(early_n, 1) / 7.0
	var first_min := float(prices[0] - Progress.START_MONEY) / maxf(per_min, 0.01)
	print("SMOKE GARAGEPRICE prices=%s iranian=%s ascending=%s top_ratio=%.2f early_jobs=%d first_buy=%.0f min" % [prices, iranian, sorted_ok, ratio_top, early_n, first_min])
	if not iranian or not sorted_ok or ratio_top < 2.5 or ratio_top > 3.5 or early_n < 5 \
			or first_min < Progress.GARAGE_FIRST_MINUTES[0] or first_min > Progress.GARAGE_FIRST_MINUTES[1]:
		return "garage prices"
	print("SMOKE GARAGE rows=%s rep_block=%s bought=%s twice=%s money_block=%s kept=%s old_ok=%s first=%s one_at_a_time=%s not_owned=%s" % [rows_ok, rep_block, bought, twice, money_block, kept, old_ok, first_ok, one_ok, none])
	if is_instance_valid(b):
		cars.erase(b)
		b.queue_free()
	owned_car = null
	Progress.money = m0
	Progress.rep = r0
	Progress.flags = f0
	if not (rows_ok and rep_block and bought and twice and money_block and kept and old_ok and first_ok and one_ok and none):
		return "garage"
	return ""

## C3: the guided first job follows what Arash does, and a mission's end keeps where it ended; an old
## save with no place loads and leaves him where the game starts.
func _tutor_test() -> String:
	var steps_ok := tutor_step_for(false, false, false) == 1 and tutor_step_for(true, false, false) == 2 \
		and tutor_step_for(true, true, false) == 3 and tutor_step_for(false, true, false) == 3 and tutor_step_for(true, false, true) == 0
	var s0 := tutor_step
	var done0 := Progress.done.duplicate()
	Progress.done.erase(TUTOR_FIRST)   # H9: the guide runs before the first job is done
	tutor_step = 99
	_tutor_t = 0.0
	_tutor_tick(0.1)
	var live_ok := tutor_step == (2 if player.car else 1)
	# H9: the button to press pulses (step 1) and the skip button ends the tutorial; 12-30: the gold ground
	# arrow was removed completely at the owner's request (no arrow mesh may ever be created or shown)
	var pulse_ok: bool = ui.pulse_id == ("" if player.car else "car") and ui.buttons["tskip"].visible
	tutor_step = 2
	_tutor_arrow_update()
	var arrow_ok: bool = tutor_arrow == null or not tutor_arrow.visible
	_on_button("tskip")
	var skip_ok: bool = tutor_step == 0 and ui.pulse_id == "" and not ui.buttons["tskip"].visible and (tutor_arrow == null or not tutor_arrow.visible)
	Progress.done = done0
	print("SMOKE TUTOR9 pulse=%s arrow=%s skip=%s" % [pulse_ok, arrow_ok, skip_ok])
	# 12-31: the floating arrow above the mission marker column is hidden as well (owner did not want arrows)
	var gm := GoalMarker.new(Color(1.0, 0.78, 0.2), 2.2)
	add_child(gm)
	gm._process_timed(0.1)
	var marker_arrow_ok: bool = gm._arrow == null or not gm._arrow.visible
	remove_child(gm)
	gm.queue_free()
	print("SMOKE NOARROW marker=%s" % marker_arrow_ok)
	tutor_step = s0
	var f0 := Progress.flags.duplicate()
	Progress.flags.erase("px")
	Progress.flags.erase("pz")
	var old_ok := saved_pos() == Vector3.INF
	remember_pos_now()
	var here := player.car.global_position if player.car else player.global_position
	var kept := saved_pos() != Vector3.INF and saved_pos().distance_to(here) < 0.2
	var d: Variant = JSON.parse_string(JSON.stringify(Progress.to_dict()))
	var round_ok := Progress.from_dict(d) and saved_pos().distance_to(here) < 0.2
	Progress.flags = f0
	print("SMOKE TUTOR steps=%s live=%s (step %s) old_save_no_pos=%s pos_kept=%s save_roundtrip=%s" % [steps_ok, live_ok, (2 if player.car else 1), old_ok, kept, round_ok])
	if not (steps_ok and live_ok and old_ok and kept and round_ok and pulse_ok and arrow_ok and skip_ok and marker_arrow_ok):
		return "tutorial/continue"
	return ""

## D1: tilt steering is off by default, follows the phone turned like a wheel when on, and is saved.
func _tilt_test() -> String:
	var fresh := TouchUI.new()
	var off_default := fresh.tilt_steer == false
	fresh.free()
	var t0 := ui.tilt_steer
	var o0 := ui.tilt_override
	ui.tilt_override = Vector3(4.9, -8.49, 0.0)   # 30 degrees, right side down
	ui.tilt_steer = false
	var off_zero := ui.tilt_input() == 0.0
	ui.tilt_steer = true
	var s0 := ui.steer_sens
	ui.steer_sens = 1.0
	var right := ui.tilt_input()
	ui.tilt_override = Vector3(-1.7, -9.65, 0.0)   # 10 degrees left
	var left := ui.tilt_input()
	ui.tilt_override = Vector3(0.3, -9.8, 0.0)   # inside the dead zone
	var dead := ui.tilt_input()
	var none := TouchUI.tilt_from_gravity(Vector3.ZERO)
	var cf := ConfigFile.new()
	cf.set_value("controls", "tilt_steer", true)
	var saved_ok := bool(cf.get_value("controls", "tilt_steer", false)) and not bool(ConfigFile.new().get_value("controls", "tilt_steer", false))
	ui.steer_sens = s0
	ui.tilt_steer = t0
	ui.tilt_override = o0
	print("SMOKE TILT default_off=%s off_gives_0=%s right30=%.2f left10=%.2f dead=%.2f no_sensor=%.2f saved=%s" % [off_default, off_zero, right, left, dead, none, saved_ok])
	if not (off_default and off_zero and is_equal_approx(right, 1.0) and left < -0.2 and left > -0.5 and dead == 0.0 and none == 0.0 and saved_ok):
		return "tilt steering"
	return ""

## D2: the graphics level table. Low and medium are capped at the audit's render scales (0.6 / 0.75), no
## level renders more than its old multiplier did, and the high level is the old one.
func _quality_table_test() -> String:
	var caps_ok := is_equal_approx(tier_render_scale(1.0, 1), 0.6) and is_equal_approx(tier_render_scale(1.0, 2), 0.75) \
		and is_equal_approx(tier_render_scale(1.0, 3), 1.0) and is_equal_approx(tier_render_scale(0.667, 3), 0.667)
	var never_more := true
	for i in 9:
		var b := 0.6 + i * 0.05
		for t in [1, 2, 3]:
			var old := maxf(b * [1.0, 0.8, 0.9, 1.0][t], MIN_SCALE)
			if tier_render_scale(b, t) > old + 0.0001:
				never_more = false
	var h: Dictionary = QUALITY_LEVELS[3]
	var high_same: bool = h["mult"] == 1.0 and h["shadows"] and h["shadow_px"] == 2048 and h["shadow_m"] == ShadowPolicy.SUN_SHADOW_M_HIGH and h["msaa"] and h["lod"] == 1.0 and h["range"] == 1.0 and h["fps"] == 60 and not h["low_density"]
	# D2 fix: no lower level caps the frame rate below high, and each is strictly cheaper than high
	var lo: Dictionary = QUALITY_LEVELS[1]
	var md: Dictionary = QUALITY_LEVELS[2]
	var no_cap: bool = lo["fps"] >= h["fps"] and md["fps"] >= h["fps"]
	var cheaper: bool = true
	for q in [lo, md]:
		if not (q["cap"] < h["cap"] and q["mult"] < h["mult"] and q["shadow_px"] < h["shadow_px"] and q["shadow_m"] <= h["shadow_m"] \
				and not q["msaa"] and q["lod"] > h["lod"] and q["range"] < h["range"]):
			cheaper = false
	if not (lo["cap"] <= md["cap"] and not lo["shadows"] and lo["lod"] >= md["lod"] and lo["range"] <= md["range"] and lo["low_density"]):
		cheaper = false
	print("SMOKE QUALITYCAP low_fps=%d mid_fps=%d high_fps=%d no_cap_below_high=%s low<=mid<high_cost=%s" % [lo["fps"], md["fps"], h["fps"], no_cap, cheaper])
	if not (no_cap and cheaper):
		return "quality levels: a lower level is capped or not cheaper than high"
	var t0 := _tier
	apply_quality(2)
	var mid_ok := _tier == 2 and get_viewport().mesh_lod_threshold == 2.0
	apply_quality(1)
	var low_ok := _tier == 1 and _low_density
	apply_quality(_quality)
	apply_quality(0)
	print("SMOKE QUALITY caps=%s never_more_pixels=%s high_unchanged=%s mid=%s low=%s (tier back to %d, was %d)" % [caps_ok, never_more, high_same, mid_ok, low_ok, _tier, t0])
	if not (caps_ok and never_more and high_same and mid_ok and low_ok):
		return "quality levels"
	# H4: the resolution setting; 0 keeps every level's own scale, the others are the player's choice
	var r_def := res_choice == 0 and is_equal_approx(_scale_now(), tier_render_scale(_base_scale * _dyn, _tier))
	var r_pick := is_equal_approx(user_render_scale(0.70, 1.0), 0.70) and is_equal_approx(user_render_scale(0.60, 0.8), MIN_SCALE) and RES_CHOICES.size() == 4
	print("SMOKE RESOLUTION default_unchanged=%s choices=%s" % [r_def, r_pick])
	if not (r_def and r_pick):
		return "resolution setting"
	# H5: the three variable courier jobs (fragile: hits cost pay; hot food: waiting costs pay; free order)
	var e := {}
	for dd in Missions.DEFS:
		e[dd["id"]] = dd
	var fr_ok: bool = e.has("e1") and Missions.variable_pay(e["e1"], 220, 10.0, 0.0) == 180 and Missions.variable_pay(e["e1"], 220, 0.0, 99.0) == 220 and Missions.variable_pay(e["e1"], 220, 500.0, 0.0) == 66
	var hot_ok: bool = e.has("e2") and Missions.variable_pay(e["e2"], 240, 0.0, 100.0) == 180 and Missions.variable_pay(e["e2"], 240, 50.0, 0.0) == 240 and Missions.variable_pay(e["e2"], 240, 0.0, 1000.0) == 72
	var mu_ok: bool = e.has("e3") and bool(e["e3"]["free_order"]) and e["e3"]["stops"].size() in [2, 3] and e["e3"]["kind"] == "multi"
	print("SMOKE COURIER fragile=%s hot=%s multi_free_order=%s" % [fr_ok, hot_ok, mu_ok])
	if not (fr_ok and hot_ok and mu_ok):
		return "courier variable jobs"
	# H8: radio, horn and camera fold into the tools button; at most 10 HUD buttons while driving
	var was_drive: bool = ui.drive_mode
	ui.set_drive_mode(true)
	ui.set_tools_open(false)
	ui.set_button_visible("reset", false)   # as _update_prompts does for a car that is not stuck
	var nb := 0
	for bid in ui.buttons:
		if not (bid in ["fire", "action", "tskip"]) and (ui.buttons[bid] as Control).visible:
			nb += 1
	var folded: bool = not ui.buttons["horn"].visible and not ui.buttons["radio"].visible and not ui.buttons["cam"].visible and ui.buttons["tools"].visible
	ui.set_tools_open(true)
	var opened: bool = ui.buttons["horn"].visible and ui.buttons["radio"].visible and ui.buttons["cam"].visible
	ui.set_tools_open(false)
	ui.set_drive_mode(was_drive)
	# H10 (b): the Store autoload is off by default, says no to everything, and the double-tip button stays hidden
	var st_ok: bool = not Store.available() and not Store.show_rewarded("double_tip") and not Store.purchase("x") and not ui.buttons["double_tip"].visible
	print("SMOKE STORE off=%s" % st_ok)
	if not st_ok:
		return "store off"
	# H10 (c): offline counters in their own user file: count, save, load back, and a broken file reads as zero
	var a_path: String = Analytics.path
	var a_keep := [Analytics.started, Analytics.failed, Analytics.play_s, Analytics.days.duplicate()]
	Analytics.path = "user://smoke_stats.json"
	Analytics.reset()
	Analytics.open_day(100)
	Analytics.open_day(100)
	Analytics.open_day(103)
	Analytics.mission_started()
	Analytics.mission_started()
	Analytics.mission_failed()
	Analytics.add_play(90.0)
	Analytics.save_stats()
	Analytics.reset()
	Analytics.load_stats()
	var an_ok: bool = Analytics.started == 2 and Analytics.failed == 1 and is_equal_approx(Analytics.play_s, 90.0) and Analytics.return_days() == 1 and Analytics.line().contains("jobs 2")
	var bf := FileAccess.open(Analytics.path, FileAccess.WRITE)
	bf.store_string("{broken")
	bf.close()
	Analytics.load_stats()
	var an_broken: bool = Analytics.started == 0 and Analytics.days.is_empty()
	Analytics.path = a_path
	Analytics.started = a_keep[0]; Analytics.failed = a_keep[1]; Analytics.play_s = a_keep[2]; Analytics.days = a_keep[3]
	print("SMOKE ANALYTICS counts=%s broken_file_zero=%s" % [an_ok, an_broken])
	if not (an_ok and an_broken):
		return "offline analytics"
	print("SMOKE TOOLS folded=%s open=%s drive_buttons=%d" % [folded, opened, nb])
	if not (folded and opened and nb <= 10):
		return "tools fold"
	return ""

## E1: the haze and grade values are the GRADE table's, on passes that were already on; no glow.
func _grade_test() -> String:
	var e := env_ref
	var ok := e != null and not e.glow_enabled and e.tonemap_mode == Environment.TONE_MAPPER_ACES and e.fog_enabled \
		and is_equal_approx(e.fog_density, GRADE["fog_density"]) and is_equal_approx(e.fog_sun_scatter, GRADE["fog_sun_scatter"]) \
		and is_equal_approx(e.adjustment_saturation, GRADE["saturation"]) and e.adjustment_saturation < 1.12 \
		and e.volumetric_fog_enabled == false and e.ssao_enabled == false and e.sdfgi_enabled == false
	print("SMOKE GRADE fog=%.5f scatter=%.2f sat=%.2f contrast=%.2f glow=%s ok=%s" % [e.fog_density, e.fog_sun_scatter, e.adjustment_saturation, e.adjustment_contrast, e.glow_enabled, ok])
	return "" if ok else "grade/fog values"

## E3: buildings carry the baked base darkening (vertex colour, same material count).
func _ao_test() -> String:
	var f_ok := is_equal_approx(Buildings.ao_factor(0.0, 0.0), Buildings.AO_MIN) and is_equal_approx(Buildings.ao_factor(Buildings.AO_H, 0.0), 1.0) \
		and is_equal_approx(Buildings.ao_factor(30.0, 0.0), 1.0)
	var checked := 0
	var shaded := 0
	for name: String in Buildings.CATALOG:
		var ms := Buildings.meshes(name)
		if ms.is_empty() or not (ms["near"] is ArrayMesh):
			continue
		checked += 1
		var am: ArrayMesh = ms["near"]
		for si in am.get_surface_count():
			var m := am.surface_get_material(si) as BaseMaterial3D
			var cols = am.surface_get_arrays(si)[Mesh.ARRAY_COLOR]
			if m != null and m.vertex_color_use_as_albedo and cols is PackedColorArray and (cols as PackedColorArray).size() > 0:
				var lo := 1.0
				for c in cols:
					lo = minf(lo, c.r)
				if lo < 0.8:
					shaded += 1
					break
	print("SMOKE AO factor_ok=%s buildings_checked=%d with_base_shade=%d" % [f_ok, checked, shaded])
	if not f_ok or (checked > 0 and shaded < checked):
		return "building base shade"
	return ""

## E4: worn lane marks and road patches/manholes come from a position hash (stable), stay in range, and
## the streamed tiles built so far carry some of them in their paint meshes.
## 12-30 (owner: «دو طرفه بودن خیابان‌ها هنوز مشکل دارن» + «خط نذار وسط اتوبان»): every tile road carries
## the real OSM oneway flag (5th value); the lane-marking plan gives a one-way carriageway (all
## expressways, each half of a divided boulevard) NO centre line and only white dashed lane dividers,
## a two-way city street a solid yellow centre (double on 4+ lanes) and alleys no paint at all.
func _road_divider_test() -> String:
	var t: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/t_0_0.json", FileAccess.READ).get_as_text())
	var roads: Array = t["roads"]
	var flagged := 0
	var ow1 := 0
	var ow0 := 0
	for r in roads:
		if r.size() > 4 and (int(r[4]) == 0 or int(r[4]) == 1):
			flagged += 1
			if int(r[4]) == 1:
				ow1 += 1
			else:
				ow0 += 1
	var exp: Dictionary = Streamer.lane_plan(1, 5.45, 1)      # 10.9 m one-way trunk (expressway carriageway)
	var exp_ok: bool = exp["centre"] == "" and (exp["offs"] as Array).size() == 2
	var hw2: Dictionary = Streamer.lane_plan(0, 11.0, 1)      # 22 m one-way motorway
	var hw_ok: bool = hw2["centre"] == "" and (hw2["offs"] as Array).size() == 5
	var st2: Dictionary = Streamer.lane_plan(3, 3.8, 0)       # 7.6 m two-way city street: single yellow
	var st2_ok: bool = st2["centre"] == "single" and (st2["offs"] as Array).is_empty()
	var av: Dictionary = Streamer.lane_plan(2, 7.1, 0)        # 14.2 m two-way avenue: double yellow
	var av_ok: bool = av["centre"] == "double" and (av["offs"] as Array).size() == 2
	var alley: Dictionary = Streamer.lane_plan(4, 3.0, 0)     # 6 m alley: no paint
	var alley_ok: bool = alley["centre"] == "" and (alley["offs"] as Array).is_empty()
	var ec: int = streamer.express_centres if streamer else 0
	var cc: int = streamer.center_lines if streamer else 0
	var od: int = streamer.oneway_lane_roads if streamer else 0
	var ts: int = streamer.twin_seams if streamer else 0
	# 12-31: خیابان آزادی (OSM: two close one-way carriageways with no median) must pair as a twin and
	# give a solid yellow centre seam (double: >=4 lanes); expressways never pair.
	var az_ok := false
	var az_off := 0.0
	var az_nl := 0
	var ex_twin := 0
	var tz: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/t_1_-1.json", FileAccess.READ).get_as_text())
	var az_roads: Array = tz["roads"]
	for i in az_roads.size():
		var ar: Array = az_roads[i]
		var apt: Array = ar[2]
		if apt.size() < 4:
			continue
		var a2 := Vector2(float(apt[0]), float(apt[1]))
		var p2 := Vector2(float(apt[2]), float(apt[3]))
		var dv2 := p2 - a2
		if dv2.length() < 5.0:
			continue
		var dd := dv2.normalized()
		var sd := Vector2(-dd.y, dd.x)
		if int(ar[0]) <= 1 and ex_twin == 0:
			ex_twin = Streamer.twin_seam(az_roads, i, (a2 + p2) * 0.5, dd, sd).size()
		if String(ar[3]) == "خیابان آزادی" and int(ar[4]) == 1 and not az_ok:
			var sm := Streamer.twin_seam(az_roads, i, (a2 + p2) * 0.5, dd, sd)
			if not sm.is_empty():
				az_off = float(sm["off"])
				az_nl = int(sm["nl"])
				az_ok = az_nl >= 4 and absf(az_off) > 0.8
	print("SMOKE LANEPAINT tile_roads=%d flagged=%d oneway=%d twoway=%d | trunk_ow_centre='%s' dashes=%d motorway_dashes=%d street=%s avenue=%s alley=%s | painted_centres=%d oneway_roads=%d express_centres=%d twin_seams=%d azadi_twin=%s off=%.2f nl=%d ex_twin=%d" % [
		roads.size(), flagged, ow1, ow0, str(exp["centre"]), (exp["offs"] as Array).size(), (hw2["offs"] as Array).size(),
		str(st2["centre"]), str(av["centre"]), str(alley["centre"]), cc, od, ec, ts, str(az_ok), az_off, az_nl, ex_twin])
	if not az_ok or ex_twin != 0:
		return "road dividers: خیابان آزادی twin centreline missing (az_ok=%s off=%.2f nl=%d, expressway twin=%d)" % [str(az_ok), az_off, az_nl, ex_twin]
	if flagged != roads.size() or ow1 == 0 or ow0 == 0:
		return "road dividers: tile roads without the oneway flag (%d/%d, oneway %d, two-way %d)" % [flagged, roads.size(), ow1, ow0]
	if not (exp_ok and hw_ok and st2_ok and av_ok and alley_ok):
		return "road dividers: lane plan wrong (trunk %s, motorway %s, street %s, avenue %s, alley %s)" % [str(exp), str(hw2), str(st2), str(av), str(alley)]
	if ec != 0:
		return "road dividers: yellow centre painted on an expressway (%d)" % ec
	return ""

## 12-30 (owner: «باگ پرش، از وسط میره تو اتوبوس! پرش باید جوری باشه ک اگه نیاز به دست داشته باشه دستش
## رو بگیره و بره بالا»): the bus collider is as tall as its visible body (was 1.35 m, so its roof sat
## inside the bus) and jumping into its rear grabs the roof edge and hoists the player cleanly onto the
## roof without the capsule ever entering the collider. A car collider stays at its real roof height,
## and a ledge higher than a jump plus arm reach is not climbable (the player stays blocked outside).
func _jump_bus_test() -> String:
	if player.car:
		player.leave(true)
	player.busy = 0.0
	var keep_pos := player.global_position
	var keep_yaw := player.yaw
	var keep_move := ui.move
	var c := Car.new()
	add_child(c)
	c.setup("citybus", Color(0.16, 0.19, 0.42), false)
	c.world = self
	c.global_transform = Transform3D(Basis(), Vector3(9000, 0, 9000))
	var top: float = c.top_y()
	var tall_ok: bool = top >= 2.4 and c.half_l >= 5.0
	var c2 := Car.new()
	add_child(c2)
	c2.setup("pride", Color(0.8, 0.8, 0.8), false)
	c2.world = self
	c2.global_transform = Transform3D(Basis(), Vector3(9030, 0, 9000))
	var car_top: float = c2.top_y()
	var car_ok: bool = car_top >= 1.1 and car_top <= 1.9
	var apex := Player.JUMP_V * Player.JUMP_V / (2.0 * Player.GRAVITY)
	var too_high_ok: bool = apex + Player.MANTLE_REACH < 4.5
	# approach the bus from behind (its rear is +Z; front is -Z), facing it, running and jumping
	player.global_position = Vector3(9000, 0.05, 9000 + c.half_l + 0.9)
	player.velocity = Vector3.ZERO
	player.yaw = 0.0
	ui.move = Vector2(0, -1)
	await _wait(3)
	var m0: int = player.mantles
	var clipped := false
	var mantled_at := -1
	var jump_y := 0.0
	player.jump()
	for i in 150:
		await get_tree().physics_frame
		jump_y = maxf(jump_y, player.global_position.y)
		var cc: Vector3 = c.global_transform.affine_inverse() * (player.global_position + Vector3(0, 0.9, 0))
		if absf(cc.x) < c.half_w - 0.25 and absf(cc.z) < c.half_l - 0.25 and cc.y < c.col_h - 0.05 and cc.y > 0.05:
			clipped = true
		if player.mantles > m0:
			mantled_at = i
			break
	ui.move = keep_move
	player.velocity = Vector3.ZERO
	var on_roof: bool = player.mantles > m0 and player.global_position.y > top - 0.2
	var loc := c.global_transform.affine_inverse() * player.global_position
	var inside_foot: bool = absf(loc.x) < c.half_w and absf(loc.z) < c.half_l
	var ok: bool = tall_ok and car_ok and too_high_ok and not clipped and on_roof and inside_foot and mantled_at >= 0
	print("SMOKE JUMPBUS bus_top=%.2f car_top=%.2f tall=%s car=%s apex=%.2f reach=%.2f too_high=%s clipped=%s mantled_at=%d y=%.2f on_roof=%s inside=%s climb=%s" % [
		top, car_top, tall_ok, car_ok, apex, Player.MANTLE_REACH, too_high_ok, clipped, mantled_at, player.global_position.y, on_roof, inside_foot, ok])
	c.queue_free()
	c2.queue_free()
	player.global_position = keep_pos
	player.yaw = keep_yaw
	player.velocity = Vector3.ZERO
	await _wait(2)
	if not ok:
		return "jump/bus: top=%.2f car_top=%.2f clipped=%s mantled_at=%d on_roof=%s inside=%s" % [top, car_top, clipped, mantled_at, on_roof, inside_foot]
	return ""

## 12-30 (owner's screenshot on Saeedi: no rail along the expressway): steel guardrails on the
## motorway/trunk edges. Checks the plan (class 0/1 only, offset outside the asphalt so the widest
## vehicle keeps clear), the built tiles (a merged single-surface Guardrails mesh per tile, grounded
## vertices between the road surface and 0.95 m) and the counters.
func _guardrail_test() -> String:
	var plan_ok: bool = Streamer.rail_ok(0, 6.0) and Streamer.rail_ok(1, 5.45) and Streamer.rail_ok(1, 3.8) \
		and not Streamer.rail_ok(2, 7.1) and not Streamer.rail_ok(3, 3.8) and not Streamer.rail_ok(4, 3.0) and not Streamer.rail_ok(1, 3.0)
	# the widest vehicle (bus 2.55 m wide) in the outermost lane ends 0.5 + 1.65 - 1.275 = 0.875 m inside
	# the asphalt edge; the rail inner face stands RAIL_OFF - RAIL_BEAM outside it
	var lane_clear: float = Streamer.RAIL_OFF - Streamer.RAIL_BEAM + (0.5 + Streamer.LANE_W * 0.5 - 2.55 * 0.5)
	var tiles_n := 0
	var tris := 0
	var low := 1e9
	var high := -1e9
	var one_surf := true
	var no_shadow := true
	var col_tiles := 0
	var col_faces := 0
	if streamer:
		for f in streamer.tiles:
			var t: Dictionary = streamer.tiles[f]
			if t["state"] != "ready":
				continue
			var g := (t["node"] as Node3D).get_node_or_null("Guardrails") as MeshInstance3D
			if g == null:
				continue
			tiles_n += 1
			if g.mesh.get_surface_count() != 1:
				one_surf = false
			if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				no_shadow = false
			var vs: PackedVector3Array = g.mesh.get_faces()
			tris += vs.size() / 3
			for v in vs:
				low = minf(low, v.y)
				high = maxf(high, v.y)
			# 12-31: every tile with rails carries the matching collision body (one trimesh, layer 1)
			var gb := (t["node"] as Node3D).get_node_or_null("GuardrailBodies") as StaticBody3D
			if gb != null and gb.get_child_count() > 0:
				col_tiles += 1
				var csh := gb.get_child(0) as CollisionShape3D
				if csh != null and csh.shape is ConcavePolygonShape3D:
					col_faces += (csh.shape as ConcavePolygonShape3D).get_faces().size() / 3
	var ground_ok: bool = tiles_n > 0 and low < 0.05 and low > -0.15 and high < 0.95 and high > 0.6
	var col_ok: bool = tiles_n > 0 and col_tiles == tiles_n and col_faces >= Streamer.guardrail_segs and Streamer.guardrail_col_tris > 0
	# 12-31 (owner: the car stuck dead on the guardrail): a car driven into a guardrail body gets a
	# small outward bounce, keeps rolling (no dead stop), the pooled spark burst and the light tick
	var rail_hit_ok := false
	var rail_info := ""
	var rb := StaticBody3D.new()
	rb.name = "GuardrailBodies"
	rb.collision_layer = 1
	rb.collision_mask = 0
	var rcs := CollisionShape3D.new()
	var rshape := ConcavePolygonShape3D.new()
	rshape.backface_collision = true
	var wallx := 5090.0
	rshape.set_faces(PackedVector3Array([Vector3(wallx, 0.0, 5060.0), Vector3(wallx, 0.0, 5100.0), Vector3(wallx, 0.85, 5100.0), Vector3(wallx, 0.0, 5060.0), Vector3(wallx, 0.85, 5100.0), Vector3(wallx, 0.85, 5060.0)]))
	rcs.shape = rshape
	rb.add_child(rcs)
	add_child(rb)
	var rc := Car.new()
	add_child(rc)
	rc.setup("pride", Color(0.8, 0.2, 0.2), false)
	rc.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(wallx - 3.2, 0.0, 5080.0))
	rc.mode = Car.Mode.PARKED
	rc.speed = 9.0
	rc.collision_mask = 1 | 2 | City.LAYER_KERB
	var hit_frame := -1
	var made0: int = CarFx.created
	var pool_at_hit := -1
	var act_at_hit := false
	for i in 90:
		Car.focus = rc.global_position   # main.gd rewrites focus from the camera every frame; keep the burst near
		rc.drive(1.0 if hit_frame < 0 else 0.0, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
		if rc.rail_hits > 0:
			hit_frame = i
			pool_at_hit = (CarFx._pool.get("spark", []) as Array).size()
			for s in (CarFx._pool.get("spark", []) as Array):
				if is_instance_valid(s) and (s as CarFx.SparkBurst).active:
					act_at_hit = true
			break
	var pre_x := rc.global_position.x
	for i in 25:
		rc.drive(0.0, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
	var back: float = rc.global_position.x - pre_x   # negative = bounced back away from the rail
	var sp_act := false
	for s in (CarFx._pool.get("spark", []) as Array):
		if is_instance_valid(s) and (s as CarFx.SparkBurst).active:
			sp_act = true
	rail_hit_ok = hit_frame >= 0 and rc.rail_hits >= 1 and rc.rail_knock > 0.3 and back < -0.05 and (sp_act or act_at_hit) and rc.speed > -1.5
	rail_info = "railhit=%d rail_n=%d knock=%.2f back=%.2f sparks=%s/%s pool=%d made=%d speed=%.1f" % [hit_frame, rc.rail_hits, rc.rail_knock, back, str(act_at_hit), str(sp_act), pool_at_hit, CarFx.created - made0, rc.speed]
	remove_child(rc)
	rc.queue_free()
	remove_child(rb)
	rb.free()
	var ok: bool = plan_ok and lane_clear > 0.5 and one_surf and no_shadow and ground_ok and col_ok and rail_hit_ok \
		and Streamer.guardrail_segs > 0 and tris > 0 and tris <= Streamer.guardrail_tris
	print("SMOKE GUARDRAIL tiles=%d segs=%d posts=%d tris=%d mesh_tris=%d y=[%.2f..%.2f] lane_clear=%.2f one_surface=%s col_tiles=%d col_tris=%d %s ok=%s" % [
		tiles_n, Streamer.guardrail_segs, Streamer.guardrail_posts, Streamer.guardrail_tris, tris, low, high, lane_clear, one_surf, col_tiles, col_faces, rail_info, ok])
	if not ok:
		return "guardrail: plan=%s clear=%.2f tiles=%d one_surf=%s ground=%s y=[%.2f..%.2f] col_tiles=%d col_tris=%d segs=%d %s" % [plan_ok, lane_clear, tiles_n, one_surf, ground_ok, low, high, col_tiles, col_faces, Streamer.guardrail_segs, rail_info]
	return ""

## 12-30: white tyres (owner's screenshot: the yellow Xantia taxi had solid white tyres). Every car
## GLB is scanned: a material named wheel/tyre/tire/rubber whose base-colour texture averages brighter
## than 0.46 (or whose factor is lighter than 0.2) is a white/missing tyre. No embedded car picture may
## be larger than 1024 px (the Xantia's 2048 px wheel and glass pictures held ~40 MB VRAM).
func _tyre_test() -> String:
	var dirs := ["res://assets/cars", "res://assets/cars_v2", "res://assets/models_sk", "res://assets/models_muse"]
	var files := 0
	var mats := 0
	var worst := 0.0
	var worst_name := ""
	var bad: Array = []
	var big: Array = []
	var x_w := 0
	var x_h := 0
	var xantia_worst := 0.0
	var pride_ring := 9.0
	var wx_rb := 9.0
	var wx_alpha := ""
	var wx_ok := false
	for d: String in dirs:
		var da := DirAccess.open(d)
		if da == null:
			continue
		for fn: String in da.get_files():
			if not fn.ends_with(".glb"):
				continue
			var f := FileAccess.open(d + "/" + fn, FileAccess.READ)
			if f == null:
				continue
			var head := f.get_buffer(20)
			if head.size() < 20:
				continue
			var jlen := head.decode_u32(12)
			var jd_raw = JSON.parse_string(f.get_buffer(jlen).get_string_from_utf8())
			if not (jd_raw is Dictionary):
				continue
			var jd: Dictionary = jd_raw
			files += 1
			var bin_off := 20 + jlen + 8
			var images: Array = jd.get("images", [])
			var textures: Array = jd.get("textures", [])
			var bvs: Array = jd.get("bufferViews", [])
			# 12-31: Xantia's own glass material must be neutral dark blue-gray tinted glass (the
			# 12-30 export left it a solid RED opaque texture) and alpha blended like other cars_v2 glass.
			if fn == "xantia.glb":
				for m: Dictionary in jd.get("materials", []):
					if String(m.get("name", "")).to_lower() != "mflanc_glass":
						continue
					var pbr: Dictionary = m.get("pbrMetallicRoughness", {})
					var bcf: Array = pbr.get("baseColorFactor", [1.0, 1.0, 1.0, 1.0])
					wx_alpha = "%s:%.2f" % [String(m.get("alphaMode", "OPAQUE")), float(bcf[bcf.size() - 1])]
					if pbr.has("baseColorTexture"):
						var gti := int((pbr["baseColorTexture"] as Dictionary).get("index", 0))
						var gsrc := int((textures[gti] as Dictionary).get("source", 0))
						var gim: Dictionary = images[gsrc]
						var gbv: Dictionary = bvs[int(gim["bufferView"])]
						f.seek(bin_off + int(gbv.get("byteOffset", 0)))
						var gimg := Image.new()
						if gimg.load_png_from_buffer(f.get_buffer(int(gbv["byteLength"]))) == OK and not gimg.is_empty():
							gimg.resize(8, 8, Image.INTERPOLATE_BILINEAR)
							var gsum := Vector3.ZERO
							for gy in 8:
								for gx in 8:
									var gc := gimg.get_pixel(gx, gy)
									gsum += Vector3(gc.r, gc.g, gc.b)
							var av := gsum / 64.0
							wx_rb = av.x - av.z
							wx_ok = wx_rb < 0.15 and av.x <= 0.5 and av.z >= av.x and String(m.get("alphaMode", "")).to_upper() == "BLEND" \
								and float(bcf[bcf.size() - 1]) >= 0.35 and float(bcf[bcf.size() - 1]) <= 0.9
			for im: Dictionary in images:
				if not im.has("bufferView"):
					continue
				var bv: Dictionary = bvs[int(im["bufferView"])]
				f.seek(bin_off + int(bv.get("byteOffset", 0)))
				var ib := f.get_buffer(mini(int(bv["byteLength"]), 32))
				if ib.size() >= 24 and ib[0] == 0x89 and ib[1] == 0x50:
					var w := (ib[16] << 24) | (ib[17] << 16) | (ib[18] << 8) | ib[19]
					var h := (ib[20] << 24) | (ib[21] << 16) | (ib[22] << 8) | ib[23]
					if w > 1024 or h > 1024:
						big.append("%s:%s %dx%d" % [fn, String(im.get("name", "?")), w, h])
			for m: Dictionary in jd.get("materials", []):
				var mn := String(m.get("name", "")).to_lower()
				if mn.contains("cover") or mn.contains("hubcap") or mn.contains("rim"):
					continue   # wheel cover / hubcap is painted metal, not tyre rubber (pride.glb)
				if not (mn.contains("wheel") or mn.contains("tyre") or mn.contains("tire") or mn.contains("rubber")):
					continue
				var pbr: Dictionary = m.get("pbrMetallicRoughness", {})
				var lum := 1.0
				var dim := Vector2i.ZERO
				if pbr.has("baseColorTexture"):
					var ti := int((pbr["baseColorTexture"] as Dictionary).get("index", 0))
					var src := int((textures[ti] as Dictionary).get("source", 0))
					var im2: Dictionary = images[src]
					var bv2: Dictionary = bvs[int(im2["bufferView"])]
					f.seek(bin_off + int(bv2.get("byteOffset", 0)))
					var raw := f.get_buffer(int(bv2["byteLength"]))
					var img := Image.new()
					var ok_img := false
					if String(im2.get("mimeType", "")).contains("jpeg") or String(im2.get("name", "")).ends_with(".jpg"):
						ok_img = img.load_jpg_from_buffer(raw) == OK
					else:
						ok_img = img.load_png_from_buffer(raw) == OK
					if not ok_img or img.is_empty():
						bad.append("%s:%s unreadable" % [fn, mn])
						continue
					dim = img.get_size()
					img.resize(8, 8, Image.INTERPOLATE_BILINEAR)
					lum = 0.0
					for y in 8:
						for x in 8:
							var c := img.get_pixel(x, y)
							lum += (c.r + c.g + c.b) / 3.0
					lum /= 64.0
				elif pbr.has("baseColorFactor"):
					var bcf: Array = pbr["baseColorFactor"]
					var lin := (float(bcf[0]) + float(bcf[1]) + float(bcf[2])) / 3.0
					lum = pow(lin, 1.0 / 2.2)
				mats += 1
				if lum > worst:
					worst = lum
					worst_name = "%s:%s" % [fn, mn]
				if fn == "xantia.glb" and mn == "mflanc_wheel":
					x_w = dim.x
					x_h = dim.y
					xantia_worst = lum
				if fn == "pride.glb" and mn == "pride_tire_ring":
					pride_ring = lum
				if lum > 0.46 or dim.x > 1024 or dim.y > 1024:
					bad.append("%s:%s %.2f %dx%d" % [fn, mn, lum, dim.x, dim.y])
			f.close()
	# 12-31 (owner: «سایز تایر زانتیا خیلی کوچیکه»): the built Xantia's wheels are sedan-sized (world
	# radius 0.30 m, was 0.23 m) and all four tyre bottoms rest on the ground (y = 0, within 1 cm)
	var xv_r := 0.0
	var xv_bot := 9.0
	var xv_n := 0
	var xv: Node3D = CarModels.build("xantia", Color(0.8, 0.8, 0.8))
	for w: Dictionary in xv.get_meta("spin"):
		var nd: Node3D = w["node"]
		var xf: Transform3D = CarModels._rel_xform(nd, xv)
		var wb := AABB()
		var wfirst := true
		var ms: Array = []
		CarModels._meshes(nd, ms)
		for mi: MeshInstance3D in ms:
			var b: AABB = xf * mi.get_aabb()
			wb = b if wfirst else wb.merge(b)
			wfirst = false
		if not wfirst:
			xv_n += 1
			xv_r = maxf(xv_r, maxf(wb.size.y, wb.size.z) * 0.5)
			xv_bot = minf(xv_bot, wb.position.y)
	xv.free()
	var xv_ok: bool = xv_n == 4 and xv_r >= 0.27 and xv_r <= 0.34 and absf(xv_bot) <= 0.012
	var ok: bool = files > 0 and mats > 0 and bad.is_empty() and big.is_empty() and x_w > 0 and x_w <= 512 and x_h <= 512 and xantia_worst < 0.35 and pride_ring < 0.2 and wx_ok and xv_ok
	print("SMOKE TIRE files=%d wheel_mats=%d worst=%s avg=%.2f xantia_wheel=%dx%d avg=%.2f pride_ring=%.2f big_images=%d bad=%d xantia_glass_rb=%.2f alpha=%s glass_ok=%s xantia_r=%.3f bottom=%.3f xantia_ok=%s ok=%s" % [
		files, mats, worst_name, worst, x_w, x_h, xantia_worst, pride_ring, big.size(), bad.size(), wx_rb, wx_alpha, str(wx_ok), xv_r, xv_bot, str(xv_ok), str(ok)])
	if not ok:
		return "tyres: bad=%s big=%s xantia=%dx%d %.2f glass_rb=%.2f alpha=%s glass_ok=%s xantia_r=%.3f bottom=%.3f wheels=%d" % [str(bad), str(big), x_w, x_h, xantia_worst, wx_rb, wx_alpha, str(wx_ok), xv_r, xv_bot, xv_n]
	return ""

## 12-31 (owner: «پلاک هم ندارن خیلی ماشین‌ها»): every car gets a fictional procedural plate on its
## front and rear bumper (CarPlate atlas: 12 white regular cells + 4 yellow taxi cells, one shared
## texture and material), placed flush on the body shell at both ends, stable per car instance.
func _plates_test() -> String:
	CarPlate.image()
	var reg_ok := false
	var taxi_ok := false
	var cells := {}
	for k in 8:
		cells[CarPlate.cell_for(700001 + k * 37, false)] = true
	var varied: bool = cells.size() >= 4
	var ok_cars := 0
	var bad: Array = []
	var mat: StandardMaterial3D = CarPlate.material()
	for mdl: String in ["samand", "xantia", "tondar"]:
		var c := Car.new()
		add_child(c)
		c.setup(mdl, Color(0.85, 0.85, 0.85), false)
		c.global_transform = Transform3D(Basis(), Vector3(5000.0, 0.0, 5000.0))
		c.mode = Car.Mode.PARKED
		var mi := c.visual.get_node_or_null("Plates") as MeshInstance3D
		var good := mi != null and mi.mesh != null and mi.mesh.get_surface_count() == 1 and mi.mesh.surface_get_material(0) == mat \
			and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and c.visual.has_meta("plate")
		if good:
			var a := mi.mesh.surface_get_arrays(0)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
			var fz := 9.0
			var bz := -9.0
			var xmax := 0.0
			var ymin := 9.0
			var ymax := -9.0
			for i in vs.size():
				fz = minf(fz, vs[i].z)
				bz = maxf(bz, vs[i].z)
				xmax = maxf(xmax, absf(vs[i].x))
				ymin = minf(ymin, vs[i].y)
				ymax = maxf(ymax, vs[i].y)
			var cell := int(c.visual.get_meta("plate"))
			var r: Rect2 = CarPlate.uv_rect(cell)
			var uv_in := true
			for u in uvs:
				if u.x < r.position.x - 1e-4 or u.x > r.end.x + 1e-4 or u.y < r.position.y - 1e-4 or u.y > r.end.y + 1e-4:
					uv_in = false
			good = good and vs.size() == 12 and uv_in and fz < -c.half_l + 0.35 and bz > c.half_l - 0.35 \
				and xmax <= CarPlate.PLATE_W * 0.5 + 0.001 and ymin >= 0.15 and ymax <= 0.75 and (ymax - ymin) > CarPlate.PLATE_H - 0.001 \
				and CarPlate.cell_for(c.get_instance_id(), false) == cell
		if good:
			ok_cars += 1
		else:
			bad.append(mdl)
		remove_child(c)
		c.queue_free()
	# a taxi gets a yellow cell (>= TAXI_FIRST): the atlas pixel in that cell is yellow, a regular one white
	var tc := Car.new()
	add_child(tc)
	tc.setup("pride", Color(0.9, 0.8, 0.1), true)
	tc.global_transform = Transform3D(Basis(), Vector3(5010.0, 0.0, 5000.0))
	tc.mode = Car.Mode.PARKED
	var tmi := tc.visual.get_node_or_null("Plates") as MeshInstance3D
	var tcell := int(tc.visual.get_meta("plate")) if tc.visual.has_meta("plate") else -1
	var img: Image = CarPlate.image()
	var cw: int = int(CarPlate.CELL_W)
	var chh: int = int(CarPlate.CELL_H)
	var gap: int = int(CarPlate.GAP)
	if tcell >= 0:
		var tcol := tcell % CarPlate.COLS
		var trow := tcell / CarPlate.COLS
		var tp := img.get_pixel(tcol * (cw + gap) + 40, trow * (chh + gap) + 6)
		taxi_ok = tcell >= CarPlate.TAXI_FIRST and tp.r > 0.75 and tp.g > 0.55 and tp.b < 0.35
	var rcol := 0
	var rrow := 0
	var rp := img.get_pixel(rcol * (cw + gap) + 40, rrow * (chh + gap) + 6)
	reg_ok = rp.r > 0.75 and rp.g > 0.75 and rp.b > 0.65
	var taxi_good: bool = tmi != null and tmi.mesh != null and tmi.mesh.get_surface_count() == 1
	remove_child(tc)
	tc.queue_free()
	# 12-31 (owner: «پرشیا دارای 2 پلاک میباشد»): the baked plate meshes of Pars (pelak), Pride (Veh_Plate)
	# and Fairlady (plate_d-dds) are hidden, so each of those cars shows strictly one procedural plate
	# per end (the 12-vertex front/rear quad pair) and no baked plate surface alongside it
	var baked_bad: Array = []
	for mdl: String in ["pars", "pride", "fairlady"]:
		var bc := Car.new()
		add_child(bc)
		bc.setup(mdl, Color(0.85, 0.85, 0.85), false)
		bc.global_transform = Transform3D(Basis(), Vector3(5020.0, 0.0, 5000.0))
		bc.mode = Car.Mode.PARKED
		var pmi := bc.visual.get_node_or_null("Plates") as MeshInstance3D
		var pair_ok: bool = pmi != null and pmi.mesh != null and pmi.mesh.get_surface_count() == 1 \
			and (pmi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 12
		var baked := 0
		for n in bc.visual.find_children("*", "MeshInstance3D", true, false):
			var bmi := n as MeshInstance3D
			if bmi == pmi or bmi.mesh == null or not bmi.is_visible_in_tree():
				continue
			for s in bmi.mesh.get_surface_count():
				var bm := bmi.get_active_material(s)
				if bm == null:
					continue
				var bn := bm.resource_name.to_lower()
				if bn.contains("pelak") or bn.contains("veh_plate") or bn.contains("plate_d"):
					baked += 1
		if baked > 0 or not pair_ok:
			baked_bad.append("%s(baked=%d,pair=%s)" % [mdl, baked, str(pair_ok)])
		remove_child(bc)
		bc.queue_free()
	var baked_ok: bool = baked_bad.is_empty()
	print("SMOKE PLATEBAKED pars_pride_fairlady_clean=%s bad=%s ok=%s" % [str(baked_ok), str(baked_bad), str(baked_ok)])
	if not baked_ok:
		return "plates: baked plate still visible: %s" % [str(baked_bad)]
	var ok: bool = ok_cars == 3 and taxi_ok and reg_ok and taxi_good and varied and bad.is_empty() and mat.albedo_texture != null
	print("SMOKE PLATES cars=%d/3 taxi=%s regular_white=%s varied=%d cells mat=%s bad=%s ok=%s" % [ok_cars, str(taxi_ok), str(reg_ok), cells.size(), str(mat != null and mat.albedo_texture != null), str(bad), str(ok)])
	if not ok:
		return "plates: cars=%d/%d taxi=%s reg=%s varied=%s bad=%s" % [ok_cars, 3, str(taxi_ok), str(reg_ok), str(varied), str(bad)]
	return ""

## 12-31 (owner's screenshot of میدان انقلاب: «میدان‌ها اکثراً فقط دایرهٔ خالی هستن»): every named
## roundabout in assets/map/squares.json is built as a real landscaped island (kerb, lawn, fountain or
## geometric monument; Enghelab gets the ivory dome on a stepped plinth) — zero bare empty circles.
func _squares_test() -> String:
	var node := get_node_or_null("SquareIslands") as MeshInstance3D
	var body := get_node_or_null("SquareIslandsBody") as StaticBody3D
	var mesh_ok: bool = node != null and node.mesh != null and node.mesh.get_surface_count() == 1 and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body_ok: bool = body != null and body.collision_layer == 1 and body.get_child_count() >= SquareIslands.built * 2
	var ok: bool = mesh_ok and body_ok and SquareIslands.planned >= 20 and SquareIslands.built == SquareIslands.planned \
		and SquareIslands.tris > 0 and SquareIslands.fountains >= 10 and SquareIslands.monuments >= 8 \
		and SquareIslands.enghelab_ok and SquareIslands.enghelab_h >= 4.0 and SquareIslands.min_r >= 1.2 and SquareIslands.empty == 0
	print("SMOKE SQUARES planned=%d built=%d tris=%d fountains=%d monuments=%d enghelab_h=%.1f min_r=%.2f max_h=%.1f empty=%d shapes=%d ok=%s" % [
		SquareIslands.planned, SquareIslands.built, SquareIslands.tris, SquareIslands.fountains, SquareIslands.monuments,
		SquareIslands.enghelab_h, SquareIslands.min_r, SquareIslands.max_h, SquareIslands.empty, body.get_child_count() if body else 0, ok])
	if not ok:
		return "squares: mesh=%s body=%s planned=%d built=%d enghelab=%s h=%.2f empty=%d" % [str(mesh_ok), str(body_ok), SquareIslands.planned, SquareIslands.built, str(SquareIslands.enghelab_ok), SquareIslands.enghelab_h, SquareIslands.empty]
	return ""

## 12-31 (owner: «چراغ عقب در ضربهٔ عقب بشکنه»): a medium rear hit cracks/darkens the tail and brake
## lamp on that side (dark rear lamp quads, body lamp lens split off), and repair() restores it.
func _taillight_test() -> String:
	var tc := Car.new()
	add_child(tc)
	tc.setup("tara", Color(0.9, 0.9, 0.9), false)
	tc.mode = Car.Mode.PARKED
	tc.global_transform = Transform3D(Basis(), Vector3(5000.0, 0.0, 5000.0))
	var lm0: Array = tc._lamp_meshes_for()
	tc.take_hit(8.0, tc.global_transform * Vector3(tc.half_w * 0.6, 0.8, tc.half_l))
	var broke: bool = tc.tail_broken > 0 and tc.visual.has_meta("tail_r") and not tc.visual.has_meta("tail_l")
	var lamps := tc.visual.get_node_or_null("Lamps") as MeshInstance3D
	var dark: bool = lamps != null and lamps.mesh != lm0[0] and lamps.mesh != null
	var dark_r := false
	var red_l := false
	if lamps != null and lamps.mesh != null and lamps.mesh.get_surface_count() > 0:
		var arr := lamps.mesh.surface_get_arrays(0)
		var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cc: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in vv.size():
			if vv[i].z > 0.1:
				if vv[i].x > 0.05 and cc[i].r < 0.2:
					dark_r = true
				if vv[i].x < -0.05 and cc[i].r > 0.3:
					red_l = true
	var body := tc.visual.get_node_or_null("Body") as MeshInstance3D
	var body_split := body != null and body.has_meta("orig_mesh")
	tc.repair()
	var reset: bool = tc.tail_broken == 0 and not tc.visual.has_meta("tail_r") and lamps != null and lamps.mesh == lm0[0]
	print("SMOKE TAILLIGHT broke=%s dark=%s dark_r=%s red_l=%s body_split=%s reset=%s ok=%s" % [str(broke), str(dark), str(dark_r), str(red_l), str(body_split), str(reset), str(broke and dark and dark_r and red_l and reset)])
	remove_child(tc)
	tc.queue_free()
	if not (broke and dark and dark_r and red_l and reset):
		return "taillight: broke=%s dark=%s dark_r=%s red_l=%s reset=%s" % [str(broke), str(dark), str(dark_r), str(red_l), str(reset)]
	return ""

## 12-31 (owner: «موقع تصادف بازی ی لگ میده»): a crash must stay cheap on the main thread.
## - the loading screen prewarms the crash sounds, damage materials/textures and the whole crash
##   emitter pool (no node, texture or material is made on an impact frame);
## - no hard hit-stop: Engine.time_scale stays 1.0 right after a heavy hit;
## - the body mesh is rebuilt at most ONCE per hit frame: a rear hit (tail lamp split + dent),
##   a hard front hit (dent + sparks/glass), and the stage-2 frame (windscreen split + headlight
##   split + dent) are one rebuild each, never one per operation.
func _crashperf_test() -> String:
	var pre_sfx := true
	for n in ["crash_light", "crash_medium", "crash_heavy", "skid_1"]:
		pre_sfx = pre_sfx and Sfx._cache.has("v3:" + n)
	var pre_fx: bool = CarFx.is_warm() and CarFx.created >= CarFx.POOL * 3
	var pre_dmg: bool = Car._smoke_mesh != null and Car._scratch != null and Car._paint_shader != null
	var c := Car.new()
	add_child(c)
	c.setup("tara", Color(0.9, 0.9, 0.9), false)
	c.mode = Car.Mode.PARKED
	c.global_transform = Transform3D(Basis(), Vector3(Car.focus.x, 0.0, Car.focus.z) + Vector3(0.0, 0.0, 22.0))
	var fx0: int = CarFx.created
	# 1) rear corner hit 8 m/s: tail lamp split, dent, sparks + dust
	var r0: int = CarDamage.rebuilds
	var t0 := Time.get_ticks_usec()
	c.take_hit(8.0, c.global_transform * Vector3(c.half_w * 0.6, 0.8, c.half_l))
	var rear_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var rear_rb: int = CarDamage.rebuilds - r0
	var rear_ok: bool = c.tail_broken == 1 and c.dents > 0 and rear_rb <= 1 and Engine.time_scale == 1.0
	# 2) hard front hit 14 m/s: dent + sparks + dust + glass
	r0 = CarDamage.rebuilds
	t0 = Time.get_ticks_usec()
	c.take_hit(14.0, c.global_transform * Vector3(0.0, 0.7, -c.half_l))
	var front_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var front_rb: int = CarDamage.rebuilds - r0
	var front_ok: bool = front_rb <= 1 and Engine.time_scale == 1.0 and c._smoke != null
	# 3) the stage-2 frame: windscreen split + headlight split + dent in one go, one rebuild
	r0 = CarDamage.rebuilds
	t0 = Time.get_ticks_usec()
	c.take_hit(14.0, c.global_transform * Vector3(0.0, 0.7, -c.half_l))
	var glass_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var glass_rb: int = CarDamage.rebuilds - r0
	var glass_ok: bool = c.damage_level >= 2 and c.cracked > 0 and c.lamp_broken > 0 and glass_rb <= 1 and Engine.time_scale == 1.0
	# 4) repeat hits on the same car: never more than one rebuild, never a new emitter
	var worst_ms := 0.0
	var worst_rb := 0
	for k in 6:
		r0 = CarDamage.rebuilds
		t0 = Time.get_ticks_usec()
		c.take_hit(9.0, c.global_transform * Vector3(c.half_w * 0.5, 0.7, c.half_l))
		worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t0) / 1000.0)
		worst_rb = maxi(worst_rb, CarDamage.rebuilds - r0)
		await get_tree().process_frame
	var no_new_fx: bool = CarFx.created == fx0
	# 5) guardrail tick: the pooled burst + light tick builds nothing and makes no freeze
	r0 = CarDamage.rebuilds
	t0 = Time.get_ticks_usec()
	CarFx.burst(c.get_parent(), c.global_position + Vector3(1.0, 0.5, 0.0), c.global_position, 5.0)
	c._impact_sound(5.0)
	var rail_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var rail_ok: bool = CarFx.created == fx0 and CarDamage.rebuilds == r0 and Engine.time_scale == 1.0
	var anim_spark := false
	for e in CarFx._pool.get("spark", []):
		if e is CarFx.SparkBurst and (e as CarFx.SparkBurst).active:
			anim_spark = (e as CarFx.SparkBurst).is_processing()
	var ok: bool = pre_sfx and pre_fx and pre_dmg and rear_ok and front_ok and glass_ok and worst_rb <= 1 and no_new_fx \
		and rail_ok and anim_spark and Engine.time_scale == 1.0 \
		and rear_ms < 50.0 and front_ms < 50.0 and glass_ms < 50.0 and worst_ms < 30.0 and rail_ms < 15.0
	print("SMOKE CRASHPERF prewarm(sfx=%s fx=%s dmg=%s) rear_ms=%.1f front_ms=%.1f glass_ms=%.1f repeat_ms=%.1f rail_ms=%.1f rebuilds=%d/%d/%d worst_rb=%d fx_new=%d ts=%.2f spark_anim=%s tail=%d cracked=%d lamp=%d stage=%d ok=%s" % [
		str(pre_sfx), str(pre_fx), str(pre_dmg), rear_ms, front_ms, glass_ms, worst_ms, rail_ms,
		rear_rb, front_rb, glass_rb, worst_rb, CarFx.created - fx0, Engine.time_scale, str(anim_spark),
		c.tail_broken, c.cracked, c.lamp_broken, c.damage_level, str(ok)])
	c.repair()
	remove_child(c)
	c.queue_free()
	if not ok:
		return "crash perf: prewarm=%s/%s/%s rear=%s front=%s glass=%s worst_rb=%d new_fx=%d spark=%s ms=%.1f/%.1f/%.1f/%.1f/%.1f" % [
			str(pre_sfx), str(pre_fx), str(pre_dmg), str(rear_ok), str(front_ok), str(glass_ok), worst_rb,
			CarFx.created - fx0, str(anim_spark), rear_ms, front_ms, glass_ms, worst_ms, rail_ms]
	return ""

func _road_detail_test() -> String:
	var p := Vector3(123.4, 0, -56.7)
	var stable := Streamer.hash01(p, 2) == Streamer.hash01(p, 2) and Streamer.decal_plan(p) == Streamer.decal_plan(p)
	var w := Streamer.worn(Streamer.PAINT_WHITE, p)
	var wear_ok := w.r <= Streamer.PAINT_WHITE.r + 0.001 and w.r >= Streamer.PAINT_WHITE.lerp(Streamer.ASPHALT_TONE, Streamer.WEAR_MAX).r - 0.001
	var patches := 0
	var holes := 0
	for i in 2000:
		var pl := Streamer.decal_plan(Vector3(i * 7.3, 0, i * -3.1))
		if not pl.is_empty():
			if pl[0] == "patch":
				patches += 1
			else:
				holes += 1
	var share_ok := patches > 200 and patches < 550 and holes > 60 and holes < 350
	print("SMOKE ROADDETAIL stable=%s wear_ok=%s patches=%d manholes=%d of 2000 pieces, built in tiles=%d" % [stable, wear_ok, patches, holes, Streamer.decals_built])
	var rd_err := _road_divider_test()
	if rd_err != "":
		return rd_err
	var gr_err: String = await _guardrail_test()
	if gr_err != "":
		return gr_err
	print("SMOKE DECKS built=%d top=%.1f m tunnel_signs=%d walls=%d piers=%d moved=%d skipped=%d on_road=%d top_segs=%d (roads stage 4a/4d/4f, info)" % [Streamer.decks_built, Streamer.deck_top, Streamer.tunnel_signs_built, Streamer.deck_walls_built, Streamer.piers_built, Streamer.piers_moved, Streamer.piers_skipped, Streamer.piers_on_road, Streamer.deck_top_segs])
	# 12-31 (owner: the mid-street ramps and twisted bridge ramps are gone for good): the loaded world
	# builds NO elevated road decks (gate Streamer.ROAD_DECKS off); the ground roads stay flat
	var nodecks_ok: bool = not Streamer.ROAD_DECKS and Streamer.decks_built == 0 and Streamer.deck_walls_built == 0 and Streamer.deck_top_segs == 0 and Streamer.deck_segs.is_empty() and Streamer.deck_any.is_empty()
	print("SMOKE NODECKS road_decks=%s built=%d walls=%d top_segs=%d segs=%d ok=%s" % [str(Streamer.ROAD_DECKS), Streamer.decks_built, Streamer.deck_walls_built, Streamer.deck_top_segs, Streamer.deck_segs.size(), str(nodecks_ok)])
	if not nodecks_ok:
		return "road decks: enabled=%s built=%d walls=%d top_segs=%d segs=%d" % [str(Streamer.ROAD_DECKS), Streamer.decks_built, Streamer.deck_walls_built, Streamer.deck_top_segs, Streamer.deck_segs.size()]
	# roads stage 4g (12-30 ramp report): the parapet and the slab live in one mitred ribbon per deck: no gap
	# at bends, parapet gone at the foot, underside on the ground on a low ramp and a 1 m slab at 6 m
	var dp := Streamer._deck_path([0, 8.0, [0.0, 0.0, 0.0, 10.0, 0.0, 0.0, 10.0, 0.0, 10.0]])
	var dpts: Array = dp["pts"]
	var dside: Array = dp["side"]
	var j1: Vector3 = dpts[1] + dside[1] * 4.0
	var jog_a: Vector3 = dpts[1] + dside[0] * 4.0     # where the previous straight segment's wall ended
	var gap_old: float = Vector2(j1.x - jog_a.x, j1.z - jog_a.z).length()
	var deck_geom_ok: bool = dp["hw"] == 4.0 and dpts.size() == 3 and dside.size() == 3 \
		and absf(Streamer.deck_parapet(0.0)) < 0.0001 and absf(Streamer.deck_parapet(6.0) - Streamer.DECK_WALL) < 0.0001 \
		and absf(Streamer.deck_bottom(0.0)) < 0.0001 and absf(Streamer.deck_bottom(2.0)) < 0.0001 \
		and absf(Streamer.deck_bottom(6.0) - (6.0 - Streamer.DECK_SLAB)) < 0.001 \
		and absf(dside[0].length() - 1.0) < 0.001 and absf(dside[2].length() - 1.0) < 0.001 and gap_old > 0.5
	print("SMOKE DECKGEOM old_join_gap=%.2f parapet0=%.2f bottom0=%.2f bottom6=%.1f ok=%s" % [gap_old, Streamer.deck_parapet(0.0), Streamer.deck_bottom(0.0), Streamer.deck_bottom(6.0), deck_geom_ok])
	# roads stage 4b: a car gets on a deck at the ramp's foot heading along it, rides it up, and a car on
	# the road below or crossing the foot stays on the ground
	Streamer._deck_add("_test", Streamer._deck_cells([[0, 10.0, [5000.0, 0.0, 5000.0, 5000.0, 6.0, 4925.0]]]))
	var foot: float = Streamer.deck_y(Vector3(5000, 0, 4999), Vector3(0, 0, -1), 0.0)
	var up_y: float = Streamer.deck_y(Vector3(5000, 2.8, 4962.5), Vector3(0, 0, -1), 2.8)
	var below: float = Streamer.deck_y(Vector3(5000, 0, 4962.5), Vector3(0, 0, -1), 0.0)
	var cross: float = Streamer.deck_y(Vector3(5000, 0, 4999), Vector3(1, 0, 0), 0.0)
	var aside: float = Streamer.deck_y(Vector3(5008, 2.8, 4962.5), Vector3(0, 0, -1), 2.8)
	var under_ok: bool = Streamer.under_deck(Vector3(5000, 0, 4940)) and not Streamer.under_deck(Vector3(5000, 0, 4998)) and not Streamer.under_deck(Vector3(5020, 0, 4940))
	Streamer._deck_add("_test", {})
	var drop_ok := not Streamer.deck_any.has(Vector2i(156, 154))
	var ride_ok := foot >= 0.0 and foot < 0.2 and absf(up_y - 3.0) < 0.05 and below < 0.0 and cross < 0.0 and aside < 0.0 and drop_ok and under_ok
	print("SMOKE DECKRIDE under=%s" % under_ok)
	print("SMOKE DECKRIDE foot=%.2f up=%.2f below=%.1f cross=%.1f aside=%.1f ok=%s" % [foot, up_y, below, cross, aside, ride_ok])
	if not ride_ok or not deck_geom_ok:
		return "deck ride"
	if not (stable and wear_ok and share_ok and Streamer.decals_built > 0):
		return "road detail"
	return ""

## E5 -> H3: selective ETC2 (owner, stage H). Asphalt and sidewalk are ETC2 with mipmaps at their full
## 1024 px; the facade and structure textures of the square (facades, brick, travertine, plaster) are ETC2
## with mipmaps capped at H3_FACADE_PX; every other texture keeps the project default (lossy WebP), which
## is what kept the APK small after E5 (ETC2 everywhere: 141.3 MB, run 336). Normal maps stay RGB.
const H3_GROUND := ["res://assets/tex/muse_asphalt_diff.jpg", "res://assets/tex/muse_asphalt_nor.jpg", "res://assets/tex/muse_sidewalk_diff.jpg", "res://assets/tex/muse_sidewalk_nor.jpg"]
const H3_FACADE := ["res://assets/tex/facade_0.jpg", "res://assets/tex/facade_1.jpg", "res://assets/tex/facade_2.jpg", "res://assets/tex/facade_3.jpg",
	"res://assets/tex/muse_brick_diff.jpg", "res://assets/tex/muse_brick_nor.jpg", "res://assets/tex/muse_travertine_diff.jpg", "res://assets/tex/muse_travertine_nor.jpg",
	"res://assets/tex/grey_plaster_diff.jpg", "res://assets/tex/grey_plaster_nor.jpg"]
const H3_FACADE_PX := 512
const H3_DEFAULT_KEPT := ["res://assets/tex/muse_grass_diff.jpg", "res://assets/tex/chenar_bark.jpg"]
func _tex_import_test() -> String:
	var bad: Array = []
	var etc2 := 0
	for f in H3_GROUND + H3_FACADE:
		var cf := ConfigFile.new()
		if cf.load(f + ".import") != OK:
			bad.append(f.get_file() + ":no import")
			continue
		var want_px := 0 if H3_GROUND.has(f) else H3_FACADE_PX
		if int(cf.get_value("params", "compress/mode", -1)) != 2 or not bool(cf.get_value("params", "mipmaps/generate", false)) \
				or int(cf.get_value("params", "process/size_limit", -1)) != want_px:
			bad.append(f.get_file())
		if str(cf.get_value("deps", "dest_files", [])).contains(".etc2.ctex"):
			etc2 += 1
	var kept := 0
	for f in H3_DEFAULT_KEPT:
		var cf := ConfigFile.new()
		if cf.load(f + ".import") == OK and int(cf.get_value("params", "compress/mode", -1)) == 1:
			kept += 1
	print("SMOKE TEXIMPORT etc2_selected=%d of %d (ground 1024, facade cap %d) imported_etc2=%d default_webp_kept=%d of %d bad=%s mem=%s" % [
		H3_GROUND.size() + H3_FACADE.size() - bad.size(), H3_GROUND.size() + H3_FACADE.size(), H3_FACADE_PX, etc2, kept, H3_DEFAULT_KEPT.size(), bad, TouchUI.mem_text()])
	if not bad.is_empty() or etc2 < H3_GROUND.size() + H3_FACADE.size() or kept < H3_DEFAULT_KEPT.size():
		return "H3 selective ETC2 import"
	if not TouchUI.mem_text().begins_with("RAM ") or not TouchUI.mem_text().contains("VRAM"):
		return "H3 memory on the stats line"
	return ""

## B3: a long road segment is cut into pieces of at most Streamer.ROAD_PIECE_M; the original points are
## kept, in order, and only they get a round cap (flag 0).
func _road_piece_test() -> String:
	var j := {}
	streamer._road_pieces(j, [0.0, 0.0, 100.0, 0.0, 100.0, 10.0])
	var pp: PackedFloat32Array = j["piece_pts"]
	var ins: PackedByteArray = j["piece_ins"]
	var longest := 0.0
	for i in range(1, pp.size() / 2):
		longest = maxf(longest, Vector2(pp[i * 2 - 2], pp[i * 2 - 1]).distance_to(Vector2(pp[i * 2], pp[i * 2 + 1])))
	var originals := 0
	for f in ins:
		if f == 0:
			originals += 1
	print("SMOKE ROADPIECE points=%d originals=%d longest=%.1f m (max %.0f)" % [pp.size() / 2, originals, longest, Streamer.ROAD_PIECE_M])
	if originals != 3 or longest > Streamer.ROAD_PIECE_M + 0.01 or ins[0] != 0 or ins[ins.size() - 1] != 0 or pp.size() / 2 != 3 + (ceili(99.5 / Streamer.ROAD_PIECE_M) - 1) + (ceili(9.5 / Streamer.ROAD_PIECE_M) - 1):   # 9 at 16 m, 16 at 8 m
		return "roadpiece: long segments not cut"
	return ""

## A5: the launcher icon is a 192 px PNG made from icon.svg and the Android preset points at it.
func _icon_test() -> String:
	var cf := ConfigFile.new()
	var path := ""
	if cf.load("res://export_presets.cfg") == OK:
		path = String(cf.get_value("preset.0.options", "launcher_icons/main_192x192", ""))
	var img := Image.load_from_file(path) if path != "" and FileAccess.file_exists(path) else null
	var sz := img.get_size() if img else Vector2i.ZERO
	print("SMOKE ICON path=%s size=%s" % [path, sz])
	if sz != Vector2i(192, 192):
		return "icon: launcher icon missing or not 192x192"
	return ""

## A3: Godot's file log stays on in debug builds (the boot trace reads it after a crash) and is off in
## release exports (the ".release" feature-tag override in project.godot).
func _filelog_test() -> String:
	var key := "debug/file_logging/enable_file_logging"
	var dbg: bool = ProjectSettings.get_setting(key, false)
	var has_rel := ProjectSettings.has_setting(key + ".release")
	var rel: bool = ProjectSettings.get_setting(key + ".release", true)
	print("SMOKE FILELOG debug=%s release_override=%s release=%s" % [dbg, has_rel, rel])
	if not dbg or not has_rel or rel:
		return "filelog: file logging must be on in debug and off in release"
	return ""

## A2: back opens the pause menu (time stopped), again shows the exit hint, a third press soon after
## asks to quit; closing the menu resumes. The quit itself is not run here.
func _backbtn_test() -> String:
	var setting: bool = ProjectSettings.get_setting("application/config/quit_on_go_back", true)
	var a1 := ui.back_pressed()
	var paused := Engine.time_scale == 0.0 and ui.pause_box.visible and not ui.settings_box.visible
	var a2 := ui.back_pressed()
	var hint := ui.back_hint.visible and ui.back_hint.is_visible_in_tree()
	var a3 := ui.back_pressed()
	# F3: the separate pause menu: settings and garage come back to it, still paused; «ادامه» resumes
	ui._pause_open("settings")
	var in_settings := ui.settings_box.visible and not ui.pause_box.visible and Engine.time_scale == 0.0
	var a4 := ui.back_pressed()
	var back_to_pause := a4 == "settings" and ui.pause_box.visible and not ui.settings_box.visible and Engine.time_scale == 0.0
	ui._pause_open("garage")
	var garage_open := ui.settings_box.visible and ui.garage_box.get_child_count() > 0
	ui.show_settings(false)
	var q0 := quit_presses
	ui._pause_open("exit")
	var exit_ok := quit_presses == q0 + 1
	var buttons_ok := ui.pause_box.find_child("Pause_resume", true, false) != null and ui.pause_box.find_child("Pause_garage", true, false) != null \
		and ui.pause_box.find_child("Pause_settings", true, false) != null and ui.pause_box.find_child("Pause_exit", true, false) != null
	ui._pause_open("resume")
	var resumed := Engine.time_scale == 1.0 and not ui.settings_box.visible and not ui.pause_box.visible
	print("SMOKE BACKBTN quit_on_go_back=%s first=%s paused=%s second=%s hint=%s third=%s resumed=%s" % [setting, a1, paused, a2, hint, a3, resumed])
	print("SMOKE PAUSEMENU buttons=%s settings_paused=%s back_returns=%s garage=%s exit=%s" % [buttons_ok, in_settings, back_to_pause, garage_open, exit_ok])
	if setting or a1 != "pause" or not paused or a2 != "exit_prompt" or not hint or a3 != "quit" or not resumed:
		return "backbtn: back button flow"
	if not (buttons_ok and in_settings and back_to_pause and garage_open and exit_ok):
		return "pause menu"
	return ""

## A1: a good save leaves a .bak; a broken save goes to .bad and the game comes back from the .bak.
func _savesafe_test() -> String:
	var path := "user://sayeh_savesafe_test.json"
	for e in ["", ".bak", ".bad", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + e))
	Progress.reset()
	Progress.money = 1234
	Progress.save(path)
	Progress.money = 4321
	Progress.save(path)       # the 1234 game is now the .bak
	var bak := FileAccess.file_exists(path + ".bak")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{\"version\": 1, \"mon")   # a cut-off write
	f.close()
	var ok := Progress.load_game(path)
	var bad := FileAccess.file_exists(path + ".bad")
	var restored := Progress.last_load == "restored" and Progress.money == 1234
	# the next save after the restore writes a good file again, and an old save without new fields loads
	Progress.save(path)
	var again := Progress.load_game(path) and Progress.last_load == "ok"
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "money": 77, "rep": 40}))
	f.close()
	var old_ok := Progress.load_game(path) and Progress.money == 77 and Progress.rep == 40
	print("SMOKE SAVESAFE bak=%s bad=%s restored=%s ok=%s again=%s old_save=%s" % [bak, bad, restored, ok, again, old_ok])
	for e in ["", ".bak", ".bad", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + e))
	if not (bak and bad and restored and ok and again and old_ok):
		return "savesafe: backup/restore failed"
	return ""

## Phase 10aq: the stop-line test (red crosses, green does not), a red light during a job (reputation,
## bonus gone) and the clean-driving bonus. Returns "" when it passes.
func _smoke_clean_driving(c: Car) -> String:
	var astar: AStar3D = ui.map.astar
	var line_ok := false
	var red_hit := false
	var green_hit := true
	for ji in TrafficLights.centers.size():
		var lines: Array = TrafficLights._stop_lines(ji, astar)
		if lines.is_empty():
			continue
		var sp: Vector2 = lines[0][0]
		var dir: Vector2 = lines[0][1]
		var phase: int = lines[0][2]
		var a := Vector3(sp.x - dir.x * 2.0, 0, sp.y - dir.y * 2.0)
		var b := Vector3(sp.x + dir.x * 2.0, 0, sp.y + dir.y * 2.0)
		var keep := TrafficLights.clock
		TrafficLights.clock = fposmod(16.5 - TrafficLights.offsets[ji] + phase * TrafficLights.HALF, TrafficLights.CYCLE)
		red_hit = TrafficLights.crossed_red(a, b, astar)
		TrafficLights.clock = fposmod(0.5 - TrafficLights.offsets[ji] + phase * TrafficLights.HALF, TrafficLights.CYCLE)
		green_hit = TrafficLights.crossed_red(a, b, astar)
		TrafficLights.clock = keep
		line_ok = true
		break
	var idx := -1
	for i in Missions.DEFS.size():
		if Missions.DEFS[i]["id"] == "courier":
			idx = i
	if idx < 0 or player.car == null:
		return "clean driving: no courier job or no car"
	missions.begin(idx)
	var rep0: int = Progress.rep
	missions.red_light()
	var reds := missions.reds
	var rep_lost := rep0 - int(Progress.rep)
	var red_clean := missions.clean
	missions.fail("smoke")
	missions.begin(idx)
	missions._drove = true
	missions.clean = true
	var m0 := Progress.money
	missions.succeed("")
	var want := maxi(Missions.CLEAN_MIN, int(int(Missions.DEFS[idx]["reward"]) * Missions.CLEAN_SHARE))
	print("CLEANDRIVE stop line red %s green %s; red light during a job: reps %d, reputation -%d, clean %s; clean bonus +%d (want %d), paid %d" % [
		red_hit, green_hit, reds, rep_lost, red_clean, missions.clean_paid, want, Progress.money - m0])
	missions.open()
	if not line_ok or not red_hit or green_hit:
		return "clean driving: stop line red %s green %s" % [red_hit, green_hit]
	if red_clean or (rep_lost != Missions.RED_REP and rep0 > 0):
		return "clean driving: red light kept the bonus or reputation (-%d)" % rep_lost
	if missions.clean_paid != want:
		return "clean driving: bonus %d, want %d" % [missions.clean_paid, want]
	return ""

func _smoke() -> void:
	smoke_t0 = Time.get_ticks_msec()
	await _wait(5)
	_start()
	assert(phase == Phase.GOTO)
	var map_err := await _map_test()
	if map_err != "":
		push_error("SMOKE FAIL: " + map_err)
		get_tree().quit(1)
		return
	var align_err := _map_align_test()
	if align_err != "":
		push_error("SMOKE FAIL: " + align_err)
		get_tree().quit(1)
		return
	var fullmap_err := await _fullmap_ui_test()
	if fullmap_err != "":
		push_error("SMOKE FAIL: " + fullmap_err)
		get_tree().quit(1)
		return
	player.global_position = marker.global_position
	await _wait(3)
	if phase != Phase.FIND:
		push_error("SMOKE FAIL: marker")
		get_tree().quit(1)
		return
	player.global_position = suspect.global_position + Vector3(0, 0, 3)
	focus_npc = suspect
	_on_button("action")
	if phase != Phase.CHASE:
		push_error("SMOKE FAIL: identify")
		get_tree().quit(1)
		return
	suspect.stun(5.0)
	player.global_position = suspect.global_position + Vector3(0.5, 0, 0.5)
	await _wait(2)
	_on_button("action")
	if phase != Phase.DONE:
		push_error("SMOKE FAIL: recover (was arrest)")
		get_tree().quit(1)
		return
	# run the pedestrian test while the mission is still on, so a run-over must fail it
	phase = Phase.GOTO
	var ped_err: String = await _pedestrian_test()
	if ped_err != "" or phase != Phase.FAILED:
		push_error("SMOKE FAIL: " + (ped_err if ped_err != "" else "run-over did not fail the mission"))
		get_tree().quit(1)
		return
	player.global_position = cars[0].global_position + Vector3(2, 0, 0)
	await _wait(2)
	_on_button("car")
	# v9: getting in is animated (walk to the door, sit down): no car yet, no jump
	var p_in := player.global_position
	var max_step := 0.0
	var steps := 0
	var through := 0
	while player.busy > 0.0 and steps < 600:
		await get_tree().physics_frame
		max_step = maxf(max_step, player.global_position.distance_to(p_in))
		p_in = player.global_position
		through += player.through_body(cars[0])
		steps += 1
	print("ENTER: %d frames to get in, largest jump between frames %.2f m, joints through the shell %d" % [steps, max_step, through])
	# Phase 10bf: getting in about 0.7 s (owner: as fast as getting out, no long sit-down), at most 0.9 s here
	print("ENTER TIME: %.2f s (%d frames)" % [steps / float(Engine.physics_ticks_per_second), steps])
	if steps > int(0.9 * Engine.physics_ticks_per_second):
		push_error("SMOKE FAIL: getting in took %d frames (about 0.7 s wanted)" % steps)
		get_tree().quit(1)
		return
	# H2: the frame limits were set at 60 ticks; per tick a step is twice as long at 30 (drawn interpolated)
	var tk := Engine.physics_ticks_per_second / 60.0
	if player.car == null or steps < int(24 * tk) or max_step > 0.3 / tk or through > 0:
		push_error("SMOKE FAIL: car (frames %d, step %.2f m, through %d)" % [steps, max_step, through])
		get_tree().quit(1)
		return
	_on_button("horn")
	_on_button("cam")
	if not player.cam_inside:
		push_error("SMOKE FAIL: in-car camera")
		get_tree().quit(1)
		return
	for i in 60:
		cars[0].drive(1.0, 0.6, 1.0 / 60.0)
		await get_tree().physics_frame
	var sp := cars[0].speed
	if player.car == cars[0] and not missions.active():   # C1: repair bay and the run-over fine
		var eco_err := _repair_test(cars[0])
		if eco_err == "":
			eco_err = _garage_test()   # C2
		if eco_err == "":
			eco_err = _tutor_test()   # C3
		if eco_err == "":
			eco_err = _tilt_test()   # D1
		if eco_err == "":
			eco_err = _quality_table_test()   # D2
		if eco_err == "":
			eco_err = _grade_test()   # E1
		if eco_err == "":
			eco_err = _ao_test()   # E3
		if eco_err == "":
			eco_err = await _road_detail_test()   # E4
		if eco_err == "":
			eco_err = _tyre_test()   # 12-30: white tyres / huge car pictures; 12-31: Xantia wheel size
		if eco_err == "":
			eco_err = _plates_test()   # 12-31: front and rear plates on every car
		if eco_err == "":
			eco_err = _car206_test()   # 12-31: 206 translucent glass, smooth roof, interior
		if eco_err == "":
			eco_err = _squares_test()   # 12-31: roundabout islands / Enghelab dome
		if eco_err == "":
			eco_err = _taillight_test()   # 12-31: rear lamp breaks on a rear hit and resets on repair
		if eco_err == "":
			eco_err = _tex_import_test()   # E5 (reverted: now checks the APK-size-safe lossy import)
		if eco_err != "":
			push_error("SMOKE FAIL: " + eco_err)
			get_tree().quit(1)
			return
	else:
		push_error("SMOKE FAIL: repair test needs Arash driving with no job (car=%s job=%s)" % [player.car, missions.active()])
		get_tree().quit(1)
		return
	_on_button("cam")
	_on_button("car")
	var steps_out := 0
	var through_out := 0
	while player.busy > 0.0 and steps_out < 600:
		await get_tree().physics_frame
		through_out += player.through_body(cars[0])
		steps_out += 1
	print("EXIT: %d frames to get out, on foot at %.1f m from the car, joints through the shell %d" % [steps_out, player.global_position.distance_to(cars[0].global_position), through_out])
	if player.car != null or steps_out < int(30 * Engine.physics_ticks_per_second / 60.0) or not player.body.visible or through_out > 0:
		push_error("SMOKE FAIL: getting out")
		get_tree().quit(1)
		return
	# Phase 10am: standing on the ground once out: the seated pose is gone (weights zero, thighs hang
	# below the hips) and the feet are within 5 cm of the ground, right away and a few frames later
	var fr0 := player.feet_report()
	for i in 6:
		await get_tree().physics_frame
	var fr1 := player.feet_report()
	print("EXIT FEET: %.2f s, at once root %.3f m toe %.3f m sit %.2f hip-knee %.2f; after 6 frames root %.3f m toe %.3f m sit %.2f air %.2f hip-knee %.2f floor %s" % [
		steps_out / float(Engine.physics_ticks_per_second), fr0["root_gap"], fr0["toe_gap"], fr0["sit_w"], fr0["hip_over_knee"],
		fr1["root_gap"], fr1["toe_gap"], fr1["sit_w"], fr1["air_w"], fr1["hip_over_knee"], fr1["on_floor"]])
	for fr: Dictionary in [fr0, fr1]:
		if fr["sit_w"] > 0.0 or fr["lean_w"] > 0.0 or fr["air_w"] > 0.01 or fr["hip_over_knee"] < 0.3 \
				or absf(fr["root_gap"]) > 0.05 or (fr == fr1 and absf(fr["toe_gap"]) > 0.05):
			push_error("SMOKE FAIL: getting out left Arash seated or off the ground %s" % [fr])
			get_tree().quit(1)
			return
	# B4: once out, the seated pose and any sit clip are off, the feet are on the ground and both doors are shut
	var doors_shut := true
	for dn in ["DoorL", "DoorR"]:
		var dh := cars[0].visual.get_node_or_null(dn) as Node3D
		if dh and absf(dh.rotation.y) > 0.02:
			doors_shut = false
	var anim: String = String(player.body.player.current_animation) if player.body.ok else ""
	var sit_off: bool = fr1["sit_w"] == 0.0 and fr1["lean_w"] == 0.0 and not ("sit" in anim.to_lower())
	print("SMOKE EXITCAR sit_off=%s anim=%s toe_gap=%.3f m doors_shut=%s busy=%.1f" % [sit_off, anim, fr1["toe_gap"], doors_shut, player.busy])
	if not sit_off or absf(fr1["toe_gap"]) >= 0.05 or not doors_shut or player.busy > 0.0:
		push_error("SMOKE FAIL: EXITCAR")
		get_tree().quit(1)
		return
	if steps_out > int(1.0 * Engine.physics_ticks_per_second):
		push_error("SMOKE FAIL: getting out took %d frames (about 0.6 s wanted)" % steps_out)
		get_tree().quit(1)
		return
	var side_err: String = await _passenger_door_test()
	if side_err != "":
		push_error("SMOKE FAIL: " + side_err)
		get_tree().quit(1)
		return
	var eng_err := _engine_test()
	if eng_err != "":
		push_error("SMOKE FAIL: " + eng_err)
		get_tree().quit(1)
		return
	var drive_err := _drive_test()
	if drive_err != "":
		push_error("SMOKE FAIL: " + drive_err)
		get_tree().quit(1)
		return
	var crash_err: String = await _crash_test()
	if crash_err == "":
		crash_err = await _crash_stay_test()
	if crash_err == "":
		crash_err = await _queue_test()
	if crash_err != "":
		push_error("SMOKE FAIL: " + crash_err)
		get_tree().quit(1)
		return
	var cperf_err := await _crashperf_test()
	if cperf_err != "":
		push_error("SMOKE FAIL: " + cperf_err)
		get_tree().quit(1)
		return
	var roll_err := _rollover_test()
	if roll_err != "":
		push_error("SMOKE FAIL: " + roll_err)
		get_tree().quit(1)
		return
	var steer_err := _steer_test()
	if steer_err != "":
		push_error("SMOKE FAIL: " + steer_err)
		get_tree().quit(1)
		return
	var reset_err: String = await _reset_test()
	if reset_err != "":
		push_error("SMOKE FAIL: " + reset_err)
		get_tree().quit(1)
		return
	var g3_err: String = await _gate3_test()
	if g3_err != "":
		push_error("SMOKE FAIL: " + g3_err)
		get_tree().quit(1)
		return
	var gb_err: String = await _gate_b_test()
	if gb_err != "":
		push_error("SMOKE FAIL: " + gb_err)
		get_tree().quit(1)
		return
	var jw_err: String = await _jawa_test()
	if jw_err != "":
		push_error("SMOKE FAIL: " + jw_err)
		get_tree().quit(1)
		return
	var people_ok := player.body.ok
	for n in npcs:
		people_ok = people_ok and n.body.ok
	if not people_ok or suspect.body.cap == null:
		push_error("SMOKE FAIL: rigged people did not load")
		get_tree().quit(1)
		return
	var nc_err := _new_cars_test()
	if nc_err == "":
		nc_err = _parked_lamps_test()
	if nc_err == "":
		nc_err = _street_swap_test()
	if nc_err == "":
		nc_err = _park_overlap_test()
	if nc_err == "":
		nc_err = _engine_off_test()
	if nc_err == "":
		nc_err = await _extra_cars_test()
	if nc_err == "":
		nc_err = await _borrow_test()   # task 12
	if nc_err == "":
		nc_err = await _lights_test()   # task 11
	if nc_err != "":
		push_error("SMOKE FAIL: " + nc_err)
		get_tree().quit(1)
		return
	# Phase 10o: graphics levels (low -> no sun shadow, no MSAA; back to automatic = high)
	var dn_paused := day_night.paused
	day_night.hour = 12.0
	apply_quality(1)
	var low_ok := not _sun_ref.shadow_enabled and get_viewport().msaa_3d == Viewport.MSAA_DISABLED and get_viewport().mesh_lod_threshold == 4.0 and street_active <= STREET_CARS_LOW and is_equal_approx(streamer.range_scale, 0.7)
	print("SMOKE RANGE low scale %.2f, far pieces re-ranged %d, slowest tile walk %.2f ms" % [streamer.range_scale, streamer.scaled_nodes, streamer.range_walk_ms])
	if streamer.scaled_nodes == 0:
		low_ok = false
	apply_quality(2)
	var mid_ok := _sun_ref.shadow_enabled and _sun_ref.directional_shadow_max_distance == 50.0
	apply_quality(0)
	var high_ok := _sun_ref.shadow_enabled and _sun_ref.directional_shadow_max_distance == ShadowPolicy.SUN_SHADOW_M_HIGH and get_viewport().msaa_3d == Viewport.MSAA_2X
	print("SMOKE DENSITY rush=%.2f day=%.2f night=%.2f" % [density_at(8.0), density_at(13.0), density_at(3.0)])
	var a_rush := ambience_targets(8.0, 1.0)
	var a_quiet := ambience_targets(13.0, Streamer.QUIET)
	var a_night := ambience_targets(3.0, 1.0)
	print("SMOKE AMBIENCE street rush %.1f / quiet %.1f / night %.1f dB, bed rush %.1f / night %.1f dB, far horns so far %d" % [
		a_rush.x, a_quiet.x, a_night.x, a_rush.y, a_night.y, amb_horns])
	if not (a_rush.x > a_quiet.x and a_quiet.x > a_night.x - 4.0 and a_rush.y > a_night.y) or amb_bed == null or amb_bed.stream == null:
		print("SMOKE FAIL: ambience layers")
		get_tree().quit(1)
		return
	if streamer:   # Phase 10u: density by place
		var quiet := 0
		for k in 200:
			if streamer.busy_at(Vector3(_srng.randf_range(-1500, 1500), 0, _srng.randf_range(-1500, 1500))) < 1.0:
				quiet += 1
		print("SMOKE PLACE shop_cells=%d square=%.2f quiet_share=%d/200" % [streamer.shop_cells.size(), streamer.busy_at(Vector3(0, 0, 150)), quiet])
		if streamer.busy_at(Vector3(0, 0, 150)) < 1.0 or streamer.shop_cells.is_empty():
			print("SMOKE FAIL: place density")
			get_tree().quit(1)
			return
	var det := [detect_tier("Adreno (TM) 740"), detect_tier("Adreno (TM) 618"), detect_tier("Adreno (TM) 506"),
		detect_tier("Mali-G610 MC6"), detect_tier("Mali-G57 MC2"), detect_tier("Maleoon 910"), detect_tier("PowerVR Rogue GE8320")]
	print("SMOKE GPUTIER %s" % [det])
	var east := Music.stream("east") as AudioStreamPlaylist
	var east_ok := east != null and east.stream_count == Music.RADIO_TRACKS
	if east_ok:
		for i in Music.RADIO_TRACKS:
			east_ok = east_ok and east.get_list_stream(i) != null
	print("SMOKE RADIO east=%s" % east_ok)
	if not east_ok:
		push_error("SMOKE FAIL: radio east")
		get_tree().quit(1)
		return
	if det != [3, 2, 1, 2, 1, 2, 1]:
		push_error("SMOKE FAIL: gpu tier %s" % [det])
		get_tree().quit(1)
		return
	print("SMOKE QUALITY low=%s medium=%s auto_high=%s" % [low_ok, mid_ok, high_ok])
	day_night.paused = dn_paused
	if not (low_ok and mid_ok and high_ok):
		print("SMOKE FAIL: graphics levels")
		get_tree().quit(1)
		return
	# Phase 10be: top bar (avatar, level, coins, reputation) in the shared button mesh, map and pause buttons
	var tv := PackedVector2Array()
	var tc := PackedColorArray()
	ui._top_bar(tv, tc)
	Progress.changed = true
	ui._process_timed(0.0)
	var tb_ok: bool = tv.size() > 0 and tv.size() == tc.size() and ui.buttons.has("map") and ui.buttons.has("pause") and ui.level_lbl.text != ""
	print("SMOKE TOPBAR verts=%d level=%s coins=%s rep=%s ok=%s" % [tv.size(), ui.level_lbl.text, ui.wallet_lbl.text, ui.rep_lbl.text, tb_ok])
	if not tb_ok:
		print("SMOKE FAIL: top bar")
		get_tree().quit(1)
		return
	# B1: the five small HUD numbers are drawn by HudText (outlines then fills: 2 canvas draws) and the
	# Labels themselves are culled by the viewport's canvas_cull_mask. Headless draws nothing, so the draw
	# counts below are estimates from the structure (a Label with an outline = 2 texture switches).
	await _wait(3)
	var ht: HudText = ui.hud_text
	var culled := 0
	var shown := 0
	for l: Label in ht.labels:
		if l.visibility_layer == HudText.HIDDEN_LAYER:
			culled += 1
		if l.is_visible_in_tree() and l.text != "":
			shown += 1
	# review 2d: the objective, message and stats lines are drawn by HudText too, in two glyph groups
	# (Regular 20 for the numbers and the stats, Bold 26 for the objective and message)
	var obj_was: String = ui.objective.text
	var obj_vis: bool = ui.objective.visible
	var msg_was: String = ui.message.text
	var msg_vis: bool = ui.message.visible
	ui.objective.text = "گشت آزاد: به یکی از نشانه‌های آبی روی نقشه برو."
	ui.message.text = "راهنما: کنار یک ماشین یا موتور برو و «سوار» را بزن."
	# 12-31 deep audit (flaky smoke: a run where a job started and timed out left a 5 s say() timer
	# pending, it expired inside this check and cleared the message the test had just set: rich=2)
	msg_timer = 0.0
	ui.fps_lbl.text = "FPS 60\nline 2"
	var fps_was: bool = ui.fps_lbl.visible
	ui.fps_lbl.visible = true
	ui.objective.visible = true
	ui.message.visible = true
	await _wait(2)
	ht.refresh()
	await _wait(2)
	var rich_shown := 0
	for l: Label in ht.rich:
		if l.visibility_layer == HudText.HIDDEN_LAYER:
			culled += 1
		if l.is_visible_in_tree() and l.text != "":
			rich_shown += 1
	var groups := ht.groups()
	var masked := (get_viewport().canvas_cull_mask & HudText.HIDDEN_LAYER) == 0
	print("SMOKE HUDDRAW texts=%d rich=%d drawn=%d culled_labels=%d mask_ok=%s glyph_groups=%d est_text_draws=%d" % [shown, rich_shown, ht.drawn, culled, masked, groups, groups * 2])
	if rich_shown != 3:   # 12-31 deep audit: say which rich label is out (text length, visible)
		var rl := []
		for l: Label in ht.rich:
			rl.append("[%s len=%d vis=%s/%s]" % [l.name, l.text.length(), l.visible, l.is_visible_in_tree()])
		print("SMOKE HUDDRAW rich=%s msg_timer=%.2f mission_state=%d" % [" ".join(rl), msg_timer, missions.state])
	ui.fps_lbl.visible = fps_was
	ui.objective.text = obj_was
	ui.objective.visible = obj_vis
	ui.message.text = msg_was
	ui.message.visible = msg_vis
	if culled != 9 or not masked or ht.drawn != shown + rich_shown or shown < 4 or rich_shown != 3 or groups > 2:
		print("SMOKE FAIL: hud text")
		get_tree().quit(1)
		return
	# review 2c: the far LOD and the shadow body of every loaded car model are welded (vertex clustering)
	var cf_models := 0
	var cf_before := 0
	var cf_after := 0
	for e: Dictionary in CarModels._bodies.values():
		for key in ["far", "shadow"]:
			var fm = e.get(key)
			if fm is ArrayMesh and (fm as ArrayMesh).has_meta("tris_before"):
				cf_before += int((fm as ArrayMesh).get_meta("tris_before"))
				cf_after += CarModels.tri_count(fm)
		cf_models += 1
	var cf_ratio := float(cf_after) / maxf(float(cf_before), 1.0)
	print("SMOKE CARFAR models=%d tris_before=%d after=%d ratio=%.2f shadow_body_m=%.0f" % [cf_models, cf_before, cf_after, cf_ratio, CarModels.SHADOW_BODY_M])
	if cf_models == 0 or cf_before == 0 or cf_ratio > 0.8:
		print("SMOKE FAIL: car far LOD")
		get_tree().quit(1)
		return
	# review stage 3: feedback. Shake grows with the impact, walking eases in and out, "+money" pops up
	# in the HUD's Regular 20 glyph group (no new group).
	var sh_ok: bool = Player.shake_for(4.0) < 0.06 and Player.shake_for(12.0) < Player.shake_for(20.0) and Player.shake_for(40.0) <= 0.45
	var hv := Vector3.ZERO
	var t_walk := 0.0
	while hv.length() < Player.WALK - 0.01 and t_walk < 2.0:
		hv = Player.walk_step(hv, Vector3(Player.WALK, 0, 0), 1.0 / 60.0)
		t_walk += 1.0 / 60.0
	var t_stop := 0.0
	while hv.length() > 0.01 and t_stop < 2.0:
		hv = Player.walk_step(hv, Vector3.ZERO, 1.0 / 60.0)
		t_stop += 1.0 / 60.0
	var walk_ok := t_walk > 0.15 and t_walk < 0.6 and t_stop > 0.08 and t_stop < 0.4
	ui.pop_money(25)
	ui._process_timed(0.1)
	ht.refresh()
	await _wait(2)
	var pop_ok: bool = ui.money_pop.visible and ui.money_pop.text.begins_with("+") and ht.groups() <= 2
	ui._process_timed(2.0)
	var pop_gone: bool = not ui.money_pop.visible
	print("SMOKE FEEDBACK shake4=%.3f shake20=%.3f walk_in=%.2fs walk_out=%.2fs pop=%s pop_gone=%s groups=%d" % [Player.shake_for(4.0), Player.shake_for(20.0), t_walk, t_stop, pop_ok, pop_gone, ht.groups()])
	if not (sh_ok and walk_ok and pop_ok and pop_gone):
		print("SMOKE FAIL: feedback")
		get_tree().quit(1)
		return
	# review stage 4: daily reward streak and engine upgrades (on a copy of the progress, restored after)
	var keep_p: Dictionary = Progress.to_dict().duplicate(true)
	var d0 := Progress.today()
	Progress.flags.erase("daily_day")
	Progress.flags.erase("daily_streak")
	var r1: Array = Progress.claim_daily(d0)
	var r1b: Array = Progress.claim_daily(d0)
	var r2: Array = Progress.claim_daily(d0 + 1)
	var r3: Array = Progress.claim_daily(d0 + 3)
	var daily_ok: bool = r1 == [40, 1] and int(r1b[0]) == 0 and r2 == [60, 2] and r3 == [40, 1]
	Progress.flags["own_pride"] = true
	Progress.flags.erase("upg_pride")
	Progress.money = 100000
	var costs := []
	var ups := []
	for i in 4:
		costs.append(Progress.upgrade_cost("pride"))
		ups.append(Progress.upgrade_car("pride"))
	var up_ok: bool = ups == ["", "", "", "max"] and Progress.upgrade_level("pride") == 3 \
		and absf(Progress.tune_mult("pride") - 1.24) < 0.001 and costs[0] == 150 and costs[2] == 450 \
		and Progress.upgrade_car("tara") == "not_owned"
	var rows_up := 0
	for row in garage_rows():
		if String(row[0]).begins_with("up:"):
			rows_up += 1
	# garage polish: the upgrade row draws the level as three segments, all gold at the top level
	var seg_gold := -1
	var full_off := false
	if ui.garage_box:
		ui.refresh_garage()
		var ur := ui.garage_box.find_child("Upg_pride", false, false)
		if ur:
			seg_gold = 0
			for cr in ur.find_children("*", "ColorRect", true, false):
				if (cr as ColorRect).color == TouchUI.GOLD:
					seg_gold += 1
			var ub := ur.get_child(0) as Button
			full_off = ub != null and ub.disabled
	Progress.from_dict(keep_p)
	if ui.garage_box:
		ui.refresh_garage()
	print("SMOKE GARAGEUI upgrade_row_gold=%d full_disabled=%s" % [seg_gold, full_off])
	# review 2026-12-29: a failed save is reported (signal) and the pause menu has the stats copy button
	var fails0 := Progress.save_fails
	var bad_ok := not Progress.save("user://no_such_dir_xyz/s.json") and Progress.save_fails == fails0 + 1
	var cp_ok := (not OS.is_debug_build()) or (ui.pause_box != null and ui.pause_box.find_child("Pause_copy_stats", true, false) != null)
	# review 2026-12-29: a save from a newer version is never written over by this build
	var keep_n: Dictionary = Progress.to_dict().duplicate(true)
	var keep_ll := Progress.last_load
	var np := "user://smoke_newer_save.json"
	var nf := FileAccess.open(np, FileAccess.WRITE)
	nf.store_string(JSON.stringify({"version": Progress.VERSION + 5, "money": 777}))
	nf.close()
	var n_loaded := Progress.load_game(np)
	Progress.save(np)
	var n_text := FileAccess.get_file_as_string(np)
	var newer_kept := not n_loaded and n_text.contains("777") and FileAccess.file_exists(np + ".older_build")
	Progress.newer_path = ""
	Progress.from_dict(keep_n)
	Progress.last_load = keep_ll
	print("SMOKE SAVEWARN failed_reported=%s copy_button=%s stats_len=%d newer_kept=%s" % [bad_ok, cp_ok, ui.stats_text().length(), newer_kept])
	if not (bad_ok and cp_ok and newer_kept):
		print("SMOKE FAIL: save warning or stats copy")
		get_tree().quit(1)
		return
	print("SMOKE PROGRESS4 daily=%s upgrades=%s costs=%s garage_upgrade_rows=%d" % [daily_ok, up_ok, costs, rows_up])
	if ui.garage_box and not (seg_gold == Progress.UPG_MAX and full_off):
		print("SMOKE FAIL: garage upgrade row")
		get_tree().quit(1)
		return
	if not (daily_ok and up_ok and rows_up == 1):
		print("SMOKE FAIL: daily reward or upgrades")
		get_tree().quit(1)
		return
	# Phase 10an: compass and speedometer. West (heading +90 degrees) at 20 m/s must read W / 72 km/h,
	# and the whole of it is one mesh (one HUD draw call).
	var gg = ui.gauges
	gg.feed(PI * 0.5, 20.0, true, 0.5, true)   # 10bk: half energy, handbrake held (P)
	var g_ok: bool = roundi(gg.bearing) == 270 and roundi(gg.kmh) == 72 and gg.in_car and gg.parked and absf(gg.hp - 0.5) < 0.01
	var g_t0 := Time.get_ticks_usec()
	gg.build()
	var g_us := Time.get_ticks_usec() - g_t0
	var g_verts: int = gg._v.size()
	# F4: the gear box shows the manual gear for the speed, P with the handbrake, R in reverse
	var gears_ok: bool = gg.gear_for(0.0, false, false) == "1" and gg.gear_for(30.0, false, false) == "2" \
		and gg.gear_for(70.0, false, false) == "4" and gg.gear_for(150.0, false, false) == "5" \
		and gg.gear_for(50.0, false, true) == "P" and gg.gear_for(10.0, true, false) == "R"
	print("SMOKE GEARBOX ok=%s" % gears_ok)
	if not gears_ok:
		print("SMOKE FAIL: gear box")
		get_tree().quit(1)
		return
	print("SMOKE HUDGAUGES bearing=%d kmh=%d verts=%d build=%.2f ms ok=%s" % [roundi(gg.bearing), roundi(gg.kmh), g_verts, g_us / 1000.0, g_ok and g_verts > 0])
	# 10bf: the compass sits top centre, clear of the top bar, the minimap, the objective and the top-right buttons
	var vw: float = ui.root.get_viewport_rect().size.x
	var cr: Rect2 = gg.compass_rect()
	var right_btns := Rect2(vw - 248.0, 20.0, 228.0, 68.0)
	var obj_top: float = ui.objective.get_global_rect().position.y if ui.objective.size.y > 0.0 else 96.0
	var c_ok: bool = absf(cr.get_center().x - vw * 0.5) < 1.0 and not cr.intersects(ui.TOP_BAR) and not cr.intersects(right_btns) \
		and cr.end.y < obj_top and cr.position.x > ui.TOP_BAR.end.x + 8.0
	print("SMOKE COMPASS rect=%s vw=%d gauges_w=%d ok=%s" % [cr, vw, gg.size.x, c_ok])
	if not c_ok:
		print("SMOKE FAIL: compass placement")
		get_tree().quit(1)
		return
	if not (g_ok and g_verts > 0):
		print("SMOKE FAIL: hud gauges")
		get_tree().quit(1)
		return
	# 12-30: the street-name banner never sits on the speedometer dial (owner's screenshot on Saeedi)
	ui.show_area("بزرگراه آیت‌الله سعیدی")
	var ar: Rect2 = ui.area_lbl.get_global_rect()
	var dc: Vector2 = gg.dial_center()
	var dr: float = ui.HudGauges.DIAL_R * lerpf(1.0, ui.btn_scale, 0.6)
	var nearest := Vector2(clampf(dc.x, ar.position.x, ar.end.x), clampf(dc.y, ar.position.y, ar.end.y))
	var area_ok: bool = ar.size.y > 10.0 and nearest.distance_to(dc) > dr + 4.0 and ar.end.y < dc.y - dr
	print("SMOKE AREATOAST rect=%s dial_top=%.1f gap=%.1f ok=%s" % [ar, dc.y - dr, (dc.y - dr) - ar.end.y, area_ok])
	ui._area_t = 0.0
	ui.area_lbl.visible = false
	if not area_ok:
		print("SMOKE FAIL: area toast overlaps the speedometer")
		get_tree().quit(1)
		return
	# Phase 10ap: Eram Park's Ferris wheel and lake (owner's pack images 05 and 14)
	var eram := get_node_or_null("Places/Place_eram_park")
	var fw: Node3D = eram.get_node_or_null("FerrisWheel") if eram else null
	var fw_tris := 0
	if fw:
		for part in ["Frame", "Wheel"]:
			fw_tris += (fw.get_node(part) as MeshInstance3D).mesh.get_faces().size() / 3
		fw_tris += (fw.get_node("Cabins") as MultiMeshInstance3D).multimesh.mesh.get_faces().size() / 3 * Places.FerrisWheel.CABINS
	var lake_ok: bool = eram != null and eram.get_node_or_null("Lake") != null and eram.get_node_or_null("EramFront/EramSign/EramName") != null   # 10au: and the name sign (F3: on its EramSign holder)
	print("SMOKE ERAM wheel=%s tris=%d lake=%s" % [fw != null, fw_tris, lake_ok])
	# Phase 10aq: Mehrabad's control tower (owner's pack image 05)
	var tower := get_node_or_null("Places/Place_mehrabad_airport/ControlTower") as Node3D
	var tw_tris := 0
	if tower:
		for c in tower.get_children():
			if c is MeshInstance3D:
				tw_tris += (c as MeshInstance3D).mesh.get_faces().size() / 3
	print("SMOKE ATC tower=%s at=%s tris=%d" % [tower != null, tower.global_position if tower else Vector3.ZERO, tw_tris])
	if tower == null or tw_tris > 5000:
		print("SMOKE FAIL: control tower")
		get_tree().quit(1)
		return
	# Phase 10ar: the Science and Research campus (owner's pack image 13)
	var campus := get_node_or_null("Places/Place_science_research")
	var cp_tris := 0
	if campus:
		for c in campus.get_children():
			if c is MeshInstance3D:
				cp_tris += (c as MeshInstance3D).mesh.get_faces().size() / 3
	var cp_name: bool = campus != null and campus.get_node_or_null("CampusName") != null
	print("SMOKE CAMPUS name=%s tris=%d" % [cp_name, cp_tris])
	# Phase 10as/10ax: the green overhead signs over Azadi Street (pack image 03) and the Lashgari
	# expressway (pack image 05); their posts must stand off the asphalt
	for gi in [["AzadiGantry", Places.GANTRY_HALF], ["MehrabadGantry", Places.MEHRABAD_HALF], ["NavvabGantry", Places.NAVVAB_HALF]]:
		var gantry := get_node_or_null("Places/" + String(gi[0])) as Node3D
		var posts_clear := gantry != null
		var near_segs := 0
		if gantry:
			for rn in streamer.road_names:
				if (rn[1] as Vector2).distance_to(Vector2(gantry.global_position.x, gantry.global_position.z)) < 120.0:
					near_segs += 1
			for sz in [-1.0, 1.0]:
				var q: Vector3 = gantry.global_transform * Vector3(0, 0, sz * float(gi[1]))   # 10bc: the Navvab one is turned
				for rn in streamer.road_names:   # on the asphalt itself (road_at adds a 4 m margin for the sidewalk)
					var a2: Vector2 = rn[1]
					var ab: Vector2 = rn[2] - a2
					var t2 := 0.0 if ab.length_squared() < 0.01 else clampf((Vector2(q.x, q.z) - a2).dot(ab) / ab.length_squared(), 0.0, 1.0)
					var dist := Vector2(q.x, q.z).distance_to(a2 + ab * t2)
					if dist < float(rn[3]) + 0.8:
						posts_clear = false
						print("GANTRY post on road %s at %s (%.1f m from its middle)" % [rn[0], q, dist])
		print("SMOKE GANTRY %s sign=%s posts_off_road=%s road_segments_near=%d" % [gi[0], gantry != null and gantry.get_node_or_null("SignEast") != null, posts_clear, near_segs])
		if gantry == null or not posts_clear or gantry.get_node_or_null("SignEast") == null:
			print("SMOKE FAIL: gantry " + String(gi[0]))
			get_tree().quit(1)
			return
	# Phase 10ay: Enghelab Square fountain and plane trees (pack image 02); no tree in the junction itself
	var sq := get_node_or_null("Places/Place_enghelab_sq") as Node3D
	var sq_trees := 0
	var trees_out := true
	if sq and sq.get_node_or_null("SquareCrowns"):
		sq_trees = (sq.get_node("SquareCrowns") as MultiMeshInstance3D).multimesh.instance_count
		for o: Vector3 in Places.square_trees:
			if absf(o.x) < Places.ENG_ROAD.x + 1.0 or absf(o.z) < Places.ENG_ROAD.y + 1.0:
				trees_out = false
				print("SQUARE tree in junction at ", o)
	var fountain_ok: bool = sq != null and sq.get_node_or_null("FountainWater") != null and sq.get_node_or_null("FountainSpray") != null
	print("SMOKE ENGHELAB fountain=%s trees=%d outside_junction=%s" % [fountain_ok, sq_trees, trees_out])
	if not fountain_ok or sq_trees == 0 or not trees_out:
		print("SMOKE FAIL: enghelab fountain/trees")
		get_tree().quit(1)
		return
	# Phase 10az: Ekbatan shop strip (pack image 04): on the sidewalk, off the asphalt
	var ek := get_node_or_null("Places/EkbatanShops") as Node3D
	var ek_clear := ek != null
	for i in Places.EKB_SPOTS.size():
		var xo := Places.ekb_spot(i)
		for lp in [Vector3(-1.2, 0, 0.6), Vector3(1.2, 0, 0.6)]:   # the street-side corners
			var w3: Vector3 = xo * lp
			var q4 := Vector2(w3.x, w3.z)
			for rn in streamer.road_names:
				var a4: Vector2 = rn[1]
				var ab4: Vector2 = rn[2] - a4
				var t4 := 0.0 if ab4.length_squared() < 0.01 else clampf((q4 - a4).dot(ab4) / ab4.length_squared(), 0.0, 1.0)
				if q4.distance_to(a4 + ab4 * t4) < float(rn[3]):
					ek_clear = false
					print("EKBATAN stand on road %s at %s" % [rn[0], q4])
	print("SMOKE EKBATAN spots=%d signs=%s off_road=%s first_at=%s" % [Places.EKB_SPOTS.size(), ek != null and ek.get_node_or_null("EkbatanSign3") != null, ek_clear, Places.ekb_spot(0).origin])
	if ek == null or not ek_clear or ek.get_node_or_null("EkbatanSign3") == null:
		print("SMOKE FAIL: ekbatan shops")
		get_tree().quit(1)
		return
	# Phase 10ba: Punak Shopping Center (pack image 10)
	var pk := get_node_or_null("Places/PunakMall") as Node3D
	var pk_ok: bool = pk != null and pk.get_child_count() == 2 and pk.get_child(0).get_node_or_null("MallName") != null and pk.get_child(1).get_node_or_null("TotemName") != null
	print("SMOKE PUNAK mall=%s at=%s" % [pk_ok, (pk.get_child(0) as Node3D).global_position if pk_ok else Vector3.ZERO])
	if not pk_ok:
		print("SMOKE FAIL: punak mall")
		get_tree().quit(1)
		return
	# Phase 10bb: Apadana playground and café (pack image 12): sidewalk pieces off the asphalt
	var ap := get_node_or_null("Places/Apadana") as Node3D
	var ap_clear := ap != null
	for i in Places.APA_SPOTS.size():
		for lp in [Vector3(-1.3, 0, 0.6), Vector3(1.3, 0, 0.6)]:
			var w5: Vector3 = Places.apa_spot(i) * lp
			var q5 := Vector2(w5.x, w5.z)
			for rn in streamer.road_names:
				var a5: Vector2 = rn[1]
				var ab5: Vector2 = rn[2] - a5
				var t5 := 0.0 if ab5.length_squared() < 0.01 else clampf((q5 - a5).dot(ab5) / ab5.length_squared(), 0.0, 1.0)
				if q5.distance_to(a5 + ab5 * t5) < float(rn[3]):
					ap_clear = false
					print("APADANA piece on road %s at %s" % [rn[0], q5])
	var ap_ok: bool = ap != null and ap.get_node_or_null("ApadanaSign2") != null and ap.get_node_or_null("ApadanaMesh") != null
	print("SMOKE APADANA ok=%s off_road=%s first_at=%s" % [ap_ok, ap_clear, Places.apa_spot(0).origin])
	if not ap_ok or not ap_clear:
		print("SMOKE FAIL: apadana")
		get_tree().quit(1)
		return
	# Phase 10at: Enghelab Street book stalls (owner's pack images 02, 17): on the sidewalk, off the asphalt
	var stalls := get_node_or_null("Places/BookStalls") as Node3D
	var stalls_clear := stalls != null
	for sx in Places.STALL_XS:
		for dz in [-0.9, 1.0]:   # back and front edges (the awning reaches z +0.85)
			var q2 := Vector2(sx, Places.STALL_Z + dz)
			for rn in streamer.road_names:
				var a3: Vector2 = rn[1]
				var ab3: Vector2 = rn[2] - a3
				var t3 := 0.0 if ab3.length_squared() < 0.01 else clampf((q2 - a3).dot(ab3) / ab3.length_squared(), 0.0, 1.0)
				if q2.distance_to(a3 + ab3 * t3) < float(rn[3]):
					stalls_clear = false
					print("STALL on road %s at %s" % [rn[0], q2])
	# Phase 10aw: Yaftabad furniture on the sidewalk (owner's pack image 11)
	var yf := get_node_or_null("Places/YaftabadFurniture") as Node3D
	var van_clear := true   # 10bd: the loading van's street-side corners stay off the asphalt
	for lp in [Vector3(-3.6, 0, 0.9), Vector3(2.2, 0, 0.9)]:
		var w6: Vector3 = Places.yaft_van() * lp
		var q6 := Vector2(w6.x, w6.z)
		for rn in streamer.road_names:
			var a6: Vector2 = rn[1]
			var ab6: Vector2 = rn[2] - a6
			var t6 := 0.0 if ab6.length_squared() < 0.01 else clampf((q6 - a6).dot(ab6) / ab6.length_squared(), 0.0, 1.0)
			if q6.distance_to(a6 + ab6 * t6) < float(rn[3]):
				van_clear = false
				print("YAFTABAD van on road %s at %s" % [rn[0], q6])
	var yf_more: bool = yf != null and yf.get_node_or_null("LoadingVan") != null and yf.get_node_or_null("ShopBoard4") != null
	print("SMOKE YAFTABAD displays=%d sign=%s boards_van=%s van_off_road=%s first_at=%s" % [Places.YAFT_SPOTS.size(), yf != null and yf.get_node_or_null("FurnitureSign0") != null, yf_more, van_clear, Places.yaft_spot(0).origin])
	if yf == null or not yf_more or not van_clear:
		print("SMOKE FAIL: yaftabad furniture")
		get_tree().quit(1)
		return
	# Phase 10av: the elevated metro by the Saeidi expressway (owner's pack image 16)
	var mv := get_node_or_null("Places/MetroViaduct") as Node3D
	var mv_tris := 0
	if mv:
		mv_tris = (mv.get_node("Deck") as MeshInstance3D).mesh.get_faces().size() / 3 + (mv.get_node("Train") as MeshInstance3D).mesh.get_faces().size() / 3
	var tangara := mv != null and (mv.get_node("Train") as MeshInstance3D).mesh.get_surface_count() > 1
	# 10cj step 7: the median barriers and the owner's Pars
	var pars_ok: bool = CarModels.spec("pars").get("file", "") == "car_pars" and ResourceLoader.exists("res://assets/models_sk/car_pars.glb")
	print("SMOKE STEP7 barriers=%d pars=%s" % [barrier_count, pars_ok])
	# F1: the railing now stands on the BRT avenue only (was four avenues, >= 100 panels); the count on
	# that avenue, zero elsewhere, a solid body and clear traffic lanes are checked in _railing_test
	# roads stage 3: the railing run is AVENUE_LEN - 60 m (was 200 m on the 260 m avenue: >= 80 panels)
	var min_barriers := int(80.0 * (Geo.AVENUE_LEN - RAILING_START - RAILING_END_GAP) / 200.0)
	if barrier_count < min_barriers or not pars_ok:
		print("SMOKE FAIL: step 7 barriers or pars")
		get_tree().quit(1)
		return
	var f3_err := _f3_rules_test()
	if f3_err != "":
		print("SMOKE FAIL: " + f3_err)
		get_tree().quit(1)
		return
	var dw_err := await _deck_wall_test()
	if dw_err != "":
		print("SMOKE FAIL: " + dw_err)
		get_tree().quit(1)
		return
	var eram_err := _eram_sign_trees_test()
	if eram_err != "":
		print("SMOKE FAIL: " + eram_err)
		get_tree().quit(1)
		return
	var rel_err := _release_cfg_test()
	if rel_err != "":
		print("SMOKE FAIL: " + rel_err)
		get_tree().quit(1)
		return
	var fs_err := _foreign_steer_test()
	if fs_err != "":
		print("SMOKE FAIL: " + fs_err)
		get_tree().quit(1)
		return
	var tb_err := _turbo_test()
	if tb_err != "":
		print("SMOKE FAIL: " + tb_err)
		get_tree().quit(1)
		return
	var tv_err := _traffic_view_test()   # H2
	if tv_err != "":
		print("SMOKE FAIL: " + tv_err)
		get_tree().quit(1)
		return
	var sh_err := _shadow_policy_test()   # H1
	if sh_err != "":
		print("SMOKE FAIL: " + sh_err)
		get_tree().quit(1)
		return
	var gs_err := await _ghost_shadow_test()   # 12-31: no ghost bridge shadow, light street lamps
	if gs_err != "":
		print("SMOKE FAIL: " + gs_err)
		get_tree().quit(1)
		return
	var m1231_err := _med1231_test()   # 12-31 night: 3008 wheels + median U-turns + sun/shadow slabs
	if m1231_err != "":
		print("SMOKE FAIL: " + m1231_err)
		get_tree().quit(1)
		return
	var lamp_err := _roof_light_test()
	if lamp_err != "":
		print("SMOKE FAIL: " + lamp_err)
		get_tree().quit(1)
		return
	var rail_err := await _railing_test()
	if rail_err != "":
		print("SMOKE FAIL: " + rail_err)
		get_tree().quit(1)
		return
	var jb_err := await _jump_bus_test()
	if jb_err != "":
		print("SMOKE FAIL: " + jb_err)
		get_tree().quit(1)
		return
	print("SMOKE METRO viaduct=%s tris=%d train_at=%s tangara=%s" % [mv != null, mv_tris, (mv.get_node("Train") as Node3D).global_position if mv else Vector3.ZERO, tangara])
	# 10cj step 5: the owner's Tangara train (about 11k tris, drawn only within 450 m)
	if mv == null or mv_tris > 16000 or not tangara:
		print("SMOKE FAIL: metro viaduct")
		get_tree().quit(1)
		return
	print("SMOKE BOOKSTALLS stalls=%d signs=%s off_road=%s" % [Places.STALL_XS.size(), stalls != null and stalls.get_node_or_null("BookSign1") != null, stalls_clear])
	if stalls == null or not stalls_clear:
		print("SMOKE FAIL: book stalls")
		get_tree().quit(1)
		return
	if not cp_name or cp_tris > 8000:
		print("SMOKE FAIL: campus")
		get_tree().quit(1)
		return
	if fw == null or not lake_ok or fw_tris > 25000:
		print("SMOKE FAIL: eram wheel")
		get_tree().quit(1)
		return
	# 12-30 (owner's screenshots): Tara red taillights + brake, deck asphalt top / pier clearance / car exit
	# on a bridge deck with a dead engine, and the pedestrian overpasses
	var r1230_err := _roads_1230_test()
	if r1230_err != "":
		print("SMOKE FAIL: " + r1230_err)
		get_tree().quit(1)
		return
	# 12-31 bundle: reverse lamps in gear, sprint stamina, bouncing crash sparks, light hood smoke from
	# stage 2, and the custom local radio folder
	var p1231_err := _polish_1231_test()
	if p1231_err != "":
		print("SMOKE FAIL: " + p1231_err)
		get_tree().quit(1)
		return
	# 12-30: memory snapshot + the 20 s play trace (user://play_trace.txt) for the next phone run
	_mem_t = 0.0
	_mem_trace(0.0)
	var mt_ok := FileAccess.file_exists("user://play_trace.txt") and FileAccess.get_file_as_string("user://play_trace.txt").contains("play_trace")
	print("SMOKE MEMORY %s write=%s" % [mem_line(), mt_ok])
	if not mt_ok:
		print("SMOKE FAIL: play trace not written")
		get_tree().quit(1)
		return
	print("SMOKE TIME total=%.1f s" % [(Time.get_ticks_msec() - smoke_t0) / 1000.0])
	print("SMOKE OK: cars=%d traffic=%d npcs=%d speed=%.1f" % [cars.size(), traffic.size(), npcs.size(), sp])
	get_tree().quit(0)

## Task 12 smoke: the car button by a moving traffic car asks to borrow it: the car stops, Arash asks,
## the driver agrees, gets out and walks off (more than 2 m from the car), and Arash ends up driving it.
## F5: Cafe Bazaar release readiness: a separate "Android Release" preset (same package, Persian name
## «سایه‌های تهران», arm64), no keystore path or password in the repo (CI takes them from secrets), no file
## log in release, and the debug preset untouched.
## G1 (owner: the foreign cars steer far too little pulling away): yaw rate after 0.6 s of full lock
## at a held speed, model swapped on one car stepped by hand (as in _steer_test).
func _yaw_at(c: Car, m: String, v: float) -> float:
	var keep := c.global_transform
	var keep_m := c.model
	c.model = m
	c.steer = 0.0
	c.yaw_rate = 0.0
	for i in 36:
		c.speed = v
		c.drive(0.0, 1.0, 1.0 / 60.0)
		c.global_transform = keep
		c.damage_level = 0
	var y := absf(c.yaw_rate)
	c.model = keep_m
	c.speed = 0.0
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.velocity = Vector3.ZERO
	return y

func _foreign_steer_test() -> String:
	var c: Car = cars[3]
	var keep_dmg: int = c.damage_level
	var keep_mode := c.mode
	c.mode = Car.Mode.PLAYER
	c.no_tip = true
	var pride5 := _yaw_at(c, "pride", 5.0)
	var pride2 := _yaw_at(c, "pride", 2.0)
	var pride24 := _yaw_at(c, "pride", 24.0)
	var worst5 := 99.0
	var worst2 := 99.0
	var max24 := 0.0
	for m in ["benz190", "porsche930", "p3008", "fairlady", "dodge", "vgt"]:
		worst5 = minf(worst5, _yaw_at(c, m, 5.0))
		worst2 = minf(worst2, _yaw_at(c, m, 2.0))
		max24 = maxf(max24, _yaw_at(c, m, 24.0))
	var p405 := _yaw_at(c, "405", 5.0)
	c.damage_level = keep_dmg
	c.mode = keep_mode
	c.no_tip = false
	print("SMOKE FOREIGNSTEER pride5=%.2f foreign5_min=%.2f pride2=%.2f foreign2_min=%.2f pride24=%.2f foreign24_max=%.2f p405_5=%.2f" % [pride5, worst5, pride2, worst2, pride24, max24, p405])
	if worst5 < pride5 * 1.3 or worst2 < pride2 * 1.4:
		return "foreign cars do not out-steer the Pride at low speed (%.2f vs %.2f)" % [worst5, pride5]
	if max24 > 1.5:
		return "foreign cars too twitchy at top speed (%.2f rad/s)" % max24
	if absf(p405 - pride5) > 0.05:
		return "Iranian cars' low-speed steering changed"
	return ""

## G2: turbo. Gas pressed twice within 0.35 s on a turbo model (player) boosts ~5x pull for 2 s with
## exhaust flames, then a 6 s cooldown; one press or a non-turbo car does nothing new.
func _tb_step(c: Car, thr: float, n: int, keep: Transform3D, hold_v := -1.0) -> float:
	var dv := 0.0
	for i in n:
		if hold_v >= 0.0:
			c.speed = hold_v
		c.drive(thr, 0.0, 1.0 / 60.0)
		if hold_v >= 0.0:
			dv = c.speed - hold_v
		c.global_transform = keep
		c.damage_level = 0
	return dv

func _turbo_test() -> String:
	var c: Car = cars[3]
	if c.dead:
		c.repair()   # runs 436/437: an earlier test left cars[3] wrecked (health 0), and a dead engine gets no boost
	var keep := c.global_transform
	var keep_m := c.model
	var keep_dmg: int = c.damage_level
	var keep_mode := c.mode
	c.mode = Car.Mode.PLAYER
	c.no_tip = true
	c.damage_level = 0
	c.model = "porsche930"
	c.boost_t = 0.0
	c.boost_cool = 0.0
	var n0 := c.boost_count
	var base_dv := _tb_step(c, 1.0, 1, keep, 5.0)   # one press, held: the stock pull
	_tb_step(c, 1.0, 20, keep, 5.0)
	var single_ok := c.boost_count == n0 and c.boost_t == 0.0
	_tb_step(c, 0.0, 30, keep, 5.0)   # released 0.5 s: too long ago for a double tap
	_tb_step(c, 1.0, 4, keep, 5.0)
	_tb_step(c, 0.0, 8, keep, 5.0)    # 0.13 s gap
	var boost_dv := _tb_step(c, 1.0, 1, keep, 5.0)
	var boosted := c.boost_count == n0 + 1 and c.boost_t > 1.9
	var flames_on: bool = c._flames != null and c._flames.visible
	var ratio := boost_dv / maxf(base_dv, 0.0001)
	_tb_step(c, 1.0, 125, keep, 5.0)  # ~2.1 s: the boost is over
	var ended := c.boost_t == 0.0 and c.boost_cool > 5.5
	var flames_off: bool = not c._flames.visible
	_tb_step(c, 0.0, 6, keep, 5.0)
	_tb_step(c, 1.0, 3, keep, 5.0)
	_tb_step(c, 0.0, 6, keep, 5.0)
	_tb_step(c, 1.0, 3, keep, 5.0)    # double tap during the cooldown
	var cool_ok := c.boost_count == n0 + 1
	_tb_step(c, 0.0, 6 * 60, keep, 5.0)
	_tb_step(c, 1.0, 3, keep, 5.0)
	_tb_step(c, 0.0, 6, keep, 5.0)
	_tb_step(c, 1.0, 3, keep, 5.0)    # after the cooldown it works again
	var again := c.boost_count == n0 + 2
	c.boost_t = 0.0
	c.boost_cool = 0.0
	_tb_step(c, 0.0, 1, keep, 0.0)
	c.model = "pride"
	_tb_step(c, 1.0, 3, keep, 5.0)
	_tb_step(c, 0.0, 6, keep, 5.0)
	_tb_step(c, 1.0, 3, keep, 5.0)
	var pride_no := c.boost_count == n0 + 2 and c.boost_t == 0.0
	var tcars := 0
	for m in ["benz190", "porsche930", "p3008", "fairlady", "dodge", "vgt", "pride", "405", "samand", "pars", "dena", "tara"]:
		if bool(CarModels.spec(m).get("turbo", false)):
			tcars += 1
	c.model = keep_m
	c.speed = 0.0
	c.velocity = Vector3.ZERO
	c.global_transform = keep
	c.damage_level = keep_dmg
	c.mode = keep_mode
	c.no_tip = false
	print("SMOKE TURBO single_ok=%s boosted=%s ratio=%.2f flames_on=%s ended=%s flames_off=%s cooldown_ok=%s again=%s pride_no_boost=%s turbo_models=%d" % [single_ok, boosted, ratio, flames_on, ended, flames_off, cool_ok, again, pride_no, tcars])
	if not (single_ok and boosted and flames_on and ended and flames_off and cool_ok and again and pride_no) or ratio < 4.5 or ratio > 6.0 or tcars != 3:
		return "turbo boost"
	return ""

func _release_cfg_test() -> String:
	var cf := ConfigFile.new()
	if cf.load("res://export_presets.cfg") != OK:
		return "release: export_presets.cfg not readable"
	var rel := ""
	var dbg := ""
	for sec in cf.get_sections():
		if sec.ends_with(".options") or not sec.begins_with("preset."):
			continue
		if cf.get_value(sec, "name", "") == "Android Release":
			rel = sec
		elif cf.get_value(sec, "name", "") == "Android":
			dbg = sec
	if rel == "" or dbg == "":
		return "release: presets missing (release=%s debug=%s)" % [rel, dbg]
	var ro := rel + ".options"
	var name_ok: bool = cf.get_value(ro, "package/name", "") == "سایه‌های تهران" and cf.get_value(ro, "package/unique_name", "") == cf.get_value(dbg + ".options", "package/unique_name", "x")
	var secret_free := true
	for sec in cf.get_sections():
		for k in cf.get_section_keys(sec):
			if String(k).contains("keystore") and String(cf.get_value(sec, k, "")) != "":
				secret_free = false
	var log_off: bool = ProjectSettings.get_setting("debug/file_logging/enable_file_logging.release", true) == false
	var dbg_path: bool = cf.get_value(dbg, "export_path", "") == "build/sayeh-debug.apk"
	print("SMOKE RELEASECFG preset=%s persian_name=%s no_keystore_in_repo=%s release_log_off=%s debug_preset=%s" % [rel, name_ok, secret_free, log_off, dbg_path])
	if not (name_ok and secret_free and log_off and dbg_path):
		return "release config"
	return ""

## F3: the «پارک ارم» sign stands at the park's entrance by «بلوار پرویز دهداری», off its asphalt and
## facing it; and no kit plane trees on the expressways (the tile data still has them, the reader drops them).
func _eram_sign_trees_test() -> String:
	var sign := get_node_or_null("Places")
	var holder: Node3D = null
	if sign:
		holder = sign.find_child("EramSign", true, false) as Node3D
	var at := holder.global_position if holder else Vector3.ZERO
	var face := holder.global_transform.basis.z if holder else Vector3.ZERO
	var asphalt := 1e9
	var face_ok := false
	for rd: Array in _roads_near(at, 60.0):
		var pts: Array = rd[2]
		var hw: float = float(rd[1]) * 0.5
		for i in range(0, pts.size() - 3, 2):
			var a2 := Vector2(pts[i], pts[i + 1])
			var b2 := Vector2(pts[i + 2], pts[i + 3])
			var cp := Geometry2D.get_closest_point_to_segment(Vector2(at.x, at.z), a2, b2)
			var dd := cp.distance_to(Vector2(at.x, at.z)) - hw
			if dd < asphalt:
				asphalt = dd
				var to := Vector2(cp.x - at.x, cp.y - at.z).normalized()
				face_ok = to.dot(Vector2(face.x, face.z)) > 0.5
	var named := holder != null and holder.get_node_or_null("EramName") != null
	var raw := StreetKit.read_tile("res://assets/map/t_-1_0.json")
	var no_ptree := not raw.has("ptree") and raw.has("rail")
	# F3: mipmaps on the ground and facade textures only, made at load (nothing added to the APK)
	var road_tex := (Streamer._road_mat as ShaderMaterial).get_shader_parameter("albedo_tex") as Texture2D
	var road_mips: bool = road_tex != null and road_tex.get_image() != null and road_tex.get_image().has_mipmaps()
	var fac_tex := City.facade_mat().get_shader_parameter("fac0") as Texture2D
	var fac_mips: bool = fac_tex != null and fac_tex.get_image() != null and fac_tex.get_image().has_mipmaps()
	print("SMOKE GROUNDMIPS made=%d imported_with_mips=%d asphalt=%s facade=%s" % [MeshKit.mipped_count, MeshKit.came_mipped, road_mips, fac_mips])
	if MeshKit.mipped_count + MeshKit.came_mipped < 5 or not road_mips or not fac_mips:   # H3: ETC2 ones come with mipmaps
		return "ground/facade mipmaps"
	print("SMOKE ERAMSIGN at=%s off_asphalt=%.1f m faces_road=%s name=%s kit_ptree_dropped=%s" % [at, asphalt, face_ok, named, no_ptree])
	if holder == null or not named or asphalt < 1.0 or asphalt > 15.0 or not face_ok or not no_ptree:
		return "eram sign / expressway trees"
	return ""

## Roads of the map tiles within r of p, as [class, width, flat points, name].
func _roads_near(p: Vector3, r: float) -> Array:
	var out: Array = []
	var tx := int(floor(p.x / 640.0))
	var tz := int(floor(p.z / 640.0))
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var path := "res://assets/map/t_%d_%d.json" % [tx + dx, tz + dz]
			if not FileAccess.file_exists(path):
				continue
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not (d is Dictionary):
				continue
			for rd: Array in d.get("roads", []):
				var pts: Array = rd[2]
				for i in range(0, pts.size() - 1, 2):
					if Vector2(pts[i], pts[i + 1]).distance_to(Vector2(p.x, p.z)) < r + 300.0:
						out.append(rd)
						break
	return out

## F3 (owner delegated): the «شلیک» button is off the HUD (only the photo camera may show), the courier
## level comes from saved XP (curve 100 * L^1.5, an old save derives it from its finished jobs) and
## arrest is recover in code, with the old names still working.
func _f3_rules_test() -> String:
	_update_prompts()
	var photo := phase == Phase.FREE and missions.wants_photo()
	var fire_vis: bool = ui.buttons["fire"].visible
	var shoot_ok: bool = not SHOOT_BUTTON and ui.fire_allowed == photo and (photo or not fire_vis)
	var curve_ok := Progress.xp_for_next(1) == 100 and Progress.xp_for_next(4) == 800 \
		and Progress.level_for_xp(0) == 1 and Progress.level_for_xp(99) == 1 and Progress.level_for_xp(100) == 2 \
		and Progress.level_for_xp(383) == 3 and Progress.level_for_xp(382) == 2
	var x0 := Progress.xp
	var d0 := Progress.to_dict()
	var old_ok := Progress.from_dict({"version": 1, "money": 50, "rep": 40, "done": {"a1": 1, "a2": 2, "b1": 1}, "flags": {}}) \
		and Progress.xp == 4 * Progress.OLD_XP_PER_JOB and Progress.level() == Progress.level_for_xp(240)
	Progress.xp = 517
	var rt := Progress.from_dict(JSON.parse_string(JSON.stringify(Progress.to_dict()))) and Progress.xp == 517
	var gain := Progress.job_xp(100, "race") == Progress.XP_BASE + 25 + Progress.XP_RACE and Progress.job_xp(60, "courier") == Progress.XP_BASE + 15
	Progress.from_dict(JSON.parse_string(JSON.stringify(d0)))
	var back := Progress.xp == x0
	var nn := Npc.new()
	var alias_ok: bool = Npc.ARRESTED == Npc.State.RECOVERED and nn.has_method("arrest") and nn.has_method("recover")
	nn.free()
	print("SMOKE F3RULES shoot_hidden=%s photo=%s curve=%s old_save_xp=%s round_trip=%s gain=%s restored=%s recover_alias=%s level_now=%d xp_now=%d" % [shoot_ok, photo, curve_ok, old_ok, rt, gain, back, alias_ok, Progress.level(), Progress.xp])
	if not (shoot_ok and curve_ok and old_ok and rt and gain and back and alias_ok):
		return "f3 rules (shoot button, xp level, recover alias)"
	return ""

## 12-30: owner's three screenshots + the trapped-in-a-dead-car report + pedestrian overpasses.
## 1) Tara's taillight material is rich solid red and the brake patch is a brighter red, shown on braking
## 2) the bridge deck top is the textured asphalt material with flat UP normals and continuous UVs
## 3) a pier never stands on ground road asphalt (skipped / shifted), pins piers_on_road = 0
## 4) a dead car on a bridge deck lets the player out onto the deck top beside the car (on_deck, not trapped)
## 5) the three avenue pedestrian overpasses stand clear of the driving lanes (lanes_blocked = 0)
## 12-31 (owner's screenshot: the Tara nose-in inside the grey side of a ramp): the side walls of a
## ramp are solid collision all the way down to the ground (rays at 0.4 m and 1.2 m above the ground
## hit the wall on a part of the ramp well below the old 1.5 m start), and a car driven at the side of
## a low ramp is stopped outside the wall instead of clipping into the hollow embankment. The walls
## stay on the sides only: the ramp's foot opening has no face across it.
func _deck_wall_test() -> String:
	var node := Node3D.new()
	add_child(node)
	var cx := 5150.0
	var pts := [cx, 0.0, 5070.0, cx, 1.2, 5055.0, cx, 2.4, 5040.0]
	var j := {"file": "_test_ramp", "node": node, "data": {"decks": [[0, 8.0, pts]], "signs": []}, "segs": PackedFloat32Array(), "grid": {}}
	Streamer._decks(j)
	var dw := node.get_node_or_null("DeckWalls") as StaticBody3D
	var faces := PackedVector3Array()
	if dw != null and dw.get_child_count() > 0 and (dw.get_child(0) as CollisionShape3D).shape is ConcavePolygonShape3D:
		faces = ((dw.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D).get_faces()
	var lowest := 1e9
	var highest := -1e9
	var on_side := not faces.is_empty()
	for v in faces:
		lowest = minf(lowest, v.y)
		highest = maxf(highest, v.y)
		if absf(absf(v.x - cx) - (4.0 + 0.15)) > 0.02:
			on_side = false
	var wall_ok: bool = dw != null and dw.collision_layer == 1 and faces.size() >= 24 and on_side and lowest < 0.05 and highest > 2.0
	var ray_hits := 0
	for ry: float in [0.4, 1.2]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(cx + 8.0, ry, 5047.0), Vector3(cx, ry, 5047.0))
		q.collision_mask = 1
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and absf((hit["position"] as Vector3).x - (cx + 4.15)) < 0.1:
			ray_hits += 1
	var wc := Car.new()
	add_child(wc)
	wc.setup("tara", Color(0.9, 0.9, 0.9), false)
	wc.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cx + 4.15 + 4.0, 0.0, 5047.0))
	wc.mode = Car.Mode.PARKED
	wc.speed = 9.0
	wc.collision_mask = 1 | 2 | City.LAYER_KERB
	var min_x := wc.global_position.x
	for i in 32:
		Car.focus = wc.global_position
		wc.drive(1.0 if i < 16 else 0.0, 0.0, 1.0 / 60.0)
		await get_tree().physics_frame
		min_x = minf(min_x, wc.global_position.x)
	var stop_ok: bool = min_x > cx + 4.15 + 1.2 and absf(wc.speed) < 3.0
	var ok: bool = wall_ok and ray_hits == 2 and stop_ok
	print("SMOKE DECKWALL tris=%d layer=%d low=%.2f high=%.2f side_only=%s rays=%d/2 car_min_x=%.2f wall_x=%.2f speed=%.1f ok=%s" % [
		faces.size() / 3, dw.collision_layer if dw != null else -1, lowest if not faces.is_empty() else 0.0, highest, str(on_side), ray_hits, min_x, cx + 4.15, wc.speed, str(ok)])
	remove_child(wc)
	wc.queue_free()
	Streamer._deck_add("_test_ramp", {})
	remove_child(node)
	node.queue_free()
	if not ok:
		return "deck wall: tris=%d side=%s low=%.2f high=%.2f rays=%d car_min_x=%.2f (wall %.2f) speed=%.1f" % [faces.size() / 3, str(on_side), lowest, highest, ray_hits, min_x, cx + 4.15, wc.speed]
	return ""

func _roads_1230_test() -> String:
	# ---- 1) Tara tail lamps
	var tc := Car.new()
	add_child(tc)
	tc.setup("tara", Color(0.95, 0.95, 0.95), false)
	tc.mode = Car.Mode.PARKED
	var tail_col := Color.BLACK
	var tail_red := false
	var body := tc.visual.find_child("Body", true, false) as MeshInstance3D
	if body != null and body.mesh != null:
		for s in body.mesh.get_surface_count():
			var m := body.mesh.surface_get_material(s)
			if m == null or not m.resource_name.begins_with("car_flat_lamp"):
				continue
			var a := body.mesh.surface_get_arrays(s)
			if a[Mesh.ARRAY_COLOR] == null or a[Mesh.ARRAY_VERTEX] == null:
				continue
			var cols: PackedColorArray = a[Mesh.ARRAY_COLOR]
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			if cols.is_empty() or vs.is_empty():
				continue
			var cz := 0.0
			for v in vs:
				cz += v.z
			cz /= float(vs.size())
			if cz > 0.0:   # rear half (+Z is the rear; front is -Z)
				tail_col = cols[0]
				tail_red = cols[0].r > 0.5 and cols[0].g < 0.12 and cols[0].b < 0.12
	var bcol := Color.BLACK
	if tc._brake_lamps != null and tc._brake_lamps.mesh != null:
		var ba := tc._brake_lamps.mesh.surface_get_arrays(0)
		if ba[Mesh.ARRAY_COLOR] != null and (ba[Mesh.ARRAY_COLOR] as PackedColorArray).size() > 0:
			bcol = (ba[Mesh.ARRAY_COLOR] as PackedColorArray)[0]
	tc.speed = 10.0
	tc._thr = -1.0
	tc._prev_speed = 10.0
	tc._brake_hold = 0.0
	tc._reverse_lamps()
	var brake_lit: bool = tc._brake_lamps != null and tc._brake_lamps.visible
	var brighter: bool = bcol.r >= 0.95 and bcol.g <= 0.1 and bcol.r > tail_col.r and (bcol.r + bcol.g + bcol.b) > (tail_col.r + tail_col.g + tail_col.b)
	var tail_ok: bool = tail_red and brake_lit and brighter
	print("SMOKE TARATAIL tail=%s brake=%s brake_lit=%s brighter=%s ok=%s" % [tail_col, bcol, brake_lit, brighter, tail_ok])
	remove_child(tc)
	tc.queue_free()
	if not tail_ok:
		return "tara tail: red=%s tail=%s brake=%s lit=%s brighter=%s" % [tail_red, tail_col, bcol, brake_lit, brighter]
	# ---- 2) + 3) synthetic 60 m deck at 6 m with a crossing road (x=5030) and a parallel road (z=5002)
	var node := Node3D.new()
	add_child(node)
	var segs := PackedFloat32Array([5030.0, 4940.0, 5030.0, 5056.0, 5.0, 0.0, 4940.0, 5002.0, 5060.0, 5002.0, 2.0, 1.0])
	var grid := {}
	var add_seg := func(si: int, x0: float, x1: float, z0: float, z1: float, hw: float) -> void:
		for gx in range(floori((x0 - hw) / Streamer.JGRID), floori((x1 + hw) / Streamer.JGRID) + 1):
			for gz in range(floori((z0 - hw) / Streamer.JGRID), floori((z1 + hw) / Streamer.JGRID) + 1):
				var k := Vector2i(gx, gz)
				if not grid.has(k):
					grid[k] = PackedInt32Array()
				var arr: PackedInt32Array = grid[k]
				arr.append(si)
				grid[k] = arr
	add_seg.call(0, 5030.0, 5030.0, 4940.0, 5056.0, 5.0)
	add_seg.call(1, 4940.0, 5060.0, 5002.0, 5002.0, 2.0)
	var deck_pts := [5000.0, 6.0, 5000.0, 5030.0, 6.0, 5000.0, 5060.0, 6.0, 5000.0]
	var j := {"file": "_test_deck", "node": node, "data": {"decks": [[0, 10.0, deck_pts]], "signs": []}, "segs": segs, "grid": grid}
	var pb0 := Streamer.piers_built
	var pm0 := Streamer.piers_moved
	var ps0 := Streamer.piers_skipped
	var ts0 := Streamer.deck_top_segs
	Streamer._decks(j)
	var top := node.get_node_or_null("DecksTop") as MeshInstance3D
	var mat_ok := false
	var uv_ok := false
	var nrm_ok := false
	var wind_ok := false
	var top_tris := 0
	var uv_metric_ok := true
	var tri_ok := true
	if top != null and top.mesh != null and top.mesh.get_surface_count() == 1:
		mat_ok = top.mesh.surface_get_material(0) == Streamer._road_mat and Streamer._road_mat is ShaderMaterial \
			and (Streamer._road_mat as ShaderMaterial).shader != null and (Streamer._road_mat as ShaderMaterial).shader.resource_path.ends_with("ground.gdshader")
		var ta := top.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = ta[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = ta[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = ta[Mesh.ARRAY_TEX_UV]
		if vs.size() > 0 and uvs.size() == vs.size() and ns.size() == vs.size():
			nrm_ok = true
			for n in ns:
				if n.y < 0.999:
					nrm_ok = false
					break
			var max_v := 0.0
			var min_v := 1e9
			for u in uvs:
				max_v = maxf(max_v, u.y)
				min_v = minf(min_v, u.y)
			uv_ok = absf(min_v) < 0.001 and absf(max_v - 15.0) < 0.01
			# 12-31 (invisible bridge top): Godot's FRONT FACE is clockwise — an up-facing PlaneMesh has its
			# geometric cross (v1-v0)x(v2-v0) pointing DOWN (-Y) while its normal points UP. Every DecksTop
			# triangle must have that same winding (cross.y < 0), or it is culled from above.
			wind_ok = true
			for i in range(0, vs.size() - 2, 3):
				if (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i]).y >= -0.000001:
					wind_ok = false
					break
				top_tris += 1
			# 12-31 (owner: «سطحش خیلی اعوجاج داره»): world-metre UVs on every axis-aligned edge
			# (1 uv = 4 m), flat triangles (geometric normal vertical), no degenerate sliver quads
			for i in range(0, vs.size() - 2, 3):
				var cr := (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i])
				if cr.length() * 0.5 < 0.02 or absf(cr.normalized().y) < 0.98:
					tri_ok = false
				var ea: Array = [uvs[i], uvs[i + 1], (vs[i + 1] - vs[i]).length()]
				var eb: Array = [uvs[i + 1], uvs[i + 2], (vs[i + 2] - vs[i + 1]).length()]
				var ec: Array = [uvs[i], uvs[i + 2], (vs[i + 2] - vs[i]).length()]
				for e: Array in [ea, eb, ec]:
					var uu0: Vector2 = e[0]
					var uu1: Vector2 = e[1]
					var dl: float = e[2]
					var du := absf(uu0.x - uu1.x)
					var dv := absf(uu0.y - uu1.y)
					if dl < 0.01:
						continue
					if du < 1e-4 and dv < 1e-4:
						uv_metric_ok = false
					elif du < 1e-4:
						if absf(dv * 4.0 - dl) > 0.02 * dl:
							uv_metric_ok = false
					elif dv < 1e-4:
						if absf(du * 4.0 - dl) > 0.02 * dl:
							uv_metric_ok = false
	# underside of the deck slab (Decks mesh): every DOWN-facing (normal -Y) triangle must be wound the
	# same way (its geometric cross then points UP, +Y), so the slab is seen solid from below too
	var under_tris := 0
	var under_ok := true
	var decks_mi := node.get_node_or_null("Decks") as MeshInstance3D
	if decks_mi != null and decks_mi.mesh != null:
		for si in decks_mi.mesh.get_surface_count():
			var da := decks_mi.mesh.surface_get_arrays(si)
			var dv: PackedVector3Array = da[Mesh.ARRAY_VERTEX]
			var dn: PackedVector3Array = da[Mesh.ARRAY_NORMAL]
			for i in range(0, dv.size() - 2, 3):
				if dn[i].y < -0.99 and dn[i + 1].y < -0.99 and dn[i + 2].y < -0.99:
					under_tris += 1
					if (dv[i + 1] - dv[i]).cross(dv[i + 2] - dv[i]).y <= 0.000001:
						under_ok = false
	var deck_top_ok: bool = top != null and mat_ok and nrm_ok and uv_ok and wind_ok and top_tris >= 2 and under_tris >= 1 and under_ok and (Streamer.deck_top_segs - ts0) >= 2 and uv_metric_ok and tri_ok
	print("SMOKE DECKASPHALT mesh=%s mat=%s normals_up=%s wind_up=%s tris=%d uv=%s uvm=%s flat=%s under_tris=%d under_ok=%s ok=%s" % [top != null, mat_ok, nrm_ok, wind_ok, top_tris, uv_ok, uv_metric_ok, tri_ok, under_tris, under_ok, deck_top_ok])
	# 12-31 (owner: «سطحش خیلی اعوجاج داره»): a folded deck (a ramp that doubles back > 90°, 36 of 265
	# decks) is cut at the U-turn, keeps its flat top, rebuilds a ramp to the ground and has no segment
	# turning back and no over-stretched miter
	var fdp := Streamer._deck_path([0, 8.0, [0.0, 0.0, 0.0, 10.0, 0.8, 0.0, 20.0, 1.6, 0.0, 10.0, 2.4, 0.0, 0.0, 3.2, 0.0, -10.0, 6.0, 0.0, -25.0, 6.0, 0.0]])
	var fpts: Array = fdp["pts"]
	var fside: Array = fdp["side"]
	var f_rev := false
	for i in range(1, fpts.size() - 1):
		var fa: Vector3 = fpts[i - 1]
		var fb: Vector3 = fpts[i]
		var fc: Vector3 = fpts[i + 1]
		if Vector2(fb.x - fa.x, fb.z - fa.z).normalized().dot(Vector2(fc.x - fb.x, fc.z - fb.z).normalized()) < 0.0:
			f_rev = true
	var f_mit := true
	for v: Vector3 in fside:
		if v.length() > 1.34:
			f_mit = false
	var fold_ok: bool = not f_rev and f_mit and fpts.size() == 4 and absf((fpts[0] as Vector3).y) < 0.001 \
		and absf((fpts[fpts.size() - 1] as Vector3).y - 6.0) < 0.001
	print("SMOKE DECKFOLD pts=%d rev=%s miter=%s y0=%.2f y1=%.2f ok=%s" % [fpts.size(), str(f_rev), str(f_mit), (fpts[0] as Vector3).y, (fpts[fpts.size() - 1] as Vector3).y, fold_ok])
	if not fold_ok:
		return "deck fold"
	var pier_ok: bool = Streamer.piers_on_road == 0 and (Streamer.piers_moved - pm0) >= 1 and (Streamer.piers_built - pb0) >= 2
	print("SMOKE PIERCLEAR built=%d moved=%d skipped=%d on_road=%d ok=%s" % [Streamer.piers_built - pb0, Streamer.piers_moved - pm0, Streamer.piers_skipped - ps0, Streamer.piers_on_road, pier_ok])
	# ---- 4) dead car on the synthetic deck: the player can get out onto the deck top
	var save_pos := player.global_position
	var save_yaw := player.yaw
	if player.car != null:
		player.leave(true)
		player.busy = 0.0
	var ec := Car.new()
	add_child(ec)
	ec.setup("tara", Color(0.9, 0.9, 0.9), false)
	ec.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(5030.0, 6.0, 5000.0))
	ec.mode = Car.Mode.PLAYER
	ec.health = 0.0
	var dead_ok: bool = ec.engine_off
	player.enter(ec, true)
	player.busy = 0.0
	player.leave()
	var k := 0
	while player.busy > 0.0 and k < 400:
		player._transition(1.0 / 60.0)
		k += 1
	var trapped: bool = player.car != null or player.busy > 0.0
	var ppos := player.global_position
	var dinfo := Streamer.deck_y_clear(ppos, Vector3.ZERO, 6.0)
	var on_deck: bool = dinfo[0] >= 0.0 and absf(ppos.y - (float(dinfo[0]) + Streamer.DECK_TOP_LIFT)) < 0.05
	var in_bounds: bool = dinfo[0] >= 0.0 and float(dinfo[1]) >= 0.25
	var exit_ok: bool = dead_ok and not trapped and on_deck and in_bounds
	print("SMOKE DECKEXIT engine_off=%s trapped=%s on_deck=%s clear=%.2f y=%.2f ok=%s" % [dead_ok, trapped, on_deck, float(dinfo[1]), ppos.y, exit_ok])
	remove_child(ec)
	ec.queue_free()
	Streamer._deck_add("_test_deck", {})
	remove_child(node)
	node.queue_free()
	player.global_position = save_pos
	player.yaw = save_yaw
	# ---- 5) pedestrian overpasses (built by City.build)
	# 12-31 (owner: Arash should walk up the stairs and cross on top): collision body + downward rays
	# confirming a standing surface on the walkway and at the stair foot, middle and top.
	var op_rays := 0
	var op_ray_ok: bool = City.overpass_probes.size() >= 4 and City.overpass_col_tris >= 84
	var op_body := get_node_or_null("PedOverpassBody") as StaticBody3D
	var op_col_ok: bool = op_body != null and op_body.collision_layer == 1 and op_body.get_child_count() >= City.overpass_piers + 1
	for pr in City.overpass_probes:
		var pt: Vector3 = pr[0]
		var ey: float = float(pr[1])
		var q := PhysicsRayQueryParameters3D.create(pt + Vector3(0, ey + 1.5, 0), pt + Vector3(0, ey - 1.5, 0))
		q.collision_mask = 1
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and absf((hit["position"] as Vector3).y - ey) < 0.25:
			op_rays += 1
		else:
			op_ray_ok = false
	var op_ok: bool = City.overpass_count >= 6 and City.overpass_lanes_blocked == 0 and City.overpass_piers >= 12 and City.overpass_tris > 0 \
		and City.OVERPASS_DEGS.size() == 4 and City.OVERPASS_SPOTS.size() == 6 and op_col_ok and op_ray_ok
	print("SMOKE OVERPASS count=%d piers=%d lanes_blocked=%d tris=%d col_tris=%d col_body=%s rays=%d/%d ok=%s" % [City.overpass_count, City.overpass_piers, City.overpass_lanes_blocked, City.overpass_tris, City.overpass_col_tris, str(op_col_ok), op_rays, City.overpass_probes.size(), op_ok])
	if not deck_top_ok:
		return "deck asphalt top: mesh=%s mat=%s normals=%s uv=%s" % [top != null, mat_ok, nrm_ok, uv_ok]
	if not pier_ok:
		return "pier clearance: on_road=%d skipped=%d moved=%d" % [Streamer.piers_on_road, Streamer.piers_skipped - ps0, Streamer.piers_moved - pm0]
	if not exit_ok:
		return "deck exit: dead=%s trapped=%s on_deck=%s clear=%.2f" % [dead_ok, trapped, on_deck, float(dinfo[1])]
	if not op_ok:
		return "overpass: count=%d lanes_blocked=%d piers=%d tris=%d col_tris=%d col_body=%s rays=%d/%d" % [City.overpass_count, City.overpass_lanes_blocked, City.overpass_piers, City.overpass_tris, City.overpass_col_tris, str(op_col_ok), op_rays, City.overpass_probes.size()]
	return ""

## 12-31 bundle checks: white reverse lamps on in reverse gear, GTA-style sprint stamina, bouncing pooled
## crash sparks, light hood smoke from damage stage 2, and the custom local radio folder.
func _polish_1231_test() -> String:
	# ---- 1) reverse lamps: white patches on as soon as reverse is engaged (even at a standstill)
	var rc := Car.new()
	add_child(rc)
	rc.setup("tara", Color(0.9, 0.95, 0.95), false)
	rc.mode = Car.Mode.PARKED
	rc.speed = 0.0
	rc._prev_speed = 0.0
	rc._brake_hold = 0.0
	rc._thr = -1.0
	rc._reverse_lamps()
	var rev_stand: bool = rc._rev_lamps != null and rc._rev_lamps.visible and not rc._brake_lamps.visible
	rc._thr = 0.0
	rc.speed = 0.0
	rc._prev_speed = 0.0
	rc._reverse_lamps()
	var rev_off: bool = rc._rev_lamps != null and not rc._rev_lamps.visible
	rc.speed = -2.0
	rc._prev_speed = -2.0
	rc._reverse_lamps()
	var rev_roll: bool = rc._rev_lamps != null and rc._rev_lamps.visible
	rc._thr = 1.0
	rc.speed = 5.0
	rc._prev_speed = 5.0
	rc._brake_hold = 0.0
	rc._reverse_lamps()
	var rev_fwd: bool = rc._rev_lamps != null and not rc._rev_lamps.visible
	var rev_night: bool = rc._rev_lamps != null and not rc._night_nodes.has(rc._rev_lamps)
	var rev_white := false
	var rev_face := false
	var rev_verts := 0
	if rc._rev_lamps != null and rc._rev_lamps.mesh != null and rc._rev_lamps.mesh.get_surface_count() == 1:
		var ra := rc._rev_lamps.mesh.surface_get_arrays(0)
		var rv: PackedVector3Array = ra[Mesh.ARRAY_VERTEX]
		var rcol: PackedColorArray = ra[Mesh.ARRAY_COLOR] if ra[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		rev_verts = rv.size()
		rev_white = rcol.size() == rv.size() and rv.size() >= 12
		for c in rcol:
			if c.r < 0.95 or c.g < 0.95 or c.b < 0.9:
				rev_white = false
				break
		# facing rear (+Z): Godot's front face is clockwise, the cross points opposite the outward (+Z),
		# so cross.z < 0 on every triangle
		rev_face = rv.size() >= 12
		for i in range(0, rv.size() - 2, 3):
			if (rv[i + 1] - rv[i]).cross(rv[i + 2] - rv[i]).z >= 0.0:
				rev_face = false
				break
	var rev_ok: bool = rev_stand and rev_off and rev_roll and rev_fwd and rev_night and rev_white and rev_face
	print("SMOKE REVERSE standstill=%s off=%s rolling=%s fwd_off=%s day_night=%s white=%s faces_rear=%s verts=%d ok=%s" % [rev_stand, rev_off, rev_roll, rev_fwd, rev_night, rev_white, rev_face, rev_verts, rev_ok])
	remove_child(rc)
	rc.queue_free()
	# ---- 2) sprint stamina (player.stamina_step driven directly, deterministic 0.05 s steps)
	var ps := player.stamina
	var pe := player.exhausted
	var psp := player.sprint_s
	player.stamina = 1.0
	player.exhausted = false
	var t_sprint := 0.0
	var all_fast := true
	while player.stamina > 0.0 and t_sprint < 30.0:
		all_fast = all_fast and player.stamina_step(0.05, true, true)
		t_sprint += 0.05
	var lock_ok: bool = player.exhausted and player.stamina <= 0.0001 and not player.stamina_step(0.05, true, true)
	var t_walk := 0.0
	while player.exhausted and t_walk < 10.0:
		player.stamina_step(0.05, false, true)
		t_walk += 0.05
	var walk_unlock: bool = not player.exhausted and player.stamina_step(0.05, true, true)
	player.stamina = 0.0
	player.exhausted = true
	var t_stand := 0.0
	var t_full := 0.0
	var got_unlock := -1.0
	while player.stamina < 0.999 and t_full < 20.0:
		player.stamina_step(0.05, false, false)
		t_full += 0.05
		if got_unlock < 0.0 and not player.exhausted:
			got_unlock = t_full
	var ui_ok := true
	var ui_ring := false
	if ui.buttons.has("sprint") and ui.buttons["sprint"].is_visible_in_tree():
		ui_ring = true
		ui.stamina = 1.0
		ui.stamina_locked = false
		ui._check_btn_bg()
		var sig_full: int = ui._bg_sig
		ui.stamina = 0.4
		ui._check_btn_bg()
		var sig_mid: int = ui._bg_sig
		ui.stamina_locked = true
		ui._check_btn_bg()
		var sig_lock: int = ui._bg_sig
		ui.stamina = 1.0
		ui.stamina_locked = false
		ui._check_btn_bg()
		ui_ok = sig_full != sig_mid and sig_mid != sig_lock
	var st_ok: bool = all_fast and t_sprint >= 6.0 and t_sprint <= 10.0 and lock_ok and walk_unlock and t_walk >= 1.0 and t_walk <= 2.2 \
		and got_unlock > 0.0 and got_unlock < t_walk and t_full >= 3.5 and t_full <= 6.0 and ui_ok
	print("SMOKE STAMINA sprint_s=%.2f locked=%s walk_unlock_s=%.2f stand_unlock_s=%.2f full_s=%.2f ui_ring=%s ui_ok=%s ok=%s" % [t_sprint, lock_ok, t_walk, got_unlock, t_full, ui_ring, ui_ok, st_ok])
	player.stamina = ps
	player.exhausted = pe
	player.sprint_s = psp
	# ---- 3) bouncing crash sparks: one tiny pooled MultiMesh, sparks bounce on the road, capped count
	var sp_parent := Node3D.new()
	add_child(sp_parent)
	for k in 5:
		CarFx.burst(sp_parent, Vector3(0, 0.55, 0), Vector3(0, 0, 0), 12.0)
	var sparks: Array = CarFx._pool.get("spark", [])
	var sb: CarFx.SparkBurst = null
	if not sparks.is_empty():
		sb = sparks[int(CarFx._next.get("spark", 0)) % sparks.size()] as CarFx.SparkBurst
	var sp_cap: bool = sparks.size() <= CarFx.POOL and sb != null and sb.active and sb.multimesh != null and sb.multimesh.instance_count == CarFx.SparkBurst.SPARK_N and sb.multimesh.instance_count <= 20
	var sp_col := false
	if sb != null:
		var c0 := sb.tint
		sp_col = c0.r > 0.9 and c0.g > 0.35 and c0.g <= c0.r and c0.b < 0.85 and c0.a > 0.5
	var sp_in := false
	if sb != null:
		var a_start: float = sb.tint.a
		for i in 30:
			sb.step(0.02)
		sp_in = sb.bounces > 0 and sb.active and sb.tint.a < a_start
		for p in sb.pos:
			if p.y < sb.floor_y - 0.001:
				sp_in = false
		for i in 60:
			sb.step(0.02)
	var sp_done: bool = sb != null and not sb.active and not sb.visible
	var sp_live := CarFx.live_particles()
	var sp_ok: bool = sp_cap and sp_col and sp_in and sp_done and sp_live <= CarFx.POOL * 62
	print("SMOKE SPARK pooled=%d cap=%s color=%s bounces=%d on_road=%s done=%s live=%d ok=%s" % [sparks.size(), sp_cap, sp_col, sb.bounces if sb != null else 0, sp_in, sp_done, sp_live, sp_ok])
	remove_child(sp_parent)
	sp_parent.queue_free()
	# ---- 4) light hood smoke from damage stage 2, greyer at 3, dark at 4, gone on repair
	var hc := Car.new()
	add_child(hc)
	hc.setup("tara", Color(0.8, 0.8, 0.8), false)
	hc.mode = Car.Mode.PARKED
	hc.damage_level = 2
	hc._show_damage()
	var h2: bool = hc._smoke != null and hc._smoke.emitting and hc._smoke.amount == 8 and hc._smoke.color.r > 0.8 and hc._smoke.color.a < 0.6 and hc._smoke.scale_amount_max <= 1.05
	var a2: int = hc._smoke.amount if hc._smoke != null else 0
	var c2: Color = hc._smoke.color if hc._smoke != null else Color.BLACK
	hc.damage_level = 3
	hc._show_damage()
	var h3: bool = hc._smoke != null and hc._smoke.emitting and hc._smoke.amount == 24 and hc._smoke.color.r > 0.5 and hc._smoke.color.r < 0.7
	hc.damage_level = 4
	hc._show_damage()
	var h4: bool = hc._smoke != null and hc._smoke.emitting and hc._smoke.amount == 40 and hc._smoke.color.r < 0.2
	hc.repair()
	var h0: bool = hc._smoke == null
	var hood_ok: bool = h2 and h3 and h4 and h0
	print("SMOKE HOODSMOKE stage2=%s (amount=%d col=%s) stage3=%s stage4=%s repaired=%s ok=%s" % [h2, a2, c2, h3, h4, h0, hood_ok])
	remove_child(hc)
	hc.queue_free()
	# ---- 5) custom local radio: empty folder = silent no-op; a dropped wav is listed and played
	DirAccess.make_dir_recursive_absolute("user://radio")
	var wpath := "user://radio/_smoke_tone.wav"
	var base_n := Music.local_tracks().size()
	var wav := PackedByteArray()
	wav.resize(44 + 800)
	wav.fill(0)
	wav.encode_u32(0, 0x46464952)   # RIFF
	wav.encode_u32(4, 36 + 800)
	wav.encode_u32(8, 0x45564157)    # WAVE
	wav.encode_u32(12, 0x20746D66)   # fmt 
	wav.encode_u32(16, 16)
	wav.encode_u16(20, 1)            # PCM
	wav.encode_u16(22, 1)            # mono
	wav.encode_u32(24, 8000)
	wav.encode_u32(28, 16000)
	wav.encode_u16(32, 2)
	wav.encode_u16(34, 16)
	wav.encode_u32(36, 0x61746164)   # data
	wav.encode_u32(40, 800)
	var wf := FileAccess.open(wpath, FileAccess.WRITE)
	wf.store_buffer(wav)
	wf.close()
	Music.refresh_local()
	var found := Music.local_tracks().has(wpath)
	var enter_ok := Music.next_station("east") == "local"
	var pl := Music.stream("local") as AudioStreamPlaylist
	var pl_ok: bool = pl != null and pl.stream_count >= 1 and pl.get_list_stream(0) != null
	var leave_ok := Music.next_station("local") == ""
	DirAccess.remove_absolute(wpath)
	Music.refresh_local()
	var gone := not Music.local_tracks().has(wpath) and Music.local_tracks().size() == base_n
	var silent_ok := true
	if base_n == 0:
		silent_ok = Music.stream("local") == null and Music.next_station("east") == "" and Music.next_station("drive") == "chase" and Music.next_station("") == "calm"
	var mm := Music.new()
	add_child(mm)
	mm.play("local")
	var noop_ok: bool = mm.current == ""
	mm.play("east")
	var east_ok: bool = mm.current == "east"
	mm.play("")
	remove_child(mm)
	mm.queue_free()
	Music.refresh_local()
	var radio_ok: bool = found and enter_ok and pl_ok and leave_ok and gone and silent_ok and noop_ok and east_ok
	print("SMOKE RADIOLOCAL base=%d found=%s enter=%s playlist=%s leave=%s gone=%s empty_noop=%s east=%s ok=%s" % [base_n, found, enter_ok, pl_ok, leave_ok, gone, silent_ok and noop_ok, east_ok, radio_ok])
	if not rev_ok:
		return "reverse lamps: stand=%s off=%s rolling=%s fwd=%s night=%s white=%s face=%s" % [rev_stand, rev_off, rev_roll, rev_fwd, rev_night, rev_white, rev_face]
	if not st_ok:
		return "stamina: sprint=%.2f walk=%.2f stand=%.2f full=%.2f ui=%s" % [t_sprint, t_walk, got_unlock, t_full, ui_ok]
	if not sp_ok:
		return "crash sparks: cap=%s color=%s bounce=%s done=%s live=%d" % [sp_cap, sp_col, sp_in, sp_done, sp_live]
	if not hood_ok:
		return "hood smoke: stage2=%s stage3=%s stage4=%s repaired=%s" % [h2, h3, h4, h0]
	if not radio_ok:
		return "local radio: found=%s enter=%s playlist=%s leave=%s gone=%s empty=%s east=%s" % [found, enter_ok, pl_ok, leave_ok, gone, silent_ok and noop_ok, east_ok]
	return ""

## F2: no car shows a light on its roof (it read as a police beacon): every built car model's head, tail
## and brake lamps sit in the lower 60% of its body, and no car node is a beacon, siren or light bar.
func _roof_light_test() -> String:
	var worst := ""
	var worst_r := 0.0
	var n := 0
	for mdl in Car._lamp_meshes:
		var lm: Array = Car._lamp_meshes[mdl]
		if lm.size() < 7 or bool(lm[6]):
			continue   # a motorbike's lamp is on its handlebars, high on a low body
		var h: float = float(lm[5]) - float(lm[4])
		if h <= 0.1:
			continue
		for k in [0, 3]:
			var mesh := lm[k] as ArrayMesh
			if mesh == null or mesh.get_surface_count() == 0:
				continue
			var top := mesh.get_aabb().end.y
			var r := (top - float(lm[4])) / h
			n += 1
			if r > worst_r:
				worst_r = r
				worst = str(mdl)
	var named := 0
	var all: Array[Car] = []
	all.append_array(cars)
	all.append_array(traffic)
	for c in all:
		if c.visual == null:
			continue
		for nd in c.visual.find_children("*", "Node3D", true, false):
			var nm := String(nd.name).to_lower()
			if nm.contains("siren") or nm.contains("beacon") or nm.contains("lightbar") or nm.contains("police") or nm.contains("strobe"):
				named += 1
	print("SMOKE ROOFLIGHT lamp_meshes=%d highest=%.2f of body (%s) beacon_nodes=%d pride=%s" % [n, worst_r, worst, named, Car._lamp_meshes.has("pride")])
	if n == 0 or worst_r > Car.LAMP_MAX_UP + 0.12 or named > 0:
		return "roof light: lamp at %.2f of the body height on %s, %d beacon nodes" % [worst_r, worst, named]
	return ""

## F1: the green-and-yellow median railing only on qualifying avenues (Azadi Street BRT, wide roads),
## none elsewhere; it is solid (a car driven at it full throttle stops short), and no street-traffic lane
## (graph.json edges, Car.LANE_OFF to the right) passes within a car's half width of it.
func _railing_test() -> String:
	var bad := 0
	var good := 0
	var root := get_node_or_null("MedianBarriers")
	if root == null:
		return "railing: no MedianBarriers node"
	for o in railing_panels:
		var ok := false
		for deg in RAILING_AVENUES:
			var a := deg_to_rad(deg)
			var dir := Vector3(cos(a), 0, -sin(a))
			var side := Vector3(-dir.z, 0, dir.x)
			var rel := o - Geo.ring_point(a, Geo.ROAD_W - 2.0)
			if absf(rel.dot(side)) < Geo.AVENUE_W * 0.5 and rel.dot(dir) > 0.0 and rel.dot(dir) < Geo.AVENUE_LEN:
				ok = true
		if ok:
			good += 1
		else:
			bad += 1
	var body := root.get_node_or_null("RailingBody") as StaticBody3D
	var shapes := body.get_child_count() if body else 0
	# street-traffic lanes against every solid piece
	var g: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/graph.json", FileAccess.READ).get_as_text())
	var pts: Array = g["points"]
	var crossing := 0
	for e: Array in g["edges"]:
		for pair in [[int(e[0]), int(e[1])], [int(e[1]), int(e[0])]]:
			var a2 := Vector2(pts[pair[0]][0], pts[pair[0]][1])
			var b2 := Vector2(pts[pair[1]][0], pts[pair[1]][1])
			var dv := b2 - a2
			if dv.length() < 0.01:
				continue
			var r := Vector2(-dv.y, dv.x).normalized() * Car.LANE_OFF
			for k in 21:
				var q := a2 + dv * (k / 20.0) + r
				for sg: Array in railing_segs:
					var pa := Vector2((sg[0] as Vector3).x, (sg[0] as Vector3).z)
					var pb := Vector2((sg[1] as Vector3).x, (sg[1] as Vector3).z)
					var cp := Geometry2D.get_closest_point_to_segment(q, pa, pb)
					if cp.distance_to(q) < 0.85 + RAILING_THICK * 0.5 + 0.1:
						crossing += 1
	# a car at full throttle straight at the railing from 6 m
	var c := cars[3]
	var sg0: Array = railing_segs[0] if railing_segs.size() > 0 else [Vector3.ZERO, Vector3.ZERO]
	var mid: Vector3 = ((sg0[0] as Vector3) + (sg0[1] as Vector3)) * 0.5
	var along := ((sg0[1] as Vector3) - (sg0[0] as Vector3)).normalized()
	var across := Vector3(-along.z, 0, along.x)   # from the railing toward the eastbound lane
	# run 435: the car stood still (max 0.0 m/s); its state before the test, then a clean car (the test is
	# about the railing, not about what earlier tests did to cars[3])
	print("RAILING car %s dead=%s flipped=%s start_t=%.2f mask=%d health=%.0f mode=%d" % [c.model, c.dead, c.flipped, c._start_t, c.collision_mask, c.health, c.mode])
	if c.dead or c.health < 50.0:
		c.repair()
	c.flipped = false
	c._start_t = 0.0
	c.global_transform = Transform3D(Basis.looking_at(-across, Vector3.UP), mid + across * 6.0 + Vector3(0, 0.1, 0))
	c.speed = 0.0
	c.knock = Vector3.ZERO
	c.knock_spin = 0.0
	c.steer = 0.0
	c.yaw_rate = 0.0
	c.velocity = Vector3.ZERO
	var others: Array[Car] = []
	others.append_array(traffic)
	others.append_array(street_cars)
	others.append_array(cars)
	others.erase(c)
	for t0 in others:
		c.add_collision_exception_with(t0)
	c.add_collision_exception_with(player)
	var max_v := 0.0
	for i in 150:
		c.drive(1.0, 0.0, 1.0 / 60.0)
		max_v = maxf(max_v, absf(c.speed))
		await get_tree().physics_frame
	for t0 in others:
		c.remove_collision_exception_with(t0)
	c.remove_collision_exception_with(player)
	var side_now := (c.global_position - mid).dot(across)
	print("SMOKE RAILING on_qualifying=%d elsewhere=%d shapes=%d lane_hits=%d car_side=%.2f m (max %.1f m/s)" % [good, bad, shapes, crossing, side_now, max_v])
	if bad != 0 or good < int(80.0 * (Geo.AVENUE_LEN - RAILING_START - RAILING_END_GAP) / 200.0):   # roads stage 3: scales with the mouth
		return "railing: %d panels off the qualifying avenues (%d on)" % [bad, good]
	if shapes < 1 or shapes > 8:
		return "railing: %d collision shapes" % shapes
	if crossing != 0:
		return "railing: %d traffic lane points within a car of the railing" % crossing
	if side_now < RAILING_THICK * 0.5 + 0.8 or max_v < 3.0:
		return "railing: the car went through it (%.2f m on its side, max %.1f m/s)" % [side_now, max_v]
	return ""

func _borrow_test() -> String:
	if player.car:
		player.leave(true)
	var c: Car = null
	for t in traffic:
		if t.mode == Car.Mode.TRAFFIC and not t.is_bike and t.path.size() < 2 and not street_cars.has(t) and t.knock == Vector3.ZERO:
			c = t   # a ring car round the square (always on the road)
			break
	if c == null:
		return "borrow: no traffic car"
	c.speed = c.cruise
	player.global_position = c.global_transform * Vector3(-(c.half_w + 1.4), 0.3, -0.5)
	player.velocity = Vector3.ZERO
	_drivers_t = 0.0
	await get_tree().physics_frame
	await get_tree().process_frame
	var nc := _nearest_car()
	if _can_borrow(nc):
		c = nc   # a car in the next lane may be nearer: the button takes the nearest
	var had_driver := false
	for d: Dictionary in _drivers:
		had_driver = had_driver or d["car"] == c
	var v0 := c.speed
	_on_button("car")
	if _borrow.is_empty() or _borrow["car"] != c:
		return "borrow: the car button did not ask the traffic car (nearest %s)" % [_nearest_car()]
	var n := 0
	var drove := false
	while not _borrow.is_empty() and n < 3000:
		await get_tree().physics_frame
		n += 1
		if player.car == c and player.busy <= 0.0:   # B5: Arash drives off, as a player would
			if not drove:
				drove = true
				# 12-31 deep audit (smoke time: CI's 300 s): while the driver is in the camera's view he strolls
				# on in 10 m walks (up to 40-60 m: 30-45 s of the test — the slow run that hit the CI timeout).
				# Drive on round the ring to the far side, as a player would: he is then well over 45 m from
				# the camera and fades at once by the same rule (unseen or over 45 m).
				var la := c.lane_angle + PI   # the far side of the ring (about 380 m from where he got out)
				c.global_transform = Transform3D(Basis.looking_at(Geo.ring_tangent(la, c.lane_grow), Vector3.UP), Geo.ring_point(la, c.lane_grow))
				c.reset_physics_interpolation()
				player.global_position = c.global_position
			c.drive(0.5, 0.0, 1.0 / 60.0)
	while player.busy > 0.0 and n < 3200:
		await get_tree().physics_frame
		n += 1
	var said: Array = borrow_log.get("said", [])
	var in_car := player.car == c
	var out_d: float = borrow_log.get("driver_d", 0.0)
	print("SMOKE BORROW seated_driver=%s v0=%.1f stopped=%s said=%s driver_out=%.1f m in_car=%s left_traffic=%s traffic=%d frames=%d" % [
		had_driver, v0, borrow_log.get("stopped", false), said, out_d, in_car, not traffic.has(c) and cars.has(c), traffic.size(), n])
	var ok: bool = borrow_log.get("stopped", false) and said == ["ask", "yes"] and out_d > 2.0 and in_car and not traffic.has(c) and had_driver
	# B5: the driver's hands reached for the wheel while seated, he joined the walkers on the sidewalk,
	# his feet were kept on the ground while getting out, and the ring car that replaced him came in unseen
	var joined: bool = borrow_log.get("joined", false)
	var in_walkers := false
	for w: Dictionary in street_walkers.walkers:
		if (w["body"] as Person).reach_w == 0.0 and w["body"] == borrow_log.get("drv_body"):
			in_walkers = true
	# on Azadi Square there is no street-walker sidewalk line: there he walks on along the pavement and
	# fades only out of the camera's view or 45 m away
	var strolled: float = borrow_log.get("strolled", 0.0)
	var fade_seen: bool = borrow_log.get("fade_seen", false)
	print("SMOKE LENDER reach=%s joined=%s in_walkers=%s strolled=%.0f m fade_seen=%s sink_fixed=%.2f m ring_unseen=%s walkers=%d note=%s" % [borrow_log.get("reach", false), joined, in_walkers,
		strolled, fade_seen, float(borrow_log.get("sink_fixed", 0.0)), borrow_log.get("ring_unseen", "n/a"), street_walkers.walkers.size(), street_walkers.adopt_note])
	var gone_ok := (joined and in_walkers) or (not joined and not fade_seen and borrow_log.has("fade_seen"))
	ok = ok and borrow_log.get("reach", false) and gone_ok and street_walkers.walkers.size() == street_walkers.COUNT \
		and borrow_log.get("ring_unseen", true) != false
	if player.car:
		player.leave(true)
	if not ok:
		return "borrow: stopped=%s said=%s driver_out=%.1f in_car=%s driver_seated=%s" % [borrow_log.get("stopped", false), said, out_d, in_car, had_driver]
	return ""

## Task 11 smoke: the lit junctions (main / side), the lamps built round one, and two street cars sent
## along an approach on red: the first stops within 10 m before the stop line, the second queues behind
## it; on green the first drives on.
func _lights_test() -> String:
	var nj := TrafficLights.centers.size()
	if nj == 0 or lights == null:
		return "lights: no junction data"
	if player.car:
		player.leave(true)
	var astar: AStar3D = ui.map.astar
	# the lit approach nearest the player with 90 m of plain road behind it (not Enghelab's own)
	var pick: Array = []
	var best := INF
	for ji in nj:
		if TrafficLights.kinds[ji] == 2:
			continue
		var d := TrafficLights.centers[ji].distance_to(Vector2(player.global_position.x, player.global_position.z))
		if d > best:
			continue
		for r: Array in TrafficLights.rows[ji]:
			if int(r[7]) == 0:
				continue
			var back := PackedInt64Array([int(r[1]), int(r[0])])
			var run := astar.get_point_position(int(r[0])).distance_to(astar.get_point_position(int(r[1])))
			while run < 90.0 and back.size() < 40:
				var cur := back[back.size() - 1]
				var prev := back[back.size() - 2]
				var nb := astar.get_point_connections(cur)
				if nb.size() != 2:
					break
				var nx: int = nb[0] if nb[1] == prev else nb[1]
				run += astar.get_point_position(cur).distance_to(astar.get_point_position(nx))
				back.append(nx)
			if run < 90.0:
				continue
			var exit := -1
			for nb in astar.get_point_connections(int(r[1])):
				if nb != int(r[0]) and not TrafficLights.approaches.has(int(r[1]) * 65536 + nb):
					exit = nb
			if exit < 0:
				for nb in astar.get_point_connections(int(r[1])):
					if nb != int(r[0]):
						exit = nb
			if exit < 0:
				continue
			back.reverse()
			back.append(exit)
			pick = [ji, r, back]
			best = d
			break
	if pick.is_empty():
		return "lights: no approach with 90 m of road behind it"
	var ji: int = pick[0]
	var row: Array = pick[1]
	var ids: PackedInt64Array = pick[2]
	var phase := int(row[2])
	var cars2: Array[Car] = []
	for k in street_cars.size():
		var c: Car = street_cars[k]
		if k < street_active and c.mode == Car.Mode.TRAFFIC and c.knock == Vector3.ZERO and not c.is_bike and cars2.size() < 2:
			cars2.append(c)
	if cars2.size() < 2:
		return "lights: no two street cars"
	# 12-31 night: keep the other street cars off the test approach (a normal car coming to the same red
	# light could stop right ahead of the test car and hold it on green; 2 of 4 local runs failed so).
	for c: Car in street_cars:
		if c != cars2[0] and c != cars2[1]:
			c.path = PackedVector3Array()
			c.speed = 0.0
			c.global_position = Vector3(0, -55, 0)
			c.set_meta("test_hold", true)
	var keep_pos := player.global_position
	var jc := Vector3(TrafficLights.centers[ji].x, 0, TrafficLights.centers[ji].y)
	var pole := Vector3(float(row[4]), 0, float(row[5]))
	player.global_position = pole + (pole - jc).normalized() * 3.0 + Vector3(0, 0.3, 0)
	player.velocity = Vector3.ZERO
	streamer.stream_now(jc)
	lights.rebuild(jc)
	var lamps := lights.lamps_shown
	# red for this direction for the next 15.5 s
	TrafficLights.clock = fposmod(16.5 - TrafficLights.offsets[ji] + phase * TrafficLights.HALF, TrafficLights.CYCLE)
	var route := PackedVector3Array()
	var side := PackedFloat32Array()
	for k in ids.size():
		route.append(astar.get_point_position(ids[k]))
		if k > 0:
			side.append(ui.map.lane_shift(ids[k - 1], ids[k]))
	var start_s := [0.0, 16.0]
	for q in 2:
		var c := cars2[q]
		c.path = route
		c.path_side = side
		# Review fix 1: one lane for both (the lane arrays of the car's last route are cleared, or the
		# second car could drive the other lane and never queue behind the first)
		c.path_lane2 = PackedFloat32Array()
		c.path_lk = PackedByteArray()
		c.set_meta("test_hold", true)
		TrafficLights.plan(c, ids)
		c.path_i = 0
		c.path_s = 0.0
		# start (stop line - 60 m) for the first car, 16 m behind it for the second
		var want: float = c.light_stops[0] - 60.0 - start_s[q] if c.light_stops.size() > 0 else 0.0
		while c.path_i < route.size() - 2 and c.light_cum[c.path_i + 1] < want:
			c.path_i += 1
		c.path_s = maxf(want - c.light_cum[c.path_i], 0.0)
		c._side = -1.0
		c._prev_d = Vector3.ZERO
		c.rejoin = 1.0
		c.speed = c.cruise
		c._follow_path(0.0, false)
	if cars2[0].light_stops.is_empty():
		return "lights: no stop line on the test route"
	var a := cars2[0]
	var b := cars2[1]
	var n := 0
	while n < 900:
		await get_tree().physics_frame
		n += 1
		if n > 120 and a.speed < 0.2 and b.speed < 0.2:
			break
	var line := a.light_stops[0]
	var a_gap := line - (a.light_cum[a.path_i] + a.path_s + a.half_l)
	var q_gap := a.global_position.distance_to(b.global_position)
	var red_state := TrafficLights.state(ji, phase)
	var stopped := a.speed < 0.3 and a_gap >= -0.5 and a_gap <= 10.0
	var queued := b.speed < 0.3 and q_gap < 12.0
	var p_red := a.global_position
	var _lb_name: String = str(b.lead_car.name) + ("(a)" if b.lead_car == a else "") if b.lead_car else "-"
	var _lb_y := b.yielding
	var _lb_yt := b.yield_t
	var _lb_h := b.held_light
	var _lb_pi := b.path_i
	var _lb_d := lead_ahead(b)
	var _lb_pos := b.global_position
	var a_v := a.speed
	var b_v := b.speed
	TrafficLights.clock = fposmod(0.5 - TrafficLights.offsets[ji] + phase * TrafficLights.HALF, TrafficLights.CYCLE)
	# 12-31 deep audit (smoke time): 8 s -> 5 s of green; from the line the first car covers 20+ m in 5 s
	for i in 150:
		await get_tree().physics_frame
	var moved := a.global_position.distance_to(p_red)
	var green_state := TrafficLights.state(ji, phase)
	print("SMOKE LIGHTS junctions=%d main=%d side=%d approaches=%d lamps_here=%d rebuild=%.2f ms junction=%d kind=%d red=%d: car stopped %.1f m before the line (v %.2f, %d frames), queue of 2 gap %.1f m (v %.2f); green=%d: moved %.1f m in 5 s" % [
		nj, TrafficLights.n_main, TrafficLights.n_side, TrafficLights.approaches.size(), lamps, lights.rebuild_us / 1000.0, ji, TrafficLights.kinds[ji],
		red_state, a_gap, a_v, n, q_gap, b_v, green_state, moved])
	for c in cars2:
		c.remove_meta("test_hold")
		c.path = PackedVector3Array()   # back to the street traffic's own routes
	for c: Car in street_cars:
		if c.has_meta("test_hold"):
			c.remove_meta("test_hold")
	player.global_position = keep_pos
	if TrafficLights.n_main < 30 or TrafficLights.n_side < 10 or lamps < 3:
		return "lights: %d main, %d side junctions, %d lamps" % [TrafficLights.n_main, TrafficLights.n_side, lamps]
	if not stopped or not queued or moved < 5.0:
		return "lights: stopped=%s (%.1f m) queued=%s (%.1f m) moved on green %.1f m (b: lead=%s yielding=%s yield_t=%.1f held=%s path=%d/%d lead_d=%s pos=%s; a pos=%s)" % [stopped, a_gap, queued, q_gap, moved,
			_lb_name, _lb_y, _lb_yt, _lb_h, _lb_pi, b.path.size(), _lb_d, _lb_pos, p_red]
	return ""

## 12-30 (owner: two parked cars clipped into each other at Azadi, «ماشین تصادف کرد و زد خاموش شده
## ولی کار میکرد»): no two parked cars overlap (length x width from CarModels.spec) in the ring row or
## in the loaded street-parked slots, and damage stage 4 really cuts throttle/reverse until repair.
func _park_overlap_test() -> String:
	var boxes := []   # [centre: Vector2, fwd: Vector2, half length, half width, tag]
	for c: Car in cars:
		if c.mode != Car.Mode.PARKED or c.global_position.y < -10.0 or c.half_l < 1.5:
			continue
		var yaw := c.global_rotation.y
		boxes.append([Vector2(c.global_position.x, c.global_position.z), Vector2(-sin(yaw), -cos(yaw)), c.half_l, c.half_w, c.model])
	for sl: Dictionary in streamer.parked_slots:
		if not is_instance_valid(sl.get("mi")) or not sl.has("xf"):
			continue
		var xf: Transform3D = sl["xf"]
		var sp: Dictionary = CarModels.spec(String(sl["mdl"]))
		if float(sp.get("len", 4.5)) < 3.0:
			continue
		var fz := -xf.basis.z
		boxes.append([Vector2(xf.origin.x, xf.origin.z), Vector2(fz.x, fz.z), float(sp["len"]) * 0.5, float(sp["wid"]) * 0.5, String(sl["mdl"])])
	var bad := 0
	var ex := ""
	for i in boxes.size():
		var a: Array = boxes[i]
		for k in range(i + 1, boxes.size()):
			var b: Array = boxes[k]
			if absf(a[0].x - b[0].x) > 14.0 or absf(a[0].y - b[0].y) > 14.0:
				continue
			if Streamer._obb_hit(a[0], a[1], a[2] - 0.05, a[3] - 0.05, b[0], b[1], b[2] - 0.05, b[3] - 0.05):
				bad += 1
				if ex == "":
					ex = "%s@%.1f,%.1f ~ %s@%.1f,%.1f" % [a[4], a[0].x, a[0].y, b[4], b[0].x, b[0].y]
	print("SMOKE PARKOVERLAP boxes=%d overlaps=%d skipped=%d %s" % [boxes.size(), bad, streamer.parked_skipped, ex])
	if bad > 0:
		return "parked cars overlap: %s" % ex
	return ""

func _engine_off_test() -> String:
	var c: Car = null
	for k: Car in cars:
		if k.mode == Car.Mode.PARKED and k.half_l >= 1.5 and not k.is_bike:
			c = k
			break
	if c == null:
		return "engine off: no parked car"
	var p0 := c.global_transform
	var h0 := c.health
	var d0 := c.damage_level
	for i in 20:
		c.take_hit(14.0, c.global_position + Vector3(0.8, 0.6, -1.8))
	c.speed = 0.0
	for i in 60:
		c.drive(1.0, 0.0, 1.0 / 60.0)
	var fwd_sp := absf(c.speed)
	for i in 60:
		c.drive(-1.0, 0.0, 1.0 / 60.0)
	var rev_sp := absf(c.speed)
	var off_ok: bool = c.engine_off and c.damage_level >= 4 and fwd_sp < 0.05 and rev_sp < 0.05
	c.repair()
	c.speed = 0.0
	for i in 60:
		c.drive(1.0, 0.0, 1.0 / 60.0)
	var run_sp := c.speed
	c.speed = 0.0
	c.global_transform = p0
	c.health = h0
	c.damage_level = d0
	c.repair()
	c.global_transform = p0
	print("SMOKE ENGINEOFF off=%s fwd=%.2f rev=%.2f after_repair=%.1f" % [off_ok, fwd_sp, rev_sp, run_sp])
	if not off_ok or run_sp < 1.0:
		return "engine off: off=%s fwd %.2f rev %.2f repair %.1f" % [off_ok, fwd_sp, rev_sp, run_sp]
	return ""

## Phase 10h smoke: walking up to a car parked along a street swaps in a real Car the button finds.
func _street_swap_test() -> String:
	var live: Array = streamer.parked_slots.filter(func(sl): return is_instance_valid(sl["mi"]))
	if live.is_empty():
		print("SMOKE STREETSWAP no street-parked slot loaded, skipped")
		return ""
	var slot: Dictionary = live[0]
	var keep := player.global_position
	var o: Vector3 = (slot["xf"] as Transform3D).origin
	player.global_position = o + Vector3(3.0, 0.0, 0.0)
	_swap_t = 0.0
	_swap_street_parked(1.0)
	var c: Car = slot.get("car")
	var found := _nearest_car()
	var ok: bool = c != null and found == c and c.model == String(slot["mdl"])
	if c:
		_unswap(c)
	player.global_position = keep
	print("SMOKE STREETSWAP model=%s swapped=%s nearest=%s" % [slot["mdl"], c != null, ok])
	# Phase 10k: catalog building models placed in the loaded cells (0 while the catalog is empty)
	var bld_nodes := 0
	for n in streamer.find_children("Bld_*", "MultiMeshInstance3D", true, false):
		bld_nodes += (n as MultiMeshInstance3D).multimesh.instance_count
	print("SMOKE BUILDINGS catalog=%d instances=%d" % [Buildings.CATALOG.size(), bld_nodes])
	# Phase 10m: the pack's street pieces (joub_chenar, kiosks, phone booths) in the loaded cells
	var prop := {"joub_chenar": 0, "news_kiosk": 0, "phone_booth": 0}
	var prop_mmi := 0
	for part in ["near", "far"]:
		for n in get_tree().get_nodes_in_group("street_props_" + part):
			prop_mmi += 1
			if part == "near":
				prop[String(n.get_meta("prop"))] += (n as MultiMeshInstance3D).multimesh.instance_count
	print("SMOKE STREETPROPS joub=%d kiosk=%d booth=%d multimeshes=%d planned joub=%d kiosk=%d booth=%d" % [prop["joub_chenar"], prop["news_kiosk"], prop["phone_booth"], prop_mmi, streamer.joub_total, streamer.kiosk_total, streamer.booth_total])
	# 10bw: the owner's street kit (StreetKit, placed offline into assets/map/k_*.json): every kind's
	# merged one-surface mesh, the props planned in the loaded tiles and their MultiMeshes (no frames awaited)
	var kit_mm := 0
	var kit_inst := 0
	for n in get_tree().get_nodes_in_group("street_kit"):
		kit_mm += 1
		kit_inst += int(n.get_meta("kit_count", 0))
	var kit_meshes := 0
	for k in StreetKit.ORDER:
		var km := StreetKit.mesh(k)
		if km != null and km.get_surface_count() == 1:
			kit_meshes += 1
	var kt := StreetKit.read_tile("res://assets/map/t_0_-1.json")
	print("SMOKE STREETKIT meshes=%d/%d planned=%d %s cell_meshes=%d props_in_them=%d tile_0_-1=%s" % [kit_meshes,
		StreetKit.ORDER.size(), Streamer.kit_total, str(Streamer.kit_kinds), kit_mm, kit_inst,
		str(kt.keys())])
	print("SMOKE PARKMODELS placed=%d in_tree=%d parks=%s blocks=%d" % [ParkModels.placed, get_tree().get_nodes_in_group("park_models").size(), str(ParkModels.data().get("parks", {}).keys()), (ParkModels.data().get("blocks", []) as Array).size()])
	var tree_mm := get_tree().get_nodes_in_group("park_trees").size()
	var td := ParkModels.tree_data()
	var t_planned: int = (td.get("boulevards", []) as Array).size()
	for pid in td.get("parks", {}):
		t_planned += (td["parks"][pid] as Array).size()
	print("SMOKE TREES placed=%d planned=%d multimeshes=%d" % [ParkModels.trees_placed, t_planned, tree_mm])
	if ParkModels.trees_placed < 30 or tree_mm < 2:
		return "park trees placed %d multimeshes %d" % [ParkModels.trees_placed, tree_mm]
	print("SMOKE MARKET signs_loaded=%d rows_planned=%d" % [get_tree().get_nodes_in_group("market_signs").size(), int(Streamer.kit_kinds.get("mkt", 0))])
	if kit_meshes != StreetKit.ORDER.size() or kt.get("rail", []).is_empty() or Streamer.kit_total == 0 or kit_mm == 0:
		return "street kit: meshes %d, planned %d" % [kit_meshes, Streamer.kit_total]
	return "" if ok else "street parked car not swapped in"

## Phase 10h smoke: at night a parked car shows no lamps and its headlamp glass is the dark twin;
## the same car lights up once driven and goes dark again when left; a traffic car is lit.
func _parked_lamps_test() -> String:
	day_night.set_hour(23.0)
	var c: Car = cars[0]
	var t: Car = traffic[0] if traffic.size() > 0 else null
	var parked_on := c._night_nodes.any(func(n): return n.visible)
	c.mode = Car.Mode.PLAYER
	var driven_on := c._night_nodes.is_empty() or c._night_nodes.any(func(n): return n.visible)
	c.mode = Car.Mode.PARKED
	var left_on := c._night_nodes.any(func(n): return n.visible)
	var traffic_on := t == null or t._night_nodes.is_empty() or t._night_nodes.any(func(n): return n.visible)
	var dark_glass := 0
	for mi in c._glass:
		for s in mi.mesh.get_surface_count():
			if Car._lit.has(mi.get_active_material(s)):
				dark_glass += 1
	day_night.set_hour(DayNight.START_HOUR)
	# 10bt: the rain starts, follows the camera and stops (no frames awaited)
	day_night.rain = 1.0
	day_night._rain_follow()
	var rain_ok: bool = day_night._rain_fx != null and day_night._rain_fx.emitting
	day_night.rain = 0.0
	day_night._rain_follow()
	print("SMOKE RAIN ok=%s stopped=%s" % [rain_ok, not day_night._rain_fx.emitting if day_night._rain_fx else false])
	if not rain_ok:
		push_error("SMOKE FAIL: rain")
	# 10bx: wet streets in the rain and the owner's kit sign for the street names
	Streamer.set_wet(1.0)
	var wet_ok := is_equal_approx(float((Streamer._road_mat as ShaderMaterial).get_shader_parameter("wet")), 1.0)
	Streamer.set_wet(0.0)
	var dry_ok := is_equal_approx(float((Streamer._road_mat as ShaderMaterial).get_shader_parameter("wet")), 0.0)
	print("SMOKE KIT10BX wet=%s dry=%s kit_sign=%s" % [wet_ok, dry_ok, Streamer.kit_sign_on])
	if not (wet_ok and dry_ok and Streamer.kit_sign_on):
		push_error("SMOKE FAIL: wet streets or kit sign")
	print("SMOKE PARKEDLAMPS parked=%s driven=%s left=%s traffic=%s dark_glass=%d" % [parked_on, driven_on, left_on, traffic_on, dark_glass])
	if parked_on or not driven_on or left_on or not traffic_on:
		return "parked lamps: parked=%s driven=%s left=%s traffic=%s" % [parked_on, driven_on, left_on, traffic_on]
	return ""

## Phase 10f smoke: each new car's GLB is in the build, has its four wheel_* nodes, stands in the parked
## row, can be driven, and is in the traffic pool.
## Phase 10ch: a Pride at 100 km/h with the wheel hard over rolls over; a Classic 190 does not.
## Traffic never rolls over.
func _rollover_test() -> String:
	var got := {}
	for m in ["pride", "benz190", "traffic"]:
		var c := Car.new()
		add_child(c)
		c.setup("pride" if m == "traffic" else m, Color(0.8, 0.8, 0.8), false)
		c.world = self
		c.global_transform = Transform3D(Basis(), Vector3(9000, 0, 9000))
		if m != "traffic":
			c.mode = Car.Mode.PLAYER
		c.handbrake = true   # review handling: only a handbrake turn at speed can still roll a car
		c.speed = 100.0 / 3.6
		var was := false
		for i in 90:
			c.drive(0.3, 1.0, 1.0 / 60.0)
			was = was or c.flipped
		got[m] = was
		var hd: Dictionary = CarModels.handling(c.model)
		print("SMOKE ROLLOVER %s flipped=%s speed_after=%.1f grip=%.1f flip=%.1f" % [m, was, c.speed, hd["grip"], hd["flip"]])
		c.queue_free()
	if not got["pride"] or got["benz190"] or got["traffic"]:
		return "rollover: pride=%s benz190=%s traffic=%s" % [got["pride"], got["benz190"], got["traffic"]]
	# Phase 10cj step 4b: how often the cheap Iranian cars tip over, over a sweep of speeds (60..140
	# km/h) and wheel inputs (0.3..1.0) held for 1.5 s. Before 4b this was ROLL_RATE_OLD of the tries.
	var tries := 0
	var flips := 0
	for m in ROLL_SWEEP_MODELS:
		for kmh in range(60, 150, 10):
			for st10 in range(3, 11):
				var c := Car.new()
				add_child(c)
				c.setup(m, Color(0.8, 0.8, 0.8), false)
				c.world = self
				c.global_transform = Transform3D(Basis(), Vector3(9000, 0, 9000))
				c.mode = Car.Mode.PLAYER
				c.speed = float(kmh) / 3.6
				var f := false
				for i in 90:
					c.drive(0.3, float(st10) / 10.0, 1.0 / 60.0)
					f = f or c.flipped
				tries += 1
				flips += 1 if f else 0
				c.queue_free()
	var rate := float(flips) / float(tries)
	print("SMOKE ROLLOVER sweep flips=%d tries=%d rate=%.3f old=%.3f ratio=%.2f" % [flips, tries, rate, ROLL_RATE_OLD, rate / ROLL_RATE_OLD])
	if rate > 0.02:   # review handling: no plain steering roll-over left (was ratio <= 0.3 and some flips)
		return "rollover sweep: rate %.3f (old %.3f)" % [rate, ROLL_RATE_OLD]
	return _handling_test()

## Review handling (owner, build 374): every car model at 60 and 120 km/h (or its top speed when lower)
## with the wheel hard over for 3 s: none rolls past 60 degrees, and at 120 km/h the foreign cars turn
## inside HANDLING_R_MAX metres (radius from the last 1.5 s: speed over yaw rate).
const HANDLING_R_MAX := 60.0
const FOREIGN_MODELS := ["benz190", "porsche930", "p3008", "fairlady", "dodge", "vgt"]
func _handling_test() -> String:
	var worst_roll := 0.0
	var worst_m := ""
	var foreign_r := 0.0
	var foreign_m := ""
	var pride_r := 0.0
	var pride60_r := 0.0
	var n := 0
	var all: Array = []
	for k in CarModels.MODELS.keys() + CarModels.PREMIUM.keys() + CarModels.EXTRA.keys() + CarModels.VANS.keys():
		if not all.has(k):
			all.append(k)
	for m: String in all:
		var sp: Dictionary = CarModels.spec(m)
		if sp.get("bike", false):
			continue
		for kmh in [60.0, 120.0]:
			var v := minf(kmh, float(sp.get("top_kmh", 120.0))) / 3.6
			var c := Car.new()
			add_child(c)
			c.setup(m, Color(0.8, 0.8, 0.8), false)
			c.world = self
			c.global_transform = Transform3D(Basis(), Vector3(9000, 0, 9000))
			c.mode = Car.Mode.PLAYER
			c.speed = v
			var roll := 0.0
			var yaw0 := 0.0
			var sum_v := 0.0
			for i in 180:
				c.speed = v   # held at the test speed (the pedal alone would let some cars slow down)
				c.drive(0.3, 1.0, 1.0 / 60.0)
				roll = maxf(roll, 90.0 if c.flipped else rad_to_deg(absf(c._body_target.y)))   # drive() sets the body roll (_spin -> _body_motion)
				if i == 90:
					yaw0 = c.global_rotation.y
				if i >= 90:
					sum_v += absf(c.speed)
			var dyaw := absf(wrapf(c.global_rotation.y - yaw0, -PI, PI))
			var r := (sum_v / 90.0) * 1.5 / maxf(dyaw, 0.001)
			n += 1
			if roll > worst_roll:
				worst_roll = roll
				worst_m = "%s@%d" % [m, int(kmh)]
			if kmh == 120.0 and m in FOREIGN_MODELS and r > foreign_r:
				foreign_r = r
				foreign_m = m
			if kmh == 120.0 and m == "pride":
				pride_r = r
			if kmh == 60.0 and m == "pride":
				pride60_r = r
			c.queue_free()
	print("SMOKE HANDLING runs=%d worst_roll_deg=%.1f (%s) foreign120_r_max=%.1f (%s) pride120_r=%.1f pride60_r=%.1f arcade_grip=%.2f" % [n, worst_roll, worst_m, foreign_r, foreign_m, pride_r, pride60_r, Car.ARCADE_GRIP])
	# phone test 2026-12-29 (owner: the cars turn far too little at speed): a Pride turns well inside the old 137 m at 120 km/h
	if pride_r > 70.0 or pride60_r > 19.0:
		return "handling: pride turns on %.0f m at 120 km/h and %.0f m at 60 km/h (wanted tighter)" % [pride_r, pride60_r]
	if worst_roll >= 60.0:
		return "handling: %s rolled %.0f degrees" % [worst_m, worst_roll]
	if foreign_r > HANDLING_R_MAX:
		return "handling: %s turns at 120 km/h on a %.0f m radius" % [foreign_m, foreign_r]
	return ""

func _new_cars_test() -> String:
	var pool := CarModels.model_names()
	for m: String in CarModels.NEW_CARS:
		var file: String = CarModels.spec(m)["file"]
		var path := "res://assets/cars_v2/%s.glb" % file
		if not ResourceLoader.exists(path):
			return "new car %s: %s missing" % [m, path]
		var inst := (load(path) as PackedScene).instantiate()
		var wheels := inst.find_children("wheel_*", "", true, false).size()
		inst.free()
		var parked: Car = null
		for c in cars:
			if c.model == m:
				parked = c
		if parked == null:
			return "new car %s not in the parked row" % m
		var before := parked.global_position
		parked.mode = Car.Mode.PLAYER
		for i in 30:
			parked.drive(1.0, 0.0, 1.0 / 60.0)
		var moved := absf(parked.speed) > 0.5
		parked.speed = 0.0
		parked.mode = Car.Mode.PARKED
		parked.global_position = before
		print("SMOKE NEWCAR %s file=%s wheels=%d parked=yes drives=%s traffic_pool=%s" % [m, file, wheels, moved, pool.has(m)])
		if wheels != 4 or not moved or not pool.has(m):
			return "new car %s: wheels=%d drives=%s pool=%s" % [m, wheels, moved, pool.has(m)]
	return ""

## Phase 10cj step 3 smoke: Arash gets on the JAWA like on the 125, rides it, wears the helmet on his
## head while riding (its centre 0 to 35 cm above the head bone) and not after getting off.
func _jawa_test() -> String:
	var jw := jawa
	if jw == null:
		return "jawa not parked"
	var keep := player.global_position
	jw.global_position = jw.global_position   # parked by the row
	player.global_position = jw.global_transform * Vector3(-2.5, 0.1, 0.0)
	await _wait(2)
	player.enter(jw)
	for i in 600:
		if player.car == jw:
			break
		await get_tree().physics_frame
	if player.car != jw:
		return "did not get on the jawa"
	await _wait(3)
	var hv := player.body.helmet != null and player.body.helmet.visible
	var head_top := player.body.global_position.y
	var hc := Vector3.ZERO
	if player.body.helmet:
		var hb := AABB()
		var first := true
		for mi in player.body.helmet.find_children("*", "MeshInstance3D", true, false):
			var b := (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			hb = b if first else hb.merge(b)
			first = false
		hc = hb.get_center()
		var sk := player.body.skel
		var hbone := sk.find_bone("Head")
		head_top = (sk.global_transform * sk.get_bone_global_pose(hbone)).origin.y   # the head bone (neck end of the skull)
	var on_head := hv and hc.y - head_top > -0.05 and hc.y - head_top < 0.35 and Vector2(hc.x - jw.global_position.x, hc.z - jw.global_position.z).length() < 1.2
	var p0 := jw.global_position
	for i in 60:
		jw.drive(1.0, 0.0, 1.0 / 60.0)
	var rides := jw.speed > 1.0
	jw.speed = 0.0
	player.leave(true)
	var off := player.body.helmet == null or not player.body.helmet.visible
	jw.global_position = p0
	player.global_position = keep
	print("SMOKE JAWA rider=%s helmet=%s helmet_y=%.2f head_bone_y=%.2f rides=%s helmet_off=%s" % [player.body.visible, hv, hc.y, head_top, rides, off])
	if not (on_head and rides and off):
		return "jawa: helmet=%s on_head=%s rides=%s off=%s" % [hv, on_head, rides, off]
	return ""

func _extra_cars_test() -> String:
	var pride_top := float(CarModels.spec("pride")["top_kmh"])
	var spot := player.global_position + Vector3(0, 0, 0)
	for m: String in CarModels.extra_names():
		var sp: Dictionary = CarModels.spec(m)
		var path := "res://assets/%s/%s.glb" % [CarModels.EXTRA_DIRS[sp["dir"]], sp["file"]]
		if not ResourceLoader.exists(path):
			return "extra car %s: %s missing" % [m, path]
		var c := Car.new()
		add_child(c)
		c.setup(m, CarModels.PAINTS[1])
		c.global_position = spot + Vector3(0, 0, -400.0)
		var box: AABB = c.visual.get_meta("box") if c.visual.has_meta("box") else AABB()
		var L: float = sp["len"]
		var len_ok := absf(box.size.z - L) < L * 0.12 and box.size.x < box.size.z and box.size.y > 0.5
		var spin: Array = c.visual.get_meta("spin") if c.visual.has_meta("spin") else []
		var fronts := 0
		for w: Dictionary in spin:
			if w.get("front", false):
				fronts += 1
		var wheels_ok := spin.is_empty() or (spin.size() == 4 and fronts == 2)
		c.mode = Car.Mode.PLAYER
		c.no_tip = true
		for i in 30:
			c.drive(1.0, 0.0, 1.0 / 60.0)
		var drives := c.speed > 0.5
		var top := float(sp["top_kmh"])
		var top_ok: bool = not EXTRA_TOP.has(m) or is_equal_approx(top, float(EXTRA_TOP[m]))
		if not sp.get("heavy", false) and not sp.get("work", false) and m != "paykan" and top < pride_top:
			top_ok = false   # the Pride stays the slowest new car (10cj, owner: Pride 150, the old Paykan 120 under it)
		print("SMOKE EXTRACAR %s dir=%s len=%.2f/%.2f wid=%.2f h=%.2f wheels=%d front=%d drives=%s top=%d ok=%s" % [
			m, sp["dir"], box.size.z, L, box.size.x, box.size.y, spin.size(), fronts, drives, int(top), len_ok and wheels_ok and drives and top_ok])
		c.queue_free()
		if not (len_ok and wheels_ok and drives and top_ok):
			return "extra car %s: len %.2f/%.2f wid %.2f wheels %d front %d drives %s top %d" % [m, box.size.z, L, box.size.x, spin.size(), fronts, drives, int(top)]
	await get_tree().process_frame
	# traffic rules
	var sb_night := CarModels.traffic_chance("schoolbus", 3.0)
	var sb_morning := CarModels.traffic_chance("schoolbus", 7.5)
	var sb_noon := CarModels.traffic_chance("schoolbus", 13.0)
	var gb_early := CarModels.traffic_chance("garbage", 6.0)
	var gb_day := CarModels.traffic_chance("garbage", 14.0)
	var rare := maxf(CarModels.traffic_chance("dodge", 12.0), CarModels.traffic_chance("vgt", 12.0))
	var g := _main_graph()
	var bus: Car = null
	for c: Car in special_cars:
		if c.model == "citybus":
			bus = c
			break
	var on_main := false
	if bus != null and g != null:
		var got := false
		for t in 20:   # some carriageway ends are dead ends: try other starts as the game does later
			var id := _main_point_near(player.global_position, 0.0, 1.0e6)
			if id >= 0 and _give_main_route(bus, id):
				got = true
				break
		if got:
			on_main = true
			for k in range(1, bus.path.size()):
				var a := ui.map.astar.get_closest_point(bus.path[k - 1])
				var b := ui.map.astar.get_closest_point(bus.path[k])
				if ui.map.lane_shift(a, b) == 0.0 and not ui.map._lanes.has(a * 65536 + b):
					on_main = false
			bus.path = PackedVector3Array()
	var no_police := not CarModels.EXTRA.has("police") and not CarModels.MODELS.has("police")
	var tip_ok := true
	for c: Car in special_cars:
		tip_ok = tip_ok and c.mode == Car.Mode.TRAFFIC   # traffic never tips (Car tips in PLAYER mode only)
	var rules_ok := sb_night == 0.0 and sb_morning > 0.5 and sb_noon > 0.5 and gb_early > 3.0 * gb_day and rare < 0.05 \
		and on_main and no_police and tip_ok and special_cars.size() == CarModels.traffic_specials().size()
	print("SMOKE TRAFFICRULES specials=%d main_nodes=%d bus_on_main=%s school 3h=%.2f 7h30=%.2f 13h=%.2f garbage 6h=%.2f 14h=%.2f rare=%.3f no_police=%s ok=%s" % [
		special_cars.size(), g.get_point_count() if g else 0, on_main, sb_night, sb_morning, sb_noon, gb_early, gb_day, rare, no_police, rules_ok])
	if not rules_ok:
		return "traffic rules"
	return ""

## Phase 10aj smoke test: a walker stops at a shop front and walks on, two walkers talk and walk on,
## and a walker at a zebra crosses to the other kerb (waiting while a moving car is near).
func _test_walker_life() -> String:
	var sw := street_walkers
	var vis: Array = []
	for w in sw.walkers:
		if (w["body"] as Person).visible and (w["line"] as PackedVector3Array).size() >= 2 and int(w["st"]) == StreetWalkers.WALK:
			vis.append(w)
	if vis.size() < 3:
		# roads stage 3 (build 459: 18 placed, fewer than 3 walking at that instant): walkers placed on a
		# line but resting in another state (shop stop, talk) are set walking for the checks below
		for w in sw.walkers:
			if vis.size() >= 3:
				break
			if (w["body"] as Person).visible and (w["line"] as PackedVector3Array).size() >= 2 and not vis.has(w):
				w["st"] = StreetWalkers.WALK
				vis.append(w)
	if vis.size() < 3:
		return "walker life: fewer than 3 walkers placed"
	var w0: Dictionary = vis[0]
	sw.start_shop(w0)
	var shop_ok := int(w0["st"]) == StreetWalkers.SHOP
	for i in 40:
		sw._act(w0, 0.25, false)
	shop_ok = shop_ok and int(w0["st"]) == StreetWalkers.WALK
	var w1: Dictionary = vis[1]
	var w2: Dictionary = vis[2]
	sw.start_talk(w1, w2)
	var talk_ok := int(w1["st"]) == StreetWalkers.TALK and (w1["face"] as Vector3).dot(w2["face"]) < -0.9
	for i in 60:
		sw._act(w1, 0.25, false)
		sw._act(w2, 0.25, false)
	talk_ok = talk_ok and int(w1["st"]) == StreetWalkers.WALK and int(w2["st"]) == StreetWalkers.WALK
	sw._gather()
	var cross_ok := true
	var waited := false
	if not sw._zebras.is_empty():
		var z: PackedVector3Array = sw._zebras[0]
		var wc: Dictionary = vis[0]
		(wc["body"] as Person).global_position = z[0] + Vector3(3, 0, 0)
		cross_ok = sw._to_zebra(wc)
		# a moving car on the zebra: the walker waits
		var dcar: Car = cars[3]
		var keep := dcar.global_transform
		var keep_speed := dcar.speed
		dcar.global_position = (z[0] + z[1]) * 0.5
		dcar.speed = 8.0
		StreetWalkers.player_car = dcar
		for i in 40:
			sw._act(wc, 0.1, false)
		waited = int(wc["st"]) == StreetWalkers.WAIT
		dcar.speed = keep_speed
		dcar.global_transform = keep
		StreetWalkers.player_car = null
		var before := sw.crossed
		for i in 600:
			if int(wc["st"]) == StreetWalkers.WALK:
				break
			sw._act(wc, 0.1, false)
		cross_ok = cross_ok and waited and sw.crossed == before + 1
	print("WALKER LIFE: shop stop %s, talk %s, zebras %d, waited for car %s, crossed %s; pool %d walkers, %d street cars (fixed); counts %s; recycled behind: walkers %d, cars %d" % [
		shop_ok, talk_ok, sw._zebras.size(), waited, cross_ok, sw.walkers.size(), street_cars.size(), sw.state_counts(), sw.recycled_behind, recycled_behind])
	if not shop_ok:
		return "walker did not stop at a shop front and walk on"
	if not talk_ok:
		return "two walkers did not talk and walk on"
	if not cross_ok:
		return "walker did not wait and cross at the zebra"
	return ""

## 12-31 evening (owner: «سایه ی پلی ک وجود نداره» + «لگ دور میدون ازادی»):
## (1) no road deck exists or casts a sun shadow while ROAD_DECKS = false, and the Azadi Tower is out
## of the sun's shadow pass: its 45 m arch at the 14° due-west sun threw a 170 m x 18 m straight band
## across the east ring road and Azadi Street that read as the shadow of a bridge that is not there;
## (2) the geometry of the square: every ring and tile street lamp is the ~260-triangle StreetLamp
## (the imported model was 30,610 triangles a lamp: 851 lamps, 26 M triangles within 250 m), and the
## node / MultiMesh / triangle totals and the draw estimate at the spawn are printed for the report.
static func _mesh_tris(g: GeometryInstance3D, cache: Dictionary) -> int:
	var m: Mesh = null
	var inst := 1
	if g is MeshInstance3D:
		m = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
		m = (g as MultiMeshInstance3D).multimesh.mesh
		inst = (g as MultiMeshInstance3D).multimesh.instance_count
	if m == null:
		return 0
	var id := m.get_instance_id()
	if not cache.has(id):
		cache[id] = int(m.get_faces().size() / 3)
	return int(cache[id]) * inst

func _ghost_shadow_test() -> String:
	ShadowPolicy.flush()
	await _wait(2)
	var deck_casters := 0
	var deck_names: Array = []
	var tower_casters := 0
	var tower_tris := 0
	var tile_lamps := 0
	var tile_lamps_ok := true
	var cache := {}
	for gi in find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		if not g.is_visible_in_tree():
			continue
		var nm := String(g.name).to_lower()
		var p := String(g.get_path())
		if not p.contains("MetroViaduct") and (nm.begins_with("deck") or nm.contains("ramp") or nm.contains("parapet")):
			if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				deck_casters += 1
				if deck_names.size() < 4:
					deck_names.append(p)
		if p.contains("AzadiTower"):
			tower_tris += _mesh_tris(g, cache)
			if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				tower_casters += 1
	# the ring lamps and every loaded tile's lamps: one light mesh, no shadow
	var ring := get_node_or_null("Lamps") as MultiMeshInstance3D
	var ring_ok: bool = ring != null and ring.multimesh != null and ring.multimesh.mesh == StreetLamp.shared_mesh() \
		and ring.multimesh.instance_count == City.ring_lamp_instances and City.ring_lamp_instances > 0 \
		and ring.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if streamer:
		for f in streamer.tiles:
			var t: Dictionary = streamer.tiles[f]
			if t["state"] != "ready":
				continue
			var lm := (t["node"] as Node3D).get_node_or_null("Lamps") as MultiMeshInstance3D
			if lm == null or lm.multimesh == null:
				continue
			tile_lamps += lm.multimesh.instance_count
			if lm.multimesh.mesh != StreetLamp.shared_mesh() or lm.multimesh.mesh.get_surface_count() != 1 \
					or lm.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				tile_lamps_ok = false
	# the square at the spawn: node, MultiMesh and triangle totals within 250 m, and the draw estimate
	player.global_position = START_POS
	streamer.stream_now(START_POS)
	await _wait(20)
	var near_mesh := 0
	var near_mm := 0
	var near_tris := 0
	var lamp_inst := 0
	var lamp_tris := 0
	var casters_near := 0
	for gi in find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		if not g.is_visible_in_tree() or g.global_position.distance_to(START_POS) > 250.0:
			continue
		if g is MultiMeshInstance3D:
			near_mm += 1
		else:
			near_mesh += 1
		var tr := _mesh_tris(g, cache)
		near_tris += tr
		if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casters_near += 1
		if String(g.name).to_lower() == "lamps" and g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh:
			lamp_inst += (g as MultiMeshInstance3D).multimesh.instance_count
			lamp_tris += tr
	var de: Array = ShadowPolicy.draw_estimate(self, START_POS, _sun_ref.directional_shadow_max_distance)
	var lamp_each: int = StreetLamp.tris
	# a road deck node in any loaded tile (Decks / DecksTop / DeckWalls): must be none
	var tile_decks := 0
	if streamer:
		for f in streamer.tiles:
			var t: Dictionary = streamer.tiles[f]
			if t["state"] != "ready":
				continue
			for ch in (t["node"] as Node).get_children():
				if String(ch.name).to_lower().begins_with("deck"):
					tile_decks += 1
	# decks_built may be 1 here because the deck unit tests earlier built a synthetic deck (the load-time
	# zero is what SMOKE NODECKS checks); the real world has no deck node and no deck caster.
	var gs_ok: bool = not Streamer.ROAD_DECKS and tile_decks == 0 and deck_casters == 0 and tower_casters == 0 and ring_ok and tile_lamps_ok
	print("SMOKE GHOSTSHADOW road_decks=%s tile_decks=%d deck_casters=%d tower_casters=%d tower_tris=%d tile_lamps=%d lamp_each=%d ring_lamps=%d near250(mesh=%d mm=%d tris=%d lamps=%d lamp_tris=%d casters=%d) draw_est=%d/%d ok=%s" % [
		str(Streamer.ROAD_DECKS), tile_decks, deck_casters, tower_casters, tower_tris, tile_lamps, lamp_each,
		City.ring_lamp_instances, near_mesh, near_mm, near_tris, lamp_inst, lamp_tris, casters_near, int(de[0]), int(de[1]), str(gs_ok)])
	if Streamer.ROAD_DECKS or tile_decks != 0 or deck_casters != 0:
		return "ghost shadow: tile_decks=%d deck casters %d %s" % [tile_decks, deck_casters, str(deck_names)]
	if tower_casters != 0 or tower_tris <= 0:
		return "ghost shadow: Azadi Tower still casts (%d of %d tris)" % [tower_casters, tower_tris]
	if not ring_ok or not tile_lamps_ok:
		return "azadi lamps: ring_ok=%s tile_lamps_ok=%s tile_lamps=%d ring=%s" % [str(ring_ok), str(tile_lamps_ok), tile_lamps, str(ring)]
	if lamp_each <= 0 or lamp_each > 500:
		return "azadi lamps: StreetLamp is %d triangles" % lamp_each
	if lamp_inst > 0 and lamp_tris > lamp_inst * 500 + 4000:
		return "azadi lamps: %d triangles for %d lamp instances near the square" % [lamp_tris, lamp_inst]
	return ""

## 12-31 night: the four issues of the owner's fresh Honor X9b screenshots.
## 1) Peugeot 3008's loose wheel parts are bound into four pivots that roll and whose front pair steers.
## 2) The avenue median ends at Geo.MEDIAN_END (128 m), before the real-street junction at 136 m, and no
##    traffic route may contain a U-turn leg.
## 3) At 18:00 the sun stays at least 10 degrees up (shorter shadows) and no big static slab casts.
func _med1231_test() -> String:
	var c := Car.new()
	add_child(c)
	c.setup("p3008", CarModels.PAINTS[1])
	c.global_position = player.global_position + Vector3(0, 0, -140.0)
	var spin: Array = c.visual.get_meta("spin") if c.visual.has_meta("spin") else []
	var fronts := 0
	var before: Array = []
	for w: Dictionary in spin:
		before.append((w["node"] as Node3D).transform)
		if w.get("front", false):
			fronts += 1
	CarModels.roll_wheels(c.visual, 1.1, 0.0)
	var rolled := 0
	for i in spin.size():
		if (spin[i]["node"] as Node3D).transform != before[i]:
			rolled += 1
	for i in spin.size():
		(spin[i]["node"] as Node3D).transform = spin[i]["base"]
	CarModels.roll_wheels(c.visual, 0.0, 0.3)
	var steer_f := 0
	var steer_r := 0
	for i in spin.size():
		var moved: bool = (spin[i]["node"] as Node3D).transform != spin[i]["base"]
		if spin[i].get("front", false):
			steer_f += 1 if moved else 0
		else:
			steer_r += 1 if moved else 0
	c.queue_free()
	var a95 := deg_to_rad(95.0)
	var d95 := Vector3(cos(a95), 0, -sin(a95))
	var s95 := Geo.ring_point(a95, Geo.ROAD_W - 2.0)
	var surf_cross := surface_at(s95 + d95 * 136.0)   # the crossing street at the avenue junction
	var surf_mid := surface_at(s95 + d95 * 100.0)     # the planted median, still there
	var surf_end := surface_at(s95 + d95 * 130.0)     # cleared before the junction
	var ut1 := route_uturn(PackedVector3Array([Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(4, 0, 0)]))
	var ut2 := route_uturn(PackedVector3Array([Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(20, 0, 0)]))
	var ut3 := route_uturn(PackedVector3Array([Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(10, 0, 10)]))
	var keep_h := day_night.hour
	var was_paused := day_night.paused
	day_night.paused = true
	day_night.set_hour(18.0)
	var elev := absf(_sun_ref.rotation_degrees.x)
	var big_cast := 0
	for gi in find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		if not ShadowPolicy.casts(g) or not ShadowPolicy.is_big_slab(g):
			continue
		var keep := false
		var n: Node = g
		while n != null:
			if ShadowPolicy.KEEP_ROOTS.has(String(n.name)):
				keep = true
				break
			n = n.get_parent()
		if not keep:
			big_cast += 1
	day_night.set_hour(keep_h)
	day_night.paused = was_paused
	var ok: bool = spin.size() == 4 and fronts == 2 and rolled == 4 and steer_f == 2 and steer_r == 0 \
		and surf_cross == 0 and surf_mid == 3 and surf_end == 0 and ut1 and not ut2 and not ut3 \
		and elev >= 9.99 and big_cast == 0
	print("SMOKE MED1231 p3008_spin=%d fronts=%d rolled=%d steer_f=%d steer_r=%d cross=%d mid=%d end=%d uturn=%s/%s/%s sun_x=%.1f big_casters=%d ok=%s" % [
		spin.size(), fronts, rolled, steer_f, steer_r, surf_cross, surf_mid, surf_end, str(ut1), str(ut2), str(ut3), elev, big_cast, str(ok)])
	if not ok:
		return "12-31 night: p3008 wheels / median / shadow slab check failed"
	return ""

## H1: the sun's shadow reaches 60 m on high in one orthogonal split, small structures cast no shadow,
## ring trees cast only within 30 m of the camera, and cars' shadow-only meshes end near the shadow range.
func _shadow_policy_test() -> String:
	var q: Dictionary = QUALITY_LEVELS[3]
	var t0 := _tier
	_apply_tier(3)
	var dist := _sun_ref.directional_shadow_max_distance
	var one_split := _sun_ref.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL
	_apply_tier(t0)
	ShadowPolicy.flush()   # models placed since the last game frame
	var now := ShadowPolicy.count_casters(self)
	# small structures left casting (outside the kept models, cars and people): none after a flush
	var left: Array = ShadowPolicy.left_small(self)
	var left_small := left.size()
	for k in mini(left.size(), 4):
		print("SMOKE SHADOWS left: " + str((left[k] as Node).get_path()))
	# trees: from a point far from every cell none casts; at the start the near cells only
	var far_on := ShadowPolicy.update_trees(Vector3(5000, 0, 5000))
	var cam := get_viewport().get_camera_3d()
	var near_on := ShadowPolicy.update_trees(cam.global_position if cam else START_POS)
	var cells := ShadowPolicy.tree_cells()
	var car_caster_ok := false
	for c in cars:
		var bs := (c as Node).find_child("BodyShadow", true, false) as GeometryInstance3D
		if bs:
			car_caster_ok = bs.visibility_range_end > 0.0 and bs.visibility_range_end <= ShadowPolicy.SUN_SHADOW_M_HIGH + 10.0
			break
	print("SMOKE SHADOWS sun_m=%.0f one_split=%s casters_at_load=%d after_policy=%d casters_now_with_cars_people=%d trimmed=%d small_left=%d tree_cells=%d near_on=%d far_on=%d car_caster_ok=%s car_view=%.0f people_view=%.0f" % [
		dist, one_split, shadow_casters_before, shadow_casters_after, now, ShadowPolicy.trimmed, left_small, cells, near_on, far_on, car_caster_ok, CAR_VIEW_M, Person.VIEW_M])
	if not (is_equal_approx(dist, 60.0) and float(q["shadow_m"]) == 60.0 and one_split):
		return "H1 sun shadow distance/split"
	if ShadowPolicy.trimmed <= 0 or shadow_casters_after >= shadow_casters_before or left_small > 0 or far_on != 0 or near_on >= cells:
		return "H1 shadow casters"
	if not car_caster_ok:
		return "H1 car shadow mesh range"
	# 2j: people cast only within Person.SHADOW_M of the camera
	var ppl_far := ShadowPolicy.update_people(Vector3(5000, 0, 5000))
	var cpos: Vector3 = cam.global_position if cam else START_POS
	var ppl_near := ShadowPolicy.update_people(cpos)
	var far_casting := 0
	var near_dark := 0
	var ppl := 0
	for o in Person.all:
		if not is_instance_valid(o) or not (o as Person).is_inside_tree():
			continue
		var pp := o as Person
		ppl += 1
		var d := pp.global_position.distance_to(cpos)
		var lit := false
		for g in pp.shadow_meshes:
			if is_instance_valid(g) and ShadowPolicy.casts(g):
				lit = true
		if d > Person.SHADOW_M + 0.01 and lit:
			far_casting += 1
		if d <= Person.SHADOW_M - 0.01 and not pp.shadow_meshes.is_empty() and not lit:
			near_dark += 1
	print("SMOKE PEOPLESHADOW people=%d near_on=%d far_on=%d far_casting=%d near_dark=%d shadow_m=%.0f" % [ppl, ppl_near, ppl_far, far_casting, near_dark, Person.SHADOW_M])
	if ppl == 0 or ppl_far != 0 or far_casting > 0 or near_dark > 0:
		return "2j people shadow range"
	return ""


## H2: street traffic past NEAR_M steps every 6th frame when out of the camera's view; near cars and cars in
## view keep their tiers; the physics rate stays 60 (no 3D physics interpolation in Godot 4.3).
func _traffic_view_test() -> String:
	var f0 := Car.focus
	var w0 := Car.focus_fwd
	Car.focus = Vector3(100, 0, 100)
	Car.focus_fwd = Vector3(0, 0, -1)
	var ahead := Car.tier_every(Car.focus + Vector3(0, 0, -100))
	var behind := Car.tier_every(Car.focus + Vector3(0, 0, 100))
	var side := Car.tier_every(Car.focus + Vector3(100, 0, 5))
	var near_behind := Car.tier_every(Car.focus + Vector3(0, 0, 30))   # stage 2b: 25..60 m out of view, every 2nd
	var close_behind := Car.tier_every(Car.focus + Vector3(0, 0, 15))
	var mid_ahead := Car.tier_every(Car.focus + Vector3(0, 0, -200))
	var far := Car.tier_every(Car.focus + Vector3(0, 0, 400))
	Car.focus_fwd = Vector3.ZERO
	var unknown := Car.tier_every(Car.focus + Vector3(0, 0, 100))
	Car.focus = f0
	Car.focus_fwd = w0
	var ticks := Engine.physics_ticks_per_second
	print("SMOKE TRAFFICVIEW ahead=%d behind=%d side=%d near_behind=%d close_behind=%d mid_ahead=%d far=%d no_heading=%d physics_ticks=%d (H2: 30 with 3D interpolation)" % [
		ahead, behind, side, near_behind, close_behind, mid_ahead, far, unknown, ticks])
	if not (ahead == Car.scaled(2) and behind == Car.scaled(Car.BEHIND_EVERY) and side == Car.scaled(Car.BEHIND_EVERY) and near_behind == Car.scaled(2) \
			and close_behind == 1 and mid_ahead == Car.scaled(6) and far == Car.scaled(Car.FAR_EVERY) and unknown == Car.scaled(2) \
			and ticks == 30 and bool(ProjectSettings.get_setting("physics/common/physics_interpolation", false))):
		return "H2 traffic view tiers"
	return ""

## Traffic audit (owner, 2026-12-27: "review it yourself, automatically"): 30 s of every street car on its
## route without rendering, reported, never failing the smoke: cars overlapping (centres < 2.5 m), cars
## stopped for 10 s or more, the sharpest heading change in one step, and how many cars share a lane at
## the junctions (two cars within 1.2 m sideways and 12 m along). Numbers are relative (CI, not a phone).
## Review fix 1: the 30 s traffic audit is a pass/fail check (REVIEW_SCORE_FA: overlaps < 20,
## stuck10s = 0, worst_yaw_step < 0.3). The loop steps the cars by hand, so it also steps what the game
## steps each frame: the lights' clock and the lead grid (before, a frozen red light counted as stuck cars
## and a stale grid hid the cars ahead). A car waiting at a red light, or queued behind one, is not stuck.
func _traffic_audit() -> String:
	var live: Array[Car] = []
	for c in street_cars:
		if c.mode == Car.Mode.TRAFFIC and c.path.size() >= 2 and c.global_position.y > -40.0:
			live.append(c)
	var dt := 1.0 / 30.0
	var overlaps := 0
	var worst_yaw := 0.0
	var still := {}
	var stuck := 0
	var lane2 := 0
	var yields := 0
	for c in live:
		if c.lane_k == 1 and c.path_i < c.path_lane2.size() and c.path_lane2[c.path_i] != 0.0:
			lane2 += 1
	for step in 900:
		TrafficLights.clock = fposmod(TrafficLights.clock + dt, TrafficLights.CYCLE * 1000.0)
		_lead_grid_frame = -1
		for c in live:
			if c.global_position.y < -40.0:
				continue   # sent back under the world (Car.OVERLAP_*): not in the street until placed again
			var f0 := -c.global_transform.basis.z
			c._traffic(dt, false)
			var f1 := -c.global_transform.basis.z
			worst_yaw = maxf(worst_yaw, absf(Vector2(f0.x, f0.z).angle_to(Vector2(f1.x, f1.z))))
			if c.yield_t > 0.0:
				yields += 1
			# review stage 4 (run 388: a car 6.4 m behind a lead creeping at 0.5 m/s counted as stuck): a car
			# queued close behind a stopped or creeping car is not stuck; the head of the queue still counts
			var queued: bool = c.lead_car != null and is_instance_valid(c.lead_car) \
				and c.global_position.distance_to(c.lead_car.global_position) < 14.0 and absf(c.lead_car.speed) < 1.5
			if absf(c.speed) < 0.3 and not c.held_light and not queued:
				still[c] = float(still.get(c, 0.0)) + dt
				if float(still[c]) >= 10.0 and float(still[c]) - dt < 10.0:
					stuck += 1
					print("TRAFFICAUDIT stuck %s at %s lead=%s yield_t=%.1f path=%d/%d turn_cap=%.1f pull=%s lead_d=%s" % [c.name, c.global_position, c.lead_car.name if c.lead_car else "-", c.yield_t, c.path_i, c.path.size(), c._turn_cap(), c.pull_over, lead_ahead(c)])
			else:
				still[c] = 0.0
		if step % 15 == 0:
			for i in live.size():
				for j in range(i + 1, live.size()):
					if live[i].global_position.y < -40.0 or live[j].global_position.y < -40.0:
						continue   # under the world (Car.OVERLAP_*): two hidden cars share (0, -50, 0)
					if live[i].global_position.distance_squared_to(live[j].global_position) < 2.5 * 2.5:
						overlaps += 1
						if overlaps <= 6 or overlaps % 10 == 0:
							var fi := -live[i].global_transform.basis.z
							var fj := -live[j].global_transform.basis.z
							print("TRAFFICAUDIT overlap t=%.1f %s %s at %s dot=%.2f v=%.1f/%.1f yield=%.1f/%.1f" % [step * dt, live[i].name, live[j].name, live[i].global_position, fi.dot(fj), live[i].speed, live[j].speed, live[i].yield_t, live[j].yield_t])
	# roads (2026-12-30): who the longest givers-way wait for (info, the Azadi mouth crowding)
	var waiters: Array = []
	for c in live:
		if (c.yield_t > 5.0 or c.wait_t > 10.0) and c.global_position.y > -40.0:
			waiters.append(c)
	waiters.sort_custom(func(x, y): return maxf(x.yield_t, x.wait_t) > maxf(y.yield_t, y.wait_t))
	for i in mini(6, waiters.size()):
		var c: Car = waiters[i]
		var l: Car = c.lead_car if c.lead_car and is_instance_valid(c.lead_car) else null
		print("TRAFFICAUDIT waiter %s at (%.0f, %.0f) yield_t=%.1f wait_t=%.1f v=%.1f light=%s lead=%s" % [c.name, c.global_position.x, c.global_position.z, c.yield_t, c.wait_t, c.speed, c.held_light,
			("%s at (%.0f, %.0f) d=%.1f v=%.1f yielding=%s yield_t=%.1f light=%s its_lead=%s dot=%.2f" % [l.name, l.global_position.x, l.global_position.z, c.global_position.distance_to(l.global_position), l.speed, l.yielding, l.yield_t, l.held_light,
			(("me" if l.lead_car == c else l.lead_car.name) if l.lead_car and is_instance_valid(l.lead_car) else "-"), (-c.global_transform.basis.z).dot(-l.global_transform.basis.z)]) if l else "-"])
	print("SMOKE TRAFFICAUDIT cars=%d lane2_now=%d overlaps=%d stuck10s=%d worst_yaw_step=%.2f yield_steps=%d overlap_recycled=%d (30 s)" % [live.size(), lane2, overlaps, stuck, worst_yaw, yields, Car.overlap_recycled])
	if overlaps >= 20 or stuck > 0 or worst_yaw >= 0.3:
		return "traffic audit: overlaps=%d stuck10s=%d worst_yaw_step=%.2f" % [overlaps, stuck, worst_yaw]
	return ""


## Owner 2026-12-29: "a tree or a wall in the middle of the street, all of a sudden". Report only (for now):
## around the start and five mission points, every graph edge within 120 m is swept in each lane a car
## drives (the allowed directions, LANE_OFF plus the carriageway shift) with rays 0.9 m up, 4 m long; any
## body that is not a car or a person counts, by the name of its node and parent.
func _road_block_audit() -> void:
	var g: Dictionary = JSON.parse_string(FileAccess.open("res://assets/map/graph.json", FileAccess.READ).get_as_text())
	var P: Array = g["points"]
	var stations: Array[Vector3] = [START_POS]
	for k in missions.points.keys():
		if stations.size() >= 6:
			break
		stations.append(missions.points[k] as Vector3)
	var samples := 0
	var blocked := 0
	var kinds := {}
	var ex := PackedStringArray()
	for st in stations:
		streamer.stream_now(st)
		await _wait(3)
		var space := get_world_3d().direct_space_state
		for e in g["edges"]:
			var ia := int(e[0])
			var ib := int(e[1])
			var pa := Vector3(float(P[ia][0]), 0.0, float(P[ia][1]))
			var pb := Vector3(float(P[ib][0]), 0.0, float(P[ib][1]))
			if (pa + pb).distance_to(st * 2.0) > 240.0:
				continue
			for dir in 2:
				var a := pa if dir == 0 else pb
				var b := pb if dir == 0 else pa
				var fa := ia if dir == 0 else ib
				var fb := ib if dir == 0 else ia
				if ui.map.oneway.has(fb * 65536 + fa):
					continue   # not driven this way
				var L := a.distance_to(b)
				if L < 8.0:
					continue
				var d := (b - a) / L
				var off := Car.LANE_OFF + ui.map.lane_shift(fa, fb)
				var side := Vector3(-d.z, 0.0, d.x) * off
				var s := 3.0
				while s < L - 3.0:
					var p0 := a + d * s + side + Vector3(0, 0.9, 0)
					var p1 := a + d * minf(s + 4.0, L - 3.0) + side + Vector3(0, 0.9, 0)
					s += 4.0
					samples += 1
					var q := PhysicsRayQueryParameters3D.create(p0, p1)
					var hit := space.intersect_ray(q)
					if hit.is_empty():
						continue
					var col: Object = hit["collider"]
					if col is Car or col is CharacterBody3D:
						continue
					blocked += 1
					var nd := col as Node
					var key := "%s/%s" % [nd.get_parent().name if nd and nd.get_parent() else "?", nd.name if nd else "?"]
					kinds[key] = int(kinds.get(key, 0)) + 1
					if ex.size() < 8:
						var what := ""
						if col is CollisionObject3D and hit.has("shape"):   # roads: which shape of the body (info)
							var sh_owner := (col as CollisionObject3D).shape_find_owner(int(hit["shape"]))
							var sh_node := (col as CollisionObject3D).shape_owner_get_owner(sh_owner) as Node3D
							if sh_node and sh_node is CollisionShape3D:
								var shp := (sh_node as CollisionShape3D).shape
								what = " %s%s at (%.1f, %.1f, %.1f)" % [shp.get_class(), str((shp as BoxShape3D).size) if shp is BoxShape3D else (str((shp as CylinderShape3D).radius) if shp is CylinderShape3D else ""), sh_node.global_position.x, sh_node.global_position.y, sh_node.global_position.z]
						ex.append("%s@(%.0f,%.0f)%s" % [key, p0.x, p0.z, what])
	var top := PackedStringArray()
	var arr: Array = []
	for k in kinds:
		arr.append([int(kinds[k]), String(k)])
	arr.sort_custom(func(x, y): return x[0] > y[0])
	for i in mini(8, arr.size()):
		top.append("%s %d" % [arr[i][1], arr[i][0]])
	print("SMOKE ROADBLOCK samples=%d blocked=%d square_boxes_left_out=%d top=[%s] examples=[%s]" % [samples, blocked, City.skipped_on_road, ", ".join(top), ", ".join(ex)])
	streamer.stream_now(player.global_position)
