class_name EconDemoColony
extends Node2D
## DEMO ONLY: minimal brains so the economy can be seen working without the jobs piece.
## Haulers ferry the nearest Game.pickups to their heap (Economy.drop_cell_for) and call
## Economy.deposit. Diggers chew through `dig_queue`; a tile above Game.dig_tier fires
## Game.event "dig_rejected" and the digger keeps gnawing, so it breaks through right after an upgrade.

var dig_queue: Array[Vector2i] = []
var _st := {}     ## Ant -> Dictionary state
var _bits: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0

func spawn(cell: Vector2i, role: String) -> Ant:
	var a := Ant.new()
	add_child(a)
	a.place(cell)
	a.job = role
	a.stats.speed = 2.2
	a.stats.dig = 3.5
	var badge := EconDemoCarry.new()
	a.add_child(badge)
	_st[a] = {"role": role, "state": "idle", "wait": _rng.randf_range(0.0, 0.3), "item": {}, "load": [],
		"target": Vector2i(-1, -1), "reject_cd": 0.0}
	a.arrived.connect(_on_arrived.bind(a))
	return a

func _walkable_near(c: Vector2i) -> Vector2i:
	if Game.nav.is_walkable(c):
		return c
	for r in range(1, 3):
		for d in [Vector2i(0, r), Vector2i(-r, 0), Vector2i(r, 0), Vector2i(0, -r), Vector2i(-r, r), Vector2i(r, r)]:
			if Game.nav.is_walkable(c + d):
				return c + d
	return Vector2i(-1, -1)

func _process(delta: float) -> void:
	_time += delta
	for a: Ant in _st:
		var s: Dictionary = _st[a]
		s.wait -= delta
		if s.state == "idle" and s.wait <= 0.0:
			if s.role == "dig":
				_next_dig(a, s)
			else:
				_next_haul(a, s)
		elif s.state == "dig":
			_dig(a, s, delta)
	for b in _bits:
		b.v.y += 300.0 * delta
		b.p += b.v * delta
	_bits = _bits.filter(func(b: Dictionary) -> bool: return _time - b.t0 < 0.5)
	queue_redraw()

func _next_haul(a: Ant, s: Dictionary) -> void:
	var it := Game.pickups.nearest_unclaimed(a.cell)
	if it.is_empty():
		s.wait = 0.4
		return
	var stand := _walkable_near(it.cell)
	if stand.x < 0:
		it.claimed = true # unreachable, leave it
		return
	it.claimed = true
	s.item = it
	s.state = "to_pick"
	if not a.go_to(stand, Game.nav):
		it.claimed = false
		s.state = "idle"
		s.wait = 0.5

func _next_dig(a: Ant, s: Dictionary) -> void:
	while not dig_queue.is_empty() and Game.world.is_open(dig_queue[0]):
		dig_queue.pop_front()
	if dig_queue.is_empty():
		s.role = "haul"
		return
	# take the first queued tile no other digger is on, else share the first
	var target := dig_queue[0]
	for c in dig_queue:
		if Game.world.is_open(c):
			continue
		var taken := false
		for o: Ant in _st:
			if o != a and _st[o].target == c:
				taken = true
		if not taken:
			target = c
			break
	var stand := Game.nav.stand_cell_for(target, a.cell)
	if stand.x < 0:
		s.wait = 0.3
		return
	s.target = target
	s.state = "to_dig"
	a.go_to(stand, Game.nav)

func _on_arrived(a: Ant) -> void:
	var s: Dictionary = _st[a]
	match s.state:
		"to_pick":
			var it: Dictionary = s.item
			Game.pickups.take(it)
			s.load = [[it.res, it.amount]]
			# Bigger Loads: grab more nearby spoil of any kind on the same trip
			for _k in Game.carry_capacity - 1:
				var more := Game.pickups.nearest_unclaimed(a.cell)
				if more.is_empty() or Vector2(more.cell - a.cell).length() > 3.0:
					break
				Game.pickups.take(more)
				s.load.append([more.res, more.amount])
			a.carrying = it.res
			a.carry_amount = it.amount
			s.state = "to_drop"
			if not a.go_to(Economy.drop_cell_for(it.res), Game.nav):
				s.state = "idle"
		"to_drop":
			for l: Array in s.load:
				Economy.deposit(a, l[0], l[1])
			s.load = []
			a.carrying = ""
			a.carry_amount = 0
			s.state = "idle"
			s.wait = 0.12
		"to_dig":
			s.state = "dig"

func _dig(a: Ant, s: Dictionary, delta: float) -> void:
	var t: Vector2i = s.target
	if Game.world.is_open(t):
		s.state = "idle"
		s.target = Vector2i(-1, -1)
		return
	a.heading = (WorldData.cell_to_pos(t) - a.position).normalized()
	a.queue_redraw()
	if Game.world.can_dig(t, Game.dig_tier):
		if _rng.randf() < delta * 14.0:
			_bit(t, Tiles.BASE_COLOR[Game.world.get_tile(t)])
		var tier := Tiles.tier(Game.world.get_tile(t))
		if Game.world.apply_dig(t, Game.dig_power * a.stats.dig * delta, Game.dig_tier) and tier > 0:
			_carry_own_spoil(a, s, t)
	else:
		s.reject_cd -= delta
		if s.reject_cd <= 0.0:
			s.reject_cd = 1.6
			Game.emit_event("dig_rejected", {"cell": t, "ant": a})
			for i in 4:
				_bit(t, Color(1, 0.9, 0.6))

## Diggers carry newly unlocked material (tier > 0) home themselves, so the first stone reaches
## the nest without waiting for a hauler to walk all the way down.
func _carry_own_spoil(a: Ant, s: Dictionary, t: Vector2i) -> void:
	for it in Game.pickups.items:
		if it.cell == t and not it.claimed:
			Game.pickups.take(it)
			s.load = [[it.res, it.amount]]
			a.carrying = it.res
			s.target = Vector2i(-1, -1)
			s.state = "to_drop"
			if not a.go_to(Economy.drop_cell_for(it.res), Game.nav):
				s.state = "idle"
			return

func _bit(c: Vector2i, col: Color) -> void:
	var p := WorldData.cell_to_pos(c) + Vector2(_rng.randf_range(-5, 5), -4)
	_bits.append({"p": p, "v": Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-90, -30)), "t0": _time,
		"col": col.lightened(0.15)})

func _draw() -> void:
	for b in _bits:
		var k: float = 1.0 - (_time - b.t0) / 0.5
		draw_rect(Rect2(b.p, Vector2(1.6, 1.6)), Color(b.col, k))
