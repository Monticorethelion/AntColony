extends SceneTree
## A wall marked in mid-air can't be built: the player is told so once, and the mark goes again. One that leads
## there from the earth is built without a word.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/loose_wall_check.gd
## Real touches in scenes/main.tscn, in a hall cut into the earth. Ends with "LOOSE WALL PASS" or "LOOSE WALL FAIL".

const HALL := Rect2i(43, 19, 11, 8)
const AIR := Vector2i(48, 22)

var main: Node
var js: Node
var told := 0
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _frames(20)
	main.storm_clock = 1.0e9
	js = main.js
	js.planner = null             # (nobody digs)
	for y in range(HALL.position.y, HALL.end.y):
		for x in range(HALL.position.x, HALL.end.x):
			main.world.set_tile(Vector2i(x, y), Tiles.AIR)
	for x in range(36, HALL.position.x):
		main.world.set_tile(Vector2i(x, HALL.end.y - 1), Tiles.AIR)
	root.get_node("Game").resources["dirt"] = 40
	for a: Node in js.ants:
		js.assign(a, "idle")
	js.toast.connect(func(t: String, _k: int) -> void: told += int(t.begins_with("A wall needs earth")))
	for i in 3:
		main._glide_to(WorldData.cell_to_pos(AIR), 2.2, 0.3)
		await _frames(30)
	main.bar.set_tool("build")

	await _stroke(AIR, AIR)
	_check("a tap in mid-air marks a wall and is answered once: %d" % told, js.build_marks.has(AIR) and told == 1)
	await _stroke(AIR, AIR)
	_check("another tap there says nothing new", told == 1)
	await _stroke(AIR + Vector2i(-1, 2), AIR + Vector2i(1, 2))
	_check("a stroke in mid-air is answered once: %d" % told, js.build_marks.size() == 4 and told == 2)
	await _wait(14.0)
	_check("the marks are gone after a while: %s" % [js.build_marks], js.build_marks.is_empty())

	var top := Vector2i(AIR.x + 2, HALL.position.y)   # (under solid earth)
	await _stroke(top, top + Vector2i(0, 2))
	_check("a stroke from the earth into the open says nothing", js.build_marks.size() == 3 and told == 2)
	await _stroke(top + Vector2i(1, 2), top + Vector2i(2, 2))
	_check("nor does one that goes on from there", js.build_marks.size() == 5 and told == 2)
	await _wait(14.0)
	_check("and those marks stay", js.build_marks.size() == 5)
	print("LOOSE WALL %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _stroke(from: Vector2i, to: Vector2i) -> void:
	await _touch(from, true)
	var c := from
	while c != to:
		c += (to - from).sign()
		var e := InputEventScreenDrag.new()
		e.position = _at(c)
		await _send(e)
	await _touch(to, false)

func _at(c: Vector2i) -> Vector2:
	return root.get_final_transform() * main._cell_screen(c)

func _touch(c: Vector2i, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = _at(c)
	e.pressed = down
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

## Seconds on the colony's own clock (it runs slower than the frames).
func _wait(s: float) -> void:
	var t: float = js.time + s
	while js.time < t:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
