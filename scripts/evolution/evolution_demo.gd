extends Node2D
## Evolution + biome demo. Builds a compact three-biome world (Rootweave Loam over Rustvein Caverns over
## Amberdeep Hollows), a fungus garden, a brood chamber with the queen, one dig site per biome (Rootweave
## nectar crystals, Rustvein iron nuggets, Amberdeep amber) and the evolution UI. The colony starts with
## the Soldier caste (bought with Rootweave sugar + fungus) and is saving for Shield Head, which needs
## IRON - and iron is what Rustvein is rich in (x2 per tile there).
## With --autoplay a scripted finger opens Crews and sends a crew to Rustvein: the workers walk down,
## chip iron nuggets out of the gallery wall, carry the chunks home, and each hand-in flies to the iron
## counter; the "saving for Shield Head" pill turns READY, the finger evolves Shield Head, raises a
## soldier (close-up of the cocoon cracking, the pale adult colouring in) while a raid party of beetles
## sets out along the surface. The finger then does what a player does: taps the Shield Head soldier and
## taps the nest mouth (ShieldPosts); the soldier runs up, locks its head plate across the neck and the
## beetles pile up outside it, ramming the plate until they are routed.
## Hand play: the same taps; the camera never moves by itself (a "Watch hatch" button opts in).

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
var crews: BiomeCrews
var crew_sheet: CrewSheet
var fly: FlyFx
var _home := Vector2i(30, 34)
var _rust_c := Vector2i(33, 44)        ## Rustvein dig-site gallery centre (found after generation)
var _goal_was_ready := false
var _hold_hatch := true      ## autoplay: the ripe soldier cocoon waits until Shield Head is gained
var _flown := 0
var _closeup := false
var _follow: Node2D
var _soldier: Ant
var js: JobsSystem             ## only for the raider beetles and the Shield Head plug (ShieldPosts)
var posts: ShieldPosts
var watch_button: TouchButton  ## hand play: opt in to the brood close-up (the camera never moves by itself)
var _raids := 0
var _huddle: Array[Ant] = []    ## workers sheltering behind the posted soldier during a raid

const NEST := Vector2i(30, 15)
const CHAMBER := Rect2i(33, 17, 16, 5)
const DOOR_ROWS := [20, 21]
const POST := Vector2i(32, 13)          ## soldier's guard post: the bottom of the one-tile neck
const NECK_TOP := Vector2i(32, 12)      ## the neck's top cell, open onto the surface
const GARDEN_SITE := Vector2i(21, 26)
const SUGAR_SITE := Vector2i(13, 34)
const AMBER_SITE := Vector2i(31, 82)

func _ready() -> void:
	Game.reset()
	# a compact stack so every biome is a short walk from the nest: Rootweave to ~row 38, Rustvein to
	# ~row 66, Amberdeep below (the borders still wave and interfinger)
	var rw: RootweaveBiome = Biomes.all()[0]
	rw.bottom_depth = 26
	rw.garden_sites = [GARDEN_SITE]
	var rv: RustveinBiome = Biomes.all()[1]
	rv.top_depth = 26
	rv.bottom_depth = 54
	rv.showcase = []
	var ad: AmberdeepBiome = Biomes.all()[2]
	ad.top_depth = 54
	world = Biomes.generate(1337, 60, 110)
	_carve_colony(world)
	var sites := _carve_sites(world)
	Game.setup_world(world)
	Game.nest_cell = NEST
	Game.dig_tier = 3
	# the colony already evolved Soldiers (Rootweave sugar + fungus) and is saving iron for Shield Head
	Game.upgrades["caste_soldier"] = 1
	var seed_res := {"amber": 2, "sugar": 30, "fungus": 6, "iron": 0, "fiber": 4, "clay": 6}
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
	brain.wander_points = [NEST, Vector2i(30, 30), Vector2i(24, 28), Vector2i(31, 21), Vector2i(26, 33), Vector2i(34, 33)]
	brain.guard_points = [Vector2i(28, 15), Vector2i(32, 14)]
	brain.post_cell = POST
	brain.post_facing = Vector2.UP
	add_child(brain)
	_spawn("garden", Vector2i(25, 28))
	_spawn("garden", Vector2i(18, 28))
	_spawn("nurse", Vector2i(37, 21))
	# the store-room crew (sent out to dig sites first) and the nest's wanderers
	for c in [Vector2i(27, 34), Vector2i(29, 34), Vector2i(32, 34), Vector2i(31, 21), Vector2i(29, 30), Vector2i(31, 15)]:
		_spawn("wander", c)

	crews = BiomeCrews.new()
	add_child(crews)
	crews.setup(world, _home)
	crews.crew_speed = 150.0 if Game.autoplay else 80.0
	crews.dig_boost = 2.0 if Game.autoplay else 1.0
	crews.debug_log = "--evlog" in OS.get_cmdline_user_args()
	for st in sites:
		crews.add_site(st[0], st[1], st[2], st[3], st[4])
	crews.borrow = _borrow_workers
	crews.give_back = func(a: Ant): brain.set_role(a, "wander")

	cam = CameraRig.new()
	add_child(cam)
	cam.bounds = Rect2(0, -300, world.width * Tiles.TILE_SIZE, world.height * Tiles.TILE_SIZE + 300)
	cam.set_zoom_level(2.7)
	# open on the store room with the Rustvein gallery under it: home, the walk, the iron
	cam.position = WorldData.cell_to_pos(_home).lerp(WorldData.cell_to_pos(_rust_c), 0.5) + Vector2(0, -30)
	cam.clamp_to_bounds()

	var ui := CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	banner = BiomeBanner.new()
	ui.add_child(banner)
	hud = EvoHud.new()
	hud.brood = brood
	hud.with_crews = true
	hud.goal = "shield_head"
	ui.add_child(hud)
	fly = FlyFx.new()   # under the tree / sheets: a full-screen panel hides chunks still in flight
	fly.res_bar = hud.res_bar
	ui.add_child(fly)
	tree = EvolutionTree.new()
	ui.add_child(tree)
	sheet = BroodSheet.new()
	sheet.brood = brood
	ui.add_child(sheet)
	crew_sheet = CrewSheet.new()
	crew_sheet.crews = crews
	ui.add_child(crew_sheet)
	watch_button = TouchButton.new()
	watch_button.text = "Watch hatch"
	watch_button.icon = "brood"
	watch_button.position = Vector2(440, 104)
	watch_button.size = Vector2(264, 76)
	watch_button.visible = false
	ui.add_child(watch_button)
	watch_button.pressed.connect(_watch_hatch)
	_setup_posts()
	taps = TapFx.new()
	ui.add_child(taps)
	hud.evolve_button.pressed.connect(func():
		crew_sheet.close()
		sheet.close()
		tree.open(hud.goal if hud.goal != "" else ("soldier" if Castes.is_available("soldier") else "")))
	hud.brood_button.pressed.connect(func():
		tree.hide_now()
		crew_sheet.close()
		sheet.open())
	hud.crews_button.pressed.connect(func():
		tree.hide_now()
		sheet.close()
		crew_sheet.open())
	crew_sheet.send.connect(_on_send_crew)
	crew_sheet.denied.connect(func(msg: String, col: Color): hud.toast(msg, col, 2.0))
	crews.delivered.connect(_on_delivered)
	crews.site_mined_out.connect(func(id: String):
		if not _closeup and not posts.ever_posted:
			hud.toast("%s dig site mined out" % Biomes.by_id(id).name, Biomes.by_id(id).accent, 2.2))
	fly.landed.connect(func(_r: String, _n: int): _check_goal())
	sheet.caste_chosen.connect(_on_caste_chosen)
	sheet.denied.connect(func(msg: String, col: Color): hud.toast(msg, col, 2.0))
	# the tree celebrates unlocks itself; once it closes, the HUD reminds you what you gained
	tree.closed.connect(func():
		if tree.last_unlocked != "":
			var id := tree.last_unlocked
			if id == hud.goal:
				hud.goal = _next_goal()
			await get_tree().create_timer(0.2).timeout   # after the tree has faded out
			hud.toast(("%s is active" if Castes.is_trait(id) else "%s can now be raised (Brood)") % Castes.display_name(id), Castes.info(Castes.caste_of(id))["accent"], 2.0))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tree="):   # debug: open the tree focused on a caste / trait for screenshots
			tree.open.call_deferred(a.substr(7))
		if a.begins_with("--cam="):   # debug: --cam=x,y,zoom (cells) parks the camera for screenshots
			var v := a.substr(6).split(",")
			cam.set_zoom_level(float(v[2]))
			cam.position = WorldData.cell_to_pos(Vector2i(int(v[0]), int(v[1])))
			cam.clamp_to_bounds()
		if a == "--crews":   # debug: open the dig-site sheet
			crew_sheet.open.call_deferred()
		if a == "--egg":   # debug: queue a soldier egg after a moment
			get_tree().create_timer(0.3).timeout.connect(func(): _on_caste_chosen("soldier"))
		if a.begins_with("--send="):   # debug: send a crew to a site after half a second
			var sid := a.substr(7)
			get_tree().create_timer(0.5).timeout.connect(func(): _on_send_crew(sid))
	if Game.autoplay:
		cam.drag_enabled = false
		garden.speed = 2.5
		brood.speed = 0.3   # keep the seeded brood as cocoons for the close-up; the player's egg is boosted
		banner.visible = false
		_build_script()

## Up to n idle wanderers, nearest the store room first, taken off their chores for an expedition.
func _borrow_workers(n: int) -> Array:
	var cands: Array[Ant] = []
	for a in ants.get_children():
		if a is Ant and (a as Ant).caste == "worker" and brain.role_of(a) == "wander" and not _huddle.has(a):
			cands.append(a)
	cands.sort_custom(func(a, b): return a.cell.distance_squared_to(_home) < b.cell.distance_squared_to(_home))
	var out: Array = []
	for i in mini(n, cands.size()):
		brain.set_role(cands[i], "crew")
		out.append(cands[i])
	return out

func _on_send_crew(id: String) -> void:
	var b := Biomes.by_id(id)
	var n := crews.send(id)
	if n == 0:
		hud.toast("No free workers: wait for a hatch", Color(1, 0.6, 0.45), 2.0)
		return
	crew_sheet.close()
	var res: String = crews.sites[id]["res"]
	var bonus := BiomeYield.bonus((crews.sites[id]["ore"] as Array)[0], crews.sites[id]["tile"]) > 0
	hud.toast("%d workers off to %s%s" % [n, b.name.get_slice(" ", 0), (": %s x2" % ResIcons.label(res).to_lower()) if bonus else ""], b.accent, 1.8)
	_log("crew sent " + id)

func _on_delivered(res: String, amount: int, sp: Vector2) -> void:
	_flown += 1
	_log("delivered %s %d" % [res, amount])
	fly.fly(res, amount, sp)
	if Game.autoplay and _flown == 1:
		get_tree().create_timer(0.42).timeout.connect(func(): Capture.shot("crew_fly"))

## The goal pill turned ready: say which caste node lit up, once.
func _check_goal() -> void:
	var ready := hud.goal != "" and Castes.ui_state(hud.goal) == "ready"
	if ready and not _goal_was_ready:
		_log("goal ready " + hud.goal)
		hud.toast("%s can evolve now: tap Evolve" % Castes.display_name(hud.goal), Castes.info(Castes.caste_of(hud.goal))["accent"], 2.4)
		if Game.autoplay:
			get_tree().create_timer(0.3).timeout.connect(func(): Capture.shot("goal_ready"))
			_evolve_chain()
	_goal_was_ready = ready

## The next thing worth saving for after a goal is met: the first available node, cheapest tier first.
func _next_goal() -> String:
	for id in ["digger", "carrier", "diver", "war_scent", "shear_jaws"]:
		if Castes.is_available(id):
			return id
	return ""

## Carve the three dig sites; returns [Biome, res, tile, ore cells, entry] per site.
## Rustvein: a gallery straight under the store room whose walls are crusted with iron nuggets.
## Rootweave: a crystal grotto west of the store room (nectar sugar). Amberdeep: an amber pocket at the
## bottom of a long winding shaft (hand play: the deep trip is long, the amber is worth it).
func _carve_sites(wd: WorldData) -> Array:
	var out: Array = []
	var set_t := func(c: Vector2i, t: int):
		if c.x > 1 and c.x < wd.width - 2 and c.y < wd.height - 2:
			wd.tiles[wd.idx(c)] = t
	# Rustvein: first row band (x 28..40) that lies wholly in Rustvein, a few rows down
	var y0 := 41
	while y0 < 60:
		var ok := true
		for y in range(y0, y0 + 3):
			for x in range(28, 41):
				if Biomes.index_at(Vector2i(x, y)) != 1:
					ok = false
		if ok:
			break
		y0 += 1
	_rust_c = Vector2i(34, y0)
	# access: a sloping 2-wide tunnel from the store-room floor down to the gallery
	for y in range(33, _rust_c.y):
		var x := 33 + int(round(float(y - 33) / maxf(1.0, _rust_c.y - 33) * 1.0))
		set_t.call(Vector2i(x, y), Tiles.AIR)
		set_t.call(Vector2i(x + 1, y), Tiles.AIR)
	var gal := _ellipse_cells(Vector2(_rust_c) + Vector2(0.5, 0), 5.2, 1.5)
	for c in gal:
		set_t.call(c, Tiles.AIR)
	var iron := _ring(wd, gal, func(c: Vector2i): return Biomes.index_at(c) == 1 and (c.y >= _rust_c.y - 1 or absi(c.x - _rust_c.x) >= 4), 7)
	# keep the neighbourhood plain rust earth so the site's own nuggets are THE iron on screen
	for y in range(_rust_c.y - 9, _rust_c.y + 7):
		for x in range(20, 48):
			var c := Vector2i(x, y)
			if wd.get_tile(c) == Tiles.ORE_IRON:
				set_t.call(c, Tiles.SOIL if Biomes.index_at(c) == 1 else Tiles.CLAY)
	for c in iron:
		set_t.call(c, Tiles.ORE_IRON)
	out.append([Biomes.all()[1], "iron", Tiles.ORE_IRON, iron, _rust_c])
	# Rootweave: tunnel west from the store room into a sugar-crystal grotto
	for x in range(SUGAR_SITE.x + 2, 24):
		set_t.call(Vector2i(x, 34), Tiles.AIR)
		set_t.call(Vector2i(x, 33), Tiles.AIR)
	var grot := _ellipse_cells(Vector2(SUGAR_SITE), 3.2, 1.6)
	for c in grot:
		set_t.call(c, Tiles.AIR)
	var sugar := _ring(wd, grot, func(c: Vector2i): return c.x < SUGAR_SITE.x + 2 or c.y > SUGAR_SITE.y, 7)
	for c in sugar:
		set_t.call(c, Tiles.ORE_SUGAR)
	out.append([Biomes.all()[0], "sugar", Tiles.ORE_SUGAR, sugar, SUGAR_SITE])
	# Amberdeep: a winding shaft from the Rustvein gallery's east end down to an amber pocket
	var p := Vector2(_rust_c.x + 4, _rust_c.y)
	while p.y < AMBER_SITE.y:
		p.y += 1.0
		p.x = clampf(p.x + sin(p.y * 0.21) * 0.9 + (AMBER_SITE.x - p.x) * 0.06, 4, wd.width - 6)
		set_t.call(Vector2i(int(p.x), int(p.y)), Tiles.AIR)
		set_t.call(Vector2i(int(p.x) + 1, int(p.y)), Tiles.AIR)
	var pocket := _ellipse_cells(Vector2(AMBER_SITE), 4.2, 1.6)
	for c in pocket:
		set_t.call(c, Tiles.AIR)
	for c in _ellipse_cells(Vector2(p), 1.5, 1.2):
		set_t.call(c, Tiles.AIR)
	var amber := _ring(wd, pocket, func(c: Vector2i): return Biomes.index_at(c) == 2 and c.y >= AMBER_SITE.y - 1, 8)
	for c in amber:
		set_t.call(c, Tiles.ORE_AMBER)
	out.append([Biomes.all()[2], "amber", Tiles.ORE_AMBER, amber, AMBER_SITE])
	# later carving (the amber shaft) may have cut through a deposit: keep only what is still ore
	for st in out:
		var keep: Array[Vector2i] = []
		for c: Vector2i in st[3]:
			if wd.get_tile(c) == int(st[2]):
				keep.append(c)
		st[3] = keep
	# home: the store-room floor cell under the shaft
	_home = Vector2i(30, 34)
	for y in range(31, 38):
		if wd.is_open(Vector2i(30, y)) and wd.is_solid(Vector2i(30, y + 1)):
			_home = Vector2i(30, y)
	return out

static func _ellipse_cells(c: Vector2, rx: float, ry: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(int(c.y - ry) - 1, int(c.y + ry) + 2):
		for x in range(int(c.x - rx) - 1, int(c.x + rx) + 2):
			if pow((x - c.x) / rx, 2) + pow((y - c.y) / ry, 2) <= 1.0:
				out.append(Vector2i(x, y))
	return out

## Up to n solid cells bordering an open area (4-neighbours), filtered, floor/side walls first.
static func _ring(wd: WorldData, area: Array[Vector2i], keep: Callable, n: int) -> Array[Vector2i]:
	var seen := {}
	for c in area:
		seen[c] = true
	var out: Array[Vector2i] = []
	for c in area:
		for d: Vector2i in [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
			var nc := c + d
			if seen.has(nc) or nc.x < 2 or nc.x > wd.width - 3:
				continue
			seen[nc] = true
			if wd.get_tile(nc) != Tiles.AIR and wd.get_tile(nc) != Tiles.BEDROCK and keep.call(nc):
				out.append(nc)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y if a.y != b.y else a.x < b.x)
	out.resize(mini(n, out.size()))
	return out

func _carve_colony(wd: WorldData) -> void:
	var set_air := func(c: Vector2i):
		if c.x > 0 and c.x < wd.width - 1:
			wd.tiles[wd.idx(c)] = Tiles.AIR
	var blob := func(cx: float, cy: float, rx: float, ry: float):
		for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
			for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
				if pow((x - cx) / rx, 2) + pow((y - cy) / ry, 2) <= 1.0:
					set_air.call(Vector2i(x, y))
	# fill the generator's open starter pit back in: this demo's nest has a narrow mouth
	for y in range(wd.surface_y, wd.surface_y + 3):
		for x in range(wd.width / 2 - 3, wd.width / 2 + 4):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.SOIL
	# vestibule just under the surface, reached through a one-tile neck: the nest mouth a Shield Head
	# soldier can plug with its face
	blob.call(30.0, 15.2, 4.0, 1.45)
	for c in [NECK_TOP, POST, POST + Vector2i(0, 1), POST + Vector2i(-1, 1)]:
		set_air.call(c)
	# main shaft, 2 wide, wandering a little
	for y in range(15, 35):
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
	# stand on a floor: drop down from mid-air spawn points so the ant can path from the start
	var k := 0
	while k < 6 and not Game.nav.is_walkable(c) and world.is_open(c + Vector2i(0, 1)):
		c += Vector2i(0, 1)
		k += 1
	a.place(c)
	brain.add(a, role)
	return a

func _on_caste_chosen(id: String) -> void:
	if brood.queue(id):
		sheet.close()
		var it := brood.tracked()
		if Game.autoplay and not it.is_empty():
			# demo: compress growth so egg -> larva -> cocoon takes ~4 s while the crew hauls iron (the
			# ripe cocoon then waits for Shield Head, see _process; the hatch plays at full length)
			it["boost"] = float(Castes.info(id)["brood_time"]) / 4.0 / brood.speed
		hud.toast("Queen lays a %s egg" % Castes.display_name(id).to_lower(), Castes.info(id)["accent"], 1.3)
		if not it.is_empty():
			if Game.autoplay:
				# frame the whole chamber: queen, niches and the new egg's flight
				_closeup = true
				_follow = null
				_focus(brood.slots[it["slot"]] + Vector2(22, -22), 4.8, 0.7)
			else:
				watch_button.visible = true   # the camera stays where the player left it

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
	if ant.caste == "soldier" and Game.autoplay and Castes.is_unlocked("shield_head"):
		# beetles heard the hatch: a raid party sets out along the surface while the soldier colours in
		posts.test_raid = false
		posts.start_raid(3, 0.1, 0.8)
	if _closeup and Game.autoplay:
		get_tree().create_timer(0.3).timeout.connect(func(): Capture.shot("brood_callow"))
		get_tree().create_timer(1.3).timeout.connect(func(): Capture.shot("brood_colour"))

func _on_emerged(ant: Ant) -> void:
	_log("emerged " + ant.caste)
	watch_button.visible = false
	if ant.caste == "soldier" and Castes.is_unlocked("shield_head") and (_soldier == null or not is_instance_valid(_soldier)):
		# a Shield Head soldier: the PLAYER posts it (tap it, then tap a tunnel), see ShieldPosts
		_soldier = ant
		brain.add(ant, "idle")
		posts.extra_ants.append(ant)
		if _closeup:
			_closeup = false
			# pull back to the nest mouth: the soldier, its way up, and the surface the beetles come along
			_focus(WorldData.cell_to_pos(Vector2i(31, 14)), 3.5, 0.7)
		if Game.autoplay:
			_autopost(ant)
	else:
		brain.add(ant, "guard" if ant.caste == "soldier" else "wander")
		if ant.caste == "soldier":
			posts.extra_ants.append(ant)   # postable once Shield Head is gained
		if ant.caste != "worker":
			hud.toast("A %s joins the colony!" % Castes.display_name(ant.caste), Castes.info(ant.caste)["accent"])
		if _closeup:
			_closeup = false
			_follow = ant
			_zoom_to(4.2, 0.9)

## The raider beetles and the plug. The demo has no job AI, so the jobs system here only hosts the
## beetles (they read its nav, depot and roster); the soldier is handed over from the demo brain.
func _setup_posts() -> void:
	js = JobsSystem.new()
	js.name = "Jobs"
	add_child(js)
	js.setup(world, ants)
	posts = ShieldPosts.new()
	posts.name = "ShieldPosts"
	posts.burrow = Vector2i(NECK_TOP.x - 10, world.surface_y - 1)
	add_child(posts)
	posts.setup(js)
	(posts.ui.get_parent() as CanvasLayer).layer = 4   # under the HUD, tree and sheets
	posts.bottom_px = 290.0
	posts.top_px = 100.0
	posts.ui.banner_top = 310.0   # over the sky: the nest and the soldier's way up stay in view
	posts.hurry = 3.2 if Game.autoplay else 1.7
	posts.raid_delay = 0.6
	posts.blocked_fn = func() -> bool: return tree.is_shown() or sheet.visible or crew_sheet.visible
	var cols := [Color(1, 0.94, 0.86), Color(1, 0.6, 0.45), Color(0.62, 0.9, 0.5)]
	posts.toast_fn = func(t: String, k: int) -> void: hud.toast(t, cols[clampi(k, 0, 2)], 2.2)
	js.toast.connect(func(t: String, k: int) -> void: hud.toast(t, cols[clampi(k, 0, 2)], 2.2))
	posts.shake_fn = _shake
	posts.take_ant = func(a: Ant) -> void:
		brain.set_role(a, "idle")
		a.stop()
	posts.give_back = func(a: Ant) -> void: brain.set_role(a, "guard")
	posts.post_set.connect(func(_a: Ant) -> void:
		_log("post set")
		if Game.autoplay:
			get_tree().create_timer(0.5).timeout.connect(func(): Capture.shot("plug_set")))
	posts.first_hold.connect(func() -> void:
		_log("first hold")
		if Game.autoplay:
			get_tree().create_timer(0.6).timeout.connect(func(): Capture.shot("plug_hold")))
	posts.raider_routed.connect(func() -> void:
		_log("routed")
		if Game.autoplay:
			get_tree().create_timer(0.3).timeout.connect(func(): Capture.shot("plug_rout")))

## Autoplay: the finger does what a player would: tap the new soldier, then tap the nest mouth.
func _autopost(ant: Ant) -> void:
	await get_tree().create_timer(0.8).timeout   # the camera has settled
	Capture.shot("soldier_ready")
	_log("tap soldier at %s hit=%s ok=%s" % [posts.screen_of(ant.position), posts.soldier_at(posts.screen_of(ant.position)), posts._input_ok()])
	_tap(posts.screen_of(ant.position))
	await get_tree().create_timer(0.45).timeout
	Capture.shot("plug_choose")
	_tap(posts.screen_of(WorldData.cell_to_pos(NECK_TOP)))
	await get_tree().create_timer(0.5).timeout
	Capture.shot("plug_walk")

## Hand play: the player asked to see the brood close-up (any drag or zoom gives the camera back).
func _watch_hatch() -> void:
	var it := brood.tracked()
	watch_button.visible = false
	if it.is_empty():
		return
	_closeup = true
	_focus(brood.slots[it["slot"]] + Vector2(22, -22), 4.8, 0.6)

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

func _focus(p: Vector2, z: float, dur: float) -> void:
	_log("focus %s z%.1f" % [p, z])
	_follow = null
	if _cam_tw:
		_cam_tw.kill()
	_cam_tw = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cam_tw.tween_property(cam, "position", p, dur)
	_cam_tw.tween_method(func(v: float): cam.zoom = Vector2(v, v), cam.zoom.x, z, dur)

func _process(dt: float) -> void:
	if cam == null:
		return
	if Game.autoplay:
		var it := brood.tracked()
		if not it.is_empty():
			if _hold_hatch and it["t"] > 0.9 and not it.has("held"):
				it["held"] = it.get("boost", 1.0)
				it["boost"] = 0.0
				_log("hold cocoon t=%.3f" % it["t"])
			elif not _hold_hatch and it.has("held"):
				it["boost"] = it["held"]
				it["t"] = maxf(it["t"], 0.99)   # the camera is there now: hatch right away
				it.erase("held")
	if _follow and is_instance_valid(_follow):
		cam.position = cam.position.lerp(_follow.position + Vector2(0, -8), 1.0 - exp(-dt * 6.0))
		cam.clamp_to_bounds()
	hud.goal_hidden = posts.ever_posted or posts.placing != null or (_closeup and Castes.is_unlocked("shield_head"))
	var sheet_up := sheet.visible or crew_sheet.visible
	hud.evolve_button.visible = not sheet_up
	hud.brood_button.visible = not sheet_up
	hud.crews_button.visible = not sheet_up
	hud.visible = not tree.is_shown()   # the tree is full-screen; never let the HUD ghost through it
	banner.visible = not tree.is_shown() and not sheet_up and not Game.autoplay and not _closeup
	# announce a biome only when it clearly fills the screen (no flip-flopping on a half/half border view)
	var b := _dominant_biome()
	if b != null and b != _biome:
		_biome = b
		banner.show_biome(b, _seen.has(b.id))
		_seen[b.id] = true

## The biome at the middle of the screen, once the view is clearly inside it (3 rows of margin either
## way), so the banner changes the moment a pan crosses a border without flip-flopping on it.
func _dominant_biome() -> Biome:
	var mid := WorldData.pos_to_cell(cam.get_screen_center_position()).y
	var b := Biomes.at_row(world, mid)
	if b != null and Biomes.at_row(world, mid - 3) == b and Biomes.at_row(world, mid + 3) == b:
		return b
	return null

# --- autoplay ------------------------------------------------------------------------------

func _build_script() -> void:
	var gal := WorldData.cell_to_pos(_rust_c)
	var home := WorldData.cell_to_pos(_home)
	var overview := brood.dome_c.lerp(gal, 0.5) + Vector2(-30, 0)
	_script = [
		[24, func(): Capture.shot("start")],
		# the colony needs iron for Shield Head: open the dig sites and send a crew to Rustvein
		[14, func(): _tap_button(hud.crews_button)],
		[32, func(): Capture.shot("crew_sheet")],
		[36, func(): _tap(crew_sheet.button_center("rustvein"))],
		[44, func(): _focus(home.lerp(gal, 0.5), 3.4, 0.5)],
		# meanwhile the queen starts a soldier egg: it grows while the crew is out
		[60, func(): _raise_soldier()],
		# back down to the dig site: the nuggets are being chipped out of the wall
		[146, func(): _focus(gal + Vector2(0, -8), 4.6, 0.45)],
		[184, func(): Capture.shot("crew_chip")],
		# pull back: brood chamber at the top, store room in the middle, the crew hauling up from below
		[206, func(): _focus(overview + Vector2(0, 40), 2.9, 0.7)],
		[256, func(): Capture.shot("crew_haul")],
	]

func _raise_soldier() -> void:
	await _tap_button(hud.brood_button)
	await get_tree().create_timer(0.36).timeout
	Capture.shot("brood_sheet")
	_tap(sheet.card_center("soldier"))
	await get_tree().create_timer(0.8).timeout
	Capture.shot("brood_egg")

## Once the hauled iron covers Shield Head: evolve it, close the tree, and go back to the brood chamber
## where the soldier's cocoon has been waiting - it hatches as a Shield Head.
func _evolve_chain() -> void:
	var wait := func(s: float): await get_tree().create_timer(s).timeout
	await wait.call(0.4)
	await _tap_button(hud.evolve_button)
	await wait.call(0.38)
	Capture.shot("tree_ready")
	_tap(tree.evolve_button.get_global_rect().get_center())
	await wait.call(0.62)
	Capture.shot("tree_unlock")
	await wait.call(0.12)
	_tap(tree.close_button.get_global_rect().get_center())
	var it := brood.tracked()
	if not it.is_empty():
		_closeup = true
		_focus(brood.slots[it["slot"]] + Vector2(22, -22), 4.8, 0.45)
		await wait.call(0.25)
		Capture.shot("brood_cocoon")
	_hold_hatch = false

## A player's own zoom (wheel / pinch) always wins over a scripted camera move in progress.
func _unhandled_input(e: InputEvent) -> void:
	var zooming := false
	if e is InputEventMouseButton and e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		zooming = true
	elif e is InputEventMagnifyGesture or (e is InputEventScreenTouch and e.index > 0):
		zooming = true
	if e is InputEventScreenDrag or (e is InputEventMouseMotion and (e as InputEventMouseMotion).button_mask != 0):
		zooming = true   # a drag too: the player takes the camera back at once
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

## Tap a button once it is actually on screen (a sheet fading out hides the HUD buttons for a moment).
func _tap_button(b: Control) -> void:
	var n := 0
	while not b.is_visible_in_tree() and n < 90:
		await get_tree().process_frame
		n += 1
	_tap(b.get_global_rect().get_center())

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
