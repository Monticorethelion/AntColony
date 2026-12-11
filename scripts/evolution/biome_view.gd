class_name BiomeView
extends Node2D
## Biome-aware terrain renderer. The ground is a single GPU quad (biome_terrain.gdshader) fed by three
## small data textures (tile ids, smoothed biome weights, glow lightmap) - a dig only rewrites one texel.
## On top: BiomeDecor (roots, nectar pools, stalactites, fossils, surface plants; chunk-cached) and
## BiomeLife (spores, drips, motes - only around the camera). Behind: a sky layer.

const SHADER := preload("res://scripts/evolution/biome_terrain.gdshader")
const GLOW_TILES := {Tiles.ORE_AMBER: [Color(1.0, 0.5, 0.12), 4.5, 0.16], Tiles.FUNGUS: [Color(0.6, 0.85, 0.3), 2.5, 0.14],
	Tiles.ORE_SUGAR: [Color(1.0, 0.9, 0.6), 2.0, 0.07]}

var world: WorldData
var decor: BiomeDecor
var life: BiomeLife
var _quad: Node2D
var _mat: ShaderMaterial
var _cells_img: Image
var _cells_tex: ImageTexture
var _light_img: Image
var _light_tex: ImageTexture
var _cells_dirty := false
var _light_dirty: Array[Vector2i] = []

func setup(wd: WorldData) -> void:
	world = wd
	for ch in get_children():
		ch.queue_free()
	var sky := SkyLayer.new()
	sky.world = wd
	add_child(sky)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_cells_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		for x in wd.width:
			_cells_img.set_pixel(x, y, Color8(wd.tiles[y * wd.width + x], 0, 0, 255))
	_cells_tex = ImageTexture.create_from_image(_cells_img)
	_light_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	_rebuild_light(Rect2i(0, 0, wd.width, wd.height))
	_light_tex = ImageTexture.create_from_image(_light_img)
	_mat.set_shader_parameter("cells", _cells_tex)
	_mat.set_shader_parameter("bw", ImageTexture.create_from_image(_blend_image(wd)))
	_mat.set_shader_parameter("lightmap", _light_tex)
	_mat.set_shader_parameter("pal", ImageTexture.create_from_image(_palette_image()))
	_mat.set_shader_parameter("noise", ImageTexture.create_from_image(_noise_image()))
	_mat.set_shader_parameter("grid", Vector2(wd.width, wd.height))
	_mat.set_shader_parameter("surface_y", float(wd.surface_y))
	_quad = Quad.new()
	_quad.size = Vector2(wd.width, wd.height) * Tiles.TILE_SIZE
	_quad.top = (wd.surface_y - 1) * Tiles.TILE_SIZE
	_quad.material = _mat
	add_child(_quad)
	decor = BiomeDecor.new()
	add_child(decor)
	decor.setup(wd)
	life = BiomeLife.new()
	add_child(life)
	life.setup(wd)
	wd.tile_changed.connect(_on_tile_changed)
	wd.tile_dug.connect(func(_c: Vector2i, old: int):
		if GLOW_TILES.has(old):
			_light_dirty.append(_c))

func _on_tile_changed(c: Vector2i) -> void:
	_cells_img.set_pixel(c.x, c.y, Color8(world.get_tile(c), 0, 0, 255))
	_cells_dirty = true

func _process(_dt: float) -> void:
	if _cells_dirty:
		_cells_dirty = false
		_cells_tex.update(_cells_img)
	if not _light_dirty.is_empty():
		# only the neighbourhood of a dug glow tile changes
		var r := Rect2i(_light_dirty[0], Vector2i.ONE)
		for c in _light_dirty:
			r = r.expand(c)
		_light_dirty.clear()
		_rebuild_light(r.grow(6).intersection(Rect2i(0, 0, world.width, world.height)))
		_light_tex.update(_light_img)

## Glow lightmap: amber, fungus mats, sugar and nectar pools light the cells around them.
## Recomputes the cells inside `area` from every source that can reach it.
func _rebuild_light(area: Rect2i) -> void:
	var w := world.width
	var h := world.height
	var acc := PackedColorArray()
	acc.resize(w * h)
	acc.fill(Color(0, 0, 0))
	var sources: Array = []
	var src_area := area.grow(6)
	for y in range(maxi(world.surface_y, src_area.position.y), mini(h, src_area.end.y)):
		for x in range(maxi(0, src_area.position.x), mini(w, src_area.end.x)):
			var t := world.tiles[y * w + x]
			if GLOW_TILES.has(t):
				# only exposed or near-surface glow counts fully; buried tiles glow faintly
				var g: Array = GLOW_TILES[t]
				var exposed := world.is_open(Vector2i(x, y - 1)) or world.is_open(Vector2i(x, y + 1)) or world.is_open(Vector2i(x - 1, y)) or world.is_open(Vector2i(x + 1, y))
				sources.append([Vector2i(x, y), g[0], g[1], g[2] * (1.0 if exposed else 0.45)])
	for b in Biomes.all():
		for d in b.decor:
			if d["kind"] == "pool" and world.is_open(d["cell"]) and src_area.has_point(d["cell"]):
				sources.append([d["cell"], Color(1.0, 0.75, 0.3), 4.0, 0.55])
	for s in sources:
		var c: Vector2i = s[0]
		var r: float = s[2]
		var ri := int(ceil(r))
		for dy in range(-ri, ri + 1):
			var yy := c.y + dy
			if yy < 0 or yy >= h:
				continue
			for dx in range(-ri, ri + 1):
				var xx := c.x + dx
				if xx < 0 or xx >= w:
					continue
				var d := sqrt(float(dx * dx + dy * dy)) / r
				if d >= 1.0:
					continue
				var k: float = (1.0 - d) * (1.0 - d) * s[3]
				acc[yy * w + xx] += s[1] * k
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var a: Color = acc[y * w + x]
			# soft tone-map so clusters of glowing tiles saturate gracefully instead of blowing out
			_light_img.set_pixel(x, y, Color(1.0 - exp(-a.r), 1.0 - exp(-a.g), 1.0 - exp(-a.b), 1.0))

static func _blend_image(wd: WorldData) -> Image:
	var img := Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		for x in wd.width:
			var v := Biomes.weights_at(Vector2i(x, y))
			img.set_pixel(x, y, Color(v.x, v.y, v.z, 1.0))
	return img

static func _palette_image() -> Image:
	var bl := Biomes.all()
	var img := Image.create(16, maxi(3, bl.size()), false, Image.FORMAT_RGBA8)
	for bi in img.get_height():
		var b: Biome = bl[mini(bi, bl.size() - 1)]
		for t in 12:
			img.set_pixel(t, bi, b.tile_color(t))
		img.set_pixel(14, bi, Color(b.exposure, 0, 0, 1))
		img.set_pixel(15, bi, b.wall)
	return img

## R: smooth seamless simplex noise (features ~16 texels), G: white per-texel grain.
static func _noise_image() -> Image:
	var fn := FastNoiseLite.new()
	fn.seed = 77
	fn.frequency = 0.06
	fn.fractal_octaves = 2
	var smooth := fn.get_seamless_image(256, 256)
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for y in 256:
		for x in 256:
			img.set_pixel(x, y, Color(smooth.get_pixel(x, y).r, rng.randf(), 0, 1))
	return img

static func hash01(x: int, y: int, k := 0) -> float:
	var hh := (x * 73856093) ^ (y * 19349663) ^ (k * 83492791)
	hh = (hh ^ (hh >> 13)) * 1274126177
	return float((hh >> 8) & 0xffff) / 65535.0

## The terrain quad (drawn once; the shader does the rest every frame on the GPU).
class Quad extends Node2D:
	var size := Vector2.ZERO
	var top := 0.0

	func _draw() -> void:
		draw_rect(Rect2(0, top, size.x, size.y - top), Color.WHITE)

## Sky gradient with layered hills, drawn once.
class SkyLayer extends Node2D:
	var world: WorldData

	func _ready() -> void:
		z_index = -1

	func _draw() -> void:
		var w := world.width * Tiles.TILE_SIZE
		var top := -1200.0
		var bottom := float(world.surface_y * Tiles.TILE_SIZE) + 6.0
		var cols := PackedColorArray([Color("3f74b8"), Color("3f74b8"), Color("cde6ee"), Color("cde6ee")])
		draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]), cols)
		draw_circle(Vector2(w * 0.8, bottom - 110), 22, Color(1, 0.97, 0.85, 0.9))
		draw_circle(Vector2(w * 0.8, bottom - 110), 34, Color(1, 0.97, 0.85, 0.15))
		for layer in 3:
			var pts := PackedVector2Array()
			var base_y := bottom - 8.0 + layer * 7.0
			pts.append(Vector2(0, bottom))
			for i in 33:
				var x := w * i / 32.0
				pts.append(Vector2(x, minf(bottom - 3.0, base_y - 34.0 + layer * 6.0 - sin(i * 0.7 + layer * 2.0) * 9.0 - sin(i * 0.29 + layer) * 14.0)))
			pts.append(Vector2(w, bottom))
			draw_colored_polygon(pts, [Color("9cbfa8"), Color("7fa86a"), Color("5f8f48")][layer])
