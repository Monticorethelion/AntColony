extends SceneTree
## A lake nobody has opened is no flood: no flood sign, no sump and no pump takes its water through the rock.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/shut_lake_check.gd -- --dev-tier=3
## Runs scenes/main.tscn with the dig front one tile of rock away from the Rustvein lake: first with bare jaws,
## then with Bore Pumps III. Then the wall goes and the same water counts. Ends with "SHUT PASS" or "SHUT FAIL".

const FRONT := Vector2i(49, 129)   ## the lake's first column of water is 51

var main: Node
var lake: Array[Vector2i] = []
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
	await _frames(20)
	main.storm_clock = 1.0e9
	main.sim.sump_rate = 0.0      # (what every body of water slowly loses into the ground is another matter)
	for c: Vector2i in main.sw.lakes:
		if c.x > 45 and c.y > 120 and c.y < 136:
			lake.append(c)
	_dig(Rect2i(36, 26, 2, FRONT.y - 25))
	_dig(Rect2i(38, FRONT.y, FRONT.x - 37, 1))
	main._set_front(FRONT, true)
	var full := _water()
	var shown := await _watch(15.0)
	_check("no flood sign: '%s'" % shown, shown == "")
	_check("the lake keeps its water: %.1f of %.1f" % [_water(), full], _water() > full * 0.9)
	full = _water()
	root.get_node("Game").upgrades["pumps"] = 3
	await _watch(8.0)
	_check("the pumps leave it alone: %.1f of %.1f" % [_water(), full], _water() > full * 0.9)
	root.get_node("Game").upgrades["pumps"] = 0
	_dig(Rect2i(FRONT.x + 1, FRONT.y, 1, 1))
	main._set_front(FRONT, true)
	shown = await _watch(6.0)
	_check("once it is open, it is a flood: '%s'" % shown, shown.begins_with("Dig flooded"))
	print("SHUT ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _water() -> float:
	var s := 0.0
	for c in lake:
		s += main.sim.water_at(c)
	return s

## Plays on for `secs`; the first flood sign shown, "" when there was none.
func _watch(secs: float) -> String:
	var shown := ""
	var end: float = main.time + secs
	while main.time < end:
		await process_frame
		if shown == "":
			shown = main._harm.get("tag", "")
	return shown

func _dig(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
