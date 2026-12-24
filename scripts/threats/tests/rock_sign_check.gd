extends SceneTree
## The threat sign says "The Starstone is calm" only while no rock is about to burst or has just burst.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/rock_sign_check.gd -- --dev-tier=12 --dev-bore=4300
## Runs scenes/main.tscn with a Rock Brace high above the front, waits for the sign to call the rock calm
## and lets the pressure at the front run full. Ends with "ROCK PASS" or "ROCK FAIL".

const CALM := "The Starstone is calm"
var main: Node
var td: GDScript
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
	await process_frame
	td = load("res://scripts/threats/threat_director.gd")
	await _until(func() -> bool: return td.inst.threats.get(12) != null and td.inst.threats[12].phase >= 2, 3.0)
	var game: Node = root.get_node("Game")
	for r: String in ["stone", "amber"]:
		game.add_res(r, 200)
	var rock: Node = td.inst.threats[12]
	_check("a brace stands", td.inst.place_now("rock_brace", Vector2i(36, 4270)) == "")
	rock._calm_t = 44.5   # (the 45 s without a burst, cut short)
	await _until(func() -> bool: return rock.resolved, 2.0)
	_check("the rock is answered: \"%s\"" % rock.status(), rock.status() == CALM)

	rock.pressure = 1.2
	await _until(func() -> bool: return rock._crackle >= 0.0, 1.0)
	_check("it groans: \"%s\"" % rock.status(), "about to burst" in rock.status())
	_check("it bursts", await _until(func() -> bool: return rock.bursts > 0, 4.0))
	_check("the sign warns on: \"%s\"" % rock.status(), rock.status() != CALM)
	rock._calm_t = 44.5
	await _wait(1.0)
	_check("and is calm again after 45 s without a burst: \"%s\"" % rock.status(), rock.status() == CALM)
	_done()

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("ROCK %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _wait(secs: float) -> void:
	await _until(func() -> bool: return false, secs)

## Lets the game run until `done` or for `secs`; true once done.
func _until(done: Callable, secs: float) -> bool:
	var end: float = main.time + secs
	while main.time < end:
		td.inst._card = null   # (threats wait while a card is up, and nobody is here to put it away)
		td.inst._card_q.clear()
		if done.call():
			return true
		await process_frame
	return done.call()
