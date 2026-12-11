class_name BiomeView
extends Node2D
## Terrain renderer that paints each biome with its own palette and texture details.
## Chunked: each band of CHUNK_ROWS rows is its own CanvasItem that only re-records its draw list when a
## tile inside it changes, so steady-state cost is just replaying cached commands (and offscreen chunks cull).

const CHUNK_ROWS := 16

var world: WorldData
var _chunks: Array[Chunk] = []

func setup(wd: WorldData) -> void:
	world = wd
	for c in _chunks:
		c.queue_free()
	_chunks.clear()
	var sky := SkyLayer.new()
	sky.world = wd
	add_child(sky)
	for y0 in range(0, wd.height, CHUNK_ROWS):
		var ch := Chunk.new()
		ch.world = wd
		ch.y0 = y0
		ch.y1 = mini(y0 + CHUNK_ROWS, wd.height)
		add_child(ch)
		_chunks.append(ch)
	wd.tile_changed.connect(_on_tile_changed)

func _on_tile_changed(c: Vector2i) -> void:
	# a change also alters edge shading of neighbours, which may sit in the next chunk
	for dy in [-1, 0, 1]:
		var i: int = (c.y + int(dy)) / CHUNK_ROWS
		if i >= 0 and i < _chunks.size():
			_chunks[i].queue_redraw()

static func hash01(x: int, y: int, k := 0) -> float:
	var h := (x * 73856093) ^ (y * 19349663) ^ (k * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float((h >> 8) & 0xffff) / 65535.0

static func tile_color(wd: WorldData, b: Biome, t: int, y: int) -> Color:
	var col: Color = b.tile_color(t) if b != null else Tiles.BASE_COLOR.get(t, Color.MAGENTA)
	return col.darkened(clampf((y - wd.surface_y) / 360.0, 0.0, 0.45))

class Chunk extends Node2D:
	var world: WorldData
	var y0 := 0
	var y1 := 0

	func _draw() -> void:
		var ts := Tiles.TILE_SIZE
		for y in range(y0, y1):
			if y < world.surface_y - 1:
				continue
			var b := Biomes.at_row(world, y)
			var air := (b.air_color if b != null else Color("1e140d")).darkened(clampf((y - world.surface_y) / 300.0, 0.0, 0.4))
			for x in world.width:
				var c := Vector2i(x, y)
				var t := world.get_tile(c)
				var r := Rect2(x * ts, y * ts, ts, ts)
				var h := BiomeView.hash01(x, y)
				if t == Tiles.AIR:
					if y < world.surface_y:
						continue
					_air(c, r, air, h)
				else:
					_solid(c, r, t, b, h)

	func _air(c: Vector2i, r: Rect2, air: Color, h: float) -> void:
		var ts := float(Tiles.TILE_SIZE)
		draw_rect(r, air.lightened(h * 0.04))
		# ambient occlusion: darken the air strip that touches each solid neighbour
		var sh := Color(0, 0, 0, 0.28)
		if world.is_solid(c + Vector2i(0, -1)):
			draw_rect(Rect2(r.position, Vector2(ts, 3)), sh)
		if world.is_solid(c + Vector2i(-1, 0)):
			draw_rect(Rect2(r.position, Vector2(2, ts)), sh)
		if world.is_solid(c + Vector2i(1, 0)):
			draw_rect(Rect2(r.position + Vector2(ts - 2, 0), Vector2(2, ts)), sh)
		if h > 0.86:
			draw_rect(Rect2(r.position + Vector2(h * 7.0, 5), Vector2(2, 1)), Color(1, 1, 1, 0.04))

	func _solid(c: Vector2i, r: Rect2, t: int, b: Biome, h: float) -> void:
		var ts := float(Tiles.TILE_SIZE)
		var y := c.y
		var base := BiomeView.tile_color(world, b, t, y)
		var ground := BiomeView.tile_color(world, b, Tiles.SOIL if (b == null or b.id != "rustvein") else Tiles.CLAY, y)
		var p := r.position
		match t:
			Tiles.ORE_SUGAR:
				draw_rect(r, ground.darkened(0.05))
				var k := Color(0.96, 0.94, 0.86).darkened(clampf((y - world.surface_y) / 500.0, 0.0, 0.3))
				_crystal(p + Vector2(3 + h * 2, 7), 3.5, k)
				_crystal(p + Vector2(8, 4 + h * 3), 2.6, k.darkened(0.08))
				draw_rect(Rect2(p + Vector2(2 + h * 6, 2), Vector2(1, 1)), Color(1, 1, 1, 0.9))
			Tiles.ORE_IRON:
				# dark iron-stone with a rust rim, big steel nuggets and a bright glint: reads as a vein
				draw_rect(r, Color("3a2622").darkened(clampf((y - world.surface_y) / 500.0, 0.0, 0.3)))
				draw_rect(Rect2(p, Vector2(ts, ts)), Color(0.9, 0.42, 0.16, 0.35), false, 1.0)
				var n1 := PackedVector2Array([p + Vector2(1, 7), p + Vector2(2.5 + h * 2, 1.5), p + Vector2(8.5, 1.5), p + Vector2(9, 6.5), p + Vector2(4, 9)])
				draw_colored_polygon(n1, Color("9aa4b4"))
				draw_colored_polygon(PackedVector2Array([n1[1], n1[2], p + Vector2(5.5, 5)]), Color("d8e0ea"))
				var n2 := PackedVector2Array([p + Vector2(6, 10.5), p + Vector2(8, 7), p + Vector2(11.5, 7.5), p + Vector2(11, 11.5)])
				draw_colored_polygon(n2, Color("7b8494"))
				draw_rect(Rect2(p + Vector2(4 + h * 2, 2.5), Vector2(1.5, 1.5)), Color(1, 1, 1))
				draw_rect(Rect2(p + Vector2(1, 9.5), Vector2(3, 2)), Color("e0702e"))
			Tiles.ORE_AMBER:
				draw_rect(r, base.darkened(0.55))
				draw_circle(p + Vector2(6, 6.5), 3.8, Color("e08a1c"))
				draw_circle(p + Vector2(5, 5.3), 1.3, Color(1, 0.92, 0.6, 0.9))
			Tiles.ROOT:
				draw_rect(r, ground)
				var cx := 6.0 + (h - 0.5) * 2.0
				draw_rect(Rect2(p + Vector2(cx - 3.5, 0), Vector2(7, ts)), base)
				draw_line(p + Vector2(cx - 1.5, 0), p + Vector2(cx - 0.5, ts), base.lightened(0.25), 1.0)
				draw_line(p + Vector2(cx + 2, 0), p + Vector2(cx + 1.2, ts), base.darkened(0.3), 1.0)
				if h > 0.7:
					draw_line(p + Vector2(cx + 3, 6), p + Vector2(ts, 6 + h * 5), base.darkened(0.1), 1.0)
			Tiles.FUNGUS:
				draw_rect(r, base)
				draw_line(p + Vector2(0, 3 + h * 4), p + Vector2(ts, 5 + h * 2), Color(0.95, 0.95, 0.85, 0.35), 1.0)
				draw_line(p + Vector2(4 + h * 4, 0), p + Vector2(3, ts), Color(0.95, 0.95, 0.85, 0.25), 1.0)
				draw_rect(Rect2(p + Vector2(2 + h * 7, 8), Vector2(2, 2)), Color(0.85, 0.9, 0.55, 0.7))
			_:
				draw_rect(r, base * Color(0.93 + h * 0.12, 0.93 + h * 0.12, 0.93 + h * 0.12))
				match t:
					Tiles.SOIL:
						if h > 0.6:
							draw_rect(Rect2(p + Vector2(h * 9, 3 + h * 5), Vector2(2, 2)), base.darkened(0.3))
						if h < 0.25:
							draw_rect(Rect2(p + Vector2(2 + h * 20, 8), Vector2(1, 1)), base.lightened(0.25))
					Tiles.CLAY:
						var sy := 3.0 + floorf(h * 3.0) * 3.0
						draw_line(p + Vector2(0, sy), p + Vector2(ts, sy + 0.5), base.lightened(0.12), 1.0)
					Tiles.ROCK, Tiles.GRANITE:
						draw_line(p + Vector2(2 + h * 4, 2), p + Vector2(6 + h * 3, 9), base.darkened(0.3), 1.0)
						draw_rect(Rect2(p + Vector2(1, 1), Vector2(4, 1)), base.lightened(0.15))
		# exposed edges: sunlit lip on top faces, shadow under overhangs
		if world.is_open(c + Vector2i(0, -1)):
			draw_rect(Rect2(p, Vector2(ts, 2)), Color(1, 0.95, 0.85, 0.16))
		if world.is_open(c + Vector2i(0, 1)):
			draw_rect(Rect2(p + Vector2(0, ts - 2), Vector2(ts, 2)), Color(0, 0, 0, 0.3))
		if world.is_open(c + Vector2i(-1, 0)):
			draw_rect(Rect2(p, Vector2(1, ts)), Color(0, 0, 0, 0.18))
		if world.is_open(c + Vector2i(1, 0)):
			draw_rect(Rect2(p + Vector2(ts - 1, 0), Vector2(1, ts)), Color(0, 0, 0, 0.18))
		# grass on the surface
		if y == world.surface_y and world.is_open(c + Vector2i(0, -1)):
			var g := Color("5d8a3a")
			draw_rect(Rect2(p + Vector2(0, -2), Vector2(ts, 3)), g)
			for k in 3:
				var bx := 1.5 + k * 4.0 + BiomeView.hash01(c.x, k) * 2.0
				draw_line(p + Vector2(bx, 0), p + Vector2(bx + (BiomeView.hash01(k, c.x) - 0.5) * 3.0, -4 - BiomeView.hash01(c.x, k, 3) * 4.0), g.lightened(0.1 * k), 1.0)

	func _crystal(c: Vector2, s: float, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.7, 0), c + Vector2(0, s * 0.8), c + Vector2(-s * 0.7, 0)]), col)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.7, 0), c + Vector2(0, 0)]), Color(1, 1, 1, 0.6))

## SkyLayer gradient with distant hills, drawn once.
class SkyLayer extends Node2D:
	var world: WorldData

	func _ready() -> void:
		z_index = -1

	func _draw() -> void:
		var w := world.width * Tiles.TILE_SIZE
		var top := -1200.0
		var bottom := float(world.surface_y * Tiles.TILE_SIZE)
		var cols := PackedColorArray([Color("4f86c6"), Color("4f86c6"), Color("bfe0f0"), Color("bfe0f0")])
		draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]), cols)
		for layer in 2:
			var pts := PackedVector2Array()
			var base_y := bottom - 10.0 + layer * 6.0
			pts.append(Vector2(0, bottom))
			for i in 25:
				var x := w * i / 24.0
				pts.append(Vector2(x, base_y - 22.0 - layer * -8.0 - sin(i * 0.9 + layer * 2.0) * 10.0 - sin(i * 0.37) * 14.0))
			pts.append(Vector2(w, bottom))
			draw_colored_polygon(pts, Color("7fa86a") if layer == 0 else Color("6a9456"))
