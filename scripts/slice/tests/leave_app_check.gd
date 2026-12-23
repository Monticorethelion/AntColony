extends SceneTree
## Leaving check: a player who leaves the app with Help or Settings open comes back to the pause card alone,
## and its buttons do what they say.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/leave_app_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "LEAVE APP PASS" (exit 0) or "LEAVE APP FAIL" (exit 1).

var main: Node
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
	await _frames(40)
	for way: Array in [["pause", "help"], ["pause", "settings", "help"], ["pause", "settings"], ["menu", "help"]]:
		for button: String in ["settings", "resume"]:
			await _leave_app(way, button)
	print("LEAVE APP %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

## Leave the app with this page open and come back; then press this button on the pause card.
func _leave_app(way: Array, button: String) -> void:
	var name := " > ".join(way.map(func(s: String) -> String: return s.capitalize()))
	if way[0] == "pause":
		main.pause.open()
		await _frames(5)
		await _tap(main.pause._rects()[way[1]].get_center())
		if way.size() > 2:
			await _tap(main.settings._rects().help.get_center())
	else:
		main._on_menu("help")
		await _frames(5)
	_check("%s is open" % name, main.settings.help.visible if way[-1] == "help" else main.settings.is_open(), true)
	main.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	main.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await _frames(5)
	_check("%s, back in the app: the pause card is up alone" % name, paused and main.pause.is_open() and not main.settings.is_open() and not main.settings.help.visible)
	await _tap(main.pause._rects()[button].get_center())
	if button == "settings":
		_check("%s, back in the app, Settings: shows Settings" % name, main.settings.is_open() and not main.settings.help.visible)
		main.settings.close()
		await _frames(3)
		_check("%s, and closing them leads back to the pause card" % name, paused and main.pause.is_open())
	else:
		_check("%s, back in the app, Resume: the game runs with nothing over it" % name, not paused and not main.settings.is_open() and not main.settings.help.visible)
	_resume_all()
	await _frames(5)

func _resume_all() -> void:
	main.settings.help.visible = false
	main.settings._open = false
	main.settings.visible = false
	main.pause.resume()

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

func _check(what: String, ok: bool, quiet := false) -> void:
	if not (ok and quiet):
		print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
