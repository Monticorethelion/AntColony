extends SceneTree
## Back puts away the posting of a Shield Head, as it does with a Build item; only the next one pauses.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/back_post_check.gd -- x
## Runs scenes/main.tscn. Ends with "BACK POST PASS" (exit 0) or "BACK POST FAIL" (exit 1).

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
	await _frames(40)
	var game: Node = root.get_node("Game")
	game.upgrades["caste_soldier"] = 1
	game.upgrades["trait_shield_head"] = 1
	var soldier: Node = main._hatch("soldier", game.nest_cell)
	await _frames(60)
	var posts: Node = main.get_node("ShieldPosts")
	posts.begin_placing(soldier)
	await _frames(5)
	await _back()
	_check("Back puts the posting away", posts.placing == null)
	_check("... and doesn't pause", not main.pause.is_open())
	await _back()
	_check("Back with nothing in hand pauses", main.pause.is_open())
	await _back()
	_check("and Back there resumes", not main.pause.is_open())
	print("BACK POST %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _back() -> void:
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(5)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
