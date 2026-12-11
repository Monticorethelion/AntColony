extends Node2D
## Ants look-and-feel showcase: a pre-dug nest with ~75 side-view ants of every caste commuting between
## chambers and the surface, carrying food and spoil, laying pheromone trails.
## Terrain is drawn by the dig piece's TerrainView, dig juice by its DigFx (used read-only).
## By hand: drag to pan, pinch / wheel to zoom, tap a tunnel to drop food, tap dirt to have
## diggers dig it out.
## --autoplay: scripted camera tour with real taps (food drop, dig request) and a close-up that
## follows one forager down into the nest.

@onready var cam: CameraRig = $Camera
@onready var colony: AntColony = $Colony
@onready var hint: Label = $UI/Hint
@onready var toast: Label = $UI/Toast

const OVERVIEW_POS := Vector2(360, 336)
const QUEEN_C := Vector2(39.5, 34.0)       ## royal chamber centre (cells)
const OVERVIEW_ZOOM := 2.0

var terrain: TerrainView
var fx: DigFx
var _toast_tw: Tween

var _frame := 0
var _press_pos := Vector2.ZERO
var _press_t := 0
var _follow: ColonyAnt = null
var _cam_tween: Tween
var _star: ColonyAnt        ## a forager the autoplay tour follows for the anatomy close-up
var _shot_done := false

func _ready() -> void:
	seed(4242)
	var wd := WorldGen.generate()
	var areas := _carve(wd)
	Game.setup_world(wd)
	AntSurface.bias_nav(Game.nav, wd)
	Game.nest_cell = Vector2i(30, 13)
	terrain = TerrainView.new()
	terrain.name = "Terrain"
	add_child(terrain)
	move_child(terrain, 0)
	terrain.setup(wd)
	# this showcase is about the ants: knock the earth back a little (darker, less orange) so the
	# dark, rim-lit ants and their glowing trails read clearly against it at overview zoom
	var chunks := terrain.get_node_or_null("Chunks") as CanvasItem
	if chunks != null:
		chunks.modulate = Color(0.78, 0.72, 0.7)
	fx = DigFx.new()
	fx.name = "DigFx"
	add_child(fx)
	fx.setup(wd)
	fx.shake_scale = 0.35
	Game.dig_tier = 0
	# colony must find the world when it enters; it is already in the tree, so set up trails now
	colony.pheromones.setup(Vector2(wd.width, wd.height) * Tiles.TILE_SIZE)
	_populate(areas)
	var ts := Tiles.TILE_SIZE
	# frame the nest, not the whole 220-row world: a pinch-out stops with the colony filling the screen
	cam.bounds = Rect2(4 * ts, -260, (wd.width - 8) * ts, 66 * ts + 260)
	cam.set_zoom_level(OVERVIEW_ZOOM)
	cam.position = OVERVIEW_POS
	cam.clamp_to_bounds()
	for arg in OS.get_cmdline_user_args():   # dev aid: --cam=x,y,zoom to inspect a spot
		if arg.begins_with("--cam="):
			var v := arg.substr(6).split(",")
			cam.position = Vector2(float(v[0]), float(v[1]))
			cam.zoom = Vector2.ONE * float(v[2])

## Dig the showcase nest; returns named cell groups.
func _carve(wd: WorldData) -> Dictionary:
	var k := AntsNestCarver.new(wd)
	var a := {}
	# this showcase is about the ants: no ore deposits (and their twinkling glints) in the nest view
	for y in range(wd.surface_y, 70):
		for x in wd.width:
			var t := wd.tiles[wd.idx(Vector2i(x, y))]
			if t == Tiles.ORE_SUGAR or t == Tiles.ORE_IRON or t == Tiles.ORE_AMBER:
				wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.SOIL
	# no wide open crater under the entrance (ants had nothing to walk on in its middle and two-way
	# traffic knotted on its walls): refill the starter pit, the shaft then opens straight to the sky
	for y in range(wd.surface_y, wd.surface_y + 3):
		for x in range(26, 35):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.SOIL
	var shaft := k.tunnel([Vector2(30.5, 13), Vector2(31, 19), Vector2(29.5, 26), Vector2(30.5, 34), Vector2(31.5, 41), Vector2(31.5, 49)], 1.3)
	var entrance_b := k.tunnel([Vector2(16.5, 11), Vector2(17.5, 16), Vector2(18.5, 21), Vector2(19, 24)], 1.1)
	var to_store := k.tunnel([Vector2(29.5, 22.5), Vector2(26, 24.5)], 1.0)
	a.food_store = k.chamber(Vector2(21, 24), 5.5, 2.7)
	var gallery := k.tunnel([Vector2(30.5, 28), Vector2(33.5, 30.5), Vector2(35.5, 33.0)], 1.0)
	a.queen = k.chamber(QUEEN_C, 5.6, 2.9)
	var to_brood := k.tunnel([Vector2(29.5, 34), Vector2(26.5, 36.5), Vector2(25.0, 38.5)], 1.0)
	a.brood = k.chamber(Vector2(21, 39), 5.5, 2.7)
	a.deep = k.chamber(Vector2(31, 51), 6.5, 2.6)
	var dig := k.tunnel([Vector2(36, 52), Vector2(41, 56), Vector2(44, 60)], 0.95)
	var loop := k.tunnel([Vector2(16.5, 40), Vector2(15.5, 46), Vector2(19, 51), Vector2(25, 51)], 0.9)
	k.smooth(shaft)
	a.dig = dig.slice(maxi(dig.size() - 14, 0))
	a.tunnels = shaft + entrance_b + to_store + gallery + to_brood + dig + loop
	# guards post up on the surface beside the crater rim and in the side entrance, never in the
	# crater itself (that is the colony's main thoroughfare)
	var rim := []
	for x in [23, 24, 25, 36, 37, 38]:
		rim.append(Vector2i(x, wd.surface_y - 1))
	a.entrance = rim + entrance_b.slice(0, 8)
	var surf := []
	for x in range(6, 50):
		surf.append(Vector2i(x, wd.surface_y - 1))
	a.surface = surf
	a.chamber = a.food_store + a.queen + a.brood + a.deep
	# the court: royal-chamber cells around (not on) the queen's own spot, where attendants gather
	var court := []
	for c: Vector2i in a.queen:
		if absf(c.x + 0.5 - QUEEN_C.x) > 2.6:
			court.append(c)
	a.court = court
	return a

func _populate(a: Dictionary) -> void:
	for s in ["food_store", "queen", "court", "brood", "dig", "entrance", "surface", "chamber", "tunnels"]:
		colony.add_site(s, a[s])
	colony.midden_cell = Vector2i(38, Game.world.surface_y - 1)
	colony.ambient_digging = true
	var props := colony.props
	# the colony has been foraging for a while: its main food highways are already scented
	var store_c: Vector2i = colony.floor_sites["food_store"][colony.floor_sites["food_store"].size() / 2]
	colony.lay_route(Vector2i(42, 11), store_c, true, 2.6)
	colony.lay_route(Vector2i(10, 11), store_c, true, 2.0)
	colony.lay_route(Vector2i(21, 11), store_c, true, 1.2)
	props.add_food_source(Vector2i(42, 11), "sugar", 260)
	props.add_food_source(Vector2i(10, 11), "seed", 200)
	props.add_food_source(Vector2i(21, 11), "leaf", 90)
	for c in colony.floor_sites["food_store"]:
		var n := randi() % 6
		for i in n:
			props.add_store(c, ["sugar", "seed", "leaf", "sugar"][randi() % 4])
	for i in 6:
		props.add_spoil(colony.midden_cell)
	var ts := float(Tiles.TILE_SIZE)
	# the brood is ONE tidy pile in the middle of the nursery floor, and an obstacle: nurses tend it
	# from its ends or from behind it, nobody is ever drawn on top of it
	var pile: Array[Vector2i] = []
	for c in colony.floor_sites["brood"]:
		if absi(c.x - 21) <= 3:
			pile.append(c)
	for c in pile:
		for j in 2:
			var p := Vector2((c.x + 0.25 + 0.5 * j) * ts, (c.y + 1) * ts - 2.2)
			props.add_brood(p, randi() % 3)
		if absi(c.x - 21) <= 1:
			props.add_brood(Vector2((c.x + 0.5) * ts, (c.y + 1) * ts - 5.5), randi() % 3)
	if not pile.is_empty():
		var fy := (pile[0].y + 1) * ts
		props.reserved.append(Rect2(Vector2(18 * ts - 2.0, fy - 16.0), Vector2(7 * ts + 4.0, 16.0)))
	# the queen holds court; everybody else starts mid-errand somewhere in the nest
	if Game.autoplay:
		_star = colony.spawn("worker", Vector2i(46, 11), "forager")
		_star.job = "showcase"    # parked (grooming) until the tour sends it home with its load
		_star.carrying = "sugar"
	var q := colony.spawn("queen", Vector2i(int(QUEEN_C.x), int(QUEEN_C.y + 2.9 * 0.55)))
	q.body_rot = PI   # faces the gallery the nurses come in by
	q.dwell = 0.5
	props.queen_pos = q.line_pos
	for i in 5:
		props.lay_egg(q.line_pos + Vector2((10.4 * q.size + 1.0), ColonyAnt.FOOT_DEPTH * q.size - 2.0), q.line_pos)
	colony.setup_court(q)
	# the court is already in session: nurses stand around her (face, gaster tip, far flank)
	for i in 4:
		var n := colony.spawn("nurse", q.cell)
		if colony.take_court_spot(n) < 0:
			break
		var sp: Dictionary = colony.court_spots[n.court_spot]
		n.place(WorldData.pos_to_cell(sp.pos))
		n.errand = "attend"
		n.dwell = 0.0
		n.set_meta("first_shift", true)
	# fewer, well-spaced ants beat a heap: ~70 ants, most of them busy inside the nest
	var mix := {"worker": 26, "carrier": 10, "nurse": 13, "digger": 8, "soldier": 5, "diver": 3, "scout": 3}
	var starts := ["tunnels", "tunnels", "chamber", "surface", "food_store", "entrance"]
	for caste in mix:
		for i in mix[caste]:
			var site: String = starts[randi() % starts.size()]
			if caste == "nurse":
				site = "brood" if randf() < 0.55 else "court"
			elif caste == "digger":
				site = "dig" if randf() < 0.5 else "tunnels"
			var ant := colony.spawn(caste, colony.pick(site))
			if ant.role == "forager" and randf() < 0.4:
				ant.carrying = ["sugar", "seed", "leaf"][randi() % 3]
			ant.dwell = randf_range(0.0, 1.2)

# ---------------------------------------------------------------- input: tap food / tap dirt
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			_press_pos = e.position
			_press_t = Time.get_ticks_msec()
		elif e.position.distance_to(_press_pos) < 24.0 and Time.get_ticks_msec() - _press_t < 450:
			_tap(get_canvas_transform().affine_inverse() * e.position)

func _tap(world_pos: Vector2) -> void:
	var c := WorldData.pos_to_cell(world_pos)
	var w := Game.world
	if w.is_solid(c) and c.y >= w.surface_y:
		_tap_dirt(c, world_pos)
	else:
		_drop_food(world_pos)

## Tapped earth: diggable -> nearby diggers come and dig it out; too hard -> clink + padlock.
func _tap_dirt(c: Vector2i, world_pos: Vector2) -> void:
	var w := Game.world
	if not w.can_dig(c, Game.dig_tier):
		DigFx.reject(c)
		_show_toast("Too hard for these jaws")
		return
	var sent := colony.request_dig(c, 3)
	if sent == 0:
		# no tunnel touches it, so no ant can reach it: answer the finger, leave the dirt untouched
		_ring(world_pos, Color(0.95, 0.45, 0.35, 0.9))
		_show_toast("No tunnel there - tap dirt beside a tunnel")
		return
	w.set_flag(c, WorldData.FLAG_DESIGNATED, true)
	_ring(WorldData.cell_to_pos(c), Color(1.0, 0.75, 0.4, 0.95))
	_show_toast("%d diggers on it!" % sent)

func _drop_food(world_pos: Vector2) -> void:
	var c := WorldData.pos_to_cell(world_pos)
	# tapped the open sky: the food falls onto the ground right below the finger
	if c.y < Game.world.surface_y:
		for y in range(maxi(c.y, 0), Game.world.surface_y + 2):
			var t := Vector2i(c.x, y)
			if Game.nav.is_walkable(t) and Game.world.is_solid(t + Vector2i(0, 1)):
				c = t
				break
	# find the nearest standing spot on a floor near the tap
	for r in 4:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := c + Vector2i(dx, dy)
				if Game.nav.is_walkable(t) and Game.world.is_solid(t + Vector2i(0, 1)):
					colony.props.add_food_source(t, ["sugar", "seed", "leaf"][randi() % 3], 70)
					_ring(WorldData.cell_to_pos(t) + Vector2(0, 4), Color(1.0, 0.9, 0.5, 0.9))
					var n := colony.recruit_food(t, 12)
					_show_toast("Food! %d foragers rushing in" % n if n > 0 else "Food! Foragers will find it")
					return
	_ring(world_pos, Color(1, 1, 1, 0.5))

func _show_toast(text: String) -> void:
	# one message at a time: the first toast retires the hint pill (they never stack)
	if hint.modulate.a > 0.0:
		create_tween().tween_property(hint, "modulate:a", 0.0, 0.2)
	toast.text = text
	if _toast_tw:
		_toast_tw.kill()
	toast.modulate.a = 1.0
	_toast_tw = create_tween()
	_toast_tw.tween_interval(1.6)
	_toast_tw.tween_property(toast, "modulate:a", 0.0, 0.6)

## Expanding ring where food landed, so the tap reads clearly.
func _ring(p: Vector2, col: Color) -> void:
	var r := Line2D.new()
	var pts := PackedVector2Array()
	for i in 33:
		pts.append(Vector2.from_angle(TAU * i / 32.0) * 6.0)
	r.points = pts
	r.width = 1.5
	r.default_color = col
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
		# frame the follow shot with the ant in the upper third: a strip of sky, the rest the nest
		# below it (shaft, side tunnel, the colony at work) instead of half a screen of empty sky
		cam.position = cam.position.lerp(_follow.position + Vector2(-30.0, 30.0), 0.12)
	if _frame == (110 if Game.autoplay else 300):
		var tw := create_tween()
		tw.tween_property(hint, "modulate:a", 0.0, 0.8)
	if not Game.autoplay:
		return
	_closeup_check()
	match _frame:
		90:
			_tap_world(Vector2(26.5 * 12, 11.5 * 12))   # drop a food pile on the surface by the entrance
		150:
			_tap_world(Vector2(27.5 * 12, 25.5 * 12))   # dig out the dirt beside the food store
		200:
			# follow one laden forager from the surface down the shaft, close up
			_star.job = "idle"
			_star.errand = "store"
			_star.go_to(colony.pick("food_store", true), Game.nav)
			_follow = _star
			_zoom_cam(6.0, 1.0)
		470:
			# the colony's heart: queen laying, nurses ferrying eggs to the brood pile
			_follow = null
			_move_cam(Vector2((QUEEN_C.x - 0.5) * 12.0, (QUEEN_C.y + 0.5) * 12.0), 5.0, 1.3)
		570:
			Capture.shot("queen_court")
		650:
			_move_cam(OVERVIEW_POS, OVERVIEW_ZOOM, 1.4)
		780:
			Capture.shot("colony_overview")

## The anatomy close-up: the camera rides with ONE laden forager the whole way (never hops to
## another ant) as it carries its sugar crystal along the surface past the sugar heap toward the nest
## mouth. The shot is taken the first moment (frames 290-420) it strides along the open ground with
## no other ant near, else at frame 420 wherever it is.
func _closeup_check() -> void:
	if _shot_done or _frame < 290 or _follow == null:
		return
	# near the nest mouth, so the shaft and its traffic open up below the ant in the frame
	var on_ground := _follow.up.y < -0.9 and _follow.cell.y < Game.world.surface_y and _follow.cell.x <= 39
	var clear := _neighbours(_follow) == 0 and _follow.far <= 0.0 and _follow.moving and _follow.turn_t <= 0.0 \
			and _follow.greet_t <= 0.0 and on_ground
	if (clear and cam.position.distance_to(_follow.position + Vector2(-30.0, 30.0)) < 6.0) or _frame >= 440:
		_shot_done = true
		Capture.shot("anatomy_closeup")

func _neighbours(a: ColonyAnt) -> int:
	var near := 0
	for b in colony.ants:
		if b != a and b.position.distance_to(a.position) < 30.0:
			near += 1
	return near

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
