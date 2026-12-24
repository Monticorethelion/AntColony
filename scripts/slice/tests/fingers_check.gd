extends SceneTree
## Pause check: a finger that was down when the game paused does nothing after Resume.
##   godot --headless --path . -s res://scripts/slice/tests/fingers_check.gd
## Real touches, with the pause opened by Back and by leaving the app (where the system takes the touches away).
## Ends with "FINGERS PASS" (exit 0) or "FINGERS FAIL" (exit 1).

const A := Vector2(250, 400)
const B := Vector2(450, 500)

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
	root.add_child(main)
	current_scene = main
	main.js.self_running = false   # the colony hands out no jobs of its own while + is watched
	await _frames(40)
	for leave: bool in [false, true]:
		var way := "leaving the app" if leave else "Back"
		await _pinch(leave, way)
		await _plus(leave, way)
		await _placing(leave, way)   # (last: its fault deafens the buttons the others need)
	print("FINGERS %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

## Two fingers on the view while a build is being placed: the buttons still work afterwards.
func _placing(leave: bool, way: String) -> void:
	var td: Node = load("res://scripts/threats/threat_director.gd").inst
	td.arm(td.BUILDS.keys()[0])
	await _frames(5)
	await _touch(A, true, 0)
	await _touch(B, true, 1)
	await _pause_and_resume(leave, [A, B])
	td.disarm()
	await _tap(main.bar.button_center("extra", "menu"))
	await _frames(20)
	_check("two fingers while placing, %s: one tap opens the menu" % way, main.menu.is_open())
	main.menu.close()
	await _frames(20)

## Two fingers zooming: one finger moves the view afterwards, it does not zoom.
func _pinch(leave: bool, way: String) -> void:
	main.bar.set_tool("look")
	main.cam.position.y -= 150.0   # open sky under the fingers, not rock to bite
	await _frames(5)
	await _touch(A, true, 0)
	await _touch(B, true, 1)
	await _pause_and_resume(leave, [A, B])
	var zoom: float = main.cam.zoom.x
	var p := Vector2(300, 300)
	await _touch(p, true, 0)
	for i in 10:
		var e := InputEventScreenDrag.new()
		e.position = root.get_final_transform() * (p + Vector2(0, 20))
		e.relative = root.get_final_transform().basis_xform(Vector2(0, 20))
		p.y += 20.0
		await _send(e)
	await _touch(p, false, 0)
	_check("a pinch, %s: one finger keeps the zoom (%.2f -> %.2f)" % [way, zoom, main.cam.zoom.x], is_equal_approx(zoom, main.cam.zoom.x))

## A finger resting on a job's +: no more ants move after it is gone.
func _plus(leave: bool, way: String) -> void:
	while main.js.count("dig") > 1:
		main.js.unassign_one("dig")
	await _frames(30)
	var plus: Vector2 = main.bar.button_center("plus", "dig")
	await _touch(plus, true, 0)
	var dig: int = main.js.count("dig")
	await _pause_and_resume(leave, [plus])
	await _frames(90)
	_check("holding +, %s: no ant is moved (Dig %d -> %d)" % [way, dig, main.js.count("dig")], dig > 1 and main.js.count("dig") == dig)

func _pause_and_resume(leave: bool, fingers: Array) -> void:
	if leave:
		main.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	for i in 3:   # (Back first puts away what is open)
		if not main.pause.is_open():
			main.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(3)
	for i in fingers.size():
		await _touch(fingers[i], false, i, leave)
	if leave:
		main.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check("the game is paused", paused and main.pause.is_open(), true)
	await _tap(main.pause._rects().resume.get_center())
	_check("the game goes on", not paused, true)
	await _frames(5)

func _tap(p: Vector2) -> void:
	await _touch(p, true, 0)
	await _touch(p, false, 0)

func _touch(p: Vector2, down: bool, finger: int, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = root.get_final_transform() * p
	e.pressed = down
	e.canceled = canceled
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, ok: bool, quiet := false) -> void:
	if not (ok and quiet):
		print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
