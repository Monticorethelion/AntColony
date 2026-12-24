extends SceneTree
## With an answer from Menu > Build in hand, a pinch builds nothing and costs nothing; two taps still build it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/build_pinch_check.gd -- x
## Real touches in scenes/main.tscn, with the Smelter. Ends with "BUILD PINCH PASS" or "BUILD PINCH FAIL".

const APART := Vector2(-200, 0)   ## px between the two fingers

var main: Node
var game: Node
var td: Node
var ok := true

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	await _frames(40)
	game = root.get_node("Game")
	td = load("res://scripts/threats/threat_director.gd").inst
	game.dig_tier = 2
	game.upgrades["mandibles"] = 2   # (the Smelter opens with them)
	for r: String in td.BUILDS.smelter.cost:
		game.add_res(r, 200)
	var spot := _spot()
	_check("there is room for a Smelter at %s" % spot, spot.x >= 0)
	main.cam.position = Vector2(spot) * 16.0
	main.cam.clamp_to_bounds()
	main.cam.force_update_scroll()
	var at: Vector2 = main._cell_screen(spot)
	for first_up: int in [0, 1]:   # which of the two fingers lifts first
		td.arm("smelter")
		var stock: Dictionary = game.resources.duplicate()
		for i in 2:
			await _pinch(at, first_up)
		_check("two pinches (finger %d lifts first) build nothing" % first_up, td.placed_list.is_empty())
		_check("... and cost nothing", td.BUILDS.smelter.cost.keys().all(func(r: String) -> bool: return game.resources[r] >= stock[r]))
		_check("... and the Smelter is still in hand", td._arm == "smelter")
	td.arm("smelter")
	for i in 2:
		await _touch(at, true, 0)
		await _touch(at, false, 0)
	_check("two taps build it", td.placed_list.size() == 1)
	print("BUILD PINCH %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _spot() -> Vector2i:
	for y in 60:
		for x in main.world.width:
			var c := Vector2i(x, y)
			var why: Variant = td.BUILDS.smelter.can_place.call(c)
			if ((why is bool and why) or (why is String and why == "")) and td._near_ok(c):
				return c
	return Vector2i(-1, -1)

## One finger lands beside the spot and slides, the other one lands on the spot and rests.
func _pinch(at: Vector2, first_up: int) -> void:
	var a := at + APART
	await _touch(a, true, 0)
	await _touch(at, true, 1)
	for i in 5:
		a.x -= 9.0
		var e := InputEventScreenDrag.new()
		e.position = root.get_final_transform() * a
		e.relative = root.get_final_transform().basis_xform(Vector2(-9, 0))
		await _send(e)
	for finger: int in [first_up, 1 - first_up]:
		await _touch(a if finger == 0 else at, false, finger)

func _touch(p: Vector2, down: bool, finger: int) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = root.get_final_transform() * p
	e.pressed = down
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(3)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
