extends SceneTree
## A threat that falls asleep (the colony has dug on far below its band) lets go of the ants it slowed.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/sleep_check.gd -- --dev-tier=12 --dev-bore=3977
## Runs scenes/main.tscn with the bore three rows above the end of the Furnace's reach: ants faint from
## the heat, the colony digs on, and the ants must walk as before. Then a bite sparks the gas left behind
## in the band above, long asleep. Ends with "SLEEP PASS" or "SLEEP FAIL".

const BORE_X := 36
const FAR := Vector2i(3, 11)   ## along the surface, a long walk from the store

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
	await _until(func() -> bool: return td.inst.threats.get(11) != null and td.inst.threats[11].active, 3.0)
	await _wait(1.0)   # (every ant has had its first thought)
	var heat: Node = td.inst.threats[11]
	var hot: Array = main.js.ants.slice(0, 3)
	var before := hot.map(_pace)
	for i in 3:
		hot[i].place(Vector2i(BORE_X, 3850 + i * 3))
		heat.heat[hot[i]] = 1.0
	_check("the ants faint", await _until(func() -> bool: return heat.faint.size() == 3, 2.0))
	await _wait(0.1)
	_check("and hardly move", hot.map(_pace).max() < before.min() * 0.1)
	for y in range(3978, 3981):
		main.world.apply_dig(Vector2i(BORE_X, y), 1e9, 99)
	_check("the heat falls asleep", await _until(func() -> bool: return not heat.active, 1.0))
	await _wait(0.1)
	_same("the ants walk as before", hot.map(_pace), before)

	var gas: Node = td.inst.threats[10]
	_check("the gas is asleep", not gas.active)
	for a: Node in hot:
		a.stop()
		a.place(main.js.depot)
	gas.gas[main.js.depot] = 0.9
	main.strike.struck.emit(main.js.depot, false, false)
	await _wait(0.1)
	_same("a spark in its old haze knocks nobody out", hot.map(_pace), before)
	print("SLEEP %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## The fastest this ant gets on a walk (px/s): five seconds of its own steps, played at once.
func _pace(a: Node) -> float:
	var at: Vector2i = a.cell
	var load: String = a.carrying
	var top := 0.0
	a.stop()
	a.carrying = ""
	for i in 300:
		if not a.moving:
			a.place(main.js.depot)
			a.go_to(FAR, root.get_node("Game").nav)
		a.block = 1.0
		a.tick(1.0 / 60.0, i / 60.0)
		top = maxf(top, a.cur_speed)
	a.carrying = load
	a.stop()
	a.place(at)
	return top

func _same(what: String, now: Array, before: Array) -> void:
	var good := true
	for i in now.size():
		good = good and absf(now[i] - before[i]) < before[i] * 0.03
	_check("%s: %s px/s, before %s" % [what, _round(now), _round(before)], good)

func _round(v: Array) -> Array:
	return v.map(func(x: float) -> float: return snappedf(x, 0.1))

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
