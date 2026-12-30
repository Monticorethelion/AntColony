class_name FogLayer
extends Sprite2D
## Fog of war for undiscovered earth. One texel per tile, scaled up with linear filtering so fog edges
## are soft for free. Shallow ground is only lightly veiled; deeper unexplored earth gets a heavier haze
## in its stratum's own dark colour (Strata.fog_color), so the layers ahead stay readable.
## Digging reveals a radius around each opened cell and sets WorldData.FLAG_DISCOVERED.
##
## Stored as horizontal strips of ROWS rows (one small texture each, with a 1-row apron above and below
## so linear filtering is seamless across strips): a dig re-uploads only the strip(s) it touched, and a
## world that grows downward (WorldData.grown, a streamed deep world) just adds strips.

const REVEAL_R := 5.0
const CLEAR_R := 2.5
const ROWS := 64

var world: WorldData
var _alpha: PackedFloat32Array
var _strips: Array[Dictionary] = []   ## {img: Image, tex: ImageTexture, spr: Sprite2D, dirty: bool}
var _rng := RandomNumberGenerator.new()
## Compatibility with callers that poke the old single-image fog (the economy demo): every reveal
## already marks its strip, so setting this just asks for all strips to be re-uploaded.
var _dirty: bool:
	set(v):
		if v:
			for st in _strips:
				st.dirty = true
	get:
		return false

func setup(wd: WorldData) -> void:
	world = wd
	centered = false
	scale = Vector2.ONE * Tiles.TILE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_rng.seed = 31
	_alpha.resize(wd.width * wd.height)
	_init_alpha(0, wd.height)
	_reveal_initial(0, wd.height)
	for y in mini(wd.surface_y + 3, wd.height):
		for x in wd.width:
			var c := Vector2i(x, y)
			if y < wd.surface_y + 3 and not (y >= wd.surface_y and wd.is_open(c)):
				wd.set_flag(c, WorldData.FLAG_DISCOVERED, true)
	_add_strips()
	wd.tile_changed.connect(func(c: Vector2i):
		if wd.is_open(c):
			_reveal(c))
	wd.grown.connect(_on_grown)

func _init_alpha(y0: int, y1: int) -> void:
	for y in range(y0, y1):
		var a := base_alpha(y - world.surface_y)
		for x in world.width:
			_alpha[y * world.width + x] = a * _rng.randf_range(0.9, 1.0)

## New rows at the bottom: their haze now; the reveal round their natural caves and the strip painting
## are queued and done a piece per frame (new rows are generated well below the dig, so nobody sees
## them for a while, and a growth never costs one long frame).
var _queue: Array[Callable] = []

func _on_grown(old_h: int) -> void:
	_alpha.resize(world.width * world.height)
	_init_alpha(old_h, world.height)
	var h := world.height
	_queue.append(func() -> void: _reveal_initial(old_h, h))
	# the strip that held the old bottom row (and its apron) repaints, then the new strips
	var k := (old_h - 1) / ROWS
	_queue.append(func() -> void:
		if k < _strips.size():
			_paint_strip(k))
	var need := (h + ROWS - 1) / ROWS
	for j in range(_strips.size(), need):
		_queue.append(func() -> void: _add_strips(j + 1))

func _add_strips(upto := -1) -> void:
	var need := (world.height + ROWS - 1) / ROWS
	if upto >= 0:
		need = mini(need, upto)
	while _strips.size() < need:
		var k := _strips.size()
		var img := Image.create(world.width, ROWS + 2, false, Image.FORMAT_RGBA8)
		var st := {"img": img, "tex": null, "spr": null, "dirty": false}
		_strips.append(st)
		_paint_strip(k)
		var spr := Sprite2D.new()
		spr.centered = false
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		spr.region_enabled = true
		spr.region_rect = Rect2(0, 1, world.width, ROWS)
		spr.position = Vector2(0, k * ROWS)
		st.tex = ImageTexture.create_from_image(img)
		spr.texture = st.tex
		st.spr = spr
		st.dirty = false
		add_child(spr)
	# the last strip may have gained rows
	if not _strips.is_empty() and upto < 0:
		_paint_strip(_strips.size() - 1)

## Repaint every texel of strip k (its rows plus the aprons) from _alpha.
func _paint_strip(k: int) -> void:
	var img: Image = _strips[k].img
	for r in ROWS + 2:
		var y := k * ROWS - 1 + r
		var yy := clampi(y, 0, world.height - 1)
		var col := _fog_col(yy)
		for x in world.width:
			col.a = _alpha[yy * world.width + x]
			img.set_pixel(x, r, col)
	_strips[k].dirty = true

## Write one cell's fog into its strip (and a neighbour strip's apron when it sits on an edge).
func _put(x: int, y: int, col: Color) -> void:
	var k := y / ROWS
	var r := y - k * ROWS + 1
	if k < _strips.size():
		_strips[k].img.set_pixel(x, r, col)
		_strips[k].dirty = true
	if r == 1 and k > 0 and k - 1 < _strips.size():
		_strips[k - 1].img.set_pixel(x, ROWS + 1, col)
		_strips[k - 1].dirty = true
	elif r == ROWS and k + 1 < _strips.size():
		_strips[k + 1].img.set_pixel(x, 0, col)
		_strips[k + 1].dirty = true

## The start-up reveal around every open underground cell in rows y0..y1, done as one distance field
## (two chamfer passes) instead of a stamp per open cell: same result, cheap with many natural caves.
## A few rows above y0 take part as sources, so caves at a strip seam reveal across it.
func _reveal_initial(y0: int, y1: int) -> void:
	var w := world.width
	var a := maxi(y0 - 6, 0)
	var h := y1 - a
	var big := 1e6
	var d := PackedFloat32Array()
	d.resize(w * h)
	for y in h:
		for x in w:
			var wy := a + y
			d[y * w + x] = 0.0 if (wy >= world.surface_y and world.is_open(Vector2i(x, wy))) else big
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
	for y in range(y0 - a, h):
		for x in w:
			var dd := d[y * w + x]
			if dd > REVEAL_R:
				continue
			var gi := (a + y) * w + x
			_alpha[gi] *= clampf((dd - CLEAR_R) / (REVEAL_R - CLEAR_R), 0.0, 1.0)
			if dd < REVEAL_R - 1.0:
				fl[gi] |= WorldData.FLAG_DISCOVERED
	world.flags = fl

## Fog opacity for never-seen earth at a depth (tiles below surface).
static func base_alpha(depth: int) -> float:
	if depth < 2:
		return 0.0
	return clampf(0.12 + (depth - 2) / 38.0 * 0.4, 0.12, 0.48)

func _reveal(c: Vector2i) -> void:
	var r := int(ceil(REVEAL_R))
	var w := world.width
	var flags := world.flags
	for dy in range(maxi(-r, -c.y), mini(r + 1, world.height - c.y)):
		var y := c.y + dy
		var col := _fog_col(y)
		for dx in range(maxi(-r, -c.x), mini(r + 1, w - c.x)):
			var d := Vector2(dx, dy).length()
			if d > REVEAL_R:
				continue
			var i := y * w + c.x + dx
			var a := _alpha[i] * clampf((d - CLEAR_R) / (REVEAL_R - CLEAR_R), 0.0, 1.0)
			if a < _alpha[i]:
				_alpha[i] = a
				col.a = a
				_put(c.x + dx, y, col)
			if d < REVEAL_R - 1.0:
				flags[i] |= WorldData.FLAG_DISCOVERED
	world.flags = flags

## Thin the fog over rows y0..y1 (inclusive) to `k` of what it is (lanterns lighting a whole layer).
func thin_rows(y0: int, y1: int, k: float) -> void:
	for y in range(maxi(y0, 0), mini(y1 + 1, world.height)):
		var col := _fog_col(y)
		for x in world.width:
			var i := y * world.width + x
			var a := _alpha[i] * k
			if a < _alpha[i]:
				_alpha[i] = a
				col.a = a
				_put(x, y, col)

func _fog_col(row: int) -> Color:
	return Strata.fog_color(float(row - world.surface_y))

func _process(_d: float) -> void:
	if not _queue.is_empty():
		_queue.pop_front().call()
	for st in _strips:
		if st.dirty and st.tex != null:
			st.dirty = false
			(st.tex as ImageTexture).update(st.img)

func is_revealed(c: Vector2i) -> bool:
	return world.in_bounds(c) and _alpha[world.idx(c)] < 0.3
