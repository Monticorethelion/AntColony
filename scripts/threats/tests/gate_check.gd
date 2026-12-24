extends SceneTree
## A Beetle Gate keeps its word when the colony digs on: a beetle held there can still be bitten and gives up.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/gate_check.gd -- --dev-tier=3 --dev-bore=241
## Runs scenes/main.tscn with the bore two rows above the end of the beetle nests' reach. A beetle rams a
## gate, the colony digs past that row and the nests fall asleep. Ends with "GATE PASS" or "GATE FAIL".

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
	await _until(func() -> bool: return td.inst.threats.get(2) != null and td.inst.threats[2].active, 3.0)
	await _wait(1.0)   # (every ant has had its first thought)
	var game: Node = root.get_node("Game")
	for r: String in ["iron", "stone", "sugar"]:
		game.add_res(r, 200)
	var t: Node = td.inst.threats[2]
	var nest: Dictionary = t.nests[0]
	for n: Dictionary in t.nests:
		if n.mouth.y > nest.mouth.y:
			nest = n
	var broke_in := func() -> bool:
		if nest.state == "dig":
			nest.dig_t = 9.0   # (their digging, cut short)
		return nest.state == "open"
	_check("the beetles break in", await _until(broke_in, 40.0))
	_check("a gate stands in their tunnel", nest.path.any(func(c: Vector2i) -> bool: return td.inst.place_now("beetle_gate", c) == ""))
	nest.raid_t = 0.1
	_check("it holds a beetle", await _until(func() -> bool: return not t._held.is_empty(), 30.0))
	if ok:
		await _dig_on(t, t._held.keys()[0])
	_done()

func _dig_on(t: Node, beetle: Node) -> void:
	for y in range(242, 246):
		main.world.apply_dig(Vector2i(BORE_X, y), 1e9, 99)
	_check("the nests fall asleep", await _until(func() -> bool: return not t.active, 1.0))
	var guard: Node = main.js.ants[0]
	main.js.assign(guard, "guard")
	var hp: float = beetle.hp
	var bite := func() -> bool:
		guard.stop()
		guard.place(beetle.cell)
		return false
	await _until(bite, 2.0)
	_check("a guard's bites hurt it: hp %.1f, before %.1f" % [beetle.hp, hp], beetle.hp < hp - 1.0)
	main.js.assign(guard, "idle")
	_check("it gives up and leaves", await _until(func() -> bool: return not is_instance_valid(beetle) or not beetle.is_threat(), 10.0))

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("GATE %s" % ("PASS" if ok else "FAIL"))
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
