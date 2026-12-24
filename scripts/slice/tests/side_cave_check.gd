extends SceneTree
## The crystal cave opens for a tunnel that comes in from the side just as for one through its roof, and the
## small map shows it only then.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/side_cave_check.gd -- --dev-tier=1
## Runs scenes/main.tscn, digs down beside the cave and then across into it. Ends with "SIDE PASS" or "SIDE FAIL".

const ROW := 42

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
	var cave: Node2D = main.cave
	var wall := 13
	while not cave.contains(Vector2i(wall + 1, ROW)):
		wall += 1
	_dig(Rect2i(12, 25, 24, 1))
	_dig(Rect2i(12, 26, 1, ROW - 25))
	_dig(Rect2i(13, ROW, wall - 16, 1))
	await _frames(10)
	_check("four tiles of earth away it is still hidden", not cave.is_open and cave._seal.visible)
	_check("also on the small map: %d of its tiles stand out" % _on_map(), _on_map() == 0)
	_dig(Rect2i(wall - 3, ROW, 4, 1))
	await _frames(240)
	var inside: int = cave.cells.keys().filter(func(c: Vector2i) -> bool: return main.js.reach().has(c)).size()
	_check("ants can walk in: %d cells" % inside, inside > 20)
	_check("so the cave is open and no longer painted as earth", cave.is_open and not cave._seal.visible)
	_check("the small map shows it: %d of its %d tiles" % [_on_map(), cave.cells.size()], _on_map() == cave.cells.size())
	print("SIDE ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## Tiles of the cave that are lighter on the small map than the undug earth of their layer.
func _on_map() -> int:
	var strata: GDScript = load("res://scripts/dig/strata.gd")
	return main.cave.cells.keys().filter(func(c: Vector2i) -> bool:
		var earth: Color = strata.BANDS[strata.band_at(float(c.y - main.world.surface_y))][3]
		return main.minimap._img.get_pixelv(c).get_luminance() > earth.get_luminance() + 0.02).size()

func _dig(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if main.world.is_solid(Vector2i(x, y)):
				main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
