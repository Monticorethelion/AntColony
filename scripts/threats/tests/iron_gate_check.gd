extends SceneTree
## Chitin Armour III, "Iron gate: raiders give up", also turns back the beetles from the Rustvein nests.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/iron_gate_check.gd -- --dev-tier=4 --dev-bore=130 --threat-only=2
## Runs scenes/main.tscn, lets a nest break in and send a beetle while nobody is on guard. Ends with
## "ARMOUR PASS" or "ARMOUR FAIL".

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
	var game: Node = root.get_node("Game")
	game.upgrades["armour"] = 3
	game.resources["sugar"] = 40
	for a: Node in main.js.ants:
		main.js.assign(a, "idle")
	var t: Node = td.inst.threats[2]
	var beetle_out := func() -> bool:
		for n: Dictionary in t.nests:
			if n.state == "dig":
				n.dig_t = 9.0   # (their digging, cut short)
			elif n.state == "open":
				n.raid_t = minf(n.raid_t, 0.1)
		return not t.raiders.is_empty()
	_check("a beetle comes out of a nest", await _until(beetle_out, 60.0))
	if ok:
		var beetle: Node = t.raiders[0].r
		var took := [0]
		var over := func() -> bool:
			if not is_instance_valid(beetle):
				return true
			took[0] = maxi(took[0], beetle.loot)
			return not beetle.is_threat()
		_check("it turns back within 5 s", await _until(over, 5.0))
		await _until(over, 60.0)
		_check("and took %d sugar" % took[0], took[0] == 0)
	_done()

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("ARMOUR %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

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
