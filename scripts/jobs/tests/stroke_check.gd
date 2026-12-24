extends SceneTree
## Stroke check: a Mark stroke marks the tiles under the finger on every screen size, also when it starts
## where a tap bites (the dig face) or far from any tunnel.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/stroke_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "STROKE PASS" (exit 0) or "STROKE FAIL" (exit 1).

const SIZES: Array[Vector2i] = [Vector2i(720, 1280), Vector2i(1080, 1920), Vector2i(1440, 3120)]

var main: Node
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var settings: GDScript = load("res://scripts/core/game_settings.gd")
	settings._loaded = true   # no tips: their cards would take the touches
	settings.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false      # the world needs no drawing: much faster
	root.add_child(main)
	current_scene = main
	main.js.self_running = false   # nobody else marks or digs
	main.js.set_physics_process(false)
	for size in SIZES:
		root.size = size
		await _frames(30)
		var face: Vector2i = main._shaft_face()
		await _stroke("from the dig face", face, Vector2i(-5, 0), size)
		await _stroke("from far off", face + Vector2i(-7, 4), Vector2i(5, 0), size)
	print("STROKE %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _stroke(what: String, from: Vector2i, by: Vector2i, size: Vector2i) -> void:
	for c: Vector2i in main.js.dig_marks.keys():
		main.js.clear_marks(c)
	main.bar.set_tool("dig")
	await _frames(90)   # (the view comes to rest)
	var screen := root.get_final_transform()
	var a: Vector2 = screen * main._cell_screen(from)
	var b: Vector2 = screen * main._cell_screen(from + by)
	await _touch(a, true)
	for i in 10:
		var e := InputEventScreenDrag.new()
		e.position = a.lerp(b, (i + 1) / 10.0)
		e.relative = (b - a) / 10.0
		await _send(e)
	await _touch(b, false)
	var line := Rect2i(from, Vector2i.ONE).merge(Rect2i(from + by, Vector2i.ONE)).grow(2)   # (a bite eases the view along a little)
	var on := 0
	var off: Array[Vector2i] = []
	for c: Vector2i in main.js.dig_marks:
		if line.has_point(c):
			on += 1
		else:
			off.append(c)
	_check("%s, %s: %d marks on the stroke, elsewhere %s" % [size, what, on, off], on > 0 and off.is_empty())

func _touch(p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = p
	e.pressed = down
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
