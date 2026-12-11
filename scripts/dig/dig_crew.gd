class_name DigCrew
extends RefCounted
## Demo-only crew brain for the dig showcase (the jobs piece owns the real brains). Drives ColonyAnts
## through the core Ant API in two roles:
##  - "dig":   picks the best exposed designated tile, walks beside it and bites it in a heavy rhythm
##             (WorldData.apply_dig). Too-hard tiles get pecked anyway: DigFx.reject -> the ant recoils.
##  - "haul":  takes loose spoil (Game.pickups) - what the next upgrade needs first, then ore, then the
##             nearest - scoops up to SCOOP pieces of it lying together, carries the load up to its heap
##             at the nest and hands it in with Economy.deposit (which banks it + plays the deposit juice).
## Dug spoil falls to the tunnel floor (see settle()), so haulers walk down to the dig front for it.

const BITE := 0.16          ## seconds between bites (soft earth)
const BITE_HARD := 0.3      ## seconds between bites into slate and harder
const BITE_DMG := 0.8       ## damage per bite at dig_power 1 (soil 2 bites, clay 4, slate 8)
const REJECT_GAP := 0.6
const NONE := Vector2i(-1, -1)
const TOSS := 4.5           ## haulers toss their load onto the heap from this many tiles away
const ORES := ["sugar", "iron", "amber"]
const SCOOP := 4            ## pieces of the same spoil one hauler gathers from a pile in one trip

var ants: Array[ColonyAnt] = []
var st := {}                ## ColonyAnt -> state Dictionary
var claimed := {}           ## tile -> ant
var designated: Array[Vector2i] = []
var unreachable := {}       ## designated tile -> true when no ant can get next to it
var frozen := false         ## hit-stop: skip ticks
var _reach := {}            ## walkable cells reachable from the nest (refreshed when the world changes)
var _reach_dirty := true
var _tier := -1
var deepest_reach := 0      ## deepest row any ant can currently walk to (the colony's real dig depth)
var rally: Array[Vector2i] = []  ## where idle haulers wait for loads (empty = at the nest)
var diggers_haul := true   ## idle diggers lend a hand hauling when nothing is marked
var wanted := {}            ## res -> true: what the next upgrade still needs (haulers fetch it first)
var focus_row := -1         ## >= 0: marked tiles at/below this row come first (a gate just opened: push on)
## Loose earth slumps: when a digger breaks a soft tile, the marked soft earth right under it gives way
## too, one tile after another (a short cascade), so a marked shaft through loam is a plunge, not a
## nibble. Loam runs deepest, clay only a tile; slate and harder never slump. Strong Jaws adds a tile.
var crumble := true
const SLUMP := {Tiles.SOIL: 5, Tiles.CLAY: 3, Tiles.ORE_SUGAR: 1}
const SLUMP_GAP := 0.07     ## seconds between tiles of one cascade
var _falls: Array = []      ## [seconds left, cell] pending slumps

func _init() -> void:
	Game.world.tile_changed.connect(func(_c: Vector2i) -> void: _reach_dirty = true)
	Game.world.tile_dug.connect(_on_dug)

func add(a: ColonyAnt, role: String) -> void:
	ants.append(a)
	a.job = role
	st[a] = {"role": role, "state": "idle", "wait": randf_range(0.0, 0.3), "target": NONE, "item": {},
		"bite": 0.0, "stand": NONE, "walk": 0.0, "base": Vector2.ZERO, "lunge": Vector2.ZERO, "rejects": 0}
	a.arrived.connect(_on_arrived.bind(a))

# ------------------------------------------------------------------ spoil physics

## A dug tile's pickup drops to the floor below it; anything resting above a freshly dug floor falls too.
func _on_dug(c: Vector2i, _old: int) -> void:
	for it in Game.pickups.items:
		var ic: Vector2i = it.cell
		if ic.x == c.x and ic.y <= c.y:
			it.cell = settle(ic)

static func settle(c: Vector2i) -> Vector2i:
	var w := Game.world
	while w.is_open(c + Vector2i(0, 1)):
		c.y += 1
	return c

# ------------------------------------------------------------------ reachability

func _refresh_reach() -> void:
	if _tier != Game.dig_tier:
		_tier = Game.dig_tier
		_reach_dirty = true
	if not _reach_dirty:
		return
	_reach_dirty = false
	_reach.clear()
	var start := Game.nest_cell
	if not Game.nav.is_walkable(start):
		for a in ants:
			if Game.nav.is_walkable(a.cell):
				start = a.cell
				break
	var q: Array[Vector2i] = [start]
	_reach[start] = true
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var n := c + d
			if not _reach.has(n) and Game.nav.is_walkable(n):
				_reach[n] = true
				q.append(n)
				deepest_reach = maxi(deepest_reach, n.y)
	_update_unreachable()

## A marked region (4-connected marked tiles the colony can bite now) is workable if any of its tiles
## touches a reachable cell: ants eat inward from there. Regions with no such contact - e.g. sealed
## behind a layer the mandibles can't bite yet - are flagged so the UI can say so. Locked tiles
## themselves are never flagged (they already show red + padlock).
func _update_unreachable() -> void:
	unreachable.clear()
	var w := Game.world
	var seen := {}
	for c in designated:
		if seen.has(c) or not w.can_dig(c, Game.dig_tier):
			continue
		var comp: Array[Vector2i] = []
		var q: Array[Vector2i] = [c]
		seen[c] = true
		var ok := false
		while not q.is_empty():
			var p: Vector2i = q.pop_back()
			comp.append(p)
			if not ok and stand_for(p, p).x >= 0:
				ok = true
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n := p + d
				if not seen.has(n) and w.has_flag(n, WorldData.FLAG_DESIGNATED) and w.can_dig(n, Game.dig_tier):
					seen[n] = true
					q.append(n)
		if not ok:
			for p in comp:
				unreachable[p] = true

func reachable(c: Vector2i) -> bool:
	return _reach.has(c)

## Reachable cell next to a tile to dig from; prefers above/beside (digging downward reads best).
func stand_for(target: Vector2i, from: Vector2i) -> Vector2i:
	var best := NONE
	var bd := INF
	for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		var c := target + d
		if _reach.has(c):
			var dd := Vector2(c - from).length() + (0.6 if d.y > 0 else 0.0) + (0.4 if d.x != 0 and d.y != 0 else 0.0)
			if dd < bd:
				bd = dd
				best = c
	return best

## Digging can leave an ant hanging in a cell that is no longer walkable (its floor was just dug), where
## nav can't start a path. Re-anchor it to the nearest walkable cell; the spline glides it there.
func _go(a: ColonyAnt, target: Vector2i) -> bool:
	if not Game.nav.is_walkable(a.cell):
		var best := NONE
		var bd := INF
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var c := a.cell + Vector2i(dx, dy)
				if Game.nav.is_walkable(c) and Vector2(dx, dy).length() < bd:
					bd = Vector2(dx, dy).length()
					best = c
		if best.x >= 0:
			a.cell = best
	return a.go_to(target, Game.nav)

# ------------------------------------------------------------------ tick

func tick(dt: float) -> void:
	for i in range(designated.size() - 1, -1, -1):
		if Game.world.is_open(designated[i]):
			designated.remove_at(i)
	_refresh_reach()
	# drop stale claims (an ant that wandered off to haul, or whose target changed, no longer holds it)
	for c: Vector2i in claimed.keys():
		var holder: ColonyAnt = claimed[c]
		var hs: Dictionary = st.get(holder, {})
		if hs.is_empty() or not (hs.state == "to_dig" or hs.state == "dig") or hs.target != c:
			claimed.erase(c)
	if frozen:
		return
	_tick_falls(dt)
	for a in ants:
		var s: Dictionary = st[a]
		s.wait -= dt
		match s.state:
			"idle":
				if s.wait <= 0.0:
					if s.role == "dig":
						_next_dig(a, s)
					else:
						_next_haul(a, s)
			"to_dig":
				s.walk += dt
				if Game.world.is_open(s.target):
					_release(a, s)
				elif a.cell == s.stand or _in_reach(a, s.target):
					# close enough to reach the face: bite from here instead of queueing for the exact spot
					a.stop()
					_start_dig(a, s)
				elif s.walk > 2.5:
					a.stop()   # jammed in the crowd: give the spot up and pick again
					_release(a, s)
			"dig":
				_dig(a, s, dt)
			"to_pick":
				if not Game.pickups.items.has(s.item):
					a.stop()
					s.state = "idle"
			"to_drop":
				# close enough to the heap: toss the load on (Economy's hop arcs it the rest of the way),
				# so the gallery mouth doesn't jam with ants queueing in and out
				if Vector2(a.cell - Economy.drop_cell_for(a.carrying)).length() <= TOSS:
					a.stop()
					_deposit(a, s)
			"drop_retry":
				if s.wait <= 0.0:
					s.state = "to_drop"
					if not _go(a, Economy.drop_cell_for(a.carrying)):
						s.state = "drop_retry"
						s.wait = 0.3
		# bite lunge / recoil: offset the resting ant along its line position
		if not a.moving and s.state == "dig":
			s.lunge = (s.lunge as Vector2).lerp(Vector2.ZERO, minf(dt * 12.0, 1.0))
			a.line_pos = s.base + s.lunge

func _release(a: ColonyAnt, s: Dictionary) -> void:
	if claimed.get(s.target) == a:
		claimed.erase(s.target)
	if s.state == "dig":
		a.line_pos = s.base
	s.target = NONE
	s.state = "idle"
	s.wait = 0.0
	s.rejects = 0

func _next_dig(a: ColonyAnt, s: Dictionary) -> void:
	var w := Game.world
	var opts: Array = []
	var has_open := false
	for c in designated:
		if claimed.has(c) or unreachable.has(c):
			continue
		var stand := stand_for(c, a.cell)
		if stand.x < 0:
			continue
		var ok := w.can_dig(c, Game.dig_tier)
		has_open = has_open or ok
		# near first (no long walks between bites), then top-down; locked tiles only when nothing else
		# is open (they get pecked + rejected)
		var score := Vector2(stand - a.cell).length() * 1.0 + c.y * 0.35 + (0.0 if ok else 60.0)
		if focus_row >= 0 and c.y >= focus_row and ok:
			score -= 30.0
		opts.append([score, c, stand])
	if opts.is_empty():
		s.wait = 0.25
		if not designated.is_empty() and has_reachable_work():
			_wait_at_front(a)   # the face is full right now: stand by just behind it, it moves fast
			return
		if s.role == "dig" and diggers_haul and Game.pickups.items.size() > 0:
			_next_haul(a, s) # nothing to dig: lend a hand hauling
		return
	opts.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	for o in opts.slice(0, 4):
		var c: Vector2i = o[1]
		var stand: Vector2i = o[2]
		var here := stand == a.cell or _in_reach(a, c)
		if here:
			a.stop()
		if here or _go(a, stand):
			s.target = c
			s.stand = stand
			s.walk = 0.0
			claimed[c] = a
			s.rejects = 0
			if here or not a.moving:
				_start_dig(a, s)
			else:
				s.state = "to_dig"
			return
	s.wait = 0.3

func _start_dig(a: ColonyAnt, s: Dictionary) -> void:
	s.state = "dig"
	s.bite = 0.08
	s.base = a.line_pos
	s.lunge = Vector2.ZERO

func _dig(a: ColonyAnt, s: Dictionary, dt: float) -> void:
	var w := Game.world
	var t: Vector2i = s.target
	if w.is_open(t):
		_release(a, s)
		return
	var dir: Vector2 = (WorldData.cell_to_pos(t) - (s.base as Vector2)).normalized()
	a.heading = dir
	a.work_t = 0.3
	s.bite -= dt
	if s.bite > 0.0:
		return
	if w.can_dig(t, Game.dig_tier):
		# hard rock is a slow, heavy grind; soft earth a quick nibble
		s.bite = BITE if Tiles.hp(w.get_tile(t)) <= 2.5 else BITE_HARD
		s.rejects = 0
		s.lunge = dir * 2.2
		var old := w.get_tile(t)
		if w.apply_dig(t, Game.dig_power * float(a.stats.dig) * BITE_DMG, Game.dig_tier):
			_after_break(a, s, t, old)
			_slump(t, old)
	else:
		s.bite = REJECT_GAP
		s.rejects += 1
		s.lunge = -dir * 3.5
		DigFx.reject(t)
		# step back now and then if something diggable is waiting elsewhere
		if s.rejects >= 3 and _has_open_work():
			_release(a, s)

## Queue the cascade under a freshly broken tile (see `crumble`).
func _slump(t: Vector2i, old: int) -> void:
	if not crumble or not SLUMP.has(old):
		return
	var n: int = SLUMP[old] + Game.level("jaws")
	# the loose face beside the bite caves in with it, then the column under it slumps away
	_fall_column(t, n, 0.0)
	for dx in [-1, 1]:
		var side := t + Vector2i(dx, 0)
		if _can_slump(side):
			_falls.append([SLUMP_GAP * 0.5, side])
			_fall_column(side, n, SLUMP_GAP * 0.5)

func _fall_column(t: Vector2i, n: int, delay: float) -> void:
	var c := t
	for k in n:
		c += Vector2i(0, 1)
		if not _can_slump(c):
			break
		_falls.append([delay + SLUMP_GAP * (k + 1), c])

func _can_slump(c: Vector2i) -> bool:
	var w := Game.world
	return SLUMP.has(w.get_tile(c)) and w.has_flag(c, WorldData.FLAG_DESIGNATED) and w.can_dig(c, Game.dig_tier)

func _tick_falls(dt: float) -> void:
	for i in range(_falls.size() - 1, -1, -1):
		_falls[i][0] -= dt
		if _falls[i][0] <= 0.0:
			var c: Vector2i = _falls[i][1]
			_falls.remove_at(i)
			var w := Game.world
			if w.is_solid(c) and w.has_flag(c, WorldData.FLAG_DESIGNATED) and w.can_dig(c, Game.dig_tier):
				w.apply_dig(c, 1.0e6, Game.dig_tier)

## The ant's body is right at the face: it can bite from where it is (no need to shuffle onto the
## exact stand cell - at a plunging face that shuffle costs more than the bite).
func _in_reach(a: ColonyAnt, t: Vector2i) -> bool:
	return Game.nav.is_walkable(a.cell) and a.position.distance_to(WorldData.cell_to_pos(t)) <= Tiles.TILE_SIZE * 1.9

## Any marked tile the crew can get at and bite (claimed or not)?
func has_reachable_work() -> bool:
	for c in designated:
		if not unreachable.has(c) and Game.world.can_dig(c, Game.dig_tier) and stand_for(c, c).x >= 0:
			return true
	return false

## Park a waiting digger a couple of cells above the deepest claimed face (out of the haulers' way).
func _wait_at_front(a: ColonyAnt) -> void:
	if a.moving:
		return
	var deepest := NONE
	for c: Vector2i in claimed:
		if c.y > deepest.y:
			deepest = c
	if deepest.x < 0:
		return
	var spot := deepest + Vector2i(0, -3)
	for k in 4:
		if _reach.has(spot):
			break
		spot.y += 1
	if _reach.has(spot) and (a.cell - spot).length_squared() > 4:
		_go(a, spot)

func _has_open_work() -> bool:
	for c in designated:
		if not claimed.has(c) and not unreachable.has(c) and Game.world.can_dig(c, Game.dig_tier):
			return true
	return false

## Diggers stay at the front; every drop (ore first) is left for the haulers to bring home.
func _after_break(a: ColonyAnt, s: Dictionary, t: Vector2i, _old: int) -> void:
	claimed.erase(t)
	a.line_pos = s.base
	s.target = NONE
	s.state = "idle"
	s.wait = 0.05

func _next_haul(a: ColonyAnt, s: Dictionary) -> void:
	var best := {}
	var bd := INF
	for it in Game.pickups.items:
		if it.claimed or not _reach.has(it.cell):
			continue
		# what the next upgrade still needs first, then heavier ore, then nearest
		var d := Vector2(it.cell - a.cell).length() - (8.0 if ORES.has(it.res) else 0.0) - (14.0 if wanted.has(it.res) else 0.0)
		if d < bd:
			bd = d
			best = it
	if best.is_empty():
		s.wait = 0.2
		var home := Game.nest_cell
		if not rally.is_empty():
			home = rally[ants.find(a) % rally.size()]
		if s.role == "haul" and Vector2(a.cell - home).length() > 3.0 and not a.moving:
			_go(a, home) # wait where the next load will turn up
		return
	best.claimed = true
	s.item = best
	if a.cell == best.cell:
		_pick_up(a, s)
	elif _go(a, best.cell):
		s.state = "to_pick"
	else:
		best.claimed = false
		s.wait = 0.4

## Take the claimed piece plus up to SCOOP-1 more of the same spoil lying on or beside that cell.
func _pick_up(a: ColonyAnt, s: Dictionary) -> void:
	var it: Dictionary = s.item
	var amount: int = it.amount
	var n := 1
	var cell: Vector2i = it.cell
	Game.pickups.take(it)
	for other in Game.pickups.items.duplicate():
		if n >= SCOOP:
			break
		if not other.claimed and other.res == it.res and absi((other.cell as Vector2i).x - cell.x) <= 1 and absi((other.cell as Vector2i).y - cell.y) <= 1:
			amount += int(other.amount)
			n += 1
			Game.pickups.take(other)
	a.carrying = it.res
	a.carry_amount = amount
	a.work_t = 0.25
	Game.emit_event("pickup", {"ant": a, "res": it.res, "amount": amount, "cell": it.cell})
	s.state = "to_drop"
	if not _go(a, Economy.drop_cell_for(it.res)):
		s.state = "drop_retry"
		s.wait = 0.3

func _on_arrived(a: ColonyAnt) -> void:
	var s: Dictionary = st[a]
	match s.state:
		"to_dig":
			if Game.world.is_open(s.target):
				_release(a, s)
			else:
				_start_dig(a, s)
		"to_pick":
			if Game.pickups.items.has(s.item):
				_pick_up(a, s)
			else:
				s.state = "idle"
		"to_drop":
			_deposit(a, s)

func _deposit(a: ColonyAnt, s: Dictionary) -> void:
	Economy.deposit(a, a.carrying, a.carry_amount)
	a.carrying = ""
	a.carry_amount = 0
	a.work_t = 0.2
	s.item = {}
	s.state = "idle"
	s.wait = 0.1

## Every busy digger is stuck on a locked tile and nothing diggable is waiting.
func all_blocked() -> bool:
	if designated.is_empty() or _has_open_work():
		return false
	var any := false
	for a in ants:
		var s: Dictionary = st[a]
		if s.state == "dig" or s.state == "to_dig":
			any = true
			if Game.world.can_dig(s.target, Game.dig_tier):
				return false
	return any
