extends Node2D
## Fluids demo: a pre-dug tunnel network under a shallow valley. A storm rolls in, runoff
## pours down the entrance shaft and the lowest tunnels flood first. With --autoplay the
## scripted player then (all with real touch events), while the shaft is still pouring,
## taps a slope high in the shaft: its ghost snaps down to the mid tunnel's floor, and a
## second tap on the same spot builds it, so the falling sheet lands on it and turns into
## the side tunnel and its deep cistern while the tunnels below stop filling. Then it
## seals the entrance (the rest of the storm pools as a surface lake) and drops drains
## (each piped to a soak tank that can fill up) into the low spots to empty them.
## Dev aids: --fluid-dam (dam-break repro), --fluid-log, --fluid-probe, --fluid-cam=x,y,zoom.

@onready var cam: CameraRig = $Camera

var world: WorldData
var sim: FluidSim
var weather: FluidWeather
var tools: FluidTools
var _frame := 0
var _mod: CanvasModulate
var water: FluidWaterView
var _profile := OS.get_cmdline_user_args().has("--fluid-profile")
var _prof := Vector3.ZERO
var _probe := OS.get_cmdline_user_args().has("--fluid-probe")  # sim usec sum, draw usec sum, frames

const ENTRANCE := Vector2i(29, 15)
const SUMP_FLOOR := Vector2i(13, 45)
const SLOPE_TAP := Vector2i(29, 25)       ## high in the shaft: the slope snaps down to the mid tunnel (tapped twice)
const SURFACE_TAP := Vector2i(20, 11)
const BOTTOM_SEAL := Vector2i(23, 40)
const TUNNEL_DRAIN := Vector2i(32, 41)
const CISTERN_FLOOR := Vector2i(47, 48)
const POCKET_FLOOR := Vector2i(36, 44)

func _ready() -> void:
	world = WorldGen.generate()
	_shape_world(world)
	Game.setup_world(world)
	sim = FluidSim.new()
	sim.name = "FluidSim"
	add_child(sim)
	sim.setup(world)
	sim.time_scale = 2.0
	sim.rain_soak = 0.2   # open ground drinks a little of the rain; ponds soak away after it
	sim.sump_rate = 0.3   # tunnel water only soaks away slowly, at the lowest point of each pool
	sim.open_seep_rate = 0.5   # a lake on the valley floor sinks into the ground slowly, level and flat
	weather = FluidWeather.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(sim)

	var sky := FluidSkyView.new()
	add_child(sky)
	sky.setup(world, weather)
	var terrain := FluidTerrainView.new()
	add_child(terrain)
	terrain.setup(world)
	var wetv := FluidWetView.new()
	add_child(wetv)
	wetv.setup(world, sim)
	water = FluidWaterView.new()
	add_child(water)
	water.setup(world, sim)
	var structs := FluidStructureView.new()
	add_child(structs)
	structs.setup(world, sim)
	var rain := FluidRainView.new()
	add_child(rain)
	rain.setup(world, weather)
	tools = FluidTools.new()
	add_child(tools)
	tools.setup(world, sim, weather)
	tools.status_rect = Rect2(14, 124, 460, 70)
	_mod = CanvasModulate.new()
	add_child(_mod)
	move_child(cam, -1)

	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -300, world.width * ts, world.height * ts + 300)
	cam.set_zoom_level(1.42)
	cam.position = Vector2(30 * ts, 31 * ts)
	cam.clamp_to_bounds()
	_debug_cam()
	if Game.autoplay:
		weather.max_rain_rate = 1.1
		weather.start_storm(6.5, 0.8)
	else:
		# hand play: a storm now, then more every so often
		weather.auto_cycle = true
		weather.clear_time = Vector2(25, 45)
		weather.storm_time = Vector2(6, 9)
		weather.start_storm(7.0, 3.0)

## Valley funnelling runoff to a shaft, and a tunnel network with a deep sump.
func _shape_world(wd: WorldData) -> void:
	var sy := wd.surface_y
	# ground slopes down in short steps toward the shaft at x=29..30, so runoff reaches it
	for x in range(1, wd.width - 1):
		var g := ground_row(x)
		for y in range(0, wd.height - 1):
			var c := Vector2i(x, y)
			if y < g:
				wd.tiles[wd.idx(c)] = Tiles.AIR
			elif y < sy:
				wd.tiles[wd.idx(c)] = Tiles.SOIL if (x + y) % 7 != 0 else Tiles.CLAY
			else:
				break
	# keep the network's walls diggable but sound: clay/soil, no stray ore gaps
	_box(wd, 29, 15, 30, 41)       # entrance shaft
	_box(wd, 16, 21, 28, 23)       # upper gallery
	_box(wd, 13, 19, 19, 23)       # dry nest chamber
	_box(wd, 31, 29, 44, 31)       # mid tunnel
	_box(wd, 41, 27, 51, 48)       # deep cistern off the mid tunnel: where a slope can send the runoff
	_box(wd, 14, 39, 36, 41)       # bottom tunnel
	_box(wd, 11, 39, 16, 45)       # sump: the lowest point
	_box(wd, 34, 39, 38, 44)       # small pocket
	# the starter nest chamber from WorldGen is not part of this network: refill it
	for y in range(sy, sy + 3):
		for x in range(27, 34):
			var c := Vector2i(x, y)
			if y >= ground_row(x) and not (x >= 29 and x <= 30):
				wd.tiles[wd.idx(c)] = Tiles.SOIL

## First solid row of the demo's surface at column x.
static func ground_row(x: int) -> int:
	var d := absf(x - 29.5)
	# ridges just inside the view's edges hold the valley's lake on screen
	if d >= 19.0 and d <= 22.0:
		return 6 if d >= 20.0 else 7
	return clampi(15 - int((d - 1.5) / 3.0), 8, 15)

func _box(wd: WorldData, x0: int, y0: int, x1: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR

func _process(_d: float) -> void:
	# storm light: the whole scene dims under the clouds, lightning flashes it
	var c := weather.cloud
	var base := Color(1, 1, 1).lerp(Color(0.68, 0.72, 0.8), c)
	_mod.color = base.lerp(Color(1.15, 1.15, 1.25), weather.flash * 0.6)

func _physics_process(_d: float) -> void:
	_frame += 1
	if _frame == _cam_frame:
		_debug_cam()
	if _profile:
		_prof += Vector3(sim.frame_usec, water.draw_usec, 1)
		if _frame % 100 == 0:
			print("fluids profile f%d: sim %.2f ms, water draw %.2f ms, active cells %d" % [_frame, _prof.x / _prof.z / 1000.0, _prof.y / _prof.z / 1000.0, sim._next.size()])
			_prof = Vector3.ZERO
	if _probe and _frame % 10 == 0:
		_print_probe()
	if _dam_test:
		_dam_script()
	if _log and _frame % 10 == 0:
		print("f%d under %.1f bottomR %.1f bottomL %.1f gallery %.1f mid %.1f shaft %.1f lake %.1f" % [_frame, sim.mass_underground(), _region(24, 39, 38, 44), _region(11, 39, 22, 45), _region(16, 21, 28, 23), _region(39, 27, 51, 48), _region(29, 15, 30, 38), _region(1, 0, 58, 14)])
	if not Game.autoplay:
		return
	match _frame:
		# act 1 (0-190): the storm's runoff pours down the shaft; the lowest tunnels flood
		# first, then the shaft starts filling from the bottom up
		160:
			Capture.shot("fluids_rising")
		# act 2: while the shaft is still pouring, a slope tapped high in the shaft snaps
		# down to the mid tunnel's floor (ghost + arrow + water path); tapping the same spot
		# again builds it, and the falling sheet now lands on it and turns into the side
		# tunnel and its cistern, so nothing more reaches the flooded tunnels below
		164:
			_cam_to(Vector2(35, 30), 2.3, 0.5)
		190:
			_tap(tools.button_center("slope"))
		198:
			_tap_world(SLOPE_TAP)
		216:
			Capture.shot("fluids_slope_preview")
		226:
			_tap_world(SLOPE_TAP)       # the same spot: the ghost snapped below it, still builds
		290:
			Capture.shot("fluids_slope_turns")
		294:
			_cam_to(Vector2(30, 32), 1.42, 0.4)
		# act 3: seal the entrance (preview, then build): the rest of the storm's runoff
		# pools on the surface as a lake instead of pouring in
		322:
			_tap(tools.button_center("seal"))
		330:
			_tap_world(ENTRANCE)
		348:
			Capture.shot("fluids_seal_preview")
		356:
			_tap_world(ENTRANCE)
		# act 4: drains in the low spots; each pipes down to a soak tank in the rock
		384:
			_tap(tools.button_center("drain"))
		394:
			_tap_world(SURFACE_TAP)    # a miss: drains are for tunnel floors, not open ground
		# (each drain: the first tap shows the ghost grate, the second builds it)
		404:
			_tap_world(SUMP_FLOOR)
		412:
			_tap_world(SUMP_FLOOR)
		422:
			_tap_world(TUNNEL_DRAIN)
		430:
			_tap_world(TUNNEL_DRAIN)
		440:
			_tap_world(POCKET_FLOOR)
		448:
			_tap_world(POCKET_FLOOR)
		458:
			_tap_world(CISTERN_FLOOR)
		466:
			_tap_world(CISTERN_FLOOR)
		600:
			Capture.shot("fluids_draining")
		860:
			Capture.shot("fluids_fixed")

## Autoplay camera move: glide to a cell-space point and zoom.
func _cam_to(c: Vector2, z: float, dur: float) -> void:
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var p0 := cam.position
	var z0 := cam.zoom.x
	tw.tween_method(func(k: float) -> void:
		cam.position = p0.lerp(c * Tiles.TILE_SIZE, k)
		cam.set_zoom_level(lerpf(z0, z, k)), 0.0, 1.0, dur)

var _cam_frame := -1
var _log := OS.get_cmdline_user_args().has("--fluid-log")
var _dam_test := OS.get_cmdline_user_args().has("--fluid-dam")
## Dev aid (critic repro): seal the bottom tunnel, let the storm flood, then break the dam.
func _dam_script() -> void:
	match _frame:
		20:
			tools.tool = "seal"
			tools.apply_tool(BOTTOM_SEAL)
			tools.apply_tool(BOTTOM_SEAL)
			tools.tool = ""
		440:
			if OS.get_cmdline_user_args().has("--dry"):
				weather.stop_storm()
		510:
			tools.tool = "seal"
			tools.apply_tool(BOTTOM_SEAL)   # marks the seal for removal
			tools.apply_tool(BOTTOM_SEAL)   # confirms
			tools.tool = ""
	if _frame >= 500 and _frame <= 700 and _frame % 10 == 0:
		print("dam f%d under %.1f gallery %.1f midtunnel %.1f shaft %.1f" % [_frame, sim.mass_underground(), _region(16, 21, 28, 23), _region(31, 27, 47, 31), _region(29, 15, 30, 38)])

func _region(x0: int, y0: int, x1: int, y1: int) -> float:
	var s := 0.0
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			s += sim.water_at(Vector2i(x, y))
	return s

func _tap_world(c: Vector2i) -> void:
	_tap(get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c))

## Real touch input: press now, release a few frames later.
func _tap(p: Vector2) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	Input.parse_input_event(down)
	for _k in 4:   # counted in physics frames, so the script's timing holds under load
		await get_tree().physics_frame
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = p
	up.pressed = false
	Input.parse_input_event(up)

## Dev aid: `--fluid-cam=x,y,zoom[,frame]` (cell coords) frames a close-up for screenshots.
func _debug_cam() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fluid-cam="):
			var v := a.substr(12).split(",")
			if v.size() > 3 and _frame < int(v[3]):
				_cam_frame = int(v[3])   # 4th value: frame the close-up from this physics frame on
				return
			cam.set_zoom_level(float(v[2]))
			cam.position = Vector2(float(v[0]), float(v[1])) * Tiles.TILE_SIZE
			cam.clamp_to_bounds()

## Dev aid: prints the bottom tunnel's per-column water depth (tenths of a tile) and its tilt.
func _print_probe() -> void:
	var line := ""
	var lo := 99.0
	var hi := -1.0
	for x in range(17, 34):
		var d := 0.0
		for y in range(39, 42):
			d += minf(sim.water_at(Vector2i(x, y)), 1.0)
		line += "%2d " % roundi(d * 10.0)
		if d > 0.05:
			lo = minf(lo, d)
			hi = maxf(hi, d)
	print("f%d tilt %.2f | %s" % [_frame, maxf(hi - lo, 0.0), line])
