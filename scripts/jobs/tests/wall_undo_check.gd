extends SceneTree
## Dirt fetched for a wall goes back to the store when the wall is taken back.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/wall_undo_check.gd -- x
## Runs scenes/main.tscn: three builders load up for a wall, and its marks are cleared. All the dirt must be
## in the store again, and a wall marked after that must still go up. Ends with "UNDO PASS" or "UNDO FAIL".

const DIRT := 9
const WALL: Array[Vector2i] = [Vector2i(36, 23), Vector2i(36, 24), Vector2i(36, 25), Vector2i(37, 25), Vector2i(37, 24), Vector2i(37, 23)]

var main: Node
var js: Node
var game: Node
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
	game = root.get_node("Game")
	await _until(func() -> bool: return false, 1.0)
	for i in js.ants.size():      # (nobody digs or hauls: the only dirt is the builders')
		js.assign(js.ants[i], "build" if i < 3 else "guard")
	game.pickups.items.clear()
	game.resources["dirt"] = DIRT
	game.resources["clay"] = 0
	for c in WALL:
		js.designate_build(c)
	_check("builders load up for the wall", await _until(func() -> bool: return _held() >= 4, 20.0))
	for c in WALL:
		js.clear_marks(c)
	var used: int = WALL.filter(main.world.is_solid).size()
	await _until(func() -> bool: return game.get_res("dirt") + used == DIRT, 25.0)
	_check("the builders hold %d dirt, the store has %d of %d, %d in walls" % [_held(), game.get_res("dirt"), DIRT, used],
		_held() == 0 and game.get_res("dirt") + used == DIRT)
	var next := WALL.filter(main.world.is_open).slice(0, 2)
	for c: Vector2i in next:
		js.designate_build(c)
	_check("the next wall goes up", await _until(func() -> bool: return next.all(main.world.is_solid), 25.0))
	print("UNDO ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _held() -> int:
	var n := 0
	for a in js.ants:
		if a.job == "build":
			n += a.carry_amount
	return n

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

## Lets the game run until `done` or for `secs`; true once done.
func _until(done: Callable, secs: float) -> bool:
	var end: float = js.time + secs
	while js.time < end:
		if done.call():
			return true
		await physics_frame
	return done.call()
