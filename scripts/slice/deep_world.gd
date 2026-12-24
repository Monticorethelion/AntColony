class_name SliceDeep
extends Node
## The deep world below the Cinder Mantle: ten more bands (SliceDeepBands) behind Mandibles VI .. XV, down
## to the Heart of the Earth ~590 m below the surface. The world is STREAMED: it starts 606 rows tall and
## grows a chunk (128 rows) at a time whenever the colony's deepest tunnel gets within LOOKAHEAD rows of
## the bottom, so a phone only ever holds (and simulates) the ground the colony has come near.
## Each growth: SliceDeepGen writes the rows (+ lakes, vaults), the band's rock atlases are made, then
## WorldData.finish_grow() lets every per-cell system extend itself (nav, water, fog, frontier, glow, map).
## Also owns: deep gate goals and arrival cards, double pay for each band's specialty, the extra upgrade
## tiers (Mandibles VI.., Jaws, Loads, Lanterns, Pumps), milestone callouts every 50 m, the deepest-ever
## record (user://deep_record.cfg), and the depth gauge's view of the core far below.

const LOOKAHEAD := 240            ## rows kept generated below the deepest tunnel
const MILESTONE_M := 50.0         ## a callout every this many metres
const RECORD_PATH := "user://deep_record.cfg"
const NAV_WINDOW := 1280          ## rows of AStar grid kept round the dig front (ColonyNav windowed mode)

var m: Node                       ## main.gd
var world: WorldData
var gen := SliceDeepGen.new()
var record_m := 0.0               ## deepest ever reached (metres), across runs
var _record_start := 0.0
var _record_saved := 0.0
var _keep_record := true
var _layer_k := 0                 ## next deep band whose arrival card is due
var _mile := 1                    ## next milestone (x MILESTONE_M)
var _t := 0.0
var _ui: Control
var _clock := 0.0
var _grows := 0
var _grow_ms := 0.0
var _tgen := 0.0
var _tsys := {}   ## (--deep-log) ms per system in the last growth

static func attach(main: Node) -> SliceDeep:
	var d := SliceDeep.new()
	d.name = "DeepWorld"
	main.add_child(d)
	d._setup(main)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--perf-probe"):
			var p := SliceDeepPerf.new()
			p.name = "PerfProbe"
			d.add_child(p)
			p.start(main, float(arg.trim_prefix("--perf-probe=")) if arg.contains("=") else 5.0)
	return d

func _setup(main: Node) -> void:
	m = main
	world = m.world
	var surf := world.surface_y
	# --- strata: the deep bands' tints / looks / names, textures sized for the whole way to the core
	if not Strata.EXTRA_NAMES.has(int(SliceDeepBands.BANDS[0]["gate_tile"])):   # once per process (statics)
		for row: Array in SliceDeepBands.strata_rows(surf):
			Strata.BANDS.append(row)
	for b: Dictionary in SliceDeepBands.BANDS:
		Strata.EXTRA_NAMES[int(b["gate_tile"])] = str(b["gate_name"]).capitalize()
		EconGoal.LAYER[int(b["tier"])] = str(b["gate_name"])
		EconRevealCard.layer_names[int(b["tier"])] = str(b["name"])   # shop "Opens ..." line: the band may not be generated yet
	_restrata()
	_extend_upgrades()
	m.terrain.build_ms = 6.0   # a camera jump builds its chunks over a few frames, not ~20 in one
	# --- the depth gauge spans the whole way down to the core (sqrt: the near layers stay readable)
	m.hud.gauge_rows = SliceDeepBands.CORE_BOTTOM - 2 - surf
	m.hud.gauge_pow = 0.5
	m.hud.scan_back = 160
	m.econ.frontier.flood_top = _flood_top
	EconGoal.far_gate = _far_gate
	EconUpgrades.gate_why = _held_why
	EconUpgrades.price_hook = _price
	# --- deep glow zones (the mantle's lava light stops at gate VI)
	var zones: Array = SliceDeepGlow.ZONES
	if not zones.is_empty():
		zones[zones.size() - 1][1] = int(SliceDeepBands.BANDS[0]["gate"]) - 1
	for i in SliceDeepBands.BANDS.size():
		var b: Dictionary = SliceDeepBands.BANDS[i]
		zones.append([int(b["gate"]) + 2, SliceDeepBands.last_row(i), str(b["glow"])])
	# --- the stream
	gen.setup(m.sw, world)
	# nav: the AStar grids cover the main world + a window round the dig front (ColonyNav windowed mode)
	if Game.nav != null and Game.nav.world == world:
		Game.nav.enable_window(SliceDeepBands.FIRST_ROW + SliceDeepGen.CHUNK, NAV_WINDOW)
	world.grown.connect(_on_grown)
	var want := SliceDeepBands.FIRST_ROW + SliceDeepGen.CHUNK
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-bore="):   # late game's dev bore digs this deep: have it generated
			want = maxi(want, int(arg.trim_prefix("--dev-bore=")) + LOOKAHEAD)
	_grow_to(want)
	if want > SliceDeepBands.FIRST_ROW + SliceDeepGen.CHUNK:
		(func() -> void: m.hud.reach(want - LOOKAHEAD)).call_deferred()   # the dev bore counts as dug
		if Game.nav != null and Game.nav.split > 0:
			Game.nav.track(want - LOOKAHEAD, true)
		while _layer_k < SliceDeepBands.BANDS.size() and want - LOOKAHEAD >= int(SliceDeepBands.BANDS[_layer_k]["gate"]) + 3:
			_layer_k += 1   # bands the dev bore passed count as entered (no arrival cards)
	world.tile_dug.connect(_on_dug)
	world.tile_dug.connect(_on_dug_yield, CONNECT_DEFERRED)
	for a in OS.get_cmdline_user_args():   # dev screenshots: main clamped --cam-cell to the 480-row world; re-aim now it is deeper
		if a.begins_with("--cam-cell="):
			var xy := a.trim_prefix("--cam-cell=").split(",")
			m.cam.position = (Vector2(float(xy[0]), float(xy[1])) + Vector2(0.5, 0.5)) * float(Tiles.TILE_SIZE)
			m.cam.clamp_to_bounds()
	# --- the deepest-ever record (not touched by bots / dev runs)
	var args := OS.get_cmdline_user_args()
	_keep_record = not Game.autoplay and not args.has("--pacing-bot")
	for a in args:
		if a.begins_with("--dev-"):
			_keep_record = false
	var cf := ConfigFile.new()
	if FileAccess.file_exists(RECORD_PATH) and cf.load(RECORD_PATH) == OK:
		record_m = int(cf.get_value("deep", "record_dm", 0)) / 10.0
	_record_start = record_m
	_record_saved = record_m
	# --- UI: the core on the depth gauge, milestone ticks, the record marker
	var layer := CanvasLayer.new()
	layer.layer = m.hud.layer
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	layer.add_child(_ui)

## The terrain shader's strata / look textures for the full depth (they are sampled by world y, so they
## never need rebuilding as the world grows), handed to the terrain and every sealed cave's paint.
func _restrata() -> void:
	var proxy := WorldData.new(1, SliceDeepBands.CORE_BOTTOM, world.surface_y)
	var tint := ImageTexture.create_from_image(Strata.tint_image(proxy))
	var looks := ImageTexture.create_from_image(Strata.look_image(proxy))
	var wh := float(SliceDeepBands.CORE_BOTTOM * Tiles.TILE_SIZE)
	var mt: ShaderMaterial = m.terrain.material_terrain
	mt.set_shader_parameter("strata", tint)
	mt.set_shader_parameter("looks", looks)
	mt.set_shader_parameter("world_h", wh)
	var seals: Array = [m.cave]
	seals.append_array(m.pockets.breaches)
	for b: DigCaveBreach in seals:
		_fix_seal(b)

func _fix_seal(b: DigCaveBreach) -> void:
	if b._seal_mat == null:
		return
	b._seal_mat.set_shader_parameter("strata", m.terrain.material_terrain.get_shader_parameter("strata"))
	b._seal_mat.set_shader_parameter("world_h", float(SliceDeepBands.CORE_BOTTOM * Tiles.TILE_SIZE))

## Frontier flood window: at tier >= 5 everything above the NEXT (still locked) gate is open or
## diggable, so the sealed flood only walks from there down (it used to start at the tier's own gate and
## walk the whole band: 75-120 ms on every chunk the world grew, deep down).
func _flood_top(tier: int) -> int:
	if tier < 5:
		return 0
	var b := SliceDeepBands.by_tier(tier + 1)
	if b.is_empty():
		b = SliceDeepBands.by_tier(tier)
	return 0 if b.is_empty() else maxi(int(b["gate"]) - 2, 0)

## A deep gate for the goal line: it runs the whole width of the world, so the way is straight down.
func _far_gate(tier: int) -> Dictionary:
	var b := SliceDeepBands.by_tier(tier)
	if b.is_empty():
		return {}
	var row := int(b["gate"])
	var x: int = m._front.x if m._front.x >= 0 else SliceWorld.SHAFT_X
	return {"cell": Vector2i(x, row), "earth": maxi(row - deepest_row() - 1, 0)}

# ------------------------------------------------------------------ upgrades

## Mandibles VI .. XV, and the colony works that scale with them (all paid by the deep bands' yields).
func _extend_upgrades() -> void:
	var mc: Array = []
	var md: Array = []
	var jc: Array = []
	var jd: Array = []
	var jn: Array = []
	var lc: Array = []
	var ld: Array = []
	var ln: Array = []
	var bc: Array = []
	var bd: Array = []
	var lnc: Array = []
	var lnd: Array = []
	var lnn: Array = []
	for b: Dictionary in SliceDeepBands.BANDS:
		var k := int(b["tier"])
		mc.append(SliceDeepBands.mandibles_cost(k))
		md.append("Break the %s" % str(b["gate_name"]))
		# Strong Jaws VII.. / Bigger Loads VII..: one more tier sold with each deep Mandibles
		jc.append(SliceDeepBands.jaws_cost(k))
		jd.append("Dig %sx as fast" % _num(snappedf(EconUpgrades.dig_power_for(k + 1, k), 0.1)))
		jn.append(k)
		lc.append(SliceDeepBands.jaws_cost(k, true))
		ld.append("Haulers carry %d loads" % (k + 2))
		ln.append(k)
		# Glow Lanterns V..: light each deep band once it is open, paid in that band's own riches
		lnc.append(SliceDeepBands.lantern_cost(k))
		lnd.append("Light %s" % str(b["name"]))
		lnn.append(k)
	EconUpgrades.EXTRA["mandibles"] = {"cost": mc, "desc": md, "needs": []}
	EconUpgrades.EXTRA["jaws"] = {"cost": jc, "desc": jd, "needs": jn}
	EconUpgrades.EXTRA["loads"] = {"cost": lc, "desc": ld, "needs": ln}
	EconUpgrades.EXTRA["lanterns"] = {"cost": lnc, "desc": lnd, "needs": lnn}
	# Bore Pumps IV..VI: the Aquifer's sea and below
	EconUpgrades.EXTRA["pumps"] = {"cost": [{"iron": 60, "clay": 40, "fungus": 20}, {"iron": 80, "stone": 60, "amber": 30},
		{"iron": 110, "amber": 50, "stone": 60}], "desc": ["Pumps a whole flooded hall", "Pumps a sea cave dry", "Pumps the deep bore bone dry"],
		"needs": [8, 10, 12]}

static func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v

# ------------------------------------------------------------------ streaming

func _process(delta: float) -> void:
	_clock += delta
	if Game.nav != null and Game.nav.split > 0:
		Game.nav.step()   # the next nav window / gap tree, a slice per frame
	# stage the next chunk's rows a few per frame, well before the dig needs them
	if world.height < SliceDeepBands.CORE_BOTTOM:
		var y0 := _next_chunk_y0()
		if gen.stage_y0 != y0:
			if deepest_row() + LOOKAHEAD + SliceDeepGen.CHUNK > world.height:
				gen.begin(y0, mini(y0 + SliceDeepGen.CHUNK, SliceDeepBands.CORE_BOTTOM))
		elif not gen.staged():
			gen.step(STAGE_ROWS)
	_t -= delta
	if _t <= 0.0:
		_t = 0.25
		var deepest := deepest_row()
		if deepest + LOOKAHEAD > world.height and world.height < SliceDeepBands.CORE_BOTTOM and gen.staged():
			_grow_chunk()   # one chunk per tick at most, from rows staged over earlier frames
		_tick_record(deepest)
		if Game.nav != null and Game.nav.split > 0:
			Game.nav.track(deepest)
		# water only moves near the dig front (and in the main world's top bands, as before): the
		# aquifers far above / below freeze where they stand until the colony comes back near them
		if deepest > int(SliceDeepBands.BANDS[0]["gate"]):
			m.sim.keep_top = int(SliceWorld.GATES[4][0])
			m.sim.set_band(Vector2i(deepest - 160, deepest + 120) / 16 * 16)
		else:
			m.sim.set_band(Vector2i(-1, -1))
	_ui.queue_redraw()

## Deepest row the colony has dug (or the dev bore / the live dig front).
func deepest_row() -> int:
	var d: int = m.hud.deepest_row()
	if m._front.x >= 0:
		d = maxi(d, m._front.y)
	return d

func _grow_to(rows: int) -> void:
	rows = mini(rows, SliceDeepBands.CORE_BOTTOM)
	while world.height < rows:
		_grow_chunk()

const STAGE_ROWS := 6    ## staged rows per frame (a chunk is ready ~22 frames after it is begun)

## First row of the next chunk: chunks are aligned to FIRST_ROW, so the first one also rewrites the
## old world's bedrock rim.
func _next_chunk_y0() -> int:
	return SliceDeepBands.FIRST_ROW if world.height < SliceDeepBands.FIRST_ROW + SliceDeepGen.CHUNK else world.height

func _grow_chunk() -> void:
	var t0 := Time.get_ticks_usec()
	var old_h := world.height
	var y0 := _next_chunk_y0()
	var y1 := mini(y0 + SliceDeepGen.CHUNK, SliceDeepBands.CORE_BOTTOM)
	if gen.stage_y0 != y0:
		gen.begin(y0, y1)
	if not gen.staged():
		gen.step(y1 - y0)   # (start-up / dev bore: no time to stage ahead)
	for i in SliceDeepBands.BANDS.size():   # rock atlases of every band this chunk touches
		var b: Dictionary = SliceDeepBands.BANDS[i]
		if int(b["gate"]) < y1 + 2 and SliceDeepBands.last_row(i) >= y0 - 2:
			SliceDeepTiles.register_band(m.terrain.tex, b)
	var ta := Time.get_ticks_usec()
	world.grow_rows(y1)
	gen.commit()
	_tgen = (Time.get_ticks_usec() - ta) / 1000.0
	# flooded caves start full and at rest: every cell holds the mass of its depth below the cave's
	# surface (the same in a whole row, so nothing flows sideways and the sim leaves them asleep)
	var lake_cells := 0
	if not gen.new_lakes.is_empty():
		var wm := world.water
		for cells: Array in gen.new_lakes:
			var top := 1 << 30
			for c: Vector2i in cells:
				top = mini(top, c.y)
			for c: Vector2i in cells:
				wm[world.idx(c)] = rest_mass(c.y - top)
			lake_cells += cells.size()
		world.water = wm
	var tf := Time.get_ticks_usec()
	world.finish_grow(old_h)
	_tsys["all_listeners"] = (Time.get_ticks_usec() - tf) / 1000.0
	for p in gen.new_pockets:
		var b2: DigCaveBreach = m.pockets.add(p)
		_fix_seal(b2)
	_grows += 1
	_grow_ms = (Time.get_ticks_usec() - t0) / 1000.0
	if OS.get_cmdline_user_args().has("--deep-log"):
		print("DEEP   gen %.1f ms, %s" % [_tgen, _tsys])
		print("DEEP grew %d -> %d rows in %.1f ms (%d lake cells, %d vaults)" % [old_h, world.height, _grow_ms, lake_cells, gen.new_pockets.size()])

## Mass a full cell `k` rows under a still water surface holds at rest in FluidSim: each cell holds what
## FluidSim._stable gives it over the one above (m[k+1] = MAX + m[k] * C / MAX), so it saturates just
## above MAX instead of growing with depth; a body filled this way has nothing left to settle.
static func rest_mass(k: int) -> float:
	var mm := FluidSim.MAX_MASS
	for i in k:
		mm = FluidSim.MAX_MASS + mm * FluidSim.MAX_COMPRESS / FluidSim.MAX_MASS
	return mm

## Every per-cell system that does not listen to WorldData.grown itself.
func _on_grown(old_h: int) -> void:
	var t0 := Time.get_ticks_usec()
	m.econ.frontier.on_world_grown(old_h)
	var t1 := Time.get_ticks_usec()
	m.minimap.on_world_grown(old_h)
	var t2 := Time.get_ticks_usec()
	m.deep_glow.on_world_grown(old_h)
	_tsys = {"frontier": (t1 - t0) / 1000.0, "minimap": (t2 - t1) / 1000.0}
	# terrain chunks that showed the old bottom rim (or ran past it) are rebuilt when next seen
	var tv: TerrainView = m.terrain
	var r0 := maxi(old_h - 3, 0) / TerrainView.CHUNK
	var r1 := old_h / TerrainView.CHUNK
	for k: Vector2i in tv._chunks.keys():
		if k.y >= r0 and k.y <= r1:
			(tv._chunks[k].sprite as Sprite2D).queue_free()
			tv._chunks.erase(k)
	var ts := float(Tiles.TILE_SIZE)
	m.cam.bounds = Rect2(0, -220, world.width * ts + 22.0, world.height * ts + 220 + JobsBar.PANEL_H / 2.2)   # (main.gd's PLAY_ZOOM)

# ------------------------------------------------------------------ digging into the deep

func _on_dug(c: Vector2i, old: int) -> void:
	var tier := Tiles.tier(old)
	if tier >= 6:
		var b := SliceDeepBands.by_tier(tier)
		if not b.is_empty() and c.y >= int(b["gate"]) + 1 and int(b["gate_tile"]) == old:
			m.econ.goal.finish_break(tier)
	while _layer_k < SliceDeepBands.BANDS.size() and c.y >= int(SliceDeepBands.BANDS[_layer_k]["gate"]) + 3:
		var bd: Dictionary = SliceDeepBands.BANDS[_layer_k]
		_layer_k += 1
		m.late.arrive(str(bd["name"]).to_upper(), str(bd["line"]), (bd["gauge"] as Color).lightened(0.25))
		m.fx.sfx.play("fanfare", 0.9, 0.0)

## Deep bands' specialties pay double (the main world's BiomeYield rule, carried down past its map).
func _on_dug_yield(c: Vector2i, old: int) -> void:
	if not Tiles.DROP.has(old) or Game.pickups == null:
		return
	var spec := SliceDeepBands.spec_of_row(c.y)
	var res: String = Tiles.DROP[old][0]
	if not spec.has(res):
		return
	var extra := int(Tiles.DROP[old][1])
	for i in range(Game.pickups.items.size() - 1, -1, -1):
		var it: Dictionary = Game.pickups.items[i]
		if it.cell == c and it.res == res:
			it.amount = int(it.amount) + extra
			return

## Arrival cards still to come (bands reached so far, for the lantern goals).
## Deep Mandibles are paid from the band above, so tier T (7+) is sold once band T-1 has been entered.
func _held_why(id: String) -> String:
	if id != "mandibles":
		return ""
	var t := Game.level("mandibles") + 1
	if t < 7 or t > SliceDeepBands.max_tier() or _layer_k >= t - 6:
		return ""
	return "Reach the %s first" % str(SliceDeepBands.by_tier(t - 1)["name"])

## Deep Jaws / Loads tiers (level 7+, tier T = level - 1) the colony has passed by: priced in the band
## it is in now, so a colony that skipped one can still catch up (EconUpgrades.price_hook).
func _price(id: String, lvl: int) -> Dictionary:
	if (id != "jaws" and id != "loads") or lvl <= 6:
		return {}
	var tier := lvl - 1
	var now := 5 + _layer_k   # the deepest band entered (VI = 1 band entered)
	if now <= tier or SliceDeepBands.by_tier(now).is_empty():
		return {}
	return SliceDeepBands.catch_up_cost(tier, id == "loads", now)

func reached() -> int:
	return _layer_k

# ------------------------------------------------------------------ milestones + record

func _tick_record(deepest: int) -> void:
	var meters := Strata.meters(float(deepest - world.surface_y + 1))
	if meters >= _mile * MILESTONE_M:
		_mile = int(meters / MILESTONE_M) + 1   # a big jump (dev bore, long tunnel) calls out only the newest mark
		var mm := (_mile - 1) * MILESTONE_M
		var core := Strata.meters(SliceDeepBands.HEART_C.y - world.surface_y)
		var togo := maxf(core - mm, 0.0)
		var best := mm > _record_start + 0.05 and _record_start > 0.0
		var text := "%d m down! %d m to the Heart%s" % [int(mm), int(togo), "  -  new record!" if best else ""]
		MsgLine.say(text, MsgLine.HIGH, 3.4, Color("ffd27a"), "check")
		m.fx.sfx.play("chime", 0.8 if int(mm) % 100 == 0 else 1.1, -2.0)
	if meters > record_m:
		record_m = meters
		if _keep_record and record_m - _record_saved >= 5.0:
			_save_record()

func _save_record() -> void:
	_record_saved = record_m
	var cf := ConfigFile.new()
	cf.set_value("deep", "record_dm", roundi(record_m * 10.0))   # decimetres: a clean int in the file
	cf.save(RECORD_PATH)

func _exit_tree() -> void:
	if _keep_record and record_m > _record_saved + 0.05:
		_save_record()

## Draws on the depth gauge: a tick every 50 m, the record marker, the core glowing at the bottom.
func _draw_ui() -> void:
	var hud: DepthHud = m.hud
	if hud == null or m.menu.is_open():
		return
	var c := _ui
	var gx: float = hud.gauge_x
	var gw: float = hud.gauge_w
	var surf := world.surface_y
	var per := MILESTONE_M / Strata.METERS_PER_TILE
	var k := 1
	while k * per < SliceDeepBands.CORE_BOTTOM:
		var y: float = hud._row_to_gauge(surf + k * per)
		var big := k % 2 == 0
		c.draw_line(Vector2(gx - (7.0 if big else 4.0), y), Vector2(gx, y), Color(1, 0.95, 0.8, 0.55 if big else 0.35), 1.5)
		k += 1
	if record_m > 0.5:
		var yr: float = hud._row_to_gauge(surf + record_m / Strata.METERS_PER_TILE)
		c.draw_colored_polygon(PackedVector2Array([Vector2(gx - 12, yr - 6), Vector2(gx - 3, yr), Vector2(gx - 12, yr + 6)]), Color(0.7, 0.95, 1.0, 0.9))
	var yc: float = hud._row_to_gauge(SliceDeepBands.HEART_C.y)
	var p := Vector2(gx + gw * 0.5, yc)
	var pulse := 0.5 + 0.5 * sin(_clock * 2.4)
	c.draw_circle(p, 13.0 + 3.0 * pulse, Color(1, 0.6, 0.15, 0.25 + 0.15 * pulse))
	c.draw_circle(p, 9.0, Color(1, 0.72, 0.25))
	c.draw_circle(p, 5.0, Color(1, 0.95, 0.7))
