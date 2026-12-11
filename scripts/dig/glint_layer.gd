class_name GlintLayer
extends Node2D
## Twinkling star glints on visible ore tiles (additive), even through the fog: ore is the lure. Under
## them a soft, static halo in the ore's colour marks every pocket so deposits read from far above;
## deeper (richer, see DigDeposits) ore gets a bigger halo and bigger stars. Scans the view twice a second.

const ORES := [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]
const HALO_COL := {Tiles.ORE_SUGAR: Color(0.8, 0.85, 0.7), Tiles.ORE_IRON: Color(1.0, 0.42, 0.22), Tiles.ORE_AMBER: Color(1.0, 0.62, 0.12)}
const GLINT_COL := {Tiles.ORE_SUGAR: Color(1, 1, 0.9), Tiles.ORE_IRON: Color(1, 0.8, 0.65), Tiles.ORE_AMBER: Color(1, 0.8, 0.35)}

var world: WorldData
var _ore_cells: Array[Vector2i] = []
var _glints: Array[Dictionary] = [] ## {pos, t, life, col, size}
var _scan_t := 0.0
var _spawn_t := 0.0
var _rng := RandomNumberGenerator.new()
var _had_glints := false
var _halo: Node2D
var _halo_tex: Texture2D
var _halo_sig := 0

func setup(wd: WorldData) -> void:
	world = wd
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m
	_halo = Node2D.new()
	_halo.show_behind_parent = true
	_halo.use_parent_material = true   # additive, like the stars
	_halo.draw.connect(_draw_halo)
	add_child(_halo)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 32
	gt.height = 32
	_halo_tex = gt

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
			var rich := 1.0 + 0.22 * DigDeposits.bonus(world, world.get_tile(c), c.y)
			_glints.append({"pos": p, "t": 0.0, "life": _rng.randf_range(0.5, 0.9), "col": GLINT_COL[world.get_tile(c)], "size": _rng.randf_range(3.0, 5.5) * rich})
	for i in range(_glints.size() - 1, -1, -1):
		_glints[i].t += delta
		if _glints[i].t >= _glints[i].life:
			_glints.remove_at(i)
	if not _glints.is_empty() or _had_glints:
		queue_redraw()
	_had_glints = not _glints.is_empty()

func _scan() -> void:
	_ore_cells.clear()
	var sig := 0
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position)
	var b := WorldData.pos_to_cell(xf * vr.end)
	for y in range(maxi(a.y, 0), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			var c := Vector2i(x, y)
			if world.tiles[world.idx(c)] in ORES:   # ore always glints, even through the fog: it's the lure
				_ore_cells.append(c)
				sig = (sig * 31 + world.idx(c)) & 0x7fffffff
	if sig != _halo_sig:
		_halo_sig = sig
		_halo.queue_redraw()

## Soft glow under every visible ore tile (redrawn only when the set of ore on screen changes).
func _draw_halo() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in _ore_cells:
		var t := world.get_tile(c)
		if not t in ORES:
			continue
		var k := 1.0 + 0.3 * DigDeposits.bonus(world, t, c.y)
		var r := ts * 1.1 * k
		var col: Color = HALO_COL[t]
		col.a = 0.1 + 0.04 * k
		_halo.draw_texture_rect(_halo_tex, Rect2(Vector2(c) * ts + Vector2(ts, ts) * 0.5 - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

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
