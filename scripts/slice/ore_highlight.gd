class_name SliceOreHighlight
extends Node2D
## Makes exposed ore pop in the slice: every iron / amber / sugar / root tile with a face open to a
## lit tunnel or cave gets a bright rim along that face, a soft pulsing glow and a few sparkling
## nuggets in its own colour, so a vein in a cave wall reads at a glance against the dirt around it.
## Ore still sealed behind the cave roof, under fog or behind the frontier veil is left alone.

const COL := {
	Tiles.ORE_IRON: UiColors.BAD,
	Tiles.ORE_AMBER: UiColors.GOLD,
	Tiles.ORE_SUGAR: UiColors.TEXT,
	Tiles.ROOT: UiColors.HONEY,
}
const TS := float(Tiles.TILE_SIZE)
const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var world: WorldData
var terrain: TerrainView
var cave: DigCaveBreach
var pockets: SlicePockets   ## the deep world's sealed pockets (read as solid until broken into)
var _cells: Array = []     ## [cell, colour, edge mask (bit per N4 side open), phase]
var _scan_t := 0.0
var _t := 0.0

func setup(wd: WorldData, tv: TerrainView, cv: DigCaveBreach) -> void:
	world = wd
	terrain = tv
	cave = cv

func _process(delta: float) -> void:
	_t += delta
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.4
		_scan()
	if not _cells.is_empty():
		queue_redraw()

func _lit_open(n: Vector2i) -> bool:
	if not world.in_bounds(n) or not world.is_open(n) or n.y < world.surface_y:
		return false
	if cave != null and not cave.is_open and cave.cells.has(n):
		return false   # still the sealed hollow: nothing to see yet
	if pockets != null and pockets.is_sealed(n):
		return false
	return true

func _scan() -> void:
	_cells.clear()
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position)
	var b := WorldData.pos_to_cell(xf * vr.end)
	for y in range(maxi(a.y, world.surface_y), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			var c := Vector2i(x, y)
			var t := world.tiles[world.idx(c)]
			if not COL.has(t):
				continue
			var mask := 0
			for i in 4:
				if _lit_open(c + N4[i]):
					mask |= 1 << i
			if mask == 0 or Economy.is_hidden(c):
				continue
			if terrain != null and terrain.fog != null and not terrain.fog.is_revealed(c):
				continue
			_cells.append([c, COL[t], mask, float((x * 7 + y * 13) % 17) / 17.0 * TAU, t])

func _draw() -> void:
	var b := ShapeBatch.new(self)   # (one draw call for all of it)
	for e in _cells:
		var c: Vector2i = e[0]
		var col: Color = e[1]
		var mask: int = e[2]
		var ph: float = e[3]
		var is_root: bool = e[4] == Tiles.ROOT
		var k := 0.5 + 0.5 * GameSettings.wave(_t * 2.6 + ph)
		var r := Rect2(Vector2(c) * TS, Vector2(TS, TS))
		if is_root:
			b.draw_rect(r.grow(-1.0), Color(col, (0.16 + 0.12 * k) * 0.55))
			var rr := Color(col.lightened(0.25), (0.75 + 0.25 * k) * 0.55)
			if mask & 1:
				b.draw_line(r.position, Vector2(r.end.x, r.position.y), rr, 2.0)
			if mask & 2:
				b.draw_line(Vector2(r.end.x, r.position.y), r.end, rr, 2.0)
			if mask & 4:
				b.draw_line(Vector2(r.position.x, r.end.y), r.end, rr, 2.0)
			if mask & 8:
				b.draw_line(r.position, Vector2(r.position.x, r.end.y), rr, 2.0)
			continue
		# ore: TerrainView already draws it as an outlined vein; add only a soft round glow on the open
		# side and one twinkle, so exposed ore pops without stamping squares over the vein
		var ctr := r.get_center()
		var face := Vector2.ZERO
		for i in 4:
			if mask & (1 << i):
				face += Vector2(N4[i])
		ctr += face.limit_length(1.0) * 2.0
		b.draw_circle(ctr, 7.5, Color(col, 0.1 + 0.08 * k))
		b.draw_circle(ctr, 4.5, Color(col, 0.1 + 0.08 * k))
		var h := (c.x * 31 + c.y * 17) % 9
		var p := r.position + Vector2(3.5 + (h % 3) * 2.5, 3.5 + (h / 3) * 2.5)
		var kk := 0.5 + 0.5 * GameSettings.wave(_t * 3.0 + ph)
		var s := 0.8 + 1.6 * kk * kk
		var sc := Color(col.lightened(0.6), 0.35 + 0.6 * kk)
		b.draw_line(p - Vector2(s, 0), p + Vector2(s, 0), sc, 1.0)
		b.draw_line(p - Vector2(0, s), p + Vector2(0, s), sc, 1.0)
	b.flush()
