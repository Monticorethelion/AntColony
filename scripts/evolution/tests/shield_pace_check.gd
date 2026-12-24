extends SceneTree
## A Shield Head soldier called to a post in the middle of a charge keeps its own walking pace.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/evolution/tests/shield_pace_check.gd
## Runs scenes/main.tscn: three times a soldier charges a beetle, is posted in a tunnel and stood down
## again. Ends with "SHIELD PASS" or "SHIELD FAIL".

const FAR := Vector2i(3, 11)       ## along the surface, a long walk from the store
const TUNNEL := Vector2i(36, 22)   ## in the starter shaft

var main: Node
var game: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	main.visible = false   # (nothing to look at: runs faster)
	_run()

func _run() -> void:
	await _wait(0.5)
	game = root.get_node("Game")
	game.set_upgrade("caste_soldier", 1)
	game.set_upgrade("trait_shield_head", 1)
	var js: Node = main.js
	var a: Node = main._hatch("soldier", js.depot)
	var posts: Node = load("res://scripts/evolution/shield_posts.gd").ensure(js)
	posts.test_raid = false
	await _wait(1.0)
	var before := _pace(a)
	for i in 3:
		main.spawn_raider()
		js.brains[a]._engage(main.raider)
		posts.post(a, posts.cut_near(TUNNEL))
		_check("posted", posts.is_posted(a))
		posts.stand_down(a)
		js.raiders.erase(main.raider)
		main.raider.queue_free()
		main.raider = null
		var now := _pace(a)
		_check("after post %d it walks %.1f px/s, before %.1f" % [i + 1, now, before], absf(now - before) < before * 0.03)
		await _wait(0.1)
	print("SHIELD %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## The fastest this ant gets on a walk (px/s): five seconds of its own steps, played at once.
func _pace(a: Node) -> float:
	var at: Vector2i = a.cell
	var load: String = a.carrying
	var top := 0.0
	a.stop()
	a.carrying = ""
	for i in 300:
		if not a.moving:
			a.place(main.js.depot)
			a.go_to(FAR, game.nav)
		a.block = 1.0
		a.tick(1.0 / 60.0, i / 60.0)
		top = maxf(top, a.cur_speed)
	a.carrying = load
	a.stop()
	a.place(at)
	return top

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _wait(secs: float) -> void:
	for i in int(secs * 60.0):
		await process_frame
