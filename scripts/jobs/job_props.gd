class_name JobsProps
extends Node2D
## World-space job props drawn ON TOP of the real ants (ColonyAnt is never edited), so every job reads
## at one-screen zoom without tapping anything:
##   digger  - miner's headlamp + light cone; while biting, a spray of spoil flies off behind it
##   hauler  - a big clod (or a brood larva) held up in the jaws
##   builder - a brick in the jaws with a count; while laying, mortar flecks fly onto the wall
##   guard   - raised, open red sickle jaws and splayed fore-legs; sparks where it bites
##   idle    - nothing: a plain ant with a pale rim
## The job-colour rim under each body is drawn by JobsOverlay (below the ants).

var js: JobsSystem
var _t := 0.0
var _b: ShapeBatch   ## while _draw runs
var _chips: Array = []          ## {p, v, t, life, col, r}
var _emit := {}                 ## Ant -> seconds until next chip

const GRAV := 260.0

func setup(sys: JobsSystem) -> void:
	js = sys

static func head_of(a: Ant) -> Vector2:
	var ca := a as ColonyAnt
	if ca == null:
		return a.position + a.heading * 4.0
	return a.position + Vector2.from_angle(ca.draw_rot()) * 5.2 * ca.size

static func up_of(a: Ant) -> Vector2:
	var ca := a as ColonyAnt
	return ca.up if ca != null else Vector2.UP

func _process(dt: float) -> void:
	_t += dt
	for c in _chips:
		c.t += dt
		c.v.y += GRAV * dt
		c.p += c.v * dt
	_chips = _chips.filter(func(c): return c.t < c.life)
	if js != null:
		for a in js.ants:
			var b: JobsBrain = js.brains[a]
			if b.state == JobsBrain.S.DIG or (b.state == JobsBrain.S.BUILD and b.target != JobsSystem.NO_CELL):
				var k: float = _emit.get(a, 0.0) - dt
				if k <= 0.0:
					k = 0.05 if b.state == JobsBrain.S.DIG else 0.16
					_spawn_chip(a, b)
				_emit[a] = k
	queue_redraw()

func _spawn_chip(a: Ant, b: JobsBrain) -> void:
	if _chips.size() > 160:
		return
	var head := head_of(a)
	var up := up_of(a)
	var tp := WorldData.cell_to_pos(b.target)
	if b.state == JobsBrain.S.DIG:
		# spoil flies back over the digger's shoulders, the colour of what it is biting
		var t: int = js.world.get_tile(b.target)
		var col: Color = Tiles.BASE_COLOR.get(t, Color("7a5434"))
		var away := (head - tp).normalized()
		var v := (away * 0.6 + up).normalized().rotated(randf_range(-0.6, 0.6)) * randf_range(45.0, 85.0)
		_chips.append({"p": head + (tp - head) * 0.4, "v": v, "t": 0.0, "life": randf_range(0.35, 0.55),
			"col": col.lightened(randf_range(0.05, 0.3)), "r": randf_range(0.9, 1.6)})
	else:
		# mortar flecks hop from the jaws onto the wall-in-progress
		var v2 := ((tp - head) * 2.2 + up * 40.0).rotated(randf_range(-0.3, 0.3))
		_chips.append({"p": head, "v": v2, "t": 0.0, "life": 0.3, "col": Color("d9b88a"), "r": 1.1})

func _draw() -> void:
	if js == null:
		return
	_b = ShapeBatch.new(self)
	for c in _chips:
		var a := 1.0 - clampf((c.t / c.life - 0.6) / 0.4, 0.0, 1.0)
		_b.draw_circle(c.p, c.r, Color(c.col, a))
	var see := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	see = see.grow(24.0)
	for a in js.ants:
		if see.has_point(a.position):
			_draw_ant(a)
	_b.flush()

func _draw_ant(a: Ant) -> void:
	var b: JobsBrain = js.brains[a]
	var ca := a as ColonyAnt
	var s := ca.size if ca != null else 1.2
	var rot := ca.draw_rot() if ca != null else a.heading.angle()
	var fwd := Vector2.from_angle(rot)
	var side := fwd.orthogonal()
	var up := up_of(a)
	var head := head_of(a)
	# anything held is drawn out in front of the jaws, lifted a little off the surface
	var hold := head + fwd * 2.6 * s + up * 1.4 * s
	if a.job != JobsDef.IDLE:
		_draw_vest(a, fwd, up, rot, s)
	if b.brood_held != null:
		_draw_brood_held(hold, rot)
		return
	match a.job:
		JobsDef.DIG:
			_draw_lamp(a, b, head, fwd, up, s)
		JobsDef.HAUL:
			if a.carrying != "":
				_draw_clod(hold, a.carrying, s, a.carry_amount)
		JobsDef.BUILD:
			if a.carrying != "":
				_draw_brick(hold, rot, s, a.carry_amount, b.state == JobsBrain.S.BUILD)
		JobsDef.GUARD:
			_draw_jaws(a, b, head, fwd, side, s)
		_:
			if a.carrying != "":
				_draw_clod(hold, a.carrying, s, a.carry_amount)
			# idle ants carry no marker at all: a plain, unlit ant IS the idle look (less clutter)

## Lemmings-style job colours ON the ant: its gaster is painted in the job colour (with a dark rim and
## a glint), so a crew reads by body colour at one-screen zoom: orange diggers, cyan haulers, green
## builders, red guards; idle ants stay plain brown.
func _draw_vest(a: Ant, fwd: Vector2, up: Vector2, rot: float, s: float) -> void:
	var col: Color = JobsDef.COLOR[a.job]
	var g := a.position - fwd * GASTER_BACK * s + up * GASTER_UP * s
	_b.draw_set_transform(g, rot, Vector2(1.0, 0.72))
	_b.draw_circle(Vector2.ZERO, 2.9 * s, Color(0.06, 0.04, 0.03, 0.9))
	_b.draw_circle(Vector2.ZERO, 2.35 * s, col)
	_b.draw_circle(Vector2(0.4 * s, -0.9 * s), 0.9 * s, col.lightened(0.45))
	_b.draw_set_transform(Vector2.ZERO)

const GASTER_BACK := 4.3
const GASTER_UP := 2.1

func _draw_lamp(a: Ant, b: JobsBrain, head: Vector2, fwd: Vector2, up: Vector2, s: float) -> void:
	var lamp := head - fwd * 1.2 * s + up * 1.6 * s
	var busy := b.state == JobsBrain.S.DIG
	var flick := 0.85 + 0.15 * sin(_t * 23.0 + js.ant_number(a))
	# a soft cone of light ahead of the digger: the brighter, the harder it is working
	var reach := (16.0 if busy else 11.0) * s * 0.6
	var spread := fwd.orthogonal() * reach * 0.45
	var tip := lamp + fwd * reach
	_b.draw_colored_polygon(PackedVector2Array([lamp, tip + spread, tip - spread]),
		Color(1.0, 0.9, 0.5, (0.22 if busy else 0.12) * flick))
	_b.draw_circle(lamp, 1.9 * s * 0.6 + 0.6, Color(0.1, 0.07, 0.03, 0.9))
	_b.draw_circle(lamp, 1.4 * s * 0.6 + 0.3, Color(1.0, 0.92, 0.55, flick))
	_b.draw_circle(lamp, 3.2 * s * 0.6, Color(1.0, 0.85, 0.4, 0.18 * flick))

func _draw_clod(p: Vector2, res: String, s: float, n: int) -> void:
	var col: Color = JobsDef.res_color(res)
	var r := 2.4 * s * 0.6 + 1.2 + minf(n - 1, 3) * 0.4
	_b.draw_circle(p, r + 0.9, Color(0.06, 0.04, 0.03, 0.95))
	_b.draw_circle(p, r, col)
	_b.draw_circle(p + Vector2(-r * 0.3, -r * 0.35), r * 0.45, col.lightened(0.35))
	# a cyan haul rim so a hauler's load never blends into the soil
	_b.draw_arc(p, r + 1.6, 0, TAU, 16, Color(JobsDef.COLOR[JobsDef.HAUL], 0.95), 0.9)

func _draw_brick(p: Vector2, rot: float, s: float, n: int, laying: bool) -> void:
	var bob := absf(sin(_t * 12.0)) * 1.2 if laying else 0.0
	_b.draw_set_transform(p + Vector2(0, -bob), rot, Vector2.ONE)
	var w := 3.8 * s * 0.6 + 1.6
	var h := 2.4 * s * 0.6 + 1.0
	var r := Rect2(-w * 0.5, -h * 0.5, w, h)
	_b.draw_rect(r.grow(0.8), Color(0.06, 0.04, 0.03, 0.95))
	_b.draw_rect(r, Color("c89462"))
	_b.draw_line(Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), Color("6e4a2c"), 0.6)
	_b.draw_line(Vector2(0, -h * 0.5), Vector2(0, 0), Color("6e4a2c"), 0.6)
	_b.draw_rect(r.grow(1.4), Color(JobsDef.COLOR[JobsDef.BUILD], 0.95), false, 0.8)
	_b.draw_set_transform(Vector2.ZERO)
	# one green pip per extra brick still in the load
	for i in mini(n - 1, 3):
		_b.draw_circle(p + Vector2(-2.4 + i * 2.4, -h - 2.6), 0.9, JobsDef.COLOR[JobsDef.BUILD])

func _draw_jaws(a: Ant, b: JobsBrain, head: Vector2, fwd: Vector2, side: Vector2, s: float) -> void:
	var col: Color = JobsDef.COLOR[JobsDef.GUARD].lightened(0.1)
	var fighting := b.state == JobsBrain.S.FIGHT
	var open := 0.55 + (0.35 * absf(sin(_t * 10.0 + js.ant_number(a))) if fighting else 0.12 * sin(_t * 2.0 + js.ant_number(a)))
	var L := 4.2 * s * 0.6 + 1.6
	var base := head + fwd * 0.8 * s
	for sd in [-1.0, 1.0]:
		# a sickle: out to the side, then curving back in at the tip
		var p0: Vector2 = base + side * sd * 1.0 * s
		var p1: Vector2 = p0 + (fwd * 0.8 + side * sd * open).normalized() * L
		var p2: Vector2 = p1 + (fwd - side * sd * 0.6).normalized() * L * 0.55
		_b.draw_polyline(PackedVector2Array([p0, p1, p2]), Color(0.08, 0.02, 0.02, 0.9), 2.2)
		_b.draw_polyline(PackedVector2Array([p0, p1, p2]), col, 1.2)
		# flared fore-leg: the guard braces wide
		var k0: Vector2 = a.position + fwd * 2.0 * s + side * sd * 1.5 * s
		var k1: Vector2 = k0 + (side * sd * 1.2 - fwd * 0.2).normalized() * 3.2 * s
		_b.draw_line(k0, k1, Color(col, 0.75), 0.9)

func _draw_brood_held(p: Vector2, rot: float) -> void:
	_b.draw_set_transform(p, rot, Vector2(1.6, 1.0))
	_b.draw_circle(Vector2.ZERO, 2.6, Color(0.06, 0.04, 0.03, 0.9))
	_b.draw_circle(Vector2.ZERO, 2.0, UiColors.TEXT)
	_b.draw_circle(Vector2(-0.5, -0.6), 0.8, Color(1, 1, 1))
	_b.draw_set_transform(Vector2.ZERO)
	_b.draw_arc(p, 5.0, 0, TAU, 18, Color(JobsDef.COLOR[JobsDef.HAUL], 0.95), 0.9)
