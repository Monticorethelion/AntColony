class_name CrackLayer
extends Node2D
## Damage overlay: crack decals in 4 stages as a tile loses hp, plus a brief white hit-flash and a
## tiny shove on each bite. Only damaged cells are drawn; redraws are event-driven.

var world: WorldData
var tex: TerrainTex
var _damaged := {}   ## cell -> remaining hp fraction
var _flash := {}     ## cell -> seconds of flash left
var _last := {}      ## cell -> time of last flash (throttles flashes to bite rhythm)
var _time := 0.0

func setup(wd: WorldData, t: TerrainTex) -> void:
	world = wd
	tex = t
	wd.tile_damaged.connect(_on_damaged)
	wd.tile_changed.connect(_on_changed)

func _on_damaged(c: Vector2i, frac: float) -> void:
	_damaged[c] = frac
	if _time - _last.get(c, -1.0) > 0.12:
		_last[c] = _time
		_flash[c] = 0.1
	queue_redraw()

func _on_changed(c: Vector2i) -> void:
	if _damaged.erase(c):
		_flash.erase(c)
		_last.erase(c)
		queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	if _flash.is_empty():
		return
	for c in _flash.keys():
		_flash[c] -= delta
		if _flash[c] <= 0.0:
			_flash.erase(c)
	queue_redraw()

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in _damaged:
		var frac: float = _damaged[c]
		var dmg := 1.0 - frac
		var stage := clampi(int(dmg * 4.0), 0, 3)
		var f: float = _flash.get(c, 0.0)
		var jitter := Vector2(sin(_time * 90.0), cos(_time * 77.0)) * (f * 6.0)
		var r := Rect2(Vector2(c) * ts + jitter, Vector2(ts, ts))
		# each stage darkens the tile a step and the cracks widen; the last stage also loosens its
		# edge (dark seam all round) so "one more bite" reads before it breaks
		draw_rect(r, Color(0, 0, 0, 0.08 + stage * 0.1))
		draw_texture_rect(tex.crack_tex[stage], r, false)
		if stage >= 2:
			draw_rect(r.grow(-0.6), Color(0.05, 0.02, 0.0, 0.25 * (stage - 1)), false, 1.2)
		if f > 0.0:
			draw_rect(r, Color(1, 0.95, 0.85, f * 3.5))
