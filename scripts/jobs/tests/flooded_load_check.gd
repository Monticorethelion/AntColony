extends SceneTree
## Ants leave a load alone while the way to it is under water, and fetch it once the way is dry.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/flooded_load_check.gd -- x
## Runs scenes/main.tscn: iron for the haulers and clay for a builder lie beyond a dip that stays full of
## water, one load lies on the dry side. Then the dip is drained. Ends with "FLOODED PASS" or "FLOODED FAIL".

const DIP := Rect2i(42, 33, 9, 3)
const BEYOND := Vector2i(56, 32)
const DRY := Vector2i(39, 32)
const WALL := Vector2i(36, 20)
const FLEE := 8                 ## JobsBrain.S.FLEE

var main: Node
var js: Node
var game: Node
var full := true                ## the dip is kept full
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
	await _play(1.0)
	_open(Rect2i(36, 26, 2, 8))
	_open(Rect2i(38, 31, 5, 2))
	_open(Rect2i(43, 34, 7, 2))
	_open(Rect2i(50, 31, 10, 2))
	_open(Rect2i(42, 31, 1, 5))
	_open(Rect2i(50, 31, 1, 5))
	await _play(1.0)
	for a in js.ants:
		js.assign(a, "haul")
	js.assign(js.ants[0], "build")
	for r in ["dirt", "clay", "iron"]:
		game.resources[r] = 0
	js.designate_build(WALL)
	for i in 5:
		game.pickups.add(BEYOND, "iron", 1)
	game.pickups.add(BEYOND, "clay", 1)
	game.pickups.add(DRY, "iron", 1)
	await _play(15.0)
	_check("the load on the dry side came home", not game.pickups.items.any(func(it: Dictionary) -> bool: return it.cell == DRY))
	var fled := await _play(25.0)
	_check("ants ran into the water and fled %d times in 25 s" % fled, fled <= 2)
	_check("no ant drowned", js.lost == 0)
	full = false
	main.world.water.fill(0.0)
	await _play(45.0)
	var left: Array = game.pickups.items.filter(func(it: Dictionary) -> bool: return it.res != "sugar")   # (crumbs fall on the surface all the time)
	_check("%d loads are left once the way is dry, the store has %d iron of 6" % [left.size(), game.get_res("iron")], left.is_empty() and game.get_res("iron") == 6)
	_check("the builder raised its wall with the clay", main.world.is_solid(WALL))
	print("FLOODED ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _open(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			main.world.set_tile(Vector2i(x, y), Tiles.AIR)

## Lets the game run for `secs`; returns how often an ant fled from water meanwhile.
func _play(secs: float) -> int:
	var fled := 0
	var was := {}
	var end: float = js.time + secs
	while js.time < end:
		await physics_frame
		for y in range(DIP.position.y, DIP.end.y):
			for x in range(DIP.position.x, DIP.end.x):
				var c := Vector2i(x, y)
				if full and js.time > 3.0 and main.world.is_open(c) and js.water_at(c) < 0.95:
					main.sim.add_water(c, 1.0 - js.water_at(c))
		for a in js.ants:
			var s: int = js.brains[a].state
			if s == FLEE and was.get(a) != FLEE and js.brains[a].fear == "water":
				fled += 1
			was[a] = s
	return fled

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
