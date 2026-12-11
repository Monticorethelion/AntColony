class_name EconDemoColony
extends Node2D
## DEMO ONLY: minimal brains so the economy loop can be seen without the jobs piece. The colony is an
## always-on economy: whatever the player buys, and in whatever order, dirt and clay keep arriving.
##  - band crew ("dig"): six diggers in the work chamber, each owning two columns of the rock band.
##    While the band is locked they strain against it (shove, bite, scrabble, thrown off with sparks).
##    Once `unleash()` is called (Mandibles I) they smash both columns down at full power, drop into
##    the hollow below and fan out to the seams of the new layer (iron, stone, root, sugar).
##  - tunnelers ("tunnel"): always digging soft earth - two-tall side galleries off the shaft, then
##    any diggable earth next to the tunnels. They are the steady dirt/clay income. Diggers that run
##    out of seams join them.
##  - haulers ferry Game.pickups to their heaps (Economy.drop_cell_for). They take what the goal
##    still needs first, carry Game.carry_capacity pieces per trip (Bigger Loads), and never leave a
##    load lying for good: an unreachable one is retried a little later. "low" haulers work the dig
##    face and wait in the work chamber when there is nothing to carry.

const VALUE := {Tiles.ORE_AMBER: 7.0, Tiles.ORE_IRON: 6.0, Tiles.ROOT: 4.0, Tiles.ROCK: 3.0, Tiles.ORE_SUGAR: 2.0}
const ORE := ["iron", "stone", "fiber", "sugar", "amber"]
## Rarer finds jump the queue a little more (stone lies around by the dozen, iron doesn't).
const RARITY := {"iron": 12.0, "fiber": 9.0, "amber": 12.0, "sugar": 4.0}
const TUNNEL_DIG := 2.0   ## soft-earth digging strength (dirt 0.5 s, clay 1.25 s at Strong Jaws 0)
const SMASH_DIG := 45.0   ## band crew right after Mandibles I: a rock tile in a few frames
const SEAM_DIG := 9.0
const EXPLORE_T := 600.0  ## seconds the band crew works the seams before it turns to hauling
const SIEGE_N := [1, 2, 3, 4]   ## band crew members that go on to camp at the next gate once through
const REJECT_GAP := 1.1   ## one "can't bite this" padlock at a time across the whole crew
## Side galleries the tunnelers carve, in order: [bottom row, direction, first x, last x]. Two tiles
## tall, starting from the shaft (or the work chamber) so the first stand cell is already open.
const GALLERIES := [
	[22, -1, 29, 3], [25, 1, 32, 56], [26, -1, 29, 3], [21, 1, 32, 56], [31, -1, 24, 3], [31, 1, 37, 56],
]

var _st := {}     ## Ant -> Dictionary state
var _rng := RandomNumberGenerator.new()
var _gal_owner := {}  ## gallery index -> ant working it
var _gal_done := {}   ## gallery index -> true when finished / blocked
var _time := 0.0
var _settle_t := 0.0
var unleashed := false
var _reject_t := -10.0

func _init() -> void:
	_rng.seed = 21

func spawn(cell: Vector2i, role: String, column := -1) -> EconDemoAnt:
	var up := role == "haul_up"
	if up:
		role = "haul"
	var a := EconDemoAnt.new()
	add_child(a)
	a.place(cell)
	a.job = "dig" if role in ["dig", "tunnel"] else "haul"
	a.stats.speed = 2.6 if role == "dig" else (2.4 if role == "tunnel" else 4.5)
	a.stats.dig = TUNNEL_DIG if role == "tunnel" else 11.0
	a.heading = Vector2.DOWN if role == "dig" else (Vector2.LEFT if _rng.randf() < 0.5 else Vector2.RIGHT)
	if role == "dig":
		a.tint = Color("b8502a")
		a.strain = true
		a.heading = Vector2(_rng.randf_range(-0.35, 0.35), 1.0).normalized()
	elif role == "tunnel":
		a.tint = Color("b8502a")
	_st[a] = {"role": role, "state": "gnaw" if role == "dig" else "idle", "wait": _rng.randf_range(0.0, 0.5),
		"items": [], "target": Vector2i(column, EconDemoWorld.BAND_TOP), "col": column, "home": cell,
		"row": EconDemoWorld.BAND_TOP, "last": EconDemoWorld.BAND_TOP + EconDemoWorld.BAND_ROWS - 1, "go": false,
		"bite": _rng.randf_range(0.0, 0.3), "reject": _rng.randf_range(0.4, 2.4), "delay": 0.0,
		"shift": _rng.randf_range(0.6, 3.0), "goal": Vector2i(-1, -1), "gal": -1, "n": _st.size(), "up": up}
	a.arrived.connect(_on_arrived.bind(a))
	return a

## A hauler carrying a load (finds from the new layer first), deepest first - the autoplay camera rides
## up the shaft with it.
func loaded_hauler() -> EconDemoAnt:
	var best: EconDemoAnt = null
	var bs := -INF
	for a: EconDemoAnt in _st:
		if a.carrying == "":
			continue
		var sc := a.position.y + (400.0 if a.carrying in ORE else 0.0) + (800.0 if a.carrying == "amber" else 0.0)
		if sc > bs:
			bs = sc
			best = a
	return best

## A Mandibles tier just broke its layer open (Economy's "breakthrough"): the crew camped at that gate
## smashes down in a wave from the middle outwards. With nobody camped there (e.g. the gate is still
## under plain earth), the nearest few workers tunnel to the gate instead.
func unleash(tier := 1, gate := Vector2i(-1, -1)) -> void:
	unleashed = true
	var n := 0
	var mid := 0.0
	var crew: Array[EconDemoAnt] = []
	for a: EconDemoAnt in _st:
		var s: Dictionary = _st[a]
		if s.role == "dig" and s.state in ["gnaw", "to_siege"] and not s.go:
			crew.append(a)
			mid += s.col + 0.5
	if not crew.is_empty():
		mid /= crew.size()
	for a in crew:
		var s: Dictionary = _st[a]
		s.go = true
		s.delay = 0.04 + absf(s.col + 0.5 - mid) * 0.035
		s.last = _layer_bottom(s.col, s.row, tier)
		a.strain = false
		a.stats.dig = SMASH_DIG
		n += 1
	if n > 0 or gate.x < 0:
		return
	# nobody at the gate: the nearest four tunnel there
	var all: Array = _st.keys()
	all.sort_custom(func(p: EconDemoAnt, q: EconDemoAnt) -> bool:
		return p.cell.distance_squared_to(gate) < q.cell.distance_squared_to(gate))
	for a: EconDemoAnt in all.slice(0, 4):
		var s: Dictionary = _st[a]
		if s.role == "tunnel" or a.carrying != "":
			continue
		s.role = "explore"
		s.goal = gate
		s.force = true
		s.state = "idle"
		s.explore_until = _time + EXPLORE_T
		a.stats.speed = 3.2
		a.stats.dig = SEAM_DIG

## Last row of the tier-`tier` layer under (col, row) (how deep the smash crew has to bite).
func _layer_bottom(col: int, row: int, tier: int) -> int:
	var y := row
	while y < row + 6 and Tiles.tier(Game.world.get_tile(Vector2i(col, y + 1))) >= tier:
		y += 1
	return y

## Through a layer: crew member n camps at the next Mandibles tier's gate (straining against it, as the
## first crew did at the rock band) if the colony already stands at that gate; false otherwise.
func _start_siege(a: EconDemoAnt, s: Dictionary) -> bool:
	var tier := Game.dig_tier + 1
	var k := SIEGE_N.find(int(s.n))
	if tier > 3 or k < 0 or Economy.instance == null:
		return false
	var pv := Economy.instance.frontier.preview(tier, a.position)
	var g: Vector2i = pv.get("gate", Vector2i(-1, -1))
	if g.x < 0 or int(pv.get("earth", 1)) > 0:
		return false
	var cols := _siege_cols(tier, g)
	if k >= cols.size():
		return false
	var col: int = cols[k].x
	var row: int = cols[k].y
	s.role = "dig"
	s.go = false
	s.col = col
	s.row = row
	s.target = Vector2i(col, row)
	s.state = "to_siege"
	a.strain = true
	a.stats.dig = 11.0
	a.stats.speed = 3.6
	if not _go(a, Vector2i(col, row - 1)):
		s.state = "gnaw"   # can't walk there right now: gnaw where it stands, retry on the next shift
	return true

## Column pairs along the gate's layer where an ant can stand on open floor right above it:
## [(x, top row)], nearest the gate first, two columns apart.
func _siege_cols(tier: int, g: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var w := Game.world
	for x in range(g.x - 9, g.x + 10):
		for y in range(g.y - 2, g.y + 3):
			var c := Vector2i(x, y)
			if Tiles.tier(w.get_tile(c)) == tier and w.is_open(c + Vector2i.UP) and Game.nav.is_walkable(c + Vector2i.UP) \
					and Tiles.tier(w.get_tile(c + Vector2i.RIGHT)) == tier and not Economy.is_hidden(c):
				out.append(c)
				break
	out.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return absi(p.x - g.x) < absi(q.x - g.x))
	var picked: Array[Vector2i] = []
	for c in out:
		var clash := false
		for q in picked:
			if absi(q.x - c.x) < 2:
				clash = true
		if not clash:
			picked.append(c)
	picked.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return p.x < q.x)
	return picked

func _process(delta: float) -> void:
	_time += delta
	_settle_t -= delta
	if _settle_t <= 0.0:
		_settle_t = 0.2
		_settle_pickups()
	for a: EconDemoAnt in _st:
		var s: Dictionary = _st[a]
		s.wait -= delta
		match s.state:
			"gnaw":
				_gnaw(a, s, delta)
			"dig":
				_dig(a, s, delta)
			"idle":
				if s.wait <= 0.0:
					match s.role:
						"dig":
							_next_dig(a, s)
						"explore":
							_next_explore(a, s)
						"tunnel":
							_next_tunnel(a, s)
						_:
							_next_haul(a, s)

# ---------------- before the upgrade: straining against the band ----------------

func _gnaw(a: EconDemoAnt, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if s.go:
		s.delay -= delta
		if s.delay <= 0.0:
			s.state = "idle"
			s.wait = 0.0
		return
	if a.moving:
		return
	# rock side to side looking for purchase: each ant pushes at its own angle
	s.ph = float(s.get("ph", _rng.randf() * TAU)) + delta * 2.2
	var aim := (WorldData.cell_to_pos(t) - a.position).normalized().rotated(sin(s.ph) * 0.55)
	a.heading = a.heading.lerp(aim, minf(delta * 6.0, 1.0)).normalized()
	s.bite -= delta
	if s.bite <= 0.0:
		s.bite = _rng.randf_range(0.22, 0.4)
		a.bite = 1.0
		if Economy.instance != null and Economy.instance.lock_fx != null:
			Economy.instance.lock_fx.scrape(t, a.position)
	s.reject -= delta
	if s.reject <= 0.0:
		s.reject = _rng.randf_range(1.2, 2.6)
		if Game.world.can_dig(t, Game.dig_tier):
			return
		a.recoil = 1.0
		if _time - _reject_t > REJECT_GAP:
			_reject_t = _time
			if DigFx.instance != null:
				DigFx.reject(t)
			else:
				Game.emit_event("dig_rejected", {"cell": t, "ant": a})
	# every few seconds try the other column it owns (a step aside and back)
	s.shift -= delta
	if s.shift <= 0.0:
		s.shift = _rng.randf_range(1.6, 3.4)
		var home: Vector2i = Vector2i(s.col, s.row - 1)
		var dest := home + Vector2i.RIGHT if a.cell == home else home
		if Game.world.is_open(dest):
			a.path = [dest] as Array[Vector2i]
			a.moving = true
			s.target = dest + Vector2i.DOWN

# ---------------- after the upgrade: smash both columns ----------------

func _floor_y(col: int, top: int) -> int:
	var y := top
	while y < Game.world.height and Game.world.is_open(Vector2i(col, y)):
		y += 1
	return y

func _next_dig(a: EconDemoAnt, s: Dictionary) -> void:
	var col: int = s.col
	var last: int = s.last
	var ya := _floor_y(col, s.row)
	var yb := _floor_y(col + 1, s.row)
	# keep the pair level: bite the neighbour column down to this one's depth first
	var t := Vector2i(col + 1, yb) if yb <= ya and yb <= last else Vector2i(col, ya)
	if t.y > last or not Game.world.can_dig(t, Game.dig_tier) or Economy.is_hidden(t):
		# through the band: camp at the next gate, or go and find something worth digging in the new ground
		if _start_siege(a, s):
			return
		s.role = "explore"
		s.explore_until = _time + EXPLORE_T
		s.wait = _rng.randf_range(0.0, 0.2)
		a.stats.speed = 3.2
		a.stats.dig = SEAM_DIG
		return
	_step_or_dig(a, s, Vector2i(col, ya - 1), t)

## Stand on `stand` (walk there first) and dig `t`.
func _step_or_dig(a: EconDemoAnt, s: Dictionary, stand: Vector2i, t: Vector2i) -> void:
	s.target = t
	if a.cell == stand:
		s.state = "dig"
		return
	s.state = "to_dig"
	if (stand - a.cell).length_squared() <= 2:
		# one step into the hole just opened (the ant's own cell may have lost its footing, which nav
		# would refuse)
		a.path = [stand] as Array[Vector2i]
		a.moving = true
	elif not _go(a, stand):
		s.state = "idle"
		s.wait = 0.2

# ---------------- tunnelers: the steady dirt & clay income ----------------

func _soft(c: Vector2i) -> bool:
	var w := Game.world
	return w.in_bounds(c) and not w.is_open(c) and Tiles.DROP.has(w.get_tile(c)) \
		and w.can_dig(c, Game.dig_tier) and not Economy.is_hidden(c)

## Next cell of gallery `gi` to dig and where to stand for it, or {} when the gallery is finished.
func _gallery_step(gi: int) -> Dictionary:
	var g: Array = GALLERIES[gi]
	var row: int = g[0]
	var dir: int = g[1]
	var x: int = g[2]
	while x * dir <= int(g[3]) * dir:
		for y in [row - 1, row]:
			var c := Vector2i(x, y)
			if not Game.world.is_open(c):
				if not _soft(c):
					return {}   # ran into something it can't bite (rock band, the world edge): done
				var stand := Vector2i(x - dir, row)
				if not Game.world.is_open(stand):
					return {}
				return {"t": c, "stand": stand}
		x += dir
	return {}

func _next_tunnel(a: EconDemoAnt, s: Dictionary) -> void:
	var gi: int = s.gal
	var step := {}
	if gi >= 0:
		step = _gallery_step(gi)
		if step.is_empty():
			_gal_done[gi] = true
			_gal_owner.erase(gi)
			s.gal = -1
	if step.is_empty():
		# take the next free gallery; when they are all dug, any soft earth beside the tunnels
		for i in GALLERIES.size():
			if _gal_done.has(i) or _gal_owner.has(i):
				continue
			var st := _gallery_step(i)
			if st.is_empty():
				_gal_done[i] = true
				continue
			_gal_owner[i] = a
			s.gal = i
			step = st
			break
	if step.is_empty():
		step = _loose_earth(a)
	if step.is_empty():
		s.wait = 0.6
		return
	_step_or_dig(a, s, step.stand, step.t)

## Nearest diggable earth (anything that drops a resource) next to a walkable tunnel cell, below the
## stores. Widens tunnels and chambers forever, so the colony never runs out of work.
func _loose_earth(a: EconDemoAnt) -> Dictionary:
	var best := {}
	var bd := INF
	var nav := Game.nav
	for r in range(1, 14):
		for dy in range(-r, r + 1):
			for dx in [-r, r] if absi(dy) != r else range(-r, r + 1):
				var c: Vector2i = a.cell + Vector2i(dx, dy)
				if c.y < 20 or not _soft(c) or _claimed_dig(c, a):
					continue
				for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
					var stand: Vector2i = c + d
					if nav.is_walkable(stand):
						var dd := Vector2(c - a.cell).length() + (0.0 if d.y == 0 else 1.5) + _rng.randf() * 0.3
						if dd < bd:
							bd = dd
							best = {"t": c, "stand": stand}
						break
		if not best.is_empty():
			return best
	return best

func _claimed_dig(c: Vector2i, except: EconDemoAnt) -> bool:
	for b: EconDemoAnt in _st:
		if b != except and _st[b].state in ["dig", "to_dig"] and _st[b].target == c:
			return true
	return false

# ---------------- new ground: tunnel to the seams ----------------

func _valuable(t: int) -> bool:
	return VALUE.has(t) and Tiles.tier(t) <= Game.dig_tier

func _goals_taken(except: EconDemoAnt) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for b: EconDemoAnt in _st:
		if b != except and _st[b].role == "explore" and _st[b].goal.x >= 0:
			out.append(_st[b].goal)
	return out

## Best seam for this ant: close, valuable, and away from where the other diggers are heading.
func _pick_goal(a: EconDemoAnt, s: Dictionary) -> Vector2i:
	var taken := _goals_taken(a)
	var best := Vector2i(-1, -1)
	var bs := INF
	var y0 := EconDemoWorld.BAND_TOP + EconDemoWorld.BAND_ROWS
	for y in range(y0, mini(Game.world.height, y0 + 26)):
		for x in range(1, Game.world.width - 1):
			var c := Vector2i(x, y)
			var t := Game.world.get_tile(c)
			if not _valuable(t) or Economy.is_hidden(c):
				continue
			if s.has("bad") and (s.bad as Dictionary).has(c):
				continue
			var d := Vector2(c - a.cell).length()
			var score: float = d - float(VALUE[t]) * 1.5
			for g in taken:
				var gd := Vector2(g - c).length()
				if gd < 9.0:
					score += (9.0 - gd) * 4.0
			if score < bs:
				bs = score
				best = c
	return best

func _toward(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	var ax := absi(d.x)
	var ay := absi(d.y)
	if ax == 0 and ay == 0:
		return Vector2i.ZERO
	# staircase tunnels: mostly along the long axis, stepping on the short one in proportion
	if ay == 0 or (ax > ay * 2):
		return Vector2i(signi(d.x), 0)
	if ax == 0 or (ay > ax * 2):
		return Vector2i(0, signi(d.y))
	return Vector2i(signi(d.x), 0) if (from.x + from.y) % 2 == 0 else Vector2i(0, signi(d.y))

func _next_explore(a: EconDemoAnt, s: Dictionary) -> void:
	var g: Vector2i = s.goal
	if s.get("force", false) and (g.x < 0 or Game.world.is_open(g)):
		s.force = false
	if not s.get("force", false) and (g.x < 0 or not _valuable(Game.world.get_tile(g))):
		s.goal = _pick_goal(a, s)
		g = s.goal
		if g.x < 0 or _time > float(s.get("explore_until", INF)):
			# seams worked out: the crew turns to hauling what it dug (the tunnelers keep the
			# dirt & clay coming)
			s.goal = Vector2i(-1, -1)
			s.role = "haul"
			a.job = "haul"
			a.stats.speed = 4.5
			a.tint = Color("c2602e")
			return
	var step := _toward(a.cell, g)
	var tries: Array[Vector2i] = [step, Vector2i(step.y, step.x), Vector2i(-step.y, -step.x)]
	for st in tries:
		if st == Vector2i.ZERO:
			continue
		var n := a.cell + st
		if Game.world.is_open(n):
			if st != step and _rng.randf() < 0.5:
				continue
			a.path = [n] as Array[Vector2i]
			a.moving = true
			a.heading = Vector2(st)
			s.state = "step"
			return
		if Game.world.can_dig(n, Game.dig_tier) and not Economy.is_hidden(n):
			s.target = n
			s.state = "dig"
			return
	# boxed in by something we can't bite yet: forget this goal
	if not s.has("bad"):
		s.bad = {}
	s.bad[g] = true
	s.goal = Vector2i(-1, -1)
	s.wait = 0.1

func _dig(a: EconDemoAnt, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if Game.world.is_open(t) or not Game.world.can_dig(t, Game.dig_tier):
		s.state = "idle"
		s.wait = 0.05
		return
	a.heading = a.heading.lerp((WorldData.cell_to_pos(t) - a.position).normalized(), minf(delta * 12.0, 1.0)).normalized()
	s.bite -= delta
	if s.bite <= 0.0:
		s.bite = 0.16 if a.stats.dig < SMASH_DIG else 0.08
		a.bite = 1.0
	var old := Game.world.get_tile(t)
	Game.world.apply_dig(t, Game.dig_power * a.stats.dig * delta, Game.dig_tier)
	if s.role == "explore" and old in [Tiles.SOIL, Tiles.CLAY] and Game.world.is_open(t):
		# the seam crew packs the plain earth of its approach tunnel into the walls as it goes (the
		# tunnelers supply the dirt & clay): only the finds are left lying for the haulers
		for it in Game.pickups.items:
			if it.cell == t and not it.claimed and it.res in ["dirt", "clay"]:
				Game.pickups.take(it)
				break

# ---------------- hauling ----------------

## Loose pieces left hanging where a floor was dug out from under them drop to the new floor (one
## tile per pass, so the fall reads), where haulers can reach them.
func _settle_pickups() -> void:
	var moved := false
	for it in Game.pickups.items:
		if it.claimed:
			continue
		var below: Vector2i = it.cell + Vector2i.DOWN
		if Game.world.is_open(it.cell) and Game.world.is_open(below) and not Game.nav.is_walkable(it.cell):
			it.cell = below
			moved = true
	if moved:
		Game.pickups.changed.emit()

func _next_haul(a: EconDemoAnt, s: Dictionary) -> void:
	var it := _best_pickup(a, s)
	if it.is_empty():
		s.wait = 0.25
		if a.cell != s.home and not a.moving and s.role == "low":
			s.state = "home"
			_go(a, s.home)
		return
	var stand := _walkable_near(it.cell)
	if stand.x < 0:
		it.retry = _time + 1.5   # nobody can stand next to it yet (still falling, sealed in): later
		s.wait = 0.05
		return
	it.claimed = true
	s.items = [it]
	s.state = "to_pick"
	if not _go(a, stand):
		it.claimed = false
		it.retry = _time + 1.5
		s.state = "idle"
		s.wait = 0.1

## What the goal banner is waiting for (the next Mandibles, else whatever any card still needs).
func _wanted() -> Dictionary:
	var out := {}
	if not EconUpgrades.is_maxed("mandibles"):
		out = EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
	return out

## Nearest pickup, with what the goal still needs counted as much closer (the colony wants it first).
## "low" haulers stay down at the dig face; the others prefer whatever is nearest.
func _best_pickup(a: EconDemoAnt, s: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	var want := _wanted()
	for it in Game.pickups.items:
		if it.claimed or float(it.get("retry", -1.0)) > _time:
			continue
		if Economy.is_hidden(it.cell):
			continue
		var low: bool = it.cell.y >= EconDemoWorld.CHAMBER.position.y
		if s.role == "low" and not low:
			continue
		var d := Vector2(it.cell - a.cell).length()
		if s.up and not low:
			d -= 40.0
		if want.has(it.res):
			# the scarcer it is against the goal, the sooner it is fetched
			var need := float(EconUpgrades.next_cost("mandibles").get(it.res, 1))
			d -= 14.0 + 14.0 * clampf(float(want[it.res]) / maxf(need, 1.0), 0.0, 1.0) + float(RARITY.get(it.res, 0.0))
		elif it.res in ORE:
			d -= 6.0
		if d < bd:
			bd = d
			best = it
	return best

## go_to that copes with an ant whose own cell just lost its footing (the floor under it was dug):
## it first steps to a neighbouring walkable cell.
func _go(a: EconDemoAnt, target: Vector2i) -> bool:
	if Game.nav.is_walkable(a.cell):
		return a.go_to(target, Game.nav)
	# left standing in mid-air (the band under it was smashed): drop / scramble to the nearest
	# footing first, below before beside
	for r in range(1, 6):
		for d in [Vector2i(0, r), Vector2i(-1, r), Vector2i(1, r), Vector2i(-r, 0), Vector2i(r, 0), Vector2i(-r, r), Vector2i(r, r), Vector2i(0, -r)]:
			var n: Vector2i = a.cell + d
			if Game.nav.is_walkable(n):
				var p := Game.nav.find_path(n, target)
				if p.is_empty():
					continue
				a.path = p
				a.moving = true
				return true
	return false

func _walkable_near(c: Vector2i) -> Vector2i:
	if Game.nav.is_walkable(c):
		return c
	for r in range(1, 3):
		for d in [Vector2i(0, r), Vector2i(-r, 0), Vector2i(r, 0), Vector2i(0, -r), Vector2i(-r, r), Vector2i(r, r)]:
			if Game.nav.is_walkable(c + d):
				return c + d
	return Vector2i(-1, -1)

## Bigger Loads: after picking one piece up, gather more of the same resource lying right here.
func _top_up(a: EconDemoAnt) -> void:
	var cap := Game.carry_capacity
	if a.carry_amount >= cap:
		return
	for it in Game.pickups.items.duplicate():
		if a.carry_amount >= cap:
			break
		if it.claimed or it.res != a.carrying:
			continue
		if Vector2(it.cell - a.cell).length() > 2.9:
			continue
		Game.pickups.take(it)
		a.carry_amount += int(it.amount)

func _on_arrived(a: EconDemoAnt) -> void:
	var s: Dictionary = _st[a]
	match s.state:
		"to_pick":
			var it: Dictionary = s.items[0] if not (s.items as Array).is_empty() else {}
			if it.is_empty() or not Game.pickups.items.has(it):
				s.state = "idle"
				return
			Game.pickups.take(it)
			a.carrying = it.res
			a.carry_amount = it.amount
			_top_up(a)
			a.bite = 1.0
			s.state = "to_drop"
			if not _go(a, Economy.drop_cell_for(it.res)):
				# can't get home from here right now: put it back down and try again shortly
				Game.pickups.add(a.cell, a.carrying, a.carry_amount)
				a.carrying = ""
				a.carry_amount = 0
				s.state = "idle"
				s.wait = 0.5
		"to_drop":
			Economy.deposit(a, a.carrying, a.carry_amount)
			a.carrying = ""
			a.carry_amount = 0
			s.state = "idle"
			s.wait = 0.1
		"to_dig":
			s.state = "dig"
		"to_siege":
			s.state = "gnaw"
			s.reject = _rng.randf_range(0.4, 2.0)
		"step":
			s.state = "idle"
			s.wait = 0.0
		"home":
			s.state = "idle"
			s.wait = 0.3
