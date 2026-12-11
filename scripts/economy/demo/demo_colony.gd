class_name EconDemoColony
extends Node2D
## DEMO ONLY: minimal brains so the economy loop can be seen without the jobs piece.
##  - diggers own one column of the rock band under the work chamber. While the band is locked they
##    strain against it: shove, bite, scrabble, shift to another spot, and now and then the rock throws
##    them off (DigFx.reject -> sparks, clink, padlock). Once `unleash()` is called they smash down their
##    column, drop into the hollow below and then fan out: each picks a different seam (iron, stone,
##    root, sugar) in the newly opened ground and tunnels straight to it, then works through the cluster.
##  - haulers ferry Game.pickups to their heaps (Economy.drop_cell_for), ore before plain spoil, and hand
##    them in with Economy.deposit. "low" haulers wait in the work chamber for the first loads.

const VALUE := {Tiles.ORE_IRON: 6.0, Tiles.ROOT: 4.0, Tiles.ROCK: 3.0, Tiles.ORE_SUGAR: 2.0}
const RES_PRIORITY := {"iron": 14.0, "fiber": 10.0, "stone": 8.0, "sugar": 6.0}

var _st := {}     ## Ant -> Dictionary state
var _rng := RandomNumberGenerator.new()
var unleashed := false

func _init() -> void:
	_rng.seed = 21

func spawn(cell: Vector2i, role: String, column := -1) -> EconDemoAnt:
	var a := EconDemoAnt.new()
	add_child(a)
	a.place(cell)
	a.job = "dig" if role == "dig" else "haul"
	a.stats.speed = 2.6 if role == "dig" else 4.5
	a.stats.dig = 11.0
	a.heading = Vector2.DOWN if role == "dig" else (Vector2.LEFT if _rng.randf() < 0.5 else Vector2.RIGHT)
	if role == "dig":
		a.tint = Color("b8502a")
		a.strain = true
		a.heading = Vector2(_rng.randf_range(-0.35, 0.35), 1.0).normalized()
	_st[a] = {"role": role, "state": "gnaw" if role == "dig" else "idle", "wait": _rng.randf_range(0.0, 0.5),
		"item": {}, "target": Vector2i(column, EconDemoWorld.BAND_TOP), "col": column, "home": cell,
		"bite": _rng.randf_range(0.0, 0.3), "reject": _rng.randf_range(0.4, 2.4), "delay": 0.0,
		"shift": _rng.randf_range(0.6, 3.0), "goal": Vector2i(-1, -1), "fails": 0}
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
		var sc := a.position.y + (400.0 if a.carrying in ["iron", "stone", "fiber", "sugar"] else 0.0)
		if sc > bs:
			bs = sc
			best = a
	return best

## The band just opened: diggers start smashing (slightly staggered so it reads as a wave of bites).
func unleash() -> void:
	unleashed = true
	for a: EconDemoAnt in _st:
		var s: Dictionary = _st[a]
		if s.role == "dig":
			s.delay = 0.05 + absf(s.col - 29.5) * 0.05
			a.strain = false

func _process(delta: float) -> void:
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
						_:
							_next_haul(a, s)

# ---------------- before the upgrade: straining against the band ----------------

func _gnaw(a: EconDemoAnt, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if unleashed:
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
		if DigFx.instance != null:
			DigFx.reject(t)
		else:
			Game.emit_event("dig_rejected", {"cell": t, "ant": a})
	# every few seconds try a different spot along the band (a step left or right and back)
	s.shift -= delta
	if s.shift <= 0.0:
		s.shift = _rng.randf_range(1.6, 3.4)
		var home: Vector2i = Vector2i(s.col, EconDemoWorld.BAND_TOP - 1)
		var nx := home.x + (_rng.randi_range(-1, 1) if a.cell == home else 0)
		var dest := Vector2i(nx, home.y)
		if dest != a.cell and Game.world.is_open(dest):
			a.path = [dest] as Array[Vector2i]
			a.moving = true
			s.target = dest + Vector2i.DOWN
		elif a.cell != home:
			a.path = [home] as Array[Vector2i]
			a.moving = true
			s.target = home + Vector2i.DOWN

# ---------------- after the upgrade: smash the column ----------------

func _next_dig(a: EconDemoAnt, s: Dictionary) -> void:
	var col: int = s.col
	var y := EconDemoWorld.BAND_TOP
	while y < Game.world.height and Game.world.is_open(Vector2i(col, y)):
		y += 1
	var t := Vector2i(col, y)
	if y > EconDemoWorld.BAND_TOP + EconDemoWorld.BAND_ROWS - 1 or not Game.world.can_dig(t, Game.dig_tier):
		# through the band: go and find something worth digging in the new ground
		s.role = "explore"
		s.wait = _rng.randf_range(0.0, 0.25)
		a.stats.speed = 3.2
		return
	s.target = t
	_step_or_dig(a, s, Vector2i(col, y - 1), t)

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
	if g.x < 0 or not _valuable(Game.world.get_tile(g)):
		s.goal = _pick_goal(a, s)
		g = s.goal
		if g.x < 0:
			s.role = "haul"
			a.job = "haul"
			a.stats.speed = 4.5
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
		s.bite = 0.16
		a.bite = 1.0
	Game.world.apply_dig(t, Game.dig_power * a.stats.dig * delta, Game.dig_tier)

# ---------------- hauling ----------------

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
		it.claimed = true # unreachable, leave it
		return
	it.claimed = true
	s.item = it
	s.state = "to_pick"
	if not _go(a, stand):
		it.claimed = false
		s.state = "idle"
		s.wait = 0.4

## Nearest pickup, with ore counted as much closer than plain spoil (the colony wants the good stuff).
func _best_pickup(a: EconDemoAnt, s: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for it in Game.pickups.items:
		if it.claimed:
			continue
		if s.role == "low" and it.cell.y < EconDemoWorld.CHAMBER.position.y:
			continue
		var d := Vector2(it.cell - a.cell).length() - float(RES_PRIORITY.get(it.res, 0.0))
		if d < bd:
			bd = d
			best = it
	return best

## go_to that copes with an ant whose own cell just lost its footing (the floor under it was dug):
## it first steps to a neighbouring walkable cell.
func _go(a: EconDemoAnt, target: Vector2i) -> bool:
	if Game.nav.is_walkable(a.cell):
		return a.go_to(target, Game.nav)
	for d in [Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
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

func _on_arrived(a: EconDemoAnt) -> void:
	var s: Dictionary = _st[a]
	match s.state:
		"to_pick":
			var it: Dictionary = s.item
			if not Game.pickups.items.has(it):
				s.state = "idle"
				return
			Game.pickups.take(it)
			a.carrying = it.res
			a.carry_amount = it.amount
			a.bite = 1.0
			s.state = "to_drop"
			if not _go(a, Economy.drop_cell_for(it.res)):
				s.state = "idle"
		"to_drop":
			Economy.deposit(a, a.carrying, a.carry_amount)
			a.carrying = ""
			a.carry_amount = 0
			s.state = "idle"
			s.wait = 0.1
		"to_dig":
			s.state = "dig"
		"step":
			s.state = "idle"
			s.wait = 0.0
		"home":
			s.state = "idle"
			s.wait = 0.3
