extends SceneTree
## The colony's own digging leaves the ground alone that an answer from Menu > Build needs, ore or not; the
## player may still have it dug.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/build_keep_check.gd -- --dev-tier=15 --dev-bore=5790 --dev-rich
## Runs scenes/main.tscn. Each answer is built in a gallery in its layer, with sugar in the rock round it and
## diggers beside it. Ends with "BUILD KEEP PASS" or "BUILD KEEP FAIL".

const BUILDS := {2: ["beetle_gate"], 3: ["drip_tray", "smelter"], 4: ["spore_curtain"], 5: ["ember_door"], 7: ["larder", "pit"], 9: ["humidifier"], 13: ["ingot_mold"]}
const SPANS := ["beetle_gate", "spore_curtain", "ember_door"]   ## fill a tunnel of four at most: built in one of four
const RES := ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]
const T := 20.0            ## seconds the colony has to dig six tiles round each

var main: Node
var js: Node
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
	js = main.js
	td = load("res://scripts/threats/threat_director.gd")
	await _until(func() -> bool: return td.inst.threats.get(13) != null, 3.0)
	main.storm_clock = 1.0e9
	while js.count("idle") > 0:
		js.assign_nearest("dig")
	for tier: int in BUILDS:
		var y: int = td.band_rows(tier).x + 10
		for id: String in BUILDS[tier]:
			while not _virgin(y):
				y += 1
			await _one(id, y)
			y += 14
	print("BUILD KEEP %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## Solid ground all round where the gallery at row y goes.
func _virgin(y: int) -> bool:
	for yy in range(y - 9, y + 7):
		for x in range(38, 49):
			if main.world.is_open(Vector2i(x, yy)):
				return false
	return true

func _one(id: String, y: int) -> void:
	for x in range(38, 46):
		_dig(Vector2i(x, y))
		_dig(Vector2i(x, y - 1))
		if id in SPANS:
			_dig(Vector2i(x, y - 2))
			_dig(Vector2i(x, y - 3))
	main._front = Vector2i(43, y)
	js.stash = Vector2i(43, y)
	for r: String in RES:
		root.get_node("Game").add_res(r, 400)
	for i in 2:
		await process_frame
	var why := ""
	for x in range(41, 45):
		if id == "beetle_gate":   # (the tool wants beetles to have broken in there first)
			td.inst.placed_list.append({"id": id, "cell": Vector2i(x, y), "data": {"cells": [Vector2i(x, y)], "hp": 1.0, "max": 1.0, "hit": -9.0, "vertical": true}})
		else:
			why = td.inst.place_now(id, Vector2i(x, y))
		if why == "":
			break
	if why != "":
		_check("%s is built: '%s'" % [id, why], false)
		return
	var e: Dictionary = td.placed(id).back()
	var c: Vector2i = e.cell
	var ore: Array[Vector2i] = []
	for dy in range(-4, 5):
		for dx in range(-1, 2):
			if main.world.is_solid(c + Vector2i(dx, dy)):
				ore.append(c + Vector2i(dx, dy))
				main.world.set_tile(ore.back(), Tiles.ORE_SUGAR)
	var n := func() -> int: return ore.filter(func(o: Vector2i) -> bool: return main.world.is_open(o)).size()
	await _work(c, func() -> bool: return not td.placed(id).has(e) or n.call() >= 6)
	_check("%s %s, with %d of %d tiles of sugar round it dug" % [id, "stands" if td.placed(id).has(e) else "is gone", n.call(), ore.size()], td.placed(id).has(e) and n.call() >= 3)
	if id == "pit":
		main.sim.add_water(c, 1.0)
		main.deep_flood.dig_sump(c)
		await _until(func() -> bool: return not main.deep_flood.busy(), 3.0)
		_check("and when a sump is cut where it stands in water", td.placed(id).has(e))
		js.designate_dig(c + Vector2i.DOWN)
		await _work(c, func() -> bool: return not td.placed(id).has(e))
		_check("its floor marked by the player, it is dug and the pit goes", not td.placed(id).has(e))
	td.remove_placed(e)
	for o in ore:   # (no more work here)
		if main.world.is_solid(o):
			main.world.set_tile(o, Tiles.BEDROCK)

## The colony digs as it likes, with its diggers kept in the gallery at c.
func _work(c: Vector2i, done: Callable) -> void:
	for i in int(T):
		for a: Node in js.ants:
			if a.job == "dig" and (a.carrying != "" or absi(a.cell.y - c.y) > 6):
				a.carrying = ""
				a.stop()
				js.brains[a].reset()
				a.place(js.nearest_walkable(c + Vector2i(1 if i % 2 == 0 else -1, 0), 3))
		if await _until(done, 1.0):
			return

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
