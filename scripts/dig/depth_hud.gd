class_name DepthHud
extends CanvasLayer
## Depth meter: big depth readout + strata name (top right), a full-height strata gauge on the right
## edge with the camera position, deepest tunnel, and the next layer your mandibles can't bite yet.
## Also marks that hard layer's top edge in the world when it's on screen.

const GAUGE_X := 664.0
const GAUGE_W := 30.0
const GAUGE_TOP := 250.0
const GAUGE_BOTTOM := 1060.0

var world: WorldData
var camera: Camera2D
var _ctl: Control
var _font: Font
var _hard_rows := PackedByteArray()   ## 1 per row that is mostly too hard for the current tier
var _hard_tier := -1
var _hard_count := PackedInt32Array() ## too-hard tiles per row, kept current on every dig
var _deepest := 0
var _shown_depth := 0.0
var _t := 0.0

func setup(wd: WorldData, cam: Camera2D) -> void:
	world = wd
	camera = cam
	layer = 5
	_font = ThemeDB.fallback_font
	_ctl = Control.new()
	_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctl.draw.connect(_draw_hud)
	add_child(_ctl)
	_deepest = wd.surface_y
	wd.tile_dug.connect(_on_dug)

func _on_dug(c: Vector2i, old: int) -> void:
	_deepest = maxi(_deepest, c.y)
	if _hard_count.size() == world.height and Tiles.tier(old) > _hard_tier:
		_hard_count[c.y] -= 1
		_hard_rows[c.y] = 1 if c.y >= world.surface_y and _hard_count[c.y] / float(world.width - 2) >= 0.45 else 0

func _process(delta: float) -> void:
	if world == null:
		return
	_t += delta
	if _hard_tier != Game.dig_tier:
		_scan_hard()
	var d := cam_depth()
	_shown_depth = lerpf(_shown_depth, d, minf(delta * 8.0, 1.0))
	_ctl.queue_redraw()

## Depth (tiles below the surface) at the centre of the camera.
func cam_depth() -> float:
	if camera == null:
		return 0.0
	return camera.get_screen_center_position().y / Tiles.TILE_SIZE - world.surface_y

func _scan_hard() -> void:
	_hard_tier = Game.dig_tier
	_hard_rows.resize(world.height)
	_hard_count.resize(world.height)
	var inner := float(world.width - 2)
	for y in world.height:
		var n := 0
		for x in range(1, world.width - 1):
			var t := world.tiles[y * world.width + x]
			if t != Tiles.AIR and Tiles.tier(t) > Game.dig_tier:
				n += 1
		_hard_count[y] = n
		_hard_rows[y] = 1 if y >= world.surface_y and n / inner >= 0.45 else 0

## First row of the next too-hard layer at/below a depth; returns [row, tile type] or [] if none.
func next_hard(from_row: int) -> Array:
	if _hard_rows.size() != world.height:
		_scan_hard()
	var y := maxi(from_row, world.surface_y)
	# if we're inside a hard layer, report that layer's top
	while y > world.surface_y and _hard_rows[y] == 1 and _hard_rows[y - 1] == 1:
		y -= 1
	for r in range(y, world.height - 1):
		if _hard_rows[r] == 1:
			return [r, _dominant_hard(r)]
	return []

func _dominant_hard(row: int) -> int:
	var counts := {}
	for x in range(1, world.width - 1):
		var t := world.tiles[row * world.width + x]
		if t != Tiles.AIR and Tiles.tier(t) > Game.dig_tier:
			counts[t] = counts.get(t, 0) + 1
	var best := Tiles.ROCK
	var bn := -1
	for k in counts:
		if counts[k] > bn:
			bn = counts[k]
			best = k
	return best

func _row_to_gauge(row: float) -> float:
	var depth := row - world.surface_y
	var total := float(world.height - 1 - world.surface_y)
	return GAUGE_TOP + clampf(depth / total, 0.0, 1.0) * (GAUGE_BOTTOM - GAUGE_TOP)

func _draw_hud() -> void:
	var c := _ctl
	var depth := _shown_depth
	var cam_row := cam_depth() + world.surface_y
	# ---- readout panel
	var panel := Rect2(416, 26, 286, 196)
	c.draw_rect(panel, Color(0.07, 0.05, 0.04, 0.78))
	c.draw_rect(panel, Color(1, 0.8, 0.45, 0.35), false, 2.0)
	_txt(c, Vector2(panel.position.x + 18, 62), "DEPTH", 22, Color(0.85, 0.78, 0.66))
	var meters := maxf(Strata.meters(depth), 0.0)
	_txt(c, Vector2(panel.position.x + 18, 118), "%.1f m" % meters, 50, Color(1, 0.97, 0.9))
	var band_col: Color = Strata.BANDS[Strata.band_at(maxf(depth, 0.0))][3]
	_txt(c, Vector2(panel.position.x + 18, 158), Strata.name_at(depth), 24, band_col.lightened(0.7))
	var deep_m := Strata.meters(float(_deepest - world.surface_y + 1))
	_txt(c, Vector2(panel.position.x + 18, 182), "deepest %.1f m" % deep_m, 20, Color(0.75, 0.7, 0.62))
	# ---- strata gauge
	var gx := GAUGE_X
	c.draw_rect(Rect2(gx - 4, GAUGE_TOP - 4, GAUGE_W + 8, GAUGE_BOTTOM - GAUGE_TOP + 8), Color(0.05, 0.04, 0.03, 0.8))
	for i in Strata.BANDS.size():
		var y0 := _row_to_gauge(world.surface_y + Strata.BANDS[i][0])
		var y1 := GAUGE_BOTTOM if i + 1 >= Strata.BANDS.size() else _row_to_gauge(world.surface_y + Strata.BANDS[i + 1][0])
		var bc: Color = Strata.BANDS[i][3]
		c.draw_rect(Rect2(gx, y0, GAUGE_W, y1 - y0), bc)
		c.draw_line(Vector2(gx, y0), Vector2(gx + GAUGE_W, y0), Color(0, 0, 0, 0.6), 2.0)
	# hard rows hatched red
	for r in range(world.surface_y, world.height - 1):
		if _hard_rows.size() > r and _hard_rows[r] == 1:
			var y := _row_to_gauge(r)
			c.draw_line(Vector2(gx + GAUGE_W - 8, y), Vector2(gx + GAUGE_W, y), Color(0.95, 0.2, 0.12, 0.8), 3.0)
	# dug portion (surface -> deepest) as a bright inner track
	var yd := _row_to_gauge(_deepest + 1)
	c.draw_rect(Rect2(gx + GAUGE_W * 0.5 - 3, GAUGE_TOP, 6, yd - GAUGE_TOP), Color(0.08, 0.05, 0.03, 0.95))
	c.draw_rect(Rect2(gx + GAUGE_W * 0.5 - 1, GAUGE_TOP, 2, yd - GAUGE_TOP), Color(1, 0.85, 0.5, 0.8))
	# camera view bracket + pointer
	var half_rows := 0.0
	if camera != null:
		half_rows = _ctl.get_viewport_rect().size.y / camera.zoom.y * 0.5 / Tiles.TILE_SIZE
	var yv0 := _row_to_gauge(cam_row - half_rows)
	var yv1 := _row_to_gauge(cam_row + half_rows)
	c.draw_rect(Rect2(gx - 6, yv0, GAUGE_W + 12, maxf(yv1 - yv0, 4)), Color(1, 1, 1, 0.9), false, 2.0)
	var yc := _row_to_gauge(cam_row)
	c.draw_colored_polygon(PackedVector2Array([Vector2(gx - 8, yc), Vector2(gx - 22, yc - 10), Vector2(gx - 22, yc + 10)]), Color(1, 0.97, 0.9))
	# ---- next hard layer
	var nh := next_hard(int(cam_row - half_rows * 0.5))
	if not nh.is_empty():
		var row: int = nh[0]
		var need := Tiles.tier(nh[1])
		var yh := _row_to_gauge(row)
		var pulse := 0.7 + 0.3 * sin(_t * 4.0)
		c.draw_rect(Rect2(gx - 6, yh - 3, GAUGE_W + 12, 6), Color(1, 0.3, 0.2, pulse))
		_lock(c, Vector2(gx - 32, yh), Color(1, 0.35, 0.25, pulse))
		var dist := Strata.meters(row - cam_row)
		var sub := "%s · T%d · %s" % [Strata.material_name(nh[1]), need, ("%.1f m" % dist) if dist > 0.05 else "here"]
		_lock(c, Vector2(panel.position.x + 28, 204), Color(1, 0.4, 0.3))
		_txt(c, Vector2(panel.position.x + 46, 212), sub, 20, Color(1, 0.72, 0.62))
		_world_line(c, row, need, pulse)

## Dashed warning line across the screen at the top of the hard layer, if it's in view.
func _world_line(c: Control, row: int, need: int, pulse: float) -> void:
	if camera == null:
		return
	var xf := camera.get_viewport().canvas_transform
	var y := (xf * Vector2(0, row * Tiles.TILE_SIZE)).y
	if y < 0 or y > _ctl.get_viewport_rect().size.y:
		return
	var x := 0.0
	while x < GAUGE_X - 40:
		c.draw_line(Vector2(x, y), Vector2(x + 18, y), Color(1, 0.3, 0.2, 0.55 * pulse), 3.0)
		x += 30
	var tag := "TIER %d MANDIBLES NEEDED" % need
	var r := Rect2(14, y - 40, _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 56, 34)
	c.draw_rect(r, Color(0.25, 0.04, 0.02, 0.8))
	_lock(c, Vector2(r.position.x + 22, r.position.y + 17), Color(1, 0.45, 0.35))
	_txt(c, Vector2(r.position.x + 42, r.position.y + 25), tag, 22, Color(1, 0.8, 0.72))

func _lock(c: Control, p: Vector2, col: Color) -> void:
	c.draw_rect(Rect2(p + Vector2(-9, -3), Vector2(18, 14)), col)
	c.draw_arc(p + Vector2(0, -3), 6.0, PI, TAU, 12, col, 3.0)
	c.draw_rect(Rect2(p + Vector2(-1.5, 1), Vector2(3, 6)), Color(0.15, 0.03, 0.02))

func _txt(c: Control, p: Vector2, s: String, size: int, col: Color) -> void:
	c.draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
	c.draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _txt_r(c: Control, p: Vector2, s: String, size: int, col: Color) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_txt(c, p - Vector2(w, 0), s, size, col)
