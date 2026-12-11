extends Node2D
## Demo scene for the jobs piece: "Storm Night". One screen, eight real ants, two threats, no dirt.
## A storm is coming (the crater feeds the open shaft; an old root crack takes the overflow) and a
## raider beetle is digging toward the sugar store. See JobsStormLevel for the ways to win.
## The player only gives orders (wall here, dig there, rally there, N ants on each job); the brains
## do the rest, including reflexes (flee water, scatter from / charge the raider).
## With --autoplay a scripted player uses REAL input events (Input.parse_input_event) to play the
## clever line: cut the sill into the beetle's hollow and wall the shaft with the spoil. No guards.
## "--orders=<plan> [--real] [--delay=s] [--trace]" runs other plans headless and prints the result.

var js: JobsSystem
var bar: JobsBar
var hud: JobsHud
var cam: CameraRig
var scen: JobsScenario
var weather: FluidWeather
var sim: FluidSim
var finger: Node2D
var storm_fx: JobsStormFx
var _mod: CanvasModulate
var _finger_pos := Vector2(-100, -100)
var _finger_down := false
var _finger_t := 9.0
const ANTS := 8
const RAIN := 0.22
const AUTO_CLOCK := {"storm_at": 7.2, "buildup": 1.2, "len": 3.0, "raider_at": 8.6, "wade": 1.8, "rain": 0.5, "speed": 96.0}

func _ready() -> void:
	Game.reset()
	Engine.time_scale = 1.0       # a fast-forwarded night must not carry into the retry
	seed(4242)                    # ant animation jitter uses the global RNG: keep runs repeatable
	var wd := JobsStormLevel.build()
	Game.setup_world(wd)
	Game.nest_cell = JobsStormLevel.DEPOT
	Game.dig_power = 2.4          # demo pacing: a colony with a couple of dig upgrades
	Game.add_res("sugar", 6)          # no dirt in store: every wall has to be dug for first

	sim = FluidSim.new()
	sim.name = "FluidSim"
	add_child(sim)
	sim.setup(wd)
	sim.time_scale = 1.4
	weather = FluidWeather.new()
	weather.name = "Weather"
	weather.max_rain_rate = RAIN
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rain="):
			weather.max_rain_rate = float(arg.trim_prefix("--rain="))
	add_child(weather)
	weather.setup(sim)

	var sky := FluidSkyView.new()
	add_child(sky)
	sky.setup(wd, weather)
	var terrain := TerrainView.new()
	add_child(terrain)
	terrain.setup(wd)
	terrain.sky.visible = false          # the storm sky replaces the fair-weather one
	terrain.fog.visible = false          # the whole level is known: it's a puzzle, not exploration
	terrain.designation.visible = false  # the jobs overlay draws marks with frontier/claim detail
	var wet := FluidWetView.new()
	add_child(wet)
	wet.setup(wd, sim)

	var overlay := JobsOverlay.new()
	add_child(overlay)
	var colony := AntColony.new()
	colony.name = "Colony"
	colony.ambient = false               # job brains drive every ant, idle ones included
	colony.greet_chance = 0.05           # fewer antenna-greeting stops in the busy corridor
	add_child(colony)

	js = JobsSystem.new()
	js.name = "Jobs"
	add_child(js)
	js.setup(wd, colony)
	js.sim = sim
	js.visual_scale = 1.6
	js.rest_spot = JobsStormLevel.REST     # idlers rest by the brood, out of the work traffic
	js.dig_nudge = false                   # a finished cut is a finished order here, not a stall
	js.idle_help = false                   # resting ants are the "par" measure: they stay off work
	js.spawn_ants(ANTS)
	for a in js.ants:
		a.speed = 84.0                     # demo pacing: a quick crew on a small map
	var raider := JobsRaider.new()
	raider.name = "Raider"
	add_child(raider)
	raider.setup(js, JobsStormLevel.BURROW, JobsStormLevel.DEPOT)

	var props := JobsProps.new()
	props.name = "JobProps"
	add_child(props)
	props.setup(js)

	var water := FluidWaterView.new()
	add_child(water)
	water.setup(wd, sim)
	storm_fx = JobsStormFx.new()
	add_child(storm_fx)
	var rain := FluidRainView.new()
	add_child(rain)
	rain.setup(wd, weather)
	var fx := DigFx.new()
	add_child(fx)
	fx.setup(wd)
	fx.shake_scale = 0.0                 # keep the camera still: the whole level is on one screen
	_mod = CanvasModulate.new()
	add_child(_mod)

	scen = JobsScenario.new()
	scen.name = "Scenario"
	add_child(scen)
	# test hook: "--orders=none|haul|guards" runs the autoplay clock with a different (or no) plan
	var plan := ""
	var real := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--orders="):
			plan = arg.trim_prefix("--orders=")
		real = real or arg == "--real"
	if (Game.autoplay or plan != "") and not real:
		# the critic's 15-second cut: same level and rules, a faster clock
		scen.storm_at = AUTO_CLOCK.storm_at
		scen.storm_buildup = AUTO_CLOCK.buildup
		scen.storm_len = AUTO_CLOCK.len
		scen.raider_at = AUTO_CLOCK.raider_at
		raider.wade_give_up = AUTO_CLOCK.wade
		weather.max_rain_rate = AUTO_CLOCK.rain
		for a in js.ants:
			a.speed = AUTO_CLOCK.speed
	scen.setup(js, sim, weather, raider)
	storm_fx.setup(js, scen, weather)
	scen.started = Game.autoplay or plan != ""   # hand play opens on the briefing card
	overlay.scen = scen
	overlay.setup(js)

	cam = CameraRig.new()
	add_child(cam)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -40, wd.width * ts, wd.height * ts + 40 + JobsBar.PANEL_H / 2.0)
	cam.set_zoom_level(cam.min_zoom())
	var vis := get_viewport_rect().size / cam.zoom
	cam.position = Vector2(wd.width * ts * 0.5, -26 + vis.y * 0.5)
	cam.clamp_to_bounds()

	var ui := CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	bar = JobsBar.new()
	ui.add_child(bar)
	bar.setup(js)
	hud = JobsHud.new()
	ui.add_child(hud)
	hud.setup(js, bar, scen)
	hud.retry_tip = "tap to try another plan"
	hud.show_ff = true
	hud.result_dismissed.connect(func(): get_tree().reload_current_scene())

	var labels_layer := CanvasLayer.new()
	labels_layer.layer = 5
	add_child(labels_layer)
	var labels := JobsLabels.new()
	labels_layer.add_child(labels)
	labels.setup(js, hud)

	var input := JobsInput.new()
	add_child(input)
	input.setup(js, bar, cam)
	input.wide_brush = false             # the puzzle wants tile-exact marks (a two-tile sill)
	input.hud = hud
	overlay.input = input

	if OS.get_cmdline_user_args().has("--trace"):
		Game.event.connect(func(k: String, d: Dictionary):
			if k in ["built", "drain_open", "raider_flooded_out", "raider_routed", "ant_lost"]:
				print("  EV t=%.1f %s %s" % [scen.t, k, d.get("cell", "")]))
	if OS.get_cmdline_user_args().has("--builders"):
		_trace_builders()
	if plan != "":
		_test_plan(plan)
	elif Game.autoplay:
		var fl := CanvasLayer.new()
		fl.layer = 20
		add_child(fl)
		finger = Node2D.new()
		finger.draw.connect(_draw_finger)
		fl.add_child(finger)
		_autoplay()

func _process(delta: float) -> void:
	_finger_t += delta
	if finger:
		finger.queue_redraw()
	# storm light: the scene dims under the clouds, lightning flashes it (UI layers are unaffected)
	var base := Color(1, 1, 1).lerp(Color(0.8, 0.83, 0.9), weather.cloud)
	_mod.color = base.lerp(Color(1.15, 1.15, 1.25), weather.flash * 0.6)

# ---------------------------------------------------------------- scripted player

func _draw_finger() -> void:
	var a := 1.0 if _finger_down else clampf(1.0 - _finger_t / 0.5, 0.0, 1.0)
	if a <= 0.0:
		return
	finger.draw_circle(_finger_pos, 26.0, Color(1, 1, 1, 0.22 * a))
	finger.draw_arc(_finger_pos, 26.0, 0, TAU, 32, Color(1, 1, 1, 0.8 * a), 3.0)
	if not _finger_down:
		finger.draw_arc(_finger_pos, 26.0 + (1.0 - a) * 24.0, 0, TAU, 32, Color(1, 1, 1, 0.5 * a), 2.0)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _touch(p: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = p
	e.pressed = pressed
	Input.parse_input_event(e)
	_finger_pos = p
	_finger_down = pressed
	_finger_t = 0.0

func _drag_event(p: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = p
	e.relative = rel
	Input.parse_input_event(e)
	_finger_pos = p

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _frames(3)
	_touch(p, false)
	await _frames(4)

func _tap_ui(kind: String, id: String) -> void:
	await _tap(bar.button_center(kind, id))

## Press on the first cell, drag through the rest (screen-space lerp), release.
func _drag_cells(cells: Array, frames: int) -> void:
	var pts: Array[Vector2] = []
	for c in cells:
		pts.append(_cell_screen(c))
	_touch(pts[0], true)
	await _frames(2)
	var last := pts[0]
	var seg_frames := maxi(1, frames / (pts.size() - 1))
	for s in range(1, pts.size()):
		for i in range(1, seg_frames + 1):
			var p := pts[s - 1].lerp(pts[s], float(i) / seg_frames)
			_drag_event(p, p - last)
			last = p
			await _frames(1)
	await _frames(2)
	_touch(last, false)
	await _frames(3)

func _autoplay() -> void:
	await _frames(12)
	var L := JobsStormLevel
	# 1) No dirt in the store, two threats. The clever read: the beetle's tunnel dips lower than
	#    the hall floor, and only a two-tile sill keeps them apart. Cut it: the spoil is wall dirt,
	#    and any water that gets in will run off into the beetle's hollow.
	await _tap_ui("tool", JobsDef.TOOL_DIG)
	await _drag_cells([L.SILL[0], L.SILL[1]], 6)
	for i in 2:
		await _tap_ui("plus", JobsDef.DIG)
	# 2) Those two clods wall the shaft where it meets the hall roof (the short climb).
	await _tap_ui("tool", JobsDef.TOOL_BUILD)
	var foot := L.shaft_foot_cells()
	await _drag_cells([foot[0], foot[foot.size() - 1]], 6)
	for i in 2:
		await _tap_ui("plus", JobsDef.BUILD)
	await _tap_ui("tool", JobsDef.TOOL_LOOK)
	Capture.shot("jobs_orders")
	# 3) Inspect a builder on its way up with sill dirt.
	await _frames(150)
	var b := _ant_with(func(a: Ant): return a.job == JobsDef.BUILD and a.carrying != "")
	if b != null:
		await _tap(_screen(b.position))
	while scen.storm_in() > -1.6:
		await _frames(5)
	Capture.shot("jobs_storm")
	# 4) The raider climbs out into its own flooded tunnel: inspect it.
	while not scen.raider_active():
		await _frames(5)
	await _frames(40)
	if scen.raider.visible_in_world():
		await _tap(_screen(scen.raider.position))
	await _frames(30)
	Capture.shot("jobs_raider")
	while scen.result.is_empty():
		await _frames(5)
	await _frames(70)          # let all three stars pop in
	Capture.shot("jobs_result")

func _trace_builders() -> void:
	while true:
		await _frames(30)
		for a in js.ants:
			if a.job == JobsDef.BUILD:
				var b: JobsBrain = js.brains[a]
				print("  t=%.1f B%d %s st=%s carry=%s:%d cell=%s dest=%s tgt=%s loose=%d" % [scen.t, js.ant_number(a), JobsBrain.S.keys()[b.state], b.status,
					a.carrying, a.carry_amount, a.cell, b.dest, b.target, js.loose_material()])

func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p

func _ant_with(pred: Callable) -> Ant:
	for a in js.ants:
		if pred.call(a):
			return a
	return null

## Alternative plans for testing the outcome model (no scripted taps: orders given directly, a few
## seconds in, as a quick player would). "--real" keeps the hand-play clock.
func _test_plan(plan: String) -> void:
	var delay := PLAN_DELAY
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--delay="):
			delay = float(arg.trim_prefix("--delay="))
	await _frames(int(60 * delay))
	var L := JobsStormLevel
	match plan:
		"naive", "thorough":   # dig some dirt, wall the shaft (and the crack), hold the tunnel
			for x in range(15, 19):
				js.designate_dig(Vector2i(x, 16))
			for c in L.seal_cells():
				js.designate_build(c)
			if plan == "thorough":
				js.designate_build(Vector2i(8, 16))
			js.set_guard_flag(Vector2i(21, 20))
			_staff({JobsDef.DIG: 2, JobsDef.BUILD: 3, JobsDef.GUARD: 3})
		"lean_wall":   # brute force on a budget: wall both ways in, two guards
			for x in range(15, 18):
				js.designate_dig(Vector2i(x, 16))
			for c in L.shaft_foot_cells():
				js.designate_build(c)
			js.designate_build(Vector2i(8, 16))
			js.set_guard_flag(Vector2i(21, 20))
			_staff({JobsDef.DIG: 1, JobsDef.BUILD: 1, JobsDef.GUARD: 2})
		"moat", "moat_only", "moat_low":   # cut the sill, wall the shaft with its two clods
			for c in L.SILL:
				js.designate_dig(c)
			if plan == "moat_low":
				for c in L.shaft_foot_cells():
					js.designate_build(c)
				_staff({JobsDef.DIG: 2, JobsDef.BUILD: 2})
			elif plan == "moat":
				for c in L.seal_cells():
					js.designate_build(c)
				_staff({JobsDef.DIG: 2, JobsDef.BUILD: 2})
			else:
				_staff({JobsDef.DIG: 2})
		"spill":
			for c in L.spill_cells():
				js.designate_dig(c)
			js.set_guard_flag(Vector2i(21, 20))
			_staff({JobsDef.DIG: 3, JobsDef.GUARD: 3})
		"haul":       # no wall, no drain: just haulers, who carry the brood to dry ground
			_staff({JobsDef.HAUL: 4, JobsDef.GUARD: 3})
		"haul_flag", "haul_guard":   # haulers carry the brood up to the hall's west roof at once
			js.set_haul_flag(Vector2i(7, 17))
			if plan == "haul_guard":
				js.set_guard_flag(Vector2i(19, 21))
				_staff({JobsDef.HAUL: 4, JobsDef.GUARD: 3})
			else:
				_staff({JobsDef.HAUL: 4})
		"guards":
			_staff({JobsDef.GUARD: 3})
		"ui":         # UI check: marks along the bottom of the view, under the hint pill
			for x in range(2, 26):
				js.designate_dig(Vector2i(x, 35))
			_staff({JobsDef.DIG: 1})
		"m_crack", "m_shaft":   # measurement: one inlet pre-walled at once
			var cells: Array[Vector2i] = L.seal_cells() if plan == "m_crack" else [Vector2i(8, 16)]
			for c in cells:
				js.world.set_tile(c, Tiles.BUILT_WALL)
	while scen.result.is_empty():
		await _frames(60)
		if OS.get_cmdline_user_args().has("--trace"):
			print("t=%.0f hall=%.1f rows=%d U=%.1f rained=%.1f raider=%s" % [scen.t, scen.nest_water(), scen.flood_rows(),
				_region_water(Rect2i(22, 21, 5, 5)), sim.total_rained, JobsRaider.S.keys()[scen.raider.state]])
			if OS.get_cmdline_user_args().has("--builders"):
				for a in js.ants:
					if a.job == JobsDef.BUILD:
						var b: JobsBrain = js.brains[a]
						print("    B%d %s st=%s carry=%s:%d cell=%s tgt=%s dirt=%d loose=%d" % [js.ant_number(a), JobsBrain.S.keys()[b.state], b.status,
							a.carrying, a.carry_amount, a.cell, b.target, Game.get_res("dirt"), js.unclaimed_pickups()])
	if plan == "retry":
		hud.dismiss_result()
		return
	print("RESULT %s stars=%d %s %s t=%.1f sealed=%s moat=%s drained=%s peak=%d" % [plan, scen.result.stars,
		scen.result.rows, scen.result.story, scen.t, scen.sealed_inlets.keys(), scen.moat, scen.drained, scen._peak_rows])
	if not OS.get_cmdline_user_args().has("--hold"):   # --hold keeps the result card up (screenshots)
		get_tree().quit()

const PLAN_DELAY := 6.0

func _region_water(r: Rect2i) -> float:
	var m := 0.0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			m += js.water_at(Vector2i(x, y))
	return m

func _staff(n: Dictionary) -> void:
	for job in n:
		for i in int(n[job]):
			js.assign_nearest(job)
