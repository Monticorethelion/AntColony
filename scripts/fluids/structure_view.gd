class_name FluidStructureView
extends Node2D
## Draws engineering structures owned by FluidSim, above the water:
##  - slopes (sim "gutters"): consecutive slope cells in a row form one plank trough
##    that drops from its high end to its low end, with moving chevrons showing which
##    way water is pushed. FluidWaterView draws the sheet of water sliding on it.
## Cisterns are drawn by FluidWaterPlay, with their gardens.

var world: WorldData
var sim: FluidSim
var _t := 0.0

const AMBER := Color(1.0, 0.82, 0.35)

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

## Pixel y of a slope's plank top at the left and right edges of cell c. A run of
## slope cells in one row shares one straight incline from 0.2 to 0.85 of a tile.
static func slope_edges(s: FluidSim, c: Vector2i) -> Vector2:
	var dir := s.gutter_dir(c)
	var a := c.x
	var b := c.x
	while s.gutter_dir(Vector2i(a - 1, c.y)) == dir:
		a -= 1
	while s.gutter_dir(Vector2i(b + 1, c.y)) == dir:
		b += 1
	var n := float(b - a + 1)
	var ts := float(Tiles.TILE_SIZE)
	var hi := c.y * ts + ts * 0.1
	var lo := c.y * ts + ts * 0.85
	if dir > 0:
		return Vector2(lerpf(hi, lo, (c.x - a) / n), lerpf(hi, lo, (c.x - a + 1) / n))
	return Vector2(lerpf(hi, lo, (b - c.x + 1) / n), lerpf(hi, lo, (b - c.x) / n))

func _draw() -> void:
	if sim == null:
		return
	for i in sim.gutters:
		var c := Vector2i(i % world.width, i / world.width)
		# draw each run once, from its leftmost cell
		if sim.gutter_dir(c + Vector2i(-1, 0)) == sim.gutters[i]:
			continue
		var b := c
		while sim.gutter_dir(b + Vector2i(1, 0)) == sim.gutters[i]:
			b.x += 1
		_draw_slope(c, b, sim.gutters[i])
	var view := OnScreen.view(self)
	for i in sim.sumps:
		var c := Vector2i(i % world.width, i / world.width)
		if view.has_point(WorldData.cell_to_pos(c)):
			_draw_sump(c, sim.sumps[i])

## A natural sump: the low point where a body of tunnel water soaks into the ground. A dark,
## sodden patch in the floor, water beads sinking away into the earth below it, and a faint
## swirl of silt on the bottom being drawn down: slow, but visibly the only way out.
func _draw_sump(c: Vector2i, rate: float) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var k := clampf(rate / 0.3, 0.25, 1.0)
	var cx := (c.x + 0.5) * ts
	var fy := (c.y + 1) * ts
	# sodden earth: soft dark blotches spreading down into the floor
	for n in 4:
		var rr := ts * (0.9 - n * 0.18)
		var pts := PackedVector2Array()
		for a in 13:
			var ang := PI * a / 12.0
			pts.append(Vector2(cx + cos(ang) * rr * 1.25, fy + sin(ang) * rr * 1.1))
		draw_colored_polygon(pts, Color(0.02, 0.03, 0.06, 0.16 * k))
	# hairline cracks the water finds its way through
	var crack := Color(0.05, 0.08, 0.14, 0.55 * k)
	draw_polyline(PackedVector2Array([Vector2(cx - 4, fy), Vector2(cx - 2, fy + 4), Vector2(cx - 4, fy + 8), Vector2(cx - 3, fy + 12)]), crack, 1.0)
	draw_polyline(PackedVector2Array([Vector2(cx + 3, fy), Vector2(cx + 4, fy + 5), Vector2(cx + 2, fy + 9)]), crack, 1.0)
	# beads of water sinking away into the earth
	for n in 5:
		var ph := fposmod(_t * (0.45 + 0.1 * (n % 3)) + n * 0.21 + c.x * 0.13, 1.0)
		var px := cx + (float(n) - 2.0) * 2.4 + sin(ph * 5.0 + n) * 0.8
		var py := fy + 1.0 + ph * ts * 1.5
		draw_circle(Vector2(px, py), 1.1 - ph * 0.4, Color(0.45, 0.72, 0.95, 0.75 * k * (1.0 - ph)))
	# a slow swirl of silt on the bottom, drawn toward the crack
	for n in 3:
		var ph := fposmod(_t * 0.6 + n / 3.0, 1.0)
		var rad := ts * (1.3 - ph * 1.1)
		draw_arc(Vector2(cx, fy - 1.5), rad, PI * 1.05, PI * 1.95, 10, Color(0.85, 0.93, 1.0, 0.28 * k * sin(ph * PI)), 1.0)

func _draw_slope(a: Vector2i, b: Vector2i, dir: int) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var ea := slope_edges(sim, a)
	var eb := slope_edges(sim, b)
	var xl := a.x * ts - 1.5
	var xr := (b.x + 1) * ts + 1.5
	var yl := ea.x
	var yr := eb.y
	var th := 8.0
	# support brackets pinned into the walls at both ends, and a shadow under the plank
	var wood := Color("a97c46")
	var dark := Color("4d3419")
	draw_colored_polygon(PackedVector2Array([Vector2(xl, yl + th), Vector2(xr, yr + th), Vector2(xr, yr + th + 4), Vector2(xl, yl + th + 4)]), Color(0, 0, 0, 0.3))
	draw_rect(Rect2(xl - 3.5, yl - 3, 7, th + 10), dark)
	draw_rect(Rect2(xr - 3.5, yr - 3, 7, th + 10), dark)
	# the trough: plank with a darker grain band, dark outline, bright top edge
	draw_colored_polygon(PackedVector2Array([Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, yr + th), Vector2(xl, yl + th)]), wood)
	draw_colored_polygon(PackedVector2Array([Vector2(xl, yl + th * 0.55), Vector2(xr, yr + th * 0.55), Vector2(xr, yr + th), Vector2(xl, yl + th)]), wood.darkened(0.25))
	draw_polyline(PackedVector2Array([Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, yr + th), Vector2(xl, yl + th), Vector2(xl, yl)]), dark, 1.5)
	draw_line(Vector2(xl, yl + 0.8), Vector2(xr, yr + 0.8), Color("f2d49a"), 1.6)
	# nail heads along the plank
	for k in range(1, int((xr - xl) / 9.0)):
		var nx := xl + k * 9.0
		draw_circle(Vector2(nx, lerpf(yl, yr, (nx - xl) / (xr - xl)) + th * 0.3), 0.9, dark)
	# back lip at the high end so water cannot run off that way
	var hx := xl if dir > 0 else xr
	var hy := yl if dir > 0 else yr
	draw_rect(Rect2(hx - 2.0, hy - 8, 4, 9), wood.darkened(0.15))
	draw_rect(Rect2(hx - 2.0, hy - 8, 4, 9), dark, false, 1.0)
	# chevrons sliding downhill along the trough
	var len := xr - xl
	var n := maxi(2, int(len / 8.0))
	for k in n:
		var ph := fposmod(_t * 0.9 + float(k) / n, 1.0)
		var f := ph if dir > 0 else 1.0 - ph
		var px := lerpf(xl + 2, xr - 2, f)
		var py := lerpf(yl, yr, (px - xl) / len) - 4.5
		var col := Color(AMBER, sin(ph * PI) * 0.95)
		var tip := Vector2(px + dir * 2.2, py + 0.6)
		draw_line(tip, tip + Vector2(-dir * 3.0, -2.6), col, 1.4)
		draw_line(tip, tip + Vector2(-dir * 3.0, 2.6), col, 1.4)
