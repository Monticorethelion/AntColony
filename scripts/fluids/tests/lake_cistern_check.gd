extends SceneTree
## A cistern goes into a lake only once there is a way in for the ants.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/fluids/tests/lake_cistern_check.gd -- --dev-tier=3
## Runs scenes/main.tscn: two taps with the Water tool in the shut Rustvein lake, two in the shaft, and two in
## the lake again after a gallery has broken into it. Ends with "LAKE CISTERN PASS" or "LAKE CISTERN FAIL".

const LAKE := Vector2i(56, 129)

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
	for i in 20:
		await process_frame
	main.storm_clock = 1.0e9
	root.get_node("Game").resources["dirt"] = 100
	var said := _build(LAKE)
	_check("none in the shut lake: '%s'" % said, main.water_play.count() == 0 and said.contains("No way"))
	said = _build(main.water_play.rain_spot(36, 22, 24))
	_check("one in the shaft: '%s'" % said, main.water_play.count() == 1)
	for y in range(20, LAKE.y + 1):
		_dig(Vector2i(36, y))
	for x in range(37, LAKE.x + 1):
		_dig(Vector2i(x, LAKE.y))
	for i in 60:
		await process_frame
	said = _build(LAKE)
	_check("one in the lake, now that it is open: '%s'" % said, main.water_play.count() == 2)
	print("LAKE CISTERN ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## Two taps with the cistern tool on c; what the player is told.
func _build(c: Vector2i) -> String:
	var tools: Node = main.water_tools
	tools.set_tool("drain")
	tools._toast_label.text = ""
	tools.apply_tool(c)
	tools.apply_tool(c)
	tools.set_tool("")
	return tools._toast_label.text

func _dig(c: Vector2i) -> void:
	main.world.apply_dig(c, 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
