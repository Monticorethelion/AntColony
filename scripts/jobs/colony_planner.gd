class_name JobsPlanner
extends RefCounted
## The self-running colony (main game): work the colony finds for itself, so the nest never goes still
## while the player is busy elsewhere. Player marks always come first; this is what ants do between them.
## Every ~1.2 s it refreshes a set of AUTO orders (kept apart from the player's dig marks, never drawn as
## marks, never shown as UI):
##   ore      diggable ore / sugar / fungus touching a tunnel the colony uses (a vein is eaten tile by
##            tile, because each dug tile exposes the next)
##   widen    a 1-wide vertical shaft (the player's struck path) is widened to 2 so traffic flows
##   explore  short side tunnels pushed from existing tunnels into virgin earth, aimed at nearby glints
##   sink     the colony keeps working its own dig front down, a row at a time, at an ant's pace (the
##            player's jaws are far faster; this is what keeps the depth moving while hands are off)
##   (front)  near the deepest tunnel the bore is widened to 3 in ANY earth or rock the jaws can cut (not
##            just soft earth), side galleries may run through rock, and every so often a small chamber
##            is cut beside the bore: the front keeps changing shape behind the player
## plus surface FORAGE: a crumb of food now and then on the surface, carried home like any pickup.
## Safety rules for every auto order: soft earth only away from the front (never gates above the jaws'
## tier, never built walls or bedrock), never within 3 rows of the surface, never more than one row below
## the colony's deepest tunnel (sink), never next to an open space the
## colony has not reached (sealed caves, water pockets: those are the player's to open), never into water.

const N8: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]
const ORE := {Tiles.ORE_SUGAR: "sugar", Tiles.ORE_IRON: "iron", Tiles.ORE_AMBER: "amber", Tiles.FUNGUS: "fungus", Tiles.ROOT: "fiber"}
const GLINT := {Tiles.ORE_SUGAR: true, Tiles.ORE_IRON: true, Tiles.ORE_AMBER: true, Tiles.FUNGUS: true}   ## what side tunnels aim at
const FOUND := {"sugar": "a sugar pocket", "iron": "an iron vein", "amber": "amber", "fungus": "fungus", "fiber": "tough roots"}
const ROOT_CHAIN := 3       ## roots are gnawed at most this many tiles in from a tunnel (they run for metres)
const SOFT := {Tiles.SOIL: true, Tiles.CLAY: true}
const PLAN_EVERY := 1.2
const SCAN_PER_FRAME := 150
const MAX_CRUMBS := 3
const CRUMB_GAP := Vector2(9.0, 15.0)   ## seconds between surface food finds
const PRIORITY := {"ore": -10.0, "widen": -3.0, "explore": 4.0, "sink": -40.0, "room": -4.0}   ## sink: the depth keeps moving first
const CAP := {"ore": 2, "widen": 1, "explore": 1, "sink": 2, "room": 2}   ## ants per auto tile
const FRONT_BAND := 16      ## rows above the deepest tunnel that count as "the front"
const FRONT_PULL := 22.0    ## Dig-job ants prefer front work by this many cells of walking
const SINK_GAP := 3.0       ## seconds the colony rests between two auto-sunk rows
const ROOM_GAP := 35.0      ## seconds between two chambers cut beside the bore

var js: JobsSystem
var world: WorldData
var auto := {}              ## Vector2i -> kind
var tunnels: Array = []     ## {cells: Array[Vector2i], i: int, start: Vector2i}
var front_y := 0            ## deepest row the colony's tunnels reach
var _plan_t := 0.0
var _crumb_t := 5.0
var _tunnel_cd := 3.0
var _reach_keys: Array = [] ## cached reach cells with a floor (scouting destinations)
var _told := {}             ## one-off messages already said
var _scan: Array = []       ## reach cells of the plan in progress
var _scan_i := 0
var _fresh := {}
var _new_keys: Array = []
var _new_front := 0
var _root_depth := {}       ## root order cell -> how many root tiles in from a tunnel it is
var _root_chain := {}       ## dug root cell -> its depth (so the next tile along knows its own)
var weather: Node = null    ## optional FluidWeather (duck-typed .state: 0 = clear)
## Plain materials the next goal still needs (JobsSystem.goal_needs): stone or clay walls touching a
## tunnel are mined like ore while the goal wants them (at most WANT_CAP tiles per plan).
const WANT_TILES := {Tiles.ROCK: "stone", Tiles.GRANITE: "stone", Tiles.BASALT: "stone", Tiles.CLAY: "clay", Tiles.SOIL: "dirt"}
const WANT_CAP := 10
var _want := {}
var _want_n := 0
var _ore_like := PackedByteArray()  ## by tile type: 1 = this plan may mine it like ore
var _need := {}             ## what the next Mandibles still lacks (orders that yield it are worked first)
const NEED_PULL := 30.0     ## cells of walking a goal-material order is worth
var _bottom: Array[Vector2i] = []   ## deepest tunnel cells of the plan in progress
var _band: Array[Vector2i] = []     ## bore cells near the front (plan in progress)
var _front_keys: Array = []         ## floor cells near the front (gallery starts)
var _new_front_keys: Array = []
var _sink_ready := 0.0
var _room_t := 25.0
## Dig-job ants that found nothing to do (face full, no free order) report here (note_starved): while
## any are waiting the front stops resting between rows and the bore bottom is widened to three, so
## every spare digger has a tile to bite and the depth keeps moving toward the goal on its own.
var _starved_t := -100.0
var sinking := false         ## the last plan found a tile to sink (the bore can still go down)
var bottom_cell := Vector2i(-1, -1)   ## a cell on the colony's deepest row (nearest the main bore)

## A digger has nothing to do right now.
func note_starved() -> void:
	_starved_t = js.time

func hungry() -> bool:
	return js.time - _starved_t < 3.0

func _init(sys: JobsSystem) -> void:
	js = sys
	world = sys.world

func tick(dt: float) -> void:
	_tunnel_cd -= dt
	if _scan_i < _scan.size():
		_scan_step(SCAN_PER_FRAME)
	else:
		_plan_t -= dt
		if _plan_t <= 0.0:
			_plan_t = PLAN_EVERY
			_start_scan()
	_crumb_t -= dt
	if _crumb_t <= 0.0:
		# a colony short of sugar (eggs and castes eat it; the deep layers have none) forages harder
		_crumb_t = Game.rng.randf_range(CRUMB_GAP.x, CRUMB_GAP.y) * (0.6 if _sugar_short() else 1.0)
		_drop_crumb()

func is_order(c: Vector2i) -> bool:
	return auto.has(c)

func kind_of(c: Vector2i) -> String:
	return auto.get(c, "")

func forget(c: Vector2i) -> void:
	if _root_depth.has(c) and world.is_open(c):
		_root_chain[c] = _root_depth[c]
	_root_depth.erase(c)
	auto.erase(c)

# ------------------------------------------------------------------ planning

## A plan is a scan over the colony's tunnels, spread over several frames (SCAN_PER_FRAME cells each)
## so a big nest never costs one long frame; when it completes the new order set replaces the old.
func _start_scan() -> void:
	_scan = js.reach().keys()
	_scan_i = 0
	_fresh = {}
	_new_keys = []
	_new_front = world.surface_y
	_want = {}
	_want_n = 0
	_bottom = []
	_band = []
	_new_front_keys = []
	var need := js.goal_needs()
	_need = need
	for t in WANT_TILES:
		if need.has(WANT_TILES[t]):
			_want[t] = true
	for t in Tiles.DROP:   # the deep world's own rocks pay out stone / clay / iron too
		if not ORE.has(t) and need.has(str(Tiles.DROP[t][0])):
			_want[t] = true
	_ore_like.resize(256)
	_ore_like.fill(0)
	for t: int in ORE.keys() + _want.keys():
		_ore_like[t] = 1
	if _scan.is_empty():
		_finish_scan()

func _scan_step(n: int) -> void:
	var reach := js.reach()
	var top := world.surface_y + 3
	var nest_y := Game.nest_cell.y + 3
	var tiles := world.tiles
	var w := world.width
	var end := mini(_scan_i + n, _scan.size())
	for i in range(_scan_i, end):
		var c: Vector2i = _scan[i]
		if c.y > _new_front:
			_new_front = c.y
			_bottom.clear()
		if c.y == _new_front:
			_bottom.append(c)
		if c.y >= front_y - FRONT_BAND and c.y > nest_y and world.is_open(c + Vector2i.UP):
			_band.append(c)
		var wet := js.water_at(c)
		if c.y > world.surface_y and world.is_solid(c + Vector2i.DOWN) and wet < 0.05:
			_new_keys.append(c)
			if c.y >= front_y - FRONT_BAND * 2 and c.y > nest_y:
				_new_front_keys.append(c)
		if c.y < top - 1 or wet > 0.1:
			continue
		var at := c.y * w + c.x
		var inside := c.x > 0 and c.x < w - 1 and c.y > 0 and c.y < world.height - 1
		# ore pockets and veins touching the tunnel (corners count: ants bite corners)
		for d in N8:
			if inside and _ore_like[tiles[at + d.y * w + d.x]] == 0:
				continue
			var m := c + d
			if _fresh.has(m):
				continue
			var t := world.get_tile(m)
			var wanted: bool = _want.has(t) and _want_n < (WANT_CAP * 2 if hungry() else WANT_CAP) and m.y > nest_y
			if (ORE.has(t) or wanted) and m.y >= top and world.can_dig(m, Game.dig_tier) and _safe(m, reach):
				if wanted and not ORE.has(t):
					_want_n += 1
					_fresh[m] = "ore"
					continue
				if t == Tiles.ROOT:
					var depth := 99
					for e in N8:
						if reach.has(m + e):
							depth = mini(depth, int(_root_chain.get(m + e, 0)) + 1)
					if depth > ROOT_CHAIN:
						continue
					_root_depth[m] = depth
				_fresh[m] = "ore"
				_announce_ore(t)
		# 1-wide vertical shafts (the player's struck path): widen to two
		if c.y > nest_y and world.is_solid(c + Vector2i.LEFT) and world.is_solid(c + Vector2i.RIGHT) \
				and world.is_open(c + Vector2i.UP) and world.is_open(c + Vector2i.DOWN):
			var side := _widen_side(c, reach)
			if side != Vector2i.ZERO and not _fresh.has(c + side):
				_fresh[c + side] = "widen"
	_scan_i = end
	if _scan_i >= _scan.size():
		_finish_scan()

func _finish_scan() -> void:
	if _new_front > front_y:
		_sink_ready = js.time + SINK_GAP   # a new row was opened: a breather before the next
	front_y = _new_front
	_reach_keys = _new_keys
	_front_keys = _new_front_keys
	_plan_front(_fresh)
	_plan_tunnels(_fresh)
	# keep claims of orders that survive; drop the rest
	for c in auto.keys():
		if not _fresh.has(c):
			js.dig_claims.erase(c)
	auto = _fresh
	_scan = []
	_scan_i = 0

## Which side of a 1-wide shaft cell to cut (ZERO when neither is safe soft earth). Keeps one wall
## straight: the side already widened just above/below wins.
func _widen_side(c: Vector2i, reach: Dictionary) -> Vector2i:
	var sides: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT]
	for s in sides:
		if world.is_open(c + Vector2i.UP + s) or world.is_open(c + Vector2i.DOWN + s):
			if _soft_ok(c + s, reach):
				return s
	if c.x % 2 == 1:
		sides.reverse()
	for s in sides:
		if _soft_ok(c + s, reach):
			return s
	return Vector2i.ZERO

func _soft_ok(n: Vector2i, reach: Dictionary) -> bool:
	return SOFT.has(world.get_tile(n)) and n.y >= world.surface_y + 3 and n.y <= front_y \
		and world.can_dig(n, Game.dig_tier) and _safe(n, reach) and not world.has_flag(n, WorldData.FLAG_STRUCTURE)

## Optional (cell) -> bool from the game: open space that must stay shut (a sealed cave or pocket the
## player breaks into themselves). With it, the sinking bore may break into plain dry caves on its own.
var blocked := Callable()

## Safe for the bore to sink into: dry all round, and (when the game says which spaces are sealed) any
## unreached open space beside it is a plain cave, not a sealed one; without that, the strict _safe.
func _sink_safe(n: Vector2i, reach: Dictionary) -> bool:
	if not blocked.is_valid():
		return _safe(n, reach)
	if n.x < 2 or n.x > world.width - 3 or n.y > world.height - 3:
		return false
	for d in N8:
		var m := n + d
		if js.water_at(m) > 0.15:
			return false
		if world.is_open(m) and not reach.has(m) and (blocked.call(m) or m.y < world.surface_y + 3):
			return false
	return true

## No open cell the colony hasn't reached is next to n (sealed caves, pockets, the sky), and no water
## nearby. (An open cell next to solid ground is always walkable, so "open and not in reach" means
## space the colony has no tunnel into.)
func _safe(n: Vector2i, reach: Dictionary) -> bool:
	if n.x < 2 or n.x > world.width - 3 or n.y > world.height - 3:
		return false
	for d in N8:
		var m := n + d
		if world.is_open(m) and not reach.has(m):
			return false
		if js.water_at(m) > 0.15:
			return false
	return true

# ------------------------------------------------------------------ side tunnels

func _plan_tunnels(fresh: Dictionary) -> void:
	# advance live tunnels: the next undug cell is the order; a cell gone bad ends the tunnel there
	var planned := {}
	for tn in tunnels:
		for c in tn.cells:
			planned[c] = true
	for tn in tunnels.duplicate():
		while tn.i < tn.cells.size() and world.is_open(tn.cells[tn.i]):
			tn.i += 1
		if tn.i >= tn.cells.size() or (tn.get("room", false) and js.time - float(tn.get("t", 0.0)) > 120.0):
			tunnels.erase(tn)   # done (or a chamber nobody got round to: let a fresh one be planned)
			continue
		var nx: Vector2i = tn.cells[tn.i]
		var room: bool = tn.get("room", false)
		var ok := world.can_dig(nx, Game.dig_tier) and world.get_tile(nx) != Tiles.BUILT_WALL
		ok = ok and (_room_cell_ok(nx, tn.cells) if room else _tunnel_cell_ok(nx, tn.cells, tn.start))
		if not ok:
			tunnels.erase(tn)
			continue
		if not fresh.has(nx):
			fresh[nx] = "room" if room else "explore"
		# a chamber is cut by two ants at once: the next cell along is open for work too
		if room and tn.i + 1 < tn.cells.size():
			var n2: Vector2i = tn.cells[tn.i + 1]
			if world.is_solid(n2) and world.can_dig(n2, Game.dig_tier) and _room_cell_ok(n2, tn.cells) and not fresh.has(n2):
				fresh[n2] = "room"
	var want := clampi(1 + int(js.count(JobsDef.DIG) / 3.0 + js.count(JobsDef.IDLE) / 6.0), 1, 4)
	var galleries := 0
	for tn in tunnels:
		if not tn.get("room", false):
			galleries += 1
	if galleries >= want or _tunnel_cd > 0.0 or _reach_keys.is_empty():
		return
	_tunnel_cd = 7.0
	var best: Array[Vector2i] = []
	var best_start := Vector2i.ZERO
	var bs := -INF
	for k in 36:
		# half the tries start near the dig front, so galleries keep opening where the player is
		var near_front := k % 2 == 0 and not _front_keys.is_empty()
		var c: Vector2i = _front_keys[Game.rng.randi() % _front_keys.size()] if near_front else _reach_keys[Game.rng.randi() % _reach_keys.size()]
		if c.y < world.surface_y + 4 or c.y <= Game.nest_cell.y + 1:
			continue
		for s: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
			var cells := _trace(c, s, planned)
			if cells.size() < 4:
				continue
			# ...and ones the player can see: near the nest's column (where the camera lives) beat the far edges
			var sc := _score(cells, s) + Game.rng.randf() * 2.0 - absf(c.x - Game.nest_cell.x) * 0.15 \
				+ (3.0 if c.y >= front_y - FRONT_BAND * 2 else 0.0)
			if sc > bs:
				bs = sc
				best = cells
				best_start = c
	if not best.is_empty():
		tunnels.append({"cells": best, "i": 0, "start": best_start})
		if not fresh.has(best[0]):
			fresh[best[0]] = "explore"

## A side tunnel from tunnel cell c heading `s`: straight, with maybe one step down, 5..9 long, through
## virgin soft earth only (every cell's neighbours, apart from its own tunnel, are solid).
func _trace(c: Vector2i, s: Vector2i, planned: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := c + s
	if not _cuttable(first) or world.is_open(first + Vector2i.UP) or world.is_open(first + Vector2i.DOWN):
		return out
	var n := Game.rng.randi_range(5, 9)
	var step_at := Game.rng.randi_range(2, n - 2) if Game.rng.randf() < 0.45 else -1
	var p := first
	for k in n:
		var t := world.get_tile(p)
		if not (_cuttable(p) or ORE.has(t)) or not world.can_dig(p, Game.dig_tier) or planned.has(p):
			break
		if p.x < 3 or p.x > world.width - 4 or p.y < world.surface_y + 4 or p.y > front_y:
			break
		out.append(p)
		p = p + (Vector2i.DOWN if k == step_at else s)   # one step down part-way: a gently sloping gallery
	# every cell must stay in virgin ground: check after the fact against the whole path
	var good: Array[Vector2i] = []
	for i in out.size():
		if not _tunnel_cell_ok(out[i], out, c):
			break
		good.append(out[i])
	return good

## Cell i of a side tunnel stays in virgin ground: apart from its own tunnel (and, for the first cell,
## the column of the tunnel it starts from), every neighbour is solid and dry.
func _tunnel_cell_ok(p: Vector2i, path: Array, start: Vector2i) -> bool:
	var first: bool = not path.is_empty() and p == path[0]
	for d in N8:
		var m := p + d
		if path.has(m) or m == start:
			continue
		if world.is_open(m) and not (first and m.x == start.x):
			return false
		if js.water_at(m) > 0.1:
			return false
	if not first:
		# keep a two-row seam of earth between galleries, so the nest doesn't turn to sponge
		for m: Vector2i in [p + Vector2i(0, -2), p + Vector2i(0, 2)]:
			if world.is_open(m) and not path.has(m):
				return false
	return true

## Tunnels that head toward a glint (ore within reach of their line), and deeper ones, are preferred.
func _score(cells: Array[Vector2i], s: Vector2i) -> float:
	var end: Vector2i = cells[cells.size() - 1]
	var sc := float(cells.size()) * 0.3
	for dx in range(1, 12):
		for dy in range(-3, 4):
			var q := end + Vector2i(s.x * dx, dy)
			if GLINT.has(world.get_tile(q)):
				sc += 3.0 / (1.0 + dx * 0.25)
	for c in cells:
		for dy in range(-2, 3):
			if GLINT.has(world.get_tile(c + Vector2i(0, dy))):
				sc += 2.0
	sc += float(end.y - world.surface_y) / maxf(1.0, float(front_y - world.surface_y)) * 2.0
	return sc

# ------------------------------------------------------------------ the dig front

## Earth or rock a gallery may run through: soft earth anywhere; near the front, anything plain the
## jaws can cut (deep down there is no soft earth left, and the bore would stay a lone 1-wide pipe).
func _cuttable(p: Vector2i) -> bool:
	var t := world.get_tile(p)
	if SOFT.has(t):
		return true
	return p.y >= front_y - FRONT_BAND * 2 and _plain_ok(p)

## A plain solid tile the colony may cut near the front: within the jaws' tier, never bedrock, a built
## wall or a structure (gates are simply above the tier, so they stay the player's to break).
func _plain_ok(p: Vector2i) -> bool:
	var t := world.get_tile(p)
	return t != Tiles.AIR and t != Tiles.BUILT_WALL and t != Tiles.BEDROCK and world.can_dig(p, Game.dig_tier) \
		and not world.has_flag(p, WorldData.FLAG_STRUCTURE)

## Front work: sink the bore a row (slowly), widen it to three near the front, cut a chamber now and then.
func _plan_front(fresh: Dictionary) -> void:
	var reach := js.reach()
	if front_y < Game.nest_cell.y + 6:
		return
	# sink: the bottom cells of the deepest tunnel, the tile right under them. Diggers waiting for work
	# (hungry) take the rest out of it: no breather between rows, the whole bottom row sinks, and the
	# bottom is cut out to three wide so up to six ants bite at once.
	var hungry_now := hungry()
	sinking = false
	bottom_cell = Vector2i(-1, -1)
	if not _bottom.is_empty():
		var bx := Game.nest_cell.x
		bottom_cell = _bottom[0]
		for b in _bottom:
			if absi(b.x - bx) < absi(bottom_cell.x - bx):
				bottom_cell = b
	if js.time >= _sink_ready or hungry_now:
		var n := 0
		var cap := 3 if hungry_now else 2
		for b in _bottom:
			var d := b + Vector2i.DOWN
			if n < cap and _plain_ok(d) and d.y < world.height - 3 and _sink_safe(d, reach) and js.water_at(b) < 0.1 and not fresh.has(d):
				fresh[d] = "sink"
				n += 1
		sinking = n > 0
		if hungry_now and _bottom.size() < 3:
			# a 1- or 2-wide bottom: cut its sides so the next row has room for a crew
			for b: Vector2i in _bottom.duplicate():
				for s: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
					var e: Vector2i = b + s
					if fresh.has(e) or not world.is_solid(e) or not _plain_ok(e) or not _safe(e, reach) or e.x < 3 or e.x > world.width - 4:
						continue
					fresh[e] = "sink"
					sinking = true
	# widen: bore cells near the front get to three wide (any cuttable tile, not just soft earth)
	var widened := 0
	var wcap := 10 if hungry_now else 6
	for c in _band:
		if widened >= wcap:
			break
		var w := _row_width(c)
		if w.y - w.x + 1 >= 3:
			continue
		var sides: Array[Vector2i] = [Vector2i(w.x - 1 - c.x, 0), Vector2i(w.y + 1 - c.x, 0)]
		if (c.x + c.y) % 2 == 1:
			sides.reverse()
		for s in sides:
			var n2 := c + s
			if fresh.has(n2) or not _plain_ok(n2) or not _safe(n2, reach) or n2.x < 3 or n2.x > world.width - 4:
				continue
			fresh[n2] = "widen"
			widened += 1
			break
	_plan_room(reach)

## Open cells in c's row either side of it (x range), at most 4 out.
func _row_width(c: Vector2i) -> Vector2i:
	var l := c.x
	var r := c.x
	while l > c.x - 4 and world.is_open(Vector2i(l - 1, c.y)):
		l -= 1
	while r < c.x + 4 and world.is_open(Vector2i(r + 1, c.y)):
		r += 1
	return Vector2i(l, r)

## Now and then a small chamber (4 wide, 2 high) is cut beside the bore a few rows above the front.
func _plan_room(reach: Dictionary) -> void:
	if js.time < _room_t or _band.is_empty():
		return
	for tn in tunnels:
		if tn.get("room", false):
			return
	_room_t = js.time + 8.0   # try again soon if nothing fits
	for tries in 12:
		var c: Vector2i = _band[Game.rng.randi() % _band.size()]
		if c.y > front_y - 3 or c.y < front_y - FRONT_BAND:
			continue
		var w := _row_width(c)
		var s := 1 if Game.rng.randf() < 0.5 else -1
		var edge := w.y if s > 0 else w.x
		var cells: Array[Vector2i] = []
		for k in range(1, 5):
			for dy in [0, -1]:
				cells.append(Vector2i(edge + s * k, c.y + dy))
		var good := true
		for p in cells:
			if not _plain_ok(p) or p.x < 3 or p.x > world.width - 4 or not _room_cell_ok(p, cells):
				good = false
				break
		if good:
			tunnels.append({"cells": cells, "i": 0, "start": c, "room": true, "t": js.time})
			_room_t = js.time + ROOM_GAP
			return

## A chamber cell stays clear of open space the colony hasn't reached (caves, pockets) and of water.
func _room_cell_ok(p: Vector2i, cells: Array) -> bool:
	var reach := js.reach()
	for d in N8:
		var m := p + d
		if cells.has(m):
			continue
		if world.is_open(m) and not reach.has(m):
			return false
		if js.water_at(m) > 0.1:
			return false
	return true

## How much self-found work is waiting (orders nobody has claimed yet): staffing reads this.
func open_work() -> int:
	var n := 0
	for c: Vector2i in auto:
		if js.dig_claimers(c) == 0:
			n += 1
	return n

# ------------------------------------------------------------------ work for ants

## Nearest auto order an ant can work: {cell, stand, kind} or {}. Ore first, then widening, then
## exploring; idle ants (helpers) only take ore and tunnels close to them.
func find_target(a: Ant, skip: Dictionary, helper: bool) -> Dictionary:
	if auto.is_empty():
		return {}
	var taken := js._taken_stands()
	var cands: Array = []
	for c: Vector2i in auto:
		var kind: String = auto[c]
		if skip.has(c) or js.dig_claimers(c) >= int(CAP[kind]):
			continue
		var d2 := Vector2(c - a.cell).length_squared()
		if helper and d2 > 30.0 * 30.0:
			continue
		var st := js.dig_stand(c, a.cell, taken)
		if st == JobsSystem.NO_CELL:
			continue
		var sc := sqrt(d2) + float(PRIORITY[kind])
		if not helper and c.y >= front_y - FRONT_BAND - 8:
			sc -= FRONT_PULL   # diggers go where the colony is growing: the front
		if not _need.is_empty() and kind == "ore" and _need.has(str(Tiles.DROP.get(world.get_tile(c), [""])[0])):
			sc -= NEED_PULL    # ...but what the next Mandibles lacks comes first (the gate waits on it)
		cands.append([sc, c, st, kind])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(5, cands.size()):
		var c: Vector2i = cands[i][1]
		var st: Vector2i = cands[i][2]
		if st != a.cell and js.nav.find_path(a.cell, st).is_empty():
			skip[c] = js.time + 4.0
			continue
		return {"cell": c, "stand": st, "kind": cands[i][3]}
	return {}

## A surface crumb nobody is fetching yet, reachable from the ant: the pickup dict or {}.
func find_crumb(a: Ant, skip: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for it in Game.pickups.items:
		if it.claimed or not it.get("forage", false) or skip.has(it.cell):
			continue
		var d := Vector2(it.cell - a.cell).length()
		if d < bd:
			bd = d
			best = it
	if best.is_empty():
		return {}
	var acc := js.nearest_walkable(best.cell, 1)
	if acc == JobsSystem.NO_CELL or (acc != a.cell and js.nav.find_path(a.cell, acc).is_empty()):
		skip[best.cell] = js.time + 5.0
		return {}
	return best

## Somewhere worth a look: a random dry floor cell of the nest, biased away from where the ant is.
func scout_spot(a: Ant) -> Vector2i:
	if _reach_keys.is_empty():
		return JobsSystem.NO_CELL
	var best := JobsSystem.NO_CELL
	var bs := -INF
	for i in 6:
		var c: Vector2i = _reach_keys[Game.rng.randi() % _reach_keys.size()]
		var d := Vector2(c - a.cell).length()
		var s := minf(d, 26.0) + Game.rng.randf() * 6.0
		if s > bs:
			bs = s
			best = c
	return best

# ------------------------------------------------------------------ forage

func _clear_sky() -> bool:
	return weather == null or int(weather.get("state")) == 0

func _drop_crumb() -> void:
	if not _clear_sky():
		return
	var n := 0
	for it in Game.pickups.items:
		if it.get("forage", false):
			n += 1
	if n >= MAX_CRUMBS + (2 if _sugar_short() else 0):
		return
	var reach := js.reach()
	for tries in 10:
		var x := Game.nest_cell.x + (1 if Game.rng.randf() < 0.5 else -1) * Game.rng.randi_range(7, 24)
		if x < 3 or x > world.width - 4:
			continue
		# the first open cell above the ground in this column
		var y := 0
		while y < world.surface_y + 4 and world.is_open(Vector2i(x, y + 1)):
			y += 1
		var c := Vector2i(x, y)
		if not world.is_open(c) or not world.is_solid(c + Vector2i.DOWN) or not reach.has(c) or js.water_at(c) > 0.05:
			continue
		Game.pickups.add(c, "sugar", 2 if _sugar_short() and js.time > 240.0 else 1)
		Game.pickups.items.back()["forage"] = true
		Game.pickups.items.back()["born"] = js.time
		return

func _sugar_short() -> bool:
	return Game.get_res("sugar") < 12

func _announce_ore(t: int) -> void:
	var res: String = ORE[t]
	if _told.has(res) or js.time < 20.0:
		return
	_told[res] = true
	js.toast.emit("Ants found %s by a tunnel and are mining it" % FOUND.get(res, res), 2)
