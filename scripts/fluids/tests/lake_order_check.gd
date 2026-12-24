extends SceneTree
## The game never sends the diggers through a lake's wall by itself: opening a lake is the player's choice.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/lake_order_check.gd -- --dev-tier=3
## Runs scenes/main.tscn. The player bites a shaft down past the Rustvein lake, two tiles from its water, then
## bites on the EXTEND SHAFT offer over it. Ends with "ORDER PASS" or "ORDER FAIL".

const LAKE := Vector2i(56, 128)
const PAST := 49              ## the column bitten down past the lake

var main: Node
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
	_dig(Rect2i(36, 26, 2, 97))
	_dig(Rect2i(38, 122, PAST - 37, 1))
	await _frames(30)
	for y in range(123, 141):
		await _bite(Vector2i(PAST, y))
	_check("past the lake, the bore's sides are marked", not main.js.dig_marks.is_empty())
	_check("but not the lake's wall: %s" % [_walls(main.js.dig_marks.keys())], _walls(main.js.dig_marks.keys()).is_empty())
	# a floor right over the lake's edge, and the colony has not got deeper for a while
	var top := LAKE - Vector2i(5, 5)
	_dig(Rect2i(PAST, top.y, 4, 1))
	main.js.planner.bottom_cell = top
	main._set_front(top, true)
	main._depth_best = 1.0e9
	main._depth_t = -1.0e9
	main._ghost.clear()
	main._tick_flow_depth()
	var offer: Array = main._ghost.duplicate()
	_check("EXTEND SHAFT is offered over the lake: %s" % [offer], offer.has(top + Vector2i.DOWN))
	_check("it stops short of the lake's wall: %s" % [_walls(offer)], _walls(offer).is_empty())
	print("ORDER ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _walls(cells: Array) -> Array:
	return cells.filter(func(c: Vector2i) -> bool: return main.water_play.lake_wall(c))

func _dig(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)

func _bite(c: Vector2i) -> void:
	for i in 20:
		if main.world.is_open(c):
			return
		main.strike.energy = 8.0
		main.strike.strike(c)
		await _frames(10)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
