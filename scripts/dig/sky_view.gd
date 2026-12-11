class_name SkyView
extends Node2D
## Daytime sky above the colony: gradient, sun halo, layered hills, drifting clouds.
## Only redraws (for cloud drift) while the surface is on screen.

var world: WorldData
var _t := 0.0
var _hills_far: PackedVector2Array
var _hills_near: PackedVector2Array
var _clouds: Array[Vector3] = [] ## x, y, scale

func setup(wd: WorldData) -> void:
	world = wd
	var w := wd.width * Tiles.TILE_SIZE
	var ground := wd.surface_y * Tiles.TILE_SIZE
	var n := FastNoiseLite.new()
	n.seed = 77
	n.frequency = 0.006
	_hills_far = _hill_poly(n, w, ground, 70.0, 40.0, 0)
	_hills_near = _hill_poly(n, w, ground, 34.0, 26.0, 500)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 7:
		_clouds.append(Vector3(rng.randf() * w, ground - rng.randf_range(110, 520), rng.randf_range(0.7, 1.5)))

func _hill_poly(n: FastNoiseLite, w: float, ground: float, base: float, amp: float, off: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2(-200, ground + 2))
	for i in 41:
		var x := -200.0 + (w + 400.0) * i / 40.0
		pts.append(Vector2(x, ground - base - n.get_noise_1d(x + off) * amp))
	pts.append(Vector2(w + 200, ground + 2))
	return pts

func _process(delta: float) -> void:
	_t += delta
	var vis := get_canvas_transform().affine_inverse() * get_viewport_rect().position
	if vis.y < world.surface_y * Tiles.TILE_SIZE:
		queue_redraw()

func _draw() -> void:
	if world == null:
		return
	var w := float(world.width * Tiles.TILE_SIZE)
	var ground := float(world.surface_y * Tiles.TILE_SIZE)
	var top := ground - 1600.0
	var cols := PackedColorArray([Color("3f7cc4"), Color("3f7cc4"), Color("ffe2b0"), Color("ffe2b0")])
	# two-stop vertical gradient: deep blue overhead -> warm haze at the horizon
	draw_polygon(PackedVector2Array([Vector2(-200, top), Vector2(w + 200, top), Vector2(w + 200, ground - 200), Vector2(-200, ground - 200)]),
		PackedColorArray([Color("3c74ba"), Color("3c74ba"), Color("8fc4ea"), Color("8fc4ea")]))
	draw_polygon(PackedVector2Array([Vector2(-200, ground - 200), Vector2(w + 200, ground - 200), Vector2(w + 200, ground + 2), Vector2(-200, ground + 2)]),
		PackedColorArray([Color("8fc4ea"), Color("8fc4ea"), cols[2], cols[3]]))
	# sun with soft halo
	var sun := Vector2(w * 0.78, ground - 300)
	for i in 6:
		draw_circle(sun, 60.0 - i * 9.0, Color(1.0, 0.95, 0.75, 0.06 + i * 0.03))
	draw_circle(sun, 16, Color("fff6d6"))
	# clouds drift slowly and wrap
	for c in _clouds:
		var x := fposmod(c.x + _t * 6.0 * c.z, w + 300) - 150
		_cloud(Vector2(x, c.y), c.z)
	draw_colored_polygon(_hills_far, Color("9fbfa8"))
	draw_colored_polygon(_hills_near, Color("6f9a5a"))

func _cloud(p: Vector2, s: float) -> void:
	var shade := Color(0.86, 0.9, 0.97, 0.9)
	var lit := Color(1, 1, 1, 0.95)
	for b in [[-22, 4, 13], [0, 0, 18], [22, 5, 12], [10, -10, 13], [-10, -6, 12]]:
		draw_circle(p + Vector2(b[0], b[1] + 3) * s, b[2] * s, shade)
	for b in [[-22, 2, 11], [0, -2, 16], [22, 3, 10], [10, -12, 11], [-10, -8, 10]]:
		draw_circle(p + Vector2(b[0], b[1]) * s, b[2] * s, lit)
