extends SceneTree
## A tip that falls due while a finger holds to drill waits until the finger lifts: the drilling goes on.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/tip_hold_check.gd -- x
## Real touches in scenes/main.tscn, with the tip "crew" (due at the sixth broken tile).
## Ends with "TIP HOLD PASS" (exit 0) or "TIP HOLD FAIL" (exit 1).

const TIP := "crew"
const DUE := 6

var main: Node
var ok := true

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set.load_settings()
	var mine := [set.tutorials, set.seen]   # a tip is saved as seen: whoever runs this gets their own list back
	set.tutorials = true
	set.seen = {}
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	for tip: Dictionary in main.guide._tips:
		if tip.id != TIP:
			set.seen[tip.id] = true
	await _frames(40)
	main.strike.broken = DUE - 1
	var at: Vector2 = main._cell_screen(main._shaft_face())
	await _touch(at, true)
	for i in 600:
		if main.strike.broken > DUE:
			break
		await process_frame
	_check("the held finger drills on when the tip is due (%d tiles broken)" % main.strike.broken, main.strike.broken > DUE)
	await _frames(60)
	_check("no tip while it is down", main.strike._own >= 0 and not main.guide.showing())
	await _touch(at, false)
	await _frames(60)
	_check("the tip comes once it is up", main.guide._cur.get("id", "") == TIP)
	set.tutorials = mine[0]
	set.seen = mine[1]
	set.save()
	print("TIP HOLD %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _touch(p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * p
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(3)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
