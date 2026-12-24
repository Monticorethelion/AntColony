extends SceneTree
## A cistern goes when the rock its tank lies in is dug away: it does not hang on in mid-air and count.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/cistern_floor_check.gd
## Runs scenes/main.tscn: a cistern on the hall's floor and one across the nest shaft, both built with the Water
## tool. Rock beside their tanks is dug first, then the tanks' own. Ends with "CISTERN PASS" or "CISTERN FAIL".

const FLOOR := Vector2i(33, 16)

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
	for i in 20:
		await process_frame
	root.get_node("Game").resources["dirt"] = 100
	var hung: Vector2i = main.water_play.rain_spot(36, 22, 24)
	for c in [FLOOR, hung]:
		main.water_tools.set_tool("drain")
		main.water_tools.apply_tool(c)
		main.water_tools.apply_tool(c)
	var side: Vector2i = main.sim.tank_dir.get(main.world.idx(hung), Vector2i.ZERO)
	_check("two cisterns stand, at %s and in the shaft at %s" % [FLOOR, hung],
		main.sim.is_drain(FLOOR) and main.sim.is_drain(hung) and side.x != 0 and main.water_play.count() == 2)
	if ok:
		var edge := hung
		while main.world.is_open(edge + side):
			edge += side
		_dig(FLOOR + Vector2i(-1, 1))
		_dig(FLOOR + Vector2i(0, 4))
		_dig(edge + Vector2i(side.x, 2))
		_check("both stay while the rock beside their tanks is dug", main.water_play.count() == 2)
		_dig(FLOOR + Vector2i(0, 1))
		_check("with its floor dug away, the first is gone", not main.sim.is_drain(FLOOR) and main.water_play.count() == 1)
		_dig(edge + side)
		_check("with its wall dug away, the second is gone", not main.sim.is_drain(hung) and main.water_play.count() == 0)
	print("CISTERN ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _dig(c: Vector2i) -> void:
	main.world.apply_dig(c, 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
