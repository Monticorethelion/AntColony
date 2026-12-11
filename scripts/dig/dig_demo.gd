extends Node2D
## Dig showcase. Builds a world with a slate shelf under the nest, the rich TerrainView, DigFx,
## DepthHud and a few demo diggers. By hand: drag to mark a rectangle of earth for digging (drag from
## a marked tile to unmark), switch to PAN to move the camera, tap UPGRADE to raise Game.dig_tier.
## With --autoplay: marks a shaft + side chambers with real touch events, ants dig down to the shelf
## and get rejected, the script taps UPGRADE, and they break through into the ore pocket below.

const ZOOM := 2.8
const BAND_TOP := 25
const BAND_BOTTOM := 26
const ANTS := 6

var terrain: TerrainView
var fx: DigFx
var hud: DepthHud
var cam: CameraRig
var ants_root: Node2D
var brains: Array[DigDemoBrain] = []
var designated: Array[Vector2i] = []

var _ui: CanvasLayer
var _overlay: Control
var _btn_upgrade: Button
var _btn_mode: Button
var _preview: Node2D
var _mark_mode := true
var _drag_from := Vector2i(-1, -1)
var _drag_to := Vector2i(-1, -1)
var _erase := false
var _finger := Vector2(-100, -100)
var _finger_down := false
var _finger_fade := 0.0
var _banner_t := -1.0
var _banner_title := ""
var _banner_sub := ""
var _frame := 0
var _blocked_frames := 0
var _upgraded_at := -1
var _cam_target := Vector2.ZERO

func _ready() -> void:
	Game.reset()
	Game.dig_power = 7.0 # demo pace: soil breaks in 2 bites, clay in 3
	DigDemoBrain.claimed.clear()
	var wd := _build_world()
	Game.setup_world(wd)
	Game.nest_cell = Vector2i(30, 14)

	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(wd)
	ants_root = Node2D.new()
	add_child(ants_root)
	_preview = Node2D.new()
	_preview.draw.connect(_draw_preview)
	add_child(_preview)
	fx = DigFx.new()
	add_child(fx)
	fx.setup(wd)

	cam = CameraRig.new()
	add_child(cam)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -600, wd.width * ts, wd.height * ts + 600)
	cam.set_zoom_level(ZOOM)
	cam.position = Vector2(30.5 * ts, (wd.surface_y + 8) * ts)
	cam.clamp_to_bounds()
	cam.drag_enabled = false
	_cam_target = cam.position

	for i in ANTS:
		var a := DigDemoAnt.new()
		a.stats = {"dig": 1.0, "speed": 4.5, "carry": 1, "swim": 0.0, "fight": 1.0}
		a.place(Vector2i(27 + i, wd.surface_y + 2))
		a.heading = Vector2.RIGHT if i % 2 == 0 else Vector2.LEFT
		ants_root.add_child(a)
		brains.append(DigDemoBrain.new(a))

	hud = DepthHud.new()
	add_child(hud)
	hud.setup(wd, cam)
	_build_ui()
	if Game.autoplay:
		_run_script()

# ------------------------------------------------------------------ world

func _build_world() -> WorldData:
	var wd := WorldGen.generate()
	var s := wd.surface_y
	# keep the showcase area diggable at tier 0 above the shelf
	for y in range(s + 3, BAND_TOP):
		for x in range(16, 44):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			if Tiles.tier(t) > 0:
				wd.tiles[wd.idx(c)] = Tiles.CLAY if t == Tiles.ROCK else Tiles.SOIL
	# the slate shelf: a full-width band the starting mandibles can't bite, with an iron seam in it
	for y in range(BAND_TOP, BAND_BOTTOM + 1):
		for x in range(1, wd.width - 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.ROCK
	for c in [Vector2i(30, 26), Vector2i(31, 26), Vector2i(22, 25), Vector2i(41, 27), Vector2i(42, 27), Vector2i(18, 26)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	# sugar seams beside the shaft, and a rich pocket under the shelf
	for c in [Vector2i(25, 19), Vector2i(26, 20), Vector2i(24, 20), Vector2i(34, 22), Vector2i(35, 22), Vector2i(33, 17)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR
	for y in range(BAND_BOTTOM + 1, BAND_BOTTOM + 6):
		for x in range(22, 40):
			var c := Vector2i(x, y)
			if Vector2(x - 30.5, (y - BAND_BOTTOM - 3) * 1.6).length() < 3.2:
				wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR
			elif wd.get_tile(c) == Tiles.ROCK:
				wd.tiles[wd.idx(c)] = Tiles.CLAY
	wd.tiles[wd.idx(Vector2i(36, BAND_BOTTOM + 2))] = Tiles.ORE_AMBER
	return wd

# ------------------------------------------------------------------ ui

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 10
	add_child(_ui)
	_btn_upgrade = _make_button("UPGRADE\nMANDIBLES", Vector2(20, 1120), Vector2(320, 128))
	_btn_upgrade.pressed.connect(_upgrade)
	_btn_mode = _make_button("MODE: MARK DIG", Vector2(380, 1120), Vector2(320, 128))
	_btn_mode.pressed.connect(func():
		_mark_mode = not _mark_mode
		cam.drag_enabled = not _mark_mode
		_btn_mode.text = "MODE: MARK DIG" if _mark_mode else "MODE: PAN")
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_ui.add_child(_overlay)
	_refresh_upgrade_label()

func _make_button(text: String, pos: Vector2, size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.add_theme_font_size_override("font_size", 30)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.1, 0.06, 0.92)
	sb.border_color = Color(1, 0.78, 0.4)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(18)
	sb.shadow_size = 6
	sb.shadow_color = Color(0, 0, 0, 0.5)
	var sp := sb.duplicate()
	sp.bg_color = Color(0.45, 0.28, 0.1, 0.95)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("pressed", sp)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color(1, 0.92, 0.75))
	_ui.add_child(b)
	return b

func _refresh_upgrade_label() -> void:
	if Game.dig_tier >= 3:
		_btn_upgrade.text = "MANDIBLES\nMAXED"
	else:
		_btn_upgrade.text = "UPGRADE MANDIBLES\nTier %d → %d" % [Game.dig_tier, Game.dig_tier + 1]
	_btn_upgrade.add_theme_font_size_override("font_size", 26)

func _upgrade() -> void:
	if Game.dig_tier >= 3:
		return
	Game.dig_tier += 1
	Game.set_upgrade("mandibles", Game.dig_tier)
	Game.emit_event("dig_tier_up", {"tier": Game.dig_tier})
	fx.sfx.play("fanfare")
	var opens := {1: "Slate, roots & iron can now be dug", 2: "Amber pockets can now be dug", 3: "Gneiss walls can now be dug"}
	_banner_title = "MANDIBLES TIER %d" % Game.dig_tier
	_banner_sub = opens.get(Game.dig_tier, "")
	_banner_t = 0.0
	_upgraded_at = _frame
	_refresh_upgrade_label()

func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var c := _overlay
	# hint
	if _frame < 900 and not Game.autoplay or _frame < 60:
		var hint := "Drag across earth to mark it for digging"
		var w := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		c.draw_rect(Rect2(360 - w * 0.5 - 16, 1060, w + 32, 44), Color(0, 0, 0, 0.55))
		c.draw_string(font, Vector2(360 - w * 0.5, 1090), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 0.92, 0.78))
	# autoplay finger
	if _finger_fade > 0.0:
		var a := _finger_fade
		c.draw_circle(_finger, 26, Color(1, 1, 1, 0.22 * a))
		c.draw_arc(_finger, 26, 0, TAU, 32, Color(1, 1, 1, 0.8 * a), 3.0)
		if _finger_down:
			c.draw_circle(_finger, 10, Color(1, 1, 1, 0.8 * a))
	# upgrade banner
	if _banner_t >= 0.0 and _banner_t < 2.6:
		var t := _banner_t
		var a2 := minf(t * 5.0, 1.0) * (1.0 - maxf(t - 2.1, 0.0) / 0.5)
		var sc := 1.0 + 0.25 * maxf(0.0, 1.0 - t * 5.0)
		var y := 430.0
		c.draw_rect(Rect2(0, y - 70, 720, 130), Color(0.12, 0.06, 0.02, 0.8 * a2))
		c.draw_rect(Rect2(0, y - 70, 720, 4), Color(1, 0.8, 0.35, a2))
		c.draw_rect(Rect2(0, y + 56, 720, 4), Color(1, 0.8, 0.35, a2))
		var fs := int(52 * sc)
		var w1 := font.get_string_size(_banner_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		c.draw_string_outline(font, Vector2(360 - w1 * 0.5, y), _banner_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(0, 0, 0, a2))
		c.draw_string(font, Vector2(360 - w1 * 0.5, y), _banner_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.85, 0.4, a2))
		var w2 := font.get_string_size(_banner_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
		c.draw_string(font, Vector2(360 - w2 * 0.5, y + 40), _banner_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1, 0.95, 0.85, a2))

# ------------------------------------------------------------------ designation input (demo-only tool)

func _unhandled_input(e: InputEvent) -> void:
	if not _mark_mode:
		return
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			if _over_ui(e.position):
				return
			_drag_from = _screen_to_cell(e.position)
			_drag_to = _drag_from
			_erase = Game.world.has_flag(_drag_from, WorldData.FLAG_DESIGNATED)
			_preview.queue_redraw()
		elif _drag_from.x >= 0:
			_apply_rect(_drag_from, _screen_to_cell(e.position), not _erase)
			_drag_from = Vector2i(-1, -1)
			_preview.queue_redraw()
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == 0 and _drag_from.x >= 0:
		_drag_to = _screen_to_cell(e.position)
		_preview.queue_redraw()
		get_viewport().set_input_as_handled()

func _over_ui(p: Vector2) -> bool:
	return _btn_upgrade.get_global_rect().has_point(p) or _btn_mode.get_global_rect().has_point(p)

func _screen_to_cell(p: Vector2) -> Vector2i:
	return WorldData.pos_to_cell(get_viewport().canvas_transform.affine_inverse() * p)

func _cell_to_screen(c: Vector2i) -> Vector2:
	return get_viewport().canvas_transform * WorldData.cell_to_pos(c)

func _apply_rect(a: Vector2i, b: Vector2i, on: bool) -> void:
	var wd := Game.world
	for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
			var c := Vector2i(x, y)
			if y < wd.surface_y or not wd.is_solid(c) or wd.get_tile(c) == Tiles.BEDROCK:
				continue
			wd.set_flag(c, WorldData.FLAG_DESIGNATED, on)
			if on and not designated.has(c):
				designated.append(c)
			elif not on:
				designated.erase(c)

func _draw_preview() -> void:
	if _drag_from.x < 0:
		return
	var ts := float(Tiles.TILE_SIZE)
	var a := Vector2(mini(_drag_from.x, _drag_to.x), mini(_drag_from.y, _drag_to.y)) * ts
	var b := Vector2(maxi(_drag_from.x, _drag_to.x) + 1, maxi(_drag_from.y, _drag_to.y) + 1) * ts
	var col := Color(1, 0.4, 0.3) if _erase else Color(1, 0.85, 0.4)
	_preview.draw_rect(Rect2(a, b - a), Color(col, 0.18))
	_preview.draw_rect(Rect2(a, b - a), col, false, 1.5)

# ------------------------------------------------------------------ simulation

func _physics_process(delta: float) -> void:
	_frame += 1
	for i in range(designated.size() - 1, -1, -1):
		if Game.world.is_open(designated[i]):
			designated.remove_at(i)
	# "blocked" = every busy ant is pecking at a too-hard tile and no diggable work is waiting
	var all_blocked := not _has_open_work()
	for b in brains:
		b.tick(delta, designated)
		if b.state != DigDemoBrain.IDLE and Game.world.can_dig(b.target, Game.dig_tier):
			all_blocked = false
	_blocked_frames = _blocked_frames + 1 if (all_blocked and not designated.is_empty()) else 0
	_follow_front(delta)

func _has_open_work() -> bool:
	for c in designated:
		if Game.world.can_dig(c, Game.dig_tier) and not DigDemoBrain.claimed.has(c):
			return true
	return false

## Camera eases toward the dig front (deepest tile being worked) while autoplaying.
func _follow_front(delta: float) -> void:
	if not Game.autoplay:
		return
	var front := -1.0
	var sx := 0.0
	var n := 0
	for b in brains:
		if b.target.x >= 0:
			front = maxf(front, b.target.y)
			sx += b.target.x
			n += 1
	if n > 0:
		var ts := float(Tiles.TILE_SIZE)
		_cam_target = Vector2((sx / n + 0.5) * ts * 0.3 + 30.5 * ts * 0.7, (front - 2.0) * ts)
	cam.position = cam.position.lerp(_cam_target, minf(delta * 2.0, 1.0))
	cam.clamp_to_bounds()

func _process(delta: float) -> void:
	if _banner_t >= 0.0:
		_banner_t += delta
	if not _finger_down:
		_finger_fade = maxf(_finger_fade - delta * 3.0, 0.0)
	_overlay.queue_redraw()

# ------------------------------------------------------------------ autoplay scenario

func _run_script() -> void:
	var s := Game.world.surface_y
	await _wait(20)
	await _drag(Vector2i(29, s + 3), Vector2i(31, BAND_BOTTOM), 14)       # the main shaft, through the shelf
	await _wait(30)
	await _drag(Vector2i(28, s + 7), Vector2i(24, s + 8), 10)            # left chamber with sugar seam
	await _wait(25)
	await _drag(Vector2i(32, s + 9), Vector2i(35, s + 10), 10)           # right chamber
	# wait until every ant is stuck on the shelf (or a time limit), then tap UPGRADE for real
	while _blocked_frames < 40 and _frame < 420:
		await get_tree().physics_frame
	await _wait(8)
	await _tap(_btn_upgrade.get_global_rect().get_center())
	await _wait(15)
	await _drag(Vector2i(27, BAND_BOTTOM + 1), Vector2i(34, BAND_BOTTOM + 4), 12) # sugar pocket below

func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

func _touch(pos: Vector2, pressed: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.position = pos
	t.pressed = pressed
	Input.parse_input_event(t)
	_finger = pos
	_finger_down = pressed
	_finger_fade = 1.0

func _drag(a: Vector2i, b: Vector2i, frames: int) -> void:
	_touch(_cell_to_screen(a), true)
	var last := _cell_to_screen(a)
	for i in frames:
		await get_tree().physics_frame
		var p := _cell_to_screen(a).lerp(_cell_to_screen(b), float(i + 1) / frames)
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = p
		d.relative = p - last
		Input.parse_input_event(d)
		last = p
		_finger = p
	await _wait(4)
	_touch(_cell_to_screen(b), false)

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _wait(5)
	_touch(p, false)
