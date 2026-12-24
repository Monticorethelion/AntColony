extends SceneTree
## The view goes back down after a Seal picked for a storm, but only while that tool is in hand: a cistern
## built later, somewhere else, leaves the view where it is.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/seal_glide_check.gd -- x
## Runs scenes/main.tscn. Ends with "SEAL GLIDE PASS" (exit 0) or "SEAL GLIDE FAIL" (exit 1).

const SHAFT := Rect2i(30, 20, 2, 130)
const GALLERY := Rect2i(20, 118, 25, 2)
const FIRST := Vector2i(30, 60)      ## where the player digs when the storm comes
const LATER := Vector2i(30, 118)     ## and much later
const CISTERN := Vector2i(38, 119)
const MOUTH := Vector2i(36, 12)

var main: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _play(0.5)
	root.get_node("Game").add_res("dirt", 100)
	for r: Rect2i in [SHAFT, GALLERY]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				main.world.set_tile(Vector2i(x, y), Tiles.AIR)
	main._set_front(FIRST, true)
	_look(FIRST)
	await _pick_seal()
	_check("a storm comes: Seal takes the view up to the nest mouth", _row() < 30)
	main.bar.set_water_mode(false)
	main.storm_clock = 400.0
	await _play(0.5)
	main._front = LATER
	_look(LATER)
	main.bar.set_water_mode(true)
	main.bar.set_tool("w_drain")
	var was := _row()
	for i in 2:
		main.water_tools.apply_tool(CISTERN)
	_check("a cistern is built by row %d" % was, main.sim.drains.size() == 1)
	await _play(4.0)
	_check("the view stays there (row %d)" % _row(), absi(_row() - was) < 10)
	main.bar.set_water_mode(false)
	_look(LATER)
	was = _row()
	await _pick_seal()
	_check("the next storm: Seal takes the view up again", _row() < 30)
	for i in 2:
		main.water_tools.apply_tool(main._seal_snap(MOUTH))
	_check("the mouth is sealed", main._neck_sealed())
	await _play(4.0)
	_check("the view goes back down (row %d)" % _row(), _row() > was / 2)   # (a glide this long stops a little short)
	print("SEAL GLIDE %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _pick_seal() -> void:
	main.storm_clock = 40.0
	await _play(0.3)
	main.bar.set_water_mode(true)   # (Water opens with Seal in hand)
	await _play(3.0)

func _look(c: Vector2i) -> void:
	main.cam.stop_follow()
	main._cam_goal = Vector2(-1, -1)
	main._return_t = -1.0
	main.cam.position = Vector2(c) * 16.0
	main.cam.clamp_to_bounds()

func _row() -> int:
	return int(main.cam.position.y / 16.0)

func _play(secs: float) -> void:
	var end: float = main.time + secs
	while main.time < end:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
