extends SceneTree
## An Iron Awning catches the drops of the drip it stands right under, where the threat's marker points.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/awning_check.gd -- --dev-tier=13 --dev-bore=4600
## Runs scenes/main.tscn with a tall hall beside the bore, builds the awning on the marker and looks for
## glowing slag on the floor below and for burned ants. Ends with "AWNING PASS" or "AWNING FAIL".

const DROPS := 3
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
	await _until(func() -> bool: return td.inst.threats.get(13) != null and not td.inst.threats[13].drips.is_empty(), 5.0)
	var game: Node = root.get_node("Game")
	for r: String in ["iron", "amber"]:
		game.add_res(r, 200)
	var rain: Node = td.inst.threats[13]
	var drip: Vector2i = rain.focus_cell()
	_check("the marker points at a drip", rain.drips.has(drip))
	_check("without an awning the drops reach the floor", await _slag_after_drops(rain, drip))
	_check("an awning stands there", td.inst.place_now("iron_awning", drip) == "")
	await _wait(0.1)
	_check("now none of %d does" % DROPS, not await _slag_after_drops(rain, drip))
	rain.burns = 0
	await _slag_after_drops(rain, drip, main.js.ants[0])
	_check("an ant on the spot stays unhurt", rain.burns == 0)
	_done()

## Lets DROPS drops leave this drip, with `ant` standing on the spot; true once slag glows on the floor below.
func _slag_after_drops(rain: Node, drip: Vector2i, ant: Node = null) -> bool:
	rain.drops.clear()
	rain.slag.clear()
	var beads := {"fell": 0, "t": 0.0}
	var fell := func() -> bool:
		if not rain.drips.has(drip):   # (drips move on by themselves)
			rain.drips[drip] = {"t": 0.0, "next": 0.5, "fy": drip.y}
		var bead: Dictionary = rain.drips[drip]
		bead.next = minf(bead.next, 0.5)   # (sooner)
		if bead.t < beads.t:
			beads.fell += 1
		beads.t = bead.t
		if is_instance_valid(ant):
			ant.stop()
			ant.place(drip)
		return beads.fell >= DROPS
	_check("%d drops fell" % DROPS, await _until(fell, 16.0))
	return await _until(func() -> bool: return rain.slag.keys().any(func(c: Vector2i) -> bool: return c.x == drip.x), 3.0)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("AWNING %s" % ("PASS" if ok else "FAIL"))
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
