extends SceneTree
## A cave nobody has found takes no orders, and nothing gives it away: a tap on it is answered as one on
## solid earth. Once it is broken open it takes them all.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/hidden_cave_check.gd -- x
## Runs scenes/main.tscn with the Rally and Haul flags, a wall stroke and the water tools on the crystal
## cave. Ends with "HIDDEN PASS" or "HIDDEN FAIL".

const NONE := Vector2i(-1, -1)
const EARTH := Vector2i(12, 34)      ## solid earth, far from any tunnel
const SHAFT := Vector2i(36, 22)      ## in the starter shaft

var main: Node
var js: Node
var said := ""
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
	await process_frame
	js = main.js
	js.toast.connect(func(t: String, _k: int) -> void: said = t)
	await _secs(1.0)
	var cave: Array = main.cave.cells.keys().filter(main.world.is_open)
	var earth := _orders(EARTH)
	var taken := []
	var told := {}
	for c: Vector2i in cave:
		var r := _orders(c)
		for what: String in r:
			if r[what] == "":
				taken.append("%s at %s" % [what, c])
			elif r[what] != earth[what]:
				told[r[what]] = c
	_check("the earth takes no order: %s" % earth, not earth.values().has(""))
	_check("the hidden cave takes no order (%d cells tried, %d orders taken, %s)" % [cave.size(), taken.size(), taken.slice(0, 3)], taken.is_empty())
	_check("it is answered like solid earth, but for %s" % told, told.is_empty())
	var shaft := _orders(SHAFT)
	_check("the shaft takes flags, walls and a seal: %s" % shaft, shaft.rally == "" and shaft.haul == "" and shaft.wall == "" and shaft.seal == "")
	for y in range(24, 40):      # the bore breaks into the cave
		for x in [36, 37]:
			if main.world.is_solid(Vector2i(x, y)):
				main.world.apply_dig(Vector2i(x, y), 1.0e6, 99)
		await process_frame
	await _secs(3.0)
	_check("the cave is open", main.cave.is_open)
	var takes := {}
	for c: Vector2i in cave:
		var r := _orders(c)
		for what: String in r:
			if r[what] == "":
				takes[what] = true
	_check("the open cave takes orders: %s" % [takes.keys()], takes.has("rally") and takes.has("haul") and takes.has("wall") and takes.has("slope"))
	print("HIDDEN ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## Gives every order at c and takes it back: order -> "" when it was taken, else what the player is told.
func _orders(c: Vector2i) -> Dictionary:
	var out := {}
	said = ""
	js.guard_flag = NONE
	js.haul_flag = NONE
	main.input._place_job_flag("guard", c)
	out["guard"] = "" if js.guard_flag != NONE else said
	js.guard_flag = NONE
	main.bar.set_tool("flag")
	main.input._tap(main._cell_screen(c))
	out["rally"] = "" if js.guard_flag != NONE else said
	main.bar.set_tool("look")
	main.input._place_job_flag("haul", c)
	out["haul"] = "" if js.haul_flag != NONE else said
	js.guard_flag = NONE
	js.haul_flag = NONE
	out["wall"] = "" if js.designate_build(c) else "no wall"
	js.clear_marks(c)
	var tools: Node = main.water_tools
	for tool: String in ["seal", "drain", "slope"]:
		tools.set_tool(tool)
		tools.apply_tool(c)
		var ghost: bool = not tools._preview.is_empty() or tools._drain_prev.x >= 0 or not tools._slope_prev.is_empty()
		out[tool] = "" if ghost else tools._toast_label.text
		tools.set_tool("")
	return out

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _secs(s: float) -> void:
	var end: float = js.time + s
	while js.time < end:
		await physics_frame
