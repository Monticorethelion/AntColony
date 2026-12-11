extends Node2D
## Dig showcase: the full Motherload-style loop on a real colony.
##   mark earth -> digger ants bite it out -> spoil falls to the floor -> hauler ants carry each chunk up
##   to its heap in the nest (Economy.deposit: stockpile grows, counter ticks) -> the Mandibles card fills
##   and lights up -> buy (spends the banked resources) -> the slate shelf the diggers were bouncing off
##   breaks, and the pocket you couldn't reach opens up.
## By hand: MARK / ERASE / PAN tool bar (bottom right), drag to mark, tap the Mandibles card to buy.
## With --autoplay: a scripted run with real touch events (Input.parse_input_event).

const ZOOM := 2.6
const NEST := Vector2i(30, 13)
const SHAFT_X := 29
const BAND_TOP := 22      ## slate shelf row (tier 1)
const BAND_BOTTOM := 22
const DIGGERS := 4
const HAULERS := 9
const START_STOCK := {"dirt": 14, "clay": 3}

var terrain: TerrainView
var econ: Economy
var colony: AntColony
var spoil: DigSpoil
var crew: DigCrew
var fx: DigFx
var hud: DepthHud
var cam: CameraRig
var card: DigUpgradeCard
var tools: DigToolBar

var _ui: CanvasLayer
var _overlay: Control
var _preview: Node2D
var _drag_from := Vector2i(-1, -1)
var _drag_to := Vector2i(-1, -1)
var _marked_once := false
var _finger := Vector2(-100, -100)
var _finger_down := false
var _finger2 := Vector2(-100, -100)   ## second finger while pinching (autoplay overlay)
var _finger_fade := 0.0
var _banner_t := -1.0
var _banner_title := ""
var _banner_sub := ""
var _banner_col := Color(1, 0.85, 0.4)
var _frame := 0
var _blocked_frames := 0
var _cam_target := Vector2.ZERO
var _cam_zoom := ZOOM
var _follow := true
var _band_seen := 0
var _unreach_warned := {}

func _ready() -> void:
	Game.reset()
	Game.nest_cell = NEST
	var wd := _build_world()
	Game.setup_world(wd)
	for k: String in START_STOCK:
		Game.add_res(k, START_STOCK[k])

	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(wd)
	econ = Economy.new()          # carves the nest hall + stockpile galleries, banks deposits, top HUD
	add_child(econ)
	econ.shop_button.visible = false   # the dig screen buys Mandibles from its own cost card
	econ.goal.visible = false
	econ.lock_overlay.visible = false  # locks are shown by the designation hatch, gauge and reject fx here
	econ.toast.position.y = 860.0      # toasts sit just above the cost card, clear of the depth panel
	var light := DigFrontLight.new()   # under the ants
	add_child(light)
	colony = AntColony.new()
	add_child(colony)
	colony.ambient = false
	colony.greet_chance = 0.08   # busy work crews rarely stop to chat
	spoil = DigSpoil.new()        # before the crew: sees each pickup where its tile broke
	add_child(spoil)
	crew = DigCrew.new()
	spoil.setup(crew)
	light.setup(crew)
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
	cam.position = Vector2(30.5 * ts, 26.0 * ts)
	cam.clamp_to_bounds()
	cam.drag_enabled = false
	_cam_target = cam.position

	for i in DIGGERS:
		var a := colony.spawn("worker", Vector2i(28 + i, NEST.y + 2))   # rust-red: reads on dark walls
		a.stats = {"dig": 1.1, "speed": 2.6, "carry": 1, "swim": 0.0, "fight": 1.0}
		crew.add(a, "dig")
	var spots := [Vector2i(20, 18), Vector2i(23, 18), Vector2i(27, 15), Vector2i(33, 15), Vector2i(37, 18), Vector2i(40, 18), Vector2i(25, 18), Vector2i(35, 18), Vector2i(31, 15)]
	for i in HAULERS:
		var a := colony.spawn("carrier", spots[i % spots.size()])
		a.stats = {"dig": 1.0, "speed": 3.0, "carry": 1, "swim": 0.0, "fight": 1.0}
		crew.add(a, "haul")

	hud = DepthHud.new()
	add_child(hud)
	hud.setup(wd, cam)
	_build_ui()
	for arg in OS.get_cmdline_user_args():   # dev aid: --peek=row,zoom parks the camera to inspect strata
		if arg.begins_with("--peek="):
			var v := arg.substr(7).split(",")
			_follow = false
			cam.set_zoom_level(float(v[1]))
			cam.position = Vector2(30.5 * ts, float(v[0]) * ts)
			cam.clamp_to_bounds()
			return
	if Game.autoplay:
		_run_script()

# ------------------------------------------------------------------ world

func _build_world() -> WorldData:
	var wd := WorldGen.generate()
	var s := wd.surface_y
	# above the shelf the showcase area is all starting-mandible earth: loam with a clay band
	for y in range(s + 3, BAND_TOP):
		for x in range(14, 47):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			if Tiles.tier(t) > 0 or t == Tiles.ORE_SUGAR:
				wd.tiles[wd.idx(c)] = Tiles.SOIL
			if y >= 19 and y <= 20 and x >= 24 and x <= 36:
				wd.tiles[wd.idx(c)] = Tiles.CLAY
	# the slate shelf: a full-width band the starting mandibles can't bite, with an iron seam in it
	for y in range(BAND_TOP, BAND_BOTTOM + 1):
		for x in range(1, wd.width - 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.ROCK
	for c in [Vector2i(30, BAND_BOTTOM), Vector2i(29, BAND_BOTTOM), Vector2i(22, BAND_TOP), Vector2i(41, BAND_BOTTOM), Vector2i(18, BAND_BOTTOM), Vector2i(36, BAND_TOP)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	# a glittering sugar pocket sealed under the shelf (visible, tempting, unreachable at tier 0)
	for y in range(BAND_BOTTOM + 1, BAND_BOTTOM + 7):
		for x in range(22, 40):
			var c := Vector2i(x, y)
			var d := Vector2(x - 31.0, (y - BAND_BOTTOM - 3.5) * 1.7)
			if d.length() < 3.0:
				wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR
			elif wd.get_tile(c) == Tiles.ROCK or wd.get_tile(c) == Tiles.ORE_SUGAR:
				wd.tiles[wd.idx(c)] = Tiles.CLAY
	wd.tiles[wd.idx(Vector2i(35, BAND_BOTTOM + 3))] = Tiles.ORE_AMBER
	return wd

# ------------------------------------------------------------------ ui

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 11
	add_child(_ui)
	card = DigUpgradeCard.new()
	card.position = Vector2(14, 1128)
	card.size = Vector2(436, 136)
	_ui.add_child(card)
	card.bought.connect(_on_bought)
	tools = DigToolBar.new()
	tools.position = Vector2(462, 1128)
	tools.size = Vector2(246, 136)
	_ui.add_child(tools)
	tools.mode_changed.connect(func(m: int) -> void:
		cam.drag_enabled = m == DigToolBar.PAN
		_follow = m != DigToolBar.PAN)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_ui.add_child(_overlay)

func _on_bought(lvl: int) -> void:
	fx.sfx.play("fanfare")
	fx.hitstop = 0.12
	var opens := {1: "Slate, roots & iron can be bitten", 2: "Amber nodules can be cracked", 3: "Gneiss walls can be ground through"}
	_banner_title = "MANDIBLES " + EconDraw.roman(lvl)
	_banner_sub = opens.get(lvl, "")
	_banner_col = EconLockOverlay.tier_color(lvl)
	_banner_t = 0.0

func _draw_overlay() -> void:
	var c := _overlay
	# first-time hint, above the bottom bar and clear of the depth gauge; gone after the first mark
	if not _marked_once and tools.mode == DigToolBar.MARK:
		var hint := "Drag across earth to mark it for digging"
		var w := EconDraw.text_width(hint, 24)
		var r := Rect2(320 - w * 0.5 - 18, 1062, w + 36, 50)
		EconDraw.panel(c, r, Color(0.05, 0.035, 0.025, 0.85), 14, Color(1, 0.8, 0.4, 0.5), 2)
		EconDraw.text(c, Vector2(r.position.x + 18, r.get_center().y), hint, 24, Color(1, 0.92, 0.78), 3)
	# autoplay finger
	if _finger_fade > 0.0:
		var a := _finger_fade
		c.draw_circle(_finger, 30, Color(1, 1, 1, 0.22 * a))
		c.draw_arc(_finger, 30, 0, TAU, 32, Color(1, 1, 1, 0.85 * a), 3.0)
		if _finger_down:
			c.draw_circle(_finger, 12, Color(1, 1, 1, 0.85 * a))
		if _finger2.x > -50:
			c.draw_circle(_finger2, 30, Color(1, 1, 1, 0.22 * a))
			c.draw_arc(_finger2, 30, 0, TAU, 32, Color(1, 1, 1, 0.85 * a), 3.0)
			c.draw_circle(_finger2, 12, Color(1, 1, 1, 0.85 * a))
	# upgrade / stratum banner
	if _banner_t >= 0.0 and _banner_t < 2.8:
		var t := _banner_t
		var a2 := minf(t * 5.0, 1.0) * (1.0 - maxf(t - 2.3, 0.0) / 0.5)
		var sc := 1.0 + 0.25 * maxf(0.0, 1.0 - t * 5.0)
		var y := 900.0
		var col := _banner_col
		c.draw_rect(Rect2(0, y - 74, 720, 136), Color(0.08, 0.05, 0.03, 0.82 * a2))
		c.draw_rect(Rect2(0, y - 74, 720, 4), Color(col, a2))
		c.draw_rect(Rect2(0, y + 58, 720, 4), Color(col, a2))
		var fs := int(54 * sc)
		EconDraw.text_c(c, Vector2(360, y - 14), _banner_title, fs, Color(col.lightened(0.3), a2), 8, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(360, y + 34), _banner_sub, 26, Color(1, 0.95, 0.85, a2), 4, Color(0, 0, 0, a2))

# ------------------------------------------------------------------ designation input

func _unhandled_input(e: InputEvent) -> void:
	if tools.mode == DigToolBar.PAN:
		return
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			if card.get_global_rect().has_point(e.position) or tools.get_global_rect().has_point(e.position):
				return
			_drag_from = _screen_to_cell(e.position)
			_drag_to = _drag_from
			_preview.queue_redraw()
		elif _drag_from.x >= 0:
			_apply_rect(_drag_from, _screen_to_cell(e.position), tools.mode == DigToolBar.MARK)
			_drag_from = Vector2i(-1, -1)
			_preview.queue_redraw()
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == 0 and _drag_from.x >= 0:
		_drag_to = _screen_to_cell(e.position)
		_preview.queue_redraw()
		get_viewport().set_input_as_handled()

func _screen_to_cell(p: Vector2) -> Vector2i:
	return WorldData.pos_to_cell(get_viewport().canvas_transform.affine_inverse() * p)

func _cell_to_screen(c: Vector2i) -> Vector2:
	return get_viewport().canvas_transform * WorldData.cell_to_pos(c)

func _apply_rect(a: Vector2i, b: Vector2i, on: bool) -> void:
	var wd := Game.world
	var n := 0
	for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
			var c := Vector2i(x, y)
			if y < wd.surface_y or not wd.is_solid(c) or wd.get_tile(c) == Tiles.BEDROCK:
				continue
			wd.set_flag(c, WorldData.FLAG_DESIGNATED, on)
			n += 1
			if on and not crew.designated.has(c):
				crew.designated.append(c)
			elif not on:
				crew.designated.erase(c)
	if on and n > 0:
		_marked_once = true
		fx.sfx.play("clink", 1.6, -12.0)
	crew._reach_dirty = true

func _draw_preview() -> void:
	if _drag_from.x < 0:
		return
	var ts := float(Tiles.TILE_SIZE)
	var a := Vector2(mini(_drag_from.x, _drag_to.x), mini(_drag_from.y, _drag_to.y)) * ts
	var b := Vector2(maxi(_drag_from.x, _drag_to.x) + 1, maxi(_drag_from.y, _drag_to.y) + 1) * ts
	var col: Color = DigToolBar.COLORS[tools.mode]
	_preview.draw_rect(Rect2(a, b - a), Color(col, 0.18))
	_preview.draw_rect(Rect2(a, b - a), col, false, 1.5)

# ------------------------------------------------------------------ simulation

func _physics_process(delta: float) -> void:
	_frame += 1
	# hit-stop: a hard break freezes the colony for a few frames while the shake lands
	var frozen := fx.hitstop > 0.0
	crew.frozen = frozen
	colony.set_process(not frozen)
	crew.tick(delta)
	terrain.designation.unreachable = crew.unreachable
	_warn_unreachable()
	_blocked_frames = _blocked_frames + 1 if crew.all_blocked() else 0
	_watch_strata()
	_follow_front(delta)

## Tell the player once per marked region that nobody can get to it yet.
func _warn_unreachable() -> void:
	if crew.unreachable.is_empty():
		return
	var key: Vector2i = crew.unreachable.keys()[0]
	if _unreach_warned.has(key):
		return
	for k in crew.unreachable:
		_unreach_warned[k] = true
	econ.toast.show_toast("No way in yet: dig a tunnel to it", "lock", Color("9fb6d8"), 2.4)

## Banner when the dig front first enters a new stratum.
func _watch_strata() -> void:
	var b := Strata.band_at(float(hud.deepest_row() - Game.world.surface_y))
	if b > _band_seen:
		_band_seen = b
		_banner_title = Strata.BANDS[b][1].to_upper()
		_banner_sub = "New stratum reached at %.1f m" % Strata.meters(Strata.BANDS[b][0])
		_banner_col = (Strata.BANDS[b][3] as Color).lightened(0.45)
		_banner_t = 0.0
		fx.sfx.play("chime", 0.7, -2.0)

## While autoplaying, the camera eases toward the dig front (the deepest tile being worked).
func _follow_front(delta: float) -> void:
	if not Game.autoplay or not _follow:
		return
	var front := -1.0
	for a in crew.ants:
		var s: Dictionary = crew.st[a]
		if s.role == "dig" and (s.target as Vector2i).x >= 0:
			front = maxf(front, s.target.y)
	var ts := float(Tiles.TILE_SIZE)
	if front > 0:
		_cam_target.y = maxf(26.0 * ts, (front - 3.0) * ts)
	_cam_target.x = 30.5 * ts
	cam.position = cam.position.lerp(_cam_target, minf(delta * 1.6, 1.0))
	var z := lerpf(cam.zoom.x, _cam_zoom, minf(delta * 1.5, 1.0))
	cam.set_zoom_level(z)
	cam.clamp_to_bounds()

func _process(delta: float) -> void:
	if fx.hitstop <= 0.0 and _banner_t >= 0.0:
		_banner_t += delta
	if not _finger_down:
		_finger_fade = maxf(_finger_fade - delta * 3.0, 0.0)
	_overlay.queue_redraw()

# ------------------------------------------------------------------ autoplay scenario

func _run_script() -> void:
	await _wait(15)
	# 1. the shaft, straight down through the slate shelf
	await _drag(Vector2i(SHAFT_X, NEST.y + 3), Vector2i(SHAFT_X + 2, BAND_BOTTOM), 14)
	await _wait(10)
	# 2. the sugar pocket sealed under the slate: marked, but no way in yet
	await _drag(Vector2i(27, BAND_BOTTOM + 1), Vector2i(35, BAND_BOTTOM + 4), 12)
	# 3. diggers reach the shelf and bounce off while the haulers bank the spoil; buy once both happened
	while _frame < 560 and not (card.affordable() and _blocked_frames > 30):
		await get_tree().physics_frame
	await _wait(6)
	await _tap(card.center_global())
	# 4. once the pocket is open, push the shaft on down toward the next stratum
	while _frame < 600 and hud.deepest_row() < BAND_BOTTOM + 2:
		await get_tree().physics_frame
	await _wait(20)
	await _drag(Vector2i(SHAFT_X + 1, BAND_BOTTOM + 5), Vector2i(SHAFT_X + 2, BAND_BOTTOM + 18), 14)
	# 5. survey what lies below like a player would: PAN tool, pinch out, swipe down the strata, back
	await _wait(30)
	await _tap(tools.seg_center_global(DigToolBar.PAN))
	await _wait(10)
	await _pinch(Vector2(330, 640), 420.0, 160.0, 26)
	await _wait(10)
	for i in 2:
		await _swipe(Vector2(330, 980), Vector2(330, 260), 22)
		await _wait(6)
	await _wait(70)
	for i in 2:
		await _swipe(Vector2(330, 260), Vector2(330, 980), 18)
		await _wait(4)
	await _tap(tools.seg_center_global(DigToolBar.MARK))  # back to work: the camera rejoins the dig front

func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

func _touch(pos: Vector2, pressed: bool, index := 0) -> void:
	var t := InputEventScreenTouch.new()
	t.index = index
	t.position = pos
	t.pressed = pressed
	Input.parse_input_event(t)
	if index == 1:
		_finger2 = pos if pressed else Vector2(-100, -100)
		return
	_finger = pos
	_finger_down = pressed
	_finger_fade = 1.0

func _drag(a: Vector2i, b: Vector2i, frames: int) -> void:
	_touch(_cell_to_screen(a), true)
	var last := _cell_to_screen(a)
	for i in frames:
		await get_tree().physics_frame
		var p := _cell_to_screen(a).lerp(_cell_to_screen(b), float(i + 1) / frames)
		_drag_event(p, p - last)
		last = p
		_finger = p
	await _wait(4)
	_touch(_cell_to_screen(b), false)

func _drag_event(p: Vector2, rel: Vector2, index := 0) -> void:
	var d := InputEventScreenDrag.new()
	d.index = index
	d.position = p
	d.relative = rel
	Input.parse_input_event(d)

## One-finger swipe (pans the camera in PAN mode).
func _swipe(a: Vector2, b: Vector2, frames: int) -> void:
	_touch(a, true)
	var last := a
	for i in frames:
		await get_tree().physics_frame
		var p := a.lerp(b, float(i + 1) / frames)
		_drag_event(p, p - last)
		last = p
		_finger = p
	_touch(b, false)

## Two-finger pinch around a centre, from finger distance d0 to d1.
func _pinch(c: Vector2, d0: float, d1: float, frames: int) -> void:
	_touch(c - Vector2(d0 * 0.5, 0), true, 0)
	_touch(c + Vector2(d0 * 0.5, 0), true, 1)
	for i in frames:
		await get_tree().physics_frame
		var d := lerpf(d0, d1, float(i + 1) / frames)
		_drag_event(c - Vector2(d * 0.5, 0), Vector2.ZERO, 0)
		_drag_event(c + Vector2(d * 0.5, 0), Vector2.ZERO, 1)
		_finger = c - Vector2(d * 0.5, 0)
		_finger2 = c + Vector2(d * 0.5, 0)
	_touch(c - Vector2(d1 * 0.5, 0), false, 0)
	_touch(c + Vector2(d1 * 0.5, 0), false, 1)

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _wait(5)
	_touch(p, false)
