class_name JobsSystem
extends Node
## Colony job allocation + work orders. Owns the ant roster, dig/build designations, claims and the
## guard rally flag, and ticks one JobsBrain per ant. The player never steers ants: they only paint
## orders and move ants between jobs; brains decide everything else.
## Talks to other systems only via Game / WorldData / Game.pickups and Game.emit_event:
##   "deposit" {ant, res, amount, cell}   hauler dropped goods at the nest (economy hook)
##   "dig_rejected" {cell, tile}          a marked tile is beyond Game.dig_tier
##   "built" {cell, ant}                  a builder finished a wall tile
##   "job_assigned" {ant, job}

signal jobs_changed                                  ## roster / counts changed
signal marks_changed                                 ## designations changed
signal toast(text: String, kind: int)                ## 0 info, 1 warning, 2 good
signal floater(text: String, world_pos: Vector2, col: Color) ## small rising text in the world
signal ant_assigned(ant: Ant, job: String)

const NO_CELL := Vector2i(-1, -1)
const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]
const N8: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]
const GUARD_RADIUS := 4

var world: WorldData
var nav: ColonyNav
var ant_layer: Node2D
var ants: Array[Ant] = []
var brains := {}          ## Ant -> JobsBrain
var dig_marks := {}       ## Vector2i -> true   (mirrors WorldData.FLAG_DESIGNATED)
var rejected := {}        ## Vector2i -> true   (marked, but too hard for Game.dig_tier)
var build_marks := {}     ## Vector2i -> float  build progress 0..1
var dig_claims := {}      ## Vector2i -> Ant
var build_claims := {}    ## Vector2i -> Ant
var guard_flag := NO_CELL
var depot := Vector2i.ZERO ## walkable cell at the nest where goods are dropped / fetched
var time := 0.0

func setup(wd: WorldData, layer: Node2D) -> void:
	world = wd
	nav = Game.nav
	ant_layer = layer
	depot = _find_depot(Game.nest_cell)
	world.tile_changed.connect(_on_tile_changed)
	Game.upgrade_bought.connect(func(_id: String): recheck_rejected())

func spawn_ants(n: int) -> void:
	var spots: Array[Vector2i] = []
	for r in range(0, 6):
		for dx in range(-r, r + 1):
			for dy in range(-2, 1):
				var c := depot + Vector2i(dx, dy)
				if nav.is_walkable(c) and not spots.has(c):
					spots.append(c)
	for i in n:
		var a := Ant.new()
		a.place(spots[i % spots.size()])
		a.heading = Vector2.RIGHT.rotated(Game.rng.randf() * TAU)
		a.stats.speed = Game.rng.randf_range(0.92, 1.08)
		ant_layer.add_child(a)
		ants.append(a)
		brains[a] = JobsBrain.new(a, self)
	jobs_changed.emit()

func _physics_process(delta: float) -> void:
	time += delta
	for a in ants:
		brains[a].tick(delta)

# ---------------------------------------------------------------- roster

func count(job: String) -> int:
	var n := 0
	for a in ants:
		if a.job == job:
			n += 1
	return n

func assign(a: Ant, job: String) -> void:
	if a.job == job:
		return
	brains[a].drop_everything()
	a.job = job
	brains[a].reset()
	floater.emit(JobsDef.NAME[job].to_upper(), a.position + Vector2(0, -10), JobsDef.COLOR[job])
	ant_assigned.emit(a, job)
	Game.emit_event("job_assigned", {"ant": a, "job": job})
	jobs_changed.emit()

## "+": the idle ant closest to where the job's work is. Returns null if nobody is idle.
func assign_nearest(job: String) -> Ant:
	var focus := job_focus(job)
	var best: Ant = null
	var bd := INF
	for a in ants:
		if a.job != JobsDef.IDLE:
			continue
		var d := Vector2(a.cell - focus).length()
		if d < bd:
			bd = d
			best = a
	if best == null:
		toast.emit("No idle ants. Tap − on another job to free one.", 1)
		return null
	assign(best, job)
	return best

## "−": return the least-busy ant of this job to idle.
func unassign_one(job: String) -> Ant:
	var best: Ant = null
	var bs := INF
	for a in ants:
		if a.job != job:
			continue
		var s: float = brains[a].busy_score()
		if s < bs:
			bs = s
			best = a
	if best != null:
		assign(best, JobsDef.IDLE)
	return best

## Where a job's work is concentrated (used to pick the nearest ant for "+").
func job_focus(job: String) -> Vector2i:
	match job:
		JobsDef.DIG:
			var best := depot
			var bd := INF
			for c in dig_marks:
				if rejected.has(c) or not is_frontier(c):
					continue
				var d := Vector2(c - depot).length()
				if d < bd:
					bd = d
					best = c
			return best
		JobsDef.BUILD:
			for c in build_marks:
				return c
		JobsDef.GUARD:
			if guard_flag != NO_CELL:
				return guard_flag
	return depot

## Ant under a tap. Ants already doing `job` are ignored and an idle ant in reach always wins,
## so tapping into a crowd picks the ant the player most likely meant.
func ant_near(world_pos: Vector2, radius: float, job := "") -> Ant:
	var best: Ant = null
	var bd := INF
	for a in ants:
		if job != "" and a.job == job:
			continue
		var d := a.position.distance_to(world_pos)
		if d > radius:
			continue
		if a.job != JobsDef.IDLE:
			d += radius   # any idle ant in reach beats any busy one
		if d < bd:
			bd = d
			best = a
	return best

# ---------------------------------------------------------------- designations

## Returns "ok", "rejected", or "" (nothing changed).
func designate_dig(c: Vector2i) -> String:
	if not world.in_bounds(c) or c.y < world.surface_y or dig_marks.has(c):
		return ""
	var t := world.get_tile(c)
	if t == Tiles.AIR or t == Tiles.BEDROCK:
		return ""
	build_marks.erase(c)
	dig_marks[c] = true
	world.set_flag(c, WorldData.FLAG_DESIGNATED, true)
	marks_changed.emit()
	if not world.can_dig(c, Game.dig_tier):
		rejected[c] = true
		Game.emit_event("dig_rejected", {"cell": c, "tile": t})
		return "rejected"
	return "ok"

func designate_build(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.y < world.surface_y - 1 or build_marks.has(c) or not world.is_open(c):
		return false
	build_marks[c] = 0.0
	marks_changed.emit()
	return true

func clear_marks(c: Vector2i) -> bool:
	var changed := false
	if dig_marks.has(c):
		dig_marks.erase(c)
		rejected.erase(c)
		dig_claims.erase(c)
		world.set_flag(c, WorldData.FLAG_DESIGNATED, false)
		changed = true
	if build_marks.has(c):
		build_marks.erase(c)
		build_claims.erase(c)
		changed = true
	if guard_flag != NO_CELL and Vector2(guard_flag - c).length() < 1.5:
		guard_flag = NO_CELL
		changed = true
	if changed:
		marks_changed.emit()
	return changed

func set_guard_flag(c: Vector2i) -> void:
	guard_flag = nearest_walkable(c, 6)
	if guard_flag == NO_CELL:
		toast.emit("Can't rally there: no footing.", 1)
		return
	marks_changed.emit()
	for a in ants:
		if a.job == JobsDef.GUARD:
			brains[a].reset()

## Called after a dig upgrade: marked tiles that are now diggable become live orders.
func recheck_rejected() -> void:
	var freed := 0
	for c in rejected.keys():
		if world.can_dig(c, Game.dig_tier):
			rejected.erase(c)
			freed += 1
	if freed > 0:
		toast.emit("Stronger mandibles: %d blocked tiles can be dug now." % freed, 2)
		marks_changed.emit()

func _on_tile_changed(c: Vector2i) -> void:
	if dig_marks.has(c) and world.is_open(c):
		dig_marks.erase(c)
		rejected.erase(c)
		dig_claims.erase(c)
		marks_changed.emit()
	if build_marks.has(c) and world.is_solid(c):
		build_marks.erase(c)
		build_claims.erase(c)
		marks_changed.emit()

# ---------------------------------------------------------------- queries used by brains

## A marked tile is on the frontier when an ant can stand orthogonally next to it.
func is_frontier(c: Vector2i) -> bool:
	return dig_stand(c, c) != NO_CELL

func dig_stand(c: Vector2i, from: Vector2i) -> Vector2i:
	var best := NO_CELL
	var bd := INF
	for d in N4:
		var s := c + d
		if nav.is_walkable(s):
			var dd := Vector2(s - from).length_squared()
			if d.y == -1:
				dd -= 0.5 # standing on top of the tile looks most natural
			if dd < bd:
				bd = dd
				best = s
	return best

## Nearest unclaimed, diggable, frontier tile by path length. Returns {cell, stand} or {}.
func find_dig_target(a: Ant, skip: Dictionary) -> Dictionary:
	var cands: Array = []
	for c in dig_marks:
		if dig_claims.has(c) or rejected.has(c) or skip.has(c):
			continue
		var st := dig_stand(c, a.cell)
		if st == NO_CELL:
			continue
		cands.append([Vector2(c - a.cell).length_squared(), c, st])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var best := {}
	var bl := INF
	for i in mini(5, cands.size()):
		var st: Vector2i = cands[i][2]
		var p := nav.find_path(a.cell, st)
		if p.is_empty() and a.cell != st:
			skip[cands[i][1]] = time + 3.0
			continue
		# Prefer shallow tiles slightly so stairs and shafts open top-down.
		var score: float = p.size() + (cands[i][1].y - a.cell.y) * 0.15
		if score < bl:
			bl = score
			best = {"cell": cands[i][1], "stand": st}
	return best

## Why a digger has nothing to do (shown above it).
func dig_idle_reason() -> Array:
	if dig_marks.is_empty():
		return ["", false]
	var live := false
	var free_frontier := false
	var free_other := false
	for c in dig_marks:
		if rejected.has(c):
			continue
		live = true
		if dig_claims.has(c):
			continue
		if is_frontier(c):
			free_frontier = true
		else:
			free_other = true
	if not live:
		return ["too hard!", true]
	if free_frontier:
		return ["no path", true]
	if free_other and dig_claims.is_empty():
		return ["blocked", true]
	return ["", false]

func find_pickup(a: Ant, skip: Dictionary, only_res: Array = []) -> Dictionary:
	var cands: Array = []
	for it in Game.pickups.items:
		if it.claimed or skip.has(it.cell):
			continue
		if not only_res.is_empty() and not only_res.has(it.res):
			continue
		cands.append([Vector2(it.cell - a.cell).length_squared(), it])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(4, cands.size()):
		var it: Dictionary = cands[i][1]
		var acc := nearest_walkable(it.cell, 2)
		if acc == NO_CELL:
			skip[it.cell] = time + 3.0
			continue
		if acc != a.cell and nav.find_path(a.cell, acc).is_empty():
			skip[it.cell] = time + 3.0
			continue
		return it
	return {}

func unclaimed_pickups() -> int:
	var n := 0
	for it in Game.pickups.items:
		if not it.claimed:
			n += 1
	return n

func material_stock() -> int:
	var n := 0
	for r in JobsDef.BUILD_MATERIALS:
		n += Game.get_res(r)
	return n

## Take one unit of wall material from the colony store. Returns the resource id or "".
func take_material() -> String:
	for r in JobsDef.BUILD_MATERIALS:
		if Game.get_res(r) > 0:
			Game.add_res(r, -1)
			return r
	return ""

## A build site is workable when it is still open, nobody stands in it, it touches solid ground
## (walls grow from existing rock) and a builder can stand next to it.
func build_supported(c: Vector2i) -> bool:
	for d in N4:
		if world.is_solid(c + d):
			return true
	return false

func site_occupied(c: Vector2i) -> bool:
	for a in ants:
		if a.cell == c or (a.moving and not a.path.is_empty() and a.path[0] == c):
			return true
	return false

func build_stand(c: Vector2i, from: Vector2i) -> Vector2i:
	var best := NO_CELL
	var bd := INF
	for d in N8:
		var s := c + d
		if nav.is_walkable(s) and not build_marks.has(s):
			var dd := Vector2(s - from).length_squared()
			if d.y < 0:
				dd += 16.0 # don't climb over a wall-in-progress to finish it from the far side
			if dd < bd:
				bd = dd
				best = s
	if best == NO_CELL:
		# Fall back to standing on another (unbuilt) site.
		for d in N8:
			if nav.is_walkable(c + d):
				return c + d
	return best

func find_build_site(a: Ant, skip: Dictionary) -> Dictionary:
	var cands: Array = []
	for c in build_marks:
		if build_claims.has(c) or skip.has(c) or not world.is_open(c) or not build_supported(c):
			continue
		var st := build_stand(c, a.cell)
		if st == NO_CELL:
			continue
		# Build bottom-up and from the edges in.
		cands.append([Vector2(c - a.cell).length_squared() - c.y * 4.0, c, st])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(5, cands.size()):
		var st: Vector2i = cands[i][2]
		if st != a.cell and nav.find_path(a.cell, st).is_empty():
			skip[cands[i][1]] = time + 3.0
			continue
		return {"cell": cands[i][1], "stand": st}
	return {}

func nearest_walkable(c: Vector2i, r: int) -> Vector2i:
	if nav.is_walkable(c):
		return c
	var best := NO_CELL
	var bd := INF
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p := c + Vector2i(dx, dy)
			if nav.is_walkable(p):
				var d := Vector2(dx, dy).length_squared() + (0.0 if world.is_solid(p + Vector2i.DOWN) else 0.4)
				if d < bd:
					bd = d
					best = p
	return best

func random_walkable_near(c: Vector2i, r: int, from: Vector2i) -> Vector2i:
	for i in 14:
		var p := c + Vector2i(Game.rng.randi_range(-r, r), Game.rng.randi_range(-r, r))
		if nav.is_walkable(p) and world.is_solid(p + Vector2i.DOWN) and (p == from or not nav.find_path(from, p).is_empty()):
			return p
	return NO_CELL

## Economy hook: every delivery goes through here.
func deposit(a: Ant, res: String, amount: int) -> void:
	Game.add_res(res, amount)
	Game.emit_event("deposit", {"ant": a, "res": res, "amount": amount, "cell": depot})
	floater.emit("+%d %s" % [amount, res], WorldData.cell_to_pos(depot) + Vector2(0, -12), JobsDef.res_color(res).lightened(0.2))

func _find_depot(nest: Vector2i) -> Vector2i:
	var best := nest
	var bd := INF
	for dy in range(-2, 8):
		for dx in range(-6, 7):
			var p := nest + Vector2i(dx, dy)
			if nav.is_walkable(p) and world.is_solid(p + Vector2i.DOWN):
				var d := Vector2(dx, dy).length_squared()
				if d < bd:
					bd = d
					best = p
	return best
