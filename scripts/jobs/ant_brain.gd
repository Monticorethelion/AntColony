class_name JobsBrain
extends RefCounted
## Per-ant decision maker. Drives a core `Ant` only through go_to()/stop()/place() and its public
## fields. Each job is a tiny loop: find work -> claim it -> walk -> do it -> repeat. Claims live in
## JobsSystem so ants never pile onto the same tile or item.
## On top of the job loop sit reflexes the player never orders: an ant standing in rising water
## drops its work and runs for dry ground; workers scatter from a raider; guards charge it.

enum S { THINK, WALK, DIG, PICKUP, DELIVER, FETCH, BUILD, WAIT, FLEE, FIGHT }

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
var fear := ""                     ## "water" / "raider" while fleeing
var foe: JobsRaider = null         ## raider a guard is fighting
var submerged := 0.0               ## seconds spent fully under water
var _check := 0.0
var _hazard := 0.0
var _wait_time := 0.0              ## pause length applied on arriving in WAIT
var _swimming := false
var _base_speed := 1.0              ## the ant's own speed stat (reflexes scale it)

func _init(a: Ant, sys: JobsSystem) -> void:
	ant = a
	js = sys
	timer = Game.rng.randf_range(0.0, 0.4)
	_hazard = Game.rng.randf_range(0.0, 0.2)
	_base_speed = a.stats.speed

func reset() -> void:
	_release()
	ant.stop()
	ant.place(ant.cell)
	state = S.THINK
	timer = 0.0
	helping = ""
	fear = ""
	foe = null
	_set_status("")

## Lower = cheaper to take off this job (used by "−").
func busy_score() -> float:
	var s := 0.0
	if ant.carrying != "":
		s += 3.0
	if state == S.DIG or state == S.BUILD or state == S.FIGHT:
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
		js.release_dig(target, ant)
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
	_hazard -= dt
	if _hazard <= 0.0:
		_hazard = 0.2
		if _check_hazards():
			return
	_track_drowning(dt)
	match state:
		S.THINK:
			if timer <= 0.0:
				_prune_skip()
				_think()
		S.WALK, S.FLEE:
			_walk_tick(dt)
		S.DIG:
			_dig_tick(dt)
		S.BUILD:
			_build_tick(dt)
		S.FIGHT:
			_fight_tick(dt)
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
	fear = ""
	_set_speed(1.0)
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

# ---------------------------------------------------------------- reflexes

## Returns true when a reflex took over this tick.
func _check_hazards() -> bool:
	# Guards: a raider near the rally point (or near the guard) is engaged, not fled from.
	if ant.job == JobsDef.GUARD and state != S.FLEE:
		# guards hold the flag and meet the raider there (or jump it if it gets right next to them)
		var r := js.raider_near(ant.cell, 2.5)
		if r == null:
			r = js.raider_near(js.rally_cell(), 2.5)
		if r != null and r != foe:
			_engage(r)
			return true
	if state == S.FLEE:
		return false
	var wet := js.water_at(ant.cell)
	var limit := _water_limit()
	var ahead := limit <= JobsSystem.DANGER_WATER and ant.moving and not ant.path.is_empty() \
		and js.is_dangerous(ant.path[0]) and wet > 0.15
	if wet >= limit or ahead:
		_flee("water", JobsSystem.NO_CELL)
		return true
	if ant.job != JobsDef.GUARD:
		var r2 := js.raider_near(ant.cell, 3.5)
		if r2 != null:
			_flee("raider", r2.cell)
			return true
	return false

## How much water this ant puts up with right now. Ants committed to a task (biting a tile, laying a
## wall, carrying material up to one, fighting) push on through streams and shallows and only bail
## when they are going under; everyone else gets out of the water early.
func _water_limit() -> float:
	var dig_work := ant.job == JobsDef.DIG and helping == "" and js.dig_marks.size() > js.rejected.size()
	if dig_work or state == S.DIG or state == S.FIGHT or (state == S.WALK and arrive_state == S.DIG):
		# diggers and fighters hold their breath and keep at it until they're nearly out of air
		return INF if submerged < JobsSystem.DROWN_TIME * 0.55 else JobsSystem.SUBMERGED
	if state == S.BUILD or (ant.job == JobsDef.BUILD and ant.carrying != ""):
		return JobsSystem.SUBMERGED
	return JobsSystem.DANGER_WATER

func _flee(why: String, avoid: Vector2i) -> void:
	var to := js.refuge(ant.cell, avoid, 7.0 if avoid != JobsSystem.NO_CELL else 0.0)
	_release()
	ant.stop()
	ant.place(ant.cell)
	fear = why
	helping = ""
	_set_status("flood!" if why == "water" else "raider!", true)
	if to == JobsSystem.NO_CELL:
		state = S.WAIT
		timer = 0.5
		return
	_set_speed(1.6)
	dest = to
	arrive_state = S.WAIT
	_wait_time = 1.2
	if ant.cell == to or not ant.go_to(to, js.nav):
		state = S.WAIT
		timer = 0.8
		return
	state = S.FLEE

func _track_drowning(dt: float) -> void:
	if js.sim == null:
		return
	if js.water_at(ant.cell) >= JobsSystem.SUBMERGED:
		submerged += dt
		if not _swimming:
			_swimming = true
			_set_speed(0.6)
		if submerged >= JobsSystem.DROWN_TIME:
			js.lose_ant(ant, "water")
	else:
		submerged = maxf(0.0, submerged - dt * 2.0)
		if _swimming:
			_swimming = false
			_set_speed(1.6 if state == S.FLEE else 1.0)

func _set_speed(k: float) -> void:
	ant.stats.speed = _base_speed * k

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
		if state == S.WALK and not _target_still_valid():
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
		if state == S.FLEE:
			_set_speed(1.0)
			_set_status("phew", false)
			state = S.WAIT
			timer = 1.0
			return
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
			return js.dig_marks.has(target) and js.holds_dig(target, ant)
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

# ---------------------------------------------------------------- poses

## Work pose: face `toward`, nudge the body toward it by `reach` px, play the working shuffle.
func _pose(toward: Vector2, reach: float) -> void:
	var base := WorldData.cell_to_pos(ant.cell)
	var dir := (toward - base).normalized()
	ant.heading = dir
	var ca := ant as ColonyAnt
	if ca != null:
		ca.work_t = 0.2
		ca.line_pos = base + dir * reach
		var tangent := Vector2(cos(ca.body_rot), sin(ca.body_rot))
		var fd := dir.dot(tangent)
		if absf(fd) > 0.25:
			ca.facing = signf(fd)
	else:
		ant.position = base + dir * reach
		ant.queue_redraw()

# ---------------------------------------------------------------- dig

func _think_dig() -> void:
	var t := js.find_dig_target(ant, skip)
	if not t.is_empty():
		target = t.cell
		js.claim_dig(target, ant, t.stand)
		_set_status("")
		if not _walk(t.stand, S.DIG):
			_fail("no path")
		return
	# Out of dig work entirely: help clear the spoil. (With a full face, wait by it instead: a
	# digger hauling to the store is far away when a spot opens up.)
	if js.dig_marks.size() <= js.rejected.size() and js.unclaimed_pickups() > 0 and _think_haul(true):
		helping = JobsDef.HAUL
		return
	var why: Array = js.dig_idle_reason()
	_set_status(why[0], why[1])
	if why[0] == "" and js.dig_marks.is_empty():
		_set_status("mark tiles", false)
	_wander(js.depot if js.dig_marks.is_empty() else js.job_focus(JobsDef.DIG), 2, 0.4, 0.8)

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
	work += dt
	_pose(WorldData.cell_to_pos(target), 1.5 + 2.2 * absf(sin(work * 11.0)))
	var wade := 1.0 if js.sim == null else js.sim.wade_factor(ant.cell)
	if js.world.apply_dig(target, Game.dig_power * ant.stats.dig * wade * dt, Game.dig_tier):
		_end_work()

func _end_work() -> void:
	_release()
	ant.place(ant.cell)
	state = S.THINK
	timer = 0.05

# ---------------------------------------------------------------- haul

## Returns false when there is nothing to haul.
func _think_haul(is_helping: bool) -> bool:
	if ant.carrying != "":
		if not _walk(js.depot, S.DELIVER):
			_fail("no path home")
		return true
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
			_set_status("")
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
		if js.build_claims.size() >= js.build_marks.size():
			_set_status("")          # every site has a builder on it: stand by
			_wander(ant.cell, 2, 0.5, 1.0)
			return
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
		_set_status("waiting", false)
		return
	_set_status("")
	work += dt * 1.3
	_pose(WorldData.cell_to_pos(target), 1.5 + 1.8 * absf(sin(work * 12.0)))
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
	foe = null
	var rally := js.rally_cell()
	_set_status("")
	var p := js.random_walkable_near(rally, JobsSystem.GUARD_RADIUS, ant.cell)
	timer = Game.rng.randf_range(0.6, 1.6)
	_wait_time = timer
	if p == JobsSystem.NO_CELL:
		if not _walk(rally, S.WAIT):
			_fail("no path")
		return
	if not _walk(p, S.WAIT):
		_fail("no path")

func _engage(r: JobsRaider) -> void:
	_release()
	foe = r
	fear = ""
	_set_status("charge!", false)
	_set_speed(1.45)
	state = S.FIGHT
	work = 0.0
	_check = 0.0
	ant.stop()
	ant.place(ant.cell)

## Close in on the raider and bite. Damage is dealt by the raider itself (it counts the guards
## touching it), so the guard only has to get there and look like it means it.
func _fight_tick(dt: float) -> void:
	if foe == null or not is_instance_valid(foe) or not foe.is_threat():
		foe = null
		_set_speed(1.0)
		_set_status("")
		state = S.THINK
		timer = 0.3
		return
	var d := ant.position.distance_to(foe.position)
	if d <= JobsRaider.REACH:
		if ant.moving:
			ant.stop()
			ant.place(ant.cell)
		work += dt
		_set_status("")
		_pose(foe.position, 2.0 + 3.5 * absf(sin(work * 9.0 + float(js.ant_number(ant)))))
		return
	_check -= dt
	if not ant.moving or _check <= 0.0:
		_check = 0.4
		var goal := js.nearest_walkable(foe.cell, 2)
		if goal == JobsSystem.NO_CELL or (goal != ant.cell and not ant.go_to(goal, js.nav)):
			_set_status("can't reach", true)

# ---------------------------------------------------------------- inspect card text

func describe() -> String:
	if state == S.FLEE:
		return "Fleeing the flood!" if fear == "water" else "Running from the raider!"
	if submerged > 0.5 and state != S.DIG and state != S.FIGHT:
		return "Under water! Swimming for air"
	match state:
		S.FIGHT:
			return "Biting the raider" if foe != null and ant.position.distance_to(foe.position) <= JobsRaider.REACH else "Charging the raider"
		S.DIG:
			if submerged > 0.3:
				return "Digging under water! (%.0fs of air left)" % maxf(0.0, JobsSystem.DROWN_TIME * 0.55 - submerged)
			return "Digging on, though the water is rising!" if js.water_at(ant.cell) > 0.25 else "Digging a marked tile"
		S.BUILD:
			return "Laying wall (%d %s left)" % [ant.carry_amount, ant.carrying] if ant.carrying != "" else "Laying wall"
	var carrying := ant.carrying
	match ant.job:
		JobsDef.DIG:
			if helping == JobsDef.HAUL:
				return "Face is full: hauling spoil meanwhile"
			if state == S.WALK and arrive_state == S.DIG:
				return "Heading to the dig face"
			if status == "face full":
				return "Dig face is full: waiting for a spot"
			if status == "can't reach":
				return "Can't reach the marked tiles"
			if status == "too hard!":
				return "Marked tiles are too hard"
			return "Waiting for dig marks"
		JobsDef.HAUL:
			if carrying != "":
				return "Carrying %s to the store" % carrying
			if state == S.WALK:
				return "Fetching loose spoil"
			return "Nothing loose to haul"
		JobsDef.BUILD:
			if js.build_marks.is_empty():
				return "No walls marked"
			if carrying != "":
				return "Taking %d %s to the wall" % [ant.carry_amount, carrying]
			if status == "need dirt":
				return "Needs dirt: dig or haul some"
			return "Fetching dirt for the wall"
		JobsDef.GUARD:
			return "Holding the rally flag" if js.guard_flag != JobsSystem.NO_CELL else "Guarding the store (no flag)"
	return "Idle: pick a job card, then tap me"
