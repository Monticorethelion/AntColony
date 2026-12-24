extends SceneTree
## "Seal the nest mouth" on the first storm's card leaves the water tool in hand as it was: the one the bar
## shows still builds.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/card_seal_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "CARD SEAL PASS" (exit 0) or "CARD SEAL FAIL" (exit 1).

const SHAFT := Rect2i(30, 20, 2, 16)
const GALLERY := Rect2i(20, 34, 25, 2)
const MOUTH := Vector2i(36, 12)      ## the middle of the 3-wide nest mouth

var main: Node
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
	await _frames(40)
	root.get_node("Game").add_res("dirt", 200)
	main.js.self_running = false
	for r: Rect2i in [SHAFT, GALLERY]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				main.world.set_tile(Vector2i(x, y), Tiles.AIR)
	await _frames(5)
	var open := {}
	for x in range(MOUTH.x - 2, MOUTH.x + 3):
		open[x] = main.world.get_tile(Vector2i(x, MOUTH.y))
	for tool: String in ["w_drain", "w_slope", "w_seal"]:
		for x: int in open:
			main.world.set_tile(Vector2i(x, MOUTH.y), open[x])
		var spot := _floor()
		main.storm_prompt._dismissed = false
		main.storm_clock = 40.0
		main.bar.set_water_mode(true)
		main.bar.set_tool(tool)
		await _frames(120)
		_check("%s in hand, the storm card is up" % tool, main.storm_prompt.showing() and main.bar.tool == tool)
		await _tap(main.storm_prompt._btn().get_center())
		_check("%s: the card's button seals the nest mouth" % tool, main._neck_sealed())
		_check("%s: the bar still shows it" % tool, main.bar.tool == tool)
		main.storm_clock = 400.0
		var was := _built()
		for i in 2:
			main._cam_goal = Vector2(-1, -1)
			main._return_t = -1.0
			main.cam.stop_follow()
			main.cam.position = Vector2(spot) * 16.0
			main.cam.clamp_to_bounds()
			main.cam.force_update_scroll()
			await _tap(main._cell_screen(spot))
		_check("%s: and two taps in a gallery build it" % tool, _built() != was)
	print("CARD SEAL %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## A free floor tile of the gallery: one that takes a cistern takes any other water tool.
func _floor() -> Vector2i:
	var tools: Node = main.water_tools
	for x in range(GALLERY.position.x + 3, GALLERY.end.x - 3):
		tools._clear_pending()
		tools.tool = "drain"
		tools.apply_tool(Vector2i(x, GALLERY.end.y - 1))
		if absi(x - SHAFT.position.x) > 3 and tools.ghost_cell().x >= 0:
			tools._clear_pending()
			tools.tool = ""
			return Vector2i(x, GALLERY.end.y - 1)
	return Vector2i(-1, -1)

func _built() -> Array:
	return [main.world.tiles.count(Tiles.BUILT_WALL), main.sim.drains.size(), main.sim.gutters.size()]

func _tap(p: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventScreenTouch.new()
		e.position = root.get_final_transform() * p
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _frames(2)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
