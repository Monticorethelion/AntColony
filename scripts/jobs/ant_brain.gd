class_name JobsBrain
extends RefCounted
## Per-ant decision maker. Drives a core `Ant` only through go_to()/stop() and its public fields.
## Each job is a tiny loop: find work -> claim it -> walk -> do it -> repeat. Claims live in
## JobsSystem so two ants never chase the same tile or item.

enum S { THINK, WALK, DIG, PICKUP, DELIVER, FETCH, BUILD, WAIT }

var ant: Ant
var js: JobsSystem
var state := S.THINK
var arrive_state := S.THINK
var dest := JobsSystem.NO_CELL
var target := JobsSystem.NO_CELL   ## tile being dug / built
var item := {}                     ## claimed pickup
var timer := 0.0
var work := 0.0
var status := ""                   ## short text shown over the ant when it matters
var warn := false                  ## status is a problem the player should notice
var helping := ""                  ## e.g. "haul" when an out-of-work digger hauls instead
var skip := {}                     ## cell -> time until which we don't retry it (unreachable)
var _check := 0.0
var _wait_time := 0.0              ## pause length applied on arriving in WAIT

func _init(a: Ant, sys: JobsSystem) -> void:
	ant = a
	js = sys
	timer = Game.rng.randf_range(0.0, 0.4)

func reset() -> void:
	_release()
	ant.stop()
	ant.place(ant.cell)
	state = S.THINK
	timer = 0.0
	helping = ""
	_set_status("")

## Lower = cheaper to take off this job (used by "−").
func busy_score() -> float:
	var s := 0.0
	if ant.carrying != "":
		s += 3.0
	if state == S.DIG or state == S.BUILD:
		s += 2.0
	if target != JobsSystem.NO_CELL:
		s += 1.0
	return s

## Drop whatever is carried as a pickup so nothing is lost on a job change.
func drop_everything() -> void:
	if ant.carrying != "":
		var c := ant.cell
		Game.pickups.add(c, ant.carrying, ant.carry_amount)
		ant.carrying = ""
		ant.carry_amount = 0
		ant.queue_redraw()

func _release() -> void:
	if target != JobsSystem.NO_CELL:
		if js.dig_claims.get(target) == ant:
			js.dig_claims.erase(target)
		if js.build_claims.get(target) == ant:
			js.build_claims.erase(target)
	target = JobsSystem.NO_CELL
	if not item.is_empty():
		item.claimed = false
		item = {}
	work = 0.0

func _set_status(s: String, is_warn := false) -> void:
	status = s
	warn = is_warn

func tick(dt: float) -> void:
	timer -= dt
	if not ant.moving and (state == S.THINK or state == S.WAIT) and not js.nav.is_walkable(ant.cell):
		_settle()
	match state:
		S.THINK:
			if timer <= 0.0:
				_prune_skip()
				_think()
		S.WALK:
			_walk_tick(dt)
		S.DIG:
			_dig_tick(dt)
		S.BUILD:
			_build_tick(dt)
		S.WAIT:
			if timer <= 0.0:
				state = S.THINK

## Digging can leave an ant with nothing to cling to (e.g. middle of a fresh chamber): drop it to
## the nearest footing, preferring straight down.
func _settle() -> void:
	for dy in range(1, 5):
		var c := ant.cell + Vector2i(0, dy)
		if js.world.is_solid(c):
			break
		if js.nav.is_walkable(c):
			ant.place(c)
			return
	var w := js.nearest_walkable(ant.cell, 3)
	if w != JobsSystem.NO_CELL:
		ant.place(w)

func _prune_skip() -> void:
	for c in skip.keys():
		if skip[c] < js.time:
			skip.erase(c)

func _think() -> void:
	helping = ""
	match ant.job:
		JobsDef.DIG:
			_think_dig()
		JobsDef.HAUL:
			_think_haul(false)
		JobsDef.BUILD:
			_think_build()
		JobsDef.GUARD:
			_think_guard()
		_:
			_set_status("")
			_wander(js.depot, 3, 1.0, 3.0)

# ---------------------------------------------------------------- movement

func _walk(to: Vector2i, then: S) -> bool:
	dest = to
	arrive_state = then
	if ant.cell == to:
		_arrive()
		return true
	if not ant.go_to(to, js.nav):
		return false
	state = S.WALK
	return true

func _walk_tick(dt: float) -> void:
	_check -= dt
	if _check <= 0.0:
		_check = 0.25
		if not _target_still_valid():
			_release()
			ant.stop()
			ant.place(ant.cell)
			state = S.THINK
			return
		# Terrain changed under the planned route (wall built, etc.): re-plan from here.
		if ant.moving and not ant.path.is_empty() and not js.nav.is_walkable(ant.path[0]):
			if not ant.go_to(dest, js.nav):
				_fail("no path")
				return
	if ant.moving:
		return
	if ant.cell == dest:
		_arrive()
	elif not ant.go_to(dest, js.nav):
		_fail("no path")

func _arrive() -> void:
	state = arrive_state
	match arrive_state:
		S.PICKUP:
			_do_pickup()
		S.DELIVER:
			_do_deliver()
		S.FETCH:
			_do_fetch()
		S.DIG, S.BUILD:
			work = 0.0
		S.WAIT:
			timer = _wait_time
			_wait_time = 0.0
		_:
			state = S.THINK

func _fail(why: String) -> void:
	if target != JobsSystem.NO_CELL:
		skip[target] = js.time + 3.0
	if not item.is_empty():
		skip[item.cell] = js.time + 3.0
	_release()
	ant.stop()
	_set_status(why, true)
	state = S.WAIT
	timer = 0.8

func _target_still_valid() -> bool:
	match arrive_state:
		S.DIG:
			return js.dig_marks.has(target) and js.dig_claims.get(target) == ant
		S.BUILD:
			return js.build_marks.has(target) and js.build_claims.get(target) == ant and js.world.is_open(target)
		S.PICKUP:
			return not item.is_empty() and Game.pickups.items.has(item)
	return true

func _wander(center: Vector2i, r: int, tmin: float, tmax: float) -> void:
	var p := js.random_walkable_near(center, r, ant.cell)
	timer = Game.rng.randf_range(tmin, tmax)
	_wait_time = timer
	if p == JobsSystem.NO_CELL or not _walk(p, S.WAIT):
		state = S.WAIT

# ---------------------------------------------------------------- dig

func _think_dig() -> void:
	var t := js.find_dig_target(ant, skip)
	if not t.is_empty():
		target = t.cell
		js.dig_claims[target] = ant
		_set_status("")
		if not _walk(t.stand, S.DIG):
			_fail("no path")
		return
	# Nothing diggable right now: help clear the spoil so the tunnel keeps flowing.
	if js.unclaimed_pickups() > 0 and _think_haul(true):
		helping = JobsDef.HAUL
		return
	var why: Array = js.dig_idle_reason()
	_set_status(why[0], why[1])
	if why[0] == "" and js.dig_marks.is_empty():
		_set_status("mark tiles", false)
	_wander(js.depot if js.dig_marks.is_empty() else ant.cell, 2, 0.6, 1.2)

func _dig_tick(dt: float) -> void:
	if not js.dig_marks.has(target) or js.world.is_open(target):
		_end_work()
		return
	if not js.world.can_dig(target, Game.dig_tier):
		js.rejected[target] = true
		js.marks_changed.emit()
		Game.emit_event("dig_rejected", {"cell": target, "tile": js.world.get_tile(target)})
		_end_work()
		return
	# Face the tile and bob into it so the work reads from a distance.
	var to := WorldData.cell_to_pos(target) - WorldData.cell_to_pos(ant.cell)
	ant.heading = to.normalized()
	work += dt
	ant.position = WorldData.cell_to_pos(ant.cell) + ant.heading * (2.0 + 1.8 * sin(work * 22.0))
	ant.queue_redraw()
	if js.world.apply_dig(target, Game.dig_power * ant.stats.dig * dt, Game.dig_tier):
		_end_work()

func _end_work() -> void:
	_release()
	ant.place(ant.cell)
	state = S.THINK
	timer = 0.05

# ---------------------------------------------------------------- haul

## Returns false when there is nothing to haul.
func _think_haul(is_helping: bool) -> bool:
	var it := js.find_pickup(ant, skip)
	if it.is_empty():
		if not is_helping:
			_set_status("")
			_wander(js.depot, 3, 0.6, 1.5)
		return false
	it.claimed = true
	item = it
	_set_status("")
	var acc := js.nearest_walkable(it.cell, 2)
	if not _walk(acc, S.PICKUP):
		_fail("no path")
	return true

func _do_pickup() -> void:
	if item.is_empty() or not Game.pickups.items.has(item):
		_release()
		state = S.THINK
		return
	var it := item
	item = {}
	Game.pickups.take(it)
	ant.carrying = it.res
	ant.carry_amount = it.amount
	ant.queue_redraw()
	if ant.job == JobsDef.BUILD and JobsDef.BUILD_MATERIALS.has(it.res):
		state = S.THINK   # builders use loose spoil directly
		timer = 0.0
		return
	if not _walk(js.depot, S.DELIVER):
		_fail("no path home")

func _do_deliver() -> void:
	if ant.carrying != "":
		js.deposit(ant, ant.carrying, ant.carry_amount)
	ant.carrying = ""
	ant.carry_amount = 0
	ant.queue_redraw()
	state = S.THINK
	timer = 0.1

# ---------------------------------------------------------------- build

func _think_build() -> void:
	if js.build_marks.is_empty():
		if ant.carrying != "" and not JobsDef.BUILD_MATERIALS.has(ant.carrying):
			_walk(js.depot, S.DELIVER)
			return
		_set_status("")
		_wander(js.depot, 3, 0.8, 2.0)
		return
	if ant.carrying != "" and not JobsDef.BUILD_MATERIALS.has(ant.carrying):
		_walk(js.depot, S.DELIVER)
		return
	if ant.carrying == "":
		# Material: colony store first, otherwise grab loose dirt/clay lying around.
		if js.material_stock() > 0:
			_set_status("")
			if not _walk(js.depot, S.FETCH):
				_fail("no path home")
			return
		var it := js.find_pickup(ant, skip, JobsDef.BUILD_MATERIALS)
		if not it.is_empty():
			it.claimed = true
			item = it
			if not _walk(js.nearest_walkable(it.cell, 2), S.PICKUP):
				_fail("no path")
			return
		_set_status("need dirt", true)
		timer = 0.6
		_wait_time = 0.6
		if Vector2(ant.cell - js.depot).length() > 3.0:
			_walk(js.depot, S.WAIT)
		else:
			state = S.WAIT
		return
	var site := js.find_build_site(ant, skip)
	if site.is_empty():
		_set_status("can't reach", true)
		state = S.WAIT
		timer = 0.8
		return
	target = site.cell
	js.build_claims[target] = ant
	_set_status("")
	if not _walk(site.stand, S.BUILD):
		_fail("no path")

## Builders load up to BUILD_LOAD units of one material per trip so a wall goes up in runs.
const BUILD_LOAD := 3

func _do_fetch() -> void:
	var r := js.take_material()
	if r == "":
		state = S.THINK
		timer = 0.2
		return
	ant.carrying = r
	ant.carry_amount = 1
	while ant.carry_amount < BUILD_LOAD and Game.get_res(r) > 0 and js.build_marks.size() > ant.carry_amount:
		Game.add_res(r, -1)
		ant.carry_amount += 1
	ant.queue_redraw()
	state = S.THINK
	timer = 0.15

func _build_tick(dt: float) -> void:
	if not js.build_marks.has(target) or not js.world.is_open(target):
		_end_work()
		return
	if js.site_occupied(target):
		_set_status("move!", true)
		return
	_set_status("")
	var to := WorldData.cell_to_pos(target) - WorldData.cell_to_pos(ant.cell)
	ant.heading = to.normalized()
	work += dt * 1.4
	ant.position = WorldData.cell_to_pos(ant.cell) + ant.heading * (2.0 + 1.2 * absf(sin(work * 14.0)))
	ant.queue_redraw()
	js.build_marks[target] = clampf(work, 0.0, 1.0)
	if work >= 1.0:
		var c := target
		js.build_claims.erase(c)
		target = JobsSystem.NO_CELL
		ant.carry_amount -= 1
		if ant.carry_amount <= 0:
			ant.carrying = ""
			ant.carry_amount = 0
		js.world.set_tile(c, Tiles.BUILT_WALL)
		Game.emit_event("built", {"cell": c, "ant": ant})
		_end_work()

# ---------------------------------------------------------------- guard

func _think_guard() -> void:
	if js.guard_flag == JobsSystem.NO_CELL:
		_set_status("no rally flag", true)
		_wander(js.depot, 2, 1.0, 2.0)
		return
	_set_status("")
	var p := js.random_walkable_near(js.guard_flag, JobsSystem.GUARD_RADIUS, ant.cell)
	timer = Game.rng.randf_range(0.6, 1.6)
	_wait_time = timer
	if p == JobsSystem.NO_CELL:
		if not _walk(js.guard_flag, S.WAIT):
			_fail("no path")
		return
	if not _walk(p, S.WAIT):
		_fail("no path")
