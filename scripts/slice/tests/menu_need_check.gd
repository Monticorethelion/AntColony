extends SceneTree
## Menu > Evolve says how much more a Soldier needs, not what it costs, and the words fit on the button.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/menu_need_check.gd -- x
## Opens the Menu of scenes/main.tscn. Ends with "MENU NEED PASS" or "MENU NEED FAIL".

var main: Node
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
	_run(set)

func _run(set: GDScript) -> void:
	await _frames(40)
	var stock: Dictionary = root.get_node("Game").resources
	stock["fungus"] = 0
	for have: int in [0, 15]:
		stock["sugar"] = have
		main._toggle_menu()
		await _frames(20)
		var says: String = main.menu.info["evolve"].sub
		_check("%d of 18 sugar in the store: '%s'" % [have, says], says == "Soldier needs %d sugar, 3 fungus more" % (18 - have))
		for size: int in 3:
			set.text_size = size
			var w: float = main.menu.button_rect("evolve").size.x - 62.0 - 10.0
			_check("it fits in two lines with text size %d" % size, main.menu._fit_sub(says, w)[0].size() <= 2)
		set.text_size = 0
		main.menu.close()
		await _frames(20)
	print("MENU NEED %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
