class_name AThreat
extends BandThreat
## What the threats of bands 2-5 share: their own random stream, the clock that brings the next seep /
## bloom / breach, the search for a wall to put it in, and the narrow span a door or curtain closes.

const ALL_SIDES := [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]

var js: JobsSystem
var _t := 0.0
var _clock := 0.0             ## seconds to the next one
var _step_t := 0.0
var _made := 0
var _rng := RandomNumberGenerator.new()

func setup(m: Node) -> void:
	super.setup(m)
	js = m.js

## Counts down to the next one while the colony is in the band and fewer than `most` were made.
func _due(dt: float, most: int, gap: Vector2) -> bool:
	var deep := ThreatDirector.deepest()
	var b := ThreatDirector.band_rows(band_tier)
	if deep < b.x + 4 or deep > b.y + 20 or _made >= most:
		return false
	_clock -= dt
	if _clock > 0.0:
		return false
	_clock = _rng.randf_range(gap.x, gap.y)
	return true

func _front() -> Vector2i:
	return main._front if main._front.x >= 0 else Vector2i(SliceWorld.SHAFT_X, ThreatDirector.deepest())

## The best wall beside a colony tunnel near the dig front, `up` rows above the deepest one: {wall, out},
## or {} (then the clock tries again soon). skip(wall) and score(tunnel cell, side) are the threat's own.
func _find_wall(tries: int, dx: int, up: Vector2i, sides: Array, skip: Callable, score: Callable) -> Dictionary:
	var deep := ThreatDirector.deepest()
	var x := _front().x
	var band := ThreatDirector.band_rows(band_tier)
	var best := {}
	var bs := -INF
	var reach := js.reach()
	for i in tries:
		var c := Vector2i(x + _rng.randi_range(-dx, dx), deep - _rng.randi_range(up.x, up.y))
		if not reach.has(c) or c.y < band.x or c.y > band.y:
			continue
		for d: Vector2i in sides:
			var w := c + d
			var t := world.get_tile(w)
			if not world.is_solid(w) or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) > band_tier or skip.call(w):
				continue
			var sc: float = score.call(c, d) + _rng.randf() * 3.0
			if sc > bs:
				bs = sc
				best = {"wall": w, "out": c}
	if best.is_empty():
		_clock = 6.0
	else:
		_made += 1
	return best

func _ant_in(c: Vector2i) -> bool:
	for a in js.ants:
		if a.cell == c:
			return true
	return false

## The tunnel's narrow cross-section through c: the shorter of its horizontal and vertical open runs.
func _span(c: Vector2i) -> Array[Vector2i]:
	var hz: Array[Vector2i] = [c]
	var vt: Array[Vector2i] = [c]
	for dir in [-1, 1]:
		_run(hz, c, Vector2i(dir, 0))
		_run(vt, c, Vector2i(0, dir))
	return hz if hz.size() <= vt.size() else vt

func _run(out: Array[Vector2i], c: Vector2i, step: Vector2i) -> void:
	for k in range(1, 5):
		if not world.is_open(c + step * k):
			return
		out.append(c + step * k)

func _ghost_tint(data: Dictionary) -> Color:
	if not data.get("ghost", false):
		return Color.WHITE
	return Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)
