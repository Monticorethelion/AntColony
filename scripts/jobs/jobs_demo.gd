extends Node2D
## Demo scene for the jobs piece. Builds the world, a 12-ant colony and the jobs UI.
## With --autoplay a scripted player uses REAL input events (Input.parse_input_event) to pick tools,
## paint a staircase + chamber, staff diggers/haulers, wall the nest roof and plant a rally flag.

var js: JobsSystem
var bar: JobsBar
var hud: JobsHud
var cam: CameraRig
var finger: Node2D
var _finger_pos := Vector2(-100, -100)
var _finger_down := false
var _finger_t := 9.0

func _ready() -> void:
	Game.reset()
	Game.setup_world()
	Game.dig_power = 3.0          # demo pacing: a colony with a few dig-speed upgrades
	Game.add_res("dirt", 3)      # a little starting stock
	var view := WorldView.new()
	add_child(view)
	view.setup(Game.world)

	var overlay := JobsOverlay.new()
	add_child(overlay)
	var ant_layer := Node2D.new()
	ant_layer.name = "Ants"
	add_child(ant_layer)

	cam = CameraRig.new()
	add_child(cam)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -300, Game.world.width * ts, Game.world.height * ts + 300 + JobsBar.PANEL_H)
	cam.set_zoom_level(2.9)
	cam.position = Vector2(36.3 * ts, 318.0)
	cam.clamp_to_bounds()

	js = JobsSystem.new()
	js.name = "Jobs"
	add_child(js)
	js.setup(Game.world, ant_layer)
	js.spawn_ants(12)
	for a in js.ants:
		a.speed = 72.0       # demo pacing (core default 40 px/s)
	overlay.setup(js)

	var labels_layer := CanvasLayer.new()
	labels_layer.layer = 5
	add_child(labels_layer)
	var labels := JobsLabels.new()
	labels_layer.add_child(labels)
	labels.setup(js)

	var ui := CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	bar = JobsBar.new()
	ui.add_child(bar)
	bar.setup(js)
	hud = JobsHud.new()
	ui.add_child(hud)
	hud.setup(js, bar)

	var input := JobsInput.new()
	add_child(input)
	input.setup(js, bar, cam)
	overlay.input = input

	if Game.autoplay:
		var fl := CanvasLayer.new()
		fl.layer = 20
		add_child(fl)
		finger = Node2D.new()
		finger.draw.connect(_draw_finger)
		fl.add_child(finger)
		_autoplay()

func _process(delta: float) -> void:
	_finger_t += delta
	if finger:
		finger.queue_redraw()

# ---------------------------------------------------------------- scripted player

func _draw_finger() -> void:
	var a := 1.0 if _finger_down else clampf(1.0 - _finger_t / 0.5, 0.0, 1.0)
	if a <= 0.0:
		return
	finger.draw_circle(_finger_pos, 26.0, Color(1, 1, 1, 0.22 * a))
	finger.draw_arc(_finger_pos, 26.0, 0, TAU, 32, Color(1, 1, 1, 0.8 * a), 3.0)
	if not _finger_down:
		finger.draw_arc(_finger_pos, 26.0 + (1.0 - a) * 24.0, 0, TAU, 32, Color(1, 1, 1, 0.5 * a), 2.0)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _touch(p: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = p
	e.pressed = pressed
	Input.parse_input_event(e)
	_finger_pos = p
	_finger_down = pressed
	_finger_t = 0.0

func _drag_event(p: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = p
	e.relative = rel
	Input.parse_input_event(e)
	_finger_pos = p

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _frames(3)
	_touch(p, false)
	await _frames(4)

func _tap_ui(kind: String, id: String) -> void:
	await _tap(bar.button_center(kind, id))

## Press on the first cell, drag through the rest (screen-space lerp), release.
func _drag_cells(cells: Array, frames: int) -> void:
	var pts: Array[Vector2] = []
	for c in cells:
		pts.append(_cell_screen(c))
	_touch(pts[0], true)
	await _frames(2)
	var last := pts[0]
	var seg_frames := maxi(1, frames / (pts.size() - 1))
	for s in range(1, pts.size()):
		for i in range(1, seg_frames + 1):
			var p := pts[s - 1].lerp(pts[s], float(i) / seg_frames)
			_drag_event(p, p - last)
			last = p
			await _frames(1)
	await _frames(2)
	_touch(last, false)
	await _frames(3)

func _idle_ant_screen() -> Vector2:
	var best: Ant = null
	for a in js.ants:
		if a.job == JobsDef.IDLE and (best == null or a.position.x > best.position.x):
			best = a
	return _cell_screen(best.cell) if best else Vector2.ZERO

func _autoplay() -> void:
	await _frames(20)
	# 1) Mark a staircase down from the nest, then a chamber at its foot.
	await _tap_ui("tool", JobsDef.TOOL_DIG)
	await _drag_cells([Vector2i(33, 15), Vector2i(37, 19)], 16)
	await _drag_cells([Vector2i(38, 19), Vector2i(44, 19)], 9)
	await _drag_cells([Vector2i(44, 20), Vector2i(37, 20)], 9)
	await _drag_cells([Vector2i(37, 21), Vector2i(44, 21)], 9)
	# A side tunnel that runs into a root: too tough at tier 0, so it is flagged and skipped.
	await _drag_cells([Vector2i(36, 16), Vector2i(40, 16)], 8)
	Capture.shot("jobs_marked")
	# 2) Staff it: "+" grabs the idle ant nearest the work.
	for i in 4:
		await _tap_ui("plus", JobsDef.DIG)
	# 3) Lemmings-style: arm Haul, then tap two ants.
	await _tap_ui("card", JobsDef.HAUL)
	for i in 2:
		await _frames(4)
		await _tap(_idle_ant_screen())
	# 4) Rain is coming: wall over the open nest crater with dirt.
	hud.show_toast("Rain coming! Wall over the nest.", 0)
	await _tap_ui("tool", JobsDef.TOOL_BUILD)
	await _drag_cells([Vector2i(26, 11), Vector2i(34, 11)], 14)
	for i in 2:
		await _tap_ui("plus", JobsDef.BUILD)
	# 5) Rally point by the stairs, one guard.
	await _tap_ui("tool", JobsDef.TOOL_FLAG)
	await _tap(_cell_screen(Vector2i(37, 18)))
	await _tap_ui("plus", JobsDef.GUARD)
	await _tap_ui("tool", JobsDef.TOOL_LOOK)
	await _frames(150)
	Capture.shot("jobs_digging")
	# 6) Spoil piles up and the Haul card pulses: put the idle ants on hauling.
	for i in 3:
		await _tap_ui("plus", JobsDef.HAUL)
	await _frames(300)
	Capture.shot("jobs_late")
