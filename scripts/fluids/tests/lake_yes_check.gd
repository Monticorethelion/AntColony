extends SceneTree
## A yes to opening a lake lasts as long as the mark it was given with: once that mark is taken back, the next
## one on the wall is asked about again. A pinch is no yes at all.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/lake_yes_check.gd -- --dev-tier=3
## Real touches in scenes/main.tscn, at the Rustvein lake as in lake_mark_check.gd. Ends with "YES PASS" or "YES FAIL".

const START := Vector2i(45, 128)    ## the end of the gallery, in the rock beside the lake

var main: Node
var play: Node
var js: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _frames(20)
	main.storm_clock = 1.0e9
	play = main.water_play
	js = main.js
	js.self_running = false       # nobody else marks or digs
	js.set_physics_process(false)
	for y in range(26, START.y + 1):
		for x in [36, 37]:
			main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)
	for x in range(38, START.x):
		main.world.apply_dig(Vector2i(x, START.y), 1.0e6, 99)
	await _frames(60)
	var wall := START
	while wall.x < START.x + 20 and not play.lake_wall(wall):
		wall.x += 1
	for i in 4:                   # (left alone, the view drifts off again)
		main._glide_to(WorldData.cell_to_pos(wall), main.PLAY_ZOOM, 0.3)
		await _frames(40)
	main.bar.set_tool("dig")

	await _stroke(wall)
	_check("a stroke into the wall %s is asked about" % wall, not js.dig_marks.has(wall) and play._armed == wall)
	await _tap(wall)
	_check("a tap there is the yes", js.dig_marks.has(wall))
	main.bar.set_tool("cancel")
	await _pinch(wall)
	_check("a pinch with Clear in hand leaves the mark, and asks nothing", js.dig_marks.has(wall) and play._armed.x < 0)
	await _tap(wall)
	_check("Clear takes the mark back", not js.dig_marks.has(wall))
	main.bar.set_tool("dig")
	await _stroke(wall)
	_check("the next stroke is asked about again", not js.dig_marks.has(wall) and play._armed == wall)
	await _pinch(wall)
	_check("a pinch that begins on the wall marks nothing", not js.dig_marks.has(wall))
	await _stroke(wall)
	_check("and was no yes", not js.dig_marks.has(wall) and play._armed == wall)
	await _tap(wall)
	_check("a tap still is", js.dig_marks.has(wall))
	main.world.apply_dig(wall, 1.0e6, 99)
	await _frames(3)
	_check("dug through, the lake breaks in", play._breach_t >= 0.0)
	print("YES %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _stroke(to: Vector2i) -> void:
	await _touch(START, true)
	for x in range(START.x + 1, to.x + 1):
		var e := InputEventScreenDrag.new()
		e.position = _at(Vector2i(x, START.y))
		await _send(e)
	await _touch(to, false)

func _tap(c: Vector2i) -> void:
	await _touch(c, true)
	await _touch(c, false)

func _pinch(c: Vector2i) -> void:
	await _touch(c, true)
	await _touch(c + Vector2i(-4, 9), true, 1)
	await _touch(c + Vector2i(-4, 9), false, 1)
	await _touch(c, false)

func _at(c: Vector2i) -> Vector2:
	return root.get_final_transform() * main._cell_screen(c)

func _touch(c: Vector2i, down: bool, finger := 0) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = _at(c)
	e.pressed = down
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
