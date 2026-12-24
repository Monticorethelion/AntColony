extends SceneTree
## A trait reaches the ants that are already alive: all of its stats, also while a threat slows them.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/evolution/tests/living_trait_check.gd
## Runs scenes/main.tscn, buys traits and compares an ant that was there before with one that hatches
## after the purchase. Ends with "TRAITS PASS" or "TRAITS FAIL".

const FAR := Vector2i(3, 11)       ## along the surface, a long walk from the store
## caste, the trait its fork needs first, a trait that makes it faster
const FASTER := [["soldier", "shield_head", "war_scent"], ["carrier", "replete_crop", "long_stride"],
	["diver", "plastron", "paddle_legs"]]

var main: Node
var game: Node
var castes: GDScript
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
	await _wait(0.5)
	game = root.get_node("Game")
	castes = load("res://scripts/evolution/castes.gd")
	td = load("res://scripts/threats/threat_director.gd")
	for row: Array in FASTER:
		_buy(row[0])
		_buy(row[1])
		var old := await _hatch(row[0])
		var before := _pace(old)
		_buy(row[2])
		var fresh := await _hatch(row[0])
		_same("%s: the living %s walks" % [castes.display_name(row[2]), row[0]], _pace(old), _pace(fresh), before)

	_buy("digger")
	var free := await _hatch("digger")
	var stuck := await _hatch("digger")
	var bite := _bite(stuck)
	var walk := _pace(stuck)
	td.slow(stuck, "resin", 0.45, 0.6)
	await _wait(0.1)
	_check("resin slows the digger", _bite(stuck) < bite * 0.65 and _pace(stuck) < walk * 0.5)
	_buy("iron_mandibles")
	_buy("tunnel_sense")
	await _wait(0.1)
	_check("and still does after the purchase", _bite(stuck) < _bite(free) * 0.65 and _pace(stuck) < _pace(free) * 0.5)
	td.slow(stuck, "resin")
	await _wait(0.1)
	var hatched := await _hatch("digger")
	_same("Iron Mandibles: the digger that stood in resin bites", _bite(stuck), _bite(hatched), bite)
	_same("Tunnel Sense: the digger that stood in resin walks", _pace(stuck), _pace(hatched), walk)
	_same("Tunnel Sense: the other digger walks", _pace(free), _pace(hatched), walk)
	print("TRAITS %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _buy(id: String) -> void:
	for r in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]:
		game.resources[r] = 500
	if not castes.is_unlocked(id):
		_check("bought %s" % castes.display_name(id), castes.try_unlock(id))

func _hatch(caste: String) -> Node:
	var a: Node = main._hatch(caste, main.js.depot)
	await _wait(1.0)   # (it has had its first thought)
	return a

## The fastest this ant gets on a walk (px/s): five seconds of its own steps, played at once.
func _pace(a: Node) -> float:
	var at: Vector2i = a.cell
	var load: String = a.carrying
	var top := 0.0
	a.stop()
	a.carrying = ""
	a._seed = 0.0   # (every ant sways a little in its own rhythm: the same one for all)
	a._jf = 2.0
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

## Damage one frame of digging does to the floor under the store.
func _bite(a: Node) -> float:
	var w: Object = main.world
	var t: Vector2i = main.js.depot + Vector2i.DOWN
	var at: Vector2i = a.cell
	var brain: Object = main.js.brains[a]
	var had: Vector2i = brain.target
	w.set_tile(t, 1)
	w.damage[w.idx(t)] = 0.0
	main.js.dig_marks[t] = true
	a.place(main.js.depot)
	brain.target = t
	brain._dig_tick(1.0 / 60.0)
	var done: float = w.damage[w.idx(t)]
	brain.target = had
	main.js.dig_marks.erase(t)
	w.damage[w.idx(t)] = 0.0
	a.place(at)
	return done

## `now` is what an ant that hatched after the purchase does, and more than before it.
func _same(what: String, now: float, fresh: float, before: float) -> void:
	_check("%s %s, hatched later %s, before %s" % [what, snappedf(now, 0.001), snappedf(fresh, 0.001), snappedf(before, 0.001)],
		absf(now - fresh) < fresh * 0.03 and now > before * 1.1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _wait(secs: float) -> void:
	for i in int(secs * 60.0):
		await process_frame
