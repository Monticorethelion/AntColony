class_name EconLockOverlay
extends Node2D
## Static, cached marks on tiles the colony cannot dig yet (tier > Game.dig_tier).
## Exposed faces (next to a tunnel) get a clear padlock in the tier colour; buried ones get a faint
## rivet pattern so a locked band reads as "reinforced" without shouting. Only redrawn when the
## visible block range, the terrain or the dig tier changes.

var world: WorldData
var _range := Rect2i()
var _dirty := true
var _tier := -1

static func tier_color(t: int) -> Color:
	match t:
		1: return Color("d9924e")
		2: return Color("f2c544")
		3: return Color("b9a2f5")
	return Color("e05050")

func setup(wd: WorldData) -> void:
	world = wd
	wd.tile_changed.connect(func(_c: Vector2i) -> void: _dirty = true)
	z_index = 2

static func visible_cells(ci: CanvasItem, wd: WorldData, margin := 0, snap := 1) -> Rect2i:
	var xf := ci.get_canvas_transform().affine_inverse()
	var vr := ci.get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position)
	var b := WorldData.pos_to_cell(xf * vr.end)
	a = Vector2i(floori(a.x / float(snap)) * snap - margin, floori(a.y / float(snap)) * snap - margin)
	b = Vector2i(ceili((b.x + 1) / float(snap)) * snap + margin, ceili((b.y + 1) / float(snap)) * snap + margin)
	a = a.clamp(Vector2i.ZERO, Vector2i(wd.width, wd.height))
	b = b.clamp(Vector2i.ZERO, Vector2i(wd.width, wd.height))
	return Rect2i(a, b - a)

static func is_locked(wd: WorldData, c: Vector2i, tier: int) -> bool:
	var t := wd.get_tile(c)
	var tt := Tiles.tier(t)
	return t != Tiles.AIR and tt > tier and Tiles.hp(t) < INF

static func is_exposed(wd: WorldData, c: Vector2i) -> bool:
	return wd.is_open(c + Vector2i.UP) or wd.is_open(c + Vector2i.DOWN) \
		or wd.is_open(c + Vector2i.LEFT) or wd.is_open(c + Vector2i.RIGHT)

func _process(_d: float) -> void:
	if world == null:
		return
	var r := visible_cells(self, world, 4, 8)
	if r != _range or _dirty or _tier != Game.dig_tier:
		_range = r
		_dirty = false
		_tier = Game.dig_tier
		queue_redraw()

func refresh() -> void:
	_dirty = true

func _draw() -> void:
	if world == null:
		return
	var ts := Tiles.TILE_SIZE
	for y in range(_range.position.y, _range.end.y):
		for x in range(_range.position.x, _range.end.x):
			var c := Vector2i(x, y)
			if not is_locked(world, c, Game.dig_tier):
				continue
			var tier := Tiles.tier(world.get_tile(c))
			var col := tier_color(tier)
			var p := Vector2(x * ts, y * ts)
			if is_exposed(world, c):
				draw_lock_tile(self, p, col)
			elif (x + y) % 2 == 0:
				var rc := col
				rc.a = 0.3
				draw_rect(Rect2(p + Vector2(5, 5), Vector2(2, 2)), rc)
				draw_rect(Rect2(p + Vector2(5, 7), Vector2(2, 1)), Color(0, 0, 0, 0.25))

## Exposed locked tile: tinted rim + padlock. Shared with EconLockFx.
static func draw_lock_tile(ci: CanvasItem, p: Vector2, col: Color, open_t := 0.0, a := 1.0) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var rim := col
	rim.a = 0.45 * a
	ci.draw_rect(Rect2(p + Vector2(0.5, 0.5), Vector2(ts - 1, ts - 1)), rim, false, 1.0)
	var lc := col
	lc.a = 0.92 * a
	EconDraw.lock(ci, p + Vector2(ts * 0.5, ts * 0.5 + 0.5), 7.5, lc, open_t)
