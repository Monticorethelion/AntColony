class_name ColonyAnt
extends Ant
## A living ant built on the core Ant API (place / go_to / stop / arrived / path_failed / job / caste /
## carrying / stats stay intact). Adds:
##  - Catmull-Rom spline locomotion through the nav path (no grid zigzag), with speed jitter and pauses
##  - surface-hugging orientation: feet toward floor, wall or ceiling; body tilts on slopes
##  - tripod gait whose phase advances with distance walked (no foot sliding)
##  - antennae that probe ahead, greeting taps, idle grooming, work bobbing, smooth turn-arounds
## An AntColony ticks and renders managed ants in bulk; a standalone ColonyAnt ticks/draws itself.

const STRIDE_PX := 5.6     ## body travel per gait cycle at size 1 (4 x shader stride amplitude)
const FOOT_Y := 3.7        ## local foot line (shader GROUND)
const ANT_MIN := -1.2      ## antenna angle encoding range (see ant_body.gdshader)
const ANT_RANGE := 3.2

var managed := false               ## true while an AntColony ticks + renders this ant
var caste_index := 0
var size := 1.0                    ## final visual scale (caste x individual variation)
var tint := Color.WHITE
var line_pos := Vector2.ZERO       ## position on the path centre line (cell centres)
var up := Vector2.UP               ## smoothed surface normal, points away from the surface
var body_rot := 0.0
var facing := 1.0                  ## +1 / -1 along the body tangent
var facing_vis := 1.0              ## animated through 0 for a quick turn-around
var gait := 0.0
var stride_amt := 0.0
var antenna_near := 0.0
var antenna_far := 0.0
var groom := 0.0
var pause_t := 0.0
var greet_t := 0.0
var greet_cd := 0.0
var idle_t := 0.0
var work_t := 0.0                  ## > 0 while handling/digging in place: body bobs, legs shuffle
var cur_speed := 0.0               ## px/s actually travelled this frame
var lane := 0.0                    ## small offset off the surface so crowds don't stack exactly
## ambient-life bookkeeping (used by AntLife when job == "idle")
var role := ""
var errand := ""
var errand_cell := Vector2i.ZERO
var dwell := 0.0

var _caste_cache := ""
var _carry_cache := ""
var _carry_slot := 0
var _speed_mul := 1.0
var _leg_len := 1.0
var _surf_key := Vector3i(-9999, 0, 0)
var _surf_up := Vector2.UP
var _seed := 0.0
var _jf := 1.0
var _pts := PackedVector2Array()
var _seg := 0
var _seg_t := 0.0
var _surf := Vector2i(0, 1)        ## grid direction of the surface we cling to
var _time := 0.0

func _init() -> void:
	speed = 52.0
	_seed = randf() * 100.0
	_jf = randf_range(1.3, 2.6)
	lane = randf_range(-0.6, 0.8)
	var v := randf_range(0.88, 1.12)
	tint = Color(v, v * randf_range(0.95, 1.04), v, 1.0)
	gait = randf() * TAU

func _apply_caste() -> void:
	_caste_cache = caste
	caste_index = AntCastes.index_of(caste)
	size = AntCastes.SIZE[caste_index] * randf_range(0.94, 1.06)
	_speed_mul = AntCastes.SPEED[caste_index]
	_leg_len = AntCastes.SHAPE[caste_index].w

func place(c: Vector2i) -> void:
	super.place(c)
	line_pos = position
	_pts.clear()
	_surf = Vector2i(0, 1)
	up = _surface_up(c)
	_sync_visual(0.0)

func go_to(target: Vector2i, nav: ColonyNav) -> bool:
	_pts.clear()
	var ok := super.go_to(target, nav)
	if ok and moving:
		_build_pts()
	return ok

func stop() -> void:
	super.stop()
	_pts.clear()

func _build_pts() -> void:
	_pts.clear()
	_pts.append(line_pos)
	for c in path:
		_pts.append(WorldData.cell_to_pos(c))
	_seg = 0
	_seg_t = 0.0

## Advance simulation + animation. t = shared clock (seconds).
func tick(dt: float, t: float) -> void:
	_time = t
	if caste != _caste_cache:
		_apply_caste()
	greet_cd -= dt
	if moving and _pts.is_empty():
		_build_pts()   # someone filled `path` directly through the base API
	var spd := 0.0
	var walking := moving
	if walking:
		if pause_t > 0.0:
			pause_t -= dt
		elif greet_t <= 0.0:
			var j := 1.0 + 0.16 * sin(t * _jf + _seed) + 0.07 * sin(t * _jf * 2.9 + _seed * 3.0)
			spd = speed * stats.speed * _speed_mul * j
			if carrying != "":
				spd *= 0.82   # laden ants are a little slower
			_advance(spd * dt)
			if randf() < dt * 0.09:
				pause_t = randf_range(0.12, 0.45)   # brief hesitation, very ant-like
	if greet_t > 0.0:
		greet_t -= dt
	cur_speed = spd
	if moving:
		idle_t = 0.0
	else:
		idle_t += dt
	# grooming in idle bouts
	var gtarget := 0.0
	if not moving and idle_t > 1.0 and work_t <= 0.0 and fmod(idle_t + _seed, 6.0) < 3.2:
		gtarget = 1.0
	groom = move_toward(groom, gtarget, dt * 3.0)
	# gait locked to ground speed
	if work_t > 0.0:
		work_t -= dt
		gait += dt * 9.0   # shuffle in place while working
		stride_amt = move_toward(stride_amt, 0.35, dt * 6.0)
	else:
		gait += spd * dt / (STRIDE_PX * _leg_len * size) * TAU
		stride_amt = move_toward(stride_amt, 1.0 if spd > 0.0 else 0.0, dt * 7.0)
	gait = fmod(gait, TAU * 64.0)
	_animate_antennae(t, spd > 0.0)
	_sync_visual(dt)
	if not managed:
		queue_redraw()

func _animate_antennae(t: float, walking: bool) -> void:
	var f := 3.0
	var amp := 0.45
	var bias := -0.15
	if walking:
		f = 7.5
		amp = 0.32
		bias = 0.4      # probing the ground ahead
	if greet_t > 0.0:
		f = 24.0
		amp = 0.5
		bias = 0.35     # rapid drumming on the other ant
	elif work_t > 0.0:
		f = 12.0
		amp = 0.3
		bias = 0.8
	antenna_near = bias + amp * sin(t * f + _seed) + 0.15 * sin(t * f * 0.37 + _seed * 2.0)
	antenna_far = bias + amp * sin(t * f * 1.13 + _seed + 2.1) + 0.15 * sin(t * f * 0.41 + _seed)

func _advance(d: float) -> void:
	var n := _pts.size()
	while d > 0.0 and _seg < n - 1:
		var seg_len := maxf(_pts[_seg].distance_to(_pts[_seg + 1]), 0.001)
		var remain := (1.0 - _seg_t) * seg_len
		if d < remain:
			_seg_t += d / seg_len
			d = 0.0
		else:
			d -= remain
			_seg += 1
			_seg_t = 0.0
			if not path.is_empty():
				cell = path[0]
				path.remove_at(0)
	var np := _spline(_seg, _seg_t)
	var mv := np - line_pos
	if mv.length_squared() > 0.0001:
		heading = mv.normalized()
	line_pos = np
	if _seg >= n - 1:
		_pts.clear()
		path.clear()
		moving = false
		arrived.emit()

func _spline(i: int, t: float) -> Vector2:
	var n := _pts.size()
	if i >= n - 1:
		return _pts[n - 1]
	var p0 := _pts[maxi(i - 1, 0)]
	var p1 := _pts[i]
	var p2 := _pts[i + 1]
	var p3 := _pts[mini(i + 2, n - 1)]
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

## Which way is "up" for an ant in this cell: away from the floor / wall / ceiling it clings to.
## Keeps the current surface while it still exists (hysteresis), prefers floors when travelling
## sideways and walls when climbing.
func _surface_up(c: Vector2i) -> Vector2:
	var w := Game.world
	if w == null:
		return Vector2.UP
	var vertical := moving and absf(heading.y) > absf(heading.x) * 1.2
	if w.is_solid(c + _surf):
		var on_wall := _surf.x != 0
		if not moving or on_wall == vertical:
			return -Vector2(_surf)
	var order: Array[Vector2i]
	if vertical:
		order = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	else:
		order = [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]
	for d in order:
		if w.is_solid(c + d):
			_surf = d
			return -Vector2(d)
	return -Vector2(_surf)

func _sync_visual(dt: float) -> void:
	var c := WorldData.pos_to_cell(line_pos)
	var vertical := moving and absf(heading.y) > absf(heading.x) * 1.2
	# the surface only changes when the cell or travel mode changes (re-check now and then for digs)
	var key := Vector3i(c.x, c.y, (2 if moving else 0) + (1 if vertical else 0))
	if key != _surf_key or (Engine.get_process_frames() + int(_seed)) % 30 == 0:
		_surf_key = key
		_surf_up = _surface_up(c)
	var n := _surf_up
	var target := n
	if moving and cur_speed > 0.0:
		# tilt the body along the direction of travel (slopes, corners), feet still toward the surface
		var o := heading.orthogonal()
		if o.dot(n) < 0.0:
			o = -o
		if o.dot(n) > 0.3:
			target = (o * 1.4 + n).normalized()
	if dt <= 0.0:
		up = target
	else:
		up = up.slerp(target, 1.0 - exp(-dt * 13.0)).normalized()
	body_rot = atan2(up.x, -up.y)
	var tangent := Vector2(cos(body_rot), sin(body_rot))
	if moving and cur_speed > 0.0:
		var fd := heading.dot(tangent)
		if absf(fd) > 0.3:
			facing = signf(fd)
	facing_vis = move_toward(facing_vis, facing, dt * 9.0) if dt > 0.0 else facing
	var bob := 0.0
	if work_t > 0.0:
		bob = absf(sin(_time * 15.0 + _seed)) * 0.9
	position = line_pos - up * (Tiles.TILE_SIZE * 0.5 - FOOT_Y * size - lane - bob)

## Encoded per-instance shader data (see ant_body.gdshader header).
func shader_custom() -> Color:
	var an := clampf((antenna_near - ANT_MIN) / ANT_RANGE, 0.0, 0.999)
	var af := clampf((antenna_far - ANT_MIN) / ANT_RANGE, 0.0, 0.999)
	if carrying != _carry_cache:
		_carry_cache = carrying
		_carry_slot = AntCastes.carry_slot(carrying)
	return Color(gait, caste_index + stride_amt * 0.98, _carry_slot + an, floorf(groom * 15.0) + af)

## Visual x scale: shrinks through zero while turning around (reads as the ant swinging round).
func x_scale() -> float:
	var f := facing_vis
	if absf(f) < 0.3:
		f = 0.3 * (signf(f) if f != 0.0 else facing)
	return f * size

func _process(delta: float) -> void:
	if managed:
		return
	tick(delta, Time.get_ticks_msec() / 1000.0)

func _draw() -> void:
	if managed:
		return
	# standalone fallback silhouette (the colony renderer is the real look)
	draw_set_transform(Vector2.ZERO, body_rot, Vector2(x_scale(), size))
	var col := Color(AntCastes.COLOR[caste_index]) * tint
	col.a = 1.0
	draw_circle(Vector2(-4.5, 0.0), 2.3, col)
	draw_circle(Vector2(0.2, -0.2), 1.5, col)
	draw_circle(Vector2(3.2, -0.6), 1.3, col)
	for i in 3:
		var hx := 1.0 - i * 0.8
		var sw := sin(gait + i * PI) * 1.4 * stride_amt
		draw_line(Vector2(hx, 0.4), Vector2(hx * 2.4 + sw, FOOT_Y), col.darkened(0.3), 0.6)
	if carrying != "":
		draw_circle(Vector2(5.8, 0.6), 1.3, AntCastes.carry_color(carrying))
