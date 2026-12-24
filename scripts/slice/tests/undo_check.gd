extends SceneTree
## Undo takes back all of what the finger just did: a stroke that Back or a call cut short, and a whole vein.
## A touch on it that Android takes away is no tap.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/undo_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "UNDO PASS" (exit 0) or "UNDO FAIL (n)" (exit 1).

const FROM := Vector2(200, 500)

var main: Node
var js: Node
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
	for way: String in ["Back", "a call", "a new layer's reveal"]:
		_look(Vector2i(20, 30))
		main.bar.set_tool("dig")
		await _stroke(way)
		var drawn: int = js.dig_marks.size()
		_check("a stroke cut short by %s: its %d marks stay, with an Undo" % [way, drawn], drawn > 4 and main.undo.visible)
		await _undo()
		_check("... which takes them all back", js.dig_marks.is_empty())
	await _stroke("")
	var marks: Array = js.dig_marks.keys()
	main.bar.set_tool("cancel")
	await _stroke("Back")
	_check("Clear cut short by Back: an Undo too", js.dig_marks.size() < marks.size() and main.undo.visible)
	await _undo()
	_check("... which brings the marks back", js.dig_marks.size() == marks.size() and js.dig_marks.has_all(marks))
	for c: Vector2i in marks:
		js.unmark(c)

	main.bar.set_tool("dig")
	var c := Vector2i(20, 32)
	for y in range(c.y - 1, c.y + 4):
		for x in range(c.x - 2, c.x + 5):
			main.world.set_tile(Vector2i(x, y), Tiles.SOIL)
	var vein: Array[Vector2i] = [c, c + Vector2i(1, 0), c + Vector2i(2, 0), c + Vector2i(2, 1), c + Vector2i(1, 1)]
	for v in vein:
		main.world.set_tile(v, Tiles.ROOT)
	_look(c)
	await _touch(main._cell_screen(c), true)
	await _touch(main._cell_screen(c), false)
	_check("a tap on a vein marks its %d tiles" % vein.size(), js.dig_marks.size() == vein.size())
	_check("Undo counts them all: '%s'" % main.undo._label(), main.undo.visible and main.undo._label() == "Undo %d marks" % vein.size())
	var at: Vector2 = main.undo.get_global_rect().get_center()
	await _touch(at, true)
	await _touch(at, false, true)
	_check("a touch on it that is taken away undoes nothing", js.dig_marks.size() == vein.size() and main.undo.visible)
	await _undo()
	_check("a tap takes back the whole vein", js.dig_marks.is_empty())
	print("UNDO %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

## One long stroke down; `cut` ends it before the finger lifts.
func _stroke(cut: String) -> void:
	main.undo.put_away()
	var p := FROM
	await _touch(p, true)
	for i in 12:
		p.y += 14.0
		await _drag(p)
	match cut:
		"Back":
			main.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		"a call":
			main.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			main.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		"a new layer's reveal":
			main.input.blocked = true
			await _drag(p + Vector2(0, 14))
			main.input.blocked = false
	await _frames(3)
	await _touch(p, false, cut == "a call")
	if main.pause.is_open():
		var at: Vector2 = main.pause._rects().resume.get_center()
		await _touch(at, true)
		await _touch(at, false)
	await _frames(5)

func _undo() -> void:
	if main.undo.visible:
		var at: Vector2 = main.undo.get_global_rect().get_center()
		await _touch(at, true)
		await _touch(at, false)

func _look(c: Vector2i) -> void:
	main.cam.stop_follow()
	main._cam_goal = Vector2(-1, -1)
	main._return_t = -1.0
	main.cam.set_zoom_level(2.2)
	main.cam.position = Vector2(c) * 16.0
	main.cam.clamp_to_bounds()
	main.cam.force_update_scroll()

func _touch(p: Vector2, down: bool, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * p
	e.pressed = down
	e.canceled = canceled
	await _send(e)

func _drag(p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.position = root.get_final_transform() * p
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

func _check(what: String, good: bool) -> void:
	print("  %s  %s" % ["ok  " if good else "FAIL", what])
	if not good:
		failed += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame
