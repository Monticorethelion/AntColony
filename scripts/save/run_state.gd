class_name RunState
## The whole run as plain data, and back onto a freshly built main scene.
##   pack(m)       the run of main scene `m` as a Dictionary (cheap: the big grids are only copied once one side changes)
##   unpack(m, d)  puts it into a main scene whose _ready() has just built a new colony
##
## Most systems are lists of variable names (the tables below): to keep one more variable, add its name.
## A threat needs no list: all its own variables are kept (THREAT_SKIP names the exceptions), so a new
## threat or a new clock is saved by itself.
##
## Not kept, because it is only for show or finds itself again: particles, messages, camera glides, the
## paths ants walk, claims, the front crew and nest life, trails, and the colony's own dig orders.
##
## Events in progress go on exactly where they were: the storm with its rain time, water and losses so
## far, each beetle with its place, hp and loot, each threat with its clocks. So closing the game never
## costs the player anything, and never gets rid of a danger either.

const WORLD := ["width", "height", "tiles", "damage", "water", "flags"]
const GAME := ["resources", "upgrades", "dig_tier", "dig_power", "carry_capacity", "rng"]
const MAIN := ["time", "storm_clock", "_storm_warned", "_storms", "_soak_t", "_soak_told", "raid_clock", "_pending_workers",
	"_peak_roster", "_goal_done", "_layer_i", "_coach", "_coach_t", "_bounced", "_seal_nagged", "_front", "_prompt_hold",
	"_bore_pits", "_backhaul_t", "_major_until", "_bite_t", "_depth_best", "_depth_t", "_bounce_said",
	"_need_seen_t", "_need_for", "_need_have", "_need_rest_until"]
const DEEP := ["_layer_k", "_mile"]
const LATE := ["clock", "heart_open", "_heart_t", "_end_shown", "_end_closing", "_stats", "_pump_said"]
const SIM := ["wet", "flooded", "flooded_count", "drains", "drain_flow", "drain_store", "gutters", "tank_dir", "pits", "pit_flow",
	"total_drained", "total_absorbed", "total_rained", "total_seeped"]
const WEATHER := ["state", "intensity", "cloud", "wind", "wind_base", "max_rain_rate", "_timer", "_buildup", "_storm_len", "_t", "_rng"]
const STORMS := ["count", "seep_k", "max_losses", "food_lost", "ants_lost", "seeped", "peak_wet", "caught", "_expose", "_rng"]
const WATER_PLAY := ["_acc", "_harvests", "_grow", "_confirmed", "_told", "_breach_t", "_breach_d0", "_storm_d0", "_full_said"]
const DEEP_FLOOD := ["_queue", "_pit", "_t", "_flooded_t"]
const GOAL := ["_broken", "_gate", "_deepest"]
const JOBS := ["time", "lost", "build_marks", "rejected", "guard_flag", "haul_flag", "stash", "packed_total", "rest_until", "losses",
	"staffed", "_staff_told", "_names", "_next_name"]
const PLANNER := ["tunnels", "front_y", "_told", "_crumb_t", "_tunnel_cd", "_room_t", "_sink_ready", "_root_chain"]
const ANT := ["job", "carrying", "carry_amount", "stats", "heading"]
const POSTS := ["posts", "burrow", "ever_posted", "party", "party_size", "_party_gap", "_raid_t", "_raid_left", "_escort_t", "_told", "_seen"]
const DIRECTOR := ["_deepest", "known", "placed_list", "_slow", "_base"]
const BEETLE_SKIP := ["js", "_slots", "_sparks", "_spark_cd"]
## What a threat's setup() makes, and its short-lived sparks and dust.
const THREAT_SKIP := ["id", "band_tier", "title", "blurb", "answers", "main", "world", "active", "js", "band", "top_row", "bot_row",
	"_gate", "_last", "_held", "_fx", "_dust", "_debris", "_shards", "_puffs", "steam", "sparks", "_jets", "_drips", "_sips", "_bubbles",
	"_bite_fx", "_wander", "dbg"]

# ------------------------------------------------------------------ out

static func pack(m: Node) -> Dictionary:
	var world: WorldData = m.world
	var js: JobsSystem = m.js
	var posts: ShieldPosts = m.get_node_or_null("ShieldPosts")
	var td: ThreatDirector = ThreatDirector.inst
	# ants (a posted shield soldier is off the jobs roster) and beetles get numbers the rest can point at
	var refs := {}
	var ants: Array = js.ants.duplicate()
	if posts != null:
		for p: Dictionary in posts.posts:
			if is_instance_valid(p.ant) and not ants.has(p.ant):
				ants.append(p.ant)
	for a: Ant in ants:
		refs[a] = refs.size()
	var beetles := _beetles(m, posts, td)
	for b: JobsRaider in beetles:
		refs[b] = refs.size()
	var d := {}
	d.world = SaveCodec.grab(world, WORLD)
	d.tier_opened = m.econ.frontier._opened.duplicate()
	d.game = SaveCodec.grab(Game, GAME)
	d.dig_bonus = EconUpgrades.dig_bonus   # (already inside dig_power)
	for f: Dictionary in m.econ.fx._flights:   # loads still flying to their heap: already the colony's
		if f.get("credit", false):
			d.game.resources[f.res] = int(d.game.resources.get(f.res, 0)) + int(f.amt)
	d.pickups = SaveCodec.pack(Game.pickups.items, refs)
	for it: Dictionary in d.pickups:
		it.claimed = false   # haulers pick their loads anew
	d.main = SaveCodec.grab(m, MAIN)
	d.view = [m.cam.position, m.cam.zoom.x]
	d.dug = m.hud.deepest_row()
	d.deep = SaveCodec.grab(m.deep, DEEP)
	d.late = SaveCodec.grab(m.late, LATE)
	d.goal = SaveCodec.grab(m.econ.goal, GOAL)
	d.known_res = SaveCodec.pack(m.econ._known_res)
	d.bar_res = SaveCodec.pack(m.econ.hud._known)
	d.hollows = [m.cave].map(_hollow) + m.pockets.breaches.map(_hollow)
	d.sim = SaveCodec.grab(m.sim, SIM)
	d.weather = SaveCodec.grab(m.weather, WEATHER)
	d.storms = SaveCodec.grab(m.storms, STORMS, refs)
	d.water_play = SaveCodec.grab(m.water_play, WATER_PLAY)
	d.deep_flood = SaveCodec.grab(m.deep_flood, DEEP_FLOOD)
	d.brood = SaveCodec.pack(m.brood.items)
	d.jobs = SaveCodec.grab(js, JOBS, refs)
	d.planner = SaveCodec.grab(js.planner, PLANNER) if js.planner != null else {}
	d.ants = ants.map(func(a: Ant) -> Dictionary: return _ant(a, js))
	d.beetles = beetles.map(func(b: JobsRaider) -> Dictionary: return _beetle(b, m, posts, refs))
	d.posts = SaveCodec.grab(posts, POSTS, refs) if posts != null else {}
	for p: Dictionary in d.posts.get("posts", []):
		if p.state == "set":
			p.deploy = 1.0   # (its shield may just be swinging down)
	d.smelter_said = ThreatSmelter._said
	if td != null:
		d.threats = SaveCodec.grab(td, DIRECTOR, refs)
		# cards the player has not put away yet show again
		d.threats.cards = ([td._card] + td._card_q).filter(func(t: Variant) -> bool: return t != null).map(func(t: BandThreat) -> int: return t.band_tier)
		d.threats.own = {}
		for tier: int in td.threats:
			var t: BandThreat = td.threats[tier]
			if t != null:
				d.threats.own[tier] = SaveCodec.grab(t, SaveCodec.own_vars(t, THREAT_SKIP), refs)
	return d

static func _ant(a: Ant, js: JobsSystem) -> Dictionary:
	var out := {"caste": a.caste, "cell": a.cell, "own": SaveCodec.grab(a, ANT)}
	var b: JobsBrain = js.brains.get(a)
	if b != null:
		out.brain = SaveCodec.grab(b, ["_base_speed", "submerged"])   # (a drowning ant is still drowning)
	return out

static func _beetles(m: Node, posts: ShieldPosts, td: ThreatDirector) -> Array:
	var all: Array = [m.raider] + m.js.raiders
	if posts != null:
		all += posts.party + posts.held.keys()
	if td != null and td.threats.get(2) != null:
		for e: Dictionary in td.threats[2].raiders:
			all.append(e.r)
	var out := []
	for b: Variant in all:
		if is_instance_valid(b) and b.state != JobsRaider.S.GONE and not out.has(b):
			out.append(b)
	return out

## A beetle held at a gate or a shield is stored as walking up to it: it is held there again at once.
static func _beetle(b: JobsRaider, m: Node, posts: ShieldPosts, refs: Dictionary) -> Dictionary:
	var out := {"own": SaveCodec.grab(b, SaveCodec.own_vars(b, BEETLE_SKIP), refs), "pos": b.position, "main": b == m.raider}
	if posts != null and posts.held.has(b):
		out.pos = posts.held[b].base
		out.own.state = JobsRaider.S.ADVANCE
	return out

## A sealed hollow: broken open or not, and the roof still coming down.
static func _hollow(b: DigCaveBreach) -> Array:
	return [b.is_open, b.t_open, b.origin, SaveCodec.pack(b._collapse)]

# ------------------------------------------------------------------ in

## Can this data be put into this game? (A save that passes its checksum but does not fit is set aside.)
static func usable(d: Dictionary) -> bool:
	var w: Variant = d.get("world")
	if not w is Dictionary or not d.get("game") is Dictionary or not d.get("main") is Dictionary or not d.get("ants") is Array:
		return false
	var n := int(w.get("width", 0)) * int(w.get("height", 0))
	if int(w.get("width", 0)) != SliceWorld.W or n <= 0 or int(w.height) > SliceDeepBands.CORE_BOTTOM:
		return false
	for k: String in ["tiles", "damage", "water", "flags"]:
		if not (w.get(k) is PackedByteArray or w.get(k) is PackedFloat32Array) or w[k].size() != n:
			return false
	return true   # (no ants is no damage: the queen's eggs bring the colony back)

## True once everything is in place. A script error only ends the function it happens in, so every step
## says that it came to its end.
static func unpack(m: Node, d: Dictionary) -> bool:
	var js: JobsSystem = m.js
	var td: ThreatDirector = ThreatDirector.inst
	var threats: Dictionary = d.get("threats", {})
	# upgrades first: what follows asks what the colony can dig
	SaveCodec.put(Game, d.game)
	EconUpgrades.dig_bonus = float(d.get("dig_bonus", 1.0))
	SaveCodec.put(m, d.main)
	var fresh_h: int = m.world.height
	if not _grow(m, int(d.world.height), d.world.tiles):
		return false
	m.hud.reach(int(d.get("dug", 0)))
	m.hud._shown_depth = m.hud.dig_depth()
	# threats dig their nests as they are made: make them now, the saved ground then replaces it
	if td != null:
		td._deepest = int(threats.get("_deepest", 0))
		td._scan()
	if not _ground(m, d, fresh_h):
		return false
	# --- economy
	m.econ._known_tier = Game.dig_tier
	SaveCodec.put(m.econ, {"_known_res": d.get("known_res", {})})
	SaveCodec.put(m.econ.hud, {"_known": d.get("bar_res", d.get("known_res", {}))})   # (older saves have no list of the bar)
	SaveCodec.put(m.econ.goal, d.get("goal", {}))
	m.econ.goal._shown = float(m.econ.goal._broken.get(Game.dig_tier, 0))   # (counted up before: not again)
	for k: String in Game.resources:
		Game.resources_changed.emit(k, Game.resources[k])
	SaveCodec.put(m.deep, d.get("deep", {}))
	SaveCodec.put(m.late, d.get("late", {}))
	if not _lanterns(m):
		return false
	# --- ants, then what points at them
	var objs := {}
	if not _ants(m, d, objs):
		return false
	if not _beetles_back(m, d, objs):
		return false
	SaveCodec.put(Game.pickups, {"items": d.get("pickups", [])}, objs)
	SaveCodec.put(js, d.get("jobs", {}), objs)
	EconStash.cell = js.stash
	js.dig_marks.clear()
	var i: int = m.world.flags.size() - 1
	while i >= 0:
		if (m.world.flags[i] & WorldData.FLAG_DESIGNATED) != 0:
			js.dig_marks[Vector2i(i % m.world.width, i / m.world.width)] = true
		i -= 1
	js._reach_full = true
	js._reach_dirty = true
	if js.planner != null:
		SaveCodec.put(js.planner, d.get("planner", {}))
	SaveCodec.put(m.brood, {"items": d.get("brood", [])})
	if not (d.get("posts", {}) as Dictionary).is_empty():
		var posts := ShieldPosts.ensure(js)
		SaveCodec.put(posts, d.posts, objs)
		for p: Dictionary in posts.posts:
			var mk := posts._marker(p.ant)
			if p.state == "set" and mk != null and (p.out as Vector2).y < -0.5:
				mk.plug = 1.0
	# --- water and weather
	if not _water(m, d):
		return false
	SaveCodec.put(m.weather, d.get("weather", {}))
	SaveCodec.put(m.storms, d.get("storms", {}), objs)
	SaveCodec.put(m.water_play, d.get("water_play", {}))
	SaveCodec.put(m.deep_flood, d.get("deep_flood", {}))
	# --- threats
	ThreatSmelter._said = bool(d.get("smelter_said", false))
	if td != null:
		SaveCodec.put(td, threats, objs)
		for tier: int in threats.get("own", {}):
			if td.threats.get(tier) != null:
				SaveCodec.put(td.threats[tier], threats.own[tier], objs)
		for tier: int in threats.get("cards", []):
			if td.threats.get(tier) != null:
				td._card_q.append(td.threats[tier])
		if td.threats.get(2) != null:   # a nest's beetle points at that nest itself, not at a copy
			for e: Dictionary in td.threats[2].raiders:
				for n: Dictionary in td.threats[2].nests:
					if n.mouth == e.nest.mouth:
						e.nest = n
	var view: Array = d.get("view", [m.cam.position, m.cam.zoom.x])
	m.cam.set_zoom_level(view[1])
	m.cam.position = view[0]
	m.cam.clamp_to_bounds()
	m.hud._gain = 0.0   # (nothing was dug just now)
	m.hud._open_gain = 0.0
	js.marks_changed.emit()
	js.jobs_changed.emit()
	SaveCodec.put(Game, {"rng": d.game.rng})   # (making threats and ants drew from it)
	return true

## Rows down to the saved depth, as m.deep._grow_to() adds them, but made of the saved ground, and the
## other systems hear of them once instead of once per chunk (each looks through the whole world).
static func _grow(m: Node, rows: int, tiles: PackedByteArray) -> bool:
	var world: WorldData = m.world
	var gen: SliceDeepGen = m.deep.gen
	var old_h := world.height
	if rows <= old_h:
		return true
	world.set_block_signals(true)
	while world.height < rows:
		var y0: int = m.deep._next_chunk_y0()
		var y1 := mini(y0 + SliceDeepGen.CHUNK, SliceDeepBands.CORE_BOTTOM)
		if y1 <= rows:
			gen.begin(y0, y1)
			gen.stage = tiles.slice(y0 * world.width, y1 * world.width)
			gen._stage_y = y1
		m.deep._grow_chunk()   # (lakes, vaults and their rock are stamped by position, the same every time)
	world.set_block_signals(false)
	world.finish_grow(old_h)
	return true

## The saved ground over the freshly generated one. Everything that draws or walks the ground hears of
## each tile that differs, as if it had just changed (but not as dug: no spoil, no events).
static func _ground(m: Node, d: Dictionary, fresh_h: int) -> bool:
	var world: WorldData = m.world
	var W := world.width
	var tiles: PackedByteArray = d.world.tiles
	var n := tiles.size()
	var changed := PackedInt32Array()
	for y in n / W:
		var a := world.tiles.slice(y * W, y * W + W)
		var b := tiles.slice(y * W, y * W + W)
		if a != b:
			for x in W:
				if a[x] != b[x]:
					changed.append(y * W + x)
	if n == world.tiles.size():
		world.tiles = tiles
	else:   # (this game generates more rows than the save holds: they stay)
		world.tiles = tiles + world.tiles.slice(n)
	# Four systems redo their neighbourhood for every tile, which adds up to seconds: they get the whole
	# world once instead (the water sim in _water()). The others hear of each tile.
	var bulk := [m.sim, Game.nav, m.terrain.fog, m.minimap]
	for link: Dictionary in world.tile_changed.get_connections():
		var heard: Callable = link.callable
		if not bulk.has(heard.get_object()):
			for i in changed:
				heard.call(Vector2i(i % W, i / W))
	_fog(m.terrain.fog, fresh_h)
	world.flags = d.world.flags + world.flags.slice(n)
	world.damage = d.world.damage + world.damage.slice(n)
	var cracks: Dictionary = m.terrain.cracks._damaged
	for y in n / W:
		if world.damage.slice(y * W, y * W + W).count(0.0) == W:
			continue
		for x in W:
			var c := Vector2i(x, y)
			if world.damage[world.idx(c)] > 0.0 and world.is_solid(c):
				cracks[c] = 1.0 - world.damage[world.idx(c)] / Tiles.hp(world.get_tile(c))
	d["_changed"] = changed
	# hollows the colony has broken into
	var all: Array = [m.cave] + m.pockets.breaches
	var saved: Array = d.get("hollows", [])
	for k in mini(all.size(), saved.size()):
		if bool(saved[k][0]):
			_open_quietly(all[k], saved[k])
	_paths(m)
	# the veil over what the Mandibles cannot reach yet, and the map
	var fr: EconFrontier = m.econ.frontier
	fr._tier = Game.dig_tier
	fr.on_world_grown(2)   # (recomputes and repaints every row)
	var opened: PackedByteArray = d.get("tier_opened", PackedByteArray())
	if opened.size() == fr._opened.size() and opened != fr._opened:
		fr._opened = opened
		for i in opened.size():
			if opened[i] != 0:
				fr._write(i, fr._sealed[i], fr._sealed[i])
		fr._tex.set_image(fr._img)
	m.hud._scan()
	if m.minimap != null:
		m.minimap._full = true
	return true

## The haze over the rows a new world starts with, as FogLayer.setup() makes it, for the ground as it is
## now. (The rows below were added with the saved ground: the fog does those itself, a strip per frame.)
static func _fog(fog: FogLayer, rows: int) -> void:
	fog._init_alpha(0, rows)
	fog._reveal_initial(0, rows)
	for k in mini(fog._strips.size(), rows / FogLayer.ROWS + 1):
		if fog.has_method("_paint_strip"):
			fog.call("_paint_strip", k)
		else:   # (a fog that paints a strip in slices)
			fog.call("_paint_rows", k, 0, FogLayer.ROWS + 2)

## Paths: the window follows the dig front at once, with the tunnels between it and the nest.
static func _paths(m: Node) -> void:
	var nav: ColonyNav = Game.nav
	nav._mark_rows(nav.astar, 0, m.world.height)
	if nav.split > 0:
		nav._mark_rows(nav.win, 0, m.world.height)
		nav.track(m.deep.deepest_row(), true)
		nav._tree_start()
		while nav._tree_building:
			nav._tree_step(1 << 30)

static func _open_quietly(b: DigCaveBreach, saved: Array) -> void:
	b.set_block_signals(true)   # it was celebrated when it happened
	b.open(saved[2])
	b.set_block_signals(false)
	b.t_open = float(saved[1])
	b._collapse = saved[3]
	b._radius = -1.0
	b._seal.visible = false

static func _water(m: Node, d: Dictionary) -> bool:
	var sim: FluidSim = m.sim
	var world: WorldData = m.world
	SaveCodec.put(sim, d.get("sim", {}))
	sim.wet.resize(world.tiles.size())
	sim.flooded.resize(world.tiles.size())
	for i: int in sim.drains:
		sim._kind[i] = FluidSim.K_DRAIN
	for i: int in sim.gutters:
		sim._kind[i] = FluidSim.K_GUTTER_R if int(sim.gutters[i]) > 0 else FluidSim.K_GUTTER_L
	var was := world.water
	var now: PackedFloat32Array = d.world.water
	world.water = now + was.slice(now.size())
	sim._refresh_rain_cells()
	# wake what differs from the still lakes of a new world; the rest sleeps on
	var W := world.width
	for y in now.size() / W:
		if now.slice(y * W, y * W + W) != was.slice(y * W, y * W + W):
			for x in W:
				if now[y * W + x] != was[y * W + x]:
					sim._wake_around(y * W + x)
	for i: int in d.get("_changed", []):
		sim._wake_around(i)
	sim.structures_changed.emit()
	return true

static func _lanterns(m: Node) -> bool:
	for k in range(1, Game.level("lanterns") + 1):   # as SliceLateGame._light_up, without the fanfare
		var rows := SliceLateGame.band_rows(k)
		m.terrain.fog.thin_rows(rows.x - 2, rows.y, 0.45)
		var lk := SliceDeepGlow.look_of(rows.x + 4)
		if lk != "":
			m.deep_glow.lit_boost[lk] = 0.6
		m.late._lit = k
	m.deep_glow.refresh()
	return true

static func _ants(m: Node, d: Dictionary, objs: Dictionary) -> bool:
	var js: JobsSystem = m.js
	for a: Ant in js.ants.duplicate():   # the new colony's starters make room
		js.ants.erase(a)
		js.brains.erase(a)
		js._names.erase(a)
		js.posts.erase(a)
		a.free()
	var posted := {}
	for p: Dictionary in d.get("posts", {}).get("posts", []):
		posted[p.ant[1]] = true
	for i in d.ants.size():
		var s: Dictionary = d.ants[i]
		var a: Ant = m.colony.spawn(s.caste, s.cell)
		objs[i] = a
		Castes.apply(a, s.caste)
		SaveCodec.put(a, s.own)
		js.adopt(a, false)
		if posted.has(i):   # a shield soldier at its post follows no job orders
			js.ants.erase(a)
			js.brains.erase(a)
			continue
		SaveCodec.put(js.brains[a], s.get("brain", {}))
		js._tint(a)
	return true

static func _beetles_back(m: Node, d: Dictionary, objs: Dictionary) -> bool:
	for s: Dictionary in d.get("beetles", []):
		var b := JobsRaider.new()
		b.name = "Raider"
		m.add_child(b)
		m.move_child(b, m.colony.get_index() + 1)
		b.setup(m.js, s.own.burrow, s.own.goal)
		objs[objs.size()] = b
		SaveCodec.put(b, s.own, objs)
		b.position = s.pos
		b.visible = b.state != JobsRaider.S.HIDDEN
		if s.main:
			m.raider = b
	return true

