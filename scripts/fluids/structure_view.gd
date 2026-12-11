class_name FluidStructureView
extends Node2D
## Draws engineering structures owned by FluidSim: drains (metal grate in the floor,
## with a spinning whirlpool when water is going down it) and gutters (sloped plank
## channel with flow arrow). Drawn above the water.

var world: WorldData
var sim: FluidSim
var _t := 0.0

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if sim == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	for i in sim.drains:
		var c := Vector2i(i % world.width, i / world.width)
		_draw_drain(Vector2(c) * ts, sim.drain_flow.get(i, 0.0), world.water[i])
	for i in sim.gutters:
		var c := Vector2i(i % world.width, i / world.width)
		_draw_gutter(Vector2(c) * ts, sim.gutters[i])

func _draw_drain(p: Vector2, flow: float, m: float) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var base := p + Vector2(0, ts)
	# pipe mouth going into the floor
	draw_rect(Rect2(base + Vector2(-2, 0), Vector2(ts + 4, 5)), Color("2b2f33"))
	draw_rect(Rect2(base + Vector2(1, 5), Vector2(ts - 2, 6)), Color("1a1d20"))
	# grate frame + bars
	draw_rect(Rect2(base + Vector2(-3, -3), Vector2(ts + 6, 3.5)), Color("8f989e"))
	for k in 4:
		draw_rect(Rect2(base + Vector2(-1 + k * (ts + 2) / 3.5, -3), Vector2(1.5, 3.5)), Color("3a4045"))
	draw_rect(Rect2(base + Vector2(-3, -3.5), Vector2(ts + 6, 1)), Color("c9d2d8"))
	# whirlpool above the grate when draining
	var strength := clampf(flow / 4.0, 0.0, 1.0)
	if strength > 0.03 and m > 0.03:
		var center := base + Vector2(ts * 0.5, -ts * 0.45)
		for arm in 3:
			var pts := PackedVector2Array()
			for s in 9:
				var f := s / 8.0
				var ang := _t * 9.0 + arm * TAU / 3.0 + f * 4.0
				var r := (1.0 - f) * ts * 0.75 + 1.0
				pts.append(center + Vector2(cos(ang) * r, sin(ang) * r * 0.45 + f * ts * 0.35))
			draw_polyline(pts, Color(0.88, 0.96, 1.0, 0.65 * strength), 1.4)
		# bubbles sucked down
		for b in 3:
			var ph := fposmod(_t * 1.6 + b * 0.33, 1.0)
			var ang := _t * 7.0 + b * 2.1
			var bp := center + Vector2(cos(ang), sin(ang) * 0.4) * (1.0 - ph) * ts * 0.7 + Vector2(0, ph * ts * 0.4)
			draw_circle(bp, 1.1, Color(1, 1, 1, 0.6 * strength))

func _draw_gutter(p: Vector2, dir: int) -> void:
	var ts := float(Tiles.TILE_SIZE)
	# plank sloping down toward `dir`
	var hi_y := p.y + ts * 0.35
	var lo_y := p.y + ts * 0.8
	var xl := p.x - 1
	var xr := p.x + ts + 1
	var yl := hi_y if dir > 0 else lo_y
	var yr := lo_y if dir > 0 else hi_y
	var plank := PackedVector2Array([Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, yr + 3.5), Vector2(xl, yl + 3.5)])
	draw_colored_polygon(plank, Color("b08a55"))
	draw_line(Vector2(xl, yl), Vector2(xr, yr), Color("e0bf86"), 1.2)
	# raised lip on the high side
	var lip_x := xl if dir > 0 else xr - 2
	draw_rect(Rect2(lip_x, (yl if dir > 0 else yr) - 4, 2, 7), Color("8a6a3e"))
	# flow arrow
	var ph := fposmod(_t * 1.5, 1.0)
	var ax := lerpf(p.x + ts * 0.2, p.x + ts * 0.8, ph if dir > 0 else 1.0 - ph)
	var ay := lerpf(yl, yr, (ax - xl) / (xr - xl)) - 3.0
	var a := Color(1, 1, 1, 0.75 * sin(ph * PI))
	draw_line(Vector2(ax, ay), Vector2(ax - dir * 3, ay - 2), a, 1.0)
	draw_line(Vector2(ax, ay), Vector2(ax - dir * 3, ay + 2), a, 1.0)
