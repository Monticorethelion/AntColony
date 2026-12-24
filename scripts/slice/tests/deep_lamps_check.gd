extends SceneTree
## Every Glow Lantern hangs lamps in the layer it lights, however many hang in the layers above.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/deep_lamps_check.gd -- --dev-tier=15
## Runs scenes/main.tscn with the shaft and its side tunnels dug down through the Olivine Mantle, and buys the
## lanterns one after the other. Ends with "LAMPS PASS" or "LAMPS FAIL".

const LAST := 9            ## the lantern of the Olivine Mantle
const SIDE_EVERY := 20     ## rows between two side tunnels on the same side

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
	main.deep._layer_k = LAST + 1     # (no arrival cards)
	var bottom := 2700
	while main.world.height < bottom + 60:
		main.deep._grow_chunk()
	_dig(Rect2i(36, 26, 2, bottom - 25))
	for y in range(80, bottom - 10, SIDE_EVERY):
		_dig(Rect2i(24, y, 12, 1))
		_dig(Rect2i(38, y + SIDE_EVERY / 2, 13, 1))
	await _frames(60)
	var late: Node = main.late
	for k in range(1, LAST + 1):
		root.get_node("Game").set_upgrade("lanterns", k)
		await _frames(30)
		var rows: Vector2i = late.band_rows(k)
		var n: int = late.lamps.filter(func(l: Dictionary) -> bool: return l.cell.y >= rows.x and l.cell.y <= rows.y).size()
		_check("%s: %d lamps" % [late.lit_name(k), n], n > 0)
	print("LAMPS ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _dig(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if main.world.is_solid(Vector2i(x, y)):
				main.world.set_tile(Vector2i(x, y), 0)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
