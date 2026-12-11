class_name GlintLayer
extends Node2D
## Twinkling star glints on visible, discovered ore tiles (additive). Scans the view twice a second.

const ORES := [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]
const GLINT_COL := {Tiles.ORE_SUGAR: Color(1, 1, 0.9), Tiles.ORE_IRON: Color(1, 0.8, 0.65), Tiles.ORE_AMBER: Color(1, 0.8, 0.35)}

var world: WorldData
var _ore_cells: Array[Vector2i] = []
var _glints: Array[Dictionary] = [] ## {pos, t, life, col, size}
var _scan_t := 0.0
var _spawn_t := 0.0
var _rng := RandomNumberGenerator.new()
var _had_glints := false

func setup(wd: WorldData) -> void:
	world = wd
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m

func _process(delta: float) -> void:
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.5
		_scan()
	_spawn_t -= delta
	if _spawn_t <= 0.0 and not _ore_cells.is_empty():
		_spawn_t = clampf(1.2 / _ore_cells.size(), 0.04, 0.35)
		var c: Vector2i = _ore_cells[_rng.randi() % _ore_cells.size()]
		if world.get_tile(c) in ORES:
			var p := Vector2(c) * Tiles.TILE_SIZE + Vector2(_rng.randf_range(2, 10), _rng.randf_range(2, 10))
			_glints.append({"pos": p, "t": 0.0, "life": _rng.randf_range(0.5, 0.9), "col": GLINT_COL[world.get_tile(c)], "size": _rng.randf_range(2.5, 4.5)})
	for i in range(_glints.size() - 1, -1, -1):
		_glints[i].t += delta
		if _glints[i].t >= _glints[i].life:
			_glints.remove_at(i)
	if not _glints.is_empty() or _had_glints:
		queue_redraw()
	_had_glints = not _glints.is_empty()

func _scan() -> void:
	_ore_cells.clear()
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position)
	var b := WorldData.pos_to_cell(xf * vr.end)
	for y in range(maxi(a.y, 0), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			var c := Vector2i(x, y)
			if world.tiles[world.idx(c)] in ORES and (world.has_flag(c, WorldData.FLAG_DISCOVERED) or FogLayer.base_alpha(y - world.surface_y) < 0.45):
				_ore_cells.append(c)

func _draw() -> void:
	for g in _glints:
		var k: float = sin(g.t / g.life * PI)
		var s: float = g.size * k
		var col: Color = g.col
		col.a = k
		var p: Vector2 = g.pos
		if s < 0.4:
			continue
		draw_line(p + Vector2(0, -s), p + Vector2(0, s), col, 0.8)
		draw_line(p + Vector2(-s, 0), p + Vector2(s, 0), col, 0.8)
		draw_line(p + Vector2(-s, -s) * 0.35, p + Vector2(s, s) * 0.35, Color(col, k * 0.6), 0.6)
		draw_line(p + Vector2(s, -s) * 0.35, p + Vector2(-s, s) * 0.35, Color(col, k * 0.6), 0.6)
		draw_circle(p, s * 0.35, Color(col, k * 0.6))
