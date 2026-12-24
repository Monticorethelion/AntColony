extends SceneTree
## Mandibles bought far above their gate: the goal says how far down it is and points at it, not "smash it".
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/far_gate_check.gd -- --dev-tier=6 --dev-bore=500
## Runs scenes/main.tscn, buys Mandibles VII at row 500 (the quartz lattice is at row 1000), then digs down to
## the lattice and through it. Ends with "FAR PASS" or "FAR FAIL".

const GATE := 1000
const X := 36

var main: Node
var goal: Node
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
	await _frames(30)
	main.storm_clock = 1.0e9
	goal = main.econ.goal
	var game: Node = root.get_node("Game")
	for r: String in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]:
		game.add_res(r, 1000)
	main.deep._layer_k = 1        # (the bore is silent: the band it ends in counts as reached)
	goal.finish_break(6)
	_check("Mandibles VII are bought", load("res://scripts/economy/upgrade_defs.gd").buy("mandibles"))
	await _frames(120)
	_expect("far above it", "reach", "499 to go")
	main.deep._grow_to(GATE + 240)
	_down(700)
	await _frames(120)
	_expect("on the way", "reach", "299 to go")
	_down(GATE - 1)
	await _frames(120)
	_expect("at the gate", "break", "0/12")
	for y in [GATE, GATE + 1]:
		for x in [X, X + 1]:
			main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)
	await _frames(180)
	_check("once it is through, the goal moves on: '%s'" % goal._goal.short, not goal._goal.kind in ["reach", "break"])
	print("FAR ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _expect(where: String, kind: String, says: String) -> void:
	var g: Dictionary = goal._goal
	var at: Vector2i = goal.target_cell()
	_check("%s: '%s', pointing at %s" % [where, g.short, at], g.kind == kind and says in g.short and at.y == GATE)

## The shaft goes on down to row `to`.
func _down(to: int) -> void:
	for y in range(main._front.y, to + 1):
		for x in [X, X + 1]:
			main.world.set_tile(Vector2i(x, y), 0)
	main._set_front(Vector2i(X, to), true)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
