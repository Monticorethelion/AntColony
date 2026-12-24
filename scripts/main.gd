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
const SUMP_RATE := 0.45            ## water mass per sim-second each body of tunnel water soaks away at its low point
const REPLACE_BELOW := 10           ## lost workers are re-laid while the roster is under this
const FIRST_STORM := 150.0          ## seconds of fair weather before the first storm (hand play)
const STORM_GAP := Vector2(150, 230)
const STORM_WARN := 20.0
const FIRST_WARN := 45.0            ## the first storm is announced early, with a nudge to seal the nest mouth
const SOAK_EVERY := 8.0             ## seconds between losses from a food heap standing in water
const CISTERN_CAP := 80.0           ## water one cistern (the Drain tool's tank) holds for its garden
const RAID_DELAY := 75.0            ## first raider this long after the first upgrade
const RAID_GAP := Vector2(140, 200)
const START_ANTS := 12
const START_RES := {"sugar": 8}
## Clean-screen HUD: one slim top bar (resources, then goal + dig depth), one message line under it,
## a slim depth gauge on the right edge, the compact tool/job panel at the bottom.
const BAR_H := 112.0               ## height of the top bar
const RES_H := 60.0                ## its resource row; the goal / depth row is the rest
var TOP_H := BAR_H                 ## where the world view starts: the top bar plus the camera cutout above it (_measure)
var safe_top := 0.0                ## height of the phone's camera cutout / status bar, in UI units
var view_size := Vector2(720, 1280)   ## the real screen in UI units: taller on tall phones, wider on open foldables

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
var nest_btn: DigNestButton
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
var _end_card := ["", "", Color.WHITE]   ## title, line, accent of the layer card (_end_t)
var _layer_i := 0                     ## next SliceWorld.LAYERS entry to reach
var pockets: SlicePockets             ## sealed pockets in every deep band (map builder)
var late: SliceLateGame               ## deep-game upgrades, milestones, arrival cards, the ending (late-game fixer)
var deep_glow: SliceDeepGlow          ## the deep biomes' own light (amber, sporelight fungi, lava)
var minimap: SliceMinimap
var deep: SliceDeep                   ## the deep world: bands generated on demand down to the core (deep world builder)
var _deep_t := 0.0
var _coach := 0
var _coach_t := 0.0
var _bounced := false      ## the player's jaws have rung off a gated layer
var _bounced_at := -99.0   ## when they last did
var _seal_nagged := false
var _banner_t := 0.0
var _badge_t := 0.0
# --- presentation: the colony stays visible where the player works
var crew: FrontCrew                  ## ants that follow the player's bore (scripts/ants/front_crew.gd)
var ore_hl: SliceOreHighlight
var calm: SliceDeepCalm
var _front := Vector2i(-1, -1)       ## the tile the player last bit: the live dig front
var _hands_off := 0.0                ## seconds since the player last touched the screen
var _drift_t := 0.0
var _depth_k := 0.0                  ## 0 near the surface .. 1 deep: calmer terrain, bolder ants
var _pres_t := 0.0
var _harm := {}                      ## what flood water is hurting right now ({} = nothing)
var _harm_said := ""
var _long_stroke := false            ## a long drag painted marks: maybe the player wanted to look around
var _harm_say_t := 0.0
var _seal_back := Vector2(-1, -1)    ## where the seal glide came from (glides back once sealed)
var deep_flood: FluidDeepFlood       ## the colony's sump response to a flooded dig front (deep water fixer)
var seal_status: FluidSealStatus     ## SEALED / OPEN tag on the nest mouth + the storm strip in the top bar
var _msg_line: MsgLine
var storms: FluidStorms              ## how hard each storm hits: roof seep, ants caught outside, the report (fixes)
var undo: SliceUndo                  ## takes the last stroke of dig marks back
var top_taps: TopBarTaps             ## resource names, and the way to the goal
var storm_prompt: SliceStormPrompt   ## first storm: the big one-tap "seal the nest mouth" card
var _prompt_hold := 0.0              ## s the first storm's clock has waited for the player at that card
var _bore_pits: Array[int] = []      ## sim pits the bore's bottom gets during the early storms (a sump)
var _sump_t := 0.0
var water: FluidWaterView            ## the water drawing (deep bands lift its palette: _tick_presence)
var water_play: FluidWaterPlay       ## cisterns + gardens (rain is food), lakes you choose to break into
var _rain_sugg := false              ## the rain-cistern ghost was offered for this pick of the Drain tool
var guide: SliceGuide                ## the Queen: short first-time tips (scripts/tutor)
var settings: SliceSettings          ## Menu > Settings: tips on/off, replay tips, game speed
var pause: SlicePause                ## the pause card (Back, Settings, app in the background)
const SHAKE := 0.6                   ## how much of the full screen shake the game uses
const DRIFT_AFTER := 7.0             ## hands-off seconds before the camera drifts to working ants
const CREW_SIZE := 5

func _ready() -> void:
	Game.reset()
	seed(4242)
	# game speed (Menu > Settings, default Relaxed); scripted runs keep full speed so their timings hold
	GameSettings.load_settings()
	GameSettings.frozen = false
	GameSettings.override_speed = 1.0 if (Game.autoplay or OS.get_cmdline_user_args().has("--pacing-bot")) else -1.0
	GameSettings.apply_speed()
	GameSettings.apply_sound()
	get_tree().paused = false
	get_tree().quit_on_go_back = false   # Android's Back closes what is open, then pauses (_go_back)
	_measure()
	WorldLabels.setup(self)   # the one alert lane: every world text label asks it before drawing
	Strata.BANDS = SliceWorld.BANDS.duplicate(true)
	EconGoal.shop_hint = "tap to open Shop"
	EconLockOverlay.skip_roots = true
	sw = SliceWorld.new()
	world = sw.build()
	Game.nest_cell = SliceWorld.NEST
	Game.setup_world(world)
	for arg in OS.get_cmdline_user_args():   # dev aid for looking at the deep bands: --dev-tier=5
		if arg.begins_with("--dev-tier="):
			Game.dig_tier = int(arg.trim_prefix("--dev-tier="))
	for k: String in START_RES:
		Game.add_res(k, START_RES[k])

	# --- water sim first (other systems query it)
	sim = FluidSim.new()
	sim.name = "FluidSim"
	add_child(sim)
	sim.setup(world)
	_fill_lakes()
	sim.scan_rows = SliceWorld.SHAFT_END + 3   # widened to the colony's deepest tunnel as it digs (_tick_deep)
	sim.time_scale = 1.4
	sim.rain_soak = 0.4      # open ground drinks most of the rain: a film runs to the openings, no sky-high sea
	sim.sump_rate = SUMP_RATE   # water that gets in stays until it runs to a low point and slowly soaks away there
	# the deep earth drinks: below the crystal cave a flood soaks away faster the deeper it stands
	# (and through every porous wall it wets), so a flooded bore drains in tens of seconds, not minutes
	sim.deep_seep_row = SliceWorld.CAVE_FLOOR
	sim.deep_seep_span = 30.0
	sim.wall_seep = 0.012
	sim.keep_tanks = true            # drains are cisterns: what they catch feeds the fungus gardens (FluidWaterPlay)
	sim.tank_cap = CISTERN_CAP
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
	terrain.evict_rows = 4                 # the deep world: chunks far above/below the view are freed
	terrain.sky.visible = false            # the weather sky replaces the fair-weather one
	terrain.designation.visible = false    # the jobs overlay draws marks (with claims/blocked detail)
	calm = SliceDeepCalm.new()             # deep down: buried ore washed toward the rock (ants read)
	add_child(calm)
	calm.setup(world)
	var decor := BiomeDecor.new()          # Rootweave's living root strands, plants on the surface
	add_child(decor)
	decor.setup(world)
	deep_glow = SliceDeepGlow.new()        # amber glow, bioluminescent fungi, lava light (additive, under the ants)
	add_child(deep_glow)
	late = SliceLateGame.new()             # lanterns, pumps, beacons (world) + arrival card / ending (UI)
	add_child(late)
	late.glow = deep_glow
	deep_glow.setup(world, late)
	cave = DigCaveBreach.new()
	add_child(cave)
	cave.setup(world, terrain, sw.hollow, sw.roof, sw.disguise)
	cave.opened.connect(_on_breakthrough)
	pockets = SlicePockets.new()           # sealed pockets in every deep band (same breakthrough look)
	pockets.name = "Pockets"
	add_child(pockets)
	pockets.setup(world, terrain, sw.pockets)
	pockets.opened.connect(_on_pocket)
	var ores := SliceOreHighlight.new()    # exposed ore veins pop out of the walls (rim + glow + nuggets)
	add_child(ores)
	ores.setup(world, terrain, cave)
	ores.pockets = pockets
	ore_hl = ores
	var wet := FluidWetView.new()
	add_child(wet)
	wet.setup(world, sim)
	econ = Economy.new()                   # hall + stockpile galleries, heaps, veil, HUD, shop
	add_child(econ)
	econ.reveal_at_reject = true
	econ.reveal_fallback = WorldData.cell_to_pos(Vector2i(SliceWorld.SHAFT_X, SliceWorld.BAND))
	econ.stage.end_on_new_ground = true
	econ.stage.home_at = _stage_home   # (fixes) the tour hands control back at the dig front, not on far new ground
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
	js.deep_depot = true      # economy: haulers drop at a stash by a deep dig front (credited on landing)
	js.self_running = true     # jobs: idle ants explore, forage and mine ore by the tunnels on their own; no per-ant tags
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
	storms = FluidStorms.new()   # storms with teeth: escalation, roof seep, ants caught outside, the report
	storms.name = "Storms"
	add_child(storms)
	storms.setup(world, sim, weather, js)
	storms.floater = func(t: String, p: Vector2, col: Color) -> void: js.floater.emit(t, p, col, null)
	storms.heaps = func() -> Dictionary:
		var h := {}
		for r: String in ["sugar", "fungus"]:
			if Game.get_res(r) > 0:
				h[r] = econ.storage.drop_cell(r)
		return h
	add_child(cave.light)
	add_child(pockets.lights)
	water = FluidWaterView.new()
	add_child(water)
	water.setup(world, sim)
	water.use_deep_palette()   # ground water: see-through skin, darkening fast with depth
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
	water_tools.cistern_mode = true          # Drain builds a cistern: it keeps the water (a shaft one catches rain)
	water_tools.build_cost = {"dirt": 6}
	# quiet floods: a small flood icon (under the message line) only while water hurts something
	# bottom-left, above the panel: out of the top stack (message line, arrival card) and off the surface
	# where raiders come in
	# (one row above the NEST / DIG FRONT buttons, so its "tap to drain" tag never runs under them)
	# (its place, status_rect: _layout)
	water_tools.harm = func() -> Dictionary: return _harm
	water_tools.tap_snap = _seal_snap   # a seal tap on the open "neck" lands on the nearest tunnel mouth (flow)
	water_tools.flood_focus.connect(func(c: Vector2i) -> void:
		if c.x >= 0:
			_glide_to(WorldData.cell_to_pos(c), PLAY_ZOOM, 1.4))
	# a flooded dig front: tapping the flood chip sends the diggers to cut a sump beside the bore
	deep_flood = FluidDeepFlood.new()
	add_child(deep_flood)
	deep_flood.setup(world, sim)
	deep_flood.blocked = func(c: Vector2i) -> bool: return (not cave.is_open and cave.contains(c)) or pockets.is_sealed(c) or (water_play != null and water_play.lake_wall(c))
	if js.planner != null:   # the colony's own sinking bore may break into plain dry caves, never sealed ones (flow)
		js.planner.blocked = deep_flood.blocked
	deep_flood.say = func(t: String) -> void: MsgLine.say(t, MsgLine.NORMAL, 3.0, UiColors.WATER, "storm")
	water_tools.flood_focus.connect(func(c: Vector2i) -> void:
		if str(_harm.get("tag", "")).begins_with("Rain on"):   # its answer in the hand (the line says where)
			bar.set_water_mode(true)
			bar.set_tool("w_drain")
		if str(_harm.get("tag", "")).begins_with("Dig flooded") and deep_flood.dig_sump(c):
			_harm = {}
			MsgLine.clear("Water stops the dig")
			MsgLine.say("Diggers cut a pit: the water drains into it", MsgLine.HIGH, 3.0, UiColors.WATER, "storm"))
	# the scripted drivers (scripts/slice) still remove a seal with one tap; players confirm
	water_tools.single_tap_remove = Game.autoplay or OS.get_cmdline_user_args().has("--pacing-bot")
	fx = DigFx.new()
	add_child(fx)
	fx.setup(world)
	fx.shake_scale = SHAKE if GameSettings.motion else 0.0
	# the player's own mandible: tap the dig face to strike it (dig piece)
	strike = DigStrike.new()
	add_child(strike)
	strike.setup(world, fx)
	strike.allow = func() -> bool:
		return not input.blocked and _tap_quiet <= 0.0 and (ThreatDirector.inst == null or ThreatDirector.inst._arm == "") and bar.armed_job == "" and (bar.tool == JobsDef.TOOL_DIG or bar.tool == JobsDef.TOOL_LOOK)
	strike.screen_ok = func(p: Vector2) -> bool:
		if bar.tool == JobsDef.TOOL_LOOK and _creature_at(p):
			return false   # Look is for looking: a tap on an ant or a raider inspects it instead of biting past it
		return p.y > TOP_H and not top_taps.more.has_point(p) and p.y < view_size.y - JobsBar.PANEL_H and p.x < hud.gauge_x - 14.0 and not hud.lock_hit(p) and not undo.hit(p) and not hud.jump_hit(p) and not hud.panel_rect.has_point(p) and not nest_btn.hit(p) and not (minimap != null and minimap.get_global_rect().grow(6).has_point(p)) and not water_tools.icon_rect().grow(6).has_point(p)
	strike.sealed = func(c: Vector2i) -> bool: return (not cave.is_open and cave.contains(c)) or pockets.is_sealed(c) or (water_play != null and water_play.lake_wall(c))
	strike.on_strike = func(c: Vector2i) -> void:
		if not world.has_flag(c, WorldData.FLAG_DESIGNATED):
			js.designate_dig(c)   # the diggers follow up where you bit
	strike.on_break = _widen          # the ants widen the bore behind your jaws (and haul its spoil)
	strike.suggest = _shaft_face      # the first "TAP TO BITE" ring sits on the starter shaft's floor
	strike.struck.connect(_follow_strike)
	strike.struck.connect(func(c: Vector2i, _b: bool, _p: bool) -> void:
		_set_front(c, true))
	strike.bounced.connect(func(_c: Vector2i) -> void:
		_bounced = true
		_bounced_at = time
		# the jaws rang off a gate: say what the next Mandibles lacks and where to get it
		if time - _bounce_said > 9.0 and not EconUpgrades.is_maxed("mandibles"):
			var miss := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
			if not miss.is_empty():
				_bounce_said = time
				_tick_need_spot()
				var r: String = _need_res if _need_res != "" else str(miss.keys()[0])
				# (the ring and the arrow rest between showings: only point at one that is there)
				var live := _need_hint_live()
				MsgLine.say("Too hard! Mandibles %s needs %d more %s: %s" % [EconDraw.roman(Game.level("mandibles") + 1), int(miss.get(r, 0)), r,
					"bite the ringed spot" if live and _need_spot.x >= 0 else ("follow the green arrow" if live and _need_far.x >= 0 else str(TopBarTaps.WHERE.get(r, "dig the side walls")))], MsgLine.HIGH, 3.5, UiColors.MINT, "info"))
	strike.struck.connect(_on_ghost_bite)
	strike.struck.connect(func(_c: Vector2i, _b: bool, perfect: bool) -> void:
		if perfect:
			GameSettings.buzz(25))
	# water to play with: cisterns + gardens, and lakes the player chooses to break into. Added after the
	# strike so its _input sees a touch first (it holds the first bite into a lake for a confirming tap)
	water_play = FluidWaterPlay.new()
	add_child(water_play)
	water_play.setup(world, sim, water_tools, sw.lakes)
	water_play.strike = strike
	water_play.weather = weather
	water_play.mouth_sealed = _neck_sealed
	water_play.front = func() -> Vector2i: return _front
	water_play.floater = func(t: String, p: Vector2, col: Color) -> void: js.floater.emit(t, p, col, null)
	water_play.on_breach = func(_c: Vector2i) -> void:
		fx.punch(0.7, Vector2(0, 5))
		fx.sfx.play("boom", 0.6, 0.0)
	_mod = CanvasModulate.new()
	add_child(_mod)

	# --- camera
	cam = CameraRig.new()
	add_child(cam)
	var ts := float(Tiles.TILE_SIZE)
	cam.bounds = Rect2(0, -220, world.width * ts + 22.0, world.height * ts + 220 + JobsBar.PANEL_H / PLAY_ZOOM)   # +22: the rightmost columns can be panned out from under the depth gauge
	cam.set_zoom_level(PLAY_ZOOM)
	cam.position = Vector2((SliceWorld.SHAFT_X + 0.5) * ts, 27.0 * ts)
	cam.clamp_to_bounds()
	for arg in OS.get_cmdline_user_args():   # dev aid for screenshots: --cam-cell=30,10 [--cam-zoom=1.5]
		if arg.begins_with("--cam-cell="):
			var xy := arg.trim_prefix("--cam-cell=").split(",")
			cam.position = (Vector2(float(xy[0]), float(xy[1])) + Vector2(0.5, 0.5)) * ts
		elif arg.begins_with("--cam-zoom="):
			cam.set_zoom_level(float(arg.trim_prefix("--cam-zoom=")))
		elif arg.begins_with("--first-storm="):   # dev aid: the FIRST (teaching) storm after N seconds
			storm_clock = float(arg.trim_prefix("--first-storm="))
		elif arg.begins_with("--storm-at="):   # a full-strength storm after N seconds (look at the water)
			storm_clock = float(arg.trim_prefix("--storm-at="))
			_storms = 1
	cam.clamp_to_bounds()

	# --- UI
	_setup_deep_ui()
	hud = DepthHud.new()
	hud.chip = true          # the dig depth is one line at the right end of the top bar's goal row
	hud.compact = true
	hud.gauge_w = 12.0       # slim strata gauge hugging the right edge
	hud.haul_tally = true    # "Hauled in +n" every few seconds of hauling (the cash-in beat), on the message line
	hud.tally_to = _say_tally
	hud.jump_button = true   # DIG FRONT: glides back to the live dig front whenever it is off screen
	hud.view_bottom = JobsBar.PANEL_H + 96.0
	add_child(hud)
	hud.setup(world, cam)
	var nest_layer := CanvasLayer.new()   # NEST: glide home whenever the nest is off screen (dig piece)
	nest_layer.layer = hud.layer
	add_child(nest_layer)
	nest_btn = DigNestButton.new()
	nest_layer.add_child(nest_btn)
	nest_btn.setup(cam, SliceWorld.NEST)
	hud.tag_avoid = func(r: Rect2) -> Rect2:   # band names stay clear of the NEST / DIG FRONT buttons and the padlocks
		if nest_btn.visible and nest_btn.rect.grow(4).intersects(r):
			return nest_btn.rect
		if hud._jump_shown and hud.jump_rect.grow(4).intersects(r):
			return hud.jump_rect
		var xf := get_viewport().get_canvas_transform()
		var br := 10.0 * xf.get_scale().x   # a padlock badge's radius on screen
		for c: Vector2i in EconLockOverlay.badges_shown:
			var p := xf * (Vector2(c) * Tiles.TILE_SIZE + Vector2(Tiles.TILE_SIZE * 0.5, 2.0))
			var b := Rect2(p - Vector2(br, br), Vector2(br, br) * 2.0)
			if b.intersects(r):
				return b
		return Rect2()
	econ.hud.bar_h = RES_H   # one top bar: resources, then the goal line + depth readout inside it
	econ.hud.under_h = BAR_H - RES_H
	econ.goal.compact = true
	var msg_layer := CanvasLayer.new()   # the one message line (every toast is forwarded to it)
	msg_layer.layer = 14
	add_child(msg_layer)
	var msg_line := MsgLine.new()
	_msg_line = msg_line
	msg_layer.add_child(msg_line)
	var ui := CanvasLayer.new()
	ui.layer = 9
	add_child(ui)
	bar = JobsBar.new()
	ui.add_child(bar)
	bar.setup(js)
	bar.extras = [{"id": "menu", "name": "Menu", "color": UiColors.GOLD, "badge": "", "pulse": false}]
	undo = SliceUndo.new()
	ui.add_child(undo)
	bar.mode_changed.connect(undo.put_away)
	var locks := StripTaps.new()
	locks.hud = hud
	ui.add_child(locks)
	top_taps = TopBarTaps.new()
	top_taps.bar = econ.hud
	top_taps.goal_tapped.connect(_on_goal_tap)
	ui.add_child(top_taps)
	bar.extra_pressed.connect(func(_id: String) -> void: _toggle_menu())
	bar.mode_changed.connect(_on_tool_changed)
	jhud = JobsHud.new()
	ui.add_child(jhud)
	jhud.setup(js, bar, null)
	jhud.show_top = false
	jhud.show_toasts = false
	jhud.show_hint = false      # hints speak on the one message line instead of a pill over the panel
	var labels_layer := CanvasLayer.new()
	labels_layer.layer = 5
	add_child(labels_layer)
	var labels := JobsLabels.new()
	labels_layer.add_child(labels)
	labels.setup(js, jhud)
	labels.show_bubbles = false   # no per-ant "mark earth to dig" tags: the message line says it once
	input = JobsInput.new()
	add_child(input)
	input.setup(js, bar, cam)
	input.hud = jhud
	input.rally_once = true       # the Rally tool puts itself away after a flag, or 8 s unused (flow)
	input.rally_timeout = 8.0
	input.can_undo.connect(undo.offer)
	input.stroke_marked.connect(func(c: Array[Vector2i]) -> void: _long_stroke = _long_stroke or c.size() > 12)
	jover.setup(js)
	jover.input = input
	js.toast.connect(func(text: String, kind: int) -> void:
		var cols := [UiColors.CREAM, UiColors.BAD, UiColors.GOOD]
		econ.toast.show_toast(text, "info" if kind == 0 else ("lock" if kind == 1 else "check"), cols[clampi(kind, 0, 2)], 2.2))

	var top_ui := CanvasLayer.new()
	top_ui.layer = 15
	add_child(top_ui)
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	top_ui.add_child(overlay)
	seal_status = FluidSealStatus.new()   # is the nest mouth sealed? on the mouth, and in the top bar in storms
	seal_status.mouth = Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE - 1)
	seal_status.slim = true
	seal_status.sealed = _neck_sealed
	seal_status.storm_in = func() -> float:
		if weather.state != FluidWeather.State.CLEAR:
			return 0.0
		return storm_clock if storm_clock > 0.0 and storm_clock < _warn_time() and not Game.autoplay else -1.0
	seal_status.leak = _sky_leak
	seal_status.catching = func() -> String: return water_play.fill_text() if water_play.catching() else ""
	seal_status.on_seal = func() -> void:
		if not menu.is_open() and not Economy.is_staging():
			bar.set_water_mode(true)   # Seal is picked: the seal glide takes the player to the mouth
			var lk := _sky_leak()
			if _neck_sealed() and lk.x >= 0:
				_glide_to(WorldData.cell_to_pos(lk + Vector2i(0, 1)), PLAY_ZOOM, 1.2)
	seal_status.suppress = func() -> bool: return Economy.is_staging() or _caption_t >= 0.0 or (_end_t >= 0.0 and _end_t < 7.0) or econ.shop.is_open() or tree.is_shown() or sheet.visible
	seal_status.badge_off = func() -> bool:   # the mouth's OPEN / SEALED tag is a world label too
		if bar.is_water_tool():
			return true
		var mp := get_viewport().get_canvas_transform() * (WorldData.cell_to_pos(seal_status.mouth) + Vector2(0, -Tiles.TILE_SIZE * 0.6))
		if mp.y < -60.0 or mp.y > view_size.y + 60.0:
			return true
		return not WorldLabels.ask("mouth", WorldLabels.HINT, WorldLabels.fit(Rect2(mp.x - 90.0, mp.y - 44.0, 180.0, 40.0)))
	top_ui.add_child(seal_status)
	storm_prompt = SliceStormPrompt.new()   # the teaching storm: one big "seal the nest mouth" button
	storm_prompt.bottom = JobsBar.PANEL_H + 90.0
	storm_prompt.storm_in = seal_status.storm_in
	storm_prompt.wanted = func() -> bool:
		if guide != null and (guide.showing() or guide.pending("storm")):
			return false   # the Queen explains the storm first, then the one-tap card
		if Game.autoplay or _neck_sealed() or menu.is_open() or Economy.is_staging() or econ.shop.is_open():
			return false
		if ThreatDirector.inst != null and ThreatDirector.inst.is_busy():
			return false
		if _storm_far():   # deep down the surface storm is a slim strip in the top bar, not a card
			return false
		var si: float = seal_status.storm_in.call()
		return (_storms == 0 and si > 0.0) or (_storms == 1 and weather.state != FluidWeather.State.CLEAR)
	storm_prompt.on_seal = _one_tap_seal
	top_ui.add_child(storm_prompt)
	banner = BiomeBanner.new()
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
	sheet.brood = brood   # (it says "niches full" itself and counts the eggs already laid)
	sheet.caste_chosen.connect(_on_caste_chosen)
	sheet.evolve_asked.connect(func(id: String) -> void: tree.open(id))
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
	banner.visible = false   # no big card at the start: the world and the first hint get the screen
	# big moments own the screen: the message line waits while any of these is up
	MsgLine.add_hold(Economy.is_staging)
	MsgLine.add_hold(econ.reveal_card.showing)
	MsgLine.add_hold(banner.is_big)
	MsgLine.add_hold(func() -> bool: return _caption_t >= 0.0 or (_end_t >= 0.0 and _end_t < 7.0))
	late.setup(self)
	deep = SliceDeep.attach(self)   # the deep world below the Cinder Mantle: streamed bands down to the core
	MsgLine.add_hold(late.card_showing)   # one thing at a time: the line waits while a layer card is up
	ThreatDirector.attach(self)   # every band's own threat, its card, the threat chip and Menu > Build (scripts/threats)
	MsgLine.say("Rootweave Loam: sugar, fungus and root fiber", MsgLine.LOW, 2.6, Biomes.all()[0].accent, "fungus")
	_setup_guide()
	_layout()
	get_viewport().size_changed.connect(_layout)   # a foldable opening or closing, a resized window
	# any finger on the screen counts as the player at the controls (the idle camera drift waits)
	get_window().window_input.connect(func(e: InputEvent) -> void:
		if e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton:
			_hands_off = 0.0)
	var guard := TapGuard.new()   # last child: its _unhandled_input runs before JobsInput / FluidTools see a touch
	guard.name = "TapGuard"
	guard.m = self
	add_child(guard)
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

const MIN_VIEW_H := 900.0   ## the least height, in UI units, that every sheet still fits in

const DP := 0.571           ## dp in one UI unit on a 411 dp phone: 84 units are 48 dp, 21 units 12 sp
const MIN_VIEW_W := 576.0   ## ... and the least width

## The UI is drawn for 720 x 1280. In a short window (split screen, a pop-up window) fitting all of that
## would halve the buttons, and on a narrow phone it makes them a little small, so there it is drawn larger
## and shows less of the world instead.
static func screen_scale(win: Vector2, dpi: float) -> float:
	var px := minf(win.x / 720.0, win.y / 1280.0)   # screen pixels in one UI unit
	if px <= 0.0 or dpi <= 0.0:
		return GameSettings.zoom()
	var dp := px * 160.0 / dpi
	var most := win.x / (px * MIN_VIEW_W)
	var grow := clampf(DP / dp, 1.0, maxf(1.0, minf(most, win.y / (px * MIN_VIEW_H))))
	# (the largest text is drawn bigger still, as long as a page of the least width fits)
	return maxf(grow, minf(grow * GameSettings.zoom(), maxf(GameSettings.zoom(), most)))

func _dpi() -> float:
	for arg in OS.get_cmdline_user_args():   # dev aid: --dpi=420 pretends the window is on such a phone
		if arg.begins_with("--dpi="):
			return float(arg.trim_prefix("--dpi="))
	return float(DisplayServer.screen_get_dpi()) if OS.has_feature("mobile") else 96.0

## The real screen: how big it is in UI units and how much of its top the camera cutout takes.
func _measure() -> void:
	var grow := screen_scale(DisplayServer.window_get_size(), _dpi())
	if not is_equal_approx(get_window().content_scale_factor, grow):
		get_window().content_scale_factor = grow
	view_size = get_viewport().get_visible_rect().size
	safe_top = 0.0
	var safe_bottom := 0.0
	if OS.has_feature("mobile"):   # (on a PC the "safe area" is the desktop without its taskbar)
		var win := DisplayServer.window_get_size()
		if win.x > 0:
			var safe := DisplayServer.get_display_safe_area()
			safe_top = safe.position.y * view_size.x / float(win.x)
			safe_bottom = (win.y - safe.end.y) * view_size.x / float(win.x)
	for arg in OS.get_cmdline_user_args():   # dev aid: --safe-top=60 --safe-bottom=40 pretend there are cutouts
		if arg.begins_with("--safe-top="):
			safe_top = float(arg.trim_prefix("--safe-top="))
		elif arg.begins_with("--safe-bottom="):
			safe_bottom = float(arg.trim_prefix("--safe-bottom="))
	safe_top = clampf(safe_top, 0.0, 140.0)
	TOP_H = BAR_H + safe_top
	JobsBar.inset = clampf(safe_bottom, 0.0, 100.0)
	JobsBar.use_compact()   # clean screen: slim bottom panel (the layout reads JobsBar.PANEL_H)

static func minimap_left(w: float) -> float:
	return w - SliceMinimap.SIZE.x - 14.0

## Every fixed piece of UI takes its place from the real screen here: at the start, and again whenever
## the screen changes shape.
func _layout() -> void:
	_cover(Cover.NONE)   # (a picture of the world taken in the old shape no longer fits)
	_measure()
	var w := view_size.x
	var floor_y := view_size.y - JobsBar.PANEL_H   # top of the bottom panel
	bar.offset_top = -JobsBar.PANEL_H
	late.top_h = TOP_H
	# the top bar: resources, then the goal line with the dig depth at its right end
	var row_y := safe_top + RES_H
	econ.hud.top = safe_top
	econ.goal.row = Rect2(0, row_y, w - 180.0, BAR_H - RES_H)
	econ.reveal_card.y = TOP_H + 8.0
	top_taps.position = Vector2.ZERO
	top_taps.size = Vector2(w, TOP_H)
	top_taps.more = Rect2(0, TOP_H, minimap_left(w) - 8.0, 32.0)
	top_taps.split_y = row_y
	undo.position = Vector2(12.0, floor_y - SliceUndo.H - 12.0)
	hud.panel_rect = Rect2(w - 174.0, row_y, 170, BAR_H - RES_H)
	# the corner minimap owns the top-right: the message line centres left of it, the depth gauge starts under it
	minimap.position = Vector2(minimap_left(w), TOP_H + 12.0)
	_msg_line.right_reserve = w - minimap.position.x + 6.0
	_msg_line.y = TOP_H + 34.0
	seal_status.strip_rect = Rect2(0, TOP_H, w - SliceMinimap.SIZE.x - 22.0, 34)   # a slim line under the top bar: the goal row stays readable
	seal_status.view_top = TOP_H + 110.0   # the mouth tag never sits on the storm strip / message line
	seal_status.view_bottom = floor_y
	banner.banner_rect = Rect2((w - 688.0) * 0.5, TOP_H + 8.0, 688, 128)   # under the top bar; the message line waits
	banner.legend_rect = banner.banner_rect
	jhud.top_reserved = TOP_H + 64.0
	# the right edge
	hud.gauge_x = w - 18.0
	hud.gauge_top = minimap.position.y + minimap.size.y + 16.0
	hud.gauge_bottom = floor_y - 14.0
	hud.marks_top = TOP_H + 8.0
	hud.marks_bottom = floor_y - 10.0
	hud.view_top = TOP_H + 20.0
	# over the bottom panel: NEST and DIG FRONT on the right, the flood chip on the left one row up
	hud.jump_rect = Rect2(w - 238.0, floor_y - 96.0, 196, 84)
	nest_btn.rect = Rect2(hud.jump_rect.position - Vector2(hud.jump_rect.size.x + 12, 0), hud.jump_rect.size)
	water_tools.set_screen_margins(TOP_H, JobsBar.PANEL_H)
	water_tools.status_rect = Rect2(12, floor_y - 170.0, 64, 64)
	water_play.top_y = TOP_H
	water_play.bottom_y = floor_y
	strike.hint_top = TOP_H + 88.0
	strike.hint_bottom = floor_y - 72.0
	tree.top = safe_top
	settings.top = TOP_H
	econ.shop.top = TOP_H
	strike.hold_rect = Rect2(24, TOP_H + 40.0, w - 70.0, floor_y - TOP_H - 100.0)   # the held view never moves (_tick_pin)

## The part of the view where something is comfortably in sight (no need to fly the camera to it).
func _calm_rect() -> Rect2:
	return Rect2(40, TOP_H + 120.0, view_size.x - 100.0, view_size.y - JobsBar.PANEL_H - TOP_H - 260.0)

## The Queen's tips (scripts/tutor/guide_tips.gd) and the Settings sheet. Tips wait while anything
## bigger owns the screen; scripted runs (autoplay, pacing bot) never see them.
func _setup_guide() -> void:
	var gl := CanvasLayer.new()
	gl.layer = 18
	add_child(gl)
	guide = SliceGuide.new()
	guide.bottom = JobsBar.PANEL_H
	gl.add_child(guide)
	var scripted := Game.autoplay or OS.get_cmdline_user_args().has("--pacing-bot")
	guide.can_show = func() -> bool:
		if scripted or menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open() or settings.is_open():
			return false
		if Economy.is_staging() or econ.reveal_card.showing() or banner.is_big() or late.card_showing():
			return false
		if _caption_t >= 0.0 or (_end_t >= 0.0 and _end_t < 7.0):
			return false
		if ThreatDirector.inst != null and ThreatDirector.inst.is_busy():
			return false
		return input._touches.is_empty()   # never mid-gesture (a held bite or a drag)
	guide.on_hide = func() -> void: quiet_taps(0.3)
	GuideTips.install(guide, self)
	MsgLine.add_hold(guide.showing)
	WorldLabels.modal_checks.append(guide.showing)
	MsgLine.hush_while(js.raid_on)
	var sl := CanvasLayer.new()
	sl.layer = 21
	add_child(sl)
	settings = SliceSettings.new()
	sl.add_child(settings)
	settings.help = SliceHelp.new()
	settings.help.guide = guide
	sl.add_child(settings.help)
	settings.help.threat_asked.connect(func(t: BandThreat) -> void:
		pause.resume()
		settings.close()
		ThreatDirector.inst.show_card(t))
	WorldLabels.modal_checks.append(settings.is_open)
	MsgLine.add_hold(settings.is_open)
	var pl := CanvasLayer.new()
	pl.layer = 30
	add_child(pl)
	pause = SlicePause.new()
	pause.m = self
	pl.add_child(pause)
	pause.opened.connect(_let_go)
	settings.text_resized.connect(_layout)
	settings.closed.connect(pause.come_back)
	settings.process_mode = Node.PROCESS_MODE_ALWAYS
	settings.help.process_mode = Node.PROCESS_MODE_ALWAYS
	pause.page_asked.connect(func(id: String) -> void:
		pause.step_aside()
		settings.open()
		if id == "help":
			settings.help.top = settings.top
			settings.help.open()
			settings.help.alone = true)
	settings.help.left.connect(settings.close)
	bar.busy = func() -> bool: return input.blocked or pause.is_open() or pause.aside or ThreatDirector.inst.card_showing() or ThreatDirector.inst._sheet

## Every finger lifts, as far as the game knows: the pause card swallows the real releases.
## Every part that remembers a finger from one event to the next belongs in here.
func _let_go() -> void:
	strike._own = -1
	input._touches.clear()
	input._end_stroke()   # (what it drew stays, with its Undo)
	cam._touches.clear()
	cam._pinch_start = 0.0
	bar._hold = {}
	minimap._held = false
	menu._swallow.clear()
	guide._swallow.clear()
	settings._swallow.clear()
	storm_prompt._down = -1
	water_play._eat = -1
	water_tools._press_index = -1
	water_tools._hold_t = -1.0
	econ._tap_ok = false
	if econ.stage != null:
		econ.stage._eat.clear()
		econ.stage._eat_mouse = false
	var td := ThreatDirector.inst
	if td != null:
		td._swallow.clear()
		td._card_press.clear()
		td._touch = -1
	var posts := get_node_or_null("ShieldPosts") as ShieldPosts   # (there once a Shield Head has hatched)
	if posts != null:
		posts._track = {}
	var guard := get_node_or_null("TapGuard") as TapGuard
	if guard != null:
		guard._held = -1
		guard._eat.clear()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_go_back()
		NOTIFICATION_APPLICATION_PAUSED:   # a call, the home button: come back to a colony that waited
			if pause != null and not Game.autoplay:
				if settings.help.visible:   # (else they lie under the pause card, and Resume leaves them over the game)
					settings.close()
				settings.close()
				pause.open()
		NOTIFICATION_APPLICATION_RESUMED:   # the phone's text size or animations may have changed meanwhile
			if settings != null and GameSettings.follow_phone():
				settings.text_resized.emit()

## Android's Back: closes the topmost thing that is open; with nothing open it pauses (and there, resumes).
func _go_back() -> void:
	if pause == null:
		return
	var td := ThreatDirector.inst
	var posts := get_node_or_null("ShieldPosts") as ShieldPosts   # (there once a Shield Head has hatched)
	if pause.is_open():
		pause.resume()
	elif guide.showing():
		guide.dismiss()
	elif settings.is_open():
		settings.close()
	elif sheet.visible:
		sheet.close()
	elif tree.is_shown():
		tree.close()
	elif econ.shop.is_open():
		econ.shop.close()
	elif menu.is_open():
		menu.close()
	elif td != null and td.go_back():
		pass
	elif posts != null and posts.placing != null:
		posts.cancel_placing()
	elif bar.armed_job != "" or bar.is_water_tool():
		bar.set_water_mode(false)
	elif js.selected != null:
		js.select(null)
	else:
		pause.open()

## Is there an ant or a raider right under this screen point?
func _creature_at(p: Vector2) -> bool:
	var wp := get_viewport().get_canvas_transform().affine_inverse() * p
	return js.ant_near(wp, 34.0 / cam.zoom.x) != null or js.raider_near_pos(wp, 60.0 / cam.zoom.x) != null

# ------------------------------------------------------------------ hooks between pieces

## Brood chamber hatch -> a real ColonyAnt of that caste on the jobs roster (idle, ready for orders).
func _hatch(caste: String, cell: Vector2i) -> Ant:
	var a := colony.spawn(caste, cell)
	Castes.apply(a, caste)
	js.adopt(a)
	var nm := Castes.display_name(caste)
	if caste == "worker":
		MsgLine.say("A new worker hatched", MsgLine.LOW, 1.6, UiColors.CREAM, "up")
	else:
		var bred: String = JobsSystem.CASTE_JOB.get(caste, "")
		econ.toast.show_toast(("A %s hatched and joins the %s crew" % [nm.to_lower(), JobsDef.NAME[bred].to_lower()]) if bred != "" else ("A %s hatched! Give it a job" % nm.to_lower()), "up", Castes.info(caste)["accent"], 2.6, true)
	return a

func _on_caste_chosen(id: String) -> void:
	if brood.queue(id):
		undo.offer("%s egg" % Castes.display_name(id), brood.take_back.bind(brood.items.back()))
		sheet.close()
		MsgLine.clear(Castes.display_name(id) + " can now be raised")   # done: that news is stale
		econ.toast.show_toast("The queen lays a %s egg" % Castes.display_name(id).to_lower(), "up", Castes.info(id)["accent"], 2.2, true)
		_frame_brood()
	else:
		econ.toast.show_toast("No free niche: wait for a hatch" if brood.free_slot() < 0 else "Not enough food for that egg", "lock", UiColors.BAD, 2.0, true)

func _frame_brood() -> void:
	# flow: only a short look when the brood is already near the view; a far trip up to the nest would
	# park the camera away from the dig front (the message line says the egg was laid)
	if absf(brood.dome_c.y - cam.position.y) > 18.0 * Tiles.TILE_SIZE:
		return
	_cam_goal = brood.dome_c + Vector2(0, -18)
	_cam_goal_zoom = maxf(cam.zoom.x, 3.0)
	_cam_goal_t = 1.2
	_return_t = maxf(_return_t, 2.8)   # a look at the egg, then back to the dig front (flow)

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"spawn_ants":   # economy's Brood Chamber upgrade: the queen lays that many worker eggs
			_pending_workers += int(data.get("count", 1))
			_frame_brood()
		"ant_lost":   # the queen replaces every lost ant, so a bad flood is a setback, not a slow bleed
			if js.ants.size() + _pending_workers + brood_pending() < maxi(_peak_roster, REPLACE_BELOW):
				_pending_workers += 1
				if _pending_workers == 1:
					econ.toast.show_toast("The queen lays eggs to replace lost workers", "info", UiColors.HONEY, 2.6)
		"storm_start":
			storms.begin(maxi(_storms, 1))
			claim_major(float(data.get("duration", 20.0)) + 6.0)
			water_play.storm_started()
			if water_play.catching() and not _neck_sealed():
				MsgLine.say("Storm! Rain runs down into your cistern: food for the garden", MsgLine.HIGH, 2.8, UiColors.WATER, "storm")
			else:
				MsgLine.say("Storm! Rain pours into the nest", MsgLine.ALARM, 2.6, UiColors.WATER, "storm")
		"storm_end":
			var caught := water_play.storm_caught()
			if caught >= 2.0:   # rain is income: say what this storm brought in
				MsgLine.say("The storm filled your cisterns: +%d water (about %d sugar)" % [roundi(caught), roundi(caught / FluidWaterPlay.PER_SUGAR)], MsgLine.HIGH, 3.5, UiColors.GAIN, "sugar")
			_storm_report(caught)
		"fluid_build":
			fx.sfx.play("clink", 1.2, -6.0)
			if str(data.get("tool", "")) == "seal" and _neck_sealed():
				MsgLine.clear("Storm coming!")   # (no longer true: it asked for the seal)
				econ.toast.show_toast("Nest mouth sealed!" + (" Back to the dig" if _seal_back.x >= 0.0 else ""), "check", UiColors.GOOD, 2.0, true)
				if _seal_back.x >= 0.0:   # the seal glide took the player up here: take them back down
					var back := _seal_back
					_seal_back = Vector2(-1, -1)
					get_tree().create_timer(1.0).timeout.connect(func() -> void:
						if _cam_goal.x < 0.0 and input._touches.is_empty():
							bar.set_water_mode(false)
							bar.set_tool(JobsDef.TOOL_DIG)
							quiet_taps(0.6)   # a second tap on the seal / cistern must not become a bite
							_glide_to(back, cam.zoom.x, 1.6))
			elif str(data.get("tool", "")) == "drain":
				econ.toast.show_toast("Cistern built: water it catches feeds a garden (sugar)", "check", UiColors.WATER, 2.4)
				if _seal_back.x >= 0.0:   # the cistern glide took the player up here: take them back down
					var back2 := _seal_back
					_seal_back = Vector2(-1, -1)
					get_tree().create_timer(1.2).timeout.connect(func() -> void:
						if _cam_goal.x < 0.0 and input._touches.is_empty():
							bar.set_water_mode(false)
							bar.set_tool(JobsDef.TOOL_DIG)
							quiet_taps(0.6)   # a second tap on the seal / cistern must not become a bite
							_glide_to(back2, cam.zoom.x, 1.6))
		"fluid_removed":
			fx.sfx.play("crunch", 1.3, -8.0)
			econ.toast.show_toast("%s removed" % str(data.get("tool", "")).capitalize(), "info", UiColors.CREAM, 1.6)

## The storm is over: what it cost, or (a prepared colony) the dry-colony moment with what it earned.
func _storm_report(caught: float) -> void:
	var r := storms.report()
	if r.dry and int(r.n) >= 2 and not Game.autoplay:
		_caption = ["STAYED DRY!", "Nothing spoiled" + ("  -  cisterns +%d water" % roundi(caught) if caught >= 2.0 else "")]
		_caption_t = 0.0
		fx.sfx.play("fanfare", 1.15, -4.0)
		var bonus := 2 + int(r.n)   # a dry store draws foragers' finds in: a small reward for being ready
		Game.add_res("sugar", bonus)
		js.floater.emit("+%d sugar: dry stores" % bonus, WorldData.cell_to_pos(econ.storage.drop_cell("sugar")) + Vector2(0, -14), UiColors.GAIN, null)
	elif int(r.food) > 0 or int(r.ants) > 0:
		var parts: Array[String] = []
		if int(r.food) > 0:
			parts.append("%d food spoiled" % int(r.food))
		if int(r.ants) > 0:
			parts.append("%d ant%s swept away" % [int(r.ants), "" if int(r.ants) == 1 else "s"])
		MsgLine.say("Storm %d cost: %s. Cisterns and slopes in the galleries keep it out" % [int(r.n), ", ".join(parts)], MsgLine.HIGH, 4.5, UiColors.PEACH, "storm")
	elif _harm.is_empty() and caught < 2.0:
		econ.toast.show_toast("The storm has passed", "check", UiColors.GOOD, 2.0)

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
	_deep_dug(c, _old)
	if _front.x < 0 or c.y >= _front.y:
		_set_front(c, false)   # the deepest tunnel counts as the front unless the player is biting

func _on_breakthrough(at: Vector2) -> void:
	fx.hitstop = maxf(fx.hitstop, 0.2)
	fx.punch(0.85, Vector2(0, 7))
	GameSettings.buzz(60)
	fx.quiet = 2.4
	fx.sfx.play("fanfare", 1.0, 0.0)
	fx.sfx.play("crunch", 0.55, 0.0)
	fx.clear_labels()
	_caption = ["BREAKTHROUGH!", "A sealed crystal cave lies open"]
	_caption_t = 0.0
	MsgLine.clear()   # the breakthrough owns the screen (the line holds while the caption is up)
	if absf(cave.center().y - cam.position.y) < 60.0 * Tiles.TILE_SIZE:   # (deep pacing) a far-off breach (dev bore) never yanks the camera up
		_cam_goal = cave.center() + Vector2(0, -8)
		_cam_goal_zoom = PLAY_ZOOM
		_cam_goal_t = 1.4
	hud.reach(cave.floor_row())
	js.unreachable.clear()
	econ.goal.finish_break(1)   # the shelf is broken open: the goal moves on to Mandibles II
	if _coach == COACH_SHELF:
		_coach = COACH_ORE
		_coach_t = 0.0

## The dig piece's "hauled in" tally, as one quiet line on the message line.
func _say_tally(t: Dictionary) -> void:
	var parts: Array[String] = []
	var top := ""
	for k: String in t:
		parts.append("+%d %s" % [int(t[k]), str(EconIcons.LABEL.get(k, k)).to_lower()])
		if top == "" or int(t[k]) > int(t[top]):
			top = k
	if top != "":
		MsgLine.say("Hauled in " + ",  ".join(parts), MsgLine.LOW, 2.2, UiColors.GOOD, top)

func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

## Spoil left behind: once the dig-front stash moves down, loose loads lying far up the old route are
## never the nearest job for a hauler again, so they pile up (the pacing bot saw 80-120 loose, most of
## them > 30 rows from the stash and over a minute old). The nest's own carriers bring those home,
## slowly (one load every BACKHAUL_EVERY s, only while the backlog is real), credited like a delivery.
const BACKHAUL_EVERY := 1.2
const BACKHAUL_AGE := 50.0
const BACKHAUL_FAR := 30.0
var _backhaul_t := 0.0

func _tick_backhaul(delta: float) -> void:
	_backhaul_t -= delta
	if _backhaul_t > 0.0 or js.stash == JobsSystem.NO_CELL:
		return
	_backhaul_t = BACKHAUL_EVERY
	if js.unclaimed_pickups() < 24:
		return
	var best: Dictionary = {}
	var bt := INF
	for it in Game.pickups.items:
		if it.claimed or it.get("surplus", false):
			continue
		var born := float(it.get("born", js.time))
		if js.time - born < BACKHAUL_AGE or Vector2(it.cell - js.stash).length() < BACKHAUL_FAR:
			continue
		if born < bt:
			bt = born
			best = it
	if best.is_empty():
		return
	Game.pickups.take(best)
	Game.add_res(str(best.res), int(best.amount))

## The player works far below the surface (the storm's card would only interrupt; the strip says it).
func _storm_far() -> bool:
	var f := _flow_front()
	var cy := WorldData.pos_to_cell(cam.position).y
	return (f.x >= 0 and f.y > SliceWorld.SURFACE + 40) or cy > SliceWorld.SURFACE + 40

func _neck_sealed() -> bool:
	for x in range(SliceWorld.NECK_X.x, SliceWorld.NECK_X.y + 1):
		var any := false
		for y in range(SliceWorld.SURFACE, SliceWorld.NEST.y + 1):
			if world.get_tile(Vector2i(x, y)) == Tiles.BUILT_WALL:
				any = true
		if not any:
			return false
	return true

## Another way in for rain besides the nest mouth: the first column (outside the mouth) whose
## tunnels open straight to the sky, or (-1, -1). Sealing the mouth alone would not keep it dry.
func _sky_leak() -> Vector2i:
	for x in range(1, world.width - 1):
		if x >= SliceWorld.NECK_X.x and x <= SliceWorld.NECK_X.y:
			continue
		if world.is_open(Vector2i(x, SliceWorld.SURFACE)) and world.is_open(Vector2i(x, SliceWorld.SURFACE + 1)):
			return Vector2i(x, SliceWorld.SURFACE)
	return Vector2i(-1, -1)

# ------------------------------------------------------------------ menu / tools

func _toggle_menu() -> void:
	if Economy.is_staging():
		return
	_refresh_menu_info()
	menu.toggle()

## A tap on the goal line: to the shop when the goal is something to buy, to the gate when it is a wall.
func _on_goal_tap() -> void:
	var kind := str(econ.goal._goal.get("kind", ""))
	if kind == "need" or kind == "ready":
		_on_menu("shop")
		return
	var c := econ.goal.target_cell()
	if c.x >= 0:
		_glide_to(WorldData.cell_to_pos(c), PLAY_ZOOM, 1.0)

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
		"settings":
			settings.open()
		"help":
			settings.open()
			settings.help.top = settings.top
			settings.help.open()
			settings.help.alone = true
		"pause":
			pause.open()

func _on_tool_changed() -> void:
	match bar.tool:
		"w_seal":
			water_tools.set_tool("seal")
			# a storm is coming (or here) and the mouth is open: the Seal tool takes you to the nest mouth
			if _storm_threat() and not _neck_sealed():
				var mouth := WorldData.cell_to_pos(Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE + 1))
				var sp: Vector2 = get_viewport().get_canvas_transform() * mouth
				if not _calm_rect().has_point(sp):
					_seal_back = cam.position
					_glide_to(mouth + Vector2(0, 40), maxf(cam.zoom.x, PLAY_ZOOM), 1.6)
		"w_drain":
			water_tools.set_tool("drain")
			_rain_sugg = _storm_threat()
			_suggest_rain_cistern()
		"w_slope":
			water_tools.set_tool("slope", bar.slope_dir)
		_:
			water_tools.set_tool("")

## The Drain (cistern) tool picked with no cistern yet: a ghost appears in the nest shaft under the mouth,
## where it catches the rain, so one tap on it builds; with a storm on the way the camera goes there.
func _suggest_rain_cistern() -> void:
	if water_play.count() > 0 or Economy.is_staging():
		return
	var spot := water_play.rain_spot(SliceWorld.SHAFT_X, SliceWorld.NEST.y + 3, SliceWorld.SHAFT_END + 8)
	if spot.x < 0:
		return
	var at := WorldData.cell_to_pos(spot)
	var sp: Vector2 = get_viewport().get_canvas_transform() * at
	var seen := _calm_rect().has_point(sp)
	if not seen and _storm_threat() and not _neck_sealed():
		_seal_back = cam.position
		_glide_to(at, maxf(cam.zoom.x, PLAY_ZOOM), 1.6)
		seen = true
	if seen:
		water_tools.apply_tool(spot)

func _refresh_menu_info() -> void:
	var info := {}
	var shop_sub := ""
	var n := EconUpgrades.affordable_count()
	if not EconUpgrades.is_maxed("mandibles") and EconUpgrades.can_buy("mandibles"):
		shop_sub = "%s ready!" % EconUpgrades.tier_name(Game.level("mandibles") + 1)
	elif n > 0:
		shop_sub = "%d upgrade%s ready" % [n, "" if n == 1 else "s"]
	else:
		shop_sub = "Mandibles, Jaws, Loads, Workers"
	info["shop"] = {"sub": shop_sub, "badge": n > 0}
	var ready_evo := ""
	for id in Castes.ORDER + Castes.TRAITS.keys():
		if Castes.ui_state(id) == "ready":
			ready_evo = id
			break
	var miss := Castes.shortfall(Castes.cost("soldier"))
	var evo_sub := "Soldier needs %s more" % ", ".join(miss.keys().map(func(k): return "%d %s" % [miss[k], k])) if not Castes.is_unlocked("soldier") and not miss.is_empty() else "Castes & traits"
	if ready_evo != "":
		evo_sub = "%s ready!" % Castes.display_name(ready_evo)
	info["evolve"] = {"sub": evo_sub, "badge": ready_evo != ""}
	var it := brood.tracked()
	var bsub := "Raise a new ant"
	if not it.is_empty():
		bsub = "Raising %s" % Castes.display_name(it["caste"]).to_lower()
	elif brood.free_slot() < 0:
		bsub = "All niches full"
	elif not Game.can_afford(Castes.brood_cost("worker")):
		bsub = "Eggs cost sugar: have %d" % Game.get_res("sugar")   # flow: what the brood eats, shown
	var raisable := false
	for c in Castes.ORDER:
		if c != "worker" and Castes.is_unlocked(c) and Game.can_afford(Castes.brood_cost(c)) and brood.free_slot() >= 0 and it.is_empty():
			raisable = true
	info["brood"] = {"sub": bsub, "badge": raisable}
	var wsub := "Seal tunnels, catch rain" if water_play.count() == 0 else "Cisterns %s water" % water_play.fill_text()
	if weather.state != FluidWeather.State.CLEAR or (storm_clock > 0 and storm_clock < _warn_time()):
		if _neck_sealed():
			wsub = "Nest mouth sealed"
		elif water_play.catching():
			wsub = "Catching rain: %s" % water_play.fill_text()
		else:
			wsub = "Storm! Catch it, or Seal" if water_play.count() == 0 else "Cisterns full: Seal the mouth"
	info["water"] = {"sub": wsub, "badge": weather.state != FluidWeather.State.CLEAR and not _neck_sealed() and not water_play.catching()}
	info["settings"] = {"sub": "Help, sound, %s speed" % GameSettings.SPEED_NAMES[GameSettings.speed_i].to_lower(), "badge": false}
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

enum Cover { NONE, SHEET, PAGE }
var _covered := Cover.NONE
var _under: Array[CanvasLayer] = []   ## layers put away while a full-screen page covers them
var _still: SubViewport               ## one picture of the world, taken when a sheet covers most of it
var _still_layer: CanvasLayer

## What hides the world: a page that fills the screen, or a sheet that leaves it dimmed round the edges.
func _cover_now() -> Cover:
	if tree.covers():
		return Cover.PAGE
	return Cover.SHEET if econ.shop.settled() or settings.is_open() else Cover.NONE

## Nothing under a page that fills the screen is drawn, and under a sheet one still picture of the world
## stands in for it (the colony itself goes on). It spares the phone most of a frame's work.
func _cover(on: Cover) -> void:
	if on == _covered:
		return
	_covered = on
	visible = true
	for n in _under:
		if is_instance_valid(n):
			n.visible = true
	_under.clear()
	if on != Cover.SHEET:
		_drop_still()
	if on == Cover.PAGE:
		visible = false
		for n: CanvasLayer in find_children("*", "CanvasLayer", true, false):
			if n.layer < 20 and n.visible:
				n.visible = false
				_under.append(n)
	elif on == Cover.SHEET:
		_take_still()

func _take_still() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_drop_still()
	var vp := get_viewport()
	var pic := SubViewport.new()
	_still = pic
	pic.world_2d = vp.world_2d
	pic.size = DisplayServer.window_get_size()
	pic.size_2d_override = Vector2i(view_size)
	pic.size_2d_override_stretch = true
	pic.disable_3d = true
	pic.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(pic)
	pic.canvas_transform = vp.canvas_transform
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if _still != pic or _covered != Cover.SHEET:
		return   # (closed again, or the screen changed shape, before the picture was there)
	_still_layer = CanvasLayer.new()
	_still_layer.layer = 1   # under every label and button, over the world
	var r := TextureRect.new()
	r.texture = pic.get_texture()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = view_size
	_still_layer.add_child(r)
	add_child(_still_layer)
	visible = false

func _drop_still() -> void:
	if _still_layer != null:
		_still_layer.queue_free()
		_still_layer = null
	if _still != null:
		_still.queue_free()
		_still = null

func _process(delta: float) -> void:
	_cover(_cover_now())
	time += delta
	if time - _bounce_said < 6.0 and EconUpgrades.can_buy("mandibles"):
		MsgLine.clear("Too hard! Mandibles")   # the missing resource just came in
	_tap_quiet = maxf(_tap_quiet - delta, 0.0)
	# world labels keep off the buttons and the minimap over the view
	if nest_btn.visible:
		WorldLabels.reserve(nest_btn.rect.grow(6))
	if water_tools.icon_rect().has_area():
		WorldLabels.reserve(water_tools.icon_rect().grow(6))
	if hud._jump_shown:
		WorldLabels.reserve(hud.jump_rect.grow(6))
	if minimap != null and minimap.visible:
		WorldLabels.reserve(Rect2(minimap.position, minimap.size).grow(6))
	cam.drag_enabled = false   # JobsInput owns one-finger panning (the economy/shop may re-enable it)
	_tick_pin()
	input.blocked = menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open() or guide.showing() or settings.is_open()
	fx.shake_scale = SHAKE if GameSettings.motion else 0.0
	_badge_t -= delta
	if _badge_t <= 0.0:
		_badge_t = 0.4
		_refresh_menu_info()
	_tick_brood_queue()
	_tick_backhaul(delta)
	_tick_weather(delta)
	_tick_bore_sump(delta)
	_tick_flood_costs(delta)
	_tick_raids(delta)
	_tick_camera(delta)
	_tick_return(delta)
	_tick_presence(delta)
	_tick_deep(delta)
	_tick_coach(delta)
	if _msg_line != null:   # the message line steps down under the slim storm strip while it shows
		_msg_line.y = move_toward(_msg_line.y, TOP_H + 34.0 + (36.0 if seal_status.strip_on() else 0.0), delta * 240.0)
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
	_mod.color = base.lerp(Color(1.15, 1.15, 1.25), weather.flash * 0.6 if GameSettings.motion else 0.0)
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
	# the teaching storm waits (up to 15 s) while its big "seal the nest mouth" card is up
	var hold := storm_prompt != null and storm_prompt.showing() and storm_clock < 12.0 and _prompt_hold < 15.0
	if hold:
		_prompt_hold += delta
	else:
		storm_clock -= delta
	if storm_clock <= _warn_time() and not _storm_warned:
		# one big event at a time: a storm waits (unannounced) while a raider or another threat has the screen
		var plan := FluidStorms.plan(_storms + 1)
		if not major_free() or (raider != null and is_instance_valid(raider)):
			storm_clock = _warn_time() + 15.0
			return
		claim_major(_warn_time() + 6.0 + float(plan.dur))
		_storm_warned = true
		var n := _storms + 1
		var thin := storms.exposed_heaps().size()   # food stores under a thin roof with no cistern
		if n >= 2 and thin > 0:
			# the seal alone no longer does it: rain soaks through the thin roofs of the shallow galleries
			MsgLine.say("Storm %d is heavier: rain seeps through thin roofs. Cisterns in the store galleries catch it" % n, MsgLine.ALARM, 5.0, UiColors.WATER, "storm")
		elif not _neck_sealed():
			if water_play.catching():
				MsgLine.say("Storm coming! Your cistern will catch the rain (%s)" % water_play.fill_text(), MsgLine.HIGH, 4.0, UiColors.WATER, "storm")
			elif n == 1 and not Game.autoplay:
				pass   # the teaching storm: its big card does the talking
			else:
				MsgLine.say("Storm coming! Menu > Water tools: a Cistern turns rain into sugar, Seal keeps it out", MsgLine.ALARM, 4.5, UiColors.WATER, "storm")
	if storm_clock <= 0.0:
		# The first storm is a short shower to teach sealing; each later one is longer, heavier and windier,
		# and soaks through thin roofs (FluidStorms.plan)
		_storms += 1
		var p := FluidStorms.plan(_storms)
		weather.max_rain_rate = p.rate
		weather.start_storm(float(p.dur) * Game.rng.randf_range(0.9, 1.1), 6.0)
		storm_clock = Game.rng.randf_range(STORM_GAP.x, STORM_GAP.y)
		_storm_warned = false

## Seconds before a storm that it is announced (the first one early, so there is time to seal).
## One tap from the storm card: the Water tools' Seal across the nest mouth, done for the player, and
## the camera shows it (then glides back to the dig). Falls back to the manual seal flow if it can't.
func _one_tap_seal() -> void:
	var neck := Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE)
	water_tools.set_tool("seal")
	water_tools.apply_tool(neck)
	water_tools.apply_tool(neck)
	water_tools.set_tool("")
	if _neck_sealed():
		MsgLine.say("Nest mouth sealed: the rain stays outside", MsgLine.HIGH, 3.0, UiColors.GOOD, "check")
		fx.sfx.play("clink", 1.0, -2.0)
		_glide_to(WorldData.cell_to_pos(neck) + Vector2(0, 40), PLAY_ZOOM, 1.2)
		_return_t = 3.2
	elif seal_status.on_seal.is_valid():
		seal_status.on_seal.call()

## Early storms (the first two): the bottom of the colony's bore acts as a sump, so rain that gets in
## through an open mouth drains away down there instead of drowning the dig crew in a 1-wide shaft.
## The pits are taken away once the storm is over and the water gone.
func _tick_bore_sump(delta: float) -> void:
	_sump_t -= delta
	if _sump_t > 0.0:
		return
	_sump_t = 0.5
	var wet := weather.state != FluidWeather.State.CLEAR
	if wet and _storms <= 2:
		var cells: Array[Vector2i] = []
		var b: Vector2i = js.planner.bottom_cell if js.planner != null else Vector2i(-1, -1)
		if b.x >= 0:
			cells.append(b)
		var y := SliceWorld.SHAFT_END
		while y < world.height - 2 and world.is_open(Vector2i(SliceWorld.SHAFT_X, y + 1)):
			y += 1
		if world.is_open(Vector2i(SliceWorld.SHAFT_X, y)):
			cells.append(Vector2i(SliceWorld.SHAFT_X, y))
		for c in cells:
			var i := world.idx(c)
			if not sim.pits.has(i):
				sim.add_pit(c, 1.4)
				_bore_pits.append(i)
	elif not wet and not _bore_pits.is_empty() and sim.mass_underground() < 1.5:
		for i in _bore_pits:
			sim.pits.erase(i)
			sim.pit_flow.erase(i)
		_bore_pits.clear()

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
		var drips: int = storms.drip_on.get(res, 0)
		if _store_wet(c) < 0.3 and drips == 0:
			continue
		# a soaked store (standing water, or rain dripping through its thin roof onto the heap) spoils a
		# share of what it holds (a big stock loses more), not a token unit
		var n := mini(Game.get_res(res), maxi(1, ceili(Game.get_res(res) * (0.04 if drips == 0 else 0.025 + 0.004 * mini(drips, 8)))))
		Game.add_res(res, -n)
		storms.lost_food(n)
		js.floater.emit("-%d %s (%s)" % [n, res, "dissolving" if res == "sugar" else "rotting"], WorldData.cell_to_pos(c) + Vector2(0, -10), UiColors.WATER, null)
		_soak_told = true   # the flood icon + message line say it (_tick_harm)

## The deepest water on the floor around a food heap (a store gallery's puddle runs to its low end).
func _store_wet(c: Vector2i) -> float:
	var w := 0.0
	for dx in range(-3, 4):
		for dy in range(0, 2):
			w = maxf(w, sim.water_at(c + Vector2i(dx, dy)))
	return w

## One big event at a time (storm, raider, a band's threat): true when nothing major is running or
## has just ended. claim_major(secs) books the screen for that long plus MAJOR_GAP.
const MAJOR_GAP := 30.0
var _major_until := -100.0

func major_free() -> bool:
	return time >= _major_until

func claim_major(secs: float) -> void:
	_major_until = maxf(_major_until, time + secs + MAJOR_GAP)

func _tick_raids(delta: float) -> void:
	if raider != null and is_instance_valid(raider) and raider.state == JobsRaider.S.GONE:
		raider.queue_free()
		raider = null
	if raid_clock < 0.0 or raider != null:
		return
	raid_clock -= delta
	if raid_clock <= 0.0:
		if not major_free() or _storm_warned or weather.state != FluidWeather.State.CLEAR:
			raid_clock = 12.0   # a storm (or another big event) has the screen: the beetle comes later
			return
		spawn_raider()
		claim_major(25.0)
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
	MsgLine.say("Raider beetle! Put ants on Guard", MsgLine.ALARM, 3.0, UiColors.ALARM, "info")

## Short scripted camera moves (brood close-up, breakthrough). Any finger on the world cancels them.
func _tick_camera(delta: float) -> void:
	if _cam_goal.x < 0.0 or Economy.is_staging():
		return
	if input._touches.size() > 0 or cam.pinned:
		_cam_goal = Vector2(-1, -1)
		return
	_cam_goal_t -= delta
	var k := minf(GameSettings.slide(delta * 3.0), 1.0)
	cam.position = cam.position.lerp(_cam_goal, k)
	cam.set_zoom_level(lerpf(cam.zoom.x, _cam_goal_zoom, k))
	cam.clamp_to_bounds()
	if _cam_goal_t <= 0.0:
		_cam_goal = Vector2(-1, -1)

# ------------------------------------------------------------------ opening hints

## A short opening: bite down with your own jaws -> keep the rhythm -> the ants follow (haul, widen) ->
## staff the jobs -> buy Mandibles I -> break through. Each step waits for the player (or times out).
const COACH_BITE := 0
const COACH_RHYTHM := 1
const COACH_TRAIN := 2
const COACH_JOBS := 3
const COACH_MANDIBLES := 4
const COACH_SHELF := 5
const COACH_ORE := 6

func _tick_coach(delta: float) -> void:
	_coach_t += delta
	match _coach:
		COACH_BITE:
			if strike.broken >= 4 or js.dig_marks.size() >= 4:
				_next_coach()
		COACH_RHYTHM:
			if (_coach_t > 6.0 and strike.broken >= 10) or _coach_t > 12.0:
				_next_coach()
		COACH_TRAIN:
			if _coach_t > 7.0:
				_next_coach()
		COACH_JOBS:
			if _coach_t > 8.0 and (js.count(JobsDef.IDLE) <= 2 or _coach_t > 14.0):
				_next_coach()
		COACH_MANDIBLES:
			if Game.level("mandibles") > 0:
				_next_coach()
		COACH_SHELF:
			if cave.is_open or hud.dig_depth() > float(SliceWorld.CAVE_FLOOR - world.surface_y + 2):
				_next_coach()   # (flow) a bore that went round the hidden cave is past the shelf too
		COACH_ORE:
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
		# (while the storm strip under the top bar is up it says all this already: one voice at a time)
		if water_play.catching() and not (bar.water_mode and bar.tool == "w_seal"):
			return ["" if seal_status.strip_on() else "%s Your cistern catches it: %s" % [head, water_play.fill_text()], Vector2(-1, -1)]
		if bar.water_mode:
			if bar.tool == "w_seal":
				return ["%s Tap the nest mouth twice to seal it" % head, _cell_screen(Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE))]
			if bar.tool == "w_drain" and water_play.count() == 0:
				var g := water_tools.ghost_cell()
				if g.x < 0 and not _rain_sugg:   # the tool was picked before the storm was near: show the spot now
					_rain_sugg = true
					_suggest_rain_cistern()
					g = water_tools.ghost_cell()
				if g.x >= 0:
					return ["%s Tap the green outline to build a rain cistern" % head, _cell_screen(g)]
				return ["%s Tap the shaft under the nest mouth" % head, Vector2(-1, -1)]
			if water_play.count() > 0:   # every cistern is full: now it is time to seal
				return ["%s Cisterns full: pick Seal" % head, bar.button_center("tool", "w_seal")]
			return ["%s Cistern = catch rain, Seal = keep out" % head, bar.button_center("tool", "w_drain")]
		if water_play.count() > 0:
			return ["" if seal_status.strip_on() else "%s Cisterns full: Menu > Water tools > Seal" % head, bar.button_center("extra", "menu")]
		return ["" if seal_status.strip_on() else "%s Menu > Water tools: catch it (Cistern) or Seal" % head, bar.button_center("extra", "menu")]
	# storm 2+: the seal is not enough while a food store sits under a thin roof with no cistern
	if (coming or weather.state != FluidWeather.State.CLEAR) and _storms + (1 if coming else 0) >= 2 and not Economy.is_staging():
		var ex := storms.exposed_heaps()
		if not ex.is_empty():
			var head2 := "Storm in %ds!" % ceili(storm_clock) if coming else "Rain!"
			if bar.water_mode and bar.tool == "w_drain":
				return ["%s Tap the %s store's floor twice: a cistern catches the drip" % [head2, ex[0]], _cell_screen(econ.storage.drop_cell(ex[0]))]
			return ["%s Thin roof over the %s: Menu > Water tools > Cistern in that gallery" % [head2, ex[0]], bar.button_center("extra", "menu")]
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
	if s.stranded > 0:
		return "%d mark%s can't be reached: start next to a tunnel" % [s.stranded, "" if s.stranded == 1 else "s"]
	var dig := js.count(JobsDef.DIG)
	if s.face > 0 and dig > s.face * JobsSystem.DIGGERS_PER_TILE + 2 and not _colony_sinking():
		return "Diggers wait: tap EXTEND SHAFT under the bore" if not _ghost.is_empty() else ""
	return ""

func _coach_step() -> Array:
	match _coach:
		COACH_BITE:
			# DigStrike rings the face itself and says "TAP TO BITE!": once is enough
			return ["" if strike._hint_cell.x >= 0 and strike.strikes < 4 else "Tap the earth to bite down", Vector2(-1, -1)]
		COACH_RHYTHM:
			return ["Keep biting! Hold to drill, or tap on the beat for PERFECT", Vector2(-1, -1)]
		COACH_TRAIN:
			return ["Your ants follow: they haul the spoil and widen your tunnel", Vector2(-1, -1)]
		COACH_JOBS:
			if js.count(JobsDef.IDLE) > 0:
				return ["Spare ants? Tap + on Dig or Haul to give them work", bar.button_center("plus", JobsDef.HAUL)]
			return ["", Vector2(-1, -1)]
		COACH_MANDIBLES:
			if EconUpgrades.can_buy("mandibles"):
				return ["", Vector2(-1, -1)]   # (the goal line and the Menu's badge say it)
			if (_bounced or js.rejected.size() > 0) and _coach_t > 2.0:
				return ["Rock is too hard. Bite sideways for dirt & clay: Mandibles I", Vector2(-1, -1)]
			return ["", Vector2(-1, -1)]
		COACH_SHELF:
			if Economy.is_staging():
				return ["", Vector2(-1, -1)]
			return ["Now bite through the slate shelf: something glitters below", Vector2(-1, -1)]
		COACH_ORE:
			return ["Tap a glinting vein to mark all of it: Mandibles II needs ore", Vector2(-1, -1)]
	return ["", Vector2(-1, -1)]

# ------------------------------------------------------------------ the player's drill

## A tile your jaws broke: mark its side walls (or the floor, boring sideways) so the diggers widen the
## bore into a proper tunnel behind you - more spoil for the haulers, room for two-way traffic.
func _widen(c: Vector2i, into: Vector2i) -> void:
	if js.dig_marks.size() >= 48:
		return
	var sides := [Vector2i(-1, 0), Vector2i(1, 0)] if into.y != 0 else [Vector2i(0, 1)]
	for d: Vector2i in sides:
		var n := c + d
		if not world.in_bounds(n) or n.y < world.surface_y + 4 or not world.is_solid(n):
			continue
		var t := world.get_tile(n)
		if t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.hp(t) == INF or Tiles.tier(t) > Game.dig_tier:
			continue
		if world.has_flag(n, WorldData.FLAG_DESIGNATED) or world.has_flag(n, WorldData.FLAG_STRUCTURE) or Economy.is_hidden(n):
			continue
		if not cave.is_open and cave.contains(n):
			continue
		js.designate_dig(n)

## The starter shaft's floor: the first tile to bite (the opening "TAP TO BITE" ring), or (-1, -1).
func _shaft_face() -> Vector2i:
	var y := SliceWorld.SHAFT_END
	while y < world.height - 2 and world.is_open(Vector2i(SliceWorld.SHAFT_X, y + 1)):
		y += 1
	return Vector2i(SliceWorld.SHAFT_X, y + 1)

## The camera follows your jaws: whenever the bitten tile drifts out of the middle band of the world
## view it eases back so the face sits a little above centre (you see what is coming). A pan by the
## player cancels the glide (CameraRig.follow_to), and nothing moves again until the next bite.
func _follow_strike(c: Vector2i, _broke: bool, _perfect: bool) -> void:
	if Economy.is_staging() or _cam_goal.x >= 0.0:
		return
	if strike._own >= 0:
		_follow_cell = c   # a finger is still down: the view holds still; follow once it lifts (_tick_pin)
		return
	var wp := WorldData.cell_to_pos(c)
	var sp := get_viewport().get_canvas_transform() * wp
	var z := cam.zoom.x
	var goal := cam.position
	var moved := false
	var face_y := view_size.y * 0.5 - 120.0   # where the face rests on screen
	if sp.y > face_y + 100.0 or sp.y < face_y - 220.0:
		goal.y = wp.y + 120.0 / z
		moved = true
	if sp.x < 110.0 or sp.x > view_size.x - 160.0:
		goal.x = wp.x
		moved = true
	if moved:
		cam.follow_to(goal, 3.5)

var _tap_quiet := 0.0   ## seconds new world touches are swallowed (after the game switched tools / moved the view itself)

## The game switched the tool or flew the camera on its own: the next touch was aimed at what was
## there a moment ago (the cistern ghost, the seal), so swallow world touches briefly (TapGuard, strike).
func quiet_taps(secs := 0.5) -> void:
	_tap_quiet = maxf(_tap_quiet, secs)

## A Mark-tool touch on rock no tunnel reaches would only make an "unreachable" mark: the bite is the
## verb, so a plain tap there does nothing (a short "out of reach" pop says why). A drag from there
## still paints / pans as before (the touch is handed back to the tools).
func tap_would_strand(p: Vector2) -> bool:
	if bar.tool != JobsDef.TOOL_DIG or bar.armed_job != "" or p.y < TOP_H or p.y > view_size.y - JobsBar.PANEL_H:
		return false
	var c := WorldData.pos_to_cell(get_viewport().get_canvas_transform().affine_inverse() * p)
	if not world.in_bounds(c) or not world.is_solid(c) or c.y < world.surface_y:
		return false
	if JobsInput.VEIN_TILES.has(world.get_tile(c)):
		return false   # a tap on ore / roots marks the whole clump (it may touch a tunnel elsewhere)
	var r := js.reach()
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var q := c + Vector2i(dx, dy)
			if r.has(q) or (absi(dx) + absi(dy) == 1 and js.dig_marks.has(q)):
				return false
	return true

## Sees world touches before the jobs / water tools (it is main's last child, and _unhandled_input runs
## in reverse tree order). Swallows touches in a quiet window, and plain Mark taps that would strand.
class TapGuard extends Node:
	var m: Node
	var _eat := {}          ## touch index -> true: swallowed until it lifts
	var _held := -1         ## a Mark touch held back (it would strand); handed back if it drags
	var _held_at := Vector2.ZERO
	var _skip := 0          ## re-injected presses to let through

	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed:
				if _skip > 0:
					_skip -= 1
					return
				if m.input.blocked or Economy.is_staging() or m.bar.is_water_tool():
					return
				if e.position.y < m.TOP_H or e.position.y > m.view_size.y - JobsBar.PANEL_H or not m.input._touches.is_empty():
					return
				if m._tap_quiet > 0.0:
					_eat[e.index] = true
					get_viewport().set_input_as_handled()
				elif _held < 0 and m.tap_would_strand(e.position):
					_held = e.index
					_held_at = e.position
					get_viewport().set_input_as_handled()
			elif _eat.has(e.index):
				_eat.erase(e.index)
				get_viewport().set_input_as_handled()
			elif e.index == _held:
				_held = -1
				get_viewport().set_input_as_handled()
				var wp: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * (e.position as Vector2)
				m.strike._pop_text(wp, "NO TUNNEL HERE", UiColors.CREAM)
		elif e is InputEventScreenDrag:
			if _eat.has(e.index):
				get_viewport().set_input_as_handled()
			elif e.index == _held:
				get_viewport().set_input_as_handled()
				if e.position.distance_to(_held_at) > JobsInput.TAP_SLOP:
					# a real stroke / pan: give the whole gesture back to the tools
					_held = -1
					var p := InputEventScreenTouch.new()
					p.index = e.index
					p.position = _held_at
					p.pressed = true
					_skip += 1
					Input.parse_input_event(p)
					var d := InputEventScreenDrag.new()
					d.index = e.index
					d.position = e.position
					d.relative = e.position - _held_at
					Input.parse_input_event(d)

var _follow_cell := Vector2i(-1, -1)  ## the last bite made under a held finger (followed on release)
var _was_held := false

## A finger held on the world (a held bite) pins the camera: no follow, drift, return or scripted glide
## moves the view under it (CameraRig.pinned), so every bite lands where the finger is. Only a drag
## (the strike hands the finger to the pan/mark tools) frees it. When the finger lifts, the view eases
## after the bore it dug.
func _tick_pin() -> void:
	var held := strike._own >= 0
	cam.pinned = held
	if held:
		_cam_goal = Vector2(-1, -1)
	elif _was_held and _follow_cell.x >= 0:
		var c := _follow_cell
		_follow_cell = Vector2i(-1, -1)
		_follow_strike(c, false, false)
	_was_held = held

# ------------------------------------------------------------------ overlay

var _mode_hint_t := 0.0
var _last_mode := ""
var _first_mode := ""   ## the tool a run starts with: nobody picked it, so it explains nothing

## The standing line on the message line: the coach / bottleneck hint, else what a tap does right now
## while a job is armed or a water tool is picked (or for a few seconds after switching tools).
func _tick_hint(coach: String, hidden: bool) -> void:
	var mode := bar.armed_job + "|" + bar.tool
	if mode != _last_mode:
		_first_mode = mode if _last_mode == "" else "-"
		_last_mode = mode
		if input.put_back:   # the Rally tool put itself away after its flag: nobody picked this tool, so it says nothing
			_mode_hint_t = 0.0
		else:
			_mode_hint_t = 4.0
			MsgLine.new_front()
		input.put_back = false
	_mode_hint_t -= get_process_delta_time()
	var text := coach
	var col := UiColors.HONEY
	var storm := coach.begins_with("Storm") or coach.begins_with("Rain")
	if storm:
		col = UiColors.WATER
	if bar.armed_job != "" or bar.is_water_tool() or bar.tool == JobsDef.TOOL_FLAG or (coach == "" and _mode_hint_t > 0.0):
		text = jhud.mode_hint()
		col = JobsDef.COLOR[bar.armed_job] if bar.armed_job != "" else (JobsBar.WATER_COLOR if bar.is_water_tool() else UiColors.CREAM)
		if storm:
			text = coach   # the storm warning beats a tool reminder
			col = UiColors.WATER
	var fresh := _mode_hint_t > 0.0 and _last_mode != _first_mode   # a tool or job the player just picked
	if fresh and not storm:
		text = jhud.mode_hint()
		if bar.armed_job == "" and not bar.is_water_tool():
			col = UiColors.CREAM
	MsgLine.hint("" if hidden else text, col, storm, fresh)

func _draw_overlay() -> void:
	var c := overlay
	var w := c.size.x
	var hide_coach := menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open() or Economy.is_staging()
	var ct := _coach_text()
	var show_coach: bool = ct[0] != "" and not hide_coach and _caption_t < 0.0 and bar.armed_job == ""
	_tick_hint(ct[0] if show_coach else "", hide_coach)
	if show_coach:
		if _coach == 0 and ct[0].begins_with("Mark earth"):
			# ghost of the suggested stroke: from the starter shaft's end down to the slate shelf
			var a0 := _cell_screen(Vector2i(SliceWorld.SHAFT_X, SliceWorld.SHAFT_END + 1))
			var a1 := _cell_screen(Vector2i(SliceWorld.SHAFT_X, SliceWorld.BAND))
			var k := GameSettings.beat(time * 0.8)
			var y0 := a0.y
			while y0 < a1.y:
				c.draw_line(Vector2(a0.x, y0), Vector2(a0.x, minf(y0 + 10.0, a1.y)), Color(UiColors.HONEY, 0.7), 4.0)
				y0 += 20.0
			c.draw_circle(a0.lerp(a1, k), 16, Color(1, 1, 1, 0.25))
			c.draw_arc(a0.lerp(a1, k), 16, 0, TAU, 24, Color(1, 1, 1, 0.8), 3.0)
		var tgt: Vector2 = ct[1]
		if tgt.x > 0.0 and tgt.y > TOP_H + 56.0:   # never point into (or draw over) the top bar
			var bob := GameSettings.wave(time * 6.0) * 6.0
			var tip := tgt + Vector2(0, -50 + bob)
			var col := Color(UiColors.HONEY, 0.95)
			c.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-16, -22), tip + Vector2(16, -22)]), col)
			c.draw_line(tip + Vector2(0, -20), tip + Vector2(0, -44), col, 7.0)
	_draw_ghost(c)
	_draw_need_spot(c)
	if _caption_t >= 0.0:
		var t := _caption_t
		var a := minf(t * 6.0, 1.0) * clampf((2.6 - t) / 0.45, 0.0, 1.0)
		var sc := 1.0 + 0.6 * exp(-t * 9.0) * cos(t * 26.0)
		var y2 := 420.0
		c.draw_rect(Rect2(0, y2 - 70, w, 150), Color(UiColors.EDGE, 0.45 * a))
		EconDraw.text_c(c, Vector2(w * 0.5, y2 - 6), _caption[0], int(EconDraw.fit(_caption[0], int(UiType.HERO * 1.2), (w - 24.0) / sc) * sc), Color(UiColors.HONEY, a), 12, Color(UiColors.INK, a))
		EconDraw.text_c(c, Vector2(w * 0.5, y2 + 50), _caption[1], EconDraw.fit(_caption[1], UiType.HEAD, w - 24.0), Color(UiColors.TEXT, a), 6, Color(0, 0, 0, a))
	if _end_t >= 0.0 and _end_t < 7.0:
		var a2 := clampf(_end_t * 3.0, 0.0, 1.0) * clampf((7.0 - _end_t) / 0.6, 0.0, 1.0)
		var r2 := Rect2(40, 400, w - 80, 220)
		EconDraw.panel(c, r2, Color(UiColors.SHEET, 0.95 * a2), UiShape.SHEET, Color(_end_card[2], a2), 4, 10)
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 66), _end_card[0], UiType.TITLE, Color(UiColors.HONEY, a2), 6, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 116), _end_card[1], UiType.LABEL, Color(UiColors.TEXT, a2), 4, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(w * 0.5, r2.position.y + 160), "Dug %.1f m in %d:%02d" % [Strata.meters(hud.dig_depth()), int(time) / 60, int(time) % 60], UiType.LABEL, Color(UiColors.MINT, a2), 4, Color(0, 0, 0, a2))

# ------------------------------------------------------------------ the deep world (map builder)

## Corner minimap (top-right, under the top bar; _layout places it) and the deep gates'
## goal names.
func _setup_deep_ui() -> void:
	EconGoal.LAYER[4] = "basalt sill"
	EconGoal.LAYER[5] = "obsidian crust"
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	minimap = SliceMinimap.new()
	layer.add_child(minimap)
	minimap.setup(world, cam, pockets)
	minimap.nest = SliceWorld.NEST

## A dug tile: through a deep gate (that layer's goal is done) or into a new biome (banner + card).
func _deep_dug(c: Vector2i, old: int) -> void:
	var tier := Tiles.tier(old)
	if tier >= 3:
		for g: Array in SliceWorld.GATES:
			if int(g[2]) == tier and c.y >= int(g[0]) + 1:
				econ.goal.finish_break(tier)
	while _layer_i < SliceWorld.LAYERS.size() and c.y >= int(SliceWorld.LAYERS[_layer_i][0]) - 1:
		var l: Array = SliceWorld.LAYERS[_layer_i]
		_layer_i += 1
		_goal_done = true
		var b: Biome = Biomes.all()[int(l[1])]
		# a slim card under the top bar (never over the dig face); the big biome banner stays down
		late.arrive(str(l[2]), str(l[3]), b.accent)
		fx.sfx.play("fanfare", 0.9, 0.0)

func _show_card(title: String, line: String, accent: Color) -> void:
	_end_card = [title, line, accent]
	_end_t = 0.0
	fx.sfx.play("fanfare", 0.9, 0.0)

## A sealed pocket broken open: the same beat as the crystal cave, smaller; the Heart ends the dig.
func _on_pocket(label: String, at: Vector2, heart: bool) -> void:
	fx.hitstop = maxf(fx.hitstop, 0.15)
	fx.punch(0.6, Vector2(0, 5))
	fx.sfx.play("fanfare", 1.1, -3.0)
	fx.sfx.play("crunch", 0.6, 0.0)
	js.unreachable.clear()
	if heart:
		late.heart_reached()   # the ending: caption, glide to the Heart, stats card
		return
	_caption = ["BREAKTHROUGH!", label]
	_caption_t = 0.0
	MsgLine.clear()

## Deep-world upkeep, twice a second: the water sim only scans (and counts "nest water") down to just
## below the colony's deepest tunnel; deep aquifers sit still and sealed until the colony breaks in.
func _tick_deep(delta: float) -> void:
	_deep_t -= delta
	if _deep_t > 0.0:
		return
	_deep_t = 0.5
	var deepest := SliceWorld.CAVE_FLOOR
	for c: Vector2i in js.reach():
		deepest = maxi(deepest, c.y)
	sim.scan_rows = mini(deepest + 3, world.height)
	sim.seep_ok = js.reach()   # only water the colony can reach gets the deep seep (sealed aquifers stay full)
	_tick_flow_depth()

## Aquifers: flooded caves deep down wait, full and still, behind their walls. Each cell gets the mass
## it holds at rest (water is slightly compressible: a little more per full cell above it), so the
## lakes start settled and asleep instead of sloshing in the sim from the first frame.
func _fill_lakes() -> void:
	var wet := {}
	for c in sw.lakes:
		wet[c] = true
	var m := world.water
	for c in sw.lakes:
		var k := 0
		while wet.has(c - Vector2i(0, k + 1)):
			k += 1
		m[world.idx(c)] = FluidSim.MAX_MASS + FluidSim.MAX_COMPRESS * k
	world.water = m

# ------------------------------------------------------------------ presence (presentation fixer)

var _bite_t := -100.0

## The live dig front: where the player bites; without bites for a while, the deepest dug tile.
func _set_front(c: Vector2i, bite: bool) -> void:
	if bite:
		_bite_t = time
	elif time - _bite_t < 20.0:
		return
	_front = c
	if crew != null:
		crew.front = c

## A storm is announced, or it is raining now.
func _storm_threat() -> bool:
	return weather.state != FluidWeather.State.CLEAR or (storm_clock > 0.0 and storm_clock < _warn_time())

## A short scripted glide (the same mechanism as the brood close-up); a finger on the world cancels it.
func _glide_to(p: Vector2, z: float, secs: float) -> void:
	_cam_goal = p
	_cam_goal_zoom = z
	_cam_goal_t = secs

## World-space rect of the play view (between the top bar and the bottom panel).
func _view_rect() -> Rect2:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var a: Vector2 = inv * Vector2(0, TOP_H)
	var b: Vector2 = inv * Vector2(view_size.x, view_size.y - JobsBar.PANEL_H)
	return Rect2(a, b - a)

## Every frame: the dig-front crew, depth readability, flood harm, the hands-off camera drift.
func _tick_presence(delta: float) -> void:
	if input._touches.size() > 0 or strike._own >= 0:
		_hands_off = 0.0
	else:
		_hands_off += delta
	var vr := _view_rect()
	if crew != null:
		crew.view = vr
	# deep down (Rustvein and below) the walls are a blaze of ore: calm the terrain, bolden the ants
	var row := cam.position.y / Tiles.TILE_SIZE
	var want := clampf((row - 58.0) / 20.0, 0.0, 1.0)
	if absf(want - _depth_k) > 0.002:
		_depth_k = move_toward(_depth_k, want, delta * 0.8)
		colony.set_contrast(_depth_k)
		terrain.modulate = Color(1, 1, 1).lerp(UiColors.MUTED, _depth_k)
		terrain.glints.modulate.a = lerpf(1.0, 0.45, _depth_k)
		ore_hl.modulate = Color(1, 1, 1, lerpf(1.0, 0.6, _depth_k))
		calm.strength = _depth_k
		econ.treasure.modulate.a = lerpf(1.0, 0.22, _depth_k)   # its iron flecks are the white speckle
		terrain.material_terrain.set_shader_parameter("calm", _depth_k)
	# the deep world's dark bands: water turns a bright opaque blue so it never reads as rock or tunnel
	water.lift(clampf((row - 440.0) / 60.0, 0.0, 1.0))
	# deeper still (Amberdeep and below, near-black rock): the ants carry a faint lantern glow and draw larger
	var lw := clampf((row - 100.0) / 60.0, 0.0, 1.0)
	if absf(lw - _lantern_k) > 0.002:
		_lantern_k = move_toward(_lantern_k, lw, delta * 0.6)
		colony.set_lantern(_lantern_k)
	_pres_t -= delta
	if _pres_t <= 0.0:
		_pres_t = 0.5
		# the crew joins once the bore is past the crystal cave (the opening stays as it was)
		if crew == null and _front.y >= SliceWorld.CAVE_FLOOR + 3:
			crew = colony.start_crew(CREW_SIZE, _front, js.depot)
		_tick_harm()
	_tick_drift(delta, vr)

## What standing water is hurting right now: the brood, the food stores, ants, the dig front.
func _flood_harm() -> Dictionary:
	brood.speed = 1.0
	var drip := {}   # (the mildest harm: named only when nothing is under water)
	for res: String in ["sugar", "fungus"]:
		if storms.drip_on.has(res) and drip.is_empty():
			drip = {"tag": "Rain on the %s" % res, "cell": econ.storage.drop_cell(res),
				"text": "Rain drips onto the %s. Tap the drop at the bottom left: a Cistern catches it" % res}
	if sim.mass_underground() < 3.0:
		return drip
	# a flooded brood chamber stalls the brood (eggs and pupae stop growing until it is drained)
	var r := SliceWorld.CHAMBER
	var wet := 0
	var wc := Vector2i(-1, -1)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			if sim.water_at(c) > 0.3:
				wet += 1
				wc = c
	if wet >= 3:
		brood.speed = 0.1
		if brood_pending() > 0:
			return {"tag": "Brood flooded", "cell": wc, "text": "The brood is under water and stops growing: Menu > Water tools > Cistern"}
	for res: String in ["sugar", "fungus"]:
		if Game.get_res(res) <= 0:
			continue
		var fc := econ.storage.drop_cell(res)
		if sim.water_at(fc) >= 0.4:
			return {"tag": "Food wet", "cell": fc, "text": "Water is spoiling the %s stores! Put a Cistern in that gallery" % res}
	var n := 0
	var at := Vector2i(-1, -1)
	for a in js.ants:
		if js.is_dangerous(a.cell):
			n += 1
			at = a.cell
	if n >= 2:
		return {"tag": "Ants in water", "cell": at, "text": "%d ants are caught in deep water" % n}
	# only while the water really stops the diggers (they drop work at 0.45), and not while a sump
	# beside it is already swallowing it
	if _front.x >= 0 and not deep_flood.draining_near(_front, 5):
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var d := _front + Vector2i(dx, dy)
				if world.is_open(d) and sim.water_at(d) > 0.45:
					return {"tag": "Dig flooded: tap to drain", "cell": d, "text": "Water stops the dig. Tap the drop: the diggers cut a pit to drain it"}
	return drip

## Floods stay quiet unless they matter: the icon shows while harm lasts, the line says it now and then.
func _tick_harm() -> void:
	_harm = _flood_harm()
	deep_flood.tick_flooded(str(_harm.get("tag", "")).begins_with("Dig flooded"), _harm.get("cell", _front), 0.5)
	_harm_say_t -= 0.5
	var text: String = _harm.get("text", "")
	if text != "" and (text != _harm_said or _harm_say_t <= 0.0):
		MsgLine.say(text, MsgLine.HIGH if text != _harm_said else MsgLine.NORMAL, 3.5, UiColors.WATER, "storm")
		_harm_say_t = 30.0
	_harm_said = text

var _lantern_k := 0.0
var _best_n := 0   ## working ants in the knot _busiest_spot last picked

## Hands off for a while and little is happening in view: drift (gently) to the busiest crowd of
## working ants, the dig front winning when it is dry and busy. A view with a fair crowd holds unless
## a much bigger one is working elsewhere. Any touch resets the clock, and a pan simply takes the
## camera back (CameraRig.follow_to yields to whoever else moves it).
func _tick_drift(delta: float, vr: Rect2) -> void:
	_drift_t -= delta
	if _hands_off < DRIFT_AFTER or _drift_t > 0.0:
		return
	_drift_t = 1.0
	if _cam_goal.x >= 0.0 or cam.is_following() or Economy.is_staging() or input.blocked or _caption_t >= 0.0 \
			or bar.is_water_tool() or bar.armed_job != "" or (_end_t >= 0.0 and _end_t < 7.0):
		return
	var inner := vr.grow(-Tiles.TILE_SIZE * 2.0)
	var here := 0
	for a in colony.ants:
		if _busy(a) and inner.has_point(a.position):
			here += 1
	var spot := _busiest_spot(vr.get_center())
	if here >= 4 or (here >= 2 and _best_n < here + 4):
		return
	if spot.x < 0.0 or inner.grow(-Tiles.TILE_SIZE * 3.0).has_point(spot):
		return
	cam.follow_to(spot, 0.6)
	_drift_t = 4.0   # look again soon (a fling settling can stop the glide); once there, the crowd holds it

func _busy(a: ColonyAnt) -> bool:
	return not a.background and a.caste != "queen" and (a.moving or a.work_t > 0.0)

## Centre of the densest knot of working ants (10x10-cell buckets, scored with their neighbours),
## nearer spots winning ties; (-1, -1) when nobody is working.
func _busiest_spot(near: Vector2) -> Vector2:
	const B := 10
	var cnt := {}
	var sum := {}
	for a in colony.ants:
		if not _busy(a):
			continue
		var k := Vector2i(a.cell.x / B, a.cell.y / B)
		cnt[k] = int(cnt.get(k, 0)) + 1
		sum[k] = sum.get(k, Vector2.ZERO) + a.position
	var best := Vector2(-1, -1)
	var bs := 0.0
	_best_n = 0
	# the dig front only pulls the eye while it is dry (a flooded shaft has nobody working in it)
	var front_dry := _front.x >= 0 and sim.water_at(_front + Vector2i.UP) < 0.3
	for k: Vector2i in cnt:
		var n := 0
		var p := Vector2.ZERO
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var q := k + Vector2i(dx, dy)
				if cnt.has(q):
					n += int(cnt[q])
					p += sum[q]
		var c := p / float(n)
		var score := float(n) - c.distance_to(near) / (Tiles.TILE_SIZE * 40.0)
		if front_dry and absi(_front.x / B - k.x) <= 1:
			var fdy := absi(_front.y / B - k.y)
			score += 4.0 if fdy <= 1 else (2.0 if fdy == 2 else 0.0)   # the dig front (where the player works) wins over a busier hall
		if n >= 2 and score > bs:
			bs = score
			best = c
			_best_n = n
	return best

# ------------------------------------------------------------------ flow: depth always moves (flow builder)

var _return_t := -1.0                ## seconds until the camera glides back to the dig front (-1: no return due)
var _ui_prev := false
var _stg_prev := false
var _wm_prev := false
var _depth_best := 0.0
var _depth_t := 0.0                  ## time the dig depth last grew
var _ghost: Array[Vector2i] = []     ## EXTEND SHAFT: the 2-wide stretch offered under a stalled bore
const GHOST_AFTER := 18.0            ## seconds of no new depth before the ghost is offered
const GHOST_ROWS := 6

## The colony is cutting its own way down right now (spare diggers sink and widen the bore bottom).
func _colony_sinking() -> bool:
	return js.planner != null and js.planner.sinking

## Where "the dig front" is for the camera: the player's last bite if it is recent and near the bottom,
## else the bottom of the colony's deepest bore.
func _flow_front() -> Vector2i:
	var b := js.planner.bottom_cell if js.planner != null else Vector2i(-1, -1)
	if _front.x >= 0 and (b.x < 0 or (time - _bite_t < 40.0 and _front.y >= b.y - 8)):
		return _front
	return b if b.x >= 0 else _front

## After any menu, sheet, shop, staged reveal or water trip closes (and the brood close-up), the camera
## glides back to the dig front, so the next touch lands on the face that moves the depth. A finger on
## the world first (the player already doing something) cancels the return.
func _tick_return(delta: float) -> void:
	var ui := menu.is_open() or tree.is_shown() or sheet.visible or econ.shop.is_open()
	var stg := Economy.is_staging()
	var wm := bar.water_mode
	if (_ui_prev and not ui) or (_wm_prev and not wm):
		_return_t = maxf(_return_t, 0.45)
	if _stg_prev and not stg:
		_return_t = maxf(_return_t, 0.3)   # (the tour itself ends at the dig front: _stage_home)
		# the bite is the verb: whatever tool was up before the purchase, the jaws are ready again
		if bar.armed_job == "" and not bar.is_water_tool() and bar.tool != JobsDef.TOOL_DIG:
			bar.set_tool(JobsDef.TOOL_DIG)
	_ui_prev = ui
	_stg_prev = stg
	_wm_prev = wm
	if _return_t < 0.0:
		return
	if input._touches.size() > 0 or strike._own >= 0:
		_return_t = -1.0
		return
	_return_t -= delta
	if _return_t > 0.0 or ui or stg or wm or _cam_goal.x >= 0.0 or _caption_t >= 0.0:
		return
	_return_t = -1.0
	var f := _flow_front()
	if f.x < 0:
		return
	var wp := WorldData.cell_to_pos(f)
	var sp := get_viewport().get_canvas_transform() * wp
	if sp.y > TOP_H + 160.0 and sp.y < view_size.y - JobsBar.PANEL_H - 200.0 and sp.x > 80.0 and sp.x < view_size.x - 120.0:
		return   # already in view
	var z := clampf(cam.zoom.x, PLAY_ZOOM, 3.2)
	_glide_to(wp + Vector2(0, 110.0 / z), z, 1.7)

## Where the upgrade tour hands the camera back: over the live dig front, a little above centre.
func _stage_home() -> Vector2:
	var f := _flow_front()
	if f.x < 0:
		return Vector2(-1, -1)
	return WorldData.cell_to_pos(f) + Vector2(0, 110.0 / clampf(cam.zoom.x, PLAY_ZOOM, 3.2))

var _need_spot := Vector2i(-1, -1)   ## a face in view that yields what the next Mandibles lacks (gate waits)
var _need_res := ""
var _need_far := Vector2i(-1, -1)   ## no face in view yields it: the nearest vein of it (an arrow points there)
var _bounce_said := -100.0

## Twice a second: the dig clock (when did the depth last grow?) and the EXTEND SHAFT offer.
func _tick_flow_depth() -> void:
	_tick_need_spot()
	strike.hint_enabled = _ghost.is_empty() and _harm.is_empty() and not is_instance_valid(raider) and not ThreatDirector.drill_unsafe()   # one "tap here" at a time: EXTEND SHAFT wins over TAP TO BITE (and no bite prompt into thick gas, or while a flood or a raider needs the player)
	var d: float = hud.dig_depth()
	if d > _depth_best + 0.01:
		_depth_best = d
		_depth_t = time
		_ghost.clear()
		return
	if time - _depth_t < GHOST_AFTER or Economy.is_staging():
		_ghost.clear()
		return
	var b := _ghost_anchor()
	if b.x < 0:
		_ghost.clear()
		return
	if not _ghost.is_empty() and _ghost[0].y == b.y + 1 and world.is_solid(_ghost[0]):
		return
	_ghost.clear()
	# a 2-wide stretch straight down from the bore's bottom, through ground the jaws can cut now
	var side := 1 if world.is_open(b + Vector2i.RIGHT) or not world.is_open(b + Vector2i.LEFT) else -1
	for k in range(1, GHOST_ROWS + 1):
		var row: Array[Vector2i] = []
		for x in [b.x, b.x + side]:
			var c := Vector2i(x, b.y + k)
			if _ghost_ok(c):
				row.append(c)
		if row.is_empty() or (k == 1 and not row.has(Vector2i(b.x, b.y + 1))):
			break
		_ghost.append_array(row)

## The floor the ghost hangs from: under the dig front the camera returns to (_flow_front), when that
## bore is (nearly) the colony's deepest; else the deepest bore's bottom.
func _ghost_anchor() -> Vector2i:
	var b := js.planner.bottom_cell if js.planner != null else Vector2i(-1, -1)
	var f := _flow_front()
	if f.x < 0:
		return b
	if world.is_solid(f):
		f += Vector2i.UP   # a bitten tile not broken yet: its open side is the floor above it
	var k := 0
	while k < 12 and world.is_open(f + Vector2i.DOWN):
		f += Vector2i.DOWN
		k += 1
	if not world.is_open(f) or (b.x >= 0 and f.y < b.y):
		return b   # only a floor on the deepest row: the ghost must offer NEW depth
	return f

func _ghost_ok(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.y >= world.height - 3 or not world.is_solid(c):
		return false
	var t := world.get_tile(c)
	if t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) > Game.dig_tier or not world.can_dig(c, Game.dig_tier):
		return false
	if world.has_flag(c, WorldData.FLAG_STRUCTURE) or world.has_flag(c, WorldData.FLAG_DESIGNATED) or Economy.is_hidden(c) or pockets.is_sealed(c):
		return false
	return cave.is_open or not cave.contains(c)

## A bite on the ghost: the whole stretch is marked, the diggers take it from there.
func _on_ghost_bite(c: Vector2i, _broke: bool, _perfect: bool) -> void:
	if _ghost.is_empty() or not (_ghost.has(c) or _ghost.has(c + Vector2i.DOWN)):
		return
	for g in _ghost:
		if world.is_solid(g) and not world.has_flag(g, WorldData.FLAG_DESIGNATED):
			js.designate_dig(g)
	_ghost.clear()
	_depth_t = time
	fx.sfx.play("chime", 1.2, -4.0)
	MsgLine.say("Shaft extended: the diggers follow you down", MsgLine.NORMAL, 2.4, UiColors.HONEY, "info")

## EXTEND SHAFT: a pulsing ghost of the next stretch of shaft under the stalled bore, with a tag.
func _draw_ghost(c: Control) -> void:
	if _ghost.is_empty() or WorldLabels.modal() or bar.is_water_tool():
		return
	var xf := get_viewport().get_canvas_transform()
	var z := xf.get_scale().x
	var ts := Tiles.TILE_SIZE * z
	var pulse := 0.5 + 0.5 * GameSettings.wave(time * 5.0)
	var top := Vector2(INF, INF)
	var low := -INF
	# clipped to the world view: never over the top bar, the bottom panel or the NEST / DIG FRONT buttons
	var va := WorldLabels.view_area()
	var btns: Array[Rect2] = []
	if nest_btn.visible:
		btns.append(nest_btn.rect.grow(4))
	if hud._jump_shown:
		btns.append(hud.jump_rect.grow(4))
	for g in _ghost:
		var sp := xf * (Vector2(g) * Tiles.TILE_SIZE)
		var r := Rect2(sp, Vector2(ts, ts)).grow(-1.0).intersection(va)
		if r.size.x < 2.0 or r.size.y < 2.0:
			continue
		var hidden := false
		for b in btns:
			if b.intersects(r):
				hidden = true
		if hidden:
			continue
		c.draw_rect(r, Color(UiColors.HONEY, 0.10 + 0.14 * pulse))
		c.draw_rect(r, Color(UiColors.HONEY, 0.55 + 0.4 * pulse), false, 2.0)
		if sp.y < top.y or (sp.y == top.y and sp.x < top.x):
			top = sp
		low = maxf(low, sp.y + ts)
	if top.y == INF:
		return
	# the tag sits just under the ghost (or above the bore's floor when there is no room below)
	var cx := top.x + ts
	var bob := GameSettings.wave(time * 6.0) * 4.0
	var lbl := "TAP: EXTEND SHAFT"
	var fs := UiType.LEAD
	var tw := EconDraw.text_width(lbl, fs)
	var lp := Vector2(clampf(cx - tw * 0.5, 14.0, view_size.x - 80.0 - tw), low + 40.0 + bob)
	var under := WorldLabels.fit(Rect2(lp.x - 12, low + 12.0, tw + 24, 48))
	if lp.y > view_size.y - JobsBar.PANEL_H - 100.0 or WorldLabels.reserved_hit(under):   # (no room, or a threat's ring is there)
		lp.y = top.y - 70.0 + bob
	var box := WorldLabels.fit(Rect2(lp.x - 12, lp.y - 28, tw + 24, 40))
	if not WorldLabels.ask("ghost", WorldLabels.TUTOR, box):
		return
	lp = box.position + Vector2(12, box.size.y * 0.5)
	c.draw_rect(box, Color(UiColors.SHEET, 0.85))
	c.draw_rect(box, Color(UiColors.HONEY, 0.6 + 0.4 * pulse), false, 2.0)
	EconDraw.text(c, lp, lbl, fs, UiColors.TEXT, 3)

## Seal taps snap to a real tunnel mouth: a tap on open ground (the sky over the nest mouth, a wide hall)
## lands on the nearest spot within 4 tiles where a seal fits. Taps on a seal or its preview stay put.
func _seal_snap(c: Vector2i) -> Vector2i:
	if water_tools.tool != "seal" or world.get_tile(c) == Tiles.BUILT_WALL:
		return c
	for p: Vector2i in water_tools._preview:
		if absi(p.x - c.x) <= 1 and absi(p.y - c.y) <= 1:
			return c
	if not (water_tools.seal_span(c)[0] as Array).is_empty():
		return c
	var best := c
	var bd := INF
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var q := c + Vector2i(dx, dy)
			var dd := Vector2(dx, dy).length()
			if dd >= bd or not world.in_bounds(q) or not world.is_open(q) or q.y < world.surface_y:
				continue
			if not (water_tools.seal_span(q)[0] as Array).is_empty():
				best = q
				bd = dd
	return best

## Waiting at a gate for the next Mandibles: the depth can't move, but the player's own jaws can fetch
## what the goal lacks. The face in view nearest the middle that yields it gets a ring and "+stone"
## (only while the bore's floor is a gate the jaws can't cut yet, so it never competes with digging down).
## The nearest vein of what the next Mandibles lacks, out of view or not yet reachable: a ring on it
## when it is on screen ("dig to it"), else an arrow on the edge of the view pointing at it.
func _draw_need_far(c: Control) -> void:
	if WorldLabels.modal() or bar.is_water_tool() or strike._own >= 0 or not _need_hint_live():
		return
	if ThreatDirector.inst != null and ThreatDirector.inst.is_busy():
		return
	var col := UiColors.MINT
	var sp := get_viewport().get_canvas_transform() * WorldData.cell_to_pos(_need_far)
	var la := WorldLabels.area()
	var vr := Rect2(40, la.position.y + 60.0, view_size.x - 140.0, la.end.y - la.position.y - 230.0)
	var k := GameSettings.beat(time * 1.3)
	var lbl := "%s HERE: dig to it" % _need_res.to_upper()
	if vr.has_point(sp):
		c.draw_arc(sp, 22.0 + 26.0 * k, 0, TAU, 32, Color(col, 0.9 * (1.0 - k)), 4.0)
		c.draw_arc(sp, 22.0, 0, TAU, 32, Color(col, 0.95), 4.0)
	else:
		var mid := vr.get_center()
		var dn := (sp - mid).normalized()
		var sx: float = (vr.size.x * 0.5) / maxf(absf(dn.x), 0.001)
		var sy: float = (vr.size.y * 0.5) / maxf(absf(dn.y), 0.001)
		var at := mid + dn * minf(sx, sy)
		var side := Vector2(-dn.y, dn.x)
		var bob := GameSettings.wave(time * 6.0) * 6.0
		var tip := at + dn * (30.0 + bob)
		c.draw_colored_polygon(PackedVector2Array([tip + dn * 6.0, at - side * 28.0 + dn * bob, at + side * 28.0 + dn * bob]), Color(0, 0, 0, 0.6))
		c.draw_colored_polygon(PackedVector2Array([tip, at - side * 22.0 + dn * bob, at + side * 22.0 + dn * bob]), col)
		sp = at - dn * 40.0
		lbl = "+%s this way" % _need_res
	var fs := UiType.LEAD
	var tw := EconDraw.text_width(lbl, fs)
	var lp := Vector2(clampf(sp.x - tw * 0.5, 14.0, view_size.x - 80.0 - tw), sp.y - 40.0)
	var box := WorldLabels.fit(Rect2(lp.x - 12, lp.y - 27, tw + 24, 40))
	if not WorldLabels.ask("need", WorldLabels.HINT, box):
		return
	_need_seen_t += get_process_delta_time()
	EconDraw.panel(c, box, Color(UiColors.SHEET, 0.88), UiShape.CHIP, Color(col, 0.8), 2)
	EconDraw.text(c, box.position + Vector2(12, 27), lbl, fs, col.lightened(0.3), 3)

## The "+stone this way" / "BITE: +stone" hint is help, not a fixture: it goes once the player has
## followed it (got some of what it points at) or after NEED_SHOW s on screen, then rests NEED_REST s.
const NEED_SHOW := 12.0
const NEED_REST := 100.0   ## (was 50: Monti found the bite prompts spammy; half as often)
var _need_seen_t := 0.0
var _need_for := ""
var _need_have := 0
var _need_rest_until := -1.0

func _need_hint_live() -> bool:
	if _need_res == "":
		return false
	if _need_res != _need_for:
		_need_for = _need_res
		_need_have = Game.get_res(_need_res)
		_need_seen_t = 0.0
	if time < _need_rest_until:
		_need_have = Game.get_res(_need_res)
		return false
	if _need_seen_t > NEED_SHOW or Game.get_res(_need_res) > _need_have + 1:
		_need_rest_until = time + NEED_REST
		_need_seen_t = 0.0
		return false
	return true

func _tick_need_spot() -> void:
	_need_spot = Vector2i(-1, -1)
	_need_res = ""
	if js.planner == null or Economy.is_staging() or EconUpgrades.is_maxed("mandibles"):
		return
	var b := js.planner.bottom_cell
	if b.x < 0 or Tiles.tier(world.get_tile(b + Vector2i.DOWN)) <= Game.dig_tier:
		return
	var need := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
	if need.is_empty():
		return
	var vr := _view_rect().grow(-Tiles.TILE_SIZE * 1.5)
	var top_cut := 110.0 / cam.zoom.y   # (not under the message line)
	vr = Rect2(vr.position.x, vr.position.y + top_cut, vr.size.x, maxf(vr.size.y - top_cut, 0.0))
	var c0 := WorldData.pos_to_cell(vr.position)
	var c1 := WorldData.pos_to_cell(vr.end)
	var mid := vr.get_center()
	var bd := INF
	for y in range(maxi(c0.y, world.surface_y + 3), mini(c1.y, world.height - 1) + 1):
		for x in range(maxi(c0.x, 1), mini(c1.x, world.width - 2) + 1):
			var c := Vector2i(x, y)
			var drop: Array = Tiles.DROP.get(world.get_tile(c), [])
			if drop.is_empty() or not need.has(str(drop[0])):
				continue
			var dd := WorldData.cell_to_pos(c).distance_squared_to(mid)
			if dd < bd and strike.can_strike(c):
				bd = dd
				_need_spot = c
				_need_res = str(drop[0])
	if _need_spot.x >= 0:
		_need_far = Vector2i(-1, -1)
		return
	# nothing in view yields it: the nearest vein of what the jaws lack, beside or above the bore's floor
	# (searched wide: up to 40 rows up, 32 columns either side). An arrow points the player sideways to it.
	var fbd := INF
	_need_far = Vector2i(-1, -1)
	for y in range(maxi(b.y - 40, world.surface_y + 3), mini(b.y + 1, world.height - 1)):
		for x in range(maxi(b.x - 32, 1), mini(b.x + 32, world.width - 2) + 1):
			var c := Vector2i(x, y)
			var drop: Array = Tiles.DROP.get(world.get_tile(c), [])
			if drop.is_empty() or not need.has(str(drop[0])) or Tiles.tier(world.get_tile(c)) > Game.dig_tier:
				continue
			var dd := Vector2(c - b).length_squared()
			if dd < fbd:
				fbd = dd
				_need_far = c
				_need_res = str(drop[0])

func _draw_need_spot(c: Control) -> void:
	if _need_spot.x < 0 and _need_far.x >= 0:
		_draw_need_far(c)
		return
	if _need_spot.x < 0 or WorldLabels.modal() or bar.is_water_tool() or strike._own >= 0 or not _need_hint_live():
		return
	var sp := get_viewport().get_canvas_transform() * WorldData.cell_to_pos(_need_spot)
	if not WorldLabels.view_area().has_point(sp):
		return
	var k := GameSettings.beat(time * 1.3)
	var col := UiColors.MINT
	c.draw_arc(sp, 18.0 + 22.0 * k, 0, TAU, 32, Color(col, 0.9 * (1.0 - k)), 3.0)
	c.draw_arc(sp, 18.0, 0, TAU, 32, Color(col, 0.95), 3.0)
	var lbl := "BITE: +" + _need_res
	var fs := UiType.BODY
	var tw := EconDraw.text_width(lbl, fs)
	var lp := Vector2(clampf(sp.x - tw * 0.5, 14.0, view_size.x - 80.0 - tw), sp.y - 34.0 + GameSettings.wave(time * 6.0) * 3.0)
	var box := WorldLabels.fit(Rect2(lp.x - 10, lp.y - 25, tw + 20, 34))
	if not WorldLabels.ask("need", WorldLabels.TUTOR, box):
		return
	_need_seen_t += get_process_delta_time() * 0.5   # (a bite prompt in reach stays up longer)
	c.draw_rect(box, Color(UiColors.SHEET, 0.82))
	EconDraw.text(c, box.position + Vector2(10, 25), lbl, fs, col.lightened(0.3), 3)
