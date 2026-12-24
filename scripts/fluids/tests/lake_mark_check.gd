extends SceneTree
## Marks open a lake only once the player has said so: the card that holds a bite on its wall holds a mark too.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/lake_mark_check.gd -- --dev-tier=3
## Real touches in scenes/main.tscn: a Mark stroke from a gallery into the Rustvein lake beside it, then a tap on
## the wall the card asks about. Then a tap on ore that reaches to the lake. Ends with "MARK PASS" or "MARK FAIL".

const START := Vector2i(45, 128)    ## the end of the gallery, in the rock beside the lake

var main: Node
var play: Node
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
	await _frames(20)
	main.storm_clock = 1.0e9
	play = main.water_play
	js = main.js
	js.self_running = false       # nobody else marks or digs
	js.set_physics_process(false)
	for y in range(26, START.y + 1):
		_dig(Vector2i(36, y))
		_dig(Vector2i(37, y))
	for x in range(38, START.x):
		_dig(Vector2i(x, START.y))
	main.bar.set_tool("dig")
	await _frames(60)
	var wall := _wall_from(START)
	print("  the lake's wall beside %s is %s" % [START, wall])
	await _look(wall)
	await _touch(START, true)
	for x in range(START.x + 1, wall.x + 3):
		await _drag(Vector2i(x, wall.y))
	await _drag(wall)             # (the finger wavers: back over the wall, and off it again)
	await _drag(wall + Vector2i(2, 0))
	await _touch(wall + Vector2i(2, 0), false)
	_check("the stroke marks the rock: %d tiles" % js.dig_marks.size(), js.dig_marks.has(wall + Vector2i.LEFT))
	_check("but no wall of the lake: %s" % [_walls()], _walls().is_empty())
	_check("and the card asks about %s" % play._armed, play._armed == wall)
	await _touch(wall, true)
	await _touch(wall, false)
	_check("a second tap there marks it: %s" % [_walls()], _walls() == [wall])

	# ore from the rock to the lake, two rows down
	var ore := _wall_from(START + Vector2i(0, 2))
	for k in 3:
		main.world.set_tile(ore + Vector2i(-k, 0), Tiles.ORE_IRON)
	await _touch(ore + Vector2i(-2, 0), true)
	await _touch(ore + Vector2i(-2, 0), false)
	_check("a tap on ore marks the vein", js.dig_marks.has(ore + Vector2i(-2, 0)) and js.dig_marks.has(ore + Vector2i(-1, 0)))
	_check("up to the lake's wall, and asks", _walls() == [wall] and play._armed == ore)
	await _touch(ore, true)
	await _touch(ore, false)
	_check("the second tap marks that too", _walls().has(ore))
	_dig(wall)
	await _frames(3)
	_check("dug through, the lake breaks in", play._breach_t >= 0.0)
	print("MARK ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## The first tile from c to the right with the lake right behind it.
func _wall_from(c: Vector2i) -> Vector2i:
	while c.x < START.x + 20 and not play.lake_wall(c):
		c.x += 1
	return c

func _dig(c: Vector2i) -> void:
	main.world.apply_dig(c, 1.0e6, 99)

func _walls() -> Array:
	return js.dig_marks.keys().filter(func(c: Vector2i) -> bool: return play.lake_wall(c))

func _look(c: Vector2i) -> void:
	for i in 4:                   # (left alone, the view drifts off again)
		main._glide_to(WorldData.cell_to_pos(c), main.PLAY_ZOOM, 0.3)
		await _frames(40)

func _touch(c: Vector2i, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * main._cell_screen(c)
	e.pressed = down
	await _send(e)

func _drag(c: Vector2i) -> void:
	var e := InputEventScreenDrag.new()
	e.position = root.get_final_transform() * main._cell_screen(c)
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(2)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
