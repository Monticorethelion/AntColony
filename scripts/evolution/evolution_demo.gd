extends Node2D
## Evolution + biome demo. Builds the full three-biome world (Rootweave Loam, Rustvein Caverns,
## Amberdeep Hollows), a fungus garden, a brood chamber with the queen, and the evolution UI. With
## --autoplay a scripted finger dives through all three biomes, evolves the Soldier caste and its first
## trait, then raises a soldier in the brood chamber: close-up of the cocoon cracking and the pale adult
## pushing out and colouring in, then the camera follows it up the shaft to its post at the nest mouth,
## where it throws back a raider while workers file past.

var world: WorldData
var view: BiomeView
var garden: FungusGarden
var brood: BroodChamber
var ants: Node2D
var brain: EvoDemoBrain
var cam: CameraRig
var hud: EvoHud
var banner: BiomeBanner
var tree: EvolutionTree
var sheet: BroodSheet
var taps: TapFx

var _frame := 0
var _biome: Biome
var _seen := {}
var _cam_tw: Tween
var _script: Array = []
var _pool_stop := Vector2i(30, 40)
var _geode_stop := Vector2i(30, 180)
var _closeup := false
var _follow: Node2D
var _soldier: Ant
var _raider: EvoIntruder
var _raids := 0
var _huddle: Array[Ant] = []    ## workers sheltering behind the posted soldier during a raid

const NEST := Vector2i(30, 14)
const CHAMBER := Rect2i(33, 17, 16, 5)
const DOOR_ROWS := [20, 21]
const POST := Vector2i(33, 13)          ## soldier's guard post at the nest mouth
const GARDEN_SITE := Vector2i(21, 26)
const CAVERN := Vector2i(27, 84)

func _ready() -> void:
	Game.reset()
	var rw: RootweaveBiome = Biomes.all()[0]
	rw.garden_sites = [GARDEN_SITE, Vector2i(47, 41), Vector2i(9, 47)]
	var rv: RustveinBiome = Biomes.all()[1]
	rv.showcase = [CAVERN]
	world = Biomes.generate(1337)
	_pool_stop = _nearest_pool(rw, Vector2i(30, 40))
	var ad: AmberdeepBiome = Biomes.all()[2]
	_geode_stop = ad.geodes[0] if not ad.geodes.is_empty() else Vector2i(30, 180)
	_carve_colony(world)
	Game.setup_world(world)
	Game.nest_cell = NEST
	var seed_res := {"amber": 9, "sugar": 48, "fungus": 12, "iron": 8, "fiber": 4, "clay": 6}
	for k in seed_res:
		Game.add_res(k, seed_res[k])

	view = BiomeView.new()
	add_child(view)
	view.setup(world)
	garden = FungusGarden.new()
	add_child(garden)
	garden.setup(world)
	ants = Node2D.new()
	ants.z_index = 2
	add_child(ants)
	brood = BroodChamber.new()
	brood.z_index = 1   # behind the ants: brood lies sunk in floor niches and adults walk over it
	add_child(brood)
	brood.setup(world, CHAMBER, Vector2i(31, 21), ants)
	brood.add_existing("worker", 0.86, 0)
	brood.add_existing("worker", 0.66, 1)
	brood.add_existing("worker", 0.3, 2)
	brood.emerged.connect(_on_emerged)
	brood.hatching.connect(_on_hatching)
	brood.callow.connect(_on_callow)
	brain = EvoDemoBrain.new()
	brain.garden = garden
	brain.brood = brood
	brain.wander_points = [NEST, Vector2i(30, 34), Vector2i(24, 28), Vector2i(31, 21), Vector2i(25, 34), Vector2i(34, 34)]
	brain.guard_points = [Vector2i(28, 14), Vector2i(32, 14)]
	brain.post_cell = POST
	brain.post_facing = Vector2(1, -0.3).normalized()
	add_child(brain)
	_spawn("garden", Vector2i(25, 28))
	_spawn("garden", Vector2i(18, 28))
	_spawn("nurse", Vector2i(37, 21))
	for c in [Vector2i(31, 21), Vector2i(29, 30), Vector2i(26, 34), Vector2i(31, 14), Vector2i(30, 25)]:
		_spawn("wander", c)

	cam = CameraRig.new()
	add_child(cam)
	cam.bounds = Rect2(0, -300, world.width * Tiles.TILE_SIZE, world.height * Tiles.TILE_SIZE + 300)
	cam.set_zoom_level(2.8)
	cam.position = brood.dome_c + Vector2(-40, -30)   # open on the nest: shaft, brood chamber, queen
	cam.clamp_to_bounds()

	var ui := CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	banner = BiomeBanner.new()
	ui.add_child(banner)
	hud = EvoHud.new()
	hud.brood = brood
	ui.add_child(hud)
	tree = EvolutionTree.new()
	ui.add_child(tree)
	sheet = BroodSheet.new()
	ui.add_child(sheet)
	taps = TapFx.new()
	ui.add_child(taps)
	hud.evolve_button.pressed.connect(func(): tree.open("soldier" if Castes.is_available("soldier") else ""))
	hud.brood_button.pressed.connect(sheet.open)
	sheet.caste_chosen.connect(_on_caste_chosen)
	sheet.denied.connect(func(msg: String, col: Color): hud.toast(msg, col))
	# the tree celebrates unlocks itself; once it closes, the HUD reminds you what you gained
	tree.closed.connect(func():
		if tree.last_unlocked != "":
			var id := tree.last_unlocked
			hud.toast(("%s is active" if Castes.is_trait(id) else "%s can now be raised (Brood)") % Castes.display_name(id), Castes.info(Castes.caste_of(id))["accent"]))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cam="):   # debug: --cam=x,y,zoom (cells) parks the camera for screenshots
			var v := a.substr(6).split(",")
			cam.set_zoom_level(float(v[2]))
			cam.position = WorldData.cell_to_pos(Vector2i(int(v[0]), int(v[1])))
			cam.clamp_to_bounds()
	if Game.autoplay:
		cam.drag_enabled = false
		garden.speed = 2.5
		brood.speed = 0.3   # keep the seeded brood as cocoons for the close-up; the player's egg is boosted
		_build_script()

func _carve_colony(wd: WorldData) -> void:
	var set_air := func(c: Vector2i):
		if c.x > 0 and c.x < wd.width - 1:
			wd.tiles[wd.idx(c)] = Tiles.AIR
	var blob := func(cx: float, cy: float, rx: float, ry: float):
		for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
			for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
				if pow((x - cx) / rx, 2) + pow((y - cy) / ry, 2) <= 1.0:
					set_air.call(Vector2i(x, y))
	blob.call(30.0, 13.0, 4.2, 1.8)            # nest mouth
	# main shaft, 2 wide, wandering a little
	for y in range(13, 35):
		var x := 29 + int(round(sin(y * 0.35) * 0.8))
		set_air.call(Vector2i(x, y))
		set_air.call(Vector2i(x + 1, y))
	# brood chamber: a dome on a packed-clay floor, door on its lower left into the shaft
	BroodChamber.carve(wd, CHAMBER, Tiles.CLAY)
	for x in range(29, CHAMBER.position.x + 1):
		for y in DOOR_ROWS:
			set_air.call(Vector2i(x, y))
	# tunnel into the fungus garden, and a rounded store room at the shaft foot
	for x in range(22, 30):
		set_air.call(Vector2i(x, GARDEN_SITE.y + 2))
		set_air.call(Vector2i(x, GARDEN_SITE.y + 1))
	blob.call(29.5, 33.0, 6.5, 2.2)

func _spawn(role: String, c: Vector2i, caste := "worker") -> Ant:
	var a := Ant.new()
	Castes.apply(a, caste)
	a.add_child(CasteMarker.new())
	ants.add_child(a)
	a.place(c)
	brain.add(a, role)
	return a

func _on_caste_chosen(id: String) -> void:
	if brood.queue(id):
		sheet.close()
		var it := brood.tracked()
		if Game.autoplay and not it.is_empty():
			# demo: compress growth so egg -> larva -> cocoon reads in ~2.4 s (the hatch plays at full length)
			it["boost"] = float(Castes.info(id)["brood_time"]) / 1.9 / brood.speed
		hud.toast("Queen lays a %s egg" % Castes.display_name(id).to_lower(), Castes.info(id)["accent"])
		if not it.is_empty():
			# frame the whole chamber: queen, niches and the new egg's flight
			_closeup = true
			_follow = null
			_focus(brood.slots[it["slot"]] + Vector2(22, -22), 4.8, 0.7)

func _on_hatching(p: Vector2) -> void:
	_log("hatching")
	if _closeup:
		# push in on the cocoon (the queen stays in frame on the right)
		_focus(p + Vector2(14, -5), 8.0, 0.6)
		if Game.autoplay:
			get_tree().create_timer(1.02).timeout.connect(func(): Capture.shot("brood_crack"))
			get_tree().create_timer(1.35).timeout.connect(func(): Capture.shot("brood_peel"))
			get_tree().create_timer(1.95).timeout.connect(func(): Capture.shot("brood_push"))

func _on_callow(ant: Ant) -> void:
	_log("callow " + ant.caste)
	if ant.caste == "worker":
		return
	if ant.caste == "soldier" and _raids == 0:
		_spawn_raider()   # a raider is already heading for the nest as the first soldier hatches
		_gather_huddle()
	if _closeup and Game.autoplay:
		get_tree().create_timer(0.3).timeout.connect(func(): Capture.shot("brood_callow"))
		get_tree().create_timer(1.3).timeout.connect(func(): Capture.shot("brood_colour"))

func _on_emerged(ant: Ant) -> void:
	_log("emerged " + ant.caste)
	if ant.caste == "soldier" and (_soldier == null or not is_instance_valid(_soldier)):
		# the first soldier takes up a post at the nest mouth and holds it
		_soldier = ant
		brain.add(ant, "post")
		if Game.autoplay:
			ant.speed = 160.0   # demo: hurry to the post so the payoff fits the scripted run
		ant.go_to(POST, Game.nav)
		ant.arrived.connect(_on_soldier_posted, CONNECT_ONE_SHOT)
	else:
		brain.add(ant, "guard" if ant.caste == "soldier" else "wander")
	if ant.caste != "worker":
		hud.toast("%s on its way to guard the entrance" % Castes.display_name(ant.caste) if ant == _soldier else "A %s joins the colony!" % Castes.display_name(ant.caste), Castes.info(ant.caste)["accent"])
		if _closeup:
			_closeup = false
			# hand the camera to the new adult and ride along up the shaft
			_follow = ant
			_zoom_to(4.2, 0.9)

func _on_soldier_posted() -> void:
	_log("posted")
	if _soldier and is_instance_valid(_soldier):
		_soldier.speed = 40.0
		if Game.autoplay:
			Capture.shot("soldier_post")
		# if the raider is already waiting at the lip, strike as soon as the guard has its footing
		get_tree().create_timer(0.25).timeout.connect(_try_strike)

## A rival raider walks in along the surface toward the nest mouth. It halts at the lip; once a soldier
## holds the post, the soldier lunges and throws it back.
func _spawn_raider() -> void:
	if _raider and is_instance_valid(_raider):
		return
	_raids += 1
	_raider = EvoIntruder.new()
	var ts := float(Tiles.TILE_SIZE)
	var surf := world.surface_y * ts
	_raider.path = [Vector2(49 * ts, surf), Vector2((POST.x + 2.6) * ts, surf)]
	_raider.speed = 95.0 if Game.autoplay else 30.0
	add_child(_raider)
	_raider.arrived.connect(_try_strike)
	_raider.gone.connect(func():
		if not Game.autoplay:
			get_tree().create_timer(25.0).timeout.connect(_spawn_raider))

func _try_strike() -> void:
	if _raider == null or not is_instance_valid(_raider) or _raider.state != "wait":
		return
	if _soldier == null or not is_instance_valid(_soldier) or _soldier.cell != POST or _soldier.moving:
		return   # the soldier's arrival triggers the strike
	# lunge: the soldier snaps forward a few px and back, the raider is flung out of the mouth
	var home := _soldier.position
	var dir := (_raider.position - home).normalized()
	var tw := create_tween()
	tw.tween_property(_soldier, "position", home + dir * 9.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		_log("strike")
		_raider.knock(Vector2(1, -0.2).normalized())
		_shake(3.0)
		hud.toast("Soldier throws back a raider!", Castes.info("soldier")["accent"])
		if Game.autoplay:
			get_tree().create_timer(0.12).timeout.connect(func(): Capture.shot("soldier_strike"))
			get_tree().create_timer(1.0).timeout.connect(func(): Capture.shot("colony_after"))
		# the way is clear: a couple of workers file out past their guard to forage
		get_tree().create_timer(0.2).timeout.connect(_send_foragers))
	tw.tween_property(_soldier, "position", home, 0.22).set_trans(Tween.TRANS_SINE)
	_follow = null
	_focus(home + Vector2(16, 4), 5.0, 0.4)

## Two workers stop what they are doing and wait inside the mouth, behind where the guard will stand.
func _gather_huddle() -> void:
	var cands: Array[Ant] = []
	for a in ants.get_children():
		if a is Ant and (a as Ant).caste == "worker" and brain.role_of(a) == "wander":
			cands.append(a)
	cands.sort_custom(func(a, b): return a.cell.distance_squared_to(NEST) < b.cell.distance_squared_to(NEST))
	var spots := [Vector2i(28, 14), Vector2i(30, 14)]
	for i in mini(2, cands.size()):
		var ant := cands[i]
		brain.set_role(ant, "idle")
		ant.speed = 55.0 if Game.autoplay else 40.0
		ant.go_to(spots[i], Game.nav)
		_huddle.append(ant)

func _send_foragers() -> void:
	# the way is clear: the sheltering workers file out past their guard onto the surface
	for i in _huddle.size():
		var ant := _huddle[i]
		if is_instance_valid(ant):
			ant.speed = 80.0 if Game.autoplay else 40.0
			ant.go_to(Vector2i(38 + i * 3, world.surface_y - 1), Game.nav)
	get_tree().create_timer(6.0).timeout.connect(func():
		for ant in _huddle:
			if is_instance_valid(ant):
				brain.set_role(ant, "wander")
		_huddle.clear())

func _log(what: String) -> void:
	if "--evlog" in OS.get_cmdline_user_args():
		print("[evo] f%d %s" % [_frame, what])

func _shake(px: float) -> void:
	var tw := create_tween()
	for k in 6:
		tw.tween_property(cam, "offset", Vector2(randf_range(-px, px), randf_range(-px, px)) * (1.0 - k / 6.0), 0.03)
	tw.tween_property(cam, "offset", Vector2.ZERO, 0.03)

func _zoom_to(z: float, dur: float) -> void:
	if _cam_tw:
		_cam_tw.kill()
	_cam_tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tw.tween_method(func(v: float): cam.zoom = Vector2(v, v), cam.zoom.x, z, dur)

static func _nearest_pool(rw: RootweaveBiome, to: Vector2i) -> Vector2i:
	var best := to
	var bd := INF
	for p in rw.pools:
		var d := Vector2(p["cell"] - to).length()
		if d < bd:
			bd = d
			best = p["cell"]
	return best

func _focus(p: Vector2, z: float, dur: float) -> void:
	_follow = null
	if _cam_tw:
		_cam_tw.kill()
	_cam_tw = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tw.tween_property(cam, "position", p, dur)
	_cam_tw.tween_method(func(v: float): cam.zoom = Vector2(v, v), cam.zoom.x, z, dur)

func _process(dt: float) -> void:
	if cam == null:
		return
	if _follow and is_instance_valid(_follow):
		cam.position = cam.position.lerp(_follow.position + Vector2(0, -8), 1.0 - exp(-dt * 6.0))
		cam.clamp_to_bounds()
	var sheet_up := sheet.visible
	hud.evolve_button.visible = not sheet_up
	hud.brood_button.visible = not sheet_up
	hud.visible = not tree.is_shown()   # the tree is full-screen; never let the HUD ghost through it
	banner.visible = not tree.is_shown()
	# announce a biome only when it clearly fills the screen (no flip-flopping on a half/half border view)
	var b := _dominant_biome()
	if b != null and b != _biome:
		_biome = b
		banner.show_biome(b, _seen.has(b.id))
		_seen[b.id] = true

func _dominant_biome() -> Biome:
	var vis := get_viewport_rect().size / cam.zoom
	var top := cam.get_screen_center_position().y - vis.y * 0.5
	var count := {}
	var best: Biome = null
	for k in 9:
		var b := Biomes.at_row(world, WorldData.pos_to_cell(Vector2(0, top + vis.y * (k + 0.5) / 9.0)).y)
		if b == null:
			continue
		count[b] = count.get(b, 0) + 1
		if best == null or count[b] > count[best]:
			best = b
	return best if best != null and count[best] >= 5 else null

# --- autoplay ------------------------------------------------------------------------------

func _build_script() -> void:
	_script = [
		# dive through the three biomes: root-tip sugar pool, iron-crusted cavern, amber geode
		[12, func(): _focus(WorldData.cell_to_pos(_pool_stop + Vector2i(0, -2)), 3.4, 0.5)],
		[46, func(): Capture.shot("biome_rootweave")],
		[48, func(): _focus(WorldData.cell_to_pos(CAVERN + Vector2i(0, -2)), 2.4, 0.6)],
		[84, func(): Capture.shot("biome_rustvein")],
		[86, func(): _focus(WorldData.cell_to_pos(_geode_stop), 2.6, 0.6)],
		[122, func(): Capture.shot("biome_amberdeep")],
		[124, func(): _focus(brood.dome_c + Vector2(-30, -20), 2.6, 0.5)],
		# evolve the soldier, then its first trait
		[146, func(): _tap(hud.evolve_button.get_global_rect().get_center())],
		[170, func(): _tap(tree.evolve_button.get_global_rect().get_center())],
		[208, func(): Capture.shot("tree_unlock")],
		[222, func(): _tap(tree.node_center("shield_head"))],
		[236, func(): _tap(tree.evolve_button.get_global_rect().get_center())],
		[258, func(): _tap(tree.node_center("war_scent"))],
		[270, func(): Capture.shot("tree")],
		[274, func(): _tap(tree.close_button.get_global_rect().get_center())],
		# raise a soldier: close-up from egg to hatching, then follow it to its post
		[286, func(): _tap(hud.brood_button.get_global_rect().get_center())],
		[302, func(): Capture.shot("brood_sheet")],
		[305, func(): _tap(sheet.card_center("soldier"))],
		[346, func(): Capture.shot("brood_egg")],
		[396, func(): Capture.shot("brood_larva")],
		[454, func(): Capture.shot("brood_cocoon")],
	]

## A player's own zoom (wheel / pinch) always wins over a scripted camera move in progress.
func _unhandled_input(e: InputEvent) -> void:
	var zooming := false
	if e is InputEventMouseButton and e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		zooming = true
	elif e is InputEventMagnifyGesture or (e is InputEventScreenTouch and e.index > 0):
		zooming = true
	if zooming:
		if _cam_tw:
			_cam_tw.kill()
		_follow = null
		if e is InputEventMagnifyGesture:
			cam.set_zoom_level(cam.zoom.x * (e as InputEventMagnifyGesture).factor)

func _physics_process(_dt: float) -> void:
	_frame += 1
	if not Game.autoplay:
		return
	for s in _script:
		if s[0] == _frame:
			s[1].call()

## A real tap: touch press now, release a few frames later (Godot emulates the mouse for Controls).
func _tap(p: Vector2) -> void:
	taps.tap(p)
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	Input.parse_input_event(down)
	await get_tree().create_timer(0.06).timeout
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = p
	up.pressed = false
	Input.parse_input_event(up)
