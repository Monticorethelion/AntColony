extends SceneTree
## What a threat has let out goes on once its layer is far behind: resin sets, haze thins out, mites crawl off.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/leftover_check.gd -- --dev-tier=10 --dev-bore=2800
## Runs scenes/main.tscn with the colony far below the first layers. Resin, spores, lava, gas and a mite lie
## where they were when their threats fell asleep. Ends with "LEFTOVER PASS" or "LEFTOVER FAIL".

const BORE_X := 36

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
	await _until(func() -> bool: return td.inst.threats.get(10) != null, 3.0)
	var on: Dictionary = td.inst.threats
	td.inst._deepest = on[10].bot_row + td.TRAIL + 2   # (the colony has dug on past the gas too)
	await _wait(0.5)
	_check("the five layers are asleep", [3, 4, 5, 7, 10].all(func(tier: int) -> bool: return not on[tier].active))
	var at := {}
	for tier: int in [3, 4, 5, 7, 10]:
		at[tier] = Vector2i(BORE_X, td.band_rows(tier).x + 40)
	on[3].resin[at[3]] = 0.9
	on[4].gas[at[4]] = 0.9
	on[5].lava[at[5]] = 0.9
	on[10].gas[at[10]] = 0.9
	on[7]._vault_open = at[7]
	on[7]._to_spawn = 1
	on[7]._spawn_one()
	var mite: Vector2 = on[7].mites[0].p
	await _wait(3.0)
	_check("the resin runs down: %s" % on[3].resin, float(on[3].resin.get(at[3], 0.0)) < 0.6)
	_check("the spores spread: %.2f" % on[4].gas.get(at[4], 0.0), float(on[4].gas.get(at[4], 0.0)) < 0.6)
	_check("the lava runs down: %s" % on[5].lava, float(on[5].lava.get(at[5], 0.0)) < 0.6)
	_check("the gas spreads: %.2f" % on[10].gas.get(at[10], 0.0), float(on[10].gas.get(at[10], 0.0)) < 0.6)
	_check("the mite crawls on", on[7].mites.is_empty() or on[7].mites[0].p.distance_to(mite) > 4.0)
	await _until(func() -> bool: return on[7].mites.is_empty(), 60.0)
	_check("and is gone in the end", on[7].mites.is_empty())
	print("LEFTOVER %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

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
