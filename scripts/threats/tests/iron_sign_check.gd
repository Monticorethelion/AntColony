extends SceneTree
## The threat sign says "Iron rain tamed" only while the drops burn nobody.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/iron_sign_check.gd -- --dev-tier=13 --dev-bore=4600
## Runs scenes/main.tscn with a tall hall beside the bore and one Iron Awning, waits for the sign to call
## the rain tamed and puts an ant under a drip in the open. Ends with "IRON PASS" or "IRON FAIL".

const AWNING := Vector2i(36, 4595)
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
	for y in range(4585, 4601):
		for x in range(18, 35):
			main.world.set_tile(Vector2i(x, y), 0)
	await _until(func() -> bool: return td.inst.threats.get(13) != null and td.inst.threats[13].phase >= 2, 3.0)
	var game: Node = root.get_node("Game")
	for r: String in ["iron", "amber"]:
		game.add_res(r, 200)
	var rain: Node = td.inst.threats[13]
	_check("an awning stands", td.inst.place_now("iron_awning", AWNING) == "")
	rain._calm_t = 44.5   # (the 45 s without a burn, cut short)
	await _until(func() -> bool: return rain.resolved, 2.0)
	_check("the rain is answered: \"%s\"" % rain.status(), "tamed" in rain.status())

	var ant: Node = main.js.ants[0]
	var under_a_drip := func() -> bool:
		if rain.burns > 0:
			return true   # (the drop may have killed it)
		for c: Vector2i in rain.drips:
			if absi(c.x - AWNING.x) > 3:   # (the awning does not reach that far)
				rain.drips[c].next = minf(rain.drips[c].next, 0.5)
				ant.stop()
				ant.place(c + Vector2i(0, 2))
				break
		return false
	_check("a drop burns an ant", await _until(under_a_drip, 20.0))
	_check("the sign says so: \"%s\"" % rain.status(), "tamed" not in rain.status())
	rain._calm_t = 44.5
	await _wait(1.0)
	_check("and is calm again after 45 s without a burn: \"%s\"" % rain.status(), "tamed" in rain.status())
	_done()

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("IRON %s" % ("PASS" if ok else "FAIL"))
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
