class_name FrontCrew
extends RefCounted
## The dig-front crew: a handful of ants that follow the player's bore down into the deep, so the
## place the player is working is never empty. They are not on the jobs roster (the real diggers and
## haulers still do the colony's work); they are the supply train you see behind your jaws: they trot
## down the shaft to the face, gnaw at the walls beside it, pick up a crumb of spoil and carry it a
## stretch back up the tunnel, drop it and come back down.
## Drawn exactly like roster ants (in front of the glass, full size), so they read as the colony.
## Catch-up: a crew ant that has fallen far behind the front while OFF SCREEN is moved to a tunnel cell
## a little above the front that is also off screen, and walks the rest of the way in. Nothing ever pops
## in or out where the player can see it.
##   crew = FrontCrew.new(colony); crew.front = cell; crew.view = world rect on screen; crew.step(dt)

const JOB := "crew"
const FACE_R := 3            ## tunnel steps from the face that count as "at the face"
const UP_MIN := 9            ## a crumb is carried this many tunnel steps back up...
const UP_MAX := 20           ## ...at most this many
const LAG_ROWS := 26         ## further than this (Chebyshev, cells) from the front: catch up off screen
const BFS_MAX := 900

var colony: AntColony
var ants: Array[ColonyAnt] = []
var front := Vector2i(-1, -1)     ## the tile the player last bit (the live dig front)
var view := Rect2()               ## world-space rect on screen now (owner keeps it current)
var size_scale := 1.0
var _dist := {}                   ## open cell -> tunnel steps from the front (refreshed as it moves)
var _dist_for := Vector2i(-2, -2)
var _face: Array[Vector2i] = []
var _up: Array[Vector2i] = []
var _lag_t := 0.0
var _scan_t := 0.0

func _init(c: AntColony) -> void:
	colony = c

## Spawn the crew. They come in off screen a stretch above the front (or at `fallback`).
func populate(count: int, scale: float, fallback: Vector2i) -> void:
	size_scale = scale
	_rescan()
	for i in count:
		var at := _offscreen_up(i)
		if at.x < 0:
			at = fallback
		var caste := "carrier" if i % 4 == 3 else "worker"
		var a := colony.spawn(caste, at, "crew")
		a.job = JOB
		a._apply_caste()
		a.size *= scale
		a.dwell = randf_range(0.0, 1.5)
		ants.append(a)

func update(a: ColonyAnt, dt: float) -> void:
	if a.moving:
		if not a.path.is_empty() and not Game.nav.is_walkable(a.path[0]):   # rock formed on its way: think again
			a.stop()
			a.place(a.cell)
			a.errand = ""
		return
	if a.dwell > 0.0:
		a.dwell -= dt
		return
	if a.errand != "":
		_arrive(a)
		return
	_next(a)

## Once per physics frame (AntColony): refresh the tunnel map near the front, catch up stragglers.
func step(dt: float) -> void:
	ants = ants.filter(func(x): return is_instance_valid(x))
	_scan_t -= dt
	if _scan_t <= 0.0 or front != _dist_for:
		_scan_t = 2.0
		_rescan()
	_lag_t -= dt
	if _lag_t <= 0.0:
		_lag_t = 1.0
		_catch_up()

func _arrive(a: ColonyAnt) -> void:
	match a.errand:
		"face":
			# head toward the face, jaws working at the rock beside it
			var d := Vector2(front - a.cell)
			a.look = d.normalized() if d.length() > 0.1 else Vector2(a.heading.x, 0.5).normalized()
			a.work_t = randf_range(1.0, 2.2)
			a.dwell = a.work_t + 0.15
			if randf() < 0.65:
				a.carrying = _spoil()
		"up":
			a.carrying = ""
			a.work_t = 0.35
			a.dwell = randf_range(0.3, 0.9)
		_:
			a.dwell = randf_range(0.6, 1.6)
	a.errand = ""

func _next(a: ColonyAnt) -> void:
	a.look = Vector2.ZERO
	if front.x < 0 or _face.is_empty():
		a.dwell = randf_range(0.8, 1.6)
		return
	if a.carrying != "" and not _up.is_empty():
		_send(a, "up", _pick(_up, a))
	else:
		_send(a, "face", _pick(_face, a))

func _send(a: ColonyAnt, errand: String, c: Vector2i) -> void:
	if c.x < 0 or not a.go_to(c, Game.nav):
		a.dwell = randf_range(0.4, 1.0)
		return
	a.errand = errand
	colony.claim(a, c)

func _pick(pool: Array[Vector2i], a: ColonyAnt) -> Vector2i:
	for k in 8:
		var c: Vector2i = pool[randi() % pool.size()]
		if not colony.is_claimed(c, a) and not _wet(c):
			return c
	return pool[randi() % pool.size()]

## What the crumb in its jaws looks like: whatever the rock around the front is.
func _spoil() -> String:
	var w := Game.world
	for d in [Vector2i.ZERO, Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
		var t := w.get_tile(front + d)
		if Tiles.DROP.has(t):
			return str(Tiles.DROP[t][0])
	return "dirt"

func _wet(c: Vector2i) -> bool:
	var w := Game.world
	return w.in_bounds(c) and w.water.size() > 0 and w.water[w.idx(c)] > 0.25

## Tunnel steps from the front (BFS over open cells) -> face spots and carry-up spots.
func _rescan() -> void:
	_dist_for = front
	_dist.clear()
	_face.clear()
	_up.clear()
	var w := Game.world
	if w == null or Game.nav == null or front.x < 0:
		return
	var q: Array[Vector2i] = []
	for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, -1), Vector2i(1, -1)]:
		var s: Vector2i = front + d
		if w.is_open(s) and not _dist.has(s):
			_dist[s] = 0
			q.append(s)
	var i := 0
	while i < q.size() and q.size() < BFS_MAX:
		var c := q[i]
		i += 1
		var dc: int = _dist[c]
		if dc >= UP_MAX + 4:
			continue
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			var n: Vector2i = c + d
			if not _dist.has(n) and w.is_open(n):
				_dist[n] = dc + 1
				q.append(n)
	for c: Vector2i in _dist:
		if not Game.nav.is_walkable(c):
			continue
		var dc: int = _dist[c]
		if dc <= FACE_R:
			_face.append(c)
		elif dc >= UP_MIN and dc <= UP_MAX:
			_up.append(c)

## A carry-up spot that is off screen (for spawning / catching up), or (-1, -1).
func _offscreen_up(salt := 0) -> Vector2i:
	if _up.is_empty():
		return Vector2i(-1, -1)
	var vr := view.grow(Tiles.TILE_SIZE * 3.0)
	for k in 12:
		var c: Vector2i = _up[(randi() + salt) % _up.size()]
		if view.size.x <= 0.0 or not vr.has_point(WorldData.cell_to_pos(c)):
			return c
	return Vector2i(-1, -1)

func _catch_up() -> void:
	if front.x < 0:
		return
	var vr := view.grow(Tiles.TILE_SIZE * 3.0)
	for a in ants:
		var lag := maxi(absi(a.cell.x - front.x), absi(a.cell.y - front.y))
		if lag <= LAG_ROWS or vr.has_point(a.position):
			continue
		var c := _offscreen_up()
		if c.x < 0:
			continue
		a.stop()
		a.place(c)
		a.errand = ""
		a.dwell = randf_range(0.0, 0.6)
		colony.claim(a, c)
