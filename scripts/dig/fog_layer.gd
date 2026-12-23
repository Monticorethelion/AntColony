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
		for x in world.width:
			_alpha[y * world.width + x] = base_alpha(y - world.surface_y) * _rng.randf_range(0.9, 1.0)

## New rows at the bottom: their haze now; the reveal round their natural caves and the strip painting
## are queued and done a piece per frame (new rows are generated well below the dig, so nobody sees
## them for a while, and a growth never costs one long frame).
var _queue: Array[Callable] = []

func _on_grown(old_h: int) -> void:
	_alpha.resize(world.width * world.height)
	_init_alpha(old_h, world.height)
	var h := world.height
	_queue_reveal(old_h, h)
	# the strip that held the old bottom row (and its apron) repaints, then the new strips
	var k := (old_h - 1) / ROWS
	if k < _strips.size():
		_queue_paint(k)
	var need := (h + ROWS - 1) / ROWS
	for j in range(_strips.size(), need):
		_queue_paint(j)
		_queue.append(func() -> void: _show_strip(j))

## Rows worked per frame: a new layer of haze must never cost the frame that is digging into it.
const SLICE := 10

func _queue_paint(k: int) -> void:
	for r in range(0, ROWS + 2, SLICE):
		_queue.append(func() -> void:
			if k == _strips.size():
				_new_strip()
			_paint_rows(k, r, mini(r + SLICE, ROWS + 2)))

func _queue_reveal(y0: int, y1: int) -> void:
	var a := maxi(y0 - 6, 0)
	var h := y1 - a
	var d := PackedFloat32Array()   # (shared by the steps below)
	d.resize(world.width * h)
	for y in range(0, h, SLICE):
		_queue.append(func() -> void: _near_down(d, a, y, mini(y + SLICE, h)))
	for y in range(h, 0, -SLICE):
		_queue.append(func() -> void: _near_up(d, h, maxi(y - SLICE, 0), y))
	for y in range(y0 - a, h, SLICE):
		_queue.append(func() -> void: _near_apply(d, a, y, mini(y + SLICE, h)))

func _add_strips() -> void:
	while _strips.size() < (world.height + ROWS - 1) / ROWS:
		var k := _strips.size()
		_new_strip()
		_paint_rows(k, 0, ROWS + 2)
		_show_strip(k)

func _new_strip() -> void:
	var img := Image.create(world.width, ROWS + 2, false, Image.FORMAT_RGBA8)
	_strips.append({"img": img, "tex": null, "spr": null, "dirty": false})

## Put a painted strip on screen.
func _show_strip(k: int) -> void:
	var st := _strips[k]
	if st.spr != null:
		return
	var spr := Sprite2D.new()
	spr.centered = false
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	spr.region_enabled = true
	spr.region_rect = Rect2(0, 1, world.width, ROWS)
	spr.position = Vector2(0, k * ROWS)
	st.tex = ImageTexture.create_from_image(st.img)
	spr.texture = st.tex
	st.spr = spr
	st.dirty = false
	add_child(spr)

## Repaint texel rows r0..r1 of strip k (its rows plus an apron row above and below) from _alpha.
func _paint_rows(k: int, r0: int, r1: int) -> void:
	var img: Image = _strips[k].img
	for r in range(r0, r1):
		var yy := clampi(k * ROWS - 1 + r, 0, world.height - 1)
		var col := _fog_col(yy, 1.0)   # one colour per row; only how thick it is differs
		for x in world.width:
			col.a = _alpha[yy * world.width + x]
			img.set_pixel(x, r, col)
	_strips[k].dirty = true

## Write one cell's fog into its strip (and a neighbour strip's apron when it sits on an edge).
func _put(x: int, y: int, a: float) -> void:
	var col := _fog_col(y, a)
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
	var a := maxi(y0 - 6, 0)
	var h := y1 - a
	var d := PackedFloat32Array()
	d.resize(world.width * h)
	_near_down(d, a, 0, h)
	_near_up(d, h, 0, h)
	_near_apply(d, a, y0 - a, h)

const DIAG := 1.41421356

## Distance to the nearest open cell, first pass: from above, rows r0..r1 of the field (its row 0 is
## world row `a`).
func _near_down(d: PackedFloat32Array, a: int, r0: int, r1: int) -> void:
	var w := world.width
	for y in range(r0, r1):
		var wy := a + y
		var under := wy >= world.surface_y
		for x in w:
			var i := y * w + x
			if under and world.is_open(Vector2i(x, wy)):
				d[i] = 0.0
				continue
			var v := 1e6
			if x > 0: v = minf(v, d[i - 1] + 1.0)
			if y > 0:
				v = minf(v, d[i - w] + 1.0)
				if x > 0: v = minf(v, d[i - w - 1] + DIAG)
				if x < w - 1: v = minf(v, d[i - w + 1] + DIAG)
			d[i] = v

## Second pass: from below (h rows in the field).
func _near_up(d: PackedFloat32Array, h: int, r0: int, r1: int) -> void:
	var w := world.width
	for y in range(r1 - 1, r0 - 1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			var v := d[i]
			if x < w - 1: v = minf(v, d[i + 1] + 1.0)
			if y < h - 1:
				v = minf(v, d[i + w] + 1.0)
				if x < w - 1: v = minf(v, d[i + w + 1] + DIAG)
				if x > 0: v = minf(v, d[i + w - 1] + DIAG)
			d[i] = v

func _near_apply(d: PackedFloat32Array, a: int, r0: int, r1: int) -> void:
	var w := world.width
	for y in range(r0, r1):
		for x in w:
			var dd := d[y * w + x]
			if dd > REVEAL_R:
				continue
			var gi := (a + y) * w + x
			_alpha[gi] *= clampf((dd - CLEAR_R) / (REVEAL_R - CLEAR_R), 0.0, 1.0)
			if dd < REVEAL_R - 1.0:
				world.set_flag(Vector2i(x, a + y), WorldData.FLAG_DISCOVERED, true)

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
				_put(p.x, p.y, a)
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
				_put(x, y, a)

func _fog_col(row: int, a: float) -> Color:
	var c := Strata.fog_color(float(row - world.surface_y))
	c.a = a
	return c

func _process(_d: float) -> void:
	if not _queue.is_empty():
		_queue.pop_front().call()
	for st in _strips:
		if st.dirty and st.tex != null:
			st.dirty = false
			(st.tex as ImageTexture).update(st.img)

func is_revealed(c: Vector2i) -> bool:
	return world.in_bounds(c) and _alpha[world.idx(c)] < 0.3
