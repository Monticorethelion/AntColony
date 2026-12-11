extends Node2D
## Ants look-and-feel showcase: a pre-dug nest with ~120 ants of every caste commuting between
## chambers and the surface, carrying food and spoil, laying pheromone trails.
## By hand: drag to pan, pinch / wheel to zoom, tap open ground to drop a food crumb pile.
## --autoplay: scripted camera tour + a real tap that drops food, plus an anatomy close-up shot.

@onready var cam: CameraRig = $Camera
@onready var colony: AntColony = $Colony
@onready var backdrop: AntsTerrainBackdrop = $Backdrop
@onready var hint: Label = $UI/Hint

const OVERVIEW_POS := Vector2(336, 400)
const OVERVIEW_ZOOM := 1.5

var _frame := 0
var _press_pos := Vector2.ZERO
var _press_t := 0
var _follow: ColonyAnt = null
var _cam_tween: Tween
var _star: ColonyAnt        ## a forager the autoplay tour follows for the anatomy close-up

func _ready() -> void:
	seed(4242)
	var wd := WorldGen.generate()
	var areas := _carve(wd)
	Game.setup_world(wd)
	_allow_corner_wrapping()
	Game.nest_cell = Vector2i(30, 13)
	backdrop.setup(wd)
	# colony must find the world when it enters; it is already in the tree, so set up trails now
	colony.pheromones.setup(Vector2(wd.width, wd.height) * Tiles.TILE_SIZE)
	_populate(areas)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -400, wd.width * ts, wd.height * ts + 400)
	cam.set_zoom_level(OVERVIEW_ZOOM)
	cam.position = OVERVIEW_POS
	cam.clamp_to_bounds()
	for arg in OS.get_cmdline_user_args():   # dev aid: --cam=x,y,zoom to inspect a spot
		if arg.begins_with("--cam="):
			var v := arg.substr(6).split(",")
			cam.position = Vector2(float(v[0]), float(v[1]))
			cam.zoom = Vector2.ONE * float(v[2])

## Core ColonyNav forbids diagonal steps past a solid corner, and the cell over a tunnel lip has no
## 4-neighbour to cling to, so ants could never wrap around an outside corner (e.g. from a chamber
## floor down into a shaft). Demo-local workaround (reported to the lead): allow corner diagonals.
func _allow_corner_wrapping() -> void:
	var nav := Game.nav
	nav.astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	nav.astar.update()
	for y in Game.world.height:
		for x in Game.world.width:
			nav._refresh(Vector2i(x, y))

## Dig the showcase nest; returns named cell groups.
func _carve(wd: WorldData) -> Dictionary:
	var k := AntsNestCarver.new(wd)
	var a := {}
	var shaft := k.tunnel([Vector2(30.5, 13), Vector2(31, 19), Vector2(29.5, 26), Vector2(30.5, 34), Vector2(31.5, 41), Vector2(31.5, 49)], 1.05)
	var entrance_b := k.tunnel([Vector2(14.5, 11), Vector2(15.5, 16), Vector2(17, 21), Vector2(17.5, 24)], 0.95)
	var to_store := k.tunnel([Vector2(29.5, 22.5), Vector2(26, 24.5)], 1.0)
	a.food_store = k.chamber(Vector2(21, 24), 5.5, 2.7)
	var gallery := k.tunnel([Vector2(30.5, 28), Vector2(35, 30), Vector2(38, 32.5)], 1.0)
	a.queen = k.chamber(Vector2(42, 33), 5.5, 2.7)
	var to_brood := k.tunnel([Vector2(29.5, 34), Vector2(25.5, 36.5), Vector2(23.5, 38.5)], 1.0)
	a.brood = k.chamber(Vector2(19, 39), 5.5, 2.7)
	a.deep = k.chamber(Vector2(31, 51), 6.5, 2.6)
	var dig := k.tunnel([Vector2(36, 52), Vector2(41, 56), Vector2(44, 60)], 0.95)
	var loop := k.tunnel([Vector2(14.5, 40), Vector2(12.5, 46), Vector2(17, 51), Vector2(25, 51)], 0.9)
	k.smooth(shaft)
	a.dig = dig.slice(maxi(dig.size() - 14, 0))
	a.tunnels = shaft + entrance_b + to_store + gallery + to_brood + dig + loop
	var crater := []
	for y in range(12, 15):
		for x in range(27, 34):
			crater.append(Vector2i(x, y))
	a.entrance = crater + entrance_b.slice(0, 8)
	var surf := []
	for x in range(6, 50):
		surf.append(Vector2i(x, wd.surface_y - 1))
	a.surface = surf
	a.chamber = a.food_store + a.queen + a.brood + a.deep
	return a

func _populate(a: Dictionary) -> void:
	for s in ["food_store", "queen", "brood", "dig", "entrance", "surface", "chamber", "tunnels"]:
		colony.add_site(s, a[s])
	colony.midden_cell = Vector2i(38, Game.world.surface_y - 1)
	colony.ambient_digging = true
	var props := colony.props
	props.add_food_source(Vector2i(46, 11), "sugar", 260)
	props.add_food_source(Vector2i(8, 11), "seed", 200)
	props.add_food_source(Vector2i(22, 11), "leaf", 90)
	for c in colony.floor_sites["food_store"]:
		var n := randi() % 6
		for i in n:
			props.add_store(c, ["sugar", "seed", "leaf", "sugar"][randi() % 4])
	for i in 6:
		props.add_spoil(colony.midden_cell)
	var ts := float(Tiles.TILE_SIZE)
	for c in colony.floor_sites["brood"]:
		for j in 2:
			var p := Vector2((c.x + 0.25 + 0.5 * j) * ts, (c.y + 1) * ts - 2.2)
			props.add_brood(p, randi() % 3)
		if randf() < 0.5:
			props.add_brood(Vector2((c.x + 0.5) * ts, (c.y + 1) * ts - 5.5), randi() % 3)
	# the queen holds court; everybody else starts mid-errand somewhere in the nest
	if Game.autoplay:
		_star = colony.spawn("worker", Vector2i(46, 11), "forager")
		_star.job = "showcase"    # parked (grooming) until the tour sends it home with its load
		_star.carrying = "sugar"
	var q := colony.spawn("queen", colony.pick("queen", true))
	q.dwell = 2.0
	var mix := {"worker": 48, "carrier": 18, "nurse": 16, "digger": 12, "soldier": 8, "diver": 6, "scout": 4}
	var starts := ["tunnels", "tunnels", "chamber", "surface", "food_store", "entrance"]
	for caste in mix:
		for i in mix[caste]:
			var site: String = starts[randi() % starts.size()]
			if caste == "nurse":
				site = "brood" if randf() < 0.7 else "queen"
			elif caste == "digger":
				site = "dig" if randf() < 0.5 else "tunnels"
			var ant := colony.spawn(caste, colony.pick(site))
			if ant.role == "forager" and randf() < 0.4:
				ant.carrying = ["sugar", "seed", "leaf"][randi() % 3]
			ant.dwell = randf_range(0.0, 1.2)

# ---------------------------------------------------------------- input: tap to drop food
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			_press_pos = e.position
			_press_t = Time.get_ticks_msec()
		elif e.position.distance_to(_press_pos) < 24.0 and Time.get_ticks_msec() - _press_t < 450:
			_drop_food(get_canvas_transform().affine_inverse() * e.position)

func _drop_food(world_pos: Vector2) -> void:
	var c := WorldData.pos_to_cell(world_pos)
	# find the nearest standing spot on a floor near the tap
	for r in 3:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := c + Vector2i(dx, dy)
				if Game.nav.is_walkable(t) and Game.world.is_solid(t + Vector2i(0, 1)):
					colony.props.add_food_source(t, ["sugar", "seed", "leaf"][randi() % 3], 30)
					_ring(WorldData.cell_to_pos(t) + Vector2(0, 4))
					hint.text = "Food dropped! Foragers will find it."
					return

## Expanding ring where food landed, so the tap reads clearly.
func _ring(p: Vector2) -> void:
	var r := Line2D.new()
	var pts := PackedVector2Array()
	for i in 33:
		pts.append(Vector2.from_angle(TAU * i / 32.0) * 6.0)
	r.points = pts
	r.width = 1.5
	r.default_color = Color(1.0, 0.9, 0.5, 0.9)
	r.position = p
	add_child(r)
	var tw := create_tween().set_parallel()
	tw.tween_property(r, "scale", Vector2.ONE * 3.0, 0.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(r, "modulate:a", 0.0, 0.6)
	tw.chain().tween_callback(r.queue_free)

# ---------------------------------------------------------------- autoplay tour
func _physics_process(_d: float) -> void:
	_frame += 1
	if _follow != null:
		cam.position = cam.position.lerp(_follow.position + Vector2(-14, -4), 0.2)
	if not Game.autoplay:
		return
	match _frame:
		130:
			_move_cam(Vector2(300, 285), 2.4, 1.3)
		200:
			_tap_world(Vector2(26.5 * 12, 11.6 * 12))   # drop a food pile next to the entrance
		290:
			_star.go_to(Vector2i(56, 11), Game.nav)   # off the busy path: a clean profile
			_follow = _star
			_zoom_cam(8.0, 1.2)
		440:
			Capture.shot("anatomy_closeup")
		470:
			_star.job = "idle"   # back to ambient life: it carries the sugar down to the store
			_follow = null
			_move_cam(OVERVIEW_POS, OVERVIEW_ZOOM, 1.4)

func _zoom_cam(z: float, dur: float) -> void:
	if _cam_tween:
		_cam_tween.kill()
	_cam_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_property(cam, "zoom", Vector2(z, z), dur)

func _move_cam(pos: Vector2, z: float, dur: float) -> void:
	if _cam_tween:
		_cam_tween.kill()
	_cam_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_property(cam, "position", pos, dur)
	_cam_tween.tween_property(cam, "zoom", Vector2(z, z), dur)

## Real input events, exactly what a finger would send.
func _tap_world(world_pos: Vector2) -> void:
	var sp := get_canvas_transform() * world_pos
	for pressed in [true, false]:
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.position = sp
		ev.pressed = pressed
		Input.parse_input_event(ev)
