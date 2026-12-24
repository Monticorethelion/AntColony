extends SceneTree
## The storm strip warns of another hole to the sky while it lets rain in, and stops once the player has shut it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/leak_sign_check.gd
## Runs scenes/main.tscn: a second hole leads into the nest shaft, the mouth is sealed, then the hole is walled
## off with the Seal tool two rows down, and the wall is taken out again. Ends with "LEAK PASS" or "LEAK FAIL".

const HOLE := Rect2i(20, 12, 1, 4)
const WAY_IN := Rect2i(20, 15, 14, 1)
const WALL := Vector2i(20, 14)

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
	await _frames(20)
	root.get_node("Game").resources["dirt"] = 100
	for r: Rect2i in [HOLE, WAY_IN]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)
	main._one_tap_seal()
	await _frames(5)
	_check("the mouth is sealed, the other hole is not", main._neck_sealed() and _warns())
	main.water_tools.set_tool("seal")
	main.water_tools.apply_tool(WALL)
	main.water_tools.apply_tool(WALL)
	await _frames(5)
	_check("it has a wall now", main.world.is_solid(WALL))
	_check("the strip no longer warns of it", not _warns())
	main.world.set_tile(WALL, Tiles.AIR)
	await _frames(5)
	_check("with the wall gone it warns again", _warns())
	print("LEAK ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _warns() -> bool:
	return main.seal_status._leaking()

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
