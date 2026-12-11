extends Node2D
## Evolution + biome demo. Builds a world with the Rootweave and Rustvein biomes, a fungus garden,
## a brood chamber with the queen, and the evolution UI. With --autoplay a scripted finger tours the
## biomes, evolves the soldier caste and raises one in the brood chamber.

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

const NEST := Vector2i(30, 14)
const CHAMBER := Rect2i(33, 17, 12, 5)
const GARDEN_SITE := Vector2i(21, 26)
const CAVERN := Vector2i(27, 84)

func _ready() -> void:
	Game.reset()
	var rw: RootweaveBiome = Biomes.all()[0]
	rw.garden_sites = [GARDEN_SITE, Vector2i(47, 41), Vector2i(9, 47)]
	var rv: RustveinBiome = Biomes.all()[1]
	rv.showcase = [CAVERN]
	world = Biomes.generate(1337)
	_carve_colony(world)
	Game.setup_world(world)
	Game.nest_cell = NEST
	var seed_res := {"amber": 9, "sugar": 48, "fungus": 12, "iron": 5, "fiber": 4, "clay": 6}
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
	brood.z_index = 3   # brood sits in front of passing nurses so its growth stays readable
	add_child(brood)
	brood.setup(world, CHAMBER, Vector2i(31, 21), ants)
	brood.add_existing("worker", 0.955)
	brood.add_existing("worker", 0.72)
	brood.add_existing("worker", 0.4)
	brood.add_existing("worker", 0.12)
	brood.emerged.connect(_on_emerged)
	brain = EvoDemoBrain.new()
	brain.garden = garden
	brain.brood = brood
	brain.wander_points = [NEST, Vector2i(30, 34), Vector2i(24, 28), Vector2i(31, 21), Vector2i(25, 34), Vector2i(34, 34)]
	brain.guard_points = [Vector2i(28, 14), Vector2i(32, 14)]
	add_child(brain)
	_spawn("garden", Vector2i(25, 28))
	_spawn("garden", Vector2i(18, 28))
	_spawn("nurse", Vector2i(38, 21))
	for c in [Vector2i(30, 21), Vector2i(29, 30), Vector2i(26, 34), Vector2i(31, 13)]:
		_spawn("wander", c)

	cam = CameraRig.new()
	add_child(cam)
	cam.bounds = Rect2(0, -300, world.width * Tiles.TILE_SIZE, world.height * Tiles.TILE_SIZE + 300)
	cam.set_zoom_level(2.0)
	cam.position = WorldData.cell_to_pos(Vector2i(30, 23))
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
	tree.caste_unlocked.connect(func(id: String): hud.toast("%s caste evolved!" % Castes.display_name(id), Castes.info(id)["accent"]))
	if Game.autoplay:
		cam.drag_enabled = false
		garden.speed = 2.5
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
	# brood chamber: flat packed-clay floor, domed roof
	var ch := CHAMBER
	for y in range(ch.position.y, ch.end.y):
		for x in range(ch.position.x, ch.end.x):
			var dy := ch.end.y - 1 - y
			var inset := 0 if dy < 3 else (dy - 2) * 2
			if x >= ch.position.x + inset and x < ch.end.x - inset:
				set_air.call(Vector2i(x, y))
	for x in range(ch.position.x - 1, ch.end.x + 1):
		wd.tiles[wd.idx(Vector2i(x, ch.end.y))] = Tiles.CLAY
	for x in range(29, ch.position.x):
		set_air.call(Vector2i(x, ch.end.y - 1))
		set_air.call(Vector2i(x, ch.end.y - 2))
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
			# demo: compress the brood time so the whole life cycle fits in ~1.4 s
			it["boost"] = float(Castes.info(id)["brood_time"]) / 1.4
		hud.toast("Queen lays a %s egg" % Castes.display_name(id).to_lower(), Castes.info(id)["accent"])
		_focus(_chamber_center(), 4.0, 0.6)

func _on_emerged(ant: Ant) -> void:
	brain.add(ant, "guard" if ant.caste == "soldier" else "wander")
	ant.go_to(Vector2i(31, 21), Game.nav)
	if ant.caste != "worker":
		hud.toast("A %s joins the colony!" % Castes.display_name(ant.caste), Castes.info(ant.caste)["accent"])

func _chamber_center() -> Vector2:
	return Vector2(CHAMBER.get_center()) * Tiles.TILE_SIZE + Vector2(0, 6)

func _focus(p: Vector2, z: float, dur: float) -> void:
	if _cam_tw:
		_cam_tw.kill()
	_cam_tw = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tw.tween_property(cam, "position", p, dur)
	_cam_tw.tween_method(func(v: float): cam.zoom = Vector2(v, v), cam.zoom.x, z, dur)

func _process(_dt: float) -> void:
	# biome banner when the camera centre enters a new biome
	if cam == null:
		return
	var b := Biomes.at_row(world, WorldData.pos_to_cell(cam.get_screen_center_position()).y)
	if b != null and b != _biome:
		_biome = b
		banner.show_biome(b, _seen.has(b.id))
		_seen[b.id] = true

# --- autoplay ------------------------------------------------------------------------------

func _build_script() -> void:
	_script = [
		[80, func(): _focus(WorldData.cell_to_pos(GARDEN_SITE + Vector2i(1, 0)), 3.0, 0.6)],
		[150, func(): _focus(WorldData.cell_to_pos(CAVERN + Vector2i(0, -9)), 1.7, 0.8)],
		[255, func(): _focus(WorldData.cell_to_pos(Vector2i(30, 23)), 2.0, 0.6)],
		[300, func(): _tap(hud.evolve_button.get_global_rect().get_center())],
		[332, func(): _tap(tree.node_center("soldier"))],
		[360, func(): _tap(tree.evolve_button.get_global_rect().get_center())],
		[394, func(): Capture.shot("tree_unlock")],
		[418, func(): Capture.shot("tree")],
		[428, func(): _tap(tree.close_button.get_global_rect().get_center())],
		[446, func(): _tap(hud.brood_button.get_global_rect().get_center())],
		[466, func(): Capture.shot("brood_sheet")],
		[470, func(): _tap(sheet.card_center("soldier"))],
		[530, func(): Capture.shot("brood_egg_larva")],
		[565, func(): Capture.shot("brood_pupa")],
		[606, func(): Capture.shot("brood_emerged")],
		[640, func(): _focus(WorldData.cell_to_pos(Vector2i(32, 18)), 2.6, 0.8)],
	]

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
