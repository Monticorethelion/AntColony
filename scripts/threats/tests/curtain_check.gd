extends SceneTree
## A Spore Curtain can't be bought a second time where one hangs already.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/curtain_check.gd -- --dev-tier=4 --dev-bore=300
## Runs scenes/main.tscn and builds curtains in the bore. Ends with "CURTAIN PASS" or "CURTAIN FAIL".

const SPOT := Vector2i(36, 290)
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
	await _until(func() -> bool: return td.inst.threats.get(4) != null, 3.0)
	for r: String in ["fiber", "fungus"]:
		root.get_node("Game").add_res(r, 200)
	_buy("the first curtain hangs", SPOT, true)
	var cells: Array = td.placed("spore_curtain")[0].data.cells
	_check("it spans the bore: %d cells" % cells.size(), cells.size() > 1)
	for c: Vector2i in cells:
		_buy("no second one in its cell %s" % c, c, false)
	_buy("another in the row above", SPOT + Vector2i.UP, true)
	_done()

func _buy(what: String, c: Vector2i, want: bool) -> void:
	var fiber: int = root.get_node("Game").get_res("fiber")
	var n: int = td.placed("spore_curtain").size()
	var why: String = td.inst.place_now("spore_curtain", c)
	var paid: bool = root.get_node("Game").get_res("fiber") < fiber
	_check("%s%s" % [what, ": \"%s\"" % why if why != "" else ""], (why == "") == want and paid == want
		and td.placed("spore_curtain").size() == n + int(want))

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _done() -> void:
	print("CURTAIN %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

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
