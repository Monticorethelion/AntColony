extends SceneTree
## In a magnetic storm a trip straight up one shaft never goes astray, one into a side gallery can.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/shaft_check.gd -- --dev-tier=14 --dev-bore=5400 --threat-only=14
## Runs scenes/main.tscn with a side gallery off the bore, brings a storm on and asks for the same two
## trips again and again. Ends with "SHAFT PASS" or "SHAFT FAIL".

const BORE := Vector2i(36, 5390)
const TRIP := 14           ## cells
const ASKED := 40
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
	for x in range(BORE.x, BORE.x + TRIP + 1):
		main.world.set_tile(Vector2i(x, BORE.y), 0)
	await _until(func() -> bool: return td.inst.threats.get(14) != null and td.inst.threats[14].phase >= 2, 3.0)
	var drift: Node = td.inst.threats[14]
	for a: Node in main.js.ants:   # (nobody else sets out down there)
		main.js.assign(a, "idle")
		a.stop()
		a.place(main.js.depot)
	for stage: int in [1, 2]:
		drift.clock = 0.0
		await _until(func() -> bool: return drift.stage == stage, 1.0)
	var up := await _astray(drift, BORE + Vector2i(0, -TRIP))
	_check("straight up the shaft: %d of %d trips went astray" % [up, ASKED], up == 0)
	var side := await _astray(drift, BORE + Vector2i(TRIP, 0))
	_check("into the gallery: %d of %d" % [side, ASKED], side > 0)
	_done()

## Asks ASKED times for the way from the bore to `to`, and counts the detours.
func _astray(drift: Node, to: Vector2i) -> int:
	var n := 0
	for i in ASKED:
		drift.clock = 10.0   # (the storm goes on)
		await _wait(0.32)    # (it strikes at most once in 0.3 s)
		drift.confused.clear()
		main.js.ants[0].stop()
		main.js.ants[0].place(BORE)
		var before: int = drift.total_detours
		root.get_node("Game").nav.find_path(BORE, to)
		n += drift.total_detours - before
	return n

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("SHAFT %s" % ("PASS" if ok else "FAIL"))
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
