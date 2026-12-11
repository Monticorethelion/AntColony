class_name NestLife
extends RefCounted
## Background nest life: a few extra ants that are NOT on the player's roster (job == JOB) and keep
## the colony visibly busy wherever the player's job ants are not: foragers trek out along the
## surface, bite a crumb loose and carry it home down the nest mouth (laying the scent highway as
## they go), nurses fuss over the brood niches, house workers potter about the galleries.
## They live "behind the glass" (ColonyAnt.background: drawn a touch smaller, hazier, behind props,
## never colliding with or blocking roster ants) so they never read as the ants the player commands.
## Sites are derived from the live world (surface row, nest floors near Game.nest_cell, a
## BroodChamber's interior if one is in the scene) and refreshed as tunnels are dug.

const JOB := "nest"
const CRUMBS := ["seed", "leaf", "food", "seed"]

var colony: AntColony
var ants: Array[ColonyAnt] = []
var surface: Array[Vector2i] = []
var nest: Array[Vector2i] = []
var brood: Array[Vector2i] = []
var _refresh := 0.0

func _init(c: AntColony) -> void:
	colony = c

## Spawn `count` background ants. `scale` matches them to the roster's visual scale.
func populate(count: int, scale := 1.0) -> void:
	_scan()
	if nest.is_empty() and surface.is_empty():
		return
	for i in count:
		var role := "forager"
		var caste := "worker"
		if i % 5 == 2 and not brood.is_empty():
			role = "nurse"
			caste = "nurse"
		elif i % 5 == 4:
			role = "house"
		elif i % 7 == 6:
			caste = "carrier"
		var pool := surface if role == "forager" and i % 2 == 0 and not surface.is_empty() else (brood if role == "nurse" else nest)
		if pool.is_empty():
			pool = nest if not nest.is_empty() else surface
		var a := colony.spawn(caste, pool[randi() % pool.size()], role)
		a.job = JOB
		a.background = true
		a.far = 1.0
		a._apply_caste()
		a.size *= scale
		a.dwell = randf_range(0.0, 2.5)
		if role == "forager" and randf() < 0.5:
			a.carrying = CRUMBS[randi() % CRUMBS.size()]
		ants.append(a)

func update(a: ColonyAnt, dt: float) -> void:
	if a.moving:
		return
	if a.dwell > 0.0:
		a.dwell -= dt
		return
	if a.errand != "":
		_arrive(a)
		return
	_next(a)

## Called once per physics frame by AntColony: refresh the site lists now and then (tunnels grow).
func step(dt: float) -> void:
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 4.0
		_scan()
	ants = ants.filter(func(x): return is_instance_valid(x))

func _arrive(a: ColonyAnt) -> void:
	match a.errand:
		"crumb":
			# bite a crumb loose from the litter: head down, jaws working
			a.look = Vector2(a.heading.x, 0.6).normalized() if a.heading.x != 0.0 else Vector2.RIGHT
			a.work_t = randf_range(0.6, 1.0)
			a.dwell = a.work_t + 0.15
			a.carrying = CRUMBS[randi() % CRUMBS.size()]
		"home":
			a.carrying = ""
			a.work_t = 0.45
			a.dwell = randf_range(0.5, 1.6)
		"tend":
			a.look = Vector2(0, 1)
			a.work_t = randf_range(0.9, 1.8)
			a.dwell = a.work_t + randf_range(0.3, 1.2)
			if randf() < 0.35:
				a.carrying = "" if a.carrying == "egg" else "egg"
		_:
			a.dwell = randf_range(1.5, 4.5)   # rest, groom, look about
	a.errand = ""

func _next(a: ColonyAnt) -> void:
	a.look = Vector2.ZERO
	match a.role:
		"forager":
			if a.carrying != "":
				_send(a, "home", _pick(nest, a, true))
			else:
				_send(a, "crumb", _pick_far(surface, a))
		"nurse":
			_send(a, "tend", _pick(brood if not brood.is_empty() else nest, a, false))
		_:
			_send(a, "walk", _pick(nest, a, false))

func _send(a: ColonyAnt, errand: String, c: Vector2i) -> void:
	if c.x < 0 or not a.go_to(c, Game.nav):
		a.dwell = randf_range(0.4, 1.2)
		return
	a.errand = errand
	colony.claim(a, c)

## A dry, unclaimed cell of `pool`; `upper` prefers the shallow half (the hall near the mouth).
func _pick(pool: Array[Vector2i], a: ColonyAnt, upper: bool) -> Vector2i:
	if pool.is_empty():
		return Vector2i(-1, -1)
	var best := Vector2i(-1, -1)
	for k in 8:
		var c: Vector2i = pool[randi() % pool.size()]
		if colony.is_claimed(c, a) or _wet(c):
			continue
		if best.x < 0 or (upper and c.y < best.y):
			best = c
		if not upper:
			break
	return best

## A surface spot well away from where the forager stands (it walks out, not in circles).
func _pick_far(pool: Array[Vector2i], a: ColonyAnt) -> Vector2i:
	if pool.is_empty():
		return Vector2i(-1, -1)
	for k in 10:
		var c: Vector2i = pool[randi() % pool.size()]
		if absi(c.x - a.cell.x) >= 6 and not colony.is_claimed(c, a) and not _wet(c):
			return c
	return pool[randi() % pool.size()]

func _wet(c: Vector2i) -> bool:
	var w := Game.world
	return w.in_bounds(c) and w.water.size() > 0 and w.water[w.idx(c)] > 0.25

## Rebuild the site lists from the world as it is now.
func _scan() -> void:
	var w := Game.world
	if w == null or Game.nav == null:
		return
	var nc := Game.nest_cell
	surface.clear()
	nest.clear()
	var sy := w.surface_y
	for x in range(maxi(nc.x - 22, 1), mini(nc.x + 23, w.width - 1)):
		for y in range(maxi(sy - 6, 0), sy + 1):
			var c := Vector2i(x, y)
			if Game.nav.is_walkable(c) and w.is_solid(c + Vector2i(0, 1)) and not w.is_open(c + Vector2i(0, 1)):
				if y < sy:
					surface.append(c)
				break
	for y in range(sy, mini(sy + 16, w.height - 1)):
		for x in range(maxi(nc.x - 18, 1), mini(nc.x + 19, w.width - 1)):
			var c := Vector2i(x, y)
			if Game.nav.is_walkable(c) and w.is_solid(c + Vector2i(0, 1)) and not _in_brood(c):
				nest.append(c)
	brood.clear()
	var bc := _brood_rect()
	if bc.size.x > 0:
		for y in range(bc.position.y, bc.end.y):
			for x in range(bc.position.x, bc.end.x):
				var c := Vector2i(x, y)
				if Game.nav.is_walkable(c) and w.is_solid(c + Vector2i(0, 1)):
					brood.append(c)

var _brood_cache := Rect2i()
var _brood_looked := false

func _in_brood(c: Vector2i) -> bool:
	var r := _brood_rect()
	return r.size.x > 0 and r.has_point(c)

## Interior of a BroodChamber in the scene, if any (read-only, duck-typed: no hard dependency).
func _brood_rect() -> Rect2i:
	if _brood_looked:
		return _brood_cache
	_brood_looked = true
	var root := colony.get_parent()
	if root == null:
		return _brood_cache
	for n in root.get_children():
		var s: Script = n.get_script()
		if s != null and s.get_global_name() == "BroodChamber":
			var r = n.get("rect")
			if r is Rect2i:
				_brood_cache = r
			break
	return _brood_cache
