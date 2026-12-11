class_name DigDemoBrain
extends RefCounted
## Demo-only digger brain (the jobs piece owns real ant brains). Picks the highest exposed designated
## tile, walks to a standing cell beside it, and bites it in a rhythm via WorldData.apply_dig.
## Too-hard tiles get pecked anyway and reported with DigFx.reject(cell).

enum { IDLE, MOVING, DIGGING }
const BITE := 0.1
const REJECT_BITE := 0.5
const NONE := Vector2i(-1, -1)

static var claimed := {} ## cell -> brain

var ant: DigDemoAnt
var target := NONE
var state := IDLE
var _bite_t := 0.0
var _idle_t := 0.0
var _rejects := 0
var _reach := {}      ## cell -> previous cell, from the last flood fill (for path reconstruction)

func _init(a: DigDemoAnt) -> void:
	ant = a

func world() -> WorldData:
	return Game.world

func tick(dt: float, designated: Array[Vector2i]) -> void:
	match state:
		IDLE:
			_idle_t -= dt
			if _idle_t <= 0.0:
				_idle_t = 0.06
				_pick(designated)
		MOVING:
			if world().is_open(target):
				ant.stop()
				_release()
			elif not ant.moving:
				state = DIGGING
				_bite_t = 0.05
		DIGGING:
			_dig(dt, designated)

func _dig(dt: float, designated: Array[Vector2i]) -> void:
	var w := world()
	if w.is_open(target) or not _adjacent(ant.cell, target):
		_release()
		return
	var dir := (WorldData.cell_to_pos(target) - ant.position).normalized()
	ant.heading = dir
	_bite_t -= dt
	if _bite_t > 0.0:
		return
	if w.can_dig(target, Game.dig_tier):
		_bite_t = BITE
		_rejects = 0
		w.apply_dig(target, Game.dig_power * ant.stats.dig * BITE, Game.dig_tier)
		ant.bite = 1.0
		ant.lunge = dir * 2.0
	else:
		_bite_t = REJECT_BITE
		_rejects += 1
		DigFx.reject(target)
		ant.bite = 1.0
		ant.lunge = -dir * 3.0
		# give up on this tile now and then if something diggable is waiting elsewhere
		if _rejects >= 3 and _has_diggable(designated):
			_release()

func _adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) <= 1 and absi(a.y - b.y) <= 1 and a != b

func _release() -> void:
	if claimed.get(target) == self:
		claimed.erase(target)
	target = NONE
	state = IDLE
	_idle_t = 0.0
	_rejects = 0

func _has_diggable(designated: Array[Vector2i]) -> bool:
	for c in designated:
		if not claimed.has(c) and world().can_dig(c, Game.dig_tier) and _stand_for(c).x >= 0:
			return true
	return false

## Digging can leave an ant standing in mid-air (no solid neighbour), where nav can't start a path.
## Re-anchor it to the nearest walkable cell; it glides there as part of its next path.
func _ensure_footing(nav: ColonyNav) -> void:
	if _cling(ant.cell):
		return
	for r in range(1, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := ant.cell + Vector2i(dx, dy)
				if _cling(c):
					ant.cell = c
					return

func _pick(designated: Array[Vector2i]) -> void:
	var w := world()
	var nav := Game.nav
	_ensure_footing(nav)
	_reach = _flood(ant.cell)
	var options: Array = []
	for c in designated:
		if w.is_open(c) or (claimed.has(c) and claimed[c] != self):
			continue
		var stand := _stand_for(c)
		if stand.x < 0:
			continue
		var score := c.y * 1.0 + Vector2(stand - ant.cell).length() * 0.25
		if not w.can_dig(c, Game.dig_tier):
			score += 40.0
		options.append([score, c, stand])
	options.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(options.size(), 4):
		var c: Vector2i = options[i][1]
		var stand: Vector2i = options[i][2]
		if stand == ant.cell or _walk_to(stand):
			target = c
			claimed[c] = self
			_rejects = 0
			state = DIGGING if stand == ant.cell else MOVING
			return

# ------------------------------------------------------------------ demo pathing
# ColonyNav only counts cells with an orthogonal solid neighbour as walkable, so the rim of a freshly
# dug hole in a floor becomes unreachable. Real ants cling to corners, so this demo brain floods over
# open cells touching solid in any of 8 directions instead, and hands the result to Ant.path.

const DIRS8 := [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1),
	Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1)]

func _cling(c: Vector2i) -> bool:
	var w := world()
	if not w.is_open(c):
		return false
	for d in DIRS8:
		if w.is_solid(c + d):
			return true
	return false

func _flood(from: Vector2i) -> Dictionary:
	var prev := {from: from}
	var q: Array[Vector2i] = [from]
	var head := 0
	var w := world()
	while head < q.size() and q.size() < 4000:
		var c := q[head]
		head += 1
		for d: Vector2i in DIRS8:
			var n := c + d
			if prev.has(n) or not _cling(n):
				continue
			if d.x != 0 and d.y != 0 and (w.is_solid(c + Vector2i(d.x, 0)) or w.is_solid(c + Vector2i(0, d.y))):
				continue # don't squeeze diagonally between two solid tiles
			prev[n] = c
			q.append(n)
	return prev

## Reachable cell next to `target` to dig from (prefers standing above/beside, then nearest).
func _stand_for(target: Vector2i) -> Vector2i:
	var best := NONE
	var bd := INF
	for d: Vector2i in DIRS8:
		var c := target + d
		if _reach.has(c):
			var dd := Vector2(c - ant.cell).length() + (0.5 if d.y < 0 else 0.0) + (0.3 if d.x != 0 and d.y != 0 else 0.0)
			if dd < bd:
				bd = dd
				best = c
	return best

func _walk_to(goal: Vector2i) -> bool:
	if not _reach.has(goal):
		return false
	var p: Array[Vector2i] = []
	var c := goal
	while c != ant.cell:
		p.push_front(c)
		c = _reach[c]
	ant.path = p
	ant.moving = true
	return true
