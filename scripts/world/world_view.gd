class_name WorldView
extends Node2D
## Baseline terrain renderer. Draws visible tiles with simple shading.
## The digging piece is expected to replace/upgrade this.

var world: WorldData

func setup(wd: WorldData) -> void:
	world = wd
	world.tile_changed.connect(func(_c): queue_redraw())
	world.tile_damaged.connect(func(_c, _f): queue_redraw())
	queue_redraw()

func _process(_d: float) -> void:
	queue_redraw() # cheap enough at this size; upgrade to chunked caching later

func _draw() -> void:
	if world == null:
		return
	var ts := Tiles.TILE_SIZE
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var tl := WorldData.pos_to_cell(xf * vr.position) - Vector2i.ONE
	var br := WorldData.pos_to_cell(xf * vr.end) + Vector2i.ONE
	# sky
	draw_rect(Rect2(0, -2000, world.width * ts, 2000 + world.surface_y * ts), Color("8ec5e8"))
	for y in range(maxi(tl.y, 0), mini(br.y, world.height)):
		for x in range(maxi(tl.x, 0), mini(br.x, world.width)):
			var c := Vector2i(x, y)
			var t := world.get_tile(c)
			var r := Rect2(x * ts, y * ts, ts, ts)
			if t == Tiles.AIR:
				if y >= world.surface_y:
					draw_rect(r, Color("1e140d"))
			else:
				var col: Color = Tiles.BASE_COLOR[t]
				col = col.darkened(clampf((y - world.surface_y) / 400.0, 0.0, 0.5))
				draw_rect(r, col)
			var wv := world.water[world.idx(c)]
			if wv > 0.01:
				var h := clampf(wv, 0.0, 1.0) * ts
				draw_rect(Rect2(x * ts, y * ts + ts - h, ts, h), Color(0.2, 0.45, 0.9, 0.7))
