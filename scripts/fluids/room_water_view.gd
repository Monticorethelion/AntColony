class_name FluidRoomWater
extends Node2D
## Water inside a domed room whose art is painted OVER the tunnel water (the brood chamber's
## plastered dome): the water there is drawn again on top of that art, clipped to the dome's
## curve, and translucent, so eggs and the queen under water read as submerged, and the
## water takes the room's shape instead of the square cells behind it.
## Place it right after the room's node, on the same z_index.

var world: WorldData
var sim: FluidSim
var rooms: Array[Dictionary] = []   ## {c: floor centre px, r: radii px}
var _t := 0.0
var _pace := RedrawPace.new()
var _scan_t := 0.0
var _wet := false

const SLICE := 3.0
const TOP := Color(0.36, 0.68, 0.9, 0.62)
const BOT := Color(0.13, 0.36, 0.66, 0.8)

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

## A half-ellipse dome standing on the floor line through `floor_c` (px), radii `r` (px).
func add_dome(floor_c: Vector2, r: Vector2) -> void:
	rooms.append({"c": floor_c, "r": r})

func _process(delta: float) -> void:
	_t += delta
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.2
		_wet = _any_water()
	if _pace.live(_wet):
		queue_redraw()

func _any_water() -> bool:
	for room in rooms:
		var c: Vector2 = room["c"]
		var r: Vector2 = room["r"]
		var a := WorldData.pos_to_cell(c - r)
		var b := WorldData.pos_to_cell(c + Vector2(r.x, -1.0))
		for y in range(maxi(a.y, 0), b.y + 1):
			for x in range(maxi(a.x - 1, 0), mini(b.x + 2, world.width)):
				if world.water[y * world.width + x] > 0.0:
					return true
	return false

## Water height (px) standing in column x over the floor row: the sum of the room's cells.
func _col_h(x: int, floor_row: int, rows: int) -> float:
	if x < 0 or x >= world.width:
		return 0.0
	var h := 0.0
	for y in range(floor_row - rows, floor_row):
		if y < 0:
			continue
		var i := y * world.width + x
		if world.tiles[i] == Tiles.AIR:
			h += minf(world.water[i], 1.0)
	return h * Tiles.TILE_SIZE

func _draw() -> void:
	if world == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	for room in rooms:
		var c: Vector2 = room["c"]
		var r: Vector2 = room["r"]
		var floor_row := int(round(c.y / ts))
		var rows := int(ceil(r.y / ts)) + 1
		var xa := int(floor((c.x - r.x) / ts)) - 1
		var xb := int(ceil((c.x + r.x) / ts)) + 1
		var hs := PackedFloat32Array()
		var any := false
		for x in range(xa, xb + 1):
			var h := _col_h(x, floor_row, rows)
			hs.append(h)
			any = any or h > 0.5
		if not any:
			continue
		var sx := c.x - r.x
		while sx < c.x + r.x - 0.01:
			var ex := minf(sx + SLICE, c.x + r.x)
			var xm := (sx + ex) * 0.5
			# water height under this slice, interpolated between column centres
			var fx := xm / ts - 0.5
			var k := int(floorf(fx)) - xa
			var u: float = fx - floorf(fx)
			var h := lerpf(hs[clampi(k, 0, hs.size() - 1)], hs[clampi(k + 1, 0, hs.size() - 1)], u)
			if h > 0.5:
				var top_l := _dome_top(sx, c, r)
				var top_r := _dome_top(ex, c, r)
				var wave := 0.0
				if h < r.y - 1.0:
					wave = 0.6 * sin(_t * 2.1 + xm * 0.05) + 0.4 * sin(_t * 3.3 - xm * 0.12)
				var surf := c.y - h + wave
				var yl := maxf(surf, top_l)
				var yr := maxf(surf, top_r)
				if minf(yl, yr) < c.y - 0.5:
					var d := clampf((c.y - minf(yl, yr)) / maxf(r.y, 1.0), 0.0, 1.0)
					var tc := TOP.lerp(BOT, 0.15)
					var bc := TOP.lerp(BOT, 0.35 + 0.65 * d)
					draw_polygon(PackedVector2Array([Vector2(sx, yl), Vector2(ex, yr), Vector2(ex, c.y), Vector2(sx, c.y)]),
						PackedColorArray([tc, tc, bc, bc]))
					# free surface (not pressed against the dome): a bright rim and a sheen
					if surf > top_l + 1.0 and surf > top_r + 1.0:
						var a := 0.55 + 0.25 * sin(_t * 3.0 + xm * 0.3)
						draw_line(Vector2(sx, yl), Vector2(ex, yr), Color(0.86, 0.96, 1.0, a), 1.3)
						draw_polygon(PackedVector2Array([Vector2(sx, yl + 0.7), Vector2(ex, yr + 0.7), Vector2(ex, yr + 4.0), Vector2(sx, yl + 4.0)]),
							PackedColorArray([Color(0.85, 0.95, 1.0, 0.16), Color(0.85, 0.95, 1.0, 0.16), Color(0.85, 0.95, 1.0, 0.0), Color(0.85, 0.95, 1.0, 0.0)]))
			sx = ex
		# light dancing on the floor through the water (caustics)
		for n in 6:
			var px := c.x - r.x * 0.8 + r.x * 1.6 * fposmod(n * 0.37 + _t * 0.05 * (1 + n % 2), 1.0)
			var fx2 := px / ts - 0.5
			var kk := clampi(int(floor(fx2)) - xa, 0, hs.size() - 1)
			if hs[kk] > ts * 0.6:
				var a2 := 0.1 + 0.08 * sin(_t * 2.5 + n * 1.7)
				draw_line(Vector2(px - 4, c.y - 1.5), Vector2(px + 4, c.y - 1.5), Color(0.8, 0.95, 1.0, a2), 1.5)

## Pixel y of the dome's ceiling at x (the floor line outside the dome's span).
static func _dome_top(x: float, c: Vector2, r: Vector2) -> float:
	var dx := (x - c.x) / r.x
	if absf(dx) >= 1.0:
		return c.y
	return c.y - r.y * sqrt(1.0 - dx * dx)
