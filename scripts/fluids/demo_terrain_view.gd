class_name FluidTerrainView
extends Node2D
## Simple cached terrain renderer used by the fluids demo (the dig piece owns the real one).
## Redraws only when a tile changes. Open cells exposed to the sky are left transparent
## so FluidSkyView shows through.

var world: WorldData

func setup(wd: WorldData) -> void:
	world = wd
	world.tile_changed.connect(func(_c): queue_redraw())
	queue_redraw()

static func _hash(x: int, y: int) -> float:
	var h := (x * 374761393 + y * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h % 1000) / 1000.0

func _draw() -> void:
	if world == null:
		return
	var ts := Tiles.TILE_SIZE
	var w := world.width
	for x in w:
		var sky := true
		for y in world.height:
			var t := world.get_tile(Vector2i(x, y))
			var r := Rect2(x * ts, y * ts, ts, ts)
			var depth := float(y - world.surface_y)
			if t == Tiles.AIR:
				if sky and _is_sky(x, y):
					continue
				# tunnel back wall, darker with depth, faint texture
				var c := Color("2a1d14").darkened(clampf(depth / 120.0, 0.0, 0.5))
				c = c.lightened(_hash(x, y) * 0.05)
				draw_rect(r, c)
				continue
			sky = false
			var col: Color = Tiles.BASE_COLOR.get(t, Color.MAGENTA)
			col = col.darkened(clampf(depth / 300.0, 0.0, 0.45))
			col = col.lightened((_hash(x, y) - 0.5) * 0.12)
			draw_rect(r, col)
			# speckles
			if _hash(y, x) > 0.6:
				var p := Vector2(x * ts + 2 + _hash(x + 7, y) * (ts - 4), y * ts + 2 + _hash(x, y + 7) * (ts - 4))
				draw_rect(Rect2(p, Vector2(2, 2)), col.darkened(0.25))
			if t == Tiles.BUILT_WALL:
				_draw_wall(r)
			# edge shading where solid meets open space
			if world.is_open(Vector2i(x, y - 1)):
				draw_rect(Rect2(r.position, Vector2(ts, 2)), col.lightened(0.18))
				if y <= world.surface_y + 4 and _column_open_above(x, y):
					# grass lip on the surface
					draw_rect(Rect2(r.position + Vector2(0, -1), Vector2(ts, 3)), Color("4f7a2c"))
					draw_rect(Rect2(r.position + Vector2(_hash(x, 3) * 8, -3), Vector2(2, 3)), Color("5e8f35"))
			if world.is_open(Vector2i(x, y + 1)):
				draw_rect(Rect2(r.position + Vector2(0, ts - 2), Vector2(ts, 2)), col.darkened(0.3))
			if world.is_open(Vector2i(x - 1, y)):
				draw_rect(Rect2(r.position, Vector2(2, ts)), col.darkened(0.15))
			if world.is_open(Vector2i(x + 1, y)):
				draw_rect(Rect2(r.position + Vector2(ts - 2, 0), Vector2(2, ts)), col.darkened(0.15))

## Open cells under the open sky are sky, except shafts going down below the ground
## level of the neighbouring columns.
func _is_sky(x: int, y: int) -> bool:
	return y < mini(_ground(x - 1), mini(_ground(x), _ground(x + 1)))

func _ground(x: int) -> int:
	var y := 0
	while y < world.height and world.is_open(Vector2i(x, y)):
		y += 1
	return y

func _column_open_above(x: int, y: int) -> bool:
	for yy in range(0, y):
		if not world.is_open(Vector2i(x, yy)):
			return false
	return true

## Player-built seal: plank courses with dark seams and pegs.
func _draw_wall(r: Rect2) -> void:
	var ts := r.size.x
	draw_rect(r, Color("9a7048"))
	draw_rect(Rect2(r.position + Vector2(0, ts * 0.5 - 1), Vector2(ts, 2)), Color("5e4128"))
	draw_rect(Rect2(r.position + Vector2(ts * 0.3, 0), Vector2(1.5, ts * 0.5)), Color("5e4128"))
	draw_rect(Rect2(r.position + Vector2(ts * 0.75, ts * 0.5), Vector2(1.5, ts * 0.5)), Color("5e4128"))
	draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(ts - 2, 1.5)), Color("c49a68"))
	draw_rect(r, Color("4a321e"), false, 1.0)
