extends SceneTree
## The threat sign says that the ants hold their course only when the last magnetic storm left them on it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/drift_sign_check.gd -- --dev-tier=14 --dev-bore=5400 --threat-only=14
## Runs scenes/main.tscn with a side gallery off the bore. The first storm passes in a moment, in the next
## one ants set out along the gallery. Ends with "COURSE PASS" or "COURSE FAIL".

const BORE := Vector2i(36, 5390)
const GALLERY := 14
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
	for x in range(BORE.x, BORE.x + GALLERY + 1):
		main.world.set_tile(Vector2i(x, BORE.y), 0)
	await _until(func() -> bool: return td.inst.threats.get(14) != null and td.inst.threats[14].phase >= 2, 3.0)
	var drift: Node = td.inst.threats[14]
	await _storm(drift)
	drift.clock = 0.0
	await _until(func() -> bool: return drift.stage == 0, 1.0)
	_check("a storm led nobody astray: \"%s\"" % drift.status(), drift.status() == "Ants hold their bearing")

	await _storm(drift)
	var set_out := func() -> bool:
		for a: Node in main.js.ants:
			a.stop()
			a.place(BORE)
		root.get_node("Game").nav.find_path(BORE, BORE + Vector2i(GALLERY, 0))
		return drift.detours > 2
	_check("the next one leads ants astray", await _until(set_out, 17.0))
	_check("the sign says so: \"%s\"" % drift.status(), "lost their way" in drift.status())
	drift.clock = 0.0
	await _until(func() -> bool: return drift.stage == 0, 1.0)
	_check("also after the storm: \"%s\"" % drift.status(), "hold" not in drift.status())
	_done()

## Brings the next storm on at once.
func _storm(drift: Node) -> void:
	for stage: int in [1, 2]:
		drift.clock = 0.0
		await _until(func() -> bool: return drift.stage == stage, 1.0)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("COURSE %s" % ("PASS" if ok else "FAIL"))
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
