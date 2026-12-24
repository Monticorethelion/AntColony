extends SceneTree
## A marked tile that is too hard: the line across the rock names the Mandibles that very tile needs.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/reject_tier_check.gd -- x
## Marks tiles in scenes/main.tscn with no Mandibles bought. Ends with "REJECT PASS" or "REJECT FAIL".

const SPOT := Vector2i(36, 34)   ## earth no tunnel touches
const NEEDS := {Tiles.ROCK: 1, Tiles.ORE_IRON: 1, Tiles.ORE_AMBER: 2, Tiles.GRANITE: 3}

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
	for i in 40:
		await process_frame
	for t: int in NEEDS:
		main.world.set_tile(SPOT, t)
		main.hud._reject_tier = 0
		var said: String = main.js.designate_dig(SPOT)
		_check("tile %d needs Mandibles %d, the line says %d" % [t, NEEDS[t], main.hud._reject_tier],
			said == "rejected" and main.hud._reject_tier == NEEDS[t])
		main.js.clear_marks(SPOT)
	print("REJECT %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
