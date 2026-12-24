class_name JobsBrain
extends RefCounted
## Per-ant decision maker. Drives a core `Ant` only through go_to()/stop()/place() and its public
## fields. Each job is a tiny loop: find work -> claim it -> walk -> do it -> repeat. Claims live in
## JobsSystem so ants never pile onto the same tile or item.
## On top of the job loop sit reflexes the player never orders: an ant standing in rising water
## drops its work and runs for dry ground; workers scatter from a raider; guards charge it.

enum S { THINK, WALK, DIG, PICKUP, DELIVER, FETCH, BUILD, WAIT, FLEE, FIGHT, BROOD_GET, BROOD_PUT }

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
var brood_held = null              ## brood dict this ant is carrying to dry ground (haulers)
var brood_goal = null              ## brood dict this ant is on its way to pick up
var _post := JobsSystem.NO_CELL    ## where this ant parks while it waits
var _last_fail := ""
var _last_fail_t := -99.0
var _fail_streak := 0
var _auto_dig := false             ## the tile being dug is a self-running order (the digger carries its own spoil)
var _auto_kind := ""               ## its JobsPlanner kind; front work (sink/widen/room) leaves the spoil for haulers
var _rested := false               ## self-running idle ants: just had a breather (next think = an errand)
var _cut_t := 0.0                  ## seconds spent standing somewhere no tunnel connects to the store

func _init(a: Ant, sys: JobsSystem) -> void:
	ant = a
	js = sys
	timer = Game.rng.randf_range(0.0, 0.4)
	_hazard = Game.rng.randf_range(0.0, 0.2)

func reset() -> void:
	_release()
	ant.stop()
	ant.place(ant.cell)
	_set_speed(1.0)   # (a charge or a flight ends here, also when the ant leaves the roster)
	state = S.THINK
	timer = 0.0
	helping = ""
	fear = ""
	foe = null
	_look(Vector2.ZERO)
	_set_status("")

## Leave the current resting spot now (someone needs it, e.g. a wall is going up there).
func move_along() -> void:
	_post = JobsSystem.NO_CELL
	js.clear_post(ant)
	state = S.THINK
	timer = 0.0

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
	if brood_held != null:
		_lay_brood(false)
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
	if brood_goal != null:
		brood_goal.claim = null
		brood_goal = null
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
		if js.self_running and _check_cut_off():
			return
		_check_new_orders()
	if _track_drowning(dt):
		return
	if brood_held != null:
		brood_held.cell = ant.cell
		brood_held.pos = ant.position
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

## Ants waiting for orders react the moment the player gives them (Lemmings-quick): a digger
## waiting for marks heads off as soon as earth is marked; a hauler standing by goes for spoil that
## just fell; an idle ant with nothing to do helps carry it.
func _check_new_orders() -> void:
	if state != S.WAIT or fear != "" or ant.carrying != "" or js.time - _last_think < 1.2:
		return
	var go := false
	match ant.job:
		JobsDef.DIG:
			go = (status == "mark earth to dig" or js.planner != null) and js.dig_marks.size() > js.rejected.size() + js.dig_claims.size()
		JobsDef.HAUL:
			go = js.unclaimed_pickups() > 0 or not js.brood_to_move(ant.cell).is_empty()
		JobsDef.IDLE:
			go = js.idle_help and js.unclaimed_pickups() > 0 and timer > 0.3
	if go:
		_set_status("")
		state = S.THINK
		timer = 0.0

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

## Digging round an ant can leave it on a chunk floating in a big hollow (walkable, but no path back to
## the store: "no path home"). After a moment it lets go and drops to the nearest connected footing.
func _check_cut_off() -> bool:
	if ant.moving or not (state == S.THINK or state == S.WAIT) or js.reach().has(ant.cell):
		_cut_t = 0.0
		return false
	_cut_t += 0.2
	if _cut_t < 1.6:
		return false
	_cut_t = 0.0
	var r := js.reach()
	var to := JobsSystem.NO_CELL
	for dy in range(1, 14):   # straight down first: it falls
		var c := ant.cell + Vector2i(0, dy)
		if r.has(c):
			to = c
			break
		if js.world.is_solid(c) and not r.has(c + Vector2i.UP):
			break
	if to == JobsSystem.NO_CELL:
		var bd := INF
		for dy in range(-6, 9):
			for dx in range(-8, 9):
				var c := ant.cell + Vector2i(dx, dy)
				if r.has(c):
					var d := Vector2(dx, dy * 0.7).length()
					if d < bd:
						bd = d
						to = c
	if to == JobsSystem.NO_CELL:
		return false
	ant.place(to)
	_set_status("")
	skip.clear()
	state = S.THINK
	timer = 0.1
	return true

func _prune_skip() -> void:
	for c in skip.keys():
		if skip[c] < js.time:
			skip.erase(c)

var _last_think := -99.0

func _think() -> void:
	_last_think = js.time
	helping = ""
	fear = ""
	_set_role("")
	_set_speed(1.0)
	js.clear_post(ant)
	if ant.job != JobsDef.GUARD:
		_look(Vector2.ZERO)
	# still holding a load (e.g. after dropping off a cut-off ledge): take it home before anything else
	if ant.carrying != "" and (ant.job == JobsDef.DIG or ant.job == JobsDef.IDLE):
		helping = JobsDef.HAUL
		if _walk(js.drop_cell(ant.carrying, ant.cell), S.DELIVER):
			return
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
			if js.planner != null:
				_think_idle_auto()
				return
			# idle hands help carry loose spoil to the heaps (the game; demos keep idlers resting)
			if js.idle_help and js.unclaimed_pickups() > 0 and _think_haul(true):
				helping = JobsDef.HAUL
				return
			# idlers rest all over the hall (floor, walls, roof), each on its own spot
			_park(js.rest_cell(), 7, false, 2.0, 4.0)

# ---------------------------------------------------------------- reflexes

## Returns true when a reflex took over this tick.
func _check_hazards() -> bool:
	# Guards: a raider near the rally point (or near the guard) is engaged, not fled from.
	if ant.job == JobsDef.GUARD and state != S.FLEE:
		# guards hold the flag and meet the raider there (or jump it if it gets right next to them)
		var r := js.raider_near(ant.cell, 2.5)
		if r == null:
			r = js.raider_near(js.rally_cell(), 4.0)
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
	# work the colony set itself is never worth drowning for: get out early, the order waits
	if _auto_dig and (state == S.DIG or (state == S.WALK and arrive_state == S.DIG)):
		return JobsSystem.DANGER_WATER
	if dig_work or state == S.DIG or state == S.FIGHT or (state == S.WALK and arrive_state == S.DIG):
		# diggers and fighters hold their breath and keep at it until they're nearly out of air
		# (the real game bails sooner: a flooded gate row drowned whole dig crews, the Dig count fell 7 -> 2)
		var hold := 0.3 if js.self_running else 0.55
		return INF if submerged < JobsSystem.DROWN_TIME * hold else JobsSystem.SUBMERGED
	if state == S.BUILD or (ant.job == JobsDef.BUILD and ant.carrying != ""):
		return JobsSystem.SUBMERGED
	if brood_held != null or brood_goal != null:
		return JobsSystem.SUBMERGED   # brood rescuers wade in after it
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

## Returns true when the ant drowned: it is off the roster and must not claim any more work.
func _track_drowning(dt: float) -> bool:
	if js.sim == null:
		return false
	if js.water_at(ant.cell) >= JobsSystem.SUBMERGED:
		submerged += dt
		if not _swimming:
			_swimming = true
			_set_speed(0.6)
		if submerged >= JobsSystem.DROWN_TIME:
			js.lose_ant(ant, "water")
			return true
	else:
		submerged = maxf(0.0, submerged - dt * 2.0)
		if _swimming:
			_swimming = false
			_set_speed(1.6 if state == S.FLEE else 1.0)
	return false

func _set_speed(k: float) -> void:
	ant.pace = k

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
		# a builder walking off to wait for dirt turns round as soon as there is some to fetch
		if state == S.WALK and arrive_state == S.WAIT and ant.job == JobsDef.BUILD and status == "need dirt" \
				and (js.material_stock() > 0 or js.loose_material() > 0):
			ant.stop()
			ant.place(ant.cell)
			state = S.THINK
			timer = 0.0
			return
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
		S.BROOD_GET:
			_grab_brood()
		S.BROOD_PUT:
			_lay_brood(true)
		S.DIG, S.BUILD:
			work = 0.0
		S.WAIT:
			timer = _wait_time
			_wait_time = 0.0
		_:
			state = S.THINK

func _fail(why: String) -> void:
	# A single failed path is usually a moment's thing (mid-climb in a shaft, a tile just changing):
	# only a failure that keeps repeating earns a warning bubble over the ant.
	if why == _last_fail and js.time - _last_fail_t < 6.0:
		_fail_streak += 1
	else:
		_fail_streak = 1
	_last_fail = why
	_last_fail_t = js.time
	if target != JobsSystem.NO_CELL:
		skip[target] = js.time + 3.0
	if not item.is_empty():
		skip[item.cell] = js.time + 3.0
	_release()
	ant.stop()
	_set_status(why, _fail_streak >= 3)
	state = S.WAIT
	timer = 0.8

func _target_still_valid() -> bool:
	match arrive_state:
		S.DIG:
			return js.is_dig_order(target) and js.holds_dig(target, ant)
		S.BUILD:
			return js.build_marks.has(target) and js.build_claims.get(target) == ant and js.world.is_open(target)
		S.PICKUP:
			return not item.is_empty() and Game.pickups.items.has(item)
		S.BROOD_GET:
			return brood_goal != null and not brood_goal.lost and brood_goal.carrier == null
	return true

func _wander(center: Vector2i, r: int, tmin: float, tmax: float) -> void:
	var p := js.random_walkable_near(center, r, ant.cell)
	timer = Game.rng.randf_range(tmin, tmax)
	_wait_time = timer
	if p == JobsSystem.NO_CELL or not _walk(p, S.WAIT):
		state = S.WAIT

## Wait on this ant's own spot near `center` (kept between waits so ants don't shuffle about).
func _park(center: Vector2i, r: int, floor_only: bool, tmin: float, tmax: float) -> void:
	var p := _post
	var keep := p != JobsSystem.NO_CELL and Vector2(p - center).length() <= r + 1.0 and js.nav.is_walkable(p) \
		and not js.is_dangerous(p) and (not floor_only or js.world.is_solid(p + Vector2i.DOWN)) and Game.rng.randf() < 0.85 \
		and not js._near_build_mark(p)
	if keep:
		for o in js.posts:
			if o != ant and js.posts[o] == p:
				keep = false
	if keep:
		js.posts[ant] = p
	else:
		p = js.post_near(ant, center, r, floor_only)
	_post = p
	timer = Game.rng.randf_range(tmin, tmax)
	_wait_time = timer
	if p == JobsSystem.NO_CELL or not _walk(p, S.WAIT):
		state = S.WAIT

func _look(dir: Vector2) -> void:
	var ca := ant as ColonyAnt
	if ca != null:
		ca.look = dir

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
		_auto_dig = false
		js.claim_dig(target, ant, t.stand)
		_set_status("")
		if not _walk(t.stand, S.DIG):
			_fail("no path")
		return
	# self-running colony: no free marked tile -> dig what the colony found for itself (ore by the
	# tunnels, widening a struck shaft, a side tunnel). More diggers = faster auto-expansion.
	if js.planner != null and _take_auto_dig(false):
		return
	if js.planner != null:
		js.planner.note_starved()   # a spare digger: the front stops resting and widens for it (planner)
	# Out of dig work, or the face is full: help clear the spoil instead of standing in line. With
	# work still marked, only spoil near the face (so the digger is close when a spot opens up).
	var no_work := js.dig_marks.size() <= js.rejected.size()
	var loose := js.unclaimed_pickups()
	var jammed := js.goal_haul and loose > maxi(6, js.count(JobsDef.HAUL) * 2)   # hauling is the bottleneck
	if loose > 0 and (no_work or jammed) and _think_haul(true, INF if no_work else 14.0):
		helping = JobsDef.HAUL
		return
	var why: Array = js.dig_idle_reason()
	_set_status(why[0], why[1])
	if js.dig_nudge and js.dig_marks.size() <= js.rejected.size():
		# nothing (diggable) is marked: say so over the diggers themselves, where the player looks
		_set_status("mark earth to dig", true)
	if js.planner != null and js.dig_marks.size() <= js.rejected.size() and _scout():
		return
	if js.dig_marks.is_empty():
		_park(js.rest_cell(), 5, false, 1.0, 2.0)
	else:
		_park(js.job_focus(JobsDef.DIG), 3, false, 0.4, 0.8)

func _dig_tick(dt: float) -> void:
	if not js.is_dig_order(target) or js.world.is_open(target) or js.give_way(target):
		_end_work()
		return
	if not js.world.can_dig(target, Game.dig_tier):
		if js.dig_marks.has(target):
			js.rejected[target] = true
			js.marks_changed.emit()
			Game.emit_event("dig_rejected", {"cell": target, "tile": js.world.get_tile(target)})
		elif js.planner != null:
			js.planner.forget(target)
		_end_work()
		return
	work += dt
	_pose(WorldData.cell_to_pos(target), 1.5 + 2.2 * absf(sin(work * 11.0)))
	var wade := 1.0 if js.sim == null else js.sim.wade_factor(ant.cell)
	var k := 0.7 if ant.job == JobsDef.IDLE else 1.0   # idle helpers dig at an easy pace; diggers put their backs in
	if js.world.apply_dig(target, Game.dig_power * ant.stats.dig * ant.slow_dig * wade * k * dt, Game.dig_tier):
		var dug := target
		_end_work()
		if _auto_dig and not (_auto_kind in ["sink", "widen", "room"]):
			_carry_own_spoil(dug)
		_auto_dig = false

## Work the colony set itself leaves no hauling backlog: the digger picks up the pellet it just cut and
## carries it home itself (real ants dig a pellet, carry it out, come back), so the haulers stay free
## for the player's dig and ore carries straight to the store.
func _carry_own_spoil(c: Vector2i) -> void:
	_auto_dig = false
	if ant.carrying != "":
		return
	for it in Game.pickups.items:
		if it.cell == c and not it.claimed:
			Game.pickups.take(it)
			ant.carrying = it.res
			ant.carry_amount = it.amount
			ant.queue_redraw()
			_scoop_more(it)
			if not _walk(js.drop_cell(ant.carrying, ant.cell), S.DELIVER):
				_fail("no path home")
			return

func _end_work() -> void:
	_release()
	ant.place(ant.cell)
	state = S.THINK
	timer = 0.05

# ---------------------------------------------------------------- self-running colony

## Claim the nearest auto dig order (JobsPlanner) and head for it. `helper` = an idle ant lending a hand.
func _take_auto_dig(helper: bool) -> bool:
	var t := js.planner.find_target(ant, skip, helper)
	if t.is_empty():
		return false
	target = t.cell
	_auto_dig = true
	_auto_kind = t.kind
	js.claim_dig(target, ant, t.stand)
	helping = JobsDef.DIG if helper else ""
	_set_status("")
	if not _walk(t.stand, S.DIG):
		_fail("no path")
		return true
	return true

## An idle ant in the self-running colony keeps itself busy: carry loose spoil, fetch food found on the
## surface, lend a hand at an ore pocket / side tunnel, or go and have a look round the nest, with a
## short breather on its own spot now and then (never a crowd of sleepers).
func _think_idle_auto() -> void:
	# a real backlog (or a deep stash to feed) is worth the walk; otherwise only spoil close by
	var loose := js.unclaimed_pickups()
	if loose > 0 and _think_haul(true, INF if loose > 12 or js.stash != JobsSystem.NO_CELL else 40.0):
		helping = "forage" if not item.is_empty() and item.get("forage", false) else JobsDef.HAUL
		if helping == "forage":
			_set_role("forager")
		return
	if not _rested and Game.rng.randf() < 0.3:
		_rested = true
		_park(js.rest_cell(), 7, false, 2.5, 5.0)
		return
	_rested = false
	var crumb := js.planner.find_crumb(ant, skip)
	if not crumb.is_empty() and Game.rng.randf() < 0.7:
		crumb.claimed = true
		item = crumb
		helping = "forage"
		_set_role("forager")
		if not _walk(js.nearest_walkable(crumb.cell, 1), S.PICKUP):
			_fail("no path")
		return
	if _take_auto_dig(true):
		return
	if Game.rng.randf() < 0.75 and _scout():
		return
	_rested = true
	_park(js.rest_cell(), 7, false, 2.0, 4.0)

## Walk somewhere in the nest and look around a moment (patrolling scouts keep the tunnels alive).
func _scout() -> bool:
	var to := js.planner.scout_spot(ant)
	if to == JobsSystem.NO_CELL or to == ant.cell:
		return false
	_set_role("patrol")   # no scent trail: only foragers mark their routes
	timer = Game.rng.randf_range(0.8, 2.0)
	_wait_time = timer
	return _walk(to, S.WAIT)

## ColonyAnt role (only used for scent trails here: foragers and scouts lay them).
func _set_role(r: String) -> void:
	var ca := ant as ColonyAnt
	if ca != null and ca.role != r:
		ca.role = r

# ---------------------------------------------------------------- haul

## Returns false when there is nothing to haul.
func _think_haul(is_helping: bool, max_d := INF) -> bool:
	if brood_held != null:
		_carry_brood_to_shelter()
		return true
	if ant.carrying != "":
		if not _walk(js.drop_cell(ant.carrying, ant.cell), S.DELIVER):
			_fail("no path home")
		return true
	# brood comes before any spoil: wet brood to the highest dry spot in reach, and (with a haul
	# flag down) every brood to the flag, starting now
	if not is_helping:
		var bd: Dictionary = js.brood_to_move(ant.cell)
		if not bd.is_empty():
			var acc0 := js.nearest_walkable(bd.cell, 2)
			if acc0 != JobsSystem.NO_CELL:
				bd.claim = ant
				brood_goal = bd
				_set_status("")
				if not _walk(acc0, S.BROOD_GET):
					_fail("no path")
				return true
	var it := _find_load([], max_d)
	if it.is_empty():
		if not is_helping:
			_set_status("")
			# nothing to carry: wait by the store, or by the stash near a deep dig front
			_park(js.haul_post(), 3, true, 0.6, 1.5)
		return false
	it.claimed = true
	item = it
	_set_status("")
	var acc := js.nearest_walkable(it.cell, 2)
	if not _walk(acc, S.PICKUP):
		_fail("no path")
	return true

## The next loose load to fetch, {} when there is none. A load whose way leads through water is passed over
## for a while: the ant would only run in, flee and set out for it again.
func _find_load(only_res: Array, max_d := INF) -> Dictionary:
	for i in 3:
		var it := js.find_pickup(ant, skip, only_res, max_d)
		if it.is_empty() or not js.nav.find_path(ant.cell, js.nearest_walkable(it.cell, 2)).any(js.is_dangerous):
			return it
		skip[it.cell] = js.time + 8.0
	return {}

func _grab_brood() -> void:
	var b = brood_goal
	brood_goal = null
	if b == null or b.lost or b.carrier != null:
		state = S.THINK
		return
	b.claim = null
	b.carrier = ant
	brood_held = b
	js.floater.emit("brood!", ant.position, JobsDef.COLOR[JobsDef.HAUL], ant)
	_carry_brood_to_shelter()

func _carry_brood_to_shelter() -> void:
	var to := js.brood_drop(ant.cell)
	if to == JobsSystem.NO_CELL:
		_set_status("no dry spot", true)
		state = S.WAIT
		timer = 0.8
		return
	_set_status("")
	if ant.cell == to:
		_lay_brood(true)
		return
	_set_speed(1.25)
	if not _walk(to, S.BROOD_PUT):
		_set_status("no dry spot", true)
		state = S.WAIT
		timer = 0.8

## Put the carried brood down where the ant stands (`safe` = it reached its shelter).
func _lay_brood(safe: bool) -> void:
	var b = brood_held
	brood_held = null
	if b == null:
		return
	b.carrier = null
	b.cell = ant.cell
	b.pos = WorldData.cell_to_pos(ant.cell) + AntSurface.grip(ant.cell) * (Tiles.TILE_SIZE * 0.5 - 2.4)
	if safe:
		b.moved = true
		if not b.get("saved", false):
			b["saved"] = true
			js.brood_saved += 1
		var at_flag := js.haul_flag != JobsSystem.NO_CELL and Vector2(ant.cell - js.haul_flag).length() <= JobsSystem.BROOD_AT_FLAG
		js.floater.emit("brood moved" if at_flag else "brood safe", b.pos, Color("9be07e"), null)
	_set_speed(1.0)
	state = S.THINK
	timer = 0.1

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
	_scoop_more(it)
	if not _walk(js.drop_cell(ant.carrying, ant.cell), S.DELIVER):
		_fail("no path home")

## Bigger Loads (Game.carry_capacity) and big-crop castes (stats.carry) scoop up extra loose loads of
## the same resource lying right next to the first one.
func _scoop_more(first: Dictionary) -> void:
	var cap := maxi(Game.carry_capacity, 1) + maxi(int(ant.stats.get("carry", 1)), 1) - 1
	var loads := 1
	for other in Game.pickups.items.duplicate():
		if loads >= cap:
			break
		if other.claimed or other.res != first.res:
			continue
		if Vector2(other.cell - first.cell).length() > 3.5:
			continue
		Game.pickups.take(other)
		ant.carry_amount += int(other.amount)
		loads += 1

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
		if ant.carrying != "":   # (also dirt for a wall that was taken back: it belongs in the store)
			if not _walk(js.drop_cell(ant.carrying, ant.cell), S.DELIVER):
				_fail("no path home")
			return
		_set_status("")
		_park(js.rest_cell(), 5, false, 0.8, 2.0)
		return
	if ant.carrying != "" and not JobsDef.BUILD_MATERIALS.has(ant.carrying):
		_walk(js.drop_cell(ant.carrying), S.DELIVER)
		return
	if ant.carrying == "":
		# Material: colony store first, otherwise grab loose dirt/clay lying around.
		if js.material_stock() > 0:
			_set_status("")
			if not _walk(js.depot, S.FETCH):
				_fail("no path home")
			return
		var it := _find_load(JobsDef.BUILD_MATERIALS)
		if not it.is_empty():
			it.claimed = true
			item = it
			_set_status("")
			if not _walk(js.nearest_walkable(it.cell, 2), S.PICKUP):
				_fail("no path")
			return
		if js.wall_dirt_short() == 0:
			# every wall tile left already has dirt on its way in another builder's jaws: stand by
			# (at the rest spot: hanging about next to the wall could leave it shut in on the wrong side)
			_set_status("")
			_park(js.rest_cell(), 4, false, 0.5, 1.0)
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
			_park(js.rest_cell(), 4, false, 0.5, 1.0)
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
		# an ant resting right where the wall goes is asked to move along
		for o in js.ants:
			if o != ant and o.cell == target and not o.moving and js.brains[o].state == S.WAIT:
				js.brains[o].move_along()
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
	# each guard has its own post in a shield wall across the tunnel at the flag, facing away from
	# the store (toward where trouble comes from), or toward a raider that is already about
	var out := Vector2(rally - js.depot)
	var r := js.raider_near(rally, 30.0)
	if r != null:
		out = Vector2(r.cell - rally)
	_look(out.normalized() if out.length() > 0.5 else Vector2.RIGHT)
	var p := js.guard_post(ant)
	if js.is_dangerous(p):
		# its post is under water: hold the nearest dry footing by the flag instead
		p = js.post_near(ant, rally, 5, false)
		if p == JobsSystem.NO_CELL:
			p = ant.cell
	js.posts[ant] = p
	_post = p
	timer = Game.rng.randf_range(1.5, 2.5)
	_wait_time = timer
	if not _walk(p, S.WAIT):
		state = S.WAIT

## A guard on its post: true when it stands on its slot of the shield wall.
func on_post() -> bool:
	return ant.job == JobsDef.GUARD and not ant.moving and state == S.WAIT \
		and (ant.cell == _post or Vector2(ant.cell - js.rally_cell()).length() <= 5.0)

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
	# each guard takes its own side of the beetle (front, back, on top), so they surround it
	_check -= dt
	if _check <= 0.0:
		_check = 0.35
		var slot: Vector2i = foe.attack_cell(ant)
		if slot != JobsSystem.NO_CELL and slot != ant.cell and (not ant.moving or ant.path.is_empty() or ant.path_end() != slot):
			if not ant.go_to(slot, js.nav) and ant.position.distance_to(foe.position) > JobsRaider.REACH:
				_set_status("can't reach", true)
	if not ant.moving and ant.position.distance_to(foe.position) <= JobsRaider.REACH + 2.0:
		work += dt
		_set_status("")
		_pose(foe.position, 2.0 + 3.5 * absf(sin(work * 9.0 + float(js.ant_number(ant)))))

# ---------------------------------------------------------------- inspect card text

func describe() -> String:
	var to_flag := js.haul_flag != JobsSystem.NO_CELL and js.water_at(js.haul_flag) < 0.05
	if brood_held != null:
		return "Carrying brood to the haul flag" if to_flag else "Carrying brood up to dry ground"
	if state == S.WALK and arrive_state == S.BROOD_GET:
		return "Fetching brood for the haul flag" if to_flag else "Running to save wet brood"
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
			if js.water_at(ant.cell) > 0.25:
				return "Digging on, though the water is rising!"
			if not js.dig_marks.has(target) and js.planner != null:
				match js.planner.kind_of(target):
					"ore":
						return "Mining a pocket it found by the tunnel"
					"widen":
						return "Widening the shaft so traffic flows"
					"explore":
						return "Pushing a side tunnel into new ground"
					"sink":
						return "Working the dig front deeper"
					"room":
						return "Cutting a chamber by the dig front"
			return "Digging a marked tile"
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
			return "Looking for new ground to dig" if js.planner != null else "Waiting for dig marks"
		JobsDef.HAUL:
			if carrying != "":
				return "Carrying %s to the store" % carrying
			if state == S.WALK and arrive_state == S.PICKUP:
				return "Fetching loose spoil"
			return "Standing by: nothing loose to carry"
		JobsDef.BUILD:
			if js.build_marks.is_empty():
				return "No walls marked"
			if carrying != "":
				return "Taking %d %s to the wall" % [ant.carry_amount, carrying]
			if status == "need dirt":
				return "Needs dirt: dig or haul some"
			return "Fetching dirt for the wall"
		JobsDef.GUARD:
			var where := "the rally flag" if js.guard_flag != JobsSystem.NO_CELL else "the store"
			if on_post():
				return "On guard at %s, blocking the way" % where
			return "Taking its post at %s" % where
	if helping == "forage":
		return "Foraging: bringing food home from the surface" if carrying != "" else "Foraging: off to fetch food on the surface"
	if helping == JobsDef.DIG:
		return "Idle, so lending a hand at the dig"
	if helping == JobsDef.HAUL:
		return "Idle, so helping haul: %s" % ("carrying %s to the store" % carrying if carrying != "" else "fetching spoil")
	if js.planner != null:
		return "Looking round the nest" if ant.moving else "Taking a breather"
	return "Idle: pick a job card, then tap me"
