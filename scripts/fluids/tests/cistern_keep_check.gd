extends SceneTree
## The colony's own digging leaves the rock of a cistern's tank alone, ore or not; the player may still dig there.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/cistern_keep_check.gd
## Runs scenes/main.tscn: a cistern in the nest shaft where the game offers one, walls behind a bite already
## marked, sugar in the rock of its tank. Ends with "CISTERN KEEP PASS" or "CISTERN KEEP FAIL".

const T := 90.0            ## seconds the colony has to dig the sugar beside the tank

var main: Node
var ok := true
var dug: Array[Vector2i] = []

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
	for i in 20:
		await process_frame
	main.storm_clock = 1.0e9
	root.get_node("Game").resources["dirt"] = 100
	while main.js.count("idle") > 0:
		main.js.assign_nearest("dig")
	main.world.tile_dug.connect(func(c: Vector2i, _o: int) -> void: dug.append(c))
	var at: Vector2i = main.water_play.rain_spot(36, 22, 24)
	var side: Vector2i = main.water_tools.shaft_side(at)
	var edge := at
	while main.world.is_open(edge + side):
		edge += side
	main._widen(edge, Vector2i.DOWN)     # (what a bite down the shaft there leaves behind)
	_check("the wall is marked for widening", main.js.dig_marks.has(edge + side))
	main.water_tools.set_tool("drain")
	main.water_tools.apply_tool(at)
	main.water_tools.apply_tool(at)
	_check("a cistern stands at %s, its tank in the wall" % at, main.sim.is_drain(at))
	for y in [-2, 1, 2]:                 # (sugar in the tank's rock, and right above and below it)
		main.world.set_tile(edge + side + Vector2i(0, y), Tiles.ORE_SUGAR)
	var left := func() -> Array: return [-2, 1, 2].filter(func(y: int) -> bool: return main.world.is_solid(edge + side + Vector2i(0, y)))
	await _until(func() -> bool: return not main.sim.is_drain(at) or left.call() == [1], T)
	_check("it still stands, with %d tiles dug by the colony" % dug.size(), main.sim.is_drain(at))
	_check("of the sugar only the tank's is left: rows %s" % [left.call()], left.call() == [1])
	main.js.designate_dig(edge + side)
	await _until(func() -> bool: return not main.sim.is_drain(at), T)
	_check("marked by the player, the wall is dug and the cistern goes", main.world.is_open(edge + side) and not main.sim.is_drain(at))
	print("CISTERN KEEP ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _until(done: Callable, secs: float) -> void:
	var end: float = main.time + secs
	while main.time < end and not done.call():
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
