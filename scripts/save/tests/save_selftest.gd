extends SceneTree
## Save check: plays a colony, saves it, puts it into a fresh scene and compares every stored part.
##   godot --headless --fixed-fps 30 --path . -s res://scripts/save/tests/save_selftest.gd -- --case=all
## Cases: files (cut-off, newer, empty and foreign files), young, water (seal, cistern, slope, storm,
## raider, gate) and deep (as --dev-tier=8 --dev-bore=230), or abyss (bore to row 3000, not in "all").
## --secs=N plays N seconds before the save (20). Writes only user://selftest*. Prints one line per
## check, sizes and times; ends with "SAVE SELFTEST PASS" (exit 0) or FAIL (exit 1).


## Counts script errors: a run that goes on with errors is not a pass.
class Errors extends Logger:
	var n := 0
	func _log_error(_f: String, _file: String, _line: int, _code: String, _why: String, _ed: bool, type: int, _bt: Array[ScriptBacktrace]) -> void:
		if type == ERROR_TYPE_SCRIPT:
			n += 1

# loaded at run time: a test script is compiled before the autoloads exist
var state: GDScript
var file: GDScript
var settings: GDScript
var game: Node
var main: Node
var errors := Errors.new()
var failed := 0
var SLOT := "selftest"   ## with the case behind it, so cases can run side by side
var secs := 20.0

func _initialize() -> void:
	_run()

func _run() -> void:
	OS.add_logger(errors)
	await process_frame
	game = root.get_node("Game")
	state = load("res://scripts/save/run_state.gd")
	file = load("res://scripts/save/save_file.gd")
	settings = load("res://scripts/core/game_settings.gd")
	settings._loaded = true
	settings.tutorials = false   # tip cards hold the world still, and nobody is here to tap them away
	var which := "all"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			which = a.trim_prefix("--case=")
		elif a.begins_with("--secs="):
			secs = float(a.trim_prefix("--secs="))
	SLOT += "_" + which
	if which in ["all", "files"]:
		_files()
		_check("files: no script errors", errors.n == 0)
	for c: String in ["young", "water", "deep"] if which == "all" else [which]:
		if c != "files":
			await _round_trip(c)
	_clean()
	print("SAVE SELFTEST %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _check(what: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		failed += 1

# ------------------------------------------------------------------ files

func _files() -> void:
	var run_script: GDScript = load("res://scripts/save/save_run.gd")
	_check("a normal start uses the player's file", run_script.slot_name(PackedStringArray(), false) == "colony")
	_check("dev flags, demos and tests use none", run_script.slot_name(PackedStringArray(["--dev-tier=8"]), false) == ""
		and run_script.slot_name(PackedStringArray(["--autoplay"]), false) == "" and run_script.slot_name(PackedStringArray(), true) == "")
	_check("--save-as opts in", run_script.slot_name(PackedStringArray(["--dev-tier=8", "--save-as=x"]), true) == "x")
	var a := {"n": 1, "grid": PackedByteArray([1, 2, 3])}
	var b := {"n": 2, "grid": PackedByteArray([4, 5, 6])}
	_clean()
	_check("no file: nothing to load", file.read(SLOT) == {"data": {}, "bad": file.OK_})
	file.write(SLOT, a)
	file.write(SLOT, b)
	_check("the last save is read back", file.read(SLOT).data == b)
	var good := FileAccess.get_file_as_bytes(file.path_of(SLOT))
	var flipped := good.duplicate()
	flipped[flipped.size() - 3] ^= 0xFF
	var bads := {"cut-off": good.slice(0, good.size() / 2), "cut in the head": good.slice(0, 9), "empty": PackedByteArray(), "foreign": "hello".to_utf8_buffer(),
		"one wrong byte": flipped, "newer": file.pack(b, file.VERSION + 1)}
	for k: String in bads:
		_clean()
		file.write(SLOT, a)
		file.write(SLOT, b)
		_put(file.path_of(SLOT), bads[k])
		var r: Dictionary = file.read(SLOT)
		_check("%s file: the save before it is used" % k, r.data == a and r.bad == (file.NEWER if k == "newer" else file.DAMAGED))
		var kept := _bad_files()
		_check("%s file: set aside unchanged" % k, kept.size() == 1 and FileAccess.get_file_as_bytes("user://" + kept[0]) == bads[k])
		_put(file.path_of(SLOT), bads[k])
		_put(file.prev_of(SLOT), bads[k])
		_check("%s files, both: a new colony" % k, file.read(SLOT).data == {} and not FileAccess.file_exists(file.path_of(SLOT)))
	# a power cut while writing: a half-written temporary file beside a good save
	_clean()
	file.write(SLOT, a)
	_put("user://%s.tmp" % SLOT, good.slice(0, 20))
	_check("power cut while writing: the good save stays", file.read(SLOT).data == a)
	file.write(SLOT, b)
	DirAccess.remove_absolute(file.path_of(SLOT))
	_check("power cut between the two renames: the save before it", file.read(SLOT).data == a)
	_check("data that does not fit this game is refused", file.read(SLOT, state.usable).data == {})

func _put(p: String, b: PackedByteArray) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_buffer(b)
	f.close()

func _bad_files() -> Array:
	return Array(DirAccess.get_files_at("user://")).filter(func(f: String) -> bool: return f.begins_with(SLOT + ".bad-"))

func _clean() -> void:
	file.erase(SLOT)
	for f: String in _bad_files():
		DirAccess.remove_absolute("user://" + f)

# ------------------------------------------------------------------ round trip

func _round_trip(c: String) -> void:
	print("--- %s" % c)
	errors.n = 0
	await _scene()
	var bot := SceneBot.start(main)
	match c:
		"water": _bore(bot, 2, 130)
		"deep": _bore(bot, 8, 230)
		"abyss": _bore(bot, 15, 3000)
	await _play(secs * 0.5)
	if c == "water":
		_water_builds()
	elif c != "young":
		_deep_builds()
	await _play(secs * 0.5)
	if c == "water":
		await _water_events()
	# --- save
	var t0 := Time.get_ticks_usec()
	var d: Dictionary = state.pack(main)
	var t1 := Time.get_ticks_usec()
	_check("%s: written" % c, file.write(SLOT, d))
	var t2 := Time.get_ticks_usec()
	print("SAVE %s: %d rows, %d ants, %.0f KB, gathered in %.1f ms (main thread), packed and written in %.1f ms (worker)" % [c, d.world.height,
		d.ants.size(), FileAccess.get_file_as_bytes(file.path_of(SLOT)).size() / 1024.0, (t1 - t0) / 1000.0, (t2 - t1) / 1000.0])
	var saved: Dictionary = file.read(SLOT, state.usable).data
	_check("%s: the file holds what was gathered" % c, _same("", d, saved) == 0)
	_check("%s: every listed variable exists" % c, _names_exist())
	# --- a fresh scene
	main.free()
	await _scene()
	t0 = Time.get_ticks_usec()
	var done: bool = state.unpack(main, saved)
	print("LOAD %s: %.0f ms" % [c, (Time.get_ticks_usec() - t0) / 1000.0])
	_check("%s: loaded to the end" % c, done)
	saved = file.read(SLOT).data   # (the scene now lives on the arrays it was given)
	_check("%s: every stored part is the same" % c, _same("", saved, state.pack(main)) == 0)
	_check("%s: water map agrees with the saved one" % c, main.sim.flooded_count == saved.sim.flooded_count)
	# --- play on
	var ants: int = main.js.ants.size()
	SceneBot.start(main)
	await _play(secs * 0.5)
	print("PLAYED ON %s: ants %d -> %d, stores %s" % [c, ants, main.js.ants.size(), game.resources])
	_check("%s: the colony lives on" % c, main.js.ants.size() >= ants / 2 and float(main.time) > float(saved.main.time))
	_check("%s: saved again" % c, file.write(SLOT, state.pack(main)) and not file.read(SLOT, state.usable).data.is_empty())
	_check("%s: no script errors (%d)" % [c, errors.n], errors.n == 0)
	main.free()

## A pacing bot under main: plays by hand, no cheats.
class SceneBot:
	static func start(m: Node) -> Node:
		var bot: Node = load("res://scripts/slice/pacing_bot.gd").new()
		m.add_child(bot)
		bot.start(m)
		return bot

func _scene() -> void:
	game.rng.seed = 1337
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	settings.override_speed = 2.0   # (main sets its own in _ready)
	settings.apply_speed()
	await process_frame

func _play(s: float) -> void:
	var t0 := Time.get_ticks_msec()
	var f0 := Engine.get_process_frames()
	var until: float = main.time + s
	while float(main.time) < until:
		await process_frame
	print("played %.0f s in %.1f s, %d frames" % [s, (Time.get_ticks_msec() - t0) / 1000.0, Engine.get_process_frames() - f0])

## What --dev-tier=T --dev-bore=ROW do, for a scene that is already running.
func _bore(bot: Node, tier: int, row: int) -> void:
	game.dig_tier = tier
	game.upgrades["mandibles"] = tier
	bot._deep_start(tier)
	bot._shaft_y = row + 1
	bot._phase = 4
	main.deep._grow_to(row + main.deep.LOOKAHEAD)
	var w: Object = main.world
	for y in range(main.sw.SHAFT_END, row + 1):
		for x: int in [main.sw.SHAFT_X, main.sw.SHAFT_X + 1]:
			w.set_tile(Vector2i(x, y), 0)
	main._front = Vector2i(main.sw.SHAFT_X, row)
	main._set_front(main._front, true)
	main.hud.reach(row)
	_rich()

func _rich() -> void:
	for k: String in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]:
		game.add_res(k, 400)

## Air cells below the nest, from the top.
func _tunnels() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var w: Object = main.world
	for y in range(14, w.height):
		for x in w.width:
			if w.get_tile(Vector2i(x, y)) == 0 and main.js.reach(false).has(Vector2i(x, y)):
				out.append(Vector2i(x, y))
	return out

func _water_builds() -> void:
	var tunnels := _tunnels()
	for tool: String in ["slope", "drain", "seal"]:
		main.water_tools.set_tool(tool)
		for c in tunnels:
			var n: int = main.sim.gutters.size() + main.sim.drains.size() * 1000
			main.water_tools.apply_tool(c)
			if main.water_tools.apply_tool(c) or main.sim.gutters.size() + main.sim.drains.size() * 1000 != n:
				break
	main.water_tools.set_tool("")
	var seals := 0
	for b: int in main.world.tiles:
		seals += int(b == 10)
	print("BUILT %d seal tiles, %d drains, %d slopes" % [seals, main.sim.drains.size(), main.sim.gutters.size()])

func _water_events() -> void:
	_place(["beetle_gate"])
	main.weather.start_storm(30.0, 2.0)
	await _play(6.0)
	main.spawn_raider()
	await _play(1.5)
	_check("water: a storm is under way", main.weather.intensity > 0.0)
	_check("water: a raider is under way", is_instance_valid(main.raider))

func _deep_builds() -> void:
	_place(["beetle_gate", "drip_tray", "spore_vent", "spore_curtain", "ember_door", "quench_tank", "prop", "larder", "pit", "bulkhead"])

## Put each threat build at the first place that takes it.
func _place(ids: Array) -> void:
	var td: Object = load("res://scripts/threats/threat_director.gd").inst
	td._scan()
	var tunnels := _tunnels()
	for id: String in ids:
		var why := "not known yet"
		if td.BUILDS.has(id):
			for c in tunnels:
				why = td.place_now(id, c)
				if why == "":
					break
		print("BUILT %s" % id if why == "" else "not built %s: %s" % [id, why])

func _names_exist() -> bool:
	var ok := true
	var m := main
	for pair: Array in [[m.world, state.WORLD], [game, state.GAME], [m, state.MAIN], [m.deep, state.DEEP], [m.late, state.LATE], [m.sim, state.SIM], [m.weather, state.WEATHER],
			[m.storms, state.STORMS], [m.water_play, state.WATER_PLAY], [m.deep_flood, state.DEEP_FLOOD], [m.econ.goal, state.GOAL], [m.js, state.JOBS],
			[m.js.planner, state.PLANNER], [m.js.ants[0], state.ANT], [load("res://scripts/evolution/shield_posts.gd").ensure(m.js), state.POSTS],
			[load("res://scripts/threats/threat_director.gd").inst, state.DIRECTOR]]:
		for n: String in pair[1]:
			if not n in pair[0]:
				print("  no such variable: %s.%s" % [pair[0].get_script().get_global_name(), n])
				ok = false
	return ok

## Differences between two saves, printed (the first few), counted.
func _same(at: String, a: Variant, b: Variant) -> int:
	if typeof(a) != typeof(b):
		return _differ(at, a, b)
	if a is Dictionary:
		var n := 0
		for k: Variant in a:
			n += _same("%s.%s" % [at, k], a[k], b[k]) if b.has(k) else _differ("%s.%s" % [at, k], a[k], "(gone)")
		for k: Variant in b:
			if not a.has(k):
				n += _differ("%s.%s" % [at, k], "(new)", b[k])
		return n
	if typeof(a) >= TYPE_ARRAY:
		if a.size() != b.size():
			return _differ(at + " size", a.size(), b.size())
		if a == b:
			return 0
		var n := 0
		for i in a.size():
			if a[i] != b[i]:
				n += _same("%s[%d]" % [at, i], a[i], b[i])
				if n > 20:
					break
		return n
	return 0 if a == b else _differ(at, a, b)

func _differ(at: String, a: Variant, b: Variant) -> int:
	print("  differs %s: %s -> %s" % [at, str(a).left(90), str(b).left(90)])
	return 1
