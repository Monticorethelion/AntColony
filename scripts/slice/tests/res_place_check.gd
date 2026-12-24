extends SceneTree
## Where the top bar sends the player for iron and amber: a layer that is open to the Mandibles that dig it,
## with enough of it for the next ones. A layer that opens only for that very price would be a dead end.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/res_place_check.gd -- x
## Counts the ground of scenes/main.tscn. Ends with "PLACE PASS" or "PLACE FAIL".

var main: Node
var ok := true

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await process_frame
	var taps: GDScript = load("res://scripts/slice/top_bar_taps.gd")
	_check(taps.where("iron"), "iron", 1)
	_check(taps.where("amber"), "amber", 2)
	print("PLACE ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## The layer named in `text` opens with Mandibles `tier`, which dig `res`, and holds what the next ones cost.
func _check(text: String, res: String, tier: int) -> void:
	var tiles: GDScript = load("res://scripts/core/tiles.gd")
	var strata: GDScript = load("res://scripts/dig/strata.gd")
	var price: int = load("res://scripts/economy/upgrade_defs.gd").cost("mandibles", tier + 1)[res]
	var w: RefCounted = main.world
	var top := -1                 # the first row of that layer
	var there := 0
	for y in range(w.surface_y, w.height):
		if not strata.name_at(y - w.surface_y) in text:
			continue
		top = y if top < 0 else top
		for x in w.width:
			var t: int = w.get_tile(Vector2i(x, y))
			if tiles.DROP.has(t) and tiles.DROP[t][0] == res and tiles.tier(t) <= tier:
				there += int(tiles.DROP[t][1])
	var opens := 0                # the Mandibles that break the gate on top of it
	for g: Array in load("res://scripts/slice/slice_world.gd").GATES:
		if int(g[0]) <= top:
			opens = int(g[2])
	var good := top >= 0 and opens <= tier and there >= price
	print("  %s '%s': dug with Mandibles %d, that layer opens with %d and holds %d, the next cost %d" % ["ok  " if good else "FAIL", text, tier, opens, there, price])
	ok = ok and good
