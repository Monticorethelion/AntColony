extends SceneTree
## Resin and lava don't set, and rubble doesn't fall, on top of an ant, the crew at the dig front included.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/crew_block_check.gd -- --dev-tier=5 --dev-bore=380
## Runs scenes/main.tscn with old, thick resin (then lava, then lava quenched by water) at and beside every crew ant.
## Ends with "CREW BLOCK PASS" or "CREW BLOCK FAIL".

const T := 12.0            ## seconds of each

var main: Node
var td: GDScript
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	main.visible = false   # (nothing to look at: runs faster)
	_run()

func _run() -> void:
	await process_frame
	td = load("res://scripts/threats/threat_director.gd")
	main.storm_clock = 1.0e9
	await _wait(3.0)
	_check("a crew of %d is at the front" % main.crew.ants.size(), main.crew.ants.size() > 2)
	await _pour("resin", td.inst.threats[3], "resin", Tiles.ORE_AMBER, false)
	await _pour("lava", td.inst.threats[5], "lava", Tiles.BASALT, false)
	await _pour("lava in water", td.inst.threats[5], "lava", Tiles.OBSIDIAN, true)
	var kit: GDScript = load("res://scripts/threats/c_kit.gd")
	var under: Array = main.crew.ants.filter(func(a: Node) -> bool: return kit.can_fill(main, a.cell))
	_check("rubble falls on %d of the crew" % under.size(), under.is_empty())
	print("CREW BLOCK %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _pour(what: String, threat: Node, field: String, sets_to: int, wet: bool) -> void:
	var blocks: Array[Vector2i] = []
	var count := func(c: Vector2i) -> void:
		if main.world.get_tile(c) == sets_to:
			blocks.append(c)
	main.world.tile_changed.connect(count)
	var caught := {}
	var end: float = main.time + T
	var next := 0.0
	while main.time < end:
		if main.time >= next:
			next = main.time + 0.5
			for a: Node in main.crew.ants:
				for c: Vector2i in [a.cell, a.cell + Vector2i.LEFT, a.cell + Vector2i.RIGHT]:
					if main.world.is_open(c):
						threat.get(field)[c] = 1.0
						threat.age[c] = 60.0
						if wet:
							main.sim.add_water(c, 0.3)
		await _wait(0.0)
		for a: Node in main.crew.ants:
			if main.world.is_solid(a.cell):
				caught[a] = true
				main.world.set_tile(a.cell, Tiles.AIR)   # (let out, for the rest of the test)
	main.world.tile_changed.disconnect(count)
	for c in blocks:   # (room again for the next one)
		main.world.set_tile(c, Tiles.AIR)
	_check("%s: %d blocks set, %d of the crew inside one" % [what, blocks.size(), caught.size()], not blocks.is_empty() and caught.is_empty())

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _wait(secs: float) -> void:
	var end: float = main.time + secs
	await process_frame
	while main.time < end:
		td.inst._card = null   # (threats wait while a card is up, and nobody is here to put it away)
		td.inst._card_q.clear()
		await process_frame
	td.inst._card = null
	td.inst._card_q.clear()
