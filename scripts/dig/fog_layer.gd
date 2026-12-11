class_name FogLayer
extends Sprite2D
## Fog of war for undiscovered earth. One texel per tile, scaled up with linear filtering so fog edges
## are soft for free. Shallow ground is only lightly veiled; deeper unexplored earth gets a heavier haze
## in its stratum's own dark colour (Strata.fog_color), so the layers ahead stay readable.
## Digging reveals a radius around each opened cell and sets WorldData.FLAG_DISCOVERED.

const REVEAL_R := 5.0
const CLEAR_R := 2.5

var world: WorldData
var _img: Image
var _alpha: PackedFloat32Array
var _itex: ImageTexture
var _dirty := false

func setup(wd: WorldData) -> void:
	world = wd
	centered = false
	scale = Vector2.ONE * Tiles.TILE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	_alpha.resize(wd.width * wd.height)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for y in wd.height:
		for x in wd.width:
			_alpha[y * wd.width + x] = base_alpha(y - wd.surface_y) * rng.randf_range(0.9, 1.0)
	_reveal_initial()
	for y in wd.height:
		for x in wd.width:
			var c := Vector2i(x, y)
			if y < wd.surface_y + 3 and not (y >= wd.surface_y and wd.is_open(c)):
				wd.set_flag(c, WorldData.FLAG_DISCOVERED, true)
	_write_all()
	_itex = ImageTexture.create_from_image(_img)
	texture = _itex
	wd.tile_changed.connect(func(c: Vector2i):
		if wd.is_open(c):
			_reveal(c))

## The start-up reveal around every open underground cell, done as one distance field (two chamfer
## passes over the grid) instead of a stamp per open cell: same result, but cheap on a big world
## with many natural caves.
func _reveal_initial() -> void:
	var w := world.width
	var h := world.height
	var big := 1e6
	var d := PackedFloat32Array()
	d.resize(w * h)
	for y in h:
		for x in w:
			d[y * w + x] = 0.0 if (y >= world.surface_y and world.is_open(Vector2i(x, y))) else big
	var dg := sqrt(2.0)
	for y in h:
		for x in w:
			var i := y * w + x
			var v := d[i]
			if x > 0: v = minf(v, d[i - 1] + 1.0)
			if y > 0:
				v = minf(v, d[i - w] + 1.0)
				if x > 0: v = minf(v, d[i - w - 1] + dg)
				if x < w - 1: v = minf(v, d[i - w + 1] + dg)
			d[i] = v
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			var v := d[i]
			if x < w - 1: v = minf(v, d[i + 1] + 1.0)
			if y < h - 1:
				v = minf(v, d[i + w] + 1.0)
				if x < w - 1: v = minf(v, d[i + w + 1] + dg)
				if x > 0: v = minf(v, d[i + w - 1] + dg)
			d[i] = v
	var fl := world.flags
	for i in w * h:
		var dd := d[i]
		if dd > REVEAL_R:
			continue
		_alpha[i] *= clampf((dd - CLEAR_R) / (REVEAL_R - CLEAR_R), 0.0, 1.0)
		if dd < REVEAL_R - 1.0:
			fl[i] |= WorldData.FLAG_DISCOVERED
	world.flags = fl

## Fog opacity for never-seen earth at a depth (tiles below surface).
static func base_alpha(depth: int) -> float:
	if depth < 2:
		return 0.0
	return clampf(0.12 + (depth - 2) / 38.0 * 0.4, 0.12, 0.48)

func _reveal(c: Vector2i) -> void:
	var r := int(ceil(REVEAL_R))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p := c + Vector2i(dx, dy)
			if not world.in_bounds(p):
				continue
			var d := Vector2(dx, dy).length()
			if d > REVEAL_R:
				continue
			var i := world.idx(p)
			var k := clampf((d - CLEAR_R) / (REVEAL_R - CLEAR_R), 0.0, 1.0)
			var a := _alpha[i] * k
			if a < _alpha[i]:
				_alpha[i] = a
				_img.set_pixel(p.x, p.y, _fog_col(p.y, a))
				_dirty = true
			if d < REVEAL_R - 1.0:
				world.set_flag(p, WorldData.FLAG_DISCOVERED, true)

## Thin the fog over rows y0..y1 (inclusive) to `k` of what it is (lanterns lighting a whole layer).
func thin_rows(y0: int, y1: int, k: float) -> void:
	for y in range(maxi(y0, 0), mini(y1 + 1, world.height)):
		for x in world.width:
			var i := y * world.width + x
			var a := _alpha[i] * k
			if a < _alpha[i]:
				_alpha[i] = a
				_img.set_pixel(x, y, _fog_col(y, a))
	_dirty = true

func _fog_col(row: int, a: float) -> Color:
	var c := Strata.fog_color(float(row - world.surface_y))
	c.a = a
	return c

func _write_all() -> void:
	for y in world.height:
		for x in world.width:
			_img.set_pixel(x, y, _fog_col(y, _alpha[y * world.width + x]))

func _process(_d: float) -> void:
	if _dirty and _itex != null:
		_dirty = false
		_itex.update(_img)

func is_revealed(c: Vector2i) -> bool:
	return world.in_bounds(c) and _alpha[world.idx(c)] < 0.3
