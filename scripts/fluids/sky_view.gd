class_name FluidSkyView
extends Node2D
## Sky behind the terrain: gradient that greys over as a storm builds, drifting clouds,
## distant hills and lightning. Cheap: a few dozen primitives per frame.

var world: WorldData
var weather: FluidWeather
var _t := 0.0
var _bolt := PackedVector2Array()
var _bolt_life := 0.0
var _rng := RandomNumberGenerator.new()

const CLEAR_TOP := Color("4f8fd0")
const CLEAR_LOW := Color("a9d6f0")
const STORM_TOP := Color("232a35")
const STORM_LOW := Color("5a6470")

func setup(wd: WorldData, wx: FluidWeather) -> void:
	world = wd
	weather = wx
	weather.lightning.connect(_on_lightning)
	_rng.seed = 7

var _pace := RedrawPace.new()

func _process(delta: float) -> void:
	_t += delta
	_bolt_life = maxf(0.0, _bolt_life - delta)
	if world == null or not RedrawPace.on_screen(self, Rect2(0, -900.0, world.width * Tiles.TILE_SIZE, 900.0 + (world.surface_y + 5) * Tiles.TILE_SIZE)):
		return
	if _pace.due(_bolt_life > 0.0 or (weather != null and (weather.flash > 0.0 or weather.cloud > 0.05))):
		queue_redraw()

func _on_lightning(_s: float) -> void:
	var ts := Tiles.TILE_SIZE
	var x := _rng.randf_range(4, world.width - 4) * ts
	var p := Vector2(x, -260)
	_bolt = PackedVector2Array([p])
	while p.y < world.surface_y * ts - 30:
		p += Vector2(_rng.randf_range(-18, 18), _rng.randf_range(14, 30))
		_bolt.append(p)
	_bolt_life = 0.25

func _draw() -> void:
	if world == null:
		return
	var ts := Tiles.TILE_SIZE
	var w := world.width * ts
	var c := weather.cloud if weather else 0.0
	var f := weather.flash if weather and GameSettings.motion else 0.0
	var top := CLEAR_TOP.lerp(STORM_TOP, c).lerp(Color("d8e2f0"), f * 0.6)
	var low := CLEAR_LOW.lerp(STORM_LOW, c).lerp(Color("eef2ff"), f * 0.6)
	var y0 := -900.0
	var y1 := (world.surface_y + 5) * ts
	draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(w, y0), Vector2(w, y1), Vector2(0, y1)]),
		PackedColorArray([top, top, low, low]))
	# distant hills
	var hill := Color("6f9a6a").lerp(Color("3c4a44"), c)
	var pts := PackedVector2Array()
	pts.append(Vector2(0, y1))
	for i in 25:
		var x := w * i / 24.0
		pts.append(Vector2(x, world.surface_y * ts - 26 - 16 * sin(i * 0.9) - 10 * sin(i * 2.3 + 1.0)))
	pts.append(Vector2(w, y1))
	draw_colored_polygon(pts, hill)
	# clouds: puffs drift with the wind; denser and darker as the storm builds
	var n := 4 + int(c * 7)
	for i in n:
		var speed := 8.0 + i * 3.0
		var cx := fposmod(i * 173.0 + _t * speed, w + 300.0) - 150.0
		var cy := -60.0 - (i % 4) * 40.0 + world.surface_y * ts * 0.1
		var col := Color(0.95, 0.96, 1.0).lerp(Color(0.25, 0.28, 0.33), c).lerp(Color.WHITE, f * 0.5)
		col.a = 0.55 + 0.4 * c
		for k in 5:
			var off := Vector2((k - 2) * 26.0, -absf(k - 2) * -8.0 - (12.0 if k == 2 else 0.0))
			draw_circle(Vector2(cx, cy) + off, 30.0 - absf(k - 2) * 5.0, col)
		# soft underside
		draw_circle(Vector2(cx, cy + 14), 34.0, Color(col.r * 0.85, col.g * 0.85, col.b * 0.9, col.a * 0.5))
	if _bolt_life > 0.0 and _bolt.size() > 1:
		var a := _bolt_life / 0.25
		draw_polyline(_bolt, Color(0.8, 0.85, 1.0, 0.35 * a), 7.0)
		draw_polyline(_bolt, Color(1, 1, 1, a), 2.0)
