extends SceneTree
## The threat sign warns of a magma tide and of ants that faint, also after the Furnace was answered.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/tide_sign_check.gd -- --dev-tier=11 --dev-bore=3420
## Runs scenes/main.tscn with a wide cavern dug at the front and a Cooling Vent in it, waits for "Heat
## under control" and lets a tide rise. Ends with "TIDE PASS" or "TIDE FAIL".

const CALM := "Heat under control"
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
	for y in range(3412, 3418):
		for x in range(22, 47):
			main.world.set_tile(Vector2i(x, y), 0)
	await _until(func() -> bool: return td.inst.threats.get(11) != null and td.inst.threats[11].phase >= 2, 3.0)
	var game: Node = root.get_node("Game")
	for r: String in ["stone", "iron"]:
		game.add_res(r, 200)
	var heat: Node = td.inst.threats[11]
	heat._tide_clock = 99.0
	_check("a vent stands", td.inst.place_now("cool_vent", Vector2i(36, 3405)) == "")
	heat._calm_t = 39.5   # (the 40 s without a faint, cut short)
	await _until(func() -> bool: return heat.resolved, 2.0)
	_check("the heat is answered: \"%s\"" % heat.status(), heat.status() == CALM)

	heat._tide_clock = 0.1
	for stage: Array in [[0, "a tide is coming"], [1, "it rises"], [2, "it stands high"]]:
		await _until(func() -> bool: return not heat.tide.is_empty() and heat.tide.stage == stage[0], 15.0)
		await _wait(0.5)
		_check("%s: \"%s\"" % [stage[1], heat.status()], "Magma tide" in heat.status())
	_check("it runs off", await _until(func() -> bool: return heat.tide.is_empty(), 15.0))

	var ant: Node = main.js.ants[0]
	ant.place(Vector2i(36, 3300))
	heat.heat[ant] = 1.0
	await _until(func() -> bool: return heat.faint.has(ant), 1.0)
	_check("an ant faints: \"%s\"" % heat.status(), "fainted" in heat.status())
	await _until(func() -> bool: return heat.faint.is_empty(), 10.0)
	_check("and wakes: \"%s\"" % heat.status(), heat.status() == CALM)
	_done()

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("TIDE %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _wait(secs: float) -> void:
	await _until(func() -> bool: return false, secs)

## Lets the game run until `done` or for `secs`; true once done.
func _until(done: Callable, secs: float) -> bool:
	var end: float = main.time + secs
	while main.time < end:
		td.inst._card = null   # (threats wait while a card is up, and nobody is here to put it away)
		td.inst._card_q.clear()
		if done.call():
			return true
		await process_frame
	return done.call()
