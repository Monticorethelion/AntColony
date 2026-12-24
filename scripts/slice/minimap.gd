class_name SliceMinimap
extends Control
## Small corner map of the ground around the camera (the whole world width, ~128 rows of depth). Tap or
## drag on it to glide the camera there. One texel per tile in a world-sized Image, kept up to date per
## changed tile (dug, built) and redrawn in full only when the frontier veil changes (a Mandibles tier);
## the texture is re-uploaded at most a few times a second, so it costs next to nothing per frame.
## Place it with `position` (size defaults to SIZE); the scene keeps it out of other UI's way.

const SIZE := Vector2(90, 160)
const UPLOAD_EVERY := 0.25

var world: WorldData
var cam: CameraRig
var pockets: SlicePockets          ## sealed pockets read as solid ground until breached
var cave: DigCaveBreach               ## and so does the crystal cave
var nest := Vector2i(-1, -1)
var beacons: Array[Vector2i] = []  ## cells marked with a pulsing dot (lit vaults, the Heart)
var beacon_col := Color(1, 0.85, 0.4)
var _img: Image
var _tex: ImageTexture
var _dirty := false
var _full := true
var _t := 0.0
var _tier := -1
var _rows := 128.0                 ## world rows shown (follows the box's aspect)
var _top := 0.0                    ## first world row shown
var _held := false
var _row := -1                     ## next row of a spread-out full redraw (-1: none running)
const ROWS_PER_FRAME := 20         ## a full redraw (new tier) is spread over frames: no hitch

func setup(wd: WorldData, camera: CameraRig, pk: SlicePockets = null, cv: DigCaveBreach = null) -> void:
	world = wd
	cam = camera
	pockets = pk
	cave = cv
	size = SIZE
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	_redraw_all()
	_window()
	_tex = ImageTexture.create_from_image(_view_img())
	wd.tile_changed.connect(func(c: Vector2i) -> void:
		# a dig reveals the fog around it: refresh a small patch, not just the cell
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				_paint(c + Vector2i(dx, dy))
		_dirty = true)
	if pk != null:   # a vault broken open: all of it is open ground now, not only the patch round the bite
		pk.opened.connect(func(_label: String, at: Vector2, _heart: bool) -> void:
			for b in pk.breaches:
				if b.bounds.has_point(WorldData.pos_to_cell(at)):
					_repaint(b.cells.keys()))
	if cv != null:
		cv.opened.connect(func(_at: Vector2) -> void: _repaint(cv.cells.keys()))

func _repaint(cells: Array) -> void:
	for c: Vector2i in cells:
		_paint(c)
	_dirty = true

## The colour of one tile on the map.
func _color(c: Vector2i) -> Color:
	var t := world.get_tile(c)
	if c.y < world.surface_y:
		return Color(0.35, 0.5, 0.62) if t == Tiles.AIR else Color(0.3, 0.42, 0.22)
	if Economy.is_hidden(c):
		return Color(0.03, 0.025, 0.03)
	var seen := world.has_flag(c, WorldData.FLAG_DISCOVERED)
	var open := t == Tiles.AIR and not (pockets != null and pockets.is_sealed(c)) \
			and not (cave != null and not cave.is_open and cave.contains(c))
	var band: Color = Strata.BANDS[Strata.band_at(float(c.y - world.surface_y))][3]
	if open:
		return Color(0.93, 0.82, 0.6) if seen else band.lightened(0.25)
	if not seen:
		return band.darkened(0.55)
	match t:
		Tiles.ORE_SUGAR: return Color(0.95, 0.95, 0.85)
		Tiles.ORE_IRON: return Color(0.85, 0.42, 0.3)
		Tiles.ORE_AMBER: return Color(1.0, 0.66, 0.15)
		Tiles.FUNGUS: return Color(0.55, 0.8, 0.45)
		Tiles.BUILT_WALL: return Color(0.75, 0.6, 0.4)
	if Tiles.tier(t) > Game.dig_tier:
		return EconLockOverlay.tier_color(Tiles.tier(t)).darkened(0.35)
	return band.darkened(0.45)

## The world grew downward (streamed deep world): extend the map and paint the new rows.
## The new rows are painted a few per frame (_process): they lie well below the dig, off the map.
var _grow_row := -1

func on_world_grown(old_h: int) -> void:
	_img.crop(world.width, world.height)
	_grow_row = maxi(old_h - 2, 0) if _grow_row < 0 else mini(_grow_row, maxi(old_h - 2, 0))

## Only the rows on show go to the GPU (a tall world's full map would be megabytes per upload).
const VIEW_PAD := 32
var _view_top := -1

func _view_img() -> Image:
	var h := mini(int(ceil(_rows)) + VIEW_PAD * 2, world.height)
	_view_top = clampi(int(_top) - VIEW_PAD, 0, maxi(world.height - h, 0))
	return _img.get_region(Rect2i(0, _view_top, world.width, h))

func _paint(c: Vector2i) -> void:
	if world.in_bounds(c):
		_img.set_pixel(c.x, c.y, _color(c))

func _redraw_all() -> void:
	for y in world.height:
		for x in world.width:
			_img.set_pixel(x, y, _color(Vector2i(x, y)))
	_full = false
	_tier = Game.dig_tier

func _process(delta: float) -> void:
	if world == null or not is_visible_in_tree():
		return
	_t -= delta
	var fr: EconFrontier = Economy.instance.frontier if Economy.instance != null else null
	if _tier != Game.dig_tier and (fr == null or not fr.busy()):
		_full = true   # a new tier: the veil has lifted off a whole band
	if _full and _row < 0:
		_full = false
		_tier = Game.dig_tier
		_row = 0
	if _grow_row >= 0:
		for y in range(_grow_row, mini(_grow_row + ROWS_PER_FRAME, world.height)):
			for x in world.width:
				_img.set_pixel(x, y, _color(Vector2i(x, y)))
		_grow_row += ROWS_PER_FRAME
		_dirty = true
		if _grow_row >= world.height:
			_grow_row = -1
	if _row >= 0:
		# a full redraw starts near the camera (what is on show first), then sweeps the rest
		for y in range(_row, mini(_row + ROWS_PER_FRAME, world.height)):
			for x in world.width:
				_img.set_pixel(x, y, _color(Vector2i(x, y)))
		_row += ROWS_PER_FRAME
		_dirty = true
		if _row >= world.height:
			_row = -1
	_window()
	var moved := _view_top < 0 or _top < _view_top or _top + _rows > _view_top + _rows + VIEW_PAD * 2 - 1
	if moved or (_t <= 0.0 and _dirty):
		_t = UPLOAD_EVERY
		_dirty = false
		var vi := _view_img()
		if vi.get_size() == Vector2i(_tex.get_size()):
			_tex.update(vi)
		else:
			_tex.set_image(vi)
	queue_redraw()

## World rows shown: centred on the camera, clamped to the world.
func _window() -> void:
	_rows = float(world.width) * size.y / size.x
	var ts := float(Tiles.TILE_SIZE)
	var cy := cam.position.y / ts if cam != null else float(world.surface_y)
	_top = clampf(cy - _rows * 0.5, 0.0, maxf(float(world.height) - _rows, 0.0))

func _draw() -> void:
	if _tex == null:
		return
	_window()
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r.grow(3), Color(0.05, 0.035, 0.025, 0.85))
	draw_texture_rect_region(_tex, r, Rect2(0, _top - maxi(_view_top, 0), world.width, _rows))
	var k := size.x / float(world.width)
	# the camera's view
	if cam != null:
		var vr := get_viewport_rect().size / cam.zoom
		var ts := float(Tiles.TILE_SIZE)
		var v := Rect2((cam.position - vr * 0.5) / ts, vr / ts)
		var sr := Rect2(Vector2(v.position.x * k, (v.position.y - _top) * k), v.size * k).intersection(r)
		if sr.size.x > 0.0 and sr.size.y > 0.0:
			draw_rect(sr, Color(1, 1, 1, 0.85), false, 1.5)
	# the nest
	if nest.x >= 0:
		var np := Vector2((nest.x + 0.5) * k, (nest.y + 0.5 - _top) * k)
		if r.has_point(np):
			draw_circle(np, 3.0, Color(1, 0.85, 0.3))
	# lit vaults / the Heart: pulsing dots
	var pa := 0.55 + 0.45 * sin(Time.get_ticks_msec() * 0.006)
	for b in beacons:
		var bp := Vector2((b.x + 0.5) * k, (b.y + 0.5 - _top) * k)
		if r.grow(-2).has_point(bp):
			draw_circle(bp, 4.5, Color(0, 0, 0, 0.6))
			draw_circle(bp, 3.2, Color(beacon_col, pa))
	# deeper / shallower ground off the map: small arrows
	if _top > 0.5:
		draw_colored_polygon(PackedVector2Array([Vector2(size.x * 0.5, 3), Vector2(size.x * 0.5 - 6, 10), Vector2(size.x * 0.5 + 6, 10)]), Color(1, 1, 1, 0.5))
	if _top + _rows < world.height - 0.5:
		draw_colored_polygon(PackedVector2Array([Vector2(size.x * 0.5, size.y - 3), Vector2(size.x * 0.5 - 6, size.y - 10), Vector2(size.x * 0.5 + 6, size.y - 10)]), Color(1, 1, 1, 0.5))
	draw_rect(r.grow(3), Color(0.95, 0.8, 0.5, 0.7), false, 2.0)

## Map point (local px) -> world position.
func to_world(p: Vector2) -> Vector2:
	_window()
	var k := size.x / float(world.width)
	return Vector2(p.x / k, _top + p.y / k) * Tiles.TILE_SIZE

func _gui_input(e: InputEvent) -> void:
	var pressed := false
	var at := Vector2.ZERO
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		pressed = e.pressed
		at = e.position
		_held = pressed
		if not pressed:
			accept_event()
			return
	elif (e is InputEventScreenDrag or e is InputEventMouseMotion) and _held:
		at = e.position
	else:
		return
	accept_event()
	if cam == null:
		return
	var goal := to_world(at.clamp(Vector2.ZERO, size))
	var screen_h := get_viewport_rect().size.y / cam.zoom.y
	if absf(goal.y - cam.position.y) > screen_h * 1.5:
		# a far jump cuts straight there: gliding past hundreds of rows would build (and then free)
		# every terrain chunk on the way
		cam.stop_follow()
		cam.position = goal
		cam.clamp_to_bounds()
	else:
		cam.follow_to(goal, 7.0)
