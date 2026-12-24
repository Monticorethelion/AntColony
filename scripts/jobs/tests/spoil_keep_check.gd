extends SceneTree
## The store keeps enough clay and stone for everything still on sale, not only for the shop's cards.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/spoil_keep_check.gd -- x
## Runs scenes/main.tscn late in the game, with every shop card bought: loads of clay and stone lie by
## the store, and haulers must bring in enough for a Diver and an Ember door before they pack the rest into
## the floor. Ends with "KEEP PASS" or "KEEP FAIL".

const LOADS := 40

var main: Node
var game: Node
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
	await process_frame
	game = root.get_node("Game")
	var js: Node = main.js
	var shop: GDScript = load("res://scripts/economy/upgrade_defs.gd")
	for id: String in shop.IDS:
		game.upgrades[id] = shop.max_level(id)
	var lava: Node = load("res://scripts/threats/t05_lava.gd").new()   # (its band is far below: not loaded yet)
	main.get_node("Threats").layer.add_child(lava)
	lava.setup(main)
	main.get_node("Threats").known[5] = true
	for res: String in ["clay", "stone"]:
		game.resources[res] = 0
	for a in js.ants:
		js.assign(a, "haul")
	for i in LOADS:
		game.pickups.add(js.depot, "clay" if i % 2 == 0 else "stone", 1)
	var end: float = js.time + 40.0
	while js.time < end and not game.pickups.items.is_empty():
		await physics_frame
	await create_timer(3.0).timeout   # (the last loads land)
	_enough("a Diver", load("res://scripts/evolution/castes.gd").cost("diver"), "clay")
	_enough("an Ember door", load("res://scripts/threats/threat_director.gd").BUILDS["ember_door"].cost, "stone")
	print("KEEP %s, %d pieces packed into the floor" % ["PASS" if ok else "FAIL", js.packed_total])
	quit(0 if ok else 1)

func _enough(what: String, cost: Dictionary, res: String) -> void:
	var have: int = game.get_res(res)
	var good: bool = have >= int(cost[res])
	print("  %s %s wants %d %s, the store has %d" % ["ok  " if good else "FAIL", what, cost[res], res, have])
	ok = ok and good
