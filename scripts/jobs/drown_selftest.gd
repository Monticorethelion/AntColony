extends SceneTree
## Headless check: an ant that drowns leaves nothing behind that still counts as its own.
## Run: godot --headless --path . -s res://scripts/jobs/drown_selftest.gd

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame   # the Game autoload is up from here on
	var game: Node = root.get_node("Game")
	# a closed tunnel under water, but for its far end (too far to swim to)
	var wd := WorldData.new(140, 8, 2)
	for y in wd.height:
		for x in wd.width:
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR if y in [3, 4] and x > 0 and x < 139 else Tiles.SOIL
	game.setup_world(wd)
	game.nest_cell = Vector2i(2, 4)
	game.dig_power = 0.01   # the marked tile outlasts the digger
	var sim: Node = load("res://scripts/fluids/fluid_sim.gd").new()
	sim.setup(wd)
	for x in range(1, 125):
		for y in [3, 4]:
			sim.add_water(Vector2i(x, y), 1.0)
	var layer := Node2D.new()
	root.add_child(layer)
	var js: Node = load("res://scripts/jobs/job_system.gd").new()
	js.setup(wd, layer)
	js.sim = sim
	js.spawn_ants(3)
	var jobs := ["haul", "dig", "guard"]
	for i in 3:
		js.assign(js.ants[i], jobs[i])
		js.ants[i].place(Vector2i(12 + i, 4))
	js.ants[0].carrying = "iron"   # one load in the hauler's jaws, two on dry floor
	js.ants[0].carry_amount = 1
	for x in [130, 134]:
		game.pickups.add(Vector2i(x, 4), "iron", 1)
	var mark := Vector2i(13, 5)
	js.designate_dig(mark)

	for i in 60 * 10:
		js._physics_process(1.0 / 60.0)
	var ok := _check("ants drowned", js.lost, 3)
	ok = _check("loads lying free", js.unclaimed_pickups(), 3) and ok
	ok = _check("dig places taken", js.dig_claimers(mark), 0) and ok
	ok = _check("waiting spots taken", js.posts.size(), 0) and ok
	print("DROWN SELFTEST ", "PASS" if ok else "FAIL")
	js.free()
	sim.free()
	quit(0 if ok else 1)

func _check(what: String, got: int, want: int) -> bool:
	print("%s: %d (want %d)" % [what, got, want])
	return got == want
