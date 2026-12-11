class_name EconDemoColony
extends Node2D
## DEMO ONLY: minimal brains so the economy loop can be seen without the jobs piece.
##  - diggers own one column of the rock band under the work chamber. While the band is locked they
##    gnaw at it (DigFx.reject -> sparks, clink, padlock, "needs Mandibles I"). Once `unleash()` is
##    called they smash down their column tile by tile, then turn into haulers.
##  - haulers ferry the nearest Game.pickups to its heap (Economy.drop_cell_for) and hand it in with
##    Economy.deposit. "low" haulers wait in the work chamber and only take spoil from down there, so
##    the first stone heads up the shaft the moment it breaks loose.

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
	_st[a] = {"role": role, "state": "gnaw" if role == "dig" else "idle", "wait": _rng.randf_range(0.0, 0.5),
		"item": {}, "target": Vector2i(column, EconDemoWorld.BAND_TOP), "col": column, "home": cell,
		"bite": _rng.randf_range(0.0, 0.3), "reject": _rng.randf_range(0.2, 1.6), "delay": 0.0}
	a.arrived.connect(_on_arrived.bind(a))
	return a

## The band just opened: diggers start smashing (slightly staggered so it reads as a wave of bites).
func unleash() -> void:
	unleashed = true
	var i := 0
	for a: EconDemoAnt in _st:
		var s: Dictionary = _st[a]
		if s.role == "dig":
			s.delay = 0.05 + absf(s.col - 29.5) * 0.04
			i += 1

func diggers_front() -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for a: EconDemoAnt in _st:
		if _st[a].role == "dig":
			sum += a.position
			n += 1
	return sum / n if n > 0 else Vector2.ZERO

## The hauler carrying the first load of `res`, if any (for the camera to follow).
func carrier_of(res: String) -> EconDemoAnt:
	for a: EconDemoAnt in _st:
		if a.carrying == res and _st[a].state == "to_drop":
			return a
	return null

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
					if s.role == "dig":
						_next_dig(a, s)
					else:
						_next_haul(a, s)

func _gnaw(a: EconDemoAnt, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if unleashed:
		s.delay -= delta
		if s.delay <= 0.0:
			s.state = "idle"
			s.wait = 0.0
		return
	a.heading = Vector2.DOWN
	s.bite -= delta
	if s.bite <= 0.0:
		s.bite = _rng.randf_range(0.28, 0.45)
		a.bite = 1.0
	s.reject -= delta
	if s.reject <= 0.0:
		s.reject = _rng.randf_range(1.2, 2.2)
		if Game.world.can_dig(t, Game.dig_tier):
			return
		if DigFx.instance != null:
			DigFx.reject(t)
		else:
			Game.emit_event("dig_rejected", {"cell": t, "ant": a})

func _next_dig(a: EconDemoAnt, s: Dictionary) -> void:
	var col: int = s.col
	var y := EconDemoWorld.BAND_TOP
	while y < Game.world.height and Game.world.is_open(Vector2i(col, y)):
		y += 1
	var t := Vector2i(col, y)
	if y > EconDemoWorld.BAND_TOP + EconDemoWorld.BAND_ROWS - 1 or not Game.world.can_dig(t, Game.dig_tier):
		# broke through into the cavity: help haul
		s.role = "haul"
		a.job = "haul"
		a.stats.speed = 4.5
		return
	s.target = t
	var stand := Vector2i(col, y - 1)
	if a.cell == stand:
		s.state = "dig"
	else:
		s.state = "to_dig"
		if (stand - a.cell).length_squared() <= 2:
			# one step down into the hole just opened (the ant's own cell may have lost its footing,
			# which nav would refuse)
			a.path = [stand] as Array[Vector2i]
			a.moving = true
		elif not a.go_to(stand, Game.nav):
			s.state = "idle"
			s.wait = 0.2

func _dig(a: EconDemoAnt, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if Game.world.is_open(t):
		s.state = "idle"
		s.wait = 0.05
		return
	a.heading = (WorldData.cell_to_pos(t) - a.position).normalized()
	s.bite -= delta
	if s.bite <= 0.0:
		s.bite = 0.16
		a.bite = 1.0
	Game.world.apply_dig(t, Game.dig_power * a.stats.dig * delta, Game.dig_tier)

func _next_haul(a: EconDemoAnt, s: Dictionary) -> void:
	var it := _nearest_pickup(a, s)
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

func _nearest_pickup(a: EconDemoAnt, s: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for it in Game.pickups.items:
		if it.claimed:
			continue
		if s.role == "low" and it.cell.y < EconDemoWorld.CHAMBER.position.y:
			continue
		var d := Vector2(it.cell - a.cell).length()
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
		"home":
			s.state = "idle"
			s.wait = 0.3
