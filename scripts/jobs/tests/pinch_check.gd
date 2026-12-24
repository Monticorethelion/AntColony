extends SceneTree
## Pinch check: two fingers zoom and move the view, whatever tool is in hand, and change nothing in the
## earth; one finger still marks at once.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/pinch_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "PINCH PASS" (exit 0) or "PINCH FAIL" (exit 1).

var main: Node
var js: Node
var near: Vector2i            ## earth by a tunnel that a tap marks (and does not bite)
var far: Vector2i             ## earth no tunnel touches: a plain tap there marks nothing
var shaft: Vector2i           ## open tunnel
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var settings: GDScript = load("res://scripts/core/game_settings.gd")
	settings._loaded = true   # no tips: their cards would take the touches
	settings.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # the world needs no drawing: much faster
	root.add_child(main)
	current_scene = main
	js = main.js
	js.self_running = false       # nobody else marks or digs
	js.set_physics_process(false)
	await _frames(40)
	far = main._shaft_face() + Vector2i(-7, 4)
	shaft = main._shaft_face() + Vector2i(0, -6)
	_start("dig")
	near = _markable()
	print("  a tap marks %s, a tap on %s is held back: %s" % [near, far, main.tap_would_strand(_at(far))])
	await _one_finger()
	await _two_fingers()
	for tool: String in ["w_seal", "w_drain", "w_slope"]:
		await _water(tool)
	print("PINCH %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _one_finger() -> void:
	_start("dig")
	await _touch(_at(near), true, 0)
	_check("Mark: the tile is marked while the finger is still down", js.dig_marks.has(near))
	await _touch(_at(near), false, 0)
	_start("build")
	await _touch(_at(shaft), true, 0)
	_check("Wall: the tile is planned while the finger is still down", js.build_marks.has(shaft))
	await _touch(_at(shaft), false, 0)
	_start("cancel")
	js.designate_dig(near)
	await _touch(_at(near), true, 0)
	_check("Clear: the mark is gone while the finger is still down", js.dig_marks.is_empty())
	await _touch(_at(near), false, 0)
	_start("dig")
	var p := _at(near)
	await _touch(p, true, 0)
	for i in 6:
		await _move(p, Vector2(-16, 0), 0)
		p.x -= 16.0
	var drawn: Array = js.dig_marks.keys()
	await _touch(p + Vector2(200, 100), true, 1)
	await _touch(p + Vector2(200, 100), false, 1)
	await _touch(p, false, 0)
	_check("Mark: a long stroke stays when a second finger comes down after it (%d marks)" % drawn.size(), drawn.size() > 4 and js.dig_marks.has_all(drawn))

func _two_fingers() -> void:
	for drift: float in [0.0, 20.0]:   # px the first finger slides before the second one lands
		var way := " (the first finger slides a little)" if drift > 0.0 else ""
		_start("dig")
		await _pinch(near, drift, "Mark" + way)
		_check("Mark: a pinch marks nothing" + way, js.dig_marks.is_empty())
		_start("dig")
		await _pinch(far, drift, "Mark, far from a tunnel" + way)
		_check("Mark: a pinch far from any tunnel marks nothing" + way, js.dig_marks.is_empty())
		_start("build")
		await _pinch(shaft, drift, "Wall" + way)
		_check("Wall: a pinch plans nothing" + way, js.build_marks.is_empty())
		_start("cancel")
		for dx in range(-1, 2):
			js.designate_dig(near + Vector2i(dx, 0))
		js.designate_build(shaft)
		js.build_marks[shaft] = 0.5   # half built
		js.set_guard_flag(shaft)
		var was := [js.dig_marks.duplicate(), js.build_marks.duplicate(), js.guard_flag]
		await _pinch(near, drift, "Clear" + way)
		await _pinch(shaft, drift, "Clear on a wall" + way)
		_check("Clear: a pinch rubs out nothing" + way, [js.dig_marks, js.build_marks, js.guard_flag] == was)

## The water tools show a ghost at the first tap and build at the second one.
func _water(tool: String) -> void:
	var tools: Node = main.water_tools
	root.get_node("Game").add_res("dirt", 20)
	_start(tool)
	tools._clear_pending()   # (Cistern comes with a ghost)
	var was := _water_built()
	for first_up: int in [0, 1]:
		for i in 2:
			await _pinch_on(shaft, first_up)
		_check("%s: two pinches build nothing (finger %d lifts first)" % [tool, first_up], _water_built() == was)
	for i in 2:
		await _tap_on(shaft)
	var built := _water_built()
	_check("%s: two taps build it" % tool, built != was)
	var at := shaft
	if tool == "w_slope":   # (it settles on the floor below)
		while main.sim.gutter_dir(at) == 0 and at.y < shaft.y + 14:
			at.y += 1
	await _pinch_on(at, 0, 60)
	_check("%s: a pinch that rests on it doesn't mark it for removal" % tool, tools._remove_prev.is_empty())
	_look()
	await _touch(_at(at), true, 0)
	await _frames(60)
	await _touch(_at(at), false, 0)
	_check("%s: one finger that rests on it does" % tool, not tools._remove_prev.is_empty())
	await _tap_on(at)
	_check("%s: a tap then takes it away" % tool, _water_built() == was)

func _water_built() -> Array:
	return [main.world.tiles.count(Tiles.BUILT_WALL), main.sim.drains.size(), main.sim.gutters.size()]

func _tap_on(c: Vector2i) -> void:
	_look()
	await _touch(_at(c), true, 0)
	await _touch(_at(c), false, 0)

## A pinch whose second finger rests on this tile while the first one slides.
func _pinch_on(c: Vector2i, first_up: int, rest := 0) -> void:
	_look()
	var p: Array[Vector2] = [_at(c) + Vector2(-200, 0), _at(c)]
	await _touch(p[0], true, 0)
	await _touch(p[1], true, 1)
	for i in 3:
		await _move(p[0], Vector2(-9, 0), 0)
		p[0].x -= 9.0
	await _frames(rest)
	await _touch(p[first_up], false, first_up)
	await _touch(p[1 - first_up], false, 1 - first_up)

func _markable() -> Vector2i:
	for dy in range(-8, 4):
		for dx in range(-6, 7):
			var c: Vector2i = main._shaft_face() + Vector2i(dx, dy)
			if main.world.is_solid(c) and not main.tap_would_strand(_at(c)) and main.strike.pick(_at(c)).x < 0:
				return c
	return js.NO_CELL

func _start(tool: String) -> void:
	for c: Vector2i in js.dig_marks.keys() + js.build_marks.keys():
		js.clear_marks(c)
	js.guard_flag = js.NO_CELL
	main.bar.set_tool(tool)
	_look()

func _look() -> void:
	main.cam.set_zoom_level(2.2)
	main.cam.position = Vector2(main._shaft_face()) * 16.0
	main.cam.clamp_to_bounds()
	main.cam.force_update_scroll()

## Two fingers land one after the other, the first one on this tile, and move apart.
func _pinch(c: Vector2i, drift: float, what: String) -> void:
	var a := _at(c)
	await _touch(a, true, 0)
	if drift > 0.0:
		await _move(a, Vector2(-drift, 0), 0)
		a.x -= drift
	var b := a + Vector2(200, 160)
	await _touch(b, true, 1)
	var zoom: float = main.cam.zoom.x
	for i in 3:   # (one finger rests: only the other one moves)
		await _move(b, Vector2(14, 14), 1)
		b += Vector2(14, 14)
	_check("%s: the pinch zooms (%.2f -> %.2f)" % [what, zoom, main.cam.zoom.x], main.cam.zoom.x > zoom)
	await _touch(a, false, 0)
	await _touch(b, false, 1)
	main.cam.set_zoom_level(2.2)

func _at(c: Vector2i) -> Vector2:
	return main._cell_screen(c)

func _touch(p: Vector2, down: bool, finger: int) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = root.get_final_transform() * p
	e.pressed = down
	await _send(e)

func _move(from: Vector2, by: Vector2, finger: int) -> void:
	var e := InputEventScreenDrag.new()
	e.index = finger
	e.position = root.get_final_transform() * (from + by)
	e.relative = root.get_final_transform().basis_xform(by)
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(3)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
