extends SceneTree
## The colony goes on working when the floor under the nest store is dug away.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/store_floor_check.gd -- x
## Runs scenes/main.tscn: the ants dig a marked pit below the store, builders raise a wall from the
## store's dirt, and marked earth is still dug once the nest mouth is sealed. Ends with "STORE PASS"
## or "STORE FAIL".

const PIT: Array[Vector2i] = [Vector2i(33, 17), Vector2i(34, 17), Vector2i(35, 17), Vector2i(33, 18), Vector2i(34, 18), Vector2i(35, 18)]
const WALL: Array[Vector2i] = [Vector2i(36, 21), Vector2i(37, 21)]
const MOUTH := Vector2i(36, 12)
const EARTH := Vector2i(38, 20)

var main: Node
var js: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await process_frame
	js = main.js
	await _until(func() -> bool: return false, 2.0)
	for c in PIT:
		js.designate_dig(c)
	_check("the pit below the store is dug", await _until(func() -> bool: return PIT.all(main.world.is_open), 40.0))
	root.get_node("Game").add_res("dirt", 20)
	for i in 2:
		js.assign_nearest("build")
	for c in WALL:
		js.designate_build(c)
	_check("builders raise a wall from the store's dirt", await _until(func() -> bool: return WALL.all(main.world.is_solid), 25.0))
	for c in WALL:
		main.world.set_tile(c, 0)   # out of the way again: the shaft is the way down
	main.water_tools.set_tool("seal")
	for i in 2:   # (the second tap confirms)
		main.water_tools.apply_tool(MOUTH)
	main.water_tools.set_tool("")
	await _until(func() -> bool: return false, 2.0)
	_check("the nest mouth is sealed", main._neck_sealed())
	js.designate_dig(EARTH)
	_check("marked earth is dug behind the seal", await _until(func() -> bool: return main.world.is_open(EARTH), 25.0))
	print("STORE %s, store cell %s, %d cells in reach" % ["PASS" if ok else "FAIL", js.depot, js.reach(true).size()])
	quit(0 if ok else 1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

## Lets the game run until `done` or for `secs`; true once done.
func _until(done: Callable, secs: float) -> bool:
	var end: float = js.time + secs
	while js.time < end:
		if done.call():
			return true
		await physics_frame
	return done.call()
