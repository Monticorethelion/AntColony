extends SceneTree
## Save check: plays a colony, saves it, puts it into a fresh scene and compares every stored part.
##   godot --headless --fixed-fps 30 --path . -s res://scripts/save/tests/save_selftest.gd -- --case=all
## Cases: files (cut-off, newer, empty and foreign files), young, water (seal, cistern, slope, storm,
## raider, gate), deep (as --dev-tier=8 --dev-bore=230, shield posts and
## threat builds), start (the save node and its card, as the player meets them), ending (closed while the
## ending's card is up), goal (closed after a layer was broken open) and no_ants (closed while only the queen's
## eggs are left), or abyss (bore to row 3000, not in "all").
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
		if not c in ["files", "start", "ending", "goal", "no_ants"]:
			await _round_trip(c)
	if which in ["all", "start"]:
		await _start()
	if which in ["all", "ending"]:
		await _ending()
	if which in ["all", "goal"]:
		await _goal()
	if which in ["all", "no_ants"]:
		await _no_ants()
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
	game.add_res("amber", 1)
	await process_frame
	game.add_res("amber", -1)   # found and spent again: the top bar keeps it
	var bar: Array = main.econ.hud.visible_res()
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
	_check("%s: the top bar shows the same resources %s" % [c, bar], "amber" in bar and main.econ.hud.visible_res() == bar)
	# --- play on
	var ants: int = main.js.ants.size()
	SceneBot.start(main)
	await _play(secs * 0.5)
	print("PLAYED ON %s: ants %d -> %d, stores %s" % [c, ants, main.js.ants.size(), game.resources])
	_check("%s: the colony lives on" % c, main.js.ants.size() >= ants / 2 and float(main.time) > float(saved.main.time))
	_check("%s: saved again" % c, file.write(SLOT, state.pack(main)) and not file.read(SLOT, state.usable).data.is_empty())
	if c == "young":
		var old: Dictionary = file.read(SLOT).data
		old.erase("bar_res")
		main.free()
		await _scene()
		_check("young: a save from before the top bar's list loads too", state.unpack(main, old))
	_check("%s: no script errors (%d)" % [c, errors.n], errors.n == 0)
	main.free()

# ------------------------------------------------------------------ the start of the game

func _start() -> void:
	print("--- start")
	errors.n = 0
	_clean()
	await _scene()
	_check("start: a test run has no save of its own", main.get_node("SaveRun").slot == "")
	await _with_save()
	_check("start: no save, no question", main.get_node("SaveRun").card == null)
	# a new colony, and a save soon after an upgrade
	await _play(11.0)
	_check("start: nothing saved yet within the first minute", not FileAccess.file_exists(file.path_of(SLOT)))
	game.upgrade_bought.emit("jaws")
	var last: float = main.time + 30.0
	while main.time < last and not FileAccess.file_exists(file.path_of(SLOT)):
		await process_frame
	_check("start: saved after a big moment", FileAccess.file_exists(file.path_of(SLOT)))
	# into the background: at once
	game.add_res("sugar", 77)
	var sugar: int = game.get_res("sugar")
	main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	var d: Dictionary = file.read(SLOT).data
	_check("start: saved at once when the app goes to the background", d.main.time == main.time and int(d.game.resources.sugar) == sugar)
	_check("start: the save before it is kept", FileAccess.file_exists(file.prev_of(SLOT)))
	# the game opens again: go on
	for tap: Array in [["keep"], ["new", "keep"]]:
		await _reopen()
		_check("start: the colony waits behind the card", main.time == d.main.time or main.time - d.main.time < 5.0)
		for id: String in tap:
			await _tap(id)
		_check("start: %s goes on with the colony" % " then ".join(tap), main.get_node("SaveRun").card == null and not paused and game.get_res("sugar") >= sugar)
		var before: float = main.time
		await _play(1.0)
		_check("start: and time runs", main.time > before)
	# the game opens again: start over, asked twice
	await _reopen()
	var bounced: Vector2i = main.sw.NEST + Vector2i(0, 6)   # an ant of the old colony cannot bite this one
	while not main.world.is_solid(bounced):
		bounced.y += 1
	load("res://scripts/dig/dig_fx.gd").reject(bounced)
	await _tap("new")
	_check("start: the first tap throws nothing away", main.get_node("SaveRun").card != null and FileAccess.file_exists(file.path_of(SLOT)))
	await _tap("over")
	for i in 5:
		await process_frame
	main = current_scene
	_check("start: a new colony", main.time < 2.0 and game.get_res("sugar") < sugar and main.js.ants.size() == 12 and not paused)
	_check("start: the old one is gone", not FileAccess.file_exists(file.path_of(SLOT)) and not FileAccess.file_exists(file.prev_of(SLOT)))
	_check("start: its deep layers have their own names and colours", _deep_layers())
	main.world.apply_dig(bounced, 1e9, 99)
	_check("start: and no breakthrough is cheered for what the old colony bounced off",
		main.fx._labels.all(func(l: Dictionary) -> bool: return l.text != "BREAKTHROUGH!"))
	# a file that passes every check but cannot be put into the game
	d.main = {"_front": "nonsense"}
	d.ants = [{"caste": 5}]
	file.write(SLOT, d)
	print("(a script error is expected here)")
	var n := errors.n
	main.free()
	await _scene()
	await _with_save()
	for i in 5:
		await process_frame
	main = current_scene
	_check("start: a save that breaks the load ends in a new colony", main.js.ants.size() == 12 and _bad_files().size() == 1)
	_check("start: no other script errors (%d)" % n, n == 0)
	main.free()

## Every deep layer goes by its own name, and the ground is not painted as one and the same.
func _deep_layers() -> bool:
	var strata: GDScript = load("res://scripts/dig/strata.gd")
	var img: Image = (main.terrain.material_terrain.get_shader_parameter("strata") as Texture2D).get_image()
	var ok := true
	var tints := {}
	for b: Dictionary in load("res://scripts/slice/deep_bands.gd").BANDS:
		var row := int(b.gate) + 60
		ok = ok and strata.name_at(float(row - main.world.surface_y)) == b.name
		tints[img.get_pixel(0, row)] = true
	return ok and tints.size() > 5

## Closed while the ending's card is up: it is up again, and a tap still puts it away.
func _ending() -> void:
	print("--- ending")
	errors.n = 0
	_clean()
	await _scene()
	await _with_save()
	await _play(11.0)
	main.late.heart_reached()
	while main.late._end_a < 1.0:
		await process_frame
	main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await _reopen()
	await _tap("keep")
	while main.late._heart_t < 5.0:
		await process_frame
	_check("ending: the card is up again", main.late._end_a >= 1.0 and not main.late._end_closing)
	await _touch(root.get_visible_rect().size * 0.5)
	_check("ending: a tap closes it", main.late._end_closing)
	_check("ending: no script errors (%d)" % errors.n, errors.n == 0)
	main.free()

## Closed after a layer was broken open: the goal line does not send the colony there again.
func _goal() -> void:
	print("--- goal")
	errors.n = 0
	_clean()
	await _scene()
	await _with_save()
	await _play(11.0)
	var ups: GDScript = load("res://scripts/economy/upgrade_defs.gd")
	for r: String in ups.next_cost("mandibles"):
		game.add_res(r, 60)
	ups.buy("mandibles")
	while main.econ.goal._gate.is_empty():
		await process_frame
	await _play(2.0)
	var old := ["reach1", "break1"]
	_check("goal: the new layer is the goal", main.econ.goal._goal.key in old)
	main.econ.goal.finish_break(1)
	await _play(4.0)
	_check("goal: then the next one", not main.econ.goal._goal.key in old)
	main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	var said := {}
	var listen := func() -> void:
		if is_instance_valid(main) and not main.econ.goal._goal.is_empty():
			said[main.econ.goal._goal.key] = true
	process_frame.connect(listen)   # (the goal line already runs behind the start card)
	await _reopen()
	await _tap("keep")
	await _play(3.0)
	process_frame.disconnect(listen)
	_check("goal: and still after loading (%s)" % ", ".join(said.keys()), not said.has("reach1") and not said.has("break1"))
	_check("goal: no script errors (%d)" % errors.n, errors.n == 0)
	main.free()

## Closed while every ant is dead and only eggs are left: the colony is kept, and the eggs hatch.
func _no_ants() -> void:
	print("--- no_ants")
	errors.n = 0
	_clean()
	await _scene()
	await _with_save()
	await _play(11.0)
	main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	var alive := FileAccess.get_file_as_bytes(file.path_of(SLOT))
	for a: Object in main.js.ants.duplicate():
		main.js.lose_ant(a, "gas")
	await _play(1.0)
	main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	var none := FileAccess.get_file_as_bytes(file.path_of(SLOT))
	# no_ants.save was written by the game that still refused such a save
	var old := FileAccess.get_file_as_bytes("res://scripts/save/tests/no_ants.save")
	var cut := none.slice(0, none.size() / 2)
	for c: Array in [["no ants, both files", none, none, 0], ["no ants, an older game's file", old, PackedByteArray(), 0],
			["newest cut off, no ants in the one before", cut, none, 1], ["newest cut off, ants in the one before", cut, alive, 1]]:
		await _comes_back(c[0], c[1], c[2], c[3])
	_check("no_ants: no script errors (%d)" % errors.n, errors.n == 0)
	main.free()

## The game starts with these two files (last, prev): the colony is there, `bad` files are set aside, and it lives.
func _comes_back(what: String, last: PackedByteArray, prev: PackedByteArray, bad: int) -> void:
	_clean()
	_put(file.path_of(SLOT), last)
	if not prev.is_empty():
		_put(file.prev_of(SLOT), prev)
	var want: Dictionary = file.unpack(prev if bad > 0 else last).data
	await _reopen()
	var line: Object = load("res://scripts/slice/msg_line.gd")._inst
	var said: Array = ([line._cur] + line._queue).map(func(l: Dictionary) -> String: return l.get("text", "")) + line._recent.keys()
	_check("no_ants: %s: %d set aside" % [what, bad], _bad_files().size() == bad)
	_check("no_ants: %s: says %s" % [what, "that an older one was loaded" if bad > 0 else "nothing of damage"],
		said.has("The last save was damaged: an older one was loaded") if bad > 0 else said.all(func(l: String) -> bool: return not l.contains("damaged")))
	if main.get_node("SaveRun").card == null:
		return
	await _tap("keep")
	_check("no_ants: %s: the same colony (%d ants, %d eggs)" % [what, main.js.ants.size(), main.brood.items.size()],
		main.js.ants.size() == want.ants.size() and main.brood.items.size() >= want.brood.size() and main.time - want.main.time < 5.0)
	if want.ants.is_empty():
		while main.js.ants.is_empty() and main.time - want.main.time < 40.0:
			await process_frame
		_check("no_ants: %s: an egg hatched after %.0f s" % [what, main.time - want.main.time], not main.js.ants.is_empty())

## Let this scene's save node work, on the test's own file.
func _with_save() -> void:
	var s: Node = main.get_node("SaveRun")
	s.slot = SLOT
	s.set_process(true)
	s._ready()
	await process_frame
	await process_frame

func _reopen() -> void:
	main.free()
	await _scene()
	await _with_save()
	var n := 0
	while not paused and n < 200:
		n += 1
		await process_frame
	_check("start: the card is up and the world holds still", paused and main.get_node("SaveRun").card != null)

func _tap(id: String) -> void:
	var card: Node = main.get_node("SaveRun").card
	while card._t < 0.7:
		await process_frame
	await _touch((card._rects()[id] as Rect2).get_center())

func _touch(at: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventScreenTouch.new()
		e.position = at
		e.pressed = down
		root.push_input(e, true)
		await process_frame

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
	# a soldier plugs a tunnel, and a raid party runs into its shield
	for id: String in ["caste_soldier", "trait_shield_head"]:
		game.upgrades[id] = 1
	var posts: Object = load("res://scripts/evolution/shield_posts.gd").ensure(main.js)
	posts.burrow = main.sw.BURROW
	var cut: Dictionary = posts.suggested_cut()
	if cut.is_empty():
		for c in _tunnels():
			cut = posts._cut_at(c)
			if cut.has("cells"):
				break
	var a: Object = main.colony.spawn("soldier", cut.stand)
	main.js.adopt(a, false)
	posts.post(a, cut)
	_check("a shield soldier is posted", posts.is_posted(a) and not main.js.ants.has(a))
	posts.start_raid(2, 0.5, 0.5)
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
