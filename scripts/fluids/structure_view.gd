class_name FluidStructureView
extends Node2D
## Draws engineering structures owned by FluidSim, above the water:
##  - drains: a wide metal grate over a pipe sunk into the floor; while swallowing
##    water a whirlpool funnel spins from the pool surface down into the grate and
##    the pipe shows water rushing away below.
##  - slopes (sim "gutters"): consecutive slope cells in a row form one plank trough
##    that drops from its high end to its low end, with moving chevrons showing which
##    way water is pushed. FluidWaterView draws the sheet of water sliding on it.

var world: WorldData
var sim: FluidSim
var _t := 0.0
var _pace := RedrawPace.new()

const AMBER := Color(1.0, 0.82, 0.35)

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

func _process(delta: float) -> void:
	_t += delta
	if _pace.live(not (sim.gutters.is_empty() and sim.drains.is_empty())):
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
	var ts := float(Tiles.TILE_SIZE)
	for i in sim.gutters:
		var c := Vector2i(i % world.width, i / world.width)
		# draw each run once, from its leftmost cell
		if sim.gutter_dir(c + Vector2i(-1, 0)) == sim.gutters[i]:
			continue
		var b := c
		while sim.gutter_dir(b + Vector2i(1, 0)) == sim.gutters[i]:
			b.x += 1
		_draw_slope(c, b, sim.gutters[i])
	for i in sim.drains:
		if sim.keep_tanks:
			break   # cisterns (main game): FluidWaterPlay draws them with their gardens
		var c := Vector2i(i % world.width, i / world.width)
		_draw_drain(c, sim.drain_flow.get(i, 0.0))
	for i in sim.sumps:
		_draw_sump(Vector2i(i % world.width, i / world.width), sim.sumps[i])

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

func _draw_drain(c: Vector2i, flow: float) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var x0 := c.x * ts
	var floor_y := (c.y + 1) * ts
	var strength := clampf(flow / 3.0, 0.0, 1.0)
	# pipe sunk into the rock below, down to a buried soak tank: water rushes down the
	# pipe while the grate swallows, and the tank shows how full it is. A full tank
	# backs up: the drain only takes what seeps away into the rock.
	var pipe := Rect2(x0 + 3, floor_y, ts - 6, ts * 1.2)
	draw_rect(pipe.grow(1.5), Color("1b1e21"))
	draw_rect(pipe, Color("343b42"))
	draw_rect(Rect2(pipe.position + Vector2(1.5, 0), Vector2(pipe.size.x - 3, pipe.size.y)), Color("14181c"))
	if strength > 0.02:
		for k in 4:
			var ph := fposmod(_t * 3.0 + k * 0.25, 1.0)
			var yy := pipe.position.y + ph * (pipe.size.y - 3.0)
			draw_rect(Rect2(pipe.position.x + 1.5 + (k % 2) * 2.0, yy, 1.6, 3.0), Color(0.55, 0.8, 1.0, 0.8 * strength * (1.0 - ph * 0.6)))
	var fill := sim.drain_fill(c)
	var tank := Rect2(x0 - ts * 0.3, pipe.end.y, ts * 1.6, ts * 1.4)
	var full := fill > 0.97
	draw_rect(tank.grow(1.5), Color("1b1e21"))
	draw_rect(tank, Color("2b3036"))
	var inner := tank.grow(-2.0)
	var lvl := inner.size.y * fill
	if lvl > 0.3:
		var wr := Rect2(inner.position.x, inner.end.y - lvl, inner.size.x, lvl)
		draw_rect(wr, Color(0.16, 0.42, 0.7, 0.95))
		draw_line(Vector2(wr.position.x, wr.position.y + 0.5), Vector2(wr.end.x, wr.position.y + 0.5), Color(0.7, 0.9, 1.0, 0.9), 1.0)
	# rivets / band, and a warning glow when it is full
	draw_line(Vector2(tank.position.x, tank.position.y + 3), Vector2(tank.end.x, tank.position.y + 3), Color("4a5258"), 1.0)
	draw_rect(tank, Color(1.0, 0.45, 0.3, 0.6 + 0.3 * GameSettings.wave(_t * 5.0)) if full else Color("5d676e"), false, 1.2)
	# seepage: a few dark damp specks spreading from the tank into the rock
	for k in 3:
		var ph := fposmod(_t * 0.35 + k * 0.33, 1.0)
		if fill > 0.02:
			draw_circle(Vector2(tank.position.x + tank.size.x * (0.2 + 0.3 * k), tank.end.y + 1.5 + ph * 5.0), 1.0, Color(0.3, 0.5, 0.7, 0.5 * (1.0 - ph)))
	# grate: wide frame with slots, flush with the floor
	var g := Rect2(x0 - 4, floor_y - 3.5, ts + 8, 4.5)
	draw_rect(g, Color("aeb8bf"))
	for k in 5:
		draw_rect(Rect2(g.position.x + 1.5 + k * (g.size.x - 3) / 5.0, g.position.y + 1.2, 1.6, 2.6), Color("22272b"))
	draw_rect(Rect2(g.position, Vector2(g.size.x, 1)), Color("e8eef2"))
	draw_rect(g, Color("4a5258"), false, 1.0)
	if strength < 0.03:
		return
	# whirlpool: a funnel from the pool surface down into the grate
	var surf := floor_y
	var y := c.y
	while y >= 0 and world.is_open(Vector2i(c.x, y)) and world.water[world.idx(Vector2i(c.x, y))] > 0.05:
		surf = (y + 1 - minf(world.water[world.idx(Vector2i(c.x, y))], 1.0)) * ts
		y -= 1
	# FluidWaterView sags the pool surface into a funnel over a working grate: follow it
	surf = minf(surf + strength * ts * 1.1, floor_y - 3.0)
	var depth := floor_y - 3.0 - surf
	if depth < 2.0:
		return
	var cx := x0 + ts * 0.5
	var rtop := ts * (0.8 + 0.9 * strength)
	var dimple := minf(depth * 0.45, ts * (0.4 + 0.5 * strength))
	# the surface dips into a funnel: a dark cone of water being drawn down
	draw_colored_polygon(PackedVector2Array([Vector2(cx - rtop, surf + 0.5), Vector2(cx + rtop, surf + 0.5), Vector2(cx, surf + dimple)]),
		Color(0.02, 0.08, 0.2, 0.45 * strength))
	# whirling rings, smaller and lower toward the eye (seen side-on: flattened arcs)
	for ring in 3:
		var f := ring / 3.0
		var r := rtop * (1.0 - f * 0.8)
		var yc := surf + 0.8 + dimple * f
		var pts := PackedVector2Array()
		var a0 := -_t * (6.0 + ring * 3.0) + ring * 1.3
		for k in 11:
			var ang := a0 + k / 10.0 * PI * 1.4
			pts.append(Vector2(cx + cos(ang) * r, yc + sin(ang) * r * 0.28))
		draw_polyline(pts, Color(0.92, 0.98, 1.0, (0.85 - f * 0.25) * strength), 1.4)
	# twisting thread of water from the eye down into the grate
	var core := PackedVector2Array()
	var y0 := surf + dimple
	var y1 := floor_y - 3.0
	var nseg := maxi(3, int((y1 - y0) / 3.0))
	for k in nseg + 1:
		var yy := lerpf(y0, y1, float(k) / nseg)
		core.append(Vector2(cx + sin(yy * 0.6 - _t * 14.0) * 1.6, yy))
	draw_polyline(core, Color(0.85, 0.95, 1.0, 0.7 * strength), 1.6)
	# bubbles sucked down the thread
	for b in 4:
		var ph := fposmod(_t * 1.4 + b * 0.25, 1.0)
		var yy := lerpf(surf + 1.0, y1, ph)
		var r := lerpf(rtop * 0.8, 1.0, minf(ph * 3.0, 1.0))
		var ang := -_t * 9.0 + b * 1.7
		draw_circle(Vector2(cx + cos(ang) * r, yy), 1.2, Color(1, 1, 1, 0.75 * strength))
