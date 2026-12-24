extends SceneTree
## A nest that stayed dry through a storm gets its "stayed dry" sugar, also once the bore has passed a lake.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/dry_storm_check.gd -- --dev-tier=3
## Runs scenes/main.tscn: the bore goes down past the Rustvein lake, the nest mouth is sealed, and storm 2
## comes and is cut short. Ends with "DRY PASS" or "DRY FAIL".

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
	await _secs(0.3)
	load("res://scripts/threats/threat_director.gd").inst.process_mode = Node.PROCESS_MODE_DISABLED
	var game: Node = root.get_node("Game")
	for y in range(26, 141):
		for x in [36, 37]:
			main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)
	game.resources["dirt"] = 100
	game.resources["sugar"] = 0      # (no food that could spoil under the galleries' thin roofs)
	game.resources["fungus"] = 0
	main._one_tap_seal()
	await _secs(2.0)
	_check("the mouth is sealed", main._neck_sealed())
	_check("the lake beside the bore is full: %.0f" % main.sim.mass_underground(), main.sim.mass_underground() > 20.0)
	main._storms = 1
	main.storm_clock = 0.1
	await _secs(10.0)
	_check("storm 2 is raging", main._storms == 2 and main.weather.intensity > 0.5)
	main.weather.stop_storm()
	for i in 20:
		if main.weather.state == 0:
			break
		await _secs(0.5)
	var r: Dictionary = main.storms.report()
	_check("nothing was lost and it stayed dry: %s, %.1f water" % [r, main.storms.peak_wet], r.dry)
	_check("STAYED DRY! is shown: %s" % [main._caption], main._caption[0] == "STAYED DRY!")
	_check("and pays sugar: %d" % game.resources["sugar"], game.resources["sugar"] >= 4)
	for i in 40:   # once the rain that seeped in has run off
		if main._bore_pits.is_empty():
			break
		await _secs(1.0)
	_check("the storm's sump at the bottom of the bore is gone again", main._bore_pits.is_empty())
	print("DRY ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _secs(s: float) -> void:
	var end: float = main.time + s
	while main.time < end:
		await process_frame
