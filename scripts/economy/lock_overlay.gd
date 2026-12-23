class_name EconLockOverlay
extends Node2D
## Static, cached marks on tiles the colony cannot dig yet (tier > Game.dig_tier), so a locked layer
## reads as one continuous reinforced band before any ant touches it:
##  - every locked tile gets a world-aligned diagonal hatch + a faint wash in the tier colour,
##  - the outline of each locked region (where it meets diggable earth or tunnel) is a bold tier-colour
##    rim, brighter on faces open to a tunnel,
##  - a few padlock badges with the tier numeral sit along the top edge, kept a screen-third apart so a
##    band reads as one locked layer, not a row of stickers.
## Only redrawn when the visible block range, the terrain or the dig tier changes. EconLockFx reuses
## draw_cell() to keep drawing the old marks until its breakthrough wave reaches each tile.

const BADGE_EVERY := 9
const BADGE_STEP := 3
const STRIPE := 6.0

var world: WorldData
var _range := Rect2i()
var _dirty := true
var _tier := -1
static var badges_shown: Array[Vector2i] = []   ## tiles wearing a padlock badge right now (labels keep clear of them)
var hold_tier := -1 ## while >= 0, draw as if the colony were still at this tier (reveal pending)

static func tier_color(t: int) -> Color:
	match t:
		1: return Color("f0a050")
		2: return Color("f2c544")
		3: return Color("b9a2f5")
		4: return Color("7fd8c0")   # main world's basalt sill
		5: return Color("ff6a3c")   # main world's obsidian crust
	if t >= 6:   # the deep world's gates (VI ..): a hue wheel, bright enough to read on dark rock
		return Color.from_hsv(fposmod(0.55 + (t - 6) * 0.13, 1.0), 0.55, 1.0)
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

## Games whose roots wander through every layer (Rootweave) can leave them unmarked: thin scattered
## strands are not a "band", and hatching them all buries the real hard layers in noise.
static var skip_roots := false

static func is_locked(wd: WorldData, c: Vector2i, tier: int) -> bool:
	var t := wd.get_tile(c)
	if skip_roots and t == Tiles.ROOT:
		return false
	var tt := Tiles.tier(t)
	return wd.in_bounds(c) and t != Tiles.AIR and tt > tier and Tiles.hp(t) < INF

static func is_exposed(wd: WorldData, c: Vector2i) -> bool:
	return wd.is_open(c + Vector2i.UP) or wd.is_open(c + Vector2i.DOWN) \
		or wd.is_open(c + Vector2i.LEFT) or wd.is_open(c + Vector2i.RIGHT)

## A padlock badge sits on top-edge tiles at regular columns.
static func is_badge(wd: WorldData, c: Vector2i, tier: int) -> bool:
	return c.x % BADGE_STEP == 1 and is_locked(wd, c, tier) and not is_locked(wd, c + Vector2i.UP, tier) \
		and is_locked(wd, c + Vector2i.LEFT, tier) and is_locked(wd, c + Vector2i.RIGHT, tier)

func effective_tier() -> int:
	return hold_tier if hold_tier >= 0 else Game.dig_tier

func _process(_d: float) -> void:
	if world == null:
		return
	var r := visible_cells(self, world, 4, 8)
	var et := effective_tier()
	if r != _range or _dirty or _tier != et:
		_range = r
		_dirty = false
		_tier = et
		queue_redraw()

func refresh() -> void:
	_dirty = true

func _draw() -> void:
	if world == null:
		return
	var tier := effective_tier()
	var badges: Array[Vector2i] = []
	var cells: Array[Vector2i] = []
	var ts := float(Tiles.TILE_SIZE)
	# washes first, then every stripe/rim: keeping like commands together lets them batch
	for y in range(_range.position.y, _range.end.y):
		for x in range(_range.position.x, _range.end.x):
			var c := Vector2i(x, y)
			if not is_locked(world, c, tier):
				continue
			cells.append(c)
			var col := tier_color(Tiles.tier(world.get_tile(c)))
			draw_rect(Rect2(Vector2(c) * ts, Vector2(ts, ts)), Color(col.r * 0.4, col.g * 0.3, col.b * 0.25, 0.22))
	for c in cells:
		draw_cell(self, world, c, tier, 1.0, false)
		if is_badge(world, c, tier):
			badges.append(c)
	badges_shown = thin_badges(self, world, badges)
	for c in badges_shown:
		draw_badge(self, c, Tiles.tier(world.get_tile(c)), 1.0)

## Keep at most one badge per tier in each world-anchored column bucket about half the screen
## wide (the one nearest the bucket's middle), so the view never shows a row of padlocks and the
## choice doesn't jump around while panning.
static func thin_badges(ci: CanvasItem, wd: WorldData, cands: Array[Vector2i]) -> Array[Vector2i]:
	var z := maxf(ci.get_canvas_transform().get_scale().x, 0.1)
	var want := ci.get_viewport_rect().size.x * 0.45 / z / Tiles.TILE_SIZE
	var cols := BADGE_EVERY
	while cols < want:
		cols *= 2
	var best := {}  ## Vector3i(tier, bucket, row band) -> cell
	for c: Vector2i in cands:
		var key := Vector3i(Tiles.tier(wd.get_tile(c)), floori(c.x / float(cols)), floori(c.y / 24.0))
		var mid := (key.y + 0.5) * cols
		if not best.has(key) or absf(c.x - mid) < absf((best[key] as Vector2i).x - mid):
			best[key] = c
	var out: Array[Vector2i] = []
	for c: Vector2i in best.values():
		out.append(c)
	return out

## Hatch + wash + rim for one locked tile (rim only on sides facing non-locked cells).
static func draw_cell(ci: CanvasItem, wd: WorldData, c: Vector2i, tier: int, a: float, wash := true) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var tt := Tiles.tier(wd.get_tile(c))
	var col := tier_color(tt)
	var p := Vector2(c) * ts
	if wash:
		ci.draw_rect(Rect2(p, Vector2(ts, ts)), Color(col.r * 0.4, col.g * 0.3, col.b * 0.25, 0.22 * a))
	# world-aligned diagonal stripes (x + y = k * STRIPE), clipped to the tile
	var hc := Color(col, 0.2 * a)
	var s0 := ceilf((p.x + p.y) / STRIPE) * STRIPE
	var s := s0
	while s < p.x + p.y + ts * 2.0:
		var x0 := maxf(p.x, s - p.y - ts)
		var x1 := minf(p.x + ts, s - p.y)
		if x1 > x0:
			ci.draw_line(Vector2(x0, s - x0), Vector2(x1, s - x1), hc, 1.6)
		s += STRIPE
	# rim where the locked region ends
	var dirs := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for d: Vector2i in dirs:
		var n := c + d
		if is_locked(wd, n, tier):
			continue
		var open := wd.is_open(n)
		var rc := col.lightened(0.15) if open else col
		rc.a = (0.95 if open else 0.7) * a
		var w := 2.2 if open else 1.6
		match d:
			Vector2i.UP: ci.draw_line(p + Vector2(0, w * 0.5), p + Vector2(ts, w * 0.5), rc, w)
			Vector2i.DOWN: ci.draw_line(p + Vector2(0, ts - w * 0.5), p + Vector2(ts, ts - w * 0.5), rc, w)
			Vector2i.LEFT: ci.draw_line(p + Vector2(w * 0.5, 0), p + Vector2(w * 0.5, ts), rc, w)
			Vector2i.RIGHT: ci.draw_line(p + Vector2(ts - w * 0.5, 0), p + Vector2(ts - w * 0.5, ts), rc, w)

## Round padlock badge with the tier numeral, straddling the band's top edge.
static func draw_badge(ci: CanvasItem, c: Vector2i, tier: int, a: float, open_t := 0.0, lift := 0.0) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var col := tier_color(tier)
	var cp := Vector2(c) * ts + Vector2(ts * 0.5, 2.0 - lift)
	ci.draw_circle(cp + Vector2(0, 1), 8.5, Color(0, 0, 0, 0.5 * a))
	ci.draw_circle(cp, 8.0, Color(0.12, 0.08, 0.06, 0.95 * a))
	ci.draw_arc(cp, 8.0, 0, TAU, 20, Color(col, a), 1.5)
	EconDraw.lock(ci, cp + Vector2(-2.2, 0.3), 9.0, Color(col, a), open_t, false)
	# text drawn at 4x and scaled down so it stays crisp when the camera zooms in
	ci.draw_set_transform(cp + Vector2(2.0, 0.4), 0.0, Vector2(0.25, 0.25))
	EconDraw.text(ci, Vector2.ZERO, EconDraw.roman(tier), 30, Color(col.lightened(0.3), a), 6, Color(0, 0, 0, 0.8 * a))
	ci.draw_set_transform(Vector2.ZERO)

## Exposed locked tile padlock (used for hit feedback).
static func draw_lock_tile(ci: CanvasItem, p: Vector2, col: Color, open_t := 0.0, a := 1.0) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var lc := col
	lc.a = 0.92 * a
	EconDraw.lock(ci, p + Vector2(ts * 0.5, ts * 0.5 + 0.5), 7.5, lc, open_t)
