extends SceneTree
## Bone mites hatch from the rock, not from a wall the player built, and their warning ends with their vault.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/vault_check.gd -- --dev-tier=7 --dev-bore=1100
## Runs scenes/main.tscn: a gallery in the Bonebed with two seals in it, built with the Water tool. Then a
## rattling vault goes away without a bite. Ends with "VAULT PASS" or "VAULT FAIL".

const ROW := 1080
const SEALS := [52, 60]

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
	main.storm_clock = 1.0e9
	var w: Object = main.world
	for x in range(38, 64):
		for y in [ROW, ROW + 1]:
			w.apply_dig(Vector2i(x, y), 1.0e6, 99)
	await _until(func() -> bool: return td.inst.threats.get(7) != null and td.inst.threats[7].active, 3.0)
	await _wait(1.0)
	var mites: Node = td.inst.threats[7]
	root.get_node("Game").add_res("dirt", 60)
	main.water_tools.set_tool("seal")
	for x: int in SEALS:
		main.water_tools.apply_tool(Vector2i(x, ROW))
		main.water_tools.apply_tool(Vector2i(x, ROW))
	main.water_tools.set_tool("")
	_check("the seals stand", SEALS.all(func(x: int) -> bool: return w.get_tile(Vector2i(x, ROW)) == Tiles.BUILT_WALL))
	await _wait(1.0)
	var built := 0
	var rock := 0
	for i in 300:
		var v: Array = mites._find_vault()
		if not v.is_empty():
			if w.get_tile(v[0]) == Tiles.BUILT_WALL:
				built += 1
			else:
				rock += 1
	_check("300 times the mites pick a vault: %d in rock, %d in a built wall" % [rock, built], rock > 0 and built == 0)

	mites._clock = 0.0
	_check("a vault rattles", await _until(func() -> bool: return mites._warn_t >= 0.0, 10.0))
	w.set_tile(mites.vault, Tiles.AIR)
	_check("it is gone, and so is its warning", await _until(func() -> bool: return mites.status() == "", 2.0))
	mites._clock = minf(mites._clock, 0.5)   # (over a minute, played short)
	_check("the next vault rattles in its time", await _until(func() -> bool: return mites._warn_t >= 0.0 and w.is_solid(mites.vault), 10.0))
	print("VAULT %s" % ("PASS" if ok else "FAIL"))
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
