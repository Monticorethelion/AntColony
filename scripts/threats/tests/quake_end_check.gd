extends SceneTree
## A quake under way ends when the Heart of the Earth is broken open.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/quake_end_check.gd -- --dev-tier=15 --dev-bore=5894
## Runs scenes/main.tscn with the bore just above the Heart, lets the beat race and breaks the Heart's
## wall during the warning. Ends with "QUAKE PASS" or "QUAKE FAIL".

var main: Node
var td: GDScript
var quake: Node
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
	await _until(func() -> bool: return td.inst.threats.get(15) != null and td.inst.threats[15].phase >= 2, 3.0)
	quake = td.inst.threats[15]
	quake.clock = 0.2   # (the calm before the warning, cut short)
	_check("the beat races", await _until(func() -> bool: return quake.stage == 1 and quake.clock < 9.0, 5.0))
	for c: Vector2i in main.pockets._edge:
		if main.pockets.infos[main.pockets._edge[c]].get("heart", false) and main.world.is_solid(c):
			main.world.apply_dig(c, 1e9, 99)
			break
	_check("the Heart is open", main.late.heart_open)
	# a warning and its quake take 13 s
	_check("the quake ends", await _until(func() -> bool: return quake.stage == 0, 14.0))
	_check("the sign says so: \"%s\"" % quake.status(), quake.status() == "The Heart is calm")
	_check("biting is safe again", not td.drill_unsafe())
	print("QUAKE %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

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
