extends SceneTree
## An answer from Menu > Build goes when the ground it needs is dug away: none stays in mid-air and counts.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/air_build_check.gd -- --dev-tier=15 --dev-bore=5790 --dev-rich
## Runs scenes/main.tscn. Each answer is built in a short gallery in its layer. Rock near it is dug first, then
## what it stands on or hangs between. Ends with "AIR BUILD PASS" or "AIR BUILD FAIL".

const BUILDS := {3: ["drip_tray"], 4: ["spore_curtain"], 5: ["ember_door"], 7: ["larder", "pit"], 9: ["humidifier"], 13: ["ingot_mold"]}
const RES := ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]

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
	await _until(func() -> bool: return td.inst.threats.get(13) != null, 3.0)
	main.storm_clock = 1.0e9
	for tier: int in BUILDS:
		var y: int = td.band_rows(tier).x + 40
		for id: String in BUILDS[tier]:
			await _one(id, y)
			y += 14
	print("AIR BUILD %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _one(id: String, y: int) -> void:
	for x in range(38, 46):
		_dig(Vector2i(x, y))
		_dig(Vector2i(x, y - 1))
	main._front = Vector2i(43, y)
	for r: String in RES:
		root.get_node("Game").add_res(r, 400)
	for i in 2:
		await process_frame
	var why := ""
	for x in range(41, 45):
		why = td.inst.place_now(id, Vector2i(x, y))
		if why == "":
			break
	if why != "":
		_check("%s is built: '%s'" % [id, why], false)
		return
	var e: Dictionary = td.placed(id).back()
	var c: Vector2i = e.cell
	_dig(c + Vector2i(-2, 1))
	_check("%s stays while rock beside it is dug" % id, td.placed(id).has(e))
	var msg: Node = main._msg_line
	msg._queue.clear()   # (it holds four, and a game that starts this deep has more to say)
	for yy in range(y - 6, y + 6):
		for x in range(38, 47):
			_dig(Vector2i(x, yy))
	_check("%s is gone with its ground" % id, not td.placed(id).has(e))
	var line: String = "%s lost" % td.BUILDS[id].label
	_check("and the player is told", (msg._queue + [msg._cur]).any(func(q: Dictionary) -> bool: return str(q.get("text", "")).begins_with(line)))

func _dig(c: Vector2i) -> void:
	main.world.apply_dig(c, 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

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
