extends Node2D
## Demo scene for the jobs piece: "Storm Night". One screen, twelve real ants, two threats.
## A storm is coming and the nest shaft is open; a raider beetle is digging toward the sugar store.
## The player only gives orders (wall here, dig there, rally there, N ants on each job); the brains
## do the rest, including reflexes (flee water, scatter from / charge the raider).
## With --autoplay a scripted player uses REAL input events (Input.parse_input_event): walls the
## shaft, marks a drain into the old cave, staffs the jobs, plants a rally flag in the east tunnel and
## inspects a few ants. Rain still gets in before the wall closes; the drain and the guards save it.

var js: JobsSystem
var bar: JobsBar
var hud: JobsHud
var cam: CameraRig
var scen: JobsScenario
var weather: FluidWeather
var sim: FluidSim
var finger: Node2D
var _mod: CanvasModulate
var _finger_pos := Vector2(-100, -100)
var _finger_down := false
var _finger_t := 9.0

func _ready() -> void:
	Game.reset()
	seed(4242)                    # ant animation jitter uses the global RNG: keep runs repeatable
	var wd := JobsStormLevel.build()
	Game.setup_world(wd)
	Game.nest_cell = JobsStormLevel.DEPOT
	Game.dig_power = 2.4          # demo pacing: a colony with a couple of dig upgrades
	Game.add_res("dirt", 3)
	Game.add_res("sugar", 6)

	sim = FluidSim.new()
	sim.name = "FluidSim"
	add_child(sim)
	sim.setup(wd)
	sim.time_scale = 1.4
	weather = FluidWeather.new()
	weather.name = "Weather"
	weather.max_rain_rate = 0.4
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
	colony.greet_chance = 0.12           # fewer antenna-greeting stops in the busy corridor
	add_child(colony)

	js = JobsSystem.new()
	js.name = "Jobs"
	add_child(js)
	js.setup(wd, colony)
	js.sim = sim
	js.visual_scale = 1.8
	js.spawn_ants(12)
	for a in js.ants:
		a.speed = 64.0                     # demo pacing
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
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--orders="):
			plan = arg.trim_prefix("--orders=")
	if Game.autoplay or plan != "":
		scen.storm_at = 2.6
		scen.storm_buildup = 1.6
		scen.storm_len = 6.0
		scen.raider_at = 5.2
	scen.setup(js, sim, weather, raider)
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

	var labels_layer := CanvasLayer.new()
	labels_layer.layer = 5
	add_child(labels_layer)
	var labels := JobsLabels.new()
	labels_layer.add_child(labels)
	labels.setup(js, hud)

	var input := JobsInput.new()
	add_child(input)
	input.setup(js, bar, cam)
	input.hud = hud
	overlay.input = input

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

func _ant_screen(job: String, prefer_right := true) -> Vector2:
	var best: Ant = null
	for a in js.ants:
		if a.job == job and (best == null or (a.position.x > best.position.x) == prefer_right):
			best = a
	return get_viewport().get_canvas_transform() * best.position if best else Vector2.ZERO

func _autoplay() -> void:
	await _frames(12)
	# 1) Storm first: wall the shaft at the crater lip, put two builders on it.
	await _tap_ui("tool", JobsDef.TOOL_BUILD)
	var seal := JobsStormLevel.seal_cells()
	await _drag_cells([seal[0], seal[seal.size() - 1]], 8)
	for i in 2:
		await _tap_ui("plus", JobsDef.BUILD)
	# 2) A spillway from the chamber floor into the old sinkhole, so whatever gets in runs off to the
	#    cave. Four diggers: two can bite each tile from different sides.
	await _tap_ui("tool", JobsDef.TOOL_DIG)
	await _drag_cells([Vector2i(JobsStormLevel.SPILL_X1, JobsStormLevel.SPILL_Y1), Vector2i(JobsStormLevel.SPILL_X0, JobsStormLevel.SPILL_Y1)], 8)
	await _drag_cells([Vector2i(JobsStormLevel.SPILL_X0, JobsStormLevel.SPILL_Y0), Vector2i(JobsStormLevel.SPILL_X1, JobsStormLevel.SPILL_Y0)], 8)
	for i in 4:
		await _tap_ui("plus", JobsDef.DIG)
	# 3) Lemmings-style: arm Haul and tap two ants by the store.
	await _tap_ui("card", JobsDef.HAUL)
	for i in 2:
		await _frames(3)
		await _tap(_ant_screen(JobsDef.IDLE, true))
	await _tap_ui("card", JobsDef.HAUL)
	Capture.shot("jobs_orders")
	# 4) Something is digging in the east: rally flag in that tunnel, two guards.
	await _tap_ui("tool", JobsDef.TOOL_FLAG)
	await _tap(_cell_screen(Vector2i(21, 21)))
	for i in 2:
		await _tap_ui("plus", JobsDef.GUARD)
	# 5) Look mode: inspect a digger.
	await _tap_ui("tool", JobsDef.TOOL_LOOK)
	await _frames(20)
	await _tap(_ant_screen(JobsDef.DIG, false))
	await _frames(120)
	Capture.shot("jobs_storm")
	# 6) The raider shows up: inspect it, then a guard.
	while not scen.raider_active():
		await _frames(5)
	await _frames(40)
	await _tap(get_viewport().get_canvas_transform() * scen.raider.position)
	await _frames(70)
	Capture.shot("jobs_fight")
	await _tap(_ant_screen(JobsDef.GUARD, false))
	await _frames(120)
	Capture.shot("jobs_drain")
	while scen.result.is_empty():
		await _frames(10)
	await _frames(40)
	Capture.shot("jobs_result")



## Alternative plans for testing the outcome model (no scripted taps, orders given directly).
func _test_plan(plan: String) -> void:
	await _frames(10)
	match plan:
		"haul":       # no wall, no drain: just haulers, who carry the brood to dry ground
			for i in 4:
				js.assign_nearest(JobsDef.HAUL)
			for i in 3:
				js.assign_nearest(JobsDef.GUARD)
		"guards":     # guards only, at the store
			for i in 4:
				js.assign_nearest(JobsDef.GUARD)
	while scen.result.is_empty():
		await _frames(10)
	print("RESULT ", scen.result.title, " ", scen.result.rows, " ", scen.result.story, " t=", scen.t)
