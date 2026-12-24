extends SceneTree
## A flag moves down with its floor: guards still come when the ground under the Rally flag is dug away.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/flag_floor_check.gd -- x
## Runs scenes/main.tscn: both flags stand in a side room, its floor is dug out two tiles deep, and two new
## guards are called. Then the room is filled in, flags and all. Ends with "FLAGS PASS" or "FLAGS FAIL".

const ROOM := Rect2i(38, 28, 8, 3)
const DOOR := Rect2i(37, 26, 1, 5)
const PIT := Rect2i(40, 31, 5, 2)
const RALLY := Vector2i(42, 30)
const HAUL := Vector2i(43, 30)
const NONE := Vector2i(-1, -1)

var main: Node
var js: Node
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
	await process_frame
	js = main.js
	await _secs(1.0)
	_fill(ROOM, Tiles.AIR)
	_fill(DOOR, Tiles.AIR)
	await _secs(0.5)
	js.set_guard_flag(RALLY)
	js.set_haul_flag(HAUL)
	_check("both flags stand on the room's floor", js.guard_flag == RALLY and js.haul_flag == HAUL)
	_fill(PIT, Tiles.AIR)
	await _secs(2.0)
	_check("the Rally flag has a footing again: %s" % js.guard_flag, _stands(js.guard_flag))
	_check("the Haul flag has a footing again: %s" % js.haul_flag, _stands(js.haul_flag))
	for i in 2:
		js.assign_nearest("guard")
	await _secs(16.0)
	var there := 0
	for a in js.ants:
		if a.job == "guard" and Vector2(a.cell - RALLY).length() <= 6.0:
			there += 1
	_check("%d of 2 guards came to the flag" % there, there == 2)
	_fill(ROOM.merge(DOOR).merge(PIT).grow(4), Tiles.SOIL)
	await _secs(2.0)
	_check("no flag is left in solid ground: %s, %s" % [js.guard_flag, js.haul_flag],
		(js.guard_flag == NONE or _stands(js.guard_flag)) and (js.haul_flag == NONE or _stands(js.haul_flag)))
	print("FLAGS ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _stands(c: Vector2i) -> bool:
	return js.nav.is_walkable(c) and js.reach(true).has(c)

func _fill(r: Rect2i, tile: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			main.world.set_tile(Vector2i(x, y), tile)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _secs(s: float) -> void:
	var end: float = js.time + s
	while js.time < end:
		await physics_frame
