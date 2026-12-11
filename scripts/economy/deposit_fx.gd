class_name EconDepositFx
extends Control
## Deposit juice, drawn in screen space over the world:
##   1. the load hops from the hauler onto its heap (world-anchored arc),
##   2. on touchdown the resource is credited (Economy.deposit loads) - so the heap, the top bar, the goal
##      chips and the shop all change in the same frame and never disagree,
##   3. the heap bumps, sparks fly, and ONE merged popup per resource rises over the heap: "+3 Dirt"
##      with the progress toward the current goal under it ("18 / 20 for Mandibles I").
## Deposits of the same resource landing close together merge into the same growing popup.

const HOP_T := 0.32
const POP_LIFE := 1.5
const MERGE_T := 1.1

var storage: EconStorage
var hud: EconHud
var goal: EconGoal
var _flights: Array[Dictionary] = []
var _pops := {}     ## res -> {amt, t0, last, punch}
var _sparks: Array[Dictionary] = []
var _time := 0.0
var _rng := RandomNumberGenerator.new()

func setup(st: EconStorage, h: EconHud, g: EconGoal) -> void:
	storage = st
	hud = h
	goal = g
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.seed = 4242

func _w2s(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p

func _zoom() -> float:
	return get_viewport().get_canvas_transform().get_scale().x

## credit = true: the amount is added to Game.resources when the load lands on its heap.
## credit = false: someone already added it (e.g. the jobs piece); the heap just waits for the chunk.
func on_deposit(ant: Variant, res: String, amount: int, credit: bool) -> void:
	if amount <= 0:
		return
	var from := Vector2.ZERO
	if ant is Node2D and is_instance_valid(ant):
		from = (ant as Node2D).global_position + Vector2(0, -4)
	else:
		from = storage.pile_top(res) + Vector2(0, -14)
	if not credit:
		storage.add_pending(res, amount)
	var n := clampi(amount, 1, 3)
	for k in n:
		var share := amount / n + (1 if k < amount % n else 0)
		_flights.append({"res": res, "amt": share, "t0": _time + k * 0.07, "from": from,
			"credit": credit, "spin": _rng.randf_range(-1.0, 1.0)})

func _process(delta: float) -> void:
	_time += delta
	var keep: Array[Dictionary] = []
	for f in _flights:
		if _time - f.t0 >= HOP_T:
			_land(f)
			continue
		keep.append(f)
	_flights = keep
	for res: String in _pops.keys():
		if _time - _pops[res].last > POP_LIFE:
			_pops.erase(res)
	for s in _sparks:
		s.v += Vector2(0, 700) * delta
		s.p += s.v * delta
	_sparks = _sparks.filter(func(s: Dictionary) -> bool: return _time - s.t0 < s.life)
	queue_redraw()

func _land(f: Dictionary) -> void:
	var res: String = f.res
	var amt: int = f.amt
	if f.credit:
		Game.add_res(res, amt)
	storage.land(res, amt, not f.credit)
	hud.land(res)
	if goal != null:
		goal.pulse(res)
	var p := storage.pile_top(res)
	_burst(p, EconIcons.color(res), 7)
	if _pops.has(res) and _time - _pops[res].last < MERGE_T:
		_pops[res].amt += amt
		_pops[res].last = _time
		_pops[res].punch = _time
	else:
		_pops[res] = {"amt": amt, "t0": _time, "last": _time, "punch": _time}

func _burst(at_world: Vector2, col: Color, n: int) -> void:
	for i in n:
		var ang := _rng.randf_range(-PI * 0.95, -PI * 0.05)
		_sparks.append({"w": at_world, "p": Vector2.ZERO, "v": Vector2(cos(ang), sin(ang)) * _rng.randf_range(120, 300),
			"t0": _time, "life": _rng.randf_range(0.3, 0.5), "col": col.lightened(0.35)})

func _draw() -> void:
	var z := _zoom()
	for f in _flights:
		var t: float = _time - f.t0
		if t < 0.0:
			continue
		var k := clampf(t / HOP_T, 0.0, 1.0)
		var a: Vector2 = f.from
		var b := storage.pile_top(f.res)
		var p := a.lerp(b, k) + Vector2(0, -22.0 * 4.0 * k * (1.0 - k))
		var s := 9.0 * z * (1.0 + 0.3 * sin(k * PI))
		EconIcons.draw(self, f.res, _w2s(p), s, t * 9.0 * f.spin)
	for s in _sparks:
		var k: float = 1.0 - (_time - s.t0) / s.life
		var col: Color = s.col
		col.a = k
		draw_circle(_w2s(s.w) + s.p, 2.0 + 3.5 * k, col)
	var placed: Array[Rect2] = []
	for res: String in _pops:
		placed.append(_draw_pop(res, _pops[res], placed))

## "+N Dirt" over the heap, with the goal progress for that resource under it.
func _draw_pop(res: String, pop: Dictionary, placed: Array[Rect2]) -> Rect2:
	var age: float = _time - pop.t0
	var since: float = _time - pop.last
	var a := clampf((POP_LIFE - since) / 0.35, 0.0, 1.0) * clampf(age / 0.08, 0.0, 1.0)
	var punch := exp(-(_time - pop.punch) * 10.0)
	var rise := minf(age, 0.5) * 30.0
	# float above the gallery ceiling so the heap itself stays visible
	var at := _w2s(Vector2(storage.pile_top(res).x, storage.gallery_top(res))) + Vector2(0, -40.0 - rise)
	var amt: int = pop.amt
	var col := EconIcons.color(res).lightened(0.55)
	col.a = a
	var txt := "+%d %s" % [amt, EconIcons.LABEL.get(res, res)]
	var fs := int(30 + mini(amt, 10) * 1.2 + 12.0 * punch)
	var sub := goal.progress_line(res) if goal != null else ""
	var tw := EconDraw.text_width(txt, fs)
	var sw := EconDraw.text_width(sub, 22) if sub != "" else 0.0
	var w := maxf(tw + 56.0, sw + 30.0)
	var h := 50.0 + (30.0 if sub != "" else 0.0)
	at.x = clampf(at.x, w * 0.5 + 8.0, size.x - w * 0.5 - 8.0)
	at.y = maxf(at.y, 300.0)
	var r := Rect2(at.x - w * 0.5, at.y - 25.0, w, h)
	# stack above earlier popups instead of overlapping them; if that would run into the HUD, sit
	# beside them instead
	var r0 := r
	var moved := true
	while moved:
		moved = false
		for q in placed:
			if q.grow(4.0).intersects(r):
				r.position.y -= r.end.y - q.position.y + 8.0
				moved = true
	if r.position.y < 250.0:
		r = r0
		for q in placed:
			if q.grow(4.0).intersects(r):
				var left := q.position.x - 8.0 - r.size.x
				r.position.x = left if left >= 8.0 else q.end.x + 8.0
	at += r.position - r0.position
	EconDraw.panel(self, r, Color(0.08, 0.05, 0.03, 0.78 * a), 16, Color(col.r, col.g, col.b, 0.55 * a), 2, 6)
	EconIcons.draw(self, res, Vector2(r.position.x + 26, at.y), 30.0 * (1.0 + 0.3 * punch), 0.0, a)
	EconDraw.text(self, Vector2(r.position.x + 46, at.y), txt, fs, col, 5, Color(0.08, 0.04, 0.02, 0.9 * a))
	if sub != "":
		var done := goal.res_done(res)
		var sc := Color("9be07a") if done else Color(1, 0.88, 0.7)
		sc.a = a
		EconDraw.text_c(self, Vector2(at.x, at.y + 31), sub, 22, sc, 4, Color(0.08, 0.04, 0.02, 0.9 * a))
	return r
