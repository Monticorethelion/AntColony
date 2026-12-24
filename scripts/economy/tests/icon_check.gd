extends SceneTree
## Every card in the Shop has its picture from the first minute on, also in a colony that was started over.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/economy/tests/icon_check.gd
## Runs scenes/main.tscn twice and draws every upgrade's picture. The ones not drawn in upgrade_icons.gd itself
## must be registered and alive. Ends with "ICON PASS" or "ICON FAIL".

const OWN := ["mandibles", "jaws", "loads", "brood", "lanterns", "pumps", "nursery", "armour"]

var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	_run()

func _run() -> void:
	var icons: GDScript = load("res://scripts/economy/upgrade_icons.gd")
	var ids: Array = load("res://scripts/economy/upgrade_defs.gd").IDS
	for when: String in ["a new colony", "started over"]:
		var main: Node = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		current_scene = main
		for i in 10:
			await process_frame
		var bare := ids.filter(func(id: String) -> bool: return not id in OWN and not (icons.custom.has(id) and icons.custom[id].is_valid()))
		_check("%s: cards without a picture: %s" % [when, bare], bare.is_empty())
		var drawn := []
		var page := Control.new()
		page.draw.connect(func() -> void:
			for id: String in ids:
				if not id in bare:
					icons.draw(page, id, Vector2(80, 80), 100.0, 1)
					drawn.append(id))
		root.add_child(page)
		await process_frame
		await process_frame
		_check("%s: %d of %d drawn" % [when, drawn.size(), ids.size()], drawn.size() == ids.size())
		page.free()
		main.free()
	print("ICON ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
