class_name ColonyAnt
extends Ant
## A living ant built on the core Ant API (place / go_to / stop / arrived / path_failed / job / caste /
## carrying / stats stay intact). Rendered SIDE-ON (profile, feet on its surface) by AntRenderer; this
## script owns locomotion:
##  - the path is turned into a "contact line": each cell's point is pushed toward the floor / wall /
##    ceiling it touches (AntSurface.grip), then smoothed with a Catmull-Rom spline. Ants walk ON
##    surfaces and round corners instead of cutting across open chambers.
##  - body rotation follows the spline tangent continuously (rate-limited, never snaps or flips)
##  - tripod gait phase advances with distance walked, so feet don't slide
##  - stop-and-sniff pauses, antenna sweeps, greeting drums, grooming, work lunges
##  - `sep_target` / `block` are set by AntColony's crowd pass (separation, queueing)
##  - two-way lanes (_lane_shift): in narrow tunnels down-/left-bound ants keep to one wall, up-/
##    right-bound ants to the other, so opposing streams pass in single file on opposite surfaces
##  - bodies don't overlap: AntColony slides crowded ants apart ALONG their surface (`push`), keeps
##    every body within ~3 px of rock (never floating mid-chamber) and makes followers queue with a
##    clear gap; ants meeting head-on stop, touch antennae, then the yielding one sidesteps into
##    depth (`far`: further from the glass, drawn behind and hazier) and they pass. Ants never walk
##    over each other (`height`, `climb_*` and `dodge` are kept only for API compatibility, always 0)
##  - turning round is a quick foreshortening flip (`turn_t`), never a pitch through vertical
##  - stop-go rhythm: short bursts of running separated by split-second halts, like real ants

const STRIDE_PX := 7.2     ## body travel per gait cycle at size 1 (= 4 x shader foot reach A)
const FOOT_DEPTH := 2.9    ## shader ground line G: body centre -> surface, at size 1
const TURN_DUR := 0.2      ## seconds for a turn-round flip
const MAX_PITCH := 0.55    ## at rest, how far (rad) the body may tilt toward / away from its surface
const ANT_MIN := -1.2      ## antenna sweep encoding range (see ant_body.gdshader)
const ANT_RANGE := 3.2
const TURN_RATE := 14.0    ## max body rotation, rad/s

var managed := false               ## true while an AntColony ticks + renders this ant
var caste_index := 0
var size := 1.0                    ## final visual scale (caste x individual variation)
var tint := Color.WHITE
var line_pos := Vector2.ZERO       ## position on the contact line (ant centre hugging the surface)
var up := Vector2.UP               ## smoothed surface normal, points away from the gripped surface
var body_rot := 0.0                ## drawn rotation (continuous)
var facing := 1.0                  ## kept for API compatibility (top-down ants never flip)
var gait := 0.0
var stride_amt := 0.0
var antenna_l := 0.0
var antenna_r := 0.0
var groom := 0.0
var pause_t := 0.0                 ## stop-and-sniff
var greet_t := 0.0
var greet_cd := 0.0
var idle_t := 0.0
var work_t := 0.0                  ## > 0 while handling/digging in place: lunges, legs shuffle
var cur_speed := 0.0               ## px/s actually travelled this frame
var look := Vector2.ZERO           ## when idle/working, turn to face this world direction
var sep := Vector2.ZERO            ## crowd separation offset (px), smoothed; never into the surface
var sep_target := Vector2.ZERO
var block := 1.0                   ## crowd speed factor (queueing behind a slower ant)
var push := Vector2.ZERO           ## hard non-overlap correction (written by AntColony, relaxes back)
var dodge := Vector2.ZERO          ## sidestep offset while letting an oncoming ant pass
var dodge_t := 0.0
var height := 0.0                  ## 0 = on the ground, 1 = on top of another ant (climbing over)
var climb_t := 0.0
var far := 0.0                     ## 0..1: stepped to the far side of the open ground (surface only)
var far_t := 0.0                   ## time left on the far side (passing an oncoming ant there)
var climb_over: ColonyAnt = null   ## unused (ants never climb over each other any more)
var zone_back := false             ## standing in a reserved zone (queen / brood): walk behind it
var background := false            ## background nest-life ant (NestLife): always behind the glass
var side_sign := 1.0               ## which perpendicular of the heading points into the surface
var turn_t := 0.0                  ## > 0 while turning round (foreshortening flip)
var _turn_to := 0.0
var flip_scale := 1.0              ## drawn length factor during the flip (1 = full profile)
var meet_with: ColonyAnt = null    ## current head-on partner (so one meeting is resolved once)
var waiting := false               ## held up behind a resting ant this frame (crowd pass)
var wait_t := 0.0                  ## how long it has been held up
var crowded := false               ## another ant within ~20 px: no dawdling (no sniff stops / halts)
var jam_t := 0.0                   ## how long it has wanted to walk but stood still (queue / knot)
var trail_acc := 0.0               ## px walked since the last scent mark
var rush_t := 0.0                  ## > 0: recruited to fresh food: runs flat out, no dawdling
## ambient-life bookkeeping (used by AntLife when job == "idle")
var role := ""
var errand := ""
var errand_cell := Vector2i.ZERO
var dwell := 0.0
var claim_cell := Vector2i(-1, -1) ## spot reserved in AntColony (destination / resting place)
var court_spot := -1               ## index into AntColony.court_spots while attending the queen
var rest_offset := Vector2.ZERO    ## at rest: slide this far along the surface (exact resting spot)

var _caste_cache := ""
var _carry_cache := ""
var _carry_slot := 0
var _speed_mul := 1.0
var _leg_len := 1.0
var _seed := 0.0
var _jf := 1.0
var _pts := PackedVector2Array()
var _grips := PackedVector2Array()
var _seg := 0
var _seg_t := 0.0
var _grip := Vector2.DOWN          ## current (interpolated) grip direction
var _time := 0.0
var _next_sniff := 2.0
var _snap := Vector2.ZERO          ## smoothed pull from the path line onto the nearest surface
var _yaw := 0.0                    ## extra head-swing yaw during sniffs (radians)
var _vel := 0.0                    ## actual ground speed (accelerates/brakes quickly, never teleports)
var _burst := 0.0                  ## time left in the current running burst
var _halt := 0.0                   ## split-second halt between bursts

func _init() -> void:
	speed = 66.0
	_seed = randf() * 100.0
	_jf = randf_range(1.3, 2.6)
	var v := randf_range(0.9, 1.1)
	tint = Color(v, v * randf_range(0.95, 1.04), v, 1.0)
	gait = randf() * TAU
	body_rot = randf() * TAU
	_next_sniff = randf_range(0.8, 3.5)

func _apply_caste() -> void:
	_caste_cache = caste
	caste_index = AntCastes.index_of(caste)
	size = AntCastes.SIZE[caste_index] * randf_range(0.95, 1.05)
	_speed_mul = AntCastes.SPEED[caste_index]
	_leg_len = AntCastes.SHAPE[caste_index].w

## How far the body centre sits from the cell centre toward the gripped surface.
## Body centre stands FOOT_DEPTH x size off its surface (the shader's ground line), so feet touch it.
## Negative for big ants (the queen): her centre sits above the cell centre.
func _hug() -> float:
	return Tiles.TILE_SIZE * 0.5 - FOOT_DEPTH * size

func contact_point(c: Vector2i) -> Vector2:
	return WorldData.cell_to_pos(c) + AntSurface.grip(c) * _hug()

func place(c: Vector2i) -> void:
	_later.clear()
	if caste != _caste_cache:
		_apply_caste()
	super.place(c)
	_grip = AntSurface.grip(c)
	if _grip == Vector2.ZERO:
		_grip = Vector2.DOWN
	line_pos = contact_point(c)
	up = -_grip
	body_rot = up.orthogonal().angle() + (PI if randf() < 0.5 else 0.0)
	_pts.clear()
	_sync_visual(0.0)

func go_to(target: Vector2i, nav: ColonyNav) -> bool:
	_pts.clear()
	_later.clear()
	var ok := super.go_to(target, nav)
	if ok and moving:
		_build_pts()
	return ok

func stop() -> void:
	super.stop()
	_pts.clear()
	_later.clear()
	_vel = 0.0

## A* happily cuts diagonally across an inside corner (wall -> floor) through open air. Real ants
## follow the surface into the corner, so for every diagonal step insert the orthogonal in-between
## cell that touches the most solid ground.
func _refine_path(from: Vector2i) -> void:
	var w := Game.world
	if w == null or path.is_empty():
		return
	var out: Array[Vector2i] = []
	var prev := from
	for c in path:
		var d := c - prev
		if d.x != 0 and d.y != 0:
			var m1 := Vector2i(c.x, prev.y)
			var m2 := Vector2i(prev.x, c.y)
			var s1 := _solid_count(m1) if Game.nav.is_walkable(m1) else -1
			var s2 := _solid_count(m2) if Game.nav.is_walkable(m2) else -1
			if s1 >= 0 or s2 >= 0:
				out.append(m1 if s1 >= s2 else m2)
		out.append(c)
		prev = c
	path = out

func _solid_count(c: Vector2i) -> int:
	var n := 0
	for d: Vector2i in AntSurface.ORTHO:
		if Game.world.is_solid(c + d):
			n += 1
	return n

## Two-way traffic keeps to lanes: in a tunnel up to three cells across, ants going DOWN take the
## left wall and ants going UP the right wall; in a tunnel up to three cells high, ants heading right
## walk the floor and ants heading left the ceiling. Opposing streams then pass on opposite surfaces in single
## file instead of meeting head-on and piling up. Wider chambers are left alone (floors win there).
func _lane_shift(from: Vector2i) -> void:
	var w := Game.world
	var n := path.size()
	if w == null or n < 3:
		return
	var out: Array[Vector2i] = path.duplicate()
	for i in range(0, n - 1):
		var prev: Vector2i = from if i == 0 else path[i - 1]
		var d := path[i + 1] - prev
		var c: Vector2i = path[i]
		var side := Vector2i.ZERO
		if absi(d.y) >= absi(d.x) and d.y != 0:
			side = Vector2i(-1, 0) if d.y > 0 else Vector2i(1, 0)
		elif d.x != 0:
			side = Vector2i(0, 1) if d.x > 0 else Vector2i(0, -1)
		else:
			continue
		# move across to the lane wall if it is at most 2 cells away (tunnels, not wide chambers)
		var before: Vector2i = from if i == 0 else out[i - 1]
		for k in range(1, 3):
			var o := c + side * k
			if not w.is_open(o):
				break
			if w.is_solid(o + side):
				# keep the route connected: the lane cell must still touch both neighbours
				var p0 := (o - before).abs()
				var p1 := (o - path[i + 1]).abs()
				if Game.nav.is_walkable(o) and maxi(p0.x, p0.y) <= 1 and maxi(p1.x, p1.y) <= 1:
					out[i] = o
				break
	path = out

const STRETCH := 96                ## cells of the route worked out at a time
var _later: Array[Vector2i] = []   ## the route past the stretch being walked, as the search gave it

## Turn the route into the line the ant walks. A walk home from the deep is thousands of cells long, so
## only a stretch of it is worked out now, and the next when the ant gets there (_extend).
func _build_pts() -> void:
	_later.clear()
	if path.size() > STRETCH * 2:
		_later = path.slice(STRETCH)
		path = path.slice(0, STRETCH)
	_pts.clear()
	_grips.clear()
	_pts.append(line_pos)
	_grips.append(_grip)
	_seg = 0
	_seg_t = 0.0
	_lay(cell)

## Smooth `path`, which carries on from `from`, and put it on the end of the line.
func _lay(from: Vector2i) -> void:
	_lane_shift(from)
	_refine_path(from)
	var hug := _hug()
	for c in path:
		var g := AntSurface.grip(c)
		_pts.append(WorldData.cell_to_pos(c) + g * hug)
		_grips.append(g if g != Vector2.ZERO else _grips[_grips.size() - 1])

func _extend() -> void:
	var left := path.duplicate()
	path = _later.slice(0, STRETCH)
	_later = _later.slice(STRETCH)
	var past := maxi(_seg - 1, 0)   # (the curve still looks one point back)
	_pts = _pts.slice(past)
	_grips = _grips.slice(past)
	_seg -= past
	_lay(left.back() if not left.is_empty() else cell)
	left.append_array(path)
	path = left

func path_end() -> Vector2i:
	return _later.back() if not _later.is_empty() else super.path_end()

## Advance simulation + animation. t = shared clock (seconds).
func tick(dt: float, t: float) -> void:
	_time = t
	if caste != _caste_cache:
		_apply_caste()
	greet_cd -= dt
	rush_t -= dt
	if moving and _pts.is_empty():
		_build_pts()   # someone filled `path` directly through the base API
	var want := 0.0
	if moving:
		if pause_t > 0.0:
			pause_t -= dt
		elif greet_t <= 0.0:
			# stop-go: run in short bursts with split-second halts in between (real ant rhythm)
			_burst -= dt
			if climb_t > 0.0 or crowded or rush_t > 0.0:
				_halt = 0.0   # never dawdle on top of another ant or in a crowd others queue behind
			if _halt > 0.0:
				_halt -= dt
			elif _burst <= 0.0:
				_halt = randf_range(0.06, 0.17)
				_burst = randf_range(0.4, 1.25)
			if _halt <= 0.0:
				var j := 1.0 + 0.1 * sin(t * _jf + _seed)
				want = speed * stats.speed * pace * slow_speed * _speed_mul * j * block * 1.12
				if carrying != "":
					want *= 0.85   # laden ants are a little slower
				if rush_t > 0.0:
					want *= 1.6    # recruited: a dash, antennae forward
			_next_sniff -= dt
			if _next_sniff <= 0.0 and climb_t <= 0.0 and not crowded and rush_t <= 0.0:
				# stop-and-sniff: brief halt, antennae flick, head swings to test the air
				pause_t = randf_range(0.18, 0.5)
				_next_sniff = randf_range(1.6, 4.5)
		# quick but finite acceleration: starts and stops read as deliberate, never as teleports
		_vel = move_toward(_vel, want, dt * (900.0 if want > _vel else 1400.0))
		if _vel > 0.0:
			_advance(_vel * dt)
	else:
		_vel = 0.0
	var spd := _vel if moving else 0.0
	if greet_t > 0.0:
		greet_t -= dt
	dodge_t -= dt
	climb_t = 0.0
	height = 0.0
	# sidestep into depth only once the antenna greeting is over (stop, touch, THEN pass)
	far_t -= dt
	var back := background or zone_back or (far_t > 0.0 and greet_t <= 0.0)
	far = move_toward(far, 1.0 if back else 0.0, dt * 5.0)
	dodge = Vector2.ZERO
	if far_t <= 0.0 and greet_t <= 0.0:
		meet_with = null
	cur_speed = spd
	if moving:
		idle_t = 0.0
	else:
		idle_t += dt
	var gtarget := 0.0
	if not moving and idle_t > 1.2 and work_t <= 0.0 and fmod(idle_t + _seed, 6.0) < 2.6:
		gtarget = 1.0
	groom = move_toward(groom, gtarget, dt * 3.0)
	# gait locked to ground speed
	if work_t > 0.0:
		work_t -= dt
		gait += dt * 10.0   # shuffle in place while working
		stride_amt = move_toward(stride_amt, 0.4, dt * 6.0)
	elif pause_t > 0.0 and moving:
		stride_amt = move_toward(stride_amt, 0.15, dt * 10.0)
	else:
		gait += spd * dt / (STRIDE_PX * _leg_len * size) * TAU
		# a split-second halt keeps the feet planted mid-stride (no sliding back to rest)
		var striding := spd > 0.0 or (moving and _halt > 0.0)
		stride_amt = move_toward(stride_amt, 1.0 if striding else 0.0, dt * 8.0)
	gait = fmod(gait, TAU * 64.0)
	_animate_antennae(t, spd > 0.0)
	_sync_visual(dt)
	if not managed:
		queue_redraw()

func _animate_antennae(t: float, walking: bool) -> void:
	var f := 2.6
	var amp := 0.4
	var bias := 0.2
	var sniffing := pause_t > 0.0 and moving
	if walking:
		f = 6.5
		amp = 0.35
		bias = 0.35      # tapping the ground ahead, left and right alternating
	if greet_t > 0.0:
		f = 22.0
		amp = 0.45
		bias = 0.75      # rapid drumming forward on the other ant
	elif sniffing:
		f = 13.0
		amp = 0.6
		bias = 0.1
	elif work_t > 0.0:
		f = 11.0
		amp = 0.3
		bias = 0.7
	antenna_l = bias + amp * sin(t * f + _seed) + 0.12 * sin(t * f * 0.37 + _seed * 2.0)
	antenna_r = bias + amp * sin(t * f + _seed + PI * 0.9) + 0.12 * sin(t * f * 0.41 + _seed)
	_yaw = 0.0
	if sniffing:
		_yaw = 0.22 * sin(t * 9.0 + _seed)

func _advance(d: float) -> void:
	var n := _pts.size()
	while d > 0.0 and _seg < n - 1:
		if _seg >= n - 5 and not _later.is_empty():
			_extend()
			n = _pts.size()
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
	if mv.length_squared() > 0.0004:
		heading = mv.normalized()
	line_pos = np
	if _seg < n - 1:
		_grip = _grips[_seg].slerp(_grips[_seg + 1], _seg_t) if _grips[_seg].dot(_grips[_seg + 1]) > -0.9 else (_grips[_seg] if _seg_t < 0.5 else _grips[_seg + 1])
	else:
		_grip = _grips[n - 1]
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

func _sync_visual(dt: float) -> void:
	var g := _grip if _grip != Vector2.ZERO else -up
	if dt <= 0.0:
		up = -g
	else:
		up = up.slerp(-g, 1.0 - exp(-dt * 10.0)).normalized()
	# body yaw: along the direction of travel; at rest, toward what it works on, else along the surface
	var target := body_rot
	if moving and cur_speed > 0.0:
		target = heading.angle()
	elif look != Vector2.ZERO:
		target = look.angle()
	elif not moving:
		# at rest the body lies along its surface (whichever way along it is closer), never askew
		var tg := up.orthogonal()
		target = tg.angle() if Vector2.from_angle(body_rot).dot(tg) >= 0.0 else (-tg).angle()
	if not moving or cur_speed <= 0.0:
		target = _clamp_pitch(target)
	if dt <= 0.0:
		body_rot = target
		turn_t = 0.0
	elif turn_t > 0.0:
		# turning round seen side-on: the body foreshortens to a head-on view, then opens out again
		turn_t -= dt
		if turn_t <= TURN_DUR * 0.5 and _turn_to != INF:
			body_rot = _turn_to
			_turn_to = INF
	else:
		var diff := wrapf(target - body_rot, -PI, PI)
		if absf(diff) > 1.9:
			# a reversal along the surface: mirror the heading across the surface normal (keeps the
			# pitch, reverses the direction) at the middle of a quick flip
			var f := Vector2.from_angle(body_rot)
			var tg := up.orthogonal()
			_turn_to = (f - 2.0 * f.dot(tg) * tg).angle()
			turn_t = TURN_DUR
		else:
			var k := diff * (1.0 - exp(-dt * 16.0))
			var lim := TURN_RATE * dt
			body_rot = wrapf(body_rot + clampf(k, -lim, lim), -PI, PI)
	flip_scale = 1.0
	if turn_t > 0.0:
		flip_scale = maxf(absf(cos((1.0 - turn_t / TURN_DUR) * PI)), 0.2)
	# crowding spreads ants ALONG the surface; they may only lift ~2 px off it (never sink), except
	# while sidestepping an oncoming ant: then they step out across the tunnel floor/glass
	var st := sep_target
	var off := st.dot(up)
	var cap := 0.6   # feet stay on the ground
	st += up * (clampf(off, 0.0, cap) - off)
	sep = sep.move_toward(st, dt * 30.0)
	push = push.move_toward(Vector2.ZERO, dt * (6.0 + push.length() * 2.5))
	var sn := _surface_pull(line_pos)
	_snap = sn if dt <= 0.0 else _snap.move_toward(sn, dt * 220.0)
	var lunge := 0.0
	if work_t > 0.0:
		lunge = maxf(sin(_time * 13.0 + _seed), 0.0) * 1.3
	position = line_pos + _snap + sep + push + Vector2.from_angle(body_rot) * lunge

## Guarantee feet on the ground: wherever the smoothed path line drifts off a surface (stair-stepped
## diagonal tunnels, corner cuts), pull the body back so its centre sits ~3 px from the nearest solid.
func _surface_pull(p: Vector2) -> Vector2:
	var w := Game.world
	if w == null:
		return Vector2.ZERO
	var c := WorldData.pos_to_cell(p)
	var best := INF
	var bq := p
	var ts := float(Tiles.TILE_SIZE)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var n := c + Vector2i(dx, dy)
			if w.is_solid(n):
				var r0 := Vector2(n) * ts
				var q := p.clamp(r0, r0 + Vector2(ts, ts))
				var d := q.distance_squared_to(p)
				if d < best:
					best = d
					bq = q
	if best == INF:
		return Vector2.ZERO
	var gap := sqrt(best)
	var want := FOOT_DEPTH * size
	if gap <= want + 0.5 or gap < 0.01:
		return Vector2.ZERO
	return (bq - p) / gap * (gap - want)

## A resting body lies along its surface: tilt toward `look` (e.g. into a wall it bites) by at most
## MAX_PITCH, never nose-first into the floor (side-on that would be an ant standing on its head).
func _clamp_pitch(ang: float) -> float:
	var d := Vector2.from_angle(ang)
	var tg := up.orthogonal()
	var a := d.dot(tg)
	var b := d.dot(up)
	var sgn := signf(a)
	if absf(a) < 0.05:
		sgn = signf(Vector2.from_angle(body_rot).dot(tg))
		if sgn == 0.0:
			sgn = 1.0
	var phi := clampf(atan2(b, absf(a)), -MAX_PITCH, MAX_PITCH)
	return (tg * sgn * cos(phi) + up * sin(phi)).angle()

## Rotation actually drawn: body pitch/heading plus the sniffing head bob and a faint gait rock.
func draw_rot() -> float:
	return body_rot + _yaw * 0.5 + sin(gait * 2.0) * 0.02 * stride_amt

## Unit vector from the body toward the surface it stands on, perpendicular to the drawn heading
## (the local +y of the side-view drawing). Hysteresis keeps it from flickering at corners.
func down_axis(rot: float) -> Vector2:
	var f := Vector2.from_angle(rot)
	var s := Vector2(-f.y, f.x)
	var d := s.dot(-up)
	if absf(d) > 0.25:
		side_sign = signf(d)
	return s * side_sign

## Encoded per-instance shader data (see ant_body.gdshader header).
func shader_custom() -> Color:
	var al := clampf((antenna_l - ANT_MIN) / ANT_RANGE, 0.0, 0.999)
	var ar := clampf((antenna_r - ANT_MIN) / ANT_RANGE, 0.0, 0.999)
	if carrying != _carry_cache:
		_carry_cache = carrying
		_carry_slot = AntCastes.carry_slot(carrying)
	return Color(gait, caste_index + stride_amt * 0.98, _carry_slot + al, floorf(groom * 15.0) + ar)

## Kept for API compatibility: uniform scale (top-down ants never mirror).
func x_scale() -> float:
	return size

func _process(delta: float) -> void:
	if managed:
		return
	tick(delta, Time.get_ticks_msec() / 1000.0)

func _draw() -> void:
	if managed:
		return
	# standalone fallback silhouette (the colony renderer is the real look)
	draw_set_transform(Vector2.ZERO, draw_rot(), Vector2(size, size))
	var col := Color(AntCastes.COLOR[caste_index]) * tint
	col.a = 1.0
	for i in 3:
		var hx := 1.0 - i * 0.8
		var sw := sin(gait + i * PI) * 2.0 * stride_amt
		draw_line(Vector2(hx, 0), Vector2(hx * 2.4 + sw, -4.0), col.darkened(0.4), 0.7)
		draw_line(Vector2(hx, 0), Vector2(hx * 2.4 - sw, 4.0), col.darkened(0.4), 0.7)
	draw_circle(Vector2(-4.0, 0.0), 2.4, col)
	draw_circle(Vector2(0.3, 0.0), 1.3, col)
	draw_circle(Vector2(3.4, 0.0), 1.4, col)
	if carrying != "":
		draw_circle(Vector2(6.0, 0.0), 1.4, AntCastes.carry_color(carrying))

## Personal resting offset along the surface, so ants parked at one spot spread out.
func home_slide() -> float:
	return (fmod(_seed * 7.31, 1.0) - 0.5) * 6.0
