class_name EconDepositFx
extends Control
## Deposit juice, drawn in screen space:
##   1. "+N" pops at the hauler, the load hops from the ant onto its heap (world-anchored arc),
##   2. the heap bumps and an icon launches from the heap to the HUD counter along a curve with a trail,
##   3. the counter ticks up and bounces when the icon lands.
## Deposits within CHAIN_WINDOW of each other build a haul chain: bigger pops, brighter trails,
## more sparks, and a "HAUL CHAIN xN" badge that hangs over the nest.

const CHAIN_WINDOW := 1.4
const HOP_T := 0.3
const FLY_T := 0.55

var storage: EconStorage
var hud: EconHud
var _flights: Array[Dictionary] = []
var _pops: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _time := 0.0
var combo := 0
var _last_dep := -100.0
var _combo_bump := -10.0
var _chain_end := {} ## {n, t0} flourish when a chain of 3+ ends
var _rng := RandomNumberGenerator.new()

func setup(st: EconStorage, h: EconHud) -> void:
	storage = st
	hud = h
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.seed = 4242

func _w2s(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p

func _zoom() -> float:
	return get_viewport().get_canvas_transform().get_scale().x

func on_deposit(ant: Variant, res: String, amount: int) -> void:
	if amount <= 0:
		return
	if _time - _last_dep < CHAIN_WINDOW:
		combo += 1
	else:
		combo = 1
	_last_dep = _time
	if combo >= 2:
		_combo_bump = _time
	var from := Vector2.ZERO
	if ant is Node2D and is_instance_valid(ant):
		from = (ant as Node2D).global_position
	elif storage != null:
		from = storage.pile_top(res) + Vector2(0, -10)
	_pops.append({"pos": from, "t0": _time, "text": "+%d" % amount, "res": res, "combo": combo})
	var n := clampi(amount, 1, 4)
	var use_heap := storage != null and storage.has_slot(res)
	for k in n:
		var share := amount / n + (1 if k < amount % n else 0)
		hud.add_pending(res, share)
		if use_heap:
			storage.add_pending(res, share)
		_flights.append({"res": res, "amt": share, "stage": 0 if use_heap else 1, "t0": _time + k * 0.08,
			"from": from, "heap": use_heap, "bend": _rng.randf_range(-1.0, 1.0), "trail": PackedVector2Array(),
			"combo": combo})

func _process(delta: float) -> void:
	_time += delta
	var keep: Array[Dictionary] = []
	for f in _flights:
		var t: float = _time - f.t0
		if f.stage == 0 and t >= HOP_T:
			storage.land(f.res, f.amt)
			f.stage = 1
			f.t0 = _time
			f.from_s = _w2s(storage.pile_top(f.res))
		elif f.stage == 1 and not f.has("from_s"):
			f.from_s = _w2s(f.from)
		if f.stage == 1 and _time - f.t0 >= FLY_T:
			hud.land(f.res, f.amt)
			_burst(hud.slot_center(f.res), EconIcons.color(f.res), 5 + mini(f.combo, 12))
			continue
		keep.append(f)
	_flights = keep
	_pops = _pops.filter(func(p: Dictionary) -> bool: return _time - p.t0 < 0.9)
	for s in _sparks:
		s.v += Vector2(0, 600) * delta
		s.p += s.v * delta
	_sparks = _sparks.filter(func(s: Dictionary) -> bool: return _time - s.t0 < s.life)
	if combo >= 3 and _time - _last_dep >= CHAIN_WINDOW and _chain_end.is_empty():
		_chain_end = {"n": combo, "t0": _time}
	if not _chain_end.is_empty() and _time - _chain_end.t0 > 1.1:
		_chain_end = {}
	queue_redraw()

func _burst(at: Vector2, col: Color, n: int) -> void:
	for i in n:
		var ang := _rng.randf_range(-PI, 0.0)
		_sparks.append({"p": at, "v": Vector2(cos(ang), sin(ang)) * _rng.randf_range(90, 260), "t0": _time,
			"life": _rng.randf_range(0.3, 0.55), "col": col.lightened(0.3)})

func _flight_pos(f: Dictionary, t: float) -> Vector2:
	if f.stage == 0:
		var k := clampf(t / HOP_T, 0.0, 1.0)
		var a: Vector2 = f.from
		var b := storage.pile_top(f.res)
		var p := a.lerp(b, k) + Vector2(0, -18.0 * 4.0 * k * (1.0 - k))
		return _w2s(p)
	var k1 := clampf(t / FLY_T, 0.0, 1.0)
	k1 = k1 * k1 * (3.0 - 2.0 * k1)
	var a1: Vector2 = f.from_s
	var b1 := hud.slot_center(f.res)
	var mid := (a1 + b1) * 0.5 + Vector2(f.bend * 140.0, -60.0)
	return a1.lerp(mid, k1).lerp(mid.lerp(b1, k1), k1)

func _draw() -> void:
	var z := _zoom()
	for f in _flights:
		var t: float = _time - f.t0
		if t < 0.0:
			continue
		var res: String = f.res
		var p := _flight_pos(f, t)
		var tr: PackedVector2Array = f.trail
		tr.append(p)
		if tr.size() > 7:
			tr.remove_at(0)
		f.trail = tr
		if f.stage == 0:
			EconIcons.draw(self, res, p, 7.0 * z, t * 9.0, 1.0, false)
			continue
		var k := clampf(t / FLY_T, 0.0, 1.0)
		var glow := EconIcons.color(res)
		var heat := minf(f.combo / 8.0, 1.0)
		for i in tr.size() - 1:
			var ta := float(i) / tr.size()
			glow.a = ta * (0.25 + 0.4 * heat)
			draw_line(tr[i], tr[i + 1], glow, (6.0 + 8.0 * heat) * ta + 1.0)
		var s := lerpf(7.0 * z, 30.0, minf(k * 2.2, 1.0)) * (1.0 + 0.25 * sin(k * PI))
		EconIcons.draw(self, res, p, s, (1.0 - k) * 2.5 * f.bend)
	for pop in _pops:
		var t: float = _time - pop.t0
		var a := clampf((0.9 - t) / 0.35, 0.0, 1.0)
		var c: int = pop.combo
		var sp := _w2s(pop.pos) + Vector2(0, -22.0 - t * 46.0)
		var sz := int(24 + mini(c, 10) * 1.6 + 10.0 * exp(-t * 12.0))
		var col := EconIcons.color(pop.res).lightened(0.6)
		col.a = a
		EconDraw.text_c(self, sp, pop.text, sz, col, 5, Color(0.08, 0.04, 0.02, 0.9 * a))
	for s in _sparks:
		var k: float = 1.0 - (_time - s.t0) / s.life
		var col: Color = s.col
		col.a = k
		draw_circle(s.p, 2.0 + 3.0 * k, col)
	_draw_chain(z)

## Chain badge floats above the nest hall (clamped below the goal banner when the nest is off-screen).
func _draw_chain(_z: float) -> void:
	# sits just under the stockpile galleries so it never hides the heaps
	var anchor := _w2s(WorldData.cell_to_pos(Game.nest_cell + Vector2i(0, 6)))
	anchor.y = clampf(anchor.y + 40.0, 270.0, size.y - 300.0)
	anchor.x = clampf(anchor.x, 160.0, size.x - 160.0)
	var live := _time - _last_dep < CHAIN_WINDOW and combo >= 3
	if live:
		var bt := _time - _combo_bump
		var punch := 1.0 + 0.35 * exp(-bt * 10.0)
		var heat := minf((combo - 3) / 10.0, 1.0)
		var col := Color(1, 0.95, 0.75).lerp(Color("ff9a2e"), heat)
		var fs := int((24 + mini(combo, 12)) * punch)
		var left := 1.0 - (_time - _last_dep) / CHAIN_WINDOW
		var txt := "HAUL CHAIN x%d" % combo
		var tw := EconDraw.text_width(txt, fs)
		var r := Rect2(anchor.x - tw * 0.5 - 20, anchor.y - 26 * punch, tw + 40, 52 * punch)
		EconDraw.panel(self, r, Color(0.09, 0.05, 0.03, 0.82), 30 * punch, Color(col.r, col.g, col.b, 0.8), 3, 8)
		EconDraw.text_c(self, anchor, txt, fs, col, 5)
		# draining timer strip under the badge: keep hauling to keep the chain alive
		var bw := (tw + 20) * left
		draw_rect(Rect2(anchor.x - bw * 0.5, r.end.y - 9, bw, 4), Color(col.r, col.g, col.b, 0.9))
	elif not _chain_end.is_empty():
		var t: float = _time - _chain_end.t0
		var a := clampf(1.0 - t / 1.1, 0.0, 1.0)
		var col := Color(1, 0.85, 0.4, a)
		EconDraw.text_c(self, anchor + Vector2(0, -t * 40.0), "Chain x%d!" % _chain_end.n, 32, col, 5,
			Color(0.08, 0.04, 0.02, 0.9 * a))
