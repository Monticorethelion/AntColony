extends SceneTree
## A threat goes on when an ant it had knocked out, or made thirsty, dies.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/dead_ant_check.gd -- --dev-tier=10 --dev-bore=2800
## Runs scenes/main.tscn. In the cave-ins, the thirst and the gas in turn, three ants lie knocked out and one
## of them is lost: no script error may follow, and the others get up. Ends with "DEAD ANT PASS" or "DEAD ANT FAIL".

const BORE_X := 36
const HOLDS := {6: ["_knocked", "cave"], 9: ["fainted", "thirst"], 10: ["_out", "gas"]}   ## tier -> [who is out, its slow]

class Ear extends Logger:
	var heard: Array[String] = []
	func _log_error(_f: String, file: String, line: int, code: String, why: String, _n: bool, _t: int, _b: Array[ScriptBacktrace]) -> void:
		if file.contains("/threats/"):
			heard.append("%s:%d %s %s" % [file.get_file(), line, code, why])

var main: Node
var td: GDScript
var ear := Ear.new()
var ok := true

func _initialize() -> void:
	OS.add_logger(ear)
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()   # (seen: one of the faults was in the drawing)
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await process_frame
	td = load("res://scripts/threats/threat_director.gd")
	await _until(func() -> bool: return td.inst.threats.get(10) != null, 3.0)
	for tier: int in HOLDS:
		await _lose_one(tier)
	print("DEAD ANT %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _lose_one(tier: int) -> void:
	var t: Node = td.inst.threats[tier]
	var out: Dictionary = t.get(HOLDS[tier][0])
	var key: String = HOLDS[tier][1]
	var at := Vector2i(BORE_X, t.top_row + 20)
	main._front = at                # the colony is in this band
	td.inst._deepest = at.y
	await _until(func() -> bool: return t.active, 1.0)
	var three: Array = main.js.ants.slice(0, 3)
	for i in 3:
		three[i].stop()
		three[i].place(at + Vector2i(0, -i))
		out[three[i]] = t.t + 2.0
		t.set_mul(three[i], key, 0.0)
	await _wait(0.5)
	ear.heard.clear()
	main.js.lose_ant(three[0], "lost")
	await _wait(2.5)
	_check("%s: no script error once the ant is dead: %d %s" % [t.title, ear.heard.size(), ear.heard.slice(0, 1)], ear.heard.is_empty())
	_check("%s: the other two are up again" % t.title, t.get_mul(three[1], key) > 0.0 and t.get_mul(three[2], key) > 0.0)
	_check("%s: and the dead one is forgotten" % t.title, out.is_empty())
	ear.heard.clear()
	t.clear_muls(key)
	_check("%s: its slows can be cleared" % t.title, ear.heard.is_empty() and t.get_mul(three[1], key) == 1.0)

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
