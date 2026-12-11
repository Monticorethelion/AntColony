extends Node2D
## Ant Colony - the vertical slice. One biome (Rootweave Loam) from the surface down to the first deep
## layer (Rustvein Caverns), built from the six pieces with one owner per concern:
##   world      SliceWorld (Biomes generation + the slice's bands, hidden cave and ore)
##   terrain    dig's TerrainView (cracks, glints, fog) + DigFx + DepthHud, evolution's BiomeDecor roots
##   ants       ants' AntColony / ColonyAnt; every ant is driven by a jobs JobsBrain (JobsSystem)
##   control    jobs JobsBar / JobsInput / JobsHud (inspector, hint) / JobsOverlay / JobsProps / labels
##   economy    Economy (heaps, top resource bar, goal, shop, frontier veil + staged reveal, lock tips)
##   water      FluidSim + FluidWeather (storms on a timer) + water/wet/rain/structure views; FluidTools
##              (Seal / Drain / Slope) live in the jobs tool row's Water sub-row
##   evolution  BroodChamber by the queen, EvolutionTree + BroodSheet; hatched castes join the jobs roster
##   threats    jobs JobsRaider beetles, occasionally, once the first upgrade is bought
## UI: top = resource bar + goal (economy) and DUG DEPTH (dig); one toast line (economy); bottom = job
## cards + tool row with a Menu button (Shop / Evolve / Brood / Water).
## `--autoplay` runs SliceAutoplay (scripted real input events) for critics; otherwise fully hand-played.

const PLAY_ZOOM := 2.2
const SUMP_RATE := 0.3             ## water mass per sim-second each body of tunnel water soaks away at its low point
const REPLACE_BELOW := 10           ## lost workers are re-laid while the roster is under this
const FIRST_STORM := 150.0          ## seconds of fair weather before the first storm (hand play)
const STORM_GAP := Vector2(150, 230)
const STORM_WARN := 20.0
const FIRST_WARN := 45.0            ## the first storm is announced early, with a nudge to seal the nest mouth
const SOAK_EVERY := 8.0             ## seconds between losses from a food heap standing in water
const RAID_DELAY := 75.0            ## first raider this long after the first upgrade
const RAID_GAP := Vector2(140, 200)
const START_ANTS := 12
const START_RES := {"sugar": 8}

var sw: SliceWorld
var world: WorldData
var terrain: TerrainView
var cave: DigCaveBreach
var econ: Economy
var colony: AntColony
var js: JobsSystem
var sim: FluidSim
var weather: FluidWeather
var water_tools: FluidTools
var brood: BroodChamber
var fx: DigFx
var strike: DigStrike
var hud: DepthHud
var cam: CameraRig
var bar: JobsBar
var jhud: JobsHud
var input: JobsInput
var menu: SliceMenu
var tree: EvolutionTree
var sheet: BroodSheet
var banner: BiomeBanner
var overlay: Control
var finger_layer: CanvasLayer
var _mod: CanvasModulate

var time := 0.0
var storm_clock := FIRST_STORM
var _storm_warned := false
var _storms := 0
var _soak_t := 0.0
var _soak_told := false
var raid_clock := -1.0
var raider: JobsRaider
var _pending_workers := 0
var _peak_roster := START_ANTS       ## the queen lays replacements until the roster is back to this
var _caption_t := -1.0
var _caption := ["", ""]
var _cam_goal := Vector2(-1, -1)
var _cam_goal_zoom := 0.0
var _cam_goal_t := 0.0
var _goal_done := false
var _end_t := -1.0
var _coach := 0
var _coach_t := 0.0
var _seal_nagged := false
var _banner_t := 0.0
var _badge_t := 0.0

func _ready() -> void:
	Game.reset()
	seed(4242)
	Strata.BANDS = SliceWorld.BANDS.duplicate(true)
	EconGoal.shop_hint = "open Menu > Shop"
	EconLockOverlay.skip_roots = true
	sw = SliceWorld.new()
	world = sw.build()
	Game.nest_cell = SliceWorld.NEST
	Game.setup_world(world)
	for k: String in START_RES:
		Game.add_res(k, START_RES[k])

	# --- water sim first (other systems query it)
	sim = FluidSim.new()
	sim.name = "FluidSim"
	add_child(sim)
	sim.setup(world)
	sim.time_scale = 1.4
	sim.rain_soak = 0.4      # open ground drinks most of the rain: a film runs to the openings, no sky-high sea
	sim.sump_rate = SUMP_RATE   # water that gets in stays until it runs to a low point and slowly soaks away there
	weather = FluidWeather.new()
	weather.name = "Weather"
	weather.max_rain_rate = 0.45
	add_child(weather)
	weather.setup(sim)

	# --- world layers, back to front
	var sky := FluidSkyView.new()
	add_child(sky)
	sky.setup(world, weather)
	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(world)
	terrain.sky.visible = false            # the weather sky replaces the fair-weather one
	terrain.designation.visible = false    # the jobs overlay draws marks (with claims/blocked detail)
	var decor := BiomeDecor.new()          # Rootweave's living root strands, plants on the surface
	add_child(decor)
	decor.setup(world)
	cave = DigCaveBreach.new()
	add_child(cave)
	cave.setup(world, terrain, sw.hollow, sw.roof, sw.disguise)
	cave.opened.connect(_on_breakthrough)
	var ores := SliceOreHighlight.new()    # exposed ore veins pop out of the walls (rim + glow + nuggets)
	add_child(ores)
	ores.setup(world, terrain, cave)
	var wet := FluidWetView.new()
	add_child(wet)
	wet.setup(world, sim)
	econ = Economy.new()                   # hall + stockpile galleries, heaps, veil, HUD, shop
	add_child(econ)
	econ.reveal_at_reject = true
	econ.reveal_fallback = WorldData.cell_to_pos(Vector2i(SliceWorld.SHAFT_X, SliceWorld.BAND))
	econ.stage.end_on_new_ground = true
	econ.shop_button.visible = false       # the Menu button opens the shop
	econ.shop_button.process_mode = Node.PROCESS_MODE_DISABLED
	var jover := JobsOverlay.new()
	add_child(jover)
	brood = BroodChamber.new()
	brood.z_index = 1
	add_child(brood)
	var room_water := FluidRoomWater.new()   # water in the brood dome, drawn over its art and clipped to it
	room_water.z_index = 1
	add_child(room_water)
	room_water.setup(world, sim)
	colony = AntColony.new()
	colony.name = "Colony"
	colony.ambient = false                 # job brains drive every ant
	colony.greet_chance = 0.1
	add_child(colony)
	js = JobsSystem.new()
	js.name = "Jobs"
	add_child(js)
	js.setup(world, colony)
	js.sim = sim
	js.visual_scale = 1.3
	js.goal_haul = true        # haulers fetch what the next Mandibles needs first
	js.compact_spoil = true    # surplus dirt left lying is packed into the floor instead of jamming the haul
	js.spawn_ants(START_ANTS)
	for a in js.ants:
		Castes.apply(a, "worker")
		a.stats.speed = Game.rng.randf_range(0.95, 1.08)
	brood.setup(world, SliceWorld.CHAMBER, SliceWorld.BROOD_EXIT, colony)
	room_water.add_dome(brood.dome_c, brood.dome_r)
	brood.spawn_hook = _hatch
	brood.add_existing("worker", 0.55, 0)
	brood.add_existing("worker", 0.15, 1)
	var props := JobsProps.new()
	add_child(props)
	props.setup(js)
	add_child(cave.light)
	var water := FluidWaterView.new()
	add_child(water)
	water.setup(world, sim)
	var structs := FluidStructureView.new()
	add_child(structs)
	structs.setup(world, sim)
	var rain := FluidRainView.new()
	add_child(rain)
	rain.setup(world, weather)
	water_tools = FluidTools.new()
	water_tools.show_ui = false
	add_child(water_tools)
	water_tools.setup(world, sim, weather)
	water_tools.set_screen_margins(190.0, JobsBar.PANEL_H)
	water_tools.status_rect = Rect2(14, 196, 440, 70)   # nest-water chip, left of the DUG DEPTH panel
	# the scripted drivers (scripts/slice) still remove a seal with one tap; players confirm
	water_tools.single_tap_remove = Game.autoplay or OS.get_cmdline_user_args().has("--pacing-bot")
	fx = DigFx.new()
	add_child(fx)
	fx.setup(world)
	fx.shake_scale = 0.6
	# the player's own mandible: tap the dig face to strike it (dig piece)
	strike = DigStrike.new()
	add_child(strike)
	strike.setup(world, fx)
	strike.allow = func() -> bool:
		return not input.blocked and bar.armed_job == "" and (bar.tool == JobsDef.TOOL_DIG or bar.tool == JobsDef.TOOL_LOOK)
	strike.screen_ok = func(p: Vector2) -> bool:
		return p.y > 190.0 and p.y < 1280.0 - JobsBar.PANEL_H and p.x < hud.gauge_x - 14.0 and not hud.jump_hit(p) and not hud.panel_rect.has_point(p)
	strike.sealed = func(c: Vector2i) -> bool: return not cave.is_open and cave.contains(c)
	strike.on_strike = func(c: Vector2i) -> void:
		if not world.has_flag(c, WorldData.FLAG_DESIGNATED):
			js.designate_dig(c)   # the diggers follow up where you bit
	_mod = CanvasModulate.new()
	add_child(_mod)

	# --- camera
	cam = CameraRig.new()
	add_child(cam)
	var ts := float(Tiles.TILE_SIZE)
	cam.bounds = Rect2(0, -220, world.width * ts + 22.0, world.height * ts + 220 + JobsBar.PANEL_H / PLAY_ZOOM)   # +22: the rightmost columns can be panned out from under the depth gauge
	cam.set_zoom_level(PLAY_ZOOM)
	cam.position = Vector2(30.5 * ts, 27.0 * ts)
	cam.clamp_to_bounds()
	for arg in OS.get_cmdline_user_args():   # dev aid for screenshots: --cam-cell=30,10 [--cam-zoom=1.5]
		if arg.begins_with("--cam-cell="):
			var xy := arg.trim_prefix("--cam-cell=").split(",")
			cam.position = (Vector2(float(xy[0]), float(xy[1])) + Vector2(0.5, 0.5)) * ts
		elif arg.begins_with("--cam-zoom="):
			cam.set_zoom_level(float(arg.trim_prefix("--cam-zoom=")))
		elif arg.begins_with("--storm-at="):   # a full-strength storm after N seconds (look at the water)
			storm_clock = float(arg.trim_prefix("--storm-at="))
			_storms = 1
	cam.clamp_to_bounds()

	# --- UI
	hud = DepthHud.new()
	hud.panel_rect = Rect2(474, 190, 234, 130)
	hud.compact = true
	hud.gauge_x = 676.0
	hud.gauge_top = 336.0
	hud.gauge_bottom = 1280.0 - JobsBar.PANEL_H - 70.0
	hud.marks_top = 200.0
	hud.marks_bottom = 1280.0 - JobsBar.PANEL_H - 60.0
	hud.haul_tally = true    # "HAULED IN +n" tally every few seconds of hauling (the cash-in beat)
	hud.jump_button = true   # DIG FRONT: glides back to the live dig front whenever it is off screen
	add_child(hud)
	hud.setup(world, cam)
	econ.toast.position.y = 112.0   # toasts sit just under the DUG DEPTH panel
	var ui := CanvasLayer.new()
	ui.layer = 9
	add_child(ui)
	bar = JobsBar.new()
	ui.add_child(bar)
	bar.setup(js)
	bar.extras = [{"id": "menu", "name": "Menu", "color": Color("f2c544"), "badge": "", "pulse": false}]
	bar.extra_pressed.connect(func(_id: String) -> void: _toggle_menu())
	bar.mode_changed.connect(_on_tool_changed)
	jhud = JobsHud.new()
	ui.add_child(jhud)
	jhud.setup(js, bar, null)
	jhud.show_top = false
	jhud.show_toasts = false
	jhud.top_reserved = 200.0
	var labels_layer := CanvasLayer.new()
	labels_layer.layer = 5
	add_child(labels_layer)
	var labels := JobsLabels.new()
	labels_layer.add_child(labels)
	labels.setup(js, jhud)
	input = JobsInput.new()
	add_child(input)
	input.setup(js, bar, cam)
	input.hud = jhud
	jover.setup(js)
	jover.input = input
	js.toast.connect(func(text: String, kind: int) -> void:
		var cols := [Color("e8e2c8"), Color("ff8a6b"), Color("9be07e")]
		econ.toast.show_toast(text, "info" if kind == 0 else ("lock" if kind == 1 else "check"), cols[clampi(kind, 0, 2)], 2.2))

	var top_ui := CanvasLayer.new()
	top_ui.layer = 15
	add_child(top_ui)
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	top_ui.add_child(overlay)
	banner = BiomeBanner.new()
	banner.banner_rect = Rect2(16, 340, 688, 128)
	banner.legend_rect = Rect2(16, 340, 688, 128)
	top_ui.add_child(banner)
	menu = SliceMenu.new()
	menu.bottom = JobsBar.PANEL_H
	top_ui.add_child(menu)
	menu.chosen.connect(_on_menu)
	var sheets := CanvasLayer.new()
	sheets.layer = 20
	add_child(sheets)
	tree = EvolutionTree.new()
	sheets.add_child(tree)
	sheet = BroodSheet.new()
	sheets.add_child(sheet)
	sheet.caste_chosen.connect(_on_caste_chosen)
	sheet.denied.connect(func(msg: String, col: Color) -> void: econ.toast.show_toast(msg, "lock", col, 2.0, true))
	tree.closed.connect(func() -> void:
		if tree.last_unlocked != "":
			var id := tree.last_unlocked
			econ.toast.show_toast(("%s is active" if Castes.is_trait(id) else "%s can now be raised: Menu > Brood") % Castes.display_name(id), "up", Castes.info(Castes.caste_of(id))["accent"], 2.6, true))

	Game.event.connect(_on_event)
	Game.upgrade_bought.connect(_on_upgrade)
	world.tile_dug.connect(_on_dug)
	# opening orders: a few diggers and haulers, the rest idle; Mark tool armed for the first drag
	for i in 4:
		js.assign_nearest(JobsDef.DIG)
	for i in 3:
		js.assign_nearest(JobsDef.HAUL)
	bar.set_tool(JobsDef.TOOL_DIG)
	banner.show_biome(Biomes.all()[0], false)
	if Game.autoplay:
		var ap := SliceAutoplay.new()
		ap.name = "Autoplay"
		add_child(ap)
		ap.start(self)
	elif OS.get_cmdline_user_args().has("--pacing-bot"):
		var bot := SlicePacingBot.new()   # headless pacing probe: plays by hand, no cheats
		bot.name = "PacingBot"
		add_child(bot)
		bot.start(self)

# ------------------------------------------------------------------ hooks between pieces

## Brood chamber hatch -> a real ColonyAnt of that caste on the jobs roster (idle, ready for orders).
func _hatch(caste: String, cell: Vector2i) -> Ant:
	var a := colony.spawn(caste, cell)
	Castes.apply(a, caste)
	js.adopt(a)
	var nm := Castes.display_name(caste)
	if caste == "worker":
		econ.toast.show_toast("A new worker hatched", "up", Color("f0dcb0"), 1.6)
	else:
		econ.toast.show_toast("A %s hatched! Give it a job" % nm.to_lower(), "up", Castes.info(caste)["accent"], 2.6, true)
	return a

func _on_caste_chosen(id: String) -> void:
	if brood.queue(id):
		sheet.close()
		econ.toast.show_toast("The queen lays a %s egg" % Castes.display_name(id).to_lower(), "up", Castes.info(id)["accent"], 2.2, true)
		_frame_brood()
	else:
		econ.toast.show_toast("No free niche: wait for a hatch" if brood.free_slot() < 0 else "Not enough food for that egg", "lock", Color("ff8a70"), 2.0, true)

func _frame_brood() -> void:
	_cam_goal = brood.dome_c + Vector2(0, -18)
	_cam_goal_zoom = maxf(cam.zoom.x, 3.0)
	_cam_goal_t = 1.2

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"spawn_ants":   # economy's Brood Chamber upgrade: the queen lays that many worker eggs
			_pending_workers += int(data.get("count", 1))
			_frame_brood()
		"ant_lost":   # the queen replaces every lost ant, so a bad flood is a setback, not a slow bleed
			if js.ants.size() + _pending_workers + brood_pending() < maxi(_peak_roster, REPLACE_BELOW):
				_pending_workers += 1
				if _pending_workers == 1:
					econ.toast.show_toast("The queen lays eggs to replace lost workers", "info", Color("ffd27a"), 2.6)
		"storm_start":
			econ.toast.show_toast("Storm! Rain pours into the nest", "info", Color("8fd0ff"), 2.6, true)
		"storm_end":
			if sim.mass_underground() > 6.0:
				econ.toast.show_toast("Flooded! It only soaks away slowly: Menu > Water > Drain", "info", Color("8fd0ff"), 4.5, true)
			else:
				econ.toast.show_toast("The storm has passed", "check", Color("9be07e"), 2.0)
		"fluid_build":
			fx.sfx.play("clink", 1.2, -6.0)
			if str(data.get("tool", "")) == "seal" and _neck_sealed():
				econ.toast.show_toast("Nest mouth sealed!", "check", Color("9be07e"), 2.0, true)
			elif str(data.get("tool", "")) == "drain":
				econ.toast.show_toast("Drain built: it swallows water into its soak tank", "check", Color("8fd0ff"), 2.2)
		"fluid_removed":
			fx.sfx.play("crunch", 1.3, -8.0)
			econ.toast.show_toast("%s removed" % str(data.get("tool", "")).capitalize(), "info", Color("e8e2c8"), 1.6)

## Eggs and pupae already in the brood chamber (they will join the roster).
func brood_pending() -> int:
	return brood.items.size()

func _on_upgrade(id: String) -> void:
	if raid_clock < 0.0 and not id.begins_with("caste_") and not id.begins_with("trait_"):
		raid_clock = RAID_DELAY

func _on_dug(c: Vector2i, _old: int) -> void:
	# the first tile of the slate shelf that opens onto the hidden hollow is the breakthrough
	if not cave.is_open and cave.contains(c + Vector2i(0, 1)):
		cave.open(WorldData.cell_to_pos(c) + Vector2(0, 6))
	if Tiles.tier(_old) == 2 and c.y >= SliceWorld.DEEP_BAND + 1:
		econ.goal.finish_break(2)   # through the amber seam: that layer is broken open
	if not _goal_done and c.y >= SliceWorld.GOAL_ROW - 1:
		_goal_done = true
		_end_t = 0.0
		fx.sfx.play("fanfare", 0.9, 0.0)
		banner.visible = true
		banner.show_biome(Biomes.all()[1], false)
		_banner_t = 0.0

func _on_breakthrough(at: Vector2) -> void:
	fx.hitstop = maxf(fx.hitstop, 0.2)
	fx.punch(0.85, Vector2(0, 7))
	fx.quiet = 2.4
	fx.sfx.play("fanfare", 1.0, 0.0)
	fx.sfx.play("crunch", 0.55, 0.0)
	fx.clear_labels()
	_caption = ["BREAKTHROUGH!", "A sealed crystal cave lies open"]
	_caption_t = 0.0
	econ.toast.dismiss_prefix("")
	_cam_goal = cave.center() + Vector2(0, -8)
	_cam_goal_zoom = PLAY_ZOOM
	_cam_goal_t = 1.4
	hud.reach(cave.floor_row())
	js.unreachable.clear()
	econ.goal.finish_break(1)   # the shelf is broken open: the goal moves on to Mandibles II
	if _coach == 4:
		_coach = 5
		_coach_t = 0.0

func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _neck_sealed() -> bool:
	for x in range(SliceWorld.NECK_X.x, SliceWorld.NECK_X.y + 1):
		var any := false
		for y in range(SliceWorld.SURFACE, SliceWorld.NEST.y + 1):
			if world.get_tile(Vector2i(x, y)) == Tiles.BUILT_WALL:
				any = true
		if not any:
			return false
	return true

# ------------------------------------------------------------------ menu / tools

func _toggle_menu() -> void:
	if Economy.is_staging():
		return
	_refresh_menu_info()
	menu.toggle()

func _on_menu(id: String) -> void:
	match id:
		"shop":
			econ.lock_tip.hide_tip()
			econ.toast.dismiss_prefix("Need ")
			econ.shop.open()
		"evolve":
			var focus := "soldier"
			for c in Castes.ORDER:
				if Castes.ui_state(c) == "ready":
					focus = c
					break
			tree.open(focus)
		"brood":
			sheet.open()
		"water":
			bar.set_water_mode(true)

func _on_tool_changed() -> void:
	match bar.tool:
		"w_seal":
			water_tools.set_tool("seal")
		"w_drain":
			water_tools.set_tool("drain")
		"w_slope":
			water_tools.set_tool("slope", bar.slope_dir)
		_:
			water_tools.set_tool("")

func _refresh_menu_info() -> void:
	var info := {}
	var shop_sub := ""
	var n := EconUpgrades.affordable_count()
	if not EconUpgrades.is_maxed("mandibles") and EconUpgrades.can_buy("mandibles"):
		shop_sub = "%s ready!" % EconUpgrades.tier_name(Game.level("mandibles") + 1)
	elif n > 0:
		shop_sub = "%d upgrade%s ready" % [n, "" if n == 1 else "s"]
	else:
		shop_sub = "Mandibles, Jaws, Loads, Brood"
	info["shop"] = {"sub": shop_sub, "badge": n > 0}
	var ready_evo := ""
	for id in Castes.ORDER + Castes.TRAITS.keys():
		if Castes.ui_state(id) == "ready":
			ready_evo = id
			break
	var miss := Castes.shortfall(Castes.cost("soldier"))
	var evo_sub := "Soldier: %s more" % " ".join(miss.keys().map(func(k): return "%d %s" % [miss[k], k])) if not Castes.is_unlocked("soldier") and not miss.is_empty() else "Castes & traits"
	if ready_evo != "":
		evo_sub = "%s ready!" % Castes.display_name(ready_evo)
	info["evolve"] = {"sub": evo_sub, "badge": ready_evo != ""}
	var it := brood.tracked()
	var bsub := "Raise a new ant"
	if not it.is_empty():
		bsub = "Raising %s" % Castes.display_name(it["caste"]).to_lower()
	elif brood.free_slot() < 0:
		bsub = "All niches full"
	var raisable := false
	for c in Castes.ORDER:
		if c != "worker" and Castes.is_unlocked(c) and Game.can_afford(Castes.brood_cost(c)) and brood.free_slot() >= 0 and it.is_empty():
			raisable = true
	info["brood"] = {"sub": bsub, "badge": raisable}
	var wsub := "Seal, Drain, Slope"
	if weather.state != FluidWeather.State.CLEAR or (storm_clock > 0 and storm_clock < _warn_time()):
		wsub = "Storm! Seal the nest mouth" if not _neck_sealed() else "Nest mouth sealed"
	info["water"] = {"sub": wsub, "badge": weather.state != FluidWeather.State.CLEAR and not _neck_sealed()}
	menu.info = info
	var any := false
	for k in info:
		any = any or info[k].badge
	bar.extras[0].badge = "!" if any else ""
	bar.extras[0].pulse = (info["shop"].badge and EconUpgrades.can_buy("mandibles")) or info["water"].badge

# ------------------------------------------------------------------ per frame

func _physics_process(_dt: float) -> void:
	# hit-stop: a hard break freezes the colony for a few frames while the shake lands
	colony.set_process(fx.hitstop <= 0.0)

func _process(delta: float) -> void:
	time += delta
	cam.drag_enabled = false   # JobsInput owns one-finger panning (the economy/shop may re-enable it)
	input.blocked = menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open()
	_badge_t -= delta
	if _badge_t <= 0.0:
		_badge_t = 0.4
		_refresh_menu_info()
	_tick_brood_queue()
	_tick_weather(delta)
	_tick_flood_costs(delta)
	_tick_raids(delta)
	_tick_camera(delta)
	_tick_coach(delta)
	if _caption_t >= 0.0:
		_caption_t += delta
		if _caption_t > 2.6:
			_caption_t = -1.0
	if _end_t >= 0.0:
		_end_t += delta
	_banner_t += delta
	if _banner_t > 3.2 and banner.visible:
		banner.visible = false
	var base := Color(1, 1, 1).lerp(Color(0.78, 0.82, 0.9), weather.cloud)
	_mod.color = base.lerp(Color(1.15, 1.15, 1.25), weather.flash * 0.6)
	overlay.queue_redraw()

func _tick_brood_queue() -> void:
	_peak_roster = maxi(_peak_roster, js.ants.size() + brood_pending())
	if _pending_workers > 0 and brood.free_slot() >= 0:
		if brood.queue("worker", true, false):
			_pending_workers -= 1

func _tick_weather(delta: float) -> void:
	if Game.autoplay:
		return   # the scenario starts its own storm
	if weather.state != FluidWeather.State.CLEAR:
		return
	storm_clock -= delta
	if storm_clock <= _warn_time() and not _storm_warned:
		_storm_warned = true
		if not _neck_sealed():
			econ.toast.show_toast("Storm coming! Menu > Water > Seal the nest mouth", "info", Color("8fd0ff"), 4.0, true)
	if storm_clock <= 0.0:
		# The first storm is a short shower to teach sealing; later ones grow heavier.
		_storms += 1
		weather.max_rain_rate = 0.28 if _storms == 1 else 0.36
		var dur := 14.0 if _storms == 1 else Game.rng.randf_range(18.0, 26.0)
		weather.start_storm(dur, 6.0)
		storm_clock = Game.rng.randf_range(STORM_GAP.x, STORM_GAP.y)
		_storm_warned = false

## Seconds before a storm that it is announced (the first one early, so there is time to seal).
func _warn_time() -> float:
	return FIRST_WARN if _storms == 0 else STORM_WARN

## A flooded nest costs something until it is drained: food heaps standing in water spoil
## (sugar dissolves, fungus rots) a unit at a time. Ants flee, drown and stop work on their own.
func _tick_flood_costs(delta: float) -> void:
	_soak_t -= delta
	if _soak_t > 0.0:
		return
	_soak_t = SOAK_EVERY
	for res: String in ["sugar", "fungus"]:
		if Game.get_res(res) <= 0:
			continue
		var c := econ.storage.drop_cell(res)
		if sim.water_at(c) < 0.4:
			continue
		Game.add_res(res, -1)
		js.floater.emit("-1 %s (%s)" % [res, "dissolving" if res == "sugar" else "rotting"], WorldData.cell_to_pos(c) + Vector2(0, -10), Color("9fd4ff"), null)
		if not _soak_told:
			_soak_told = true
			econ.toast.show_toast("Water is spoiling the %s stores! Drain the gallery" % res, "lock", Color("ff9a7a"), 3.5, true)

func _tick_raids(delta: float) -> void:
	if raider != null and is_instance_valid(raider) and raider.state == JobsRaider.S.GONE:
		raider.queue_free()
		raider = null
	if raid_clock < 0.0 or raider != null:
		return
	raid_clock -= delta
	if raid_clock <= 0.0:
		spawn_raider()
		raid_clock = Game.rng.randf_range(RAID_GAP.x, RAID_GAP.y)

func spawn_raider(burrow := SliceWorld.BURROW) -> void:
	if raider != null and is_instance_valid(raider):
		return
	raider = JobsRaider.new()
	raider.name = "Raider"
	add_child(raider)
	move_child(raider, colony.get_index() + 1)
	raider.setup(js, burrow, js.depot)
	raider.emerge()
	econ.toast.show_toast("Raider beetle! Put ants on Guard", "lock", Color("ff8a8a"), 3.0, true)

## Short scripted camera moves (brood close-up, breakthrough). Any finger on the world cancels them.
func _tick_camera(delta: float) -> void:
	if _cam_goal.x < 0.0 or Economy.is_staging():
		return
	if input._touches.size() > 0:
		_cam_goal = Vector2(-1, -1)
		return
	_cam_goal_t -= delta
	var k := minf(delta * 3.0, 1.0)
	cam.position = cam.position.lerp(_cam_goal, k)
	cam.set_zoom_level(lerpf(cam.zoom.x, _cam_goal_zoom, k))
	cam.clamp_to_bounds()
	if _cam_goal_t <= 0.0:
		_cam_goal = Vector2(-1, -1)

# ------------------------------------------------------------------ opening hints

## A short opening: mark earth -> jobs -> haul -> buy Mandibles I -> break through. Each step waits for
## the player to do it (or times out) and points at the control to use.
func _tick_coach(delta: float) -> void:
	_coach_t += delta
	match _coach:
		0:
			if js.dig_marks.size() >= 4:
				_next_coach()
		1:
			if _coach_t > 7.0 or Game.get_res("dirt") > 0:
				_next_coach()
		2:
			if _coach_t > 10.0 and (js.count(JobsDef.IDLE) <= 2 or _coach_t > 16.0):
				_next_coach()
		3:
			if Game.level("mandibles") > 0:
				_next_coach()
		4:
			if cave.is_open:
				_next_coach()
		5:
			if _coach_t > 6.0:
				_next_coach()

func _next_coach() -> void:
	_coach += 1
	_coach_t = 0.0

func _coach_text() -> Array:   ## [text, target screen point or Vector2(-1,-1)]
	# rain beats every other hint: an unsealed nest mouth floods the colony
	var coming := weather.state == FluidWeather.State.CLEAR and storm_clock > 0.0 and storm_clock < _warn_time() and not Game.autoplay
	if (coming or weather.state != FluidWeather.State.CLEAR) and not _neck_sealed() and not Economy.is_staging():
		var head := "Storm in %ds!" % ceili(storm_clock) if coming else "Rain!"
		if bar.water_mode:
			if bar.tool == "w_seal":
				return ["%s Tap the nest mouth twice to seal it" % head, _cell_screen(Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE))]
			return ["%s Pick Seal" % head, bar.button_center("tool", "w_seal")]
		return ["%s Menu > Water > Seal the nest mouth" % head, bar.button_center("extra", "menu")]
	var ct := _coach_step()
	if ct[0] == "" and not Economy.is_staging():
		return [_bottleneck_hint(), Vector2(-1, -1)]
	return ct

## What is holding the colony back right now, in one line ("" when nothing is).
func _bottleneck_hint() -> String:
	var loose := js.unclaimed_pickups()
	var haul := js.count(JobsDef.HAUL)
	if loose >= maxi(24, haul * 4):
		if EconUpgrades.can_buy("loads"):
			return "%d loose: Bigger Loads is ready in Menu > Shop" % loose
		return "%d loose: add haulers (+ on Haul) or buy Bigger Loads" % loose
	var s := js.dig_summary()
	if s.stranded > 0 and s.face == 0:
		return "Marks out of reach: mark from a tunnel's end"
	var dig := js.count(JobsDef.DIG)
	if s.face > 0 and dig > s.face * JobsSystem.DIGGERS_PER_TILE + 2:
		return "Face full: mark a wider face, or move diggers to Haul"
	return ""

func _coach_step() -> Array:
	match _coach:
		0:
			return ["Mark earth to dig: drag down from the shaft's end", _cell_screen(Vector2i(SliceWorld.SHAFT_X, SliceWorld.SHAFT_END + 1))]
		1:
			return ["Diggers bite marked earth. Haulers carry it to the heaps", Vector2(-1, -1)]
		2:
			if js.count(JobsDef.IDLE) > 0:
				return ["Idle ants? Tap + on Dig or Haul to give them work", bar.button_center("plus", JobsDef.HAUL)]
			return ["", Vector2(-1, -1)]
		3:
			if EconUpgrades.can_buy("mandibles"):
				return ["Mandibles I is ready: tap Menu, then Shop", bar.button_center("extra", "menu")]
			if js.rejected.size() > 0 and _coach_t > 3.0:
				return ["Rock is too hard. Dig more earth: Mandibles I costs dirt & clay", Vector2(-1, -1)]
			return ["", Vector2(-1, -1)]
		4:
			if Economy.is_staging():
				return ["", Vector2(-1, -1)]
			return ["Now mark the slate shelf: something glitters below it", bar.button_center("tool", JobsDef.TOOL_DIG)]
		5:
			return ["Tap a glinting vein to mark all of it: Mandibles II needs ore", Vector2(-1, -1)]
	return ["", Vector2(-1, -1)]

# ------------------------------------------------------------------ overlay

func _draw_overlay() -> void:
	var c := overlay
	var w := c.size.x
	var hide_coach := menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open() or Economy.is_staging()
	var ct := _coach_text()
	var show_coach: bool = ct[0] != "" and not hide_coach and _caption_t < 0.0 and bar.armed_job == ""
	jhud.hint_override = ct[0] if show_coach else ""
	if show_coach:
		if _coach == 0 and ct[0].begins_with("Mark earth"):
			# ghost of the suggested stroke: from the starter shaft's end down to the slate shelf
			var a0 := _cell_screen(Vector2i(SliceWorld.SHAFT_X, SliceWorld.SHAFT_END + 1))
			var a1 := _cell_screen(Vector2i(SliceWorld.SHAFT_X, SliceWorld.BAND))
			var k := fmod(time * 0.8, 1.0)
			var y0 := a0.y
			while y0 < a1.y:
				c.draw_line(Vector2(a0.x, y0), Vector2(a0.x, minf(y0 + 10.0, a1.y)), Color(1, 0.85, 0.4, 0.7), 4.0)
				y0 += 20.0
			c.draw_circle(a0.lerp(a1, k), 16, Color(1, 1, 1, 0.25))
			c.draw_arc(a0.lerp(a1, k), 16, 0, TAU, 24, Color(1, 1, 1, 0.8), 3.0)
		var tgt: Vector2 = ct[1]
		if tgt.x > 0.0:
			var bob := sin(time * 6.0) * 6.0
			var tip := tgt + Vector2(0, -50 + bob)
			var col := Color(1, 0.85, 0.35, 0.95)
			c.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-16, -22), tip + Vector2(16, -22)]), col)
			c.draw_line(tip + Vector2(0, -20), tip + Vector2(0, -44), col, 7.0)
	if _caption_t >= 0.0:
		var t := _caption_t
		var a := minf(t * 6.0, 1.0) * clampf((2.6 - t) / 0.45, 0.0, 1.0)
		var sc := 1.0 + 0.6 * exp(-t * 9.0) * cos(t * 26.0)
		var y2 := 420.0
		c.draw_rect(Rect2(0, y2 - 70, w, 150), Color(0.05, 0.03, 0.02, 0.45 * a))
		EconDraw.text_c(c, Vector2(w * 0.5, y2 - 6), _caption[0], int(72 * sc), Color(1, 0.86, 0.38, a), 12, Color(0.18, 0.07, 0.0, a))
		EconDraw.text_c(c, Vector2(w * 0.5, y2 + 50), _caption[1], 30, Color(1, 0.96, 0.88, a), 6, Color(0, 0, 0, a))
	if _end_t >= 0.0 and _end_t < 7.0:
		var a2 := clampf(_end_t * 3.0, 0.0, 1.0) * clampf((7.0 - _end_t) / 0.6, 0.0, 1.0)
		var r2 := Rect2(40, 400, w - 80, 220)
		EconDraw.panel(c, r2, Color(0.08, 0.05, 0.04, 0.95 * a2), 24, Color(Biomes.all()[1].accent, a2), 4, 10)
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 66), "FIRST DEEP LAYER REACHED", 36, Color(1, 0.86, 0.5, a2), 6, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 116), "Rustvein Caverns: iron crusts every wall", 26, Color(1, 0.94, 0.86, a2), 4, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 160), "Dug %.1f m in %d:%02d" % [Strata.meters(hud.dig_depth()), int(time) / 60, int(time) % 60], 26, Color(0.75, 1, 0.65, a2), 4, Color(0, 0, 0, a2))
