extends Node2D
## Fluids demo: a pre-dug tunnel network under a shallow valley. A storm rolls in, runoff
## pours down the entrance shaft and floods the lowest tunnels first. With --autoplay
## the scripted player then seals the entrance and drops a drain into the sump, using
## real touch events on the toolbar and the world, and the water recedes.

@onready var cam: CameraRig = $Camera

var world: WorldData
var sim: FluidSim
var weather: FluidWeather
var tools: FluidTools
var _frame := 0
var _mod: CanvasModulate
var water: FluidWaterView
var _profile := OS.get_cmdline_user_args().has("--fluid-profile")
var _prof := Vector3.ZERO  # sim usec sum, draw usec sum, frames

const ENTRANCE := Vector2i(29, 15)
const SUMP_FLOOR := Vector2i(13, 45)
const GUTTER_A := Vector2i(29, 31)
const GUTTER_B := Vector2i(30, 31)
const CISTERN_FLOOR := Vector2i(44, 33)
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
	_mod = CanvasModulate.new()
	add_child(_mod)
	move_child(cam, -1)

	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -300, world.width * ts, world.height * ts + 300)
	cam.set_zoom_level(1.42)
	cam.position = Vector2(30 * ts, 31 * ts)
	cam.clamp_to_bounds()
	if Game.autoplay:
		weather.start_storm(4.6, 0.8)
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
	_box(wd, 41, 27, 47, 33)       # mid chamber with a dip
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
	if _profile:
		_prof += Vector3(sim.frame_usec, water.draw_usec, 1)
		if _frame % 100 == 0:
			print("fluids profile f%d: sim %.2f ms, water draw %.2f ms, active cells %d" % [_frame, _prof.x / _prof.z / 1000.0, _prof.y / _prof.z / 1000.0, sim._next.size()])
			_prof = Vector3.ZERO
	if not Game.autoplay:
		return
	match _frame:
		120:
			Capture.shot("fluids_pour")
		205:
			Capture.shot("fluids_flooded")
		200:
			_tap(tools.button_center("gutter"))
		215:
			_tap_world(GUTTER_A)
		228:
			_tap_world(GUTTER_B)
		280:
			Capture.shot("fluids_diverted")
		300:
			_tap(tools.button_center("seal"))
		318:
			_tap_world(ENTRANCE)
		340:
			_tap(tools.button_center("drain"))
		358:
			_tap_world(SUMP_FLOOR)
		440:
			Capture.shot("fluids_draining")
		455:
			_tap_world(CISTERN_FLOOR)
		475:
			_tap_world(POCKET_FLOOR)
		600:
			Capture.shot("fluids_fixed")

func _tap_world(c: Vector2i) -> void:
	_tap(get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c))

## Real touch input: press now, release a few frames later.
func _tap(p: Vector2) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	Input.parse_input_event(down)
	await get_tree().create_timer(0.08).timeout
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = p
	up.pressed = false
	Input.parse_input_event(up)
