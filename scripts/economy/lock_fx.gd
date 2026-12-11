class_name EconLockFx
extends Node2D
## Animated lock feedback in world space:
##  - hit(cell): the locked tile an ant just failed to bite flashes and its rim pulses.
##  - reveal(): after a Mandibles upgrade, the tiles that just opened keep their old locked marks
##    (hatch, rim, padlock badges) until start() fires the breakthrough: a shock ring races out from
##    where the colony was blocked; as it passes, every opened tile flashes, cracks, sheds rubble and its
##    hatch burns away, and the padlock badges spring open and fly off.

const WAVE_SPEED := 420.0 ## world px / s
const FLASH_T := 0.8

var world: WorldData
var overlay: EconLockOverlay
var _hits := {}  ## Vector2i -> start time
var _time := 0.0
var _cells: Array[Vector2i] = []
var _delay := PackedFloat32Array()
var _badges: Array[Vector2i] = []
var _old_tier := 0
var _t0 := INF
var _len := 0.0
var _origin := Vector2.ZERO
var _col := Color.WHITE
var _bits: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

func setup(wd: WorldData, ov: EconLockOverlay) -> void:
	world = wd
	overlay = ov
	z_index = 3
	_rng.seed = 77

func hit(cell: Vector2i) -> void:
	_hits[cell] = _time

## A bite that skids off a locked tile: a couple of bright chips fly back toward the ant.
func scrape(cell: Vector2i, from: Vector2) -> void:
	var p := WorldData.cell_to_pos(cell)
	var contact := p + (from - p).limit_length(Tiles.TILE_SIZE * 0.5)
	var base := Tiles.BASE_COLOR.get(world.get_tile(cell), Color("5d5a57")) as Color
	var away := (from - p).normalized()
	for i in 2:
		var v := (away * _rng.randf_range(40, 90)).rotated(_rng.randf_range(-1.0, 1.0)) + Vector2(0, -50)
		_bits.append({"p": contact, "v": v, "t0": _time, "life": _rng.randf_range(0.25, 0.4), "r": 0.0,
			"w": _rng.randf_range(-15, 15), "col": base.lightened(0.45) if i == 0 else Color(1, 0.85, 0.5), "s": _rng.randf_range(1.0, 1.8)})
	queue_redraw()

## Collect the tiles around the view that `new_tier` opened. They stay drawn as locked until start().
## Returns how many tiles opened.
## `skip(cell) -> bool` leaves out cells (e.g. ones still hidden under the frontier veil).
func reveal(old_tier: int, new_tier: int, origin: Vector2, skip := Callable()) -> int:
	var r := EconLockOverlay.visible_cells(self, world, 12)
	_cells.clear()
	_badges.clear()
	_delay = PackedFloat32Array()
	_old_tier = old_tier
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			var t := world.get_tile(c)
			var tt := Tiles.tier(t)
			if t == Tiles.AIR or tt <= old_tier or tt > new_tier or Tiles.hp(t) == INF:
				continue
			if skip.is_valid() and skip.call(c):
				continue
			_cells.append(c)
			if EconLockOverlay.is_badge(world, c, old_tier):
				_badges.append(c)
	_badges = EconLockOverlay.thin_badges(self, world, _badges)
	_origin = origin
	_col = EconLockOverlay.tier_color(new_tier)
	_t0 = INF
	queue_redraw()
	return _cells.size()

## Fire the breakthrough wave now.
func start(origin := Vector2.INF) -> void:
	if origin != Vector2.INF:
		_origin = origin
	var far := 0.0
	_delay.resize(_cells.size())
	for i in _cells.size():
		var d := WorldData.cell_to_pos(_cells[i]).distance_to(_origin)
		_delay[i] = d / WAVE_SPEED
		far = maxf(far, d)
	_t0 = _time
	_len = far / WAVE_SPEED + FLASH_T
	if DigFx.instance != null and "_trauma" in DigFx.instance:
		DigFx.instance.set("_trauma", 0.55)

func pending() -> bool:
	return _t0 == INF and not _cells.is_empty()

func revealing() -> bool:
	return pending() or _time < _t0 + _len

func _process(delta: float) -> void:
	_time += delta
	for k in _hits.keys():
		if _time - _hits[k] > 0.8:
			_hits.erase(k)
	var el := _time - _t0
	if _t0 != INF and el <= _len:
		for i in _cells.size():
			if _delay[i] <= el and _delay[i] > el - delta:
				_crumble(_cells[i])
	for b in _bits:
		b.v.y += 380.0 * delta
		b.p += b.v * delta
		b.r += b.w * delta
	_bits = _bits.filter(func(b: Dictionary) -> bool: return _time - b.t0 < b.life)
	if not _hits.is_empty() or revealing() or not _bits.is_empty() or el < _len + 0.2:
		queue_redraw()
	if _t0 != INF and el > _len + 0.2 and _bits.is_empty() and not _cells.is_empty():
		_cells.clear()
		_badges.clear()

## Rubble chips burst off a tile as the wave cracks it open.
func _crumble(c: Vector2i) -> void:
	var p := WorldData.cell_to_pos(c)
	var base := Tiles.BASE_COLOR.get(world.get_tile(c), Color("5d5a57")) as Color
	var n := 2 if world.is_open(c + Vector2i.UP) else 1
	for i in n:
		_bits.append({"p": p + Vector2(_rng.randf_range(-4, 4), -3), "v": Vector2(_rng.randf_range(-50, 50), _rng.randf_range(-130, -60)),
			"t0": _time, "life": _rng.randf_range(0.45, 0.8), "r": 0.0, "w": _rng.randf_range(-12, 12),
			"col": base.lightened(_rng.randf_range(0.0, 0.35)), "s": _rng.randf_range(1.5, 2.8)})

func _draw() -> void:
	if world == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in _hits:
		var age: float = _hits[c] - _time
		age = -age
		var col := EconLockOverlay.tier_color(Tiles.tier(world.get_tile(c)))
		var p := Vector2(c) * ts
		var k := exp(-age * 5.0)
		draw_rect(Rect2(p, Vector2(ts, ts)), Color(col, 0.5 * k))
		draw_rect(Rect2(p - Vector2.ONE * 2.0 * k, Vector2(ts, ts) + Vector2.ONE * 4.0 * k), Color(col.lightened(0.3), k), false, 1.5)
	if not _cells.is_empty():
		_draw_reveal()
	for b in _bits:
		var k: float = 1.0 - (_time - b.t0) / b.life
		var s: float = b.s
		draw_set_transform(b.p, b.r)
		draw_rect(Rect2(-s * 0.5, -s * 0.5, s, s), Color(b.col, minf(k * 2.0, 1.0)))
		draw_set_transform(Vector2.ZERO)

func _draw_reveal() -> void:
	var el := _time - _t0
	var ts := float(Tiles.TILE_SIZE)
	if _t0 != INF and el >= 0.0:
		var ring_r := el * WAVE_SPEED
		var ra := clampf(1.0 - el / _len, 0.0, 1.0)
		draw_arc(_origin, maxf(ring_r - 12.0, 1.0), 0, TAU, 96, Color(_col.lightened(0.3), 0.2 * ra), 20.0)
		draw_arc(_origin, ring_r, 0, TAU, 96, Color(_col.lightened(0.4), 0.9 * ra), 4.0)
		draw_arc(_origin, ring_r + 3.0, 0, TAU, 96, Color(1, 1, 1, 0.7 * ra), 1.5)
		if el < 0.18:
			draw_circle(_origin, 10.0 + el * 60.0, Color(1, 0.97, 0.85, 0.7 * (1.0 - el / 0.18)))
	for i in _cells.size():
		var c := _cells[i]
		if world.is_open(c):
			continue
		var local := el - (_delay[i] if _t0 != INF else 0.0)
		if _t0 == INF or local < 0.0:
			EconLockOverlay.draw_cell(self, world, c, _old_tier, 1.0)
			continue
		if local > FLASH_T:
			continue
		var k := 1.0 - local / FLASH_T
		var p := Vector2(c) * ts
		# old marks burn off
		EconLockOverlay.draw_cell(self, world, c, _old_tier, k * k * 0.8)
		var hot := clampf(local / 0.06, 0.0, 1.0)
		draw_rect(Rect2(p, Vector2(ts, ts)), Color(1.0, 0.95, 0.75, 0.8 * k * k * hot))
		# jagged crack from the tile centre (stable per cell)
		var h := TerrainTex._hash(c)
		var cp := p + Vector2(ts * 0.5, ts * 0.5)
		var cc := Color(0.08, 0.05, 0.04, 0.8 * k)
		for j in 2:
			var ang := float((h >> (j * 5)) & 31) / 31.0 * TAU
			var q := cp + Vector2(cos(ang), sin(ang)) * 3.5
			draw_line(cp, q, cc, 1.1)
			draw_line(q, q + Vector2(cos(ang + 0.7), sin(ang + 0.7)) * 3.0, cc, 0.9)
		draw_rect(Rect2(p + Vector2(0.75, 0.75), Vector2(ts - 1.5, ts - 1.5)), Color(_col.lightened(0.3), k), false, 1.2)
	for c in _badges:
		var i := _cells.find(c)
		var local := el - (_delay[i] if _t0 != INF and i >= 0 else 0.0)
		var tier := Tiles.tier(world.get_tile(c))
		if _t0 == INF or local < 0.0:
			EconLockOverlay.draw_badge(self, c, tier if tier > 0 else _old_tier + 1, 1.0)
		elif local < 1.0:
			var o := minf(local / 0.15, 1.0)
			EconLockOverlay.draw_badge(self, c, _old_tier + 1, 1.0 - local, o, local * 40.0)
