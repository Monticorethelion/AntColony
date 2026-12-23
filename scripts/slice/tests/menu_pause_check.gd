extends SceneTree
## Menu > Pause check: one tap opens the pause card and presses nothing on it, also on tall phones, where
## the card's buttons lie under that finger.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/menu_pause_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "MENU PAUSE PASS" (exit 0) or "MENU PAUSE FAIL" (exit 1).

const SCREENS: Array[Vector2i] = [Vector2i(720, 1280), Vector2i(1080, 2160), Vector2i(1080, 2340)]

var main: Node
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var settings: GDScript = load("res://scripts/core/game_settings.gd")
	settings._loaded = true   # no tips: their cards would take the touches
	settings.tutorials = false
	for screen in SCREENS:
		await _start(screen)
		await _menu_pause("%d x %d" % [screen.x, screen.y])
	print("MENU PAUSE %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _start(screen: Vector2i) -> void:
	if main != null:
		main.queue_free()
		await _frames(3)
	root.size = screen
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # the world needs no drawing: much faster
	root.add_child(main)
	current_scene = main
	await _frames(40)

## The card opens under the finger that asked for it: its release presses nothing there.
func _menu_pause(screen: String) -> void:
	main.menu.open()
	await _frames(20)
	await _tap(main.menu.pause_rect().get_center())
	_check("%s, Menu > Pause: the pause card is up and nothing else" % screen, paused and main.pause.is_open() and not main.settings.is_open())
	main.settings.close()
	main.pause.resume()
	await _frames(20)
	main.pause.open()
	await _frames(5)
	await _tap(main.pause._rects().resume.get_center())
	_check("%s: the next tap on Resume resumes" % screen, not paused and not main.pause.is_open())

func _tap(p: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventScreenTouch.new()
		e.position = root.get_final_transform() * p
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _frames(4)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
