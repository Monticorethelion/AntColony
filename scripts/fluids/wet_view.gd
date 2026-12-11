class_name FluidWetView
extends Node2D
## Darkens soil and walls that are damp or soaked (FluidSim.wet), with a glossy film on
## wet floors. Wetness changes slowly, so this redraws only every few frames or when
## the camera moves. Place it above the terrain and below the water.

var world: WorldData
var sim: FluidSim
var _count := 0
var _last_xf := Transform2D()

const WET := Color(0.03, 0.02, 0.03)

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

func _process(_d: float) -> void:
	_count += 1
	var xf := get_canvas_transform()
	if _count >= 12 or xf != _last_xf:
		_count = 0
		_last_xf = xf
		queue_redraw()

func _draw() -> void:
	if world == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	var w := world.width
	var tiles := world.tiles
	var water := world.water
	var wet := sim.wet
	var inv := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var tl := WorldData.pos_to_cell(inv * vr.position)
	var br := WorldData.pos_to_cell(inv * vr.end)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for y in range(maxi(tl.y - 1, 1), mini(br.y + 2, world.height)):
		for x in range(maxi(tl.x - 1, 0), mini(br.x + 2, w)):
			var i := y * w + x
			var wv := wet[i]
			if wv <= 0.03 or tiles[i] == Tiles.AIR:
				continue
			wv = minf(wv, 1.0)
			var c := Color(WET, wv * 0.62)
			_quad(pts, cols, idx, Rect2(x * ts, y * ts, ts, ts), c)
			# glossy film on wet floors facing open air
			if wv > 0.3 and tiles[i - w] == Tiles.AIR and water[i - w] < 0.3:
				_quad(pts, cols, idx, Rect2(x * ts, y * ts, ts, 1.5), Color(0.75, 0.85, 0.95, (wv - 0.3) * 0.35))
	if not idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)

static func _quad(pts: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array, r: Rect2, c: Color) -> void:
	var k := pts.size()
	pts.append(r.position)
	pts.append(Vector2(r.end.x, r.position.y))
	pts.append(r.end)
	pts.append(Vector2(r.position.x, r.end.y))
	for _j in 4:
		cols.append(c)
	idx.append_array([k, k + 1, k + 2, k, k + 2, k + 3])
