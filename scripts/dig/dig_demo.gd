extends Node2D
## Dig showcase: the full Motherload-style loop on a real colony.
##   mark earth -> digger ants bite it out -> spoil falls to the floor -> hauler ants carry it up to its
##   heap in the nest (Economy.deposit: stockpile grows, counter ticks, the upgrade card fills) -> buy
##   Mandibles I -> the slate shelf the diggers were bouncing off breaks, and they BREAK THROUGH into a
##   sealed crystal cave: the roof caves in, light floods the hollow, its walls glitter with iron and
##   sugar -> mark the veins -> the iron and stone hauled up from the cave fill the Mandibles II card.
## By hand: MARK / ERASE / PAN tool bar (bottom right); drag to mark a box, tap an ore tile to mark its
## whole vein; tap the Mandibles card to buy.
## With --autoplay: a scripted run with real touch events (Input.parse_input_event), ~900 frames.

const ZOOM := 2.3
const PLAN_ZOOM := 1.45   ## autoplay: zoomed out to mark a long run, then the camera plunges with the front
const CAVE_ZOOM := 2.3
const NEST := Vector2i(30, 13)
const SHAFT_X := 29       ## shaft is SHAFT_X .. SHAFT_X + 2
## A Motherload-style column, ~29 m deep. Each Mandibles level opens a long run of new ground (rows):
##   12..49   Rootmat Loam: soft loam that crumbles away under the bite (the first plunge, 3.8 m)
##   50..51   SLATE SHELF (Mandibles I) - and right under it a sealed crystal cave
##   52..139  Ochre Clayrun: hot-orange clay, iron seams, sugar geodes, amber glinting out of reach (8.8 m)
##   140..141 AMBER CRUST (Mandibles II)
##   142..229 Slatebone Deeps: blue slate, fat iron lodes, amber pockets (8.8 m)
##   230..231 GNEISS WALL (Mandibles III)
##   232..298 Ember Gneiss: molten-veined granite full of amber
const BAND := 51          ## lower slate shelf row (the shelf is BAND - 1 .. BAND); the cave lies right under it
const CAVE_C := Vector2(30.5, 56.4)
const CAVE_R := Vector2(9.6, 4.3)
const CAVE_FLOOR := 60    ## lowest open row of the cave
const H := 300            ## world rows
const CRUST := 140        ## amber crust rows CRUST, CRUST + 1 (Mandibles II)
const ROW_OCHRE := 61
const WALL := 230         ## gneiss wall rows WALL, WALL + 1 (Mandibles III): top of Ember Gneiss
const ROW_SLATE := 142
const ROW_EMBER := 232
## Strata of the showcase (depth in tiles below the surface), each starting at its gate.
const BANDS := [
	[0, "Rootmat Loam", Color(0.46, 0.4, 0.33), Color("6a4a30")],
	[40, "Ochre Clayrun", Color(1.0, 0.76, 0.3), Color("d08a2a")],
	[130, "Slatebone Deeps", Color(0.33, 0.45, 0.74), Color("4f6ea0")],
	[220, "Ember Gneiss", Color(0.74, 0.3, 0.3), Color("9a3a4a")],
]
const PILLAR_X := 32      ## rock column under the breach that ants climb down
const AMBER := Vector2i(40, 56)
const BOULDER := [Vector2i(30, 60), Vector2i(31, 60), Vector2i(31, 59)]  ## iron lump at the pillar's foot
const DIGGERS := 6
const HAULERS := 12
## The colony has already banked some topsoil, clay and fiber up top; Mandibles I costs topsoil + clay.
const START_STOCK := {"dirt": 12, "clay": 6, "stone": 16, "fiber": 8, "iron": 4}
const CAPTION_T := 2.6
const UNLOCK_T := 1.2     ## the gold "opened" sweep is over well before the diggers bite through

var terrain: TerrainView
var econ: Economy
var colony: AntColony
var spoil: DigSpoil
var crew: DigCrew
var fx: DigFx
var hud: DepthHud
var cam: CameraRig
var card: DigUpgradeCard
var jaws: DigUpgradeCard
var tools: DigToolBar
var cave: DigCaveBreach
var strike: DigStrike

var _ui: CanvasLayer
var _overlay: Control
var _preview: Node2D
var _drag_from := Vector2i(-1, -1)
var _drag_to := Vector2i(-1, -1)
var _press_pos := Vector2.ZERO
var _marked_once := false
var _finger := Vector2(-100, -100)
var _finger_down := false
var _finger2 := Vector2(-100, -100)   ## second finger while pinching (autoplay overlay)
var _finger_fade := 0.0
var _banner_t := -1.0
var _banner_title := ""
var _banner_sub := ""
var _banner_col := Color(1, 0.85, 0.4)
var _caption_t := -1.0                ## breakthrough caption clock (-1 = not shown)
var _quiet := 0.0                     ## > 0: other UI chatter is held back (the breakthrough owns the screen)
var _nope: Array[Dictionary] = []     ## "can't dig here" feedback at the finger
var _frame := 0
var _blocked_frames := 0
var _cam_target := Vector2.ZERO
var _cam_zoom := ZOOM
var _zoom_punch := 0.0
var _follow := true
var _band_seen := 0
var _unreach_warned := {}
var _hollow := {}
var _disguise := {}   ## solid cave features -> plain earth to paint while the cave is sealed
var _roof: Array[Vector2i] = []
var _tap_spots: Array[Vector2i] = []   ## one tile per cave deposit (autoplay taps them to mark veins)
var _unlock_t := -1.0                  ## seconds since a Mandibles purchase (-1 = none): the "opened" sweep
var _unlock_cells: Array[Vector2i] = []
var _unlock_origin := Vector2.ZERO
var _jump_rect := Rect2(492, 1040, 216, 76)   ## "DIG FRONT" button (shown when the front is off screen)
var _jump_shown := false
var _jump_down := false
var _glide := 0.0                      ## > 0: camera is gliding to _cam_target (jump / unlock pan)
var _easing := false                   ## hand-mode gentle follow is under way

func _ready() -> void:
	Game.reset()
	Strata.BANDS = BANDS.duplicate(true)
	Game.nest_cell = NEST
	var wd := _build_world()
	Game.setup_world(wd)
	for k: String in START_STOCK:
		Game.add_res(k, START_STOCK[k])

	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(wd)
	cave = DigCaveBreach.new()    # the seal sits over the terrain, under everything else
	add_child(cave)
	cave.setup(wd, terrain, _hollow, _roof, _disguise)
	cave.opened.connect(_on_breakthrough)
	econ = Economy.new()          # carves the nest hall + stockpile galleries, banks deposits, top HUD
	add_child(econ)
	_tame_economy()
	econ.toast.position.y = 724.0      # toasts sit above the upgrade cards (y ~950), clear of the depth panel
	var light := DigFrontLight.new()   # under the ants
	add_child(light)
	colony = AntColony.new()
	add_child(colony)
	colony.ambient = false
	colony.greet_chance = 0.0    # a dig crew on a plunge doesn't stop to chat
	spoil = DigSpoil.new()        # before the crew: sees each pickup where its tile broke
	add_child(spoil)
	crew = DigCrew.new()
	spoil.setup(crew)
	light.setup(crew)
	add_child(cave.light)         # cave light floods over the ants and spoil
	_preview = Node2D.new()
	_preview.draw.connect(_draw_preview)
	add_child(_preview)
	fx = DigFx.new()
	add_child(fx)
	fx.setup(wd)
	fx.breakthrough_callouts = false   # the cave breach owns that moment

	cam = CameraRig.new()
	add_child(cam)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -150, wd.width * ts, wd.height * ts + 150)   # a strip of sky, not two-thirds
	cam.set_zoom_level(ZOOM)
	cam.position = Vector2(30.5 * ts, 30.0 * ts)
	cam.clamp_to_bounds()
	cam.drag_enabled = false
	_cam_target = cam.position

	for i in DIGGERS:
		var a := colony.spawn("worker", Vector2i(28 + i, NEST.y + 2))   # rust-red: reads on dark walls
		a.stats = {"dig": 2.1, "speed": 4.4, "carry": 1, "swim": 0.0, "fight": 1.0}
		crew.add(a, "dig")
	var spots := [Vector2i(20, 18), Vector2i(23, 18), Vector2i(27, 15), Vector2i(33, 15), Vector2i(37, 18), Vector2i(40, 18), Vector2i(25, 18), Vector2i(35, 18), Vector2i(31, 15), Vector2i(29, 15)]
	for i in HAULERS:
		var a := colony.spawn("carrier", spots[i % spots.size()])
		a.stats = {"dig": 1.0, "speed": 3.8, "carry": 1, "swim": 0.0, "fight": 1.0}
		crew.add(a, "haul")

	hud = DepthHud.new()
	add_child(hud)
	hud.haul_tally = true
	hud.tally_rect = Rect2(14, 84, 400, 58)
	hud.setup(wd, cam)
	_build_ui()
	_setup_strike(wd)
	wd.tile_dug.connect(_on_tile_dug)
	Game.event.connect(func(kind: String, data: Dictionary) -> void:
		# the economy calls every locked tile a "Slate shelf"; for ore nodules let the padlock speak
		if kind == "dig_rejected" and int(data.get("tile", Tiles.ROCK)) != Tiles.ROCK:
			econ.toast.dismiss_prefix.call_deferred("Slate shelf"))
	for arg in OS.get_cmdline_user_args():   # dev aid: --peek=row,zoom parks the camera to inspect strata
		if arg.begins_with("--peek="):
			var v := arg.substr(7).split(",")
			_follow = false
			cam.set_zoom_level(float(v[1]))
			cam.position = Vector2(30.5 * ts, float(v[0]) * ts)
			cam.clamp_to_bounds()
			return
	if Game.autoplay:
		cam.set_zoom_level(PLAN_ZOOM)
		_run_script()

## Tap the dig face to strike it with your own mandible (DigStrike). Mark mode only; never through the
## cards, the tool bar or the DIG FRONT button.
func _setup_strike(wd: WorldData) -> void:
	strike = DigStrike.new()
	add_child(strike)
	strike.setup(wd, fx)
	strike.hint_top = 180.0
	strike.hint_bottom = 940.0
	strike.allow = func() -> bool: return tools.mode == DigToolBar.MARK and _caption_t < 0.0
	strike.screen_ok = func(p: Vector2) -> bool:
		for ctl: Control in [card, jaws, tools]:
			if ctl.get_global_rect().grow(8).has_point(p):
				return false
		return p.y > 170.0 and p.x < hud.gauge_x - 14.0 and not (_jump_shown and _jump_rect.has_point(p))
	strike.sealed = func(c: Vector2i) -> bool: return not cave.is_open and cave.contains(c)
	strike.on_strike = func(c: Vector2i) -> void:
		if _markable(c) and not wd.has_flag(c, WorldData.FLAG_DESIGNATED):
			_apply_rect(c, c, true)
	# the next Mandibles is only sold once the colony is up against the wall it opens
	card.gate = func() -> String:
		var g := hud.next_gate(hud.deepest_row() - 2)
		if g.is_empty():
			return ""
		var togo := int(g[0]) - 1 - hud.deepest_row()
		if togo <= 2:
			return ""
		return "Dig to the wall: %.1f m" % Strata.meters(togo)

## The dig screen stages its own breakthrough at the moment the diggers actually bite through (not at
## purchase), buys from its own card and shows locks with its own hatch. Turn off the economy's
## equivalents so only one system speaks. Looked up by name: the economy piece is evolving.
func _tame_economy() -> void:
	for n: String in ["shop_button", "goal", "lock_overlay", "frontier", "treasure", "reveal_card"]:
		var node: Variant = econ.get(n)
		if node is CanvasItem:
			(node as CanvasItem).visible = false
	var stage: Variant = econ.get("stage")
	if stage is Node:
		(stage as Node).process_mode = Node.PROCESS_MODE_DISABLED
	econ.set_process_unhandled_input(false)   # world taps mark digging here, not lock tooltips
	var cb := Callable(econ, "_on_upgrade_bought")
	if econ.has_method("_on_upgrade_bought") and Game.upgrade_bought.is_connected(cb):
		Game.upgrade_bought.disconnect(cb)

# ------------------------------------------------------------------ world

func _build_world() -> WorldData:
	var wd := WorldGen.generate(60, H, 12)
	var s := wd.surface_y
	var n := FastNoiseLite.new()
	n.seed = 3
	n.frequency = 0.07
	# Rootmat Loam: soft loam all the way down to the shelf, wavy clay lenses (Mandibles I wants clay),
	# sugar crumbs and a few root snarls off to the sides
	for y in range(s + 3, BAND - 1):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if wd.get_tile(c) == Tiles.AIR:
				continue
			var v := n.get_noise_2d(x, y * 2.2)
			var t := Tiles.CLAY if v > 0.32 else Tiles.SOIL
			if y >= s + 9 and y <= s + 11 and x >= 25 and x <= 35:
				t = Tiles.CLAY   # a clay lens right where the shaft goes: the first clay for Mandibles I
			if (x < 22 or x > 38) and y < s + 9 and (x * 13 + y * 7) % 23 == 0:
				t = Tiles.ROOT
			wd.tiles[wd.idx(c)] = t
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for at in [Vector2i(16, 24), Vector2i(43, 29), Vector2i(20, 38), Vector2i(41, 44), Vector2i(12, 33)]:
		DigDeposits.pocket(wd, at, Tiles.ORE_SUGAR, 4, rng)
	# the slate shelf: a two-row band the starting mandibles can't bite, flecked with iron
	for y in [BAND - 1, BAND]:
		for x in range(1, wd.width - 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.ROCK
	for x in [9, 18, 22, 36, 41, 50]:
		wd.tiles[wd.idx(Vector2i(x, BAND))] = Tiles.ORE_IRON
	_deep_strata(wd)
	_carve_cave(wd)
	return wd

## Below the cave the earth is a ladder of strata, each a long run of its own ground, with a full-width
## gate between them (Mandibles II, then III). Deeper strata are harder bulk but hold richer ore, and
## DigDeposits pays more per ore tile the deeper it was dug.
func _deep_strata(wd: WorldData) -> void:
	var n := FastNoiseLite.new()
	n.seed = 21
	n.frequency = 0.09
	var m := FastNoiseLite.new()
	m.seed = 22
	m.frequency = 0.03
	for y in range(BAND + 1, wd.height - 1):
		for x in range(1, wd.width - 1):
			var v := n.get_noise_2d(x, y * 1.8)   # squashed: lenses lie flat, like bedding
			var big := m.get_noise_2d(x, y)
			var t := Tiles.CLAY
			if y >= ROW_EMBER:
				t = Tiles.ROCK if v > 0.35 else Tiles.GRANITE
			elif y >= ROW_SLATE:
				t = Tiles.CLAY if v > 0.45 else Tiles.ROCK
			else:
				# Ochre: clay streaked with soft sand-loam beds (quick digging) and slate lenses (stone)
				t = Tiles.SOIL if v > 0.12 else (Tiles.ROCK if v < -0.45 and big < 0.1 else Tiles.CLAY)
			wd.tiles[wd.idx(Vector2i(x, y))] = t
	for y in [CRUST, CRUST + 1]:
		for x in range(1, wd.width - 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.ORE_AMBER
	for y in [WALL, WALL + 1]:
		for x in range(1, wd.width - 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.GRANITE
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	# hand-placed lures along the shaft line: an iron seam the shaft cuts right under the cave, amber
	# nodules glinting beside it (Mandibles II: visible, out of reach), sugar geodes and stone beds lower
	for c in [Vector2i(26, 64), Vector2i(27, 64), Vector2i(28, 63), Vector2i(29, 63), Vector2i(30, 63), Vector2i(31, 64), Vector2i(32, 64), Vector2i(30, 64), Vector2i(33, 65)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	for at in [Vector2i(35, 70), Vector2i(24, 88), Vector2i(36, 104), Vector2i(25, 121)]:
		DigDeposits.pocket(wd, at, Tiles.ORE_AMBER, 5, rng)
	for at in [Vector2i(23, 77), Vector2i(37, 95), Vector2i(23, 112), Vector2i(36, 130)]:
		DigDeposits.pocket(wd, at, Tiles.ORE_SUGAR, 6, rng)
	for at in [Vector2i(33, 82), Vector2i(27, 99), Vector2i(32, 117), Vector2i(29, 134)]:
		DigDeposits.pocket(wd, at, Tiles.ORE_IRON, 6, rng)
	for at in [Vector2i(27, 74), Vector2i(33, 92), Vector2i(28, 108), Vector2i(31, 126)]:
		DigDeposits.pocket(wd, at, Tiles.ROCK, 7, rng)
	DigDeposits.enrich(wd, BAND + 1, wd.height - 2, 1, wd.width - 2, 77, func(c: Vector2i) -> bool:
		return (c.y < CAVE_FLOOR + 6 and c.x >= 16 and c.x <= 44) or (c.x >= 27 and c.x <= 33) \
			or c.y == CRUST or c.y == CRUST + 1 or c.y == WALL or c.y == WALL + 1)

## The sealed hollow under the shelf: an irregular lens with a flat floor. It is AIR in the world from
## the start (DigCaveBreach hides it until the shelf is broken), lined with deposits worth hauling.
func _carve_cave(wd: WorldData) -> void:
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.25
	# plain earth around it so its deposits are the only treasure in sight
	for y in range(BAND + 1, CAVE_FLOOR + 3):
		for x in range(16, 45):
			var c := Vector2i(x, y)
			if Tiles.tier(wd.get_tile(c)) > 0 or wd.get_tile(c) in [Tiles.ORE_SUGAR, Tiles.ORE_IRON]:
				wd.tiles[wd.idx(c)] = Tiles.CLAY if (x + y) % 3 == 0 else Tiles.SOIL
	for y in range(BAND + 1, CAVE_FLOOR + 1):
		for x in range(18, 44):
			var d := Vector2((x - CAVE_C.x) / CAVE_R.x, (y - CAVE_C.y) / CAVE_R.y).length()
			if d + n.get_noise_2d(x, y) * 0.16 < 1.0 or (y == BAND + 1 and absi(x - 30) <= 4):
				var c := Vector2i(x, y)
				_hollow[c] = wd.get_tile(c)
				wd.tiles[wd.idx(c)] = Tiles.AIR
	# the roof right under the shaft gives way when the hollow is breached
	for x in range(25, 37):
		if _hollow.has(Vector2i(x, BAND + 1)):
			_roof.append(Vector2i(x, BAND))
	# deposits on the walls: iron veins low on both sides plus an iron boulder on the floor, a rock floor
	# (stone), sugar crystals up the walls and ceiling, roots hanging from the ceiling corners and one
	# amber nodule (needs Mandibles II: the next lure)
	for c: Vector2i in BOULDER:
		_disguise[c] = _hollow[c]
		_hollow.erase(c)
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	# a rock pillar right under the breach, floor to ceiling: the crew's ladder down into the cave
	for y in range(BAND + 2, CAVE_FLOOR + 1):
		var c := Vector2i(PILLAR_X, y)
		_disguise[c] = _hollow.get(c, Tiles.SOIL)
		_hollow.erase(c)
		wd.tiles[wd.idx(c)] = Tiles.ROCK
	var iron_l: Array[Vector2i] = []
	var iron_r: Array[Vector2i] = []
	for c: Vector2i in _wall_cells(wd):
		var t := -1
		if c.y <= BAND or wd.get_tile(c) == Tiles.ORE_IRON or c.x == PILLAR_X:
			continue
		if c.y > CAVE_FLOOR and c.x >= 25 and c.x <= 36:
			t = Tiles.ROCK
		elif c.x <= 23 and c.y >= CAVE_FLOOR - 3 and iron_l.size() < 4:
			t = Tiles.ORE_IRON
			iron_l.append(c)
		elif c.x >= 38 and c.y >= CAVE_FLOOR - 3 and iron_r.size() < 3:
			t = Tiles.ORE_IRON
			iron_r.append(c)
		elif c == AMBER or c == AMBER + Vector2i(0, 1):
			t = Tiles.ORE_AMBER
		elif c.y <= BAND + 2 and c.x >= 24 and c.x <= 25 or c == Vector2i(37, BAND + 2):
			t = Tiles.ROOT
		elif c.y <= CAVE_C.y and (c.x <= 23 or c.x >= 38 or c.y == BAND + 2) and (c.x * 7 + c.y * 3) % 4 != 0:
			t = Tiles.ORE_SUGAR
		if t >= 0:
			if t == Tiles.ROCK:
				_disguise[c] = wd.get_tile(c)
			wd.tiles[wd.idx(c)] = t
	# autoplay taps one tile of each deposit (a tap marks the whole vein)
	for group: Array[Vector2i] in [[BOULDER[0]] as Array[Vector2i], iron_r, iron_l]:
		if not group.is_empty():
			_tap_spots.append(group[0])

func _wall_cells(wd: WorldData) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for c: Vector2i in _hollow:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nc := c + d
			if not seen.has(nc) and not _hollow.has(nc) and wd.is_solid(nc):
				seen[nc] = true
				out.append(nc)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y if a.y != b.y else a.x < b.x)
	return out

## The first shelf tile that gives way over the hollow is the breakthrough.
func _on_tile_dug(c: Vector2i, _old: int) -> void:
	if not cave.is_open and cave.contains(c + Vector2i(0, 1)):
		cave.open(WorldData.cell_to_pos(c) + Vector2(0, 6))

func _on_breakthrough(at: Vector2) -> void:
	fx.hitstop = maxf(fx.hitstop, 0.2)
	fx.punch(0.85, Vector2(0, 7))
	fx.quiet = CAPTION_T            # no "Iron!" / "Stone" chatter over the moment
	fx.sfx.play("fanfare", 1.0, 0.0)
	fx.sfx.play("crunch", 0.55, 0.0)
	_caption_t = 0.0
	_quiet = CAPTION_T
	_banner_t = -1.0
	fx.clear_labels()
	card.settle()
	econ.toast.dismiss_prefix("")
	econ.toast.visible = false
	econ.fx.visible = false
	_cam_target = cave.center() + Vector2(0, -10)
	_cam_zoom = CAVE_ZOOM
	_zoom_punch = 0.35
	_shake_loose.call_deferred()
	crew._reach_dirty = true
	crew.rally = [Vector2i(33, CAVE_FLOOR), Vector2i(35, CAVE_FLOOR), Vector2i(33, BAND + 3), Vector2i(29, CAVE_FLOOR)]
	crew.diggers_haul = false   # the crew holds at the breach (and digs what you mark) instead of wandering off

## The falling roof smashes the iron boulder on the cave floor: its ore spills out at once as a pile
## the haulers can grab, so the first cave haul starts the moment the dust settles.
func _shake_loose() -> void:
	await get_tree().create_timer(0.55).timeout
	for c: Vector2i in BOULDER:
		if Game.world.is_solid(c):
			Game.world.apply_dig(c, 1.0e6, 99)
			await get_tree().create_timer(0.08).timeout

# ------------------------------------------------------------------ ui

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 11
	add_child(_ui)
	# a second upgrade axis: Strong Jaws (dig faster). Clay-rich Ochre is what pays for it.
	jaws = DigUpgradeCard.new()
	jaws.id = "jaws"
	jaws.compact = true
	jaws.position = Vector2(14, 1036)
	jaws.size = Vector2(330, 84)
	_ui.add_child(jaws)
	jaws.bought.connect(func(_l: int) -> void:
		fx.sfx.play("fanfare", 1.5, -8.0)
		var f := _front_cell()
		if f.x >= 0:
			fx.callout(WorldData.cell_to_pos(f) + Vector2(0, -16), "FASTER BITES!", Color(1, 0.88, 0.45)))
	card = DigUpgradeCard.new()
	card.position = Vector2(14, 1128)
	card.size = Vector2(446, 136)
	_ui.add_child(card)
	card.bought.connect(_on_bought)
	tools = DigToolBar.new()
	tools.position = Vector2(470, 1128)
	tools.size = Vector2(238, 136)
	_ui.add_child(tools)
	tools.mode_changed.connect(func(m: int) -> void:
		cam.drag_enabled = m == DigToolBar.PAN
		_follow = m != DigToolBar.PAN)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_ui.add_child(_overlay)

## A purchase is acknowledged on the card itself (it flips to "UNLOCKED"), with a chime and a small
## punch; the world then shows what it opened (locked hatch turns gold, diggers bite through).
func _on_bought(lvl: int) -> void:
	fx.sfx.play("fanfare", 1.3, -6.0)
	fx.punch(0.25, Vector2.ZERO)
	_show_opened(lvl)

## Show what a Mandibles level just opened: every tile of that tier near the dig front lights up in a
## gold wave rolling out from the front, a callout names the layer, and the camera glides to it if it
## is off screen. (Level I's moment is the cave breakthrough itself, so it only gets the wave.)
func _show_opened(lvl: int) -> void:
	var wd := Game.world
	var front := _front_cell()
	var from := front if front.x >= 0 else Vector2i(30, hud.deepest_row())
	_unlock_cells.clear()
	var nearest := Vector2i(-1, -1)
	var nd := INF
	for y in range(maxi(from.y - 30, wd.surface_y), mini(from.y + 30, wd.height - 1)):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if Tiles.tier(wd.get_tile(c)) == lvl and not cave.contains(c):
				_unlock_cells.append(c)
				var d := Vector2(c - from).length() + (0.0 if wd.has_flag(c, WorldData.FLAG_DESIGNATED) else 6.0)
				if d < nd:
					nd = d
					nearest = c
	if _unlock_cells.is_empty():
		return
	_unlock_t = 0.0
	_unlock_origin = WorldData.cell_to_pos(from)
	if nearest.x >= 0:
		crew.focus_row = nearest.y   # the diggers rush to the newly opened layer
		for a in crew.ants:
			var st: Dictionary = crew.st[a]
			if st.role == "dig" and (st.target as Vector2i).x >= 0 and (st.target as Vector2i).y < nearest.y:
				crew._release(a, st)
	if lvl >= 2 and nearest.x >= 0:
		var mat := Strata.material_name(wd.get_tile(nearest))
		fx.callout(WorldData.cell_to_pos(nearest) + Vector2(0, -16), "%s OPEN!" % mat.to_upper(), Color(1, 0.88, 0.45))
		if not _on_screen(WorldData.cell_to_pos(nearest), 0.15):
			_cam_target = WorldData.cell_to_pos(nearest) + Vector2(0, -30)
			_glide = 1.6

func _on_screen(p: Vector2, margin: float) -> bool:
	var sp := get_viewport().canvas_transform * p
	var vr := get_viewport_rect().size
	return sp.x > vr.x * margin and sp.x < vr.x * (1.0 - margin) and sp.y > vr.y * margin and sp.y < vr.y * (1.0 - margin)

## The dig front: the deepest tile a digger is working on (or about to), else the deepest marked tile
## the crew can reach. (-1, -1) when nothing is being dug.
func _front_cell() -> Vector2i:
	var best := Vector2i(-1, -1)
	for a in crew.ants:
		var st: Dictionary = crew.st[a]
		var t: Vector2i = st.target
		if st.role == "dig" and t.x >= 0 and t.y > best.y:
			best = t
	if best.x >= 0:
		return best
	for c in crew.designated:
		if c.y > best.y and not crew.unreachable.has(c) and Game.world.can_dig(c, Game.dig_tier):
			best = c
	return best

func _draw_overlay() -> void:
	var c := _overlay
	# first-time hint, above the bottom bar and clear of the depth gauge; gone after the first mark
	if not _marked_once and tools.mode == DigToolBar.MARK and _frame > 2 and not card.showing_need() and not jaws.showing_need():
		var hint := "Drag across earth to mark it for digging"
		var w := EconDraw.text_width(hint, 24)
		var r := Rect2(320 - w * 0.5 - 18, 980, w + 36, 50)
		EconDraw.panel(c, r, Color(0.05, 0.035, 0.025, 0.85), 14, Color(1, 0.8, 0.4, 0.5), 2)
		EconDraw.text(c, Vector2(r.position.x + 18, r.get_center().y), hint, 24, Color(1, 0.92, 0.78), 3)
	# jump-to-front button: only while the dig front is off screen
	if _jump_shown:
		var jr := _jump_rect
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 5.0)
		EconDraw.panel(c, jr.grow(-2.0 if _jump_down else 0.0), Color(0.11, 0.08, 0.06, 0.94), 20, Color(1, 0.8, 0.35, 0.6 + 0.4 * pulse), 3, 6)
		var ac := jr.position + Vector2(36, jr.size.y * 0.5)
		var below := _front_cell().y >= 0 and (get_viewport().canvas_transform * WorldData.cell_to_pos(_front_cell())).y > 640.0
		var d := 1.0 if below else -1.0
		c.draw_colored_polygon(PackedVector2Array([ac + Vector2(-13, -8 * d), ac + Vector2(13, -8 * d), ac + Vector2(0, 12 * d)]), Color(1, 0.85, 0.4))
		EconDraw.text(c, Vector2(jr.position.x + 62, jr.get_center().y), "DIG FRONT", 24, Color(1, 0.94, 0.8), 3)
	# "can't dig here" where a mark found nothing to dig
	for n in _nope:
		var k: float = n.t / 1.1
		var a := 1.0 - maxf(k - 0.6, 0.0) / 0.4
		var p: Vector2 = n.p + Vector2(sin(n.t * 50.0) * 6.0 * exp(-n.t * 8.0), -30.0 * minf(k * 3.0, 1.0))
		p.y = clampf(p.y, 120.0, 1000.0)   # stay clear of the top bar and the bottom controls
		var col := Color(1, 0.42, 0.32, a)
		c.draw_line(p + Vector2(-14, -14), p + Vector2(14, 14), col, 6.0)
		c.draw_line(p + Vector2(14, -14), p + Vector2(-14, 14), col, 6.0)
		var tw := EconDraw.text_width(n.text, 24)
		var tx := clampf(p.x - tw * 0.5, 12.0, 640.0 - tw)
		EconDraw.panel(c, Rect2(tx - 12, p.y + 22, tw + 24, 40), Color(0.12, 0.03, 0.02, 0.85 * a), 12, Color(1, 0.42, 0.32, 0.8 * a), 2)
		EconDraw.text(c, Vector2(tx, p.y + 42), n.text, 24, Color(1, 0.92, 0.86, a), 3, Color(0, 0, 0, a))
	# the breakthrough caption: the one big message of the moment
	if _caption_t >= 0.0 and _caption_t < CAPTION_T:
		var t := _caption_t
		var a2 := minf(t * 6.0, 1.0) * clampf((CAPTION_T - t) / 0.45, 0.0, 1.0)
		var sc := 1.0 + 0.6 * exp(-t * 9.0) * cos(t * 26.0)
		var y := 330.0
		var fs := int(66 * sc)
		var gold := Color(1, 0.86, 0.38, a2)
		c.draw_rect(Rect2(0, y - 70, 720, 150), Color(0.05, 0.03, 0.02, 0.45 * a2))
		EconDraw.text_c(c, Vector2(340, y - 6), "BREAKTHROUGH!", fs, gold, 12, Color(0.18, 0.07, 0.0, a2))
		EconDraw.text_c(c, Vector2(340, y + 52), "A sealed crystal cave lies open", 30, Color(1, 0.96, 0.88, a2 * minf(t * 3.0, 1.0)), 6, Color(0, 0, 0, a2))
	# autoplay finger
	if _finger_fade > 0.0:
		var a := _finger_fade
		c.draw_circle(_finger, 30, Color(1, 1, 1, 0.22 * a))
		c.draw_arc(_finger, 30, 0, TAU, 32, Color(1, 1, 1, 0.85 * a), 3.0)
		if _finger_down:
			c.draw_circle(_finger, 12, Color(1, 1, 1, 0.85 * a))
		if _finger2.x > -50:
			c.draw_circle(_finger2, 30, Color(1, 1, 1, 0.22 * a))
			c.draw_arc(_finger2, 30, 0, TAU, 32, Color(1, 1, 1, 0.85 * a), 3.0)
			c.draw_circle(_finger2, 12, Color(1, 1, 1, 0.85 * a))
	# stratum banner (held back while something bigger is on screen)
	if _banner_t >= 0.0 and _banner_t < 2.4 and _quiet <= 0.0 and _caption_t < 0.0:
		var t := _banner_t
		var a2 := minf(t * 5.0, 1.0) * (1.0 - maxf(t - 1.9, 0.0) / 0.5)
		var y := 330.0   # up in the sky/nest band: never over the dig front
		var col := _banner_col
		EconDraw.panel(c, Rect2(110, y - 50, 500, 100), Color(0.07, 0.05, 0.035, 0.85 * a2), 18, Color(col, a2), 3)
		EconDraw.text_c(c, Vector2(360, y - 14), _banner_title, 40, Color(col.lightened(0.3), a2), 6, Color(0, 0, 0, a2))
		EconDraw.text_c(c, Vector2(360, y + 24), _banner_sub, 24, Color(1, 0.95, 0.85, a2), 4, Color(0, 0, 0, a2))

# ------------------------------------------------------------------ designation input

func _unhandled_input(e: InputEvent) -> void:
	if _jump_shown and e is InputEventScreenTouch and e.index == 0 and (_jump_rect.has_point(e.position) or _jump_down):
		if e.pressed:
			_jump_down = true
		elif _jump_down:
			_jump_down = false
			if _jump_rect.grow(12).has_point(e.position):
				_jump_to_front()
		get_viewport().set_input_as_handled()
		return
	if tools.mode == DigToolBar.PAN:
		return
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			if card.get_global_rect().has_point(e.position) or tools.get_global_rect().has_point(e.position) or jaws.get_global_rect().has_point(e.position):
				return
			_drag_from = _screen_to_cell(e.position)
			_drag_to = _drag_from
			_press_pos = e.position
			_preview.queue_redraw()
		elif _drag_from.x >= 0:
			# a tap (finger barely moved) is judged where it went down, even if the camera drifted
			var to := _drag_from if e.position.distance_to(_press_pos) < 24.0 else _screen_to_cell(e.position)
			var n := _apply_rect(_drag_from, to, tools.mode == DigToolBar.MARK)
			if n == 0:
				_nope.append({"p": e.position, "t": 0.0, "text": _why_not(_drag_from, to)})
				fx.sfx.play("clink", 0.7, -8.0)
			_drag_from = Vector2i(-1, -1)
			_preview.queue_redraw()
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == 0 and _drag_from.x >= 0:
		_drag_to = _screen_to_cell(e.position)
		_preview.queue_redraw()
		get_viewport().set_input_as_handled()

func _screen_to_cell(p: Vector2) -> Vector2i:
	return WorldData.pos_to_cell(get_viewport().canvas_transform.affine_inverse() * p)

func _cell_to_screen(c: Vector2i) -> Vector2:
	return get_viewport().canvas_transform * WorldData.cell_to_pos(c)

## Can this cell take a mark (or an erase)?
func _markable(c: Vector2i) -> bool:
	var wd := Game.world
	return c.y >= wd.surface_y and wd.is_solid(c) and wd.get_tile(c) != Tiles.BEDROCK and not (cave.contains(c) and not cave.is_open)

func _why_not(a: Vector2i, b: Vector2i) -> String:
	if tools.mode == DigToolBar.ERASE:
		return "Nothing marked there"
	if maxi(a.y, b.y) < Game.world.surface_y:
		return "Can't dig the sky"
	return "Nothing to dig there"

## Mark (or erase) every diggable tile in the box. A plain tap on ore or root marks its whole vein.
func _apply_rect(a: Vector2i, b: Vector2i, on: bool) -> int:
	var wd := Game.world
	var targets: Array[Vector2i] = []
	if a == b and on and wd.get_tile(a) in [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER, Tiles.ROOT]:
		targets = _vein(a)
	else:
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
			for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
				targets.append(Vector2i(x, y))
	var n := 0
	for c in targets:
		if not _markable(c):
			continue
		if not on and not wd.has_flag(c, WorldData.FLAG_DESIGNATED):
			continue
		wd.set_flag(c, WorldData.FLAG_DESIGNATED, on)
		n += 1
		if on and not crew.designated.has(c):
			crew.designated.append(c)
		elif not on:
			crew.designated.erase(c)
	if on and n > 0:
		_marked_once = true
		fx.sfx.play("clink", 1.6, -12.0)
	crew._reach_dirty = true
	return n

## Connected tiles of the same deposit (8-way), capped so a tap never marks half the map.
func _vein(start: Vector2i) -> Array[Vector2i]:
	var wd := Game.world
	var t := wd.get_tile(start)
	var out: Array[Vector2i] = [start]
	var seen := {start: true}
	var head := 0
	while head < out.size() and out.size() < 24:
		var c := out[head]
		head += 1
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var nc := c + Vector2i(dx, dy)
				if not seen.has(nc) and wd.get_tile(nc) == t:
					seen[nc] = true
					out.append(nc)
	return out

func _draw_preview() -> void:
	_draw_unlock()
	if _drag_from.x < 0:
		return
	var ts := float(Tiles.TILE_SIZE)
	var lo := Vector2i(mini(_drag_from.x, _drag_to.x), mini(_drag_from.y, _drag_to.y))
	var hi := Vector2i(maxi(_drag_from.x, _drag_to.x), maxi(_drag_from.y, _drag_to.y))
	var col: Color = DigToolBar.COLORS[tools.mode]
	var any := false
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			if _markable(Vector2i(x, y)):
				any = true
				_preview.draw_rect(Rect2(Vector2(x, y) * ts, Vector2(ts, ts)), Color(col, 0.22))
	var box := Rect2(Vector2(lo) * ts, Vector2(hi - lo + Vector2i.ONE) * ts)
	if not any:
		col = Color(1, 0.35, 0.28)   # nothing here can be dug: say so while dragging
		_preview.draw_line(box.position, box.end, Color(col, 0.7), 1.5)
		_preview.draw_line(Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y), Color(col, 0.7), 1.5)
	_preview.draw_rect(box, col, false, 1.5)

## The "opened" wave: newly bitable tiles flash gold as a ring rolls out from the dig front.
func _draw_unlock() -> void:
	if _unlock_t < 0.0:
		return
	var ts := float(Tiles.TILE_SIZE)
	var front_r := _unlock_t * 320.0
	var fade := clampf((UNLOCK_T - _unlock_t) / 0.4, 0.0, 1.0)
	for c in _unlock_cells:
		if not Game.world.is_solid(c):
			continue
		var p := WorldData.cell_to_pos(c)
		var e := front_r - p.distance_to(_unlock_origin)
		if e < 0.0:
			continue
		var flash := exp(-e / 40.0)
		var r := Rect2(Vector2(c) * ts, Vector2(ts, ts))
		_preview.draw_rect(r, Color(1, 0.85, 0.35, (0.08 + 0.4 * flash) * fade))
		_preview.draw_rect(r, Color(1, 0.97, 0.8, (0.2 + 0.6 * flash) * fade), false, 1.0)

# ------------------------------------------------------------------ simulation

func _physics_process(delta: float) -> void:
	_frame += 1
	# hit-stop: a hard break freezes the colony for a few frames while the shake lands
	var frozen := fx.hitstop > 0.0
	crew.frozen = frozen
	colony.set_process(not frozen)
	crew.tick(delta)
	terrain.designation.unreachable = crew.unreachable
	hud.reach(crew.deepest_reach)
	if _frame % 20 == 0:
		crew.wanted = EconUpgrades.missing(EconUpgrades.next_cost("mandibles")) if not EconUpgrades.is_maxed("mandibles") else {}
	_warn_unreachable()
	_blocked_frames = _blocked_frames + 1 if crew.all_blocked() else 0
	_watch_strata()
	_follow_front(delta)

## Tell the player once per marked region that nobody can get to it yet.
func _warn_unreachable() -> void:
	if crew.unreachable.is_empty():
		return
	var key: Vector2i = crew.unreachable.keys()[0]
	if _unreach_warned.has(key):
		return
	for k in crew.unreachable:
		_unreach_warned[k] = true
	econ.toast.show_toast("No way in yet: dig a tunnel to it", "lock", Color("9fb6d8"), 2.4)

## Banner when the dig front first enters a new stratum.
func _watch_strata() -> void:
	# a stratum counts as reached once the dig touches its top (same rule as the depth panel's name)
	var b := Strata.band_at(hud.dig_depth())
	if b > _band_seen:
		_band_seen = b
		_banner_title = Strata.BANDS[b][1].to_upper()
		var g := hud.next_gate(hud.deepest_row())
		var to := "" if g.is_empty() else ": open down to %.1f m" % Strata.meters(int(g[0]) - Game.world.surface_y)
		_banner_sub = "Reached at %.1f m%s" % [Strata.meters(Strata.BANDS[b][0]), to]
		_banner_col = (Strata.BANDS[b][3] as Color).lightened(0.45)
		_banner_t = 0.0
		fx.sfx.play("chime", 0.7, -2.0)

## The camera keeps the dig front in view. Autoplay frames it tightly (and the cave once it opens);
## by hand it is a gentle follow: it only drifts when the front sinks out of the middle of the screen
## and the player isn't touching. PAN mode turns it off; the DIG FRONT button brings it back.
func _follow_front(delta: float) -> void:
	_jump_shown = false
	var ts := float(Tiles.TILE_SIZE)
	var front := _front_cell()
	if _glide > 0.0:
		_glide -= delta
	elif front.x >= 0 and _follow:
		var fy := float(front.y) * ts
		if Game.autoplay:
			# ride just above the front, so the ground it is plunging into fills the lower screen
			# (inside the cave, keep the whole hollow framed until the front drops below its floor)
			if cave.is_open and front.y <= CAVE_FLOOR + 3:
				_cam_target = Vector2(30.5 * ts, cave.center().y - 10.0)
			else:
				_cam_target = Vector2(30.5 * ts, fy + 1.0 * ts)
		elif not _finger_touching():
			# only drift when the front sinks below (or rises above) the comfortable middle band,
			# then ease until it is back near the middle
			var sy := (get_viewport().canvas_transform * Vector2(0, fy)).y
			if sy > 820.0 or sy < 200.0:
				_cam_target = Vector2(cam.position.x, fy - 2.0 * ts)
				_easing = true
			elif not _easing or cam.position.distance_to(_cam_target) < 3.0:
				_easing = false
				_cam_target = cam.position
	if front.x >= 0 and not Game.autoplay and not _on_screen(WorldData.cell_to_pos(front), 0.04):
		_jump_shown = true
	if not Game.autoplay and _glide <= 0.0 and (not _follow or _finger_touching()):
		_cam_target = cam.position   # the player has the camera
		return
	_zoom_punch = maxf(_zoom_punch - delta * 0.9, 0.0)
	cam.position = cam.position.lerp(_cam_target, minf(delta * (2.6 if Game.autoplay else 2.4), 1.0))
	if Game.autoplay:
		var z := lerpf(cam.zoom.x, _cam_zoom + _zoom_punch * _zoom_punch * 1.2, minf(delta * 2.0, 1.0))
		cam.set_zoom_level(z)
	cam.clamp_to_bounds()

func _finger_touching() -> bool:
	return _drag_from.x >= 0 or cam._touches.size() >= 2   # marking, or pinching

func _jump_to_front() -> void:
	var f := _front_cell()
	if f.x < 0:
		return
	_cam_target = WorldData.cell_to_pos(f) + Vector2(0, -2.0 * Tiles.TILE_SIZE)
	_glide = 1.2
	fx.sfx.play("clink", 1.4, -10.0)

func _process(delta: float) -> void:
	if fx.hitstop <= 0.0:
		if _banner_t >= 0.0 and _caption_t < 0.0 and _quiet <= 0.0:
			_banner_t += delta   # a banner waits its turn behind the breakthrough caption
		if _caption_t >= 0.0:
			_caption_t += delta
			if _caption_t > CAPTION_T:
				_caption_t = -1.0
	if _quiet > 0.0:
		_quiet -= delta
		if _quiet <= 0.0:
			econ.toast.visible = true
			econ.fx.visible = true
	for i in range(_nope.size() - 1, -1, -1):
		_nope[i].t += delta
		if _nope[i].t > 1.1:
			_nope.remove_at(i)
	if not _finger_down:
		_finger_fade = maxf(_finger_fade - delta * 3.0, 0.0)
	if _unlock_t >= 0.0:
		_unlock_t += delta
		if _unlock_t > UNLOCK_T:
			_unlock_t = -1.0
		_preview.queue_redraw()
	_overlay.queue_redraw()

# ------------------------------------------------------------------ autoplay scenario

func _run_script() -> void:
	# 0. overview: the whole loam column down to the slate shelf; mark one long shaft down to it
	_plan_view(NEST.y + 2, BAND + 6)
	await _wait(40)
	await _drag(Vector2i(SHAFT_X, NEST.y + 3), Vector2i(SHAFT_X + 2, BAND), 24)
	# 1. the plunge: the camera dives with the dig front as the loam slumps away under the bites
	await _wait(8)
	_dive()
	# 1b. the player bites in too: strikes on the beat tear through the soft loam (PERFECT x2)
	await _wait(50)
	await _strike_front(7, 30)
	# 2. diggers reach the shelf and bounce off while the haulers bank the spoil; buy once both happened
	while _frame < 1200 and not (card.affordable() and (_blocked_frames > 12 or hud.deepest_row() >= BAND - 2)):
		await get_tree().physics_frame
	# the player's own jaws ring off the slate: TOO HARD (the gate is felt in the hand)
	await _tap(_cell_to_screen(Vector2i(SHAFT_X + 1, BAND - 1)))
	await _wait(20)
	while not card.affordable() and _frame < 1500:
		await get_tree().physics_frame
	await _tap(card.center_global())
	# 3. now the slate takes a bite: the player hammers the shelf on the beat alongside the diggers
	#    (cracks spread, chips fly, each strike thuds) -> breakthrough (plays itself)
	await _wait(24)
	while _frame < 760 and not cave.is_open:
		if not await _strike_front(1, 30):
			await _wait(4)
	await _wait(30)
	while _caption_t >= 0.0:
		await get_tree().physics_frame
	# 4. mark the cave's iron (a tap marks a whole vein)...
	for v: Vector2i in _tap_spots:
		if not Game.world.is_solid(v):
			continue
		await _tap(_cell_to_screen(v))
		await _wait(3)
	# 5. ...then pull back: all of Ochre Clayrun lies open under the cave now. Mark a long run down
	#    through it and dive again
	_plan_view(CAVE_FLOOR - 4, CAVE_FLOOR + 62)
	await _wait(36)
	await _drag(Vector2i(29, CAVE_FLOOR), Vector2i(31, CAVE_FLOOR + 56), 20)
	await _wait(6)
	_dive()
	var jaws_tapped := false
	# 6. (past the showcase window) keep plunging to the amber crust, buy Mandibles II with the cave's
	#    iron and Ochre's stone, and open the next 9 m into Slatebone Deeps
	while _frame < 2400 and crew.designated.size() > 12:
		await get_tree().physics_frame
		if strike.energy >= 3.0 and _caption_t < 0.0:
			await _strike_front(2, 30)   # the player's jaws keep the plunge going
		if jaws.affordable() and Game.level("jaws") == 0 and _caption_t < 0.0 and not jaws_tapped:
			jaws_tapped = true
			await _tap(jaws.center_global())   # Ochre's clay pays for Strong Jaws: faster bites, deeper slumps
	await _mark_run(CAVE_FLOOR + 57, CRUST + 1)
	while _frame < 3600 and not card.affordable():
		await get_tree().physics_frame
		if strike.energy >= 3.0:
			await _strike_front(2, 30)
	if card.affordable():
		await _tap(card.center_global())
		await _wait(30)
		await _mark_amber()
		await _mark_run(CRUST + 2, WALL + 1)
		while _frame < 5000:
			await get_tree().physics_frame
			if strike.energy >= 3.0:
				await _strike_front(2, 30)

## Right after Mandibles II: the amber nodules glinting beside the shaft are now bitable - tap each one
## (a tap marks its whole nodule) so the crew cracks them open next.
func _mark_amber() -> void:
	var wd := Game.world
	var seen := {}
	var front := Vector2i(30, hud.deepest_row())
	for y in range(maxi(front.y - 40, wd.surface_y), mini(front.y + 12, wd.height - 1)):
		for x in range(18, 44):
			var c := Vector2i(x, y)
			if seen.has(c) or wd.get_tile(c) != Tiles.ORE_AMBER:
				continue
			var open := false
			for v in _vein(c):
				seen[v] = true
				open = open or strike._reachable_face(v) != Vector2i(-99, -99)
			if not open:
				continue   # buried nodules wait until a tunnel passes them
			if _on_screen(WorldData.cell_to_pos(c), 0.1):
				await _tap(_cell_to_screen(c))
				await _wait(4)
			else:
				_apply_rect(c, c, true)

## Tap the dig front `n` times, `gap` frames apart (30 = on the beat: PERFECT). False if no face found.
func _strike_front(n: int, gap: int) -> bool:
	var any := false
	for i in n:
		var best := Vector2i(-1, -1)
		for c: Vector2i in crew.designated:
			if c.y > best.y and strike._face_ok(c) and Game.world.can_dig(c, Game.dig_tier):
				best = c
		if best.x < 0 or strike._reachable_face(best) == Vector2i(-99, -99):
			return any
		await _tap(_cell_to_screen(best))
		any = true
		await _wait(gap - 5)
	return any

## Pull the camera back to frame rows [r0, r1] for marking a long run (no auto-follow meanwhile).
func _plan_view(r0: int, r1: int) -> void:
	var ts := float(Tiles.TILE_SIZE)
	_follow = false
	_cam_zoom = PLAN_ZOOM
	_cam_target = Vector2(30.5 * ts, (r0 + r1) * 0.5 * ts + 40.0)

## Zoom back in and ride the dig front down.
func _dive() -> void:
	_follow = true
	_cam_zoom = ZOOM

## Mark a 3-wide run from row r0 to r1 (r1 may lie below the screen: the drag is done in screen pieces).
func _mark_run(r0: int, r1: int) -> void:
	var y := r0
	while y <= r1:
		var y1 := mini(y + 50, r1)
		_plan_view(y - 4, y1 + 4)
		await _wait(40)
		await _drag(Vector2i(29, y - 1), Vector2i(31, y1), 16)
		y = y1 + 1
	await _wait(6)
	_dive()

func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

func _touch(pos: Vector2, pressed: bool, index := 0) -> void:
	var t := InputEventScreenTouch.new()
	t.index = index
	t.position = pos
	t.pressed = pressed
	Input.parse_input_event(t)
	if index == 1:
		_finger2 = pos if pressed else Vector2(-100, -100)
		return
	_finger = pos
	_finger_down = pressed
	_finger_fade = 1.0

func _drag(a: Vector2i, b: Vector2i, frames: int) -> void:
	_touch(_cell_to_screen(a), true)
	var last := _cell_to_screen(a)
	for i in frames:
		await get_tree().physics_frame
		var p := _cell_to_screen(a).lerp(_cell_to_screen(b), float(i + 1) / frames)
		_drag_event(p, p - last)
		last = p
		_finger = p
	await _wait(4)
	_touch(_cell_to_screen(b), false)

func _drag_event(p: Vector2, rel: Vector2, index := 0) -> void:
	var d := InputEventScreenDrag.new()
	d.index = index
	d.position = p
	d.relative = rel
	Input.parse_input_event(d)

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _wait(5)
	_touch(p, false)
