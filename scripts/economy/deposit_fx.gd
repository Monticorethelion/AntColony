class_name EconDepositFx
extends Control
## Deposit juice, drawn in screen space over the world:
##   1. the load hops from the hauler onto its heap (world-anchored arc),
##   2. on touchdown the resource is credited (Economy.deposit loads) - so the heap, the top bar, the goal
##      chips and the shop all change in the same frame and never disagree,
##   3. the heap bumps and sparks fly, a small "+3" pops just above the heap (merged per resource while
##      loads keep landing), and a copy of the icon flies up to the resource's counter in the top bar;
##      the counter (already showing the new bank, like the goal chips and shop) bounces when it arrives.
## Goal progress lives in the goal banner chips, so nothing big is drawn over the nest.

const HOP_T := 0.32
const POP_LIFE := 1.0
const UP_T := 0.55 ## heap -> top bar flight
const MERGE_T := 1.1

var storage: EconStorage
var hud: EconHud
var goal: EconGoal
var _flights: Array[Dictionary] = []
var _pops := {}     ## res -> {amt, t0, last, punch}
var _sparks: Array[Dictionary] = []
var _ups: Array[Dictionary] = []   ## icons flying to the top bar
var _inflight := {}                ## res -> amount credited but not yet shown in the bar
var _time := 0.0
var _pace := RedrawPace.new()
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

## A load dropped on the dig-front stash: it hops onto the stash heap and is credited when it lands
## (then rides the stash's lift line up while its icon flies to the top bar, as a nest deposit does).
func on_stash(ant: Variant, res: String, amount: int, stash: EconStash) -> void:
	if amount <= 0:
		return
	var from := stash.top() + Vector2(0, -14)
	if ant is Node2D and is_instance_valid(ant):
		from = (ant as Node2D).global_position + Vector2(0, -4)
	_flights.append({"res": res, "amt": amount, "t0": _time, "from": from, "credit": true,
		"spin": _rng.randf_range(-1.0, 1.0), "stash": stash})

func inflight(res: String) -> int:
	return int(_inflight.get(res, 0))

## True while a load of `res` is hopping to its heap or its icon is flying up to the bar.
func flying(res: String) -> bool:
	if inflight(res) > 0:
		return true
	for f in _flights:
		if f.res == res:
			return true
	return false

func _process(delta: float) -> void:
	_time += delta
	var arrived: Array[Dictionary] = []
	for u in _ups:
		if _time - u.t0 >= UP_T:
			arrived.append(u)
	for u in arrived:
		_ups.erase(u)
		_inflight[u.res] = maxi(int(_inflight.get(u.res, 0)) - int(u.amt), 0)
		hud.land(u.res)
		if goal != null:
			goal.pulse(u.res)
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
	if _pace.live(not (_flights.is_empty() and _sparks.is_empty() and _pops.is_empty())):
		queue_redraw()

func _land(f: Dictionary) -> void:
	var res: String = f.res
	var amt: int = f.amt
	if f.credit:
		Game.add_res(res, amt)
	var p := Vector2.ZERO
	var st: EconStash = f.get("stash")
	if st != null and is_instance_valid(st):
		st.landed(res, amt)
		p = st.top()
	else:
		storage.land(res, amt, not f.credit)
		p = storage.pile_top(res)
	_burst(p, EconIcons.color(res), 7)
	_inflight[res] = int(_inflight.get(res, 0)) + amt
	_ups.append({"res": res, "amt": amt, "t0": _time, "from": p})
	if _pops.has(res) and _time - _pops[res].last < MERGE_T:
		_pops[res].amt += amt
		_pops[res].last = _time
		_pops[res].punch = _time
		_pops[res].at = p
	else:
		_pops[res] = {"amt": amt, "t0": _time, "last": _time, "punch": _time, "at": p}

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
		var fst: EconStash = f.get("stash")
		var b := fst.top() if fst != null and is_instance_valid(fst) else storage.pile_top(f.res)
		var p := a.lerp(b, k) + Vector2(0, -22.0 * 4.0 * k * (1.0 - k))
		var s := 9.0 * z * (1.0 + 0.3 * sin(k * PI))
		EconIcons.draw(self, f.res, _w2s(p), s, t * 9.0 * f.spin)
	for s in _sparks:
		var k: float = 1.0 - (_time - s.t0) / s.life
		var col: Color = s.col
		col.a = k
		draw_circle(_w2s(s.w) + s.p, 2.0 + 3.5 * k, col)
	for u in _ups:
		var k := clampf((_time - u.t0) / UP_T, 0.0, 1.0)
		var e := k * k * (3.0 - 2.0 * k)
		var a := _w2s(u.from)
		var b := hud.slot_center(u.res)
		# arc out sideways a little, then accelerate into the counter
		var mid := a.lerp(b, 0.5) + Vector2((b.x - a.x) * -0.25, -60.0)
		var q := a.lerp(mid, e).lerp(mid.lerp(b, e), e)
		var sz := lerpf(9.0 * z, 30.0, e)
		draw_circle(q, sz * 0.55, Color(EconIcons.color(u.res).darkened(0.5), 0.5 * e))
		EconIcons.draw(self, u.res, q, sz, 0.0, 1.0)
	var i := 0
	for res: String in _pops:
		_draw_pop(res, _pops[res], i)
		i += 1

## Small "+N" just above the heap.
func _draw_pop(res: String, pop: Dictionary, _i: int) -> void:
	var age: float = _time - pop.t0
	var since: float = _time - pop.last
	var a := clampf((POP_LIFE - since) / 0.3, 0.0, 1.0) * clampf(age / 0.06, 0.0, 1.0)
	var punch := exp(-(_time - pop.punch) * 12.0)
	var rise := minf(age, 0.6) * 24.0
	var at := _w2s(pop.get("at", storage.pile_top(res))) + Vector2(0, -26.0 - rise)
	var col := EconIcons.color(res).lightened(0.6)
	col.a = a
	var fs := int(26 + 8.0 * punch)
	var txt := "+%d" % int(pop.amt)
	# keep the whole number on screen when the heap sits at the screen edge
	var hw := EconDraw.text_width(txt, fs) * 0.5 + 8.0
	at.x = clampf(at.x, hw, size.x - hw) if size.x > hw * 2.0 else at.x
	EconDraw.text_c(self, at, txt, fs, col, 5, Color(0.08, 0.04, 0.02, 0.9 * a))
