extends SceneTree
## Main-game wall check: a wall or seal closed in front of a beetle or a bone mite really stops it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/jobs/tests/wall_check.gd
## Plays the cases below in scenes/main.tscn (or one: -- --case=held) and ends with "WALLS PASS" if
## nobody walked through a wall, nobody stole past one and everybody left again, else "WALLS FAIL".

const CASES := ["ahead", "held", "locked_in", "mites"]
const START := Vector2i(22, 11)      ## on the surface, a short walk from the nest mouth
const MOUTH := Vector2i(36, 12)      ## the middle of the 3-wide nest mouth

var main: Node
var js: Node
var game: Node
var ok := true
var told := 0                 ## cases that got as far as a verdict

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_play()

func _play() -> void:
	var cases := CASES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			cases = [a.substr(7)]
	await _secs(0.5)
	js = main.js
	game = root.get_node("Game")
	for a in js.ants:
		js.assign(a, "idle")
	for c: String in cases:
		await call("_case_" + c)
	ok = ok and told == cases.size()
	print("WALLS ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _secs(s: float) -> void:
	for i in int(s * 60.0):
		await physics_frame

## Two taps with the player's own Seal tool close the nest mouth wall to wall.
func _seal() -> void:
	main.water_tools.set_tool("seal")
	main.water_tools.apply_tool(MOUTH)
	main.water_tools.apply_tool(MOUTH)
	main.water_tools.set_tool("")

func _unseal() -> void:
	for x in range(MOUTH.x - 2, MOUTH.x + 3):
		if main.world.get_tile(Vector2i(x, MOUTH.y)) == Tiles.BUILT_WALL:
			main.world.set_tile(Vector2i(x, MOUTH.y), Tiles.AIR)

func _report(what: String, good: bool, line: String) -> void:
	ok = ok and good
	told += 1
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, line])

func _beetle() -> Node:
	game.resources["sugar"] = 30
	main.spawn_raider(START)
	return main.raider

## Let the beetle play on until it is gone, and say what the closed mouth was worth.
func _watch(what: String, r: Node) -> void:
	var sugar: int = game.get_res("sugar")
	var in_wall := 0
	var gone := false
	for i in 25 * 60:
		await physics_frame
		if not is_instance_valid(r) or not r.visible:
			gone = true
			break
		if main.world.is_solid(r.cell):
			in_wall += 1
	var stolen: int = sugar - game.get_res("sugar")
	_report(what, in_wall == 0 and stolen == 0 and gone, "%d frames inside a wall, %d sugar stolen, gone=%s" % [in_wall, stolen, gone])
	if not gone:
		r.state = r.S.GONE
		js.raiders.erase(r)
	_unseal()
	await _secs(0.2)

## The mouth is sealed while the beetle is on its way.
func _case_ahead() -> void:
	var r := _beetle()
	while r.cell.x < MOUTH.x - 6:
		await physics_frame
	_seal()
	await _watch("sealed ahead of a beetle", r)

## A guard holds the beetle up, the mouth is sealed, the guard is called off.
func _case_held() -> void:
	var r := _beetle()
	while r.state != r.S.ADVANCE:
		await physics_frame
	var g: Node = js.ants[0]
	js.assign(g, "guard")
	g.stop()
	g.place(r.cell)
	while r.state != r.S.FIGHT:
		await physics_frame
	_seal()
	js.assign(g, "idle")
	g.stop()
	g.place(js.depot)
	await _watch("sealed while a guard holds a beetle", r)

## The mouth is sealed behind a beetle that is already at the store with its loot.
func _case_locked_in() -> void:
	var r := _beetle()
	while r.state != r.S.LEAVE:
		await physics_frame
	_seal()
	await _watch("sealed behind a beetle", r)

## The mouth is sealed while bone mites run for the food.
func _case_mites() -> void:
	var th: Node = load("res://scripts/threats/t07_mites.gd").new()   # (their band is far below: not loaded yet)
	main.get_node("Threats").layer.add_child(th)
	th.setup(main)
	game.resources["sugar"] = 30
	load("res://scripts/economy/stash.gd").cell = js.depot
	main._front = js.depot
	th._vault_open = START
	th._spawn_one()
	var mt: Dictionary = th.mites[0]
	while mt.p.x < WorldData.cell_to_pos(MOUTH).x - 60.0:
		th._tick_mites(1.0 / 60.0)
	_seal()
	var in_wall := 0
	for i in 25 * 60:
		if th.mites.is_empty():
			break
		th._tick_mites(1.0 / 60.0)
		if main.world.get_tile(WorldData.pos_to_cell(mt.p)) == Tiles.BUILT_WALL:
			in_wall += 1
	_report("sealed ahead of a mite", in_wall == 0 and th.stolen == 0 and th.mites.is_empty(),
		"%d frames inside a wall, %d food stolen, gone=%s" % [in_wall, th.stolen, th.mites.is_empty()])
	_unseal()
