class_name EconLockFx
extends Node2D
## Animated lock feedback in world space:
##  - hit(cell): a padlock pops out of a tile the colony just failed to dig, wiggles, shows its tier.
##  - reveal(): after a Mandibles upgrade a shock ring spreads from where the colony was blocked;
##    as it passes, every newly diggable tile in view flashes and exposed locks spring open.

const WAVE_SPEED := 300.0 ## world px / s
const FLASH_T := 0.9

var world: WorldData
var overlay: EconLockOverlay
var _hits := {}  ## Vector2i -> start time
var _time := 0.0
var _rv_cells := PackedVector2Array()  ## top-left world pos of revealed tiles
var _rv_delay := PackedFloat32Array()
var _rv_exposed: Array[bool] = []
var _rv_t0 := -100.0
var _rv_len := 0.0
var _rv_origin := Vector2.ZERO
var _rv_col := Color.WHITE

func setup(wd: WorldData, ov: EconLockOverlay) -> void:
	world = wd
	overlay = ov
	z_index = 3

func hit(cell: Vector2i) -> void:
	_hits[cell] = _time

## Collect tiles in view that just became diggable; the wave starts after `delay` s (their locks stay
## drawn until the wave reaches them). Returns how many tiles opened.
func reveal(old_tier: int, new_tier: int, origin: Vector2, delay := 0.0) -> int:
	var r := EconLockOverlay.visible_cells(self, world, 1)
	_rv_cells = PackedVector2Array()
	_rv_delay = PackedFloat32Array()
	_rv_exposed.clear()
	var ts := Tiles.TILE_SIZE
	var far := 0.0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			var t := world.get_tile(c)
			var tt := Tiles.tier(t)
			if t == Tiles.AIR or tt <= old_tier or tt > new_tier or Tiles.hp(t) == INF:
				continue
			var p := Vector2(x * ts, y * ts)
			var d := (p + Vector2.ONE * ts * 0.5).distance_to(origin)
			far = maxf(far, d)
			_rv_cells.append(p)
			_rv_delay.append(d / WAVE_SPEED)
			_rv_exposed.append(EconLockOverlay.is_exposed(world, c))
	_rv_origin = origin
	_rv_t0 = _time + delay
	_rv_len = far / WAVE_SPEED + FLASH_T
	_rv_col = EconLockOverlay.tier_color(new_tier)
	return _rv_cells.size()

func revealing() -> bool:
	return _time < _rv_t0 + _rv_len

func _process(delta: float) -> void:
	_time += delta
	for k in _hits.keys():
		if _time - _hits[k] > 1.4:
			_hits.erase(k)
	if not _hits.is_empty() or _time - _rv_t0 < _rv_len + 0.1:
		queue_redraw()

func _draw() -> void:
	if world == null:
		return
	_draw_reveal()
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in _hits:
		var age: float = _time - _hits[c]
		var tier := Tiles.tier(world.get_tile(c))
		if tier <= Game.dig_tier or tier >= 99:
			continue
		var col := EconLockOverlay.tier_color(tier)
		var a := clampf((1.4 - age) / 0.35, 0.0, 1.0)
		var p := Vector2(c) * ts
		# tile flashes the tier colour
		var fl := col
		fl.a = 0.55 * exp(-age * 5.0) * a
		draw_rect(Rect2(p, Vector2(ts, ts)), fl)
		var oc := col
		oc.a = a
		draw_rect(Rect2(p - Vector2.ONE, Vector2(ts + 2, ts + 2)), oc, false, 1.5)
		# big padlock pops above the tile with an elastic overshoot, then rattles
		var pop := 1.0 - exp(-age * 9.0) * cos(age * 18.0)
		var shake := sin(age * 46.0) * 2.2 * exp(-age * 4.0)
		var lp := p + Vector2(ts * 0.5 + shake, -9.0 - 6.0 * minf(age * 4.0, 1.0))
		draw_circle(lp + Vector2(0, 1), 10.0 * pop, Color(0.05, 0.03, 0.03, 0.75 * a))
		var lc := col
		lc.a = a
		EconDraw.lock(self, lp, 14.0 * pop, lc)
		if pop > 0.6:
			EconDraw.text(self, lp + Vector2(10.5, 0), EconDraw.roman(tier), 10, lc, 3, Color(0, 0, 0, 0.9 * a))

func _draw_reveal() -> void:
	var el := _time - _rv_t0
	if el > _rv_len + 0.05 or _rv_cells.is_empty():
		return
	var ts := float(Tiles.TILE_SIZE)
	# expanding shock ring
	var ring_r := maxf(el, 0.0) * WAVE_SPEED
	var ra := clampf(1.0 - el / _rv_len, 0.0, 1.0)
	var rc := _rv_col.lightened(0.3)
	if el > 0.0:
		rc.a = 0.18 * ra
		draw_arc(_rv_origin, maxf(ring_r - 10.0, 1.0), 0, TAU, 96, rc, 16.0)
		rc.a = 0.85 * ra
		draw_arc(_rv_origin, ring_r, 0, TAU, 96, rc, 4.0)
		draw_arc(_rv_origin, ring_r + 3.0, 0, TAU, 96, Color(1, 1, 1, 0.6 * ra), 1.5)
	for i in _rv_cells.size():
		var local := el - _rv_delay[i]
		var p := _rv_cells[i]
		if local < 0.0:
			if _rv_exposed[i]:
				EconLockOverlay.draw_lock_tile(self, p, _rv_col)
			continue
		if local > FLASH_T:
			continue
		var k := 1.0 - local / FLASH_T
		var hot := clampf(local / 0.08, 0.0, 1.0) # quick rise, slow fall
		var fill := Color(1.0, 0.95, 0.75, 0.85 * k * k * hot)
		draw_rect(Rect2(p, Vector2(ts, ts)), fill)
		var edge := _rv_col.lightened(0.3)
		edge.a = k
		draw_rect(Rect2(p + Vector2(0.75, 0.75), Vector2(ts - 1.5, ts - 1.5)), edge, false, 1.5)
		# lingering tier tint so the band stays "marked" for a moment after the flash
		var tint := _rv_col
		tint.a = 0.25 * k
		draw_rect(Rect2(p, Vector2(ts, ts)), tint)
		if _rv_exposed[i]:
			# the lock springs open, floats up and fades
			var o := minf(local / 0.25, 1.0)
			var lp := p + Vector2(ts * 0.5, ts * 0.5 - local * 22.0)
			var lc := _rv_col.lightened(0.2)
			lc.a = k
			EconDraw.lock(self, lp, 7.5 + local * 8.0, lc, o)
			for s in 4:
				var ang := s * TAU / 4.0 + 0.6
				var sp := p + Vector2(ts * 0.5, ts * 0.5) + Vector2(cos(ang), sin(ang)) * (4.0 + local * 26.0)
				draw_circle(sp, 1.4 * k + 0.3, Color(1, 0.95, 0.7, k))
