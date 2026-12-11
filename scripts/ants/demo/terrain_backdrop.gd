class_name AntsTerrainBackdrop
extends Sprite2D
## Demo-only terrain renderer for the ants showcase: the world grid is uploaded as a tiny texture
## (1 texel per cell) and terrain_backdrop.gdshader paints soil grain, rounded tunnel edges, lit
## lips, tunnel back-walls, sky and grass on the GPU. Updates one texel when a tile changes.

var world: WorldData
var _img: Image
var _tex: ImageTexture

func setup(wd: WorldData) -> void:
	world = wd
	_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		for x in wd.width:
			_write_cell(Vector2i(x, y))
	_tex = ImageTexture.create_from_image(_img)
	texture = _tex
	centered = false
	scale = Vector2.ONE * Tiles.TILE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var m := ShaderMaterial.new()
	m.shader = preload("res://scripts/ants/demo/terrain_backdrop.gdshader")
	var cols: Array[Vector4] = []
	for t in 12:
		var c: Color = Tiles.BASE_COLOR.get(t, Color.MAGENTA)
		cols.append(Vector4(c.r, c.g, c.b, 1.0))
	m.set_shader_parameter("tile_col", cols)
	m.set_shader_parameter("surface_y", float(wd.surface_y))
	m.set_shader_parameter("grid", _tex)
	material = m
	wd.tile_changed.connect(_on_changed)
	# sky above the grid, painted by the same shader (cell-space coordinates, y < 0)
	var sky := Polygon2D.new()
	sky.polygon = PackedVector2Array([Vector2(-40, -120), Vector2(wd.width + 40, -120), Vector2(wd.width + 40, 0.5), Vector2(-40, 0.5)])
	sky.use_parent_material = true
	add_child(sky)

func _write_cell(c: Vector2i) -> void:
	var t := world.get_tile(c)
	_img.set_pixel(c.x, c.y, Color8(t, 255 if t == Tiles.AIR else 0, 0, 255))

func _on_changed(c: Vector2i) -> void:
	_write_cell(c)
	_tex.update(_img)
