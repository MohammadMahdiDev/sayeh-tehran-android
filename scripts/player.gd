class_name Player
extends CharacterBody3D
## Arash, the undercover officer. Walks, runs, aims, and drives.

var body: Person
var ui: TouchUI
var car: Car = null
var yaw := 0.0
var pitch := -0.25
var aim_timer := 0.0
var rig: Node3D
var arm: SpringArm3D
var cam: Camera3D
var col: CollisionShape3D

const WALK := 2.6
const RUN := 5.2
## Ground speed (m/s) the walk and run clips were authored for (estimated).
const CLIP_WALK := 1.45
const CLIP_RUN := 3.9
const GRAVITY := 20.0
const SPRINT := 7.6      # v9.4: held sprint button (GTA style), the run clip played faster
## 12-31 (owner: «ارش ک میدونِه خیلی توان داره، ی چیزی بذار ک تا ی حدی بتونه سریع بدوئه مثل جی تی ای»):
## GTA-style sprint stamina 0..1. A full charge is ~8.3 s of sprinting; walking refills it in ~6 s,
## standing in ~4.5 s. At 0 the sprint is locked out until it recovers past STAMINA_RECOVER (no
## on/off stutter every frame).
const STAMINA_DRAIN := 0.12
const STAMINA_REGEN_WALK := 0.16
const STAMINA_REGEN_STAND := 0.22
const STAMINA_RECOVER := 0.25
var stamina := 1.0
var exhausted := false   # sprint locked until stamina >= STAMINA_RECOVER
var sprint_s := 0.0      # smoke: total seconds sprinted
## One step of the stamina clock. `trying` = sprint held with the stick pushed; `moving` = on foot and
## walking/running. Returns true when the sprint speed may be used this frame. Called from
## _physics_process (and directly by the smoke test).
func stamina_step(delta: float, trying: bool, moving: bool) -> bool:
	var can := trying and not exhausted and stamina > 0.0
	if can:
		stamina = maxf(stamina - STAMINA_DRAIN * delta, 0.0)
		sprint_s += delta
		if stamina <= 0.0:
			exhausted = true
	else:
		stamina = minf(stamina + (STAMINA_REGEN_WALK if moving else STAMINA_REGEN_STAND) * delta, 1.0)
		if exhausted and stamina >= STAMINA_RECOVER:
			exhausted = false
	return can
const JUMP_V := 7.0      # owner 12-30: clears a road rail or a low wall (about 1.2 m high, 0.7 s in the air)
var _jump_req := false
var _deck_stand := false   # 12-30: on foot on a bridge deck (standing on Streamer's deck surface)
var air_w := 0.0         # tuck pose in the air (knees up), made from the sit pose

## 12-30 (owner: «پرش باید جوری باشه ک اگه نیاز به دست داشته باشه دستش رو بگیره و بره بالا»): jumping into
## the side or rear of a vehicle whose roof edge is within arm reach starts a short hoist: the hands grab
## the edge (arms raised), he rises first, then glides over the edge onto the roof. No physics while
## mantling (position is driven directly), so he can never slide into the car body.
const MANTLE_REACH := 2.5   # highest roof edge above the feet both hands can reach (m)
const MANTLE_MIN := 0.35    # lower edges are just stepped/walked onto
const MANTLE_PAD := 0.42    # metres kept inside the roof footprint (never lands on the corner edge)
var _mantle_on := false
var _mantle_t := 0.0
var _mantle_dur := 0.4
var _mantle_from := Vector3.ZERO
var _mantle_to := Vector3.ZERO
var mantles := 0            # smoke: climbs completed

## v9.4 jump button: only on foot, on the ground and not getting in or out of a car.
func jump() -> void:
	if car == null and busy <= 0.0 and not talking and (is_on_floor() or _deck_stand):
		_jump_req = true

func setup(p_ui: TouchUI) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON   # H2: moved in _physics_process
	ui = p_ui
	body = Person.new()
	add_child(body)
	body.build({"model": Person.PLAYER_MODEL})
	body.add_gun()
	var cs := CollisionShape3D.new()
	col = cs
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	collision_layer = 4
	collision_mask = 1 | 2
	# Phase 10c: stay on the ground over kerbs and slopes round the square (he lost the floor going
	# up or down them and took the air pose)
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(50.0)
	rig = Node3D.new()
	rig.top_level = true
	add_child(rig)
	arm = SpringArm3D.new()
	arm.spring_length = 4.2
	arm.margin = 0.3
	arm.collision_mask = 1 | City.LAYER_CROWN
	var sph := SphereShape3D.new()
	sph.radius = 0.25
	arm.shape = sph
	rig.add_child(arm)
	cam = Camera3D.new()
	cam.fov = 68.0
	cam.near = 0.25
	cam.far = 30000.0
	cam.cull_mask &= ~Streamer.MAP_LAYER   # v9.3: the minimap twins are for the bake camera only
	arm.add_child(cam)

func _physics_process_timed(delta: float) -> void:
	if _mantle_on:
		_mantle_step(delta)
		return
	if down_t > 0.0:
		_hv = Vector3.ZERO
		_down(delta)
		return
	if busy > 0.0:
		_hv = Vector3.ZERO
		_transition(0.0 if hold else delta)
		return
	var look := ui.take_look() if ui else Vector2.ZERO
	if car == null and cam.fov != 68.0:
		cam.fov = move_toward(cam.fov, 68.0, delta * 20.0)
	yaw -= look.x * 0.0055
	pitch = clampf(pitch - look.y * 0.004, -1.1, 0.35)
	var mv := ui.read_move() if ui else Vector2.ZERO
	if car:
		_hv = Vector3.ZERO
		var thr := -mv.y
		var steer := mv.x
		if bot:
			# benchmark driver: hold the ring road lane at ~14 m/s
			var gp := car.global_position
			var ang := atan2(-gp.z / (Geo.PARK_RZ + 13.0), gp.x / (Geo.PARK_RX + 13.0))
			var want := Geo.ring_tangent(ang + 0.08, 13.0)
			var f := -car.global_transform.basis.z
			steer = clampf(-atan2(f.cross(want).y, f.dot(want)) * 2.5, -1.0, 1.0)
			thr = 1.0 if car.speed < 14.0 else 0.0
		if ui:
			thr += float(ui.is_held("gas")) - float(ui.is_held("brake"))
			car.handbrake = ui.is_held("hbrake")   # 10bh
			steer += ui.button_steer(delta)
			steer += ui.tilt_input()   # D1 (off by default)
		car.drive(clampf(thr, -1.0, 1.0), clampf(steer, -1.0, 1.0), delta)
		global_position = car.global_position
		# Phase 10s (feel): the view widens with speed, 68 degrees standing to 80 at 35 m/s and up
		cam.fov = lerpf(cam.fov, 68.0 + 12.0 * clampf(absf(car.speed) / 35.0, 0.0, 1.0), clampf(delta * 2.5, 0.0, 1.0))
		if car.is_bike:
			_ride_pose(delta)
		# camera eases behind the car unless the player is looking around
		if look == Vector2.ZERO and absf(car.speed) > 2.0:
			var car_yaw := car.global_rotation.y
			yaw = lerp_angle(yaw, car_yaw, clampf(delta * 1.5, 0.0, 1.0))
		if cam_inside:
			# hood camera, looking down the road; drag looks around
			look_off = clampf(look_off - look.x * 0.0055, -2.2, 2.2)
			if look == Vector2.ZERO:
				look_off = lerpf(look_off, 0.0, clampf(delta * 1.2, 0.0, 1.0))
			yaw = car.global_rotation.y + look_off
			var L: float = CarModels.spec(car.model)["len"]
			rig.global_position = car.global_transform * Vector3(0.0, EYE_Y, -L * 0.27)
			arm.spring_length = 0.0
		else:
			rig.global_position = car.global_position + Vector3(0, 1.8, 0)
			arm.spring_length = lerpf(arm.spring_length, 7.5, clampf(delta * 3.0, 0.0, 1.0))
	else:
		var basis := Basis(Vector3.UP, yaw)
		var wish := basis * Vector3(mv.x, 0, mv.y)
		var amount := clampf(mv.length(), 0.0, 1.0)
		if talking:
			wish = Vector3.ZERO
			amount = 0.0
			if walk_goal.x < 1e8:
				var to := walk_goal - global_position
				to.y = 0.0
				if to.length() > 0.3:
					wish = to.normalized()
					amount = 0.6
		# Walk speed follows the stick gently, run is a separate gait; the clip's play rate follows
		# the real ground speed so the feet do not slide (phone test: movement looked jerky).
		var want_sprint := ui != null and ui.is_held("sprint") and amount > 0.12 and not talking
		var sprinting := stamina_step(delta, want_sprint, amount > 0.12)
		var spd := WALK * clampf(amount / 0.6, 0.45, 1.0) if amount < 0.75 else RUN
		if sprinting:
			spd = SPRINT
		# review stage 3: walking starts and stops smoothly (was instant): the ground velocity eases to the
		# stick's speed, faster when slowing down than when setting off
		var horiz := walk_step(_hv, wish.normalized() * spd if amount > 0.12 else Vector3.ZERO, delta)
		_hv = horiz
		velocity.x = horiz.x
		velocity.z = horiz.z
		# 12-30: on a bridge deck (no collision top) stand on Streamer's deck surface, not the ground below
		var dtop0 := _deck_floor_y(global_position)
		var deck_ground := dtop0 >= 0.0 and global_position.y <= dtop0 + 0.12 and global_position.y >= dtop0 - 0.8 and velocity.y <= 0.1
		if is_on_floor() or deck_ground:
			velocity.y = JUMP_V if _jump_req else 0.0
		else:
			velocity.y -= GRAVITY * delta
		_jump_req = false
		move_and_slide()
		if not is_on_floor():
			var dt1 := _deck_floor_y(global_position)
			if dt1 >= 0.0 and velocity.y <= 0.0 and global_position.y <= dt1 + 0.2 and global_position.y >= dt1 - 1.0:
				global_position.y = dt1
				velocity.y = 0.0
				deck_ground = true
			else:
				deck_ground = false
		_deck_stand = deck_ground and not is_on_floor()
		if not is_on_floor() and not _deck_stand and _try_mantle():
			_mantle_step(0.0)
			return
		var grounded := is_on_floor() or _deck_stand
		# Azadi plaza podium (0.8 m, |x|<34, |z|<44 around the tower): walk on its top, not through it
		# (phone test: the player sank to the waist there). Tower base sits at the origin.
		if absf(global_position.x) < 34.0 and absf(global_position.z) < 44.0 and global_position.y < 0.8:
			global_position.y = 0.8
			velocity.y = 0.0
			grounded = true   # Phase 10c: on the podium he stands (was the air tuck: hunched, knees up)
		# knees come up in the air and drop on landing
		air_w = move_toward(air_w, 0.0 if grounded else 0.55, delta * (8.0 if grounded else 5.0))
		body.sit_w = air_w
		aim_timer = maxf(0.0, aim_timer - delta)
		if aim_timer > 0.0:
			body.rotation.y = lerp_angle(body.rotation.y, yaw, clampf(delta * 18.0, 0.0, 1.0))
		elif horiz.length() > 0.1:
			body.rotation.y = lerp_angle(body.rotation.y, atan2(-horiz.x, -horiz.z), clampf(delta * 10.0, 0.0, 1.0))
		elif talking and face_to.x < 1e8:
			var fd := face_to - global_position
			if Vector2(fd.x, fd.z).length() > 0.2:
				body.rotation.y = lerp_angle(body.rotation.y, atan2(-fd.x, -fd.z), clampf(delta * 6.0, 0.0, 1.0))
		var v := horiz.length()
		var anim := 0.0
		if v > 0.1:
			anim = clampf(v / CLIP_WALK, 0.5, 1.35) if amount < 0.75 and not sprinting else 2.0 * clampf(v / CLIP_RUN, 0.8, 1.6)
		body.animate(delta, anim, aim_timer > 0.0)
		# Footsteps (v8, owner's pack v2): quiet, one per stride (longer strides when running), asphalt
		# or grass under the feet, a random variant and a slight pitch jitter. One pooled player.
		if v > 0.1 and (is_on_floor() or _deck_stand):
			step_t -= delta * v
			if step_t <= 0.0:
				step_t = 0.55 + 0.25 * v
				var gp := global_position
				var e := pow(gp.x / (Geo.PARK_RX - 3.0), 2) + pow(gp.z / (Geo.PARK_RZ - 3.0), 2)
				var kind := "grass" if e < 1.0 and (absf(gp.x) > 36.0 or absf(gp.z) > 46.0) else "asphalt"
				if step_sfx == null:
					step_sfx = AudioStreamPlayer.new()
					step_sfx.bus = "SFX"
					add_child(step_sfx)
				# v9: pack v3, six step variants, never the same twice in a row, pitch ±5%; softer on grass
				step_sfx.stream = Sfx.variant("step", 6)
				step_sfx.pitch_scale = randf_range(0.95, 1.05)
				step_sfx.volume_db = (-18.0 if v < 3.0 else -14.0) + (-4.0 if kind == "grass" else 0.0) + randf_range(-1.5, 1.5)
				step_sfx.play()
		rig.global_position = global_position + Vector3(0, 1.65, 0) + Basis(Vector3.UP, yaw) * Vector3(0.45, 0, 0)
		arm.spring_length = lerpf(arm.spring_length, 4.2, clampf(delta * 3.0, 0.0, 1.0))
	if car != null:
		stamina_step(delta, false, false)   # 12-31: the stamina clock refills while driving too
	if ui != null:
		ui.stamina = stamina
		ui.stamina_locked = exhausted
	rig.rotation = Vector3(pitch, yaw, 0)
	# short camera shake after a crash
	# owner 12-30: the shake follows the hit's direction and dies away (a damped swing along the
	# push, not random jitter); a hard hit also widens the view for a moment
	if fov_kick > 0.0:
		fov_kick = maxf(fov_kick - delta * 14.0, 0.0)
		cam.fov += fov_kick * delta * 6.0
	if shake > 0.0:
		shake = maxf(shake - delta * 1.8, 0.0)
		_shake_t += delta
		var sw := sin(_shake_t * 38.0) * shake * exp(-_shake_t * 3.0)
		cam.h_offset = shake_dir.x * sw * 0.45
		cam.v_offset = shake_dir.y * sw * 0.30 + randf_range(-0.15, 0.15) * shake * 0.25
	elif cam.h_offset != 0.0 or cam.v_offset != 0.0:
		cam.h_offset = 0.0
		cam.v_offset = 0.0

## 12-30: airborne against a vehicle and pressing into it: grab its roof edge and hoist when the edge is
## within arm reach (a car roof, a van, the rear/side of a bus). Too high or not pushing: stays blocked
## outside (normal collision). Deterministic: reads the slide collision of this frame.
func _try_mantle() -> bool:
	if _mantle_on or is_on_floor() or velocity.y > 6.0:
		return false
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var b := c.get_collider()
		if not (b is Car):
			continue
		var car := b as Car
		if (car.collision_layer & 2) == 0 or car.collision_layer == 0:
			continue
		var n := c.get_normal()
		n.y = 0.0
		if n.length_squared() < 0.01:
			continue   # floor/roof contact, not a wall
		n = n.normalized()
		var inward := -n
		if Vector2(_hv.x, _hv.z).dot(Vector2(inward.x, inward.z)) < 0.5:
			continue   # not pressing into the car
		var top := car.top_y()
		var rise := top - global_position.y
		if rise < MANTLE_MIN or rise > MANTLE_REACH:
			continue
		# landing spot: a little past the wall contact, clamped safely inside the roof footprint
		var hit := c.get_position()
		var spot := Vector3(hit.x + inward.x * (0.3 + 0.5), top + 0.02, hit.z + inward.z * (0.3 + 0.5))
		var loc := car.global_transform.affine_inverse() * spot
		loc.x = clampf(loc.x, -(car.half_w - MANTLE_PAD), car.half_w - MANTLE_PAD)
		loc.z = clampf(loc.z, -(car.half_l - MANTLE_PAD), car.half_l - MANTLE_PAD)
		spot = car.global_transform * loc
		spot.y = top + 0.02
		yaw = atan2(-inward.x, -inward.z)   # face the car, hands on its edge
		body.rotation.y = yaw
		_mantle_from = global_position
		_mantle_to = spot
		_mantle_t = 0.0
		_mantle_dur = clampf(0.30 + 0.12 * rise, 0.32, 0.55)
		_mantle_on = true
		velocity = Vector3.ZERO
		_hv = Vector3.ZERO
		air_w = 0.0
		body.sit_w = 0.0
		body.mantle_w = 0.01
		return true
	return false

func _mantle_step(delta: float) -> void:
	_mantle_t = minf(_mantle_t + delta, _mantle_dur)
	var k := _mantle_t / _mantle_dur
	# hands plant first: the rise leads the glide onto the roof
	var ky := 1.0 - pow(1.0 - clampf(k / 0.7, 0.0, 1.0), 2.0)
	var kx := clampf((k - 0.42) / 0.58, 0.0, 1.0)
	kx = kx * kx * (3.0 - 2.0 * kx)
	var p := _mantle_from
	p.y = lerpf(_mantle_from.y, _mantle_to.y, ky)
	p.x = lerpf(_mantle_from.x, _mantle_to.x, kx)
	p.z = lerpf(_mantle_from.z, _mantle_to.z, kx)
	global_position = p
	velocity = Vector3.ZERO
	body.mantle_w = sin(k * PI)
	body.animate(delta, 0.0, false)
	rig.global_position = global_position + Vector3(0, 1.65, 0) + Basis(Vector3.UP, yaw) * Vector3(0.45, 0, 0)
	arm.spring_length = lerpf(arm.spring_length, 4.2, clampf(delta * 3.0, 0.0, 1.0))
	if _mantle_t >= _mantle_dur:
		_mantle_on = false
		body.mantle_w = 0.0
		global_position = _mantle_to
		velocity = Vector3.ZERO
		mantles += 1

var shake := 0.0
var shake_dir := Vector2(1, 0.4)   # owner 12-30: screen direction of the last hit's push
var _shake_t := 0.0
var fov_kick := 0.0
var _hv := Vector3.ZERO   # review stage 3: eased ground velocity on foot
const WALK_ACCEL := 9.0    # m/s^2 setting off (walk speed in about 0.3 s)
const WALK_DECEL := 16.0   # m/s^2 stopping
static func walk_step(hv: Vector3, target: Vector3, delta: float) -> Vector3:
	var a := WALK_DECEL if target.length() < hv.length() - 0.01 else WALK_ACCEL
	return hv.move_toward(target, a * delta)

## review stage 3: camera shake grows with the impact (square of the closing speed): a tap barely
## moves the camera, a hard crash shakes it like before (0.45 at about 26 m/s).
static func shake_for(strength: float) -> float:
	return clampf(0.04 + strength * strength / 1650.0, 0.04, 0.45)
var bot := false   # benchmark auto-driver (main.bench)

func _on_crash(strength: float) -> void:
	shake = maxf(shake, shake_for(strength))   # v8: gentler (owner: too violent); review 3: by impact
	_shake_t = 0.0
	if car and car.last_hit_dir != Vector3.ZERO:
		var bx := car.global_transform.basis
		shake_dir = Vector2(bx.x.dot(car.last_hit_dir), 0.5 + 0.5 * absf(bx.z.dot(car.last_hit_dir))).normalized()
	if strength >= Car.HEAVY_HIT:
		fov_kick = 6.0
	# Phase 10cj 4b: the 9f hit-stop (the world frozen for 60 ms on a hard hit) is gone: on the phone it
	# read as a lag right at the moment of the crash (owner, build 297)
	# Phase 9a: a hard hit on a motorbike throws the rider off; a light one does not (owner)
	if car and car.is_bike and strength > THROW_SPEED and busy <= 0.0:
		_throw_off.call_deferred(strength)

## Closing speed (m/s, about 29 km/h) above which a motorbike rider is thrown off.
const THROW_SPEED := 8.0
var down_t := 0.0
signal thrown

func _throw_off(strength: float) -> void:
	var c := car
	if c == null:
		return
	body.set_helmet(false)
	var fwd := -c.global_transform.basis.z
	car = null
	if cam_inside:
		toggle_cam()
	Sfx.set_inside(false)
	c.mode = Car.Mode.PARKED
	c.speed = 0.0
	c.fallen = true
	if c.crashed.is_connected(_on_crash):
		c.crashed.disconnect(_on_crash)
	_free_from(c)
	collision_mask_off_for(c)
	global_position = c.global_position + Vector3(0, 0.6, 0) + fwd * 0.8
	reset_physics_interpolation()   # 12-31 deep audit: thrown from the car by a deferred call (outside the physics tick)
	velocity = fwd * clampf(strength * 0.55, 3.0, 9.0) + Vector3(0, 3.2, 0)
	down_t = DOWN_TIME
	_roll = 0.0
	_down_yaw = _yaw_of(fwd)
	_roll_dir = 1.0 if randf() < 0.5 else -1.0
	body.basis = _lying_basis()
	body.position = Vector3(0, LIE_Y, 0)
	shake = 0.45
	thrown.emit()

## The thrown rider must not snag on his own bike for the first moment of the fall.
func collision_mask_off_for(c: Car) -> void:
	add_collision_exception_with(c)
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(c):
			remove_collision_exception_with(c))

## Phase 10 (task 2): the thrown rider rolls along the road (a log roll about his own length, as fast
## as he slides), settles on his back or front once slow, lies still a moment, then gets up over GET_UP s
## (pivoting up on his feet), instead of snapping upright.
const DOWN_TIME := 3.4
const GET_UP := 0.9
const LIE_Y := 0.2
const ROLL_R := 0.24     # body "radius" for the roll: rad/s = sliding speed / ROLL_R
var _roll := 0.0
var _roll_dir := 1.0
var _down_yaw := 0.0

## Lying flat, head toward the throw, turned `_roll` about the head-to-feet axis.
func _lying_basis() -> Basis:
	return Basis(Vector3.UP, _down_yaw) * Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, _roll)

## Phase 9a: lying on the road after being thrown, sliding to a stop, then getting up.
func _down(delta: float) -> void:
	down_t -= delta
	if is_on_floor():
		var k := exp(-3.5 * delta)
		velocity.x *= k
		velocity.z *= k
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	body.animate(delta, 0.0)
	rig.global_position = global_position + Vector3(0, 1.4, 0)
	arm.spring_length = lerpf(arm.spring_length, 5.0, clampf(delta * 3.0, 0.0, 1.0))
	rig.rotation = Vector3(pitch, yaw, 0)
	var hs := Vector2(velocity.x, velocity.z).length()
	if down_t > GET_UP:
		if hs > 0.6:
			_roll += _roll_dir * hs / ROLL_R * delta
		else:
			# slowed down: settle flat on the back or the front
			_roll = move_toward(_roll, roundf(_roll / PI) * PI, delta * 5.0)
		body.basis = _lying_basis()
		body.position = Vector3(0, LIE_Y, 0)
	elif down_t > 0.0:
		var k := smoothstep(0.0, 1.0, 1.0 - down_t / GET_UP)
		var up := Basis(Vector3.UP, _down_yaw)
		body.basis = Basis(Quaternion(_lying_basis()).slerp(Quaternion(up), k))
		body.position = Vector3(0, LIE_Y * (1.0 - k), 0)
	if down_t <= 0.0:
		down_t = 0.0
		body.rotation = Vector3(0, _down_yaw, 0)
		body.position = Vector3.ZERO

## In-car camera, like San Andreas' close view: chase view or a hood camera just above the bonnet.
## (A driver's-seat eye was tried; the models' tinted glass is opaque in the Compatibility renderer.)
const EYE_Y := 1.18
var cam_inside := false
var step_t := 0.0
var step_sfx: AudioStreamPlayer
var look_off := 0.0

func toggle_cam() -> void:
	cam_inside = not cam_inside
	look_off = 0.0
	cam.near = 0.05 if cam_inside else 0.25
	Sfx.set_inside(cam_inside)
	if cam_inside:
		pitch = -0.04

func aim() -> void:
	aim_timer = 0.8

# ---- getting in and out (v9.3). Getting in: walk to a spot just behind the door's swing, the door
# opens on its hinge, step into the opening standing upright, turn the back to the seat and sit down
# (hips lowered to seat height, thighs forward), then slide sideways into the cabin while the legs swing
# in and the head ducks under the frame, and the door shuts. Getting out is the same backwards. If the
# driver's side is blocked (wall, another car) Arash uses the passenger door and slides across.
# Every step is a move of the root along a path that stays outside the shell or inside the opening/cabin.
var busy := 0.0
## Task 12: talking to a traffic driver (borrowing the car): the stick is ignored; he walks on his
## own to walk_goal (when set) and then turns to face face_to.
var talking := false
var walk_goal := Vector3.INF
var face_to := Vector3.INF
var hold := false   # screenshots: keep the getting-in pose still
var _tr := {}
var _steps: Array = []
const WALK_SPEED := 2.0
const T_DOOR := 0.45
const T_TURN := 0.35
const T_SIT := 0.5
const T_SLIDE := 0.7
## Phase 10am: getting out of a car, about 0.6 s in all on the driver's side
const EXIT_DOOR := 0.12
const EXIT_SILL := 0.10
const EXIT_RISE := 0.20
const EXIT_STEP := 0.20
## Phase 10bf: getting in, about 0.7 s on the driver's side (the steps of the way out, backwards)
const ENTER_APPROACH := 0.30   # the step to the door takes this long...
const ENTER_SPEED_MIN := 3.0   # ...at 3 to 16 m/s (a dash round the bonnet when he stands in front)
const ENTER_SPEED_MAX := 16.0
const ENTER_STEP := 0.14       # into the opening while the door swings open
const ENTER_DIP := 0.18        # down into the seat through the opening
const ENTER_SILL := 0.10       # across onto the seat
const ENTER_CLOSE := 0.10      # the door shuts
## Hip height of Arash standing (metres above his feet), measured from the skeleton at first use.
var _hip_h := 0.0

func _hip_height() -> float:
	if _hip_h <= 0.0:
		_hip_h = 0.95
		if body and body.skel and body.skel.find_bone("Hips") >= 0:
			var y := body.bone_world("Hips").y - body.global_position.y
			if y > 0.5 and y < 1.3:
				_hip_h = y
	return _hip_h

## Door geometry of `c` on `side` ("L" driver, "R" passenger) in the car's own frame.
func _door(c: Car, side: String) -> Dictionary:
	var sx := -1.0 if side == "L" else 1.0
	var h := c.visual.get_node_or_null("Door" + side) as Node3D
	var box: AABB = c.visual.get_meta("box") if c.visual.has_meta("box") else AABB(Vector3(-c.half_w, 0, -c.half_l), Vector3(c.half_w * 2, 1.4, c.half_l * 2))
	var z0 := -c.half_l * 0.44
	var z1 := c.half_l * 0.08
	if h and h.has_meta("box"):
		var db: AABB = h.get_meta("box")
		z0 = db.position.z
		z1 = db.end.z
	var seat_z := z1 - 0.34
	var seat_h := box.position.y + box.size.y * 0.36
	return {"sx": sx, "z0": z0, "z1": z1, "seat_z": seat_z, "seat_h": seat_h, "len": z1 - z0,
		"edge": sx * (c.half_w + 0.02),
		"wait": Vector3(sx * (c.half_w + 0.5), 0.0, z1 + 0.25),
		"stand": Vector3(sx * (c.half_w + 0.36), 0.0, seat_z + 0.02),
		"seat": Vector3(-c.half_w * 0.40, 0.0, seat_z)}

## Whether a standing person fits at the car-frame point `local` (same query as stepping out).
func _free_at(c: Car, local: Vector3) -> bool:
	return _free_at_y(c, local, 0.0)

## Same test standing on a floor at height `base_y` (0 on the ground, the deck top on a bridge).
func _free_at_y(c: Car, local: Vector3, base_y: float) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 0.3
	sh.height = 1.7
	q.shape = sh
	q.collision_mask = 1 | 2
	q.exclude = [c.get_rid(), get_rid()]
	var p := c.global_transform * Vector3(local.x, 0.0, local.z)
	q.transform = Transform3D(Basis.IDENTITY, Vector3(p.x, base_y, p.z) + Vector3(0, 0.95, 0))
	return space.intersect_shape(q, 1).is_empty()

## 12-30 (owner: «رو پل نمیشه پیاده شد»): a car on a bridge deck has y from Streamer.deck_y (> 0).
static func car_on_deck(c: Car) -> bool:
	return c.global_position.y > 0.05

## True when `local` (car frame) lies on the deck the car is on, at least 0.45 m inside the parapet
## (the player's capsule radius plus the wall), and a standing capsule fits there.
func _deck_spot_ok(c: Car, local: Vector3, fwd: Vector3) -> bool:
	var p := c.global_transform * Vector3(local.x, 0.0, local.z)
	var info := Streamer.deck_y_clear(p, fwd, c.global_position.y)
	if info[0] < 0.0 or float(info[1]) < 0.45:
		return false
	return _free_at_y(c, local, float(info[0]) + Streamer.DECK_TOP_LIFT)

## The door to use: the driver's unless a wall or another car blocks its opening. On a bridge deck also
## clear of the parapets (a side tight against the parapet falls through to the other side).
func door_side(c: Car) -> String:
	var on_deck := car_on_deck(c)
	var fwd := -c.global_transform.basis.z
	for side in ["L", "R"]:
		var d := _door(c, side)
		if on_deck:
			if _deck_spot_ok(c, d["stand"], fwd) and _deck_spot_ok(c, d["wait"], fwd):
				return side
		elif _free_at(c, d["stand"]) and _free_at(c, d["wait"]):
			return side
	return "L"

## Phase 10bf: the door to get in by: the nearer free one (walking round the car to the driver's door
## took a second or more); the passenger door counts 1 m longer, for the slide across the seat.
func _enter_side(c: Car, p0: Vector3) -> String:
	var best := ""
	var best_len := INF
	for side in ["L", "R"]:
		var d := _door(c, side)
		if not (_free_at(c, d["stand"]) and _free_at(c, d["wait"])):
			if OS.has_environment("SAYEH_DEBUG"):
				print("ENTER SIDE ", side, " blocked")
			continue
		var pts := _walk_path(c, p0, d["wait"])
		var n := 0.0 if side == "L" else 2.0
		for i in pts.size() - 1:
			n += (pts[i] as Vector3).distance_to(pts[i + 1])
		if n < best_len:
			best_len = n
			best = side
	return best if best != "" else "L"

## Walking path in the car's frame from `a` to `b` that keeps clear of the body: straight if the line
## misses the car (grown by 0.55 m), else round the nearer end through its two corners.
func _walk_path(c: Car, a: Vector3, b: Vector3) -> Array:
	var hx := c.half_w + 0.55
	var hz := c.half_l + 0.55
	var rx := c.half_w + 0.22
	var rz := c.half_l + 0.22
	if not _seg_hits_rect(a, b, rx, rz):
		return [a, b]
	var best: Array = []
	var best_len := INF
	for ez in [-1.0, 1.0]:
		var ca := Vector3(signf(a.x if absf(a.x) > 0.01 else 1.0) * hx, 0.0, ez * hz)
		var cb := Vector3(signf(b.x if absf(b.x) > 0.01 else -1.0) * hx, 0.0, ez * hz)
		var path := [a, ca, cb, b] if ca != cb else [a, ca, b]
		if absf(a.z) > rz and signf(a.z) == ez:
			path = [a, cb, b]
		var ok := true
		var n := 0.0
		for i in path.size() - 1:
			n += (path[i] as Vector3).distance_to(path[i + 1])
			if _seg_hits_rect(path[i], path[i + 1], rx, rz):
				ok = false
		if ok and n < best_len:
			best_len = n
			best = path
	return best if not best.is_empty() else [a, b]

static func _seg_hits_rect(a: Vector3, b: Vector3, hx: float, hz: float) -> bool:
	for i in 21:
		var p := a.lerp(b, i / 20.0)
		if absf(p.x) < hx and absf(p.z) < hz:
			return true
	return false

func _yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

func enter(c: Car, instant := false) -> void:
	if down_t > 0.0 and not instant:
		return
	c.fallen = false
	if instant:
		_attach(c)
		return
	col.disabled = true
	arm.add_excluded_object(c.get_rid())
	# A traffic car stops for him first. It kept driving on its rails during the whole get-in, with
	# Arash glued to its door, and he only showed up at the wheel seconds later (owner's phone test).
	c.mode = Car.Mode.PARKED
	c.speed = 0.0
	c.knock = Vector3.ZERO
	c.knock_spin = 0.0
	c.velocity = Vector3.ZERO
	if c.is_bike:
		_enter_bike(c)
		return
	var p0 := c.global_transform.affine_inverse() * global_position
	p0.y = 0.0
	var side := _enter_side(c, p0)
	var d := _door(c, side)
	var cy := c.global_rotation.y
	var out_yaw := cy + (PI * 0.5 if side == "L" else -PI * 0.5)    # facing away from the car
	var sink := _hip_height() - float(d["seat_h"])
	# Phase 10bf: getting in is the way out backwards, about 0.7 s on the driver's side (owner's phone
	# test of build 245: the old get-in took about 6 s with a slow walk, turn and sit-down). A brisk step
	# to the door (0.25 s or less unless he is far off), the door opens while he steps into the opening,
	# he drops into the seat through it (the hips go down, the head ducks under the frame) and slides
	# onto it, and the door shuts.
	_steps = []
	var pts := _walk_path(c, p0, d["wait"])
	var dist := 0.0
	for i in pts.size() - 1:
		dist += (pts[i] as Vector3).distance_to(pts[i + 1])
	var spd := clampf(dist / ENTER_APPROACH, ENTER_SPEED_MIN, ENTER_SPEED_MAX)
	for i in pts.size() - 1:
		_steps.append({"k": "walk", "t": maxf((pts[i] as Vector3).distance_to(pts[i + 1]) / spd, 0.04), "a": pts[i], "b": pts[i + 1]})
	var mid := Vector3(d["edge"] * 0.55, 0.0, d["seat_z"])
	var half_yaw := lerp_angle(cy, out_yaw, 0.5)
	_steps.append_array([
		{"k": "walk", "t": ENTER_STEP, "a": d["wait"], "b": d["stand"], "open": true},
		{"k": "dip", "t": ENTER_DIP, "a": d["stand"], "b": mid, "yaw1": half_yaw, "sink": sink},
		{"k": "slide", "t": ENTER_SILL if side == "L" else ENTER_SILL + 0.25, "a": mid, "b": d["seat"], "yaw0": half_yaw, "yaw1": cy, "sink": sink},
		{"k": "door", "t": ENTER_CLOSE, "open": 0.0},
	])
	_tr = {"car": c, "kind": "in", "side": side, "i": 0, "t": 0.0, "door": 0.0, "gy": c.global_position.y}
	if OS.has_environment("SAYEH_DEBUG"):
		print("ENTER PLAN ", c.model, " side ", side, " from ", p0, " path ", pts)
	busy = 1.0
	Sfx.play3d(c, Sfx.v3("door_open"), -4.0, 0.04, 8.0)

## v9.5 gate B: getting on a motorbike from its left: walk to it, face forward, swing a leg over (the
## hips come down onto the seat with the knees apart), slide onto the seat. No doors.
func _bike_seat(c: Car) -> Dictionary:
	var m := CarModels.spec(c.model)
	var sz: float = m["seat_z"]
	return {"wait": Vector3(-0.85, 0.0, sz + 0.2), "stand": Vector3(-0.42, 0.0, sz), "seat": Vector3(0.0, 0.0, sz),
		"sink": _hip_height() - float(m["seat_y"]) - 0.12}   # the hip joint sits above the seat

func _enter_bike(c: Car) -> void:
	var d := _bike_seat(c)
	var cy := c.global_rotation.y
	var p0 := c.global_transform.affine_inverse() * global_position
	p0.y = 0.0
	_steps = [
		{"k": "walk", "t": maxf(p0.distance_to(d["wait"]) / WALK_SPEED, 0.12), "a": p0, "b": d["wait"]},
		{"k": "walk", "t": 0.4, "a": d["wait"], "b": d["stand"]},
		{"k": "turn", "t": T_TURN, "yaw": cy},
		{"k": "sit", "t": T_SIT, "sink": d["sink"], "at": d["stand"]},
		{"k": "slide", "t": 0.45, "a": d["stand"], "b": d["seat"], "yaw0": cy, "yaw1": cy, "sink": d["sink"]},
	]
	_tr = {"car": c, "kind": "in", "side": "L", "i": 0, "t": 0.0, "door": 0.0}
	busy = 1.0
	body.straddle = 1.0

func _leave_bike(c: Car) -> void:
	var d := _bike_seat(c)
	var cy := c.global_rotation.y
	_steps = [
		{"k": "slide", "t": 0.45, "a": d["seat"], "b": d["stand"], "yaw0": cy, "yaw1": cy, "sink": d["sink"]},
		{"k": "stand", "t": T_SIT, "sink": d["sink"], "at": d["stand"]},
		{"k": "walk", "t": 0.5, "a": d["stand"], "b": d["wait"]},
	]
	_tr = {"car": c, "kind": "out", "side": "L", "i": 0, "t": 0.0, "door": 0.0}
	busy = 1.0
	global_position = c.global_transform * d["seat"]
	global_position.y = 0.0
	body.visible = true
	body.straddle = 1.0
	body.sit_w = 1.0
	body.lean_w = 0.0
	body.position = Vector3(0, -float(d["sink"]), 0)
	body.rotation = Vector3(0, cy, 0)

## Each frame on the motorbike: the rider sits on the seat, leans with the bike and a little forward.
func _ride_pose(delta: float) -> void:
	var lp := car.visual.get_node_or_null("Lean") as Node3D
	if lp == null:
		return
	var d := _bike_seat(car)
	body.set_helmet(not car.pedal)   # Phase 10cj: the helmet on a motorbike, not on the bicycle
	body.global_transform = lp.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, -float(d["sink"]), float(d["seat"].z)))
	body.sit_w = 1.0
	body.straddle = 1.0
	body.lean_w = 0.35
	var g := CarModels.grips(car.visual)
	if g.size() == 2:
		body.grip_l = g[0]
		body.grip_r = g[1]
		body.grip_w = 1.0
	else:
		body.grip_w = 0.0
	body.animate(delta, 0.0)

func _attach(c: Car) -> void:
	car = c
	c.mode = Car.Mode.PLAYER
	if not c.crashed.is_connected(_on_crash):
		c.crashed.connect(_on_crash)
	body.visible = c.is_bike   # the rider shows on a motorbike
	body.position = Vector3.ZERO
	body.sit_w = 1.0 if c.is_bike else 0.0
	body.lean_w = 0.0
	col.disabled = true
	arm.add_excluded_object(c.get_rid())
	yaw = c.global_rotation.y
	CarModels.set_door(c.visual, "L", 0.0)
	CarModels.set_door(c.visual, "R", 0.0)
	Sfx.play3d(c, Sfx.v3("door_close"), -4.0, 0.04, 8.0)
	c.start_engine()

func leave(instant := false) -> void:
	if car == null:
		return
	body.set_helmet(false)
	var c := car
	car = null
	if cam_inside:
		toggle_cam()
	Sfx.set_inside(false)
	c.mode = Car.Mode.PARKED
	c.speed = 0.0
	if c.crashed.is_connected(_on_crash):
		c.crashed.disconnect(_on_crash)
	var out := _exit_spot(c)
	if instant:
		global_position = out
		reset_physics_interpolation()   # 12-31 deep audit: a teleport from the HUD signal (outside the physics tick) must not glide
		_free_from(c)
		return
	if c.is_bike:
		_leave_bike(c)
		return
	# Phase 10am: the old way out took about 2.7 s and slid Arash outside the shell still seated at seat
	# height (owner's phone test: after getting out he kept the sitting pose, floating by the driver's
	# door). Now, about 0.6 s on the driver's side: the door opens, he slides to the sill and rises out
	# of the seat while stepping through the opening, stands on the ground, steps back clear of the
	# door's swing while it shuts, and the seated pose is cleared and his feet snapped to the ground.
	var side := door_side(c)
	var d := _door(c, side)
	var fwd := -c.global_transform.basis.z
	if car_on_deck(c) and not (_deck_spot_ok(c, d["stand"], fwd) and _deck_spot_ok(c, d["wait"], fwd)):
		# 12-30: both doors tight against the parapets: step out behind or in front on the deck
		# (no door swing needed at the edge); never leave the player stuck inside the car
		global_position = out
		reset_physics_interpolation()   # 12-31 deep audit: teleport outside the physics tick: no interpolated glide
		busy = 0.0
		_tr = {}
		_steps = []
		_free_from(c)
		return
	var cy := c.global_rotation.y
	var out_yaw := cy + (PI * 0.5 if side == "L" else -PI * 0.5)
	var sink := _hip_height() - float(d["seat_h"])
	var mid := Vector3(d["edge"] * 0.55, 0.0, d["seat_z"])
	_steps = [
		{"k": "door", "t": EXIT_DOOR, "open": 1.0},
		{"k": "slide", "t": EXIT_SILL if side == "L" else EXIT_SILL + 0.25, "a": d["seat"], "b": mid, "yaw0": cy, "yaw1": lerp_angle(cy, out_yaw, 0.5), "sink": sink},
		{"k": "rise", "t": EXIT_RISE, "a": mid, "b": d["stand"], "yaw0": lerp_angle(cy, out_yaw, 0.5), "yaw1": out_yaw, "sink": sink},
		{"k": "walk", "t": EXIT_STEP, "a": d["stand"], "b": d["wait"], "close": true},
	]
	_tr = {"car": c, "kind": "out", "side": side, "i": 0, "t": 0.0, "door": 0.0,
		"gy": _ground_y(c.global_transform * (d["wait"] as Vector3), c, c.global_position.y)}
	busy = 1.0
	global_position = c.global_transform * d["seat"]
	global_position.y = c.global_position.y
	body.visible = true
	body.sit_w = 1.0
	body.lean_w = 0.0
	body.position.y = -sink
	body.rotation.y = cy
	Sfx.play3d(c, Sfx.v3("door_open"), -4.0, 0.04, 8.0)

func _free_from(c: Car) -> void:
	body.visible = true
	body.rotation = Vector3(0, body.rotation.y, 0)
	body.position = Vector3.ZERO
	body.clear_sit()   # Phase 10am: the seated pose is stopped and the bones go back to the idle clip
	air_w = 0.0
	velocity = Vector3.ZERO
	col.disabled = false
	# Phase 10am: stand on the ground under him (kerb, podium or road), not at a fixed height
	global_position.y = _ground_y(global_position, c, global_position.y)
	apply_floor_snap()
	arm.clear_excluded_objects()
	CarModels.set_door(c.visual, "L", 0.0)
	CarModels.set_door(c.visual, "R", 0.0)

## Height of the ground (static world, layer 1) under `p`, or `fallback` when nothing is found.
## 12-30: a bridge deck has no collision top, so on a deck the surface is the deck's asphalt top.
func _ground_y(p: Vector3, c: Car, fallback: float) -> float:
	var gy := fallback
	if is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.2, 0), p - Vector3(0, 3.0, 0))
		q.collision_mask = 1
		q.exclude = [get_rid()] if c == null else [get_rid(), c.get_rid()]
		var r := get_world_3d().direct_space_state.intersect_ray(q)
		if not r.is_empty():
			gy = (r["position"] as Vector3).y
	if not Streamer.deck_any.is_empty():
		var cur := p.y
		if c != null:
			cur = maxf(cur, c.global_position.y)
		if cur > 0.3 or (c != null and car_on_deck(c)):
			var fwd := -c.global_transform.basis.z if c != null else Vector3.ZERO
			var dy := Streamer.deck_y(p, fwd, cur)
			if dy >= 0.0:
				var top := dy + Streamer.DECK_TOP_LIFT
				if top >= gy - 0.2 and absf(top - cur) < 2.0:
					return top
	return gy

## 12-30: top of the bridge deck under p (deck y + its asphalt lift) when the deck is at p's height, else -1.
func _deck_floor_y(p: Vector3) -> float:
	if Streamer.deck_any.is_empty():
		return -1.0
	var fwd := Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, -1.0)
	var y := Streamer.deck_y(p, fwd, p.y)
	return -1.0 if y < 0.0 else y + Streamer.DECK_TOP_LIFT

## Phase 10am (smoke): how far the lower foot is above the ground and whether the seated pose is gone.
func feet_report() -> Dictionary:
	var g := _ground_y(global_position, null, 0.0)
	var feet := INF
	for b in ["LeftToeBase", "RightToeBase"]:
		feet = minf(feet, body.bone_world(b).y)
	var root := body.global_position.y
	var knees := INF
	var hips := body.bone_world("Hips").y
	for b in ["LeftLeg", "RightLeg"]:
		knees = minf(knees, hips - body.bone_world(b).y)
	return {"ground": g, "root_gap": root - g, "toe_gap": feet - g, "sit_w": body.sit_w, "lean_w": body.lean_w,
		"air_w": air_w, "hip_over_knee": knees, "on_floor": is_on_floor(), "busy": busy}

## One frame of the getting-in/out sequence: runs the current step, moves on when it is done.
func _transition(delta: float) -> void:
	var c: Car = _tr["car"]
	var cx := c.global_transform
	var cy := c.global_rotation.y
	_tr["t"] += delta
	var st: Dictionary = _steps[_tr["i"]]
	var k := clampf(float(_tr["t"]) / float(st["t"]), 0.0, 1.0)
	var s := k * k * (3.0 - 2.0 * k)
	var anim := 0.0
	match st["k"]:
		"walk":
			var a: Vector3 = st["a"]
			var b: Vector3 = st["b"]
			global_position = cx * a.lerp(b, k)
			global_position.y = lerpf(cx.origin.y, float(_tr["gy"]), s) if _tr.has("gy") else 0.0
			if st.get("open", false):
				# Phase 10bf: the door swings open while he steps into the opening
				CarModels.set_door(c.visual, _tr["side"], lerpf(float(_tr["door"]), 1.0, s))
				if k >= 1.0:
					_tr["door"] = 1.0
			if st.get("close", false):
				# Phase 10am: the door swings shut while he steps back clear of it
				CarModels.set_door(c.visual, _tr["side"], lerpf(float(_tr["door"]), 0.0, s))
				if k >= 1.0:
					_tr["door"] = 0.0
					Sfx.play3d(c, Sfx.v3("door_close"), -4.0, 0.04, 8.0)
			var dir := cx.basis * (b - a)
			if dir.length() > 0.05:
				body.rotation.y = lerp_angle(body.rotation.y, _yaw_of(dir), clampf(delta * 12.0, 0.0, 1.0))
			anim = 1.0
			if st.get("close", false) and k > 0.6:
				anim = 0.0   # Phase 10am: feet come together for the stand at the end of the step out
		"door":
			var from: float = _tr["door"]
			CarModels.set_door(c.visual, _tr["side"], lerpf(from, float(st["open"]), s))
			if k >= 1.0:
				_tr["door"] = st["open"]
				if float(st["open"]) == 0.0:
					Sfx.play3d(c, Sfx.v3("door_close"), -4.0, 0.04, 8.0)
		"turn":
			body.rotation.y = lerp_angle(body.rotation.y, float(st["yaw"]), clampf(delta * 14.0, 0.0, 1.0))
		"sit", "stand":
			var w := s if st["k"] == "sit" else 1.0 - s
			body.sit_w = w
			body.position.y = -float(st["sink"]) * w
			# back toward the seat edge a little while the hips go down
			var at: Vector3 = st["at"]
			var sx := signf(at.x)
			global_position = cx * (at + Vector3(-sx * 0.12 * w, 0.0, 0.0))
			global_position.y = cx.origin.y
		"rise":
			# Phase 10am: out of the seat and through the opening in one move: the hips come up from
			# seat height to standing, the thighs drop, the head ducks under the frame at the sill
			var a3: Vector3 = st["a"]
			var b3: Vector3 = st["b"]
			global_position = cx * a3.lerp(b3, s)
			global_position.y = cx.origin.y
			var w3 := 1.0 - s
			body.sit_w = w3
			body.position.y = -float(st["sink"]) * w3
			body.rotation.y = lerp_angle(float(st["yaw0"]), float(st["yaw1"]), s)
			body.lean_w = 0.6 * sin(PI * clampf(k * 1.4, 0.0, 1.0))
			anim = 0.6 * k
		"dip":
			# Phase 10bf: the way in, the "rise" of the way out backwards: from standing in the opening down
			# to seat height at the sill, turning from where he faced toward the seat, ducking under the frame
			if not st.has("yaw0"):
				st["yaw0"] = body.rotation.y
			var a4: Vector3 = st["a"]
			var b4: Vector3 = st["b"]
			global_position = cx * a4.lerp(b4, s)
			global_position.y = cx.origin.y   # same height as the walk before and the slide after (deck or ground)
			body.sit_w = s
			body.position.y = -float(st["sink"]) * s
			body.rotation.y = lerp_angle(float(st["yaw0"]), float(st["yaw1"]), s)
			body.lean_w = 0.6 * sin(PI * clampf((1.0 - k) * 1.4, 0.0, 1.0))
			anim = 0.6 * (1.0 - k)
		"slide":
			var a2: Vector3 = st["a"]
			var b2: Vector3 = st["b"]
			var sx2 := signf(a2.x if absf(a2.x) > absf(b2.x) else b2.x)
			var off := Vector3(-sx2 * 0.12, 0.0, 0.0) if absf(a2.x) > c.half_w else Vector3.ZERO
			global_position = cx * (a2 + off).lerp(b2, s)
			global_position.y = cx.origin.y
			body.sit_w = 1.0
			body.position.y = -float(st["sink"])
			body.rotation.y = lerp_angle(float(st["yaw0"]), float(st["yaw1"]), s)
			# duck under the door frame while crossing the sill
			var x_here := absf((cx.affine_inverse() * global_position).x)
			body.lean_w = clampf(1.0 - absf(x_here - c.half_w * 0.85) / 0.45, 0.0, 1.0)
	body.animate(delta, anim)
	if k >= 1.0:
		_tr["i"] += 1
		# 10bf: getting in carries the leftover time into the next step (no frame lost per step);
		# getting out stays as it was (owner: the exit is good, leave it)
		_tr["t"] = maxf(float(_tr["t"]) - float(st["t"]), 0.0) if _tr["kind"] == "in" else 0.0
		if _tr["i"] >= _steps.size():
			busy = 0.0
			if _tr["kind"] == "in":
				_attach(c)
			else:
				_free_from(c)
		elif _tr["kind"] == "in" and float(_tr["t"]) > 0.0:
			_transition(0.0)   # 10bf: the next step starts in this same frame, at the leftover time
			return
	# camera a little back and up so the whole move is seen
	rig.global_position = global_position + Vector3(0, 2.0, 0) + Basis(Vector3.UP, yaw) * Vector3(0.45, 0, 0)
	arm.spring_length = lerpf(arm.spring_length, 5.6, clampf(delta * 3.0, 0.0, 1.0))
	rig.rotation = Vector3(pitch, yaw, 0)

## A free spot beside the car to step out to: driver's side, then passenger side, behind, in front.
## (Stepping out blindly 1.6 m to the left could put Arash inside the next car, head through its roof.)
## 12-30: on a bridge deck the spot stays inside the parapets and stands on the deck's asphalt top.
func _exit_spot(c: Car) -> Vector3:
	var b := c.global_transform.basis
	var on_deck := car_on_deck(c)
	var fwd := -b.z
	var tries := [-b.x * (c.half_w + 0.7), b.x * (c.half_w + 0.7), b.z * (c.half_l + 0.8), -b.z * (c.half_l + 0.8)]
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := CapsuleShape3D.new()
	sh.radius = 0.32
	sh.height = 1.7
	q.shape = sh
	q.collision_mask = 1 | 2
	q.exclude = [c.get_rid(), get_rid()]
	var best_deck := Vector3.INF
	var best_clear := -1.0
	for o: Vector3 in tries:
		var p := c.global_position + o
		if on_deck:
			var info := Streamer.deck_y_clear(p, fwd, c.global_position.y)
			if info[0] >= 0.0:
				var top: float = float(info[0]) + Streamer.DECK_TOP_LIFT
				var clear: float = float(info[1])
				if clear > best_clear:
					best_clear = clear
					best_deck = Vector3(p.x, top, p.z)
				if clear >= 0.42:
					q.transform = Transform3D(Basis.IDENTITY, Vector3(p.x, top, p.z) + Vector3(0, 0.95, 0))
					if space.intersect_shape(q, 1).is_empty():
						return Vector3(p.x, top, p.z)
			continue
		p.y = 0.0
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.95, 0))
		if space.intersect_shape(q, 1).is_empty():
			return p
	if on_deck and best_clear >= 0.0:
		return best_deck
	var f: Vector3 = c.global_position + tries[0]
	f.y = 0.0
	return f

## Smoke test (v9.3): how many of the head and thigh joints are inside the car's shell right now, outside
## the cabin and outside the open door's aperture (0 means nothing passes through the body).
func through_body(c: Car) -> int:
	if not body.visible:
		return 0
	var box: AABB = c.visual.get_meta("box")
	var inv := c.global_transform.affine_inverse()
	var dl := _door(c, "L")
	var n := 0
	for b in ["Head", "LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg"]:
		var p := inv * body.bone_world(b)
		var shell := box.grow(-0.03).has_point(p)
		var cabin := absf(p.x) < c.half_w - 0.14 and p.y > box.position.y + 0.22 and p.y < box.end.y - 0.04 \
			and p.z > float(dl["z0"]) - 0.05 and p.z < c.half_l * 0.55
		var aperture := absf(p.x) > c.half_w - 0.35 and p.z > float(dl["z0"]) and p.z < float(dl["z1"]) \
			and p.y > box.position.y + box.size.y * 0.18 and p.y < box.position.y + box.size.y * 0.93
		if shell and not cabin and not aperture:
			n += 1
			if OS.has_environment("SAYEH_DEBUG"):
				print("THROUGH step=%s/%d bone=%s p=%s box=%s z0=%.2f z1=%.2f" % [_steps[_tr.get("i", 0)]["k"] if _tr.get("i", 0) < _steps.size() else "-", _tr.get("i", 0), b, p, box, dl["z0"], dl["z1"]])
	return n

## Phase 10aa: script time of this part for the HUD's cpu-by-part line (Profiler.part_line).
func _physics_process(delta: float) -> void:
	if not Profiler.on:
		_physics_process_timed(delta)
		return
	var t0 := Time.get_ticks_usec()
	_physics_process_timed(delta)
	Profiler.add("player", Time.get_ticks_usec() - t0)
