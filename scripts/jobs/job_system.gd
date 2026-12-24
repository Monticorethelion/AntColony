class_name JobsSystem
extends Node
## Colony job allocation + work orders. Owns the ant roster, dig/build designations, claims and the
## guard rally flag, and ticks one JobsBrain per ant. The player never steers ants: they only paint
## orders and move ants between jobs; brains decide everything else (including reacting to danger:
## water from the FluidSim and raiders).
## Talks to other systems only via Game / WorldData / Game.pickups and Game.emit_event:
##   "deposit" {ant, res, amount, cell}   hauler dropped goods at the nest (economy hook)
##   "dig_rejected" {cell, tile}          a marked tile is beyond Game.dig_tier
##   "built" {cell, ant}                  a builder finished a wall tile
##   "job_assigned" {ant, job}
##   "ant_lost" {ant, cause}              an ant drowned / was swept away

signal jobs_changed                                  ## roster / counts changed
signal marks_changed                                 ## designations changed
signal toast(text: String, kind: int)                ## 0 info, 1 warning, 2 good
signal floater(text: String, world_pos: Vector2, col: Color, anchor: Node2D) ## rising text, optionally riding a node
signal ant_assigned(ant: Ant, job: String)
signal ant_lost(ant: Ant, cause: String)
signal selection_changed

const NO_CELL := Vector2i(-1, -1)
const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]
const N8: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1),
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]
const GUARD_RADIUS := 3
const DIGGERS_PER_TILE := 2   ## two ants can bite one tile from different sides
const DANGER_WATER := 0.45    ## water mass at which ants drop work and flee
const SUBMERGED := 0.85       ## water mass that counts as fully under water
const DROWN_TIME := 6.0       ## seconds fully submerged before an ant is swept away

var world: WorldData
var nav: ColonyNav
var ant_layer: Node2D
var colony: AntColony         ## set when ant_layer is an AntColony (real animated ants)
var sim: FluidSim             ## optional: water hazards
var raiders: Array = []       ## JobsRaider nodes currently in play
var ants: Array[Ant] = []
var brains := {}          ## Ant -> JobsBrain
var dig_marks := {}       ## Vector2i -> true   (mirrors WorldData.FLAG_DESIGNATED)
var rejected := {}        ## Vector2i -> true   (marked, but too hard for Game.dig_tier)
var unreachable := {}     ## Vector2i -> time until which a frontier mark counts as unreachable
var build_marks := {}     ## Vector2i -> float  build progress 0..1
var dig_claims := {}      ## Vector2i -> {Ant: stand cell}
var build_claims := {}    ## Vector2i -> Ant
var guard_flag := NO_CELL
var haul_flag := NO_CELL      ## where haulers carry brood to (and clear loose spoil around first)
const HAUL_FLAG_R := 7.0      ## loose spoil this close to the haul flag is fetched before anything else
const BROOD_AT_FLAG := 2.6    ## brood this close to the haul flag counts as delivered
var idle_help := true         ## idle ants with nothing to do help carry loose spoil (the game; demos turn it off)
var dig_nudge := true         ## diggers with nothing marked say "mark earth to dig" (the game; puzzles turn it off)
var alerts_off := false       ## the night is scored: cards stop raising alarms behind the result card
var not_found := Callable()   ## optional (cell) -> bool: open ground nobody has found yet; orders treat it as solid earth
var hold_dig := Callable()    ## optional (cell) -> bool: a mark on this tile waits for the player's word (a lake lies behind it)
var needed := Callable()      ## optional (cell) -> bool: something the player built needs this tile; only the player may have it dug
var own_marks := {}           ## Vector2i -> true: the dig marks the game set, not the player (the walls behind a bite)
var depot := Vector2i.ZERO ## walkable cell at the nest where goods are dropped / fetched
var rest_spot := NO_CELL  ## where ants with nothing to do rest (out of the traffic); depot when unset
var time := 0.0
var lost := 0
var visual_scale := 1.0      ## ColonyAnt size multiplier (zoomed-out one-screen levels)
var selected: Object = null   ## Ant or JobsRaider shown in the inspect card
var selected_t := 0.0         ## when it was picked (the card closes by itself after a while)
const INSPECT_TIMEOUT := 12.0
var brood: Array = []         ## brood items (set by a scenario): {pos, cell, lost, carrier, claim, moved}
var brood_saved := 0          ## brood carried to dry ground by haulers
var posts := {}               ## Ant -> cell it parks on while waiting (keeps idle ants spread out)
var _names := {}
var _next_name := 0
var use_economy := true       ## deliver through Economy (heaps, HUD juice) when an Economy is in the scene
## Game-tuned hauling (the vertical slice turns these on; demos keep the plain behaviour):
var goal_haul := false        ## haulers fetch what the next Mandibles tier still needs first
var compact_spoil := false    ## surplus plain spoil (dirt/clay/stone) is packed into the floor, not hauled
const COMPACT_AGE := 6.0      ## seconds a surplus spoil piece lies before it is packed down
const SPOIL: Array[String] = ["dirt", "clay", "stone"]   ## common spoil that may be packed in place
const KEEP_MARGIN := 8        ## spoil is surplus once the store holds this much over any next price
var _compact_t := 0.0
var packed_total := 0         ## surplus spoil pieces packed into the floor so far
## Deep depot: once the dig front is far below the nest, haulers drop loads at a stash by the front
## (credited the moment they land, as if sent up a lift), so deep play is not throttled by the walk home.
var deep_depot := false
const STASH_MIN := 34         ## rows the front must be below the store before a stash is set up
const STASH_BACK := 6         ## the stash sits this many rows above the deepest tunnel cell...
const STASH_MOVE := 26        ## ...and moves down once the front is this far below it
var stash := NO_CELL
var _stash_t := 0.0
## Marks nobody can get at (no tunnel leads there) clear themselves after this long (self-running game).
const STRANDED_TTL := 12.0
var _stranded_since := {}
var _loose_since := {}        ## the same for wall marks
var _reach := {}              ## walkable cells connected to the store (recomputed about once a second)
var _stranded := {}           ## live dig marks no tunnel leads to (directly or through other marks)
var _reach_t := -10.0
var _reach_dirty := true
## The main game's self-running colony (JobsPlanner): ants find work on their own between the player's
## orders (ore by tunnels, widening struck shafts, side tunnels, surface forage), wear their work as a
## body tint instead of badges/tags, and hatched specialists take their own job. Demos leave it off.
var self_running := false:
	set(v):
		self_running = v
		if v and OS.get_cmdline_user_args().has("--no-self-run"):
			return   # dev A/B switch for the pacing bot: the colony waits for orders, as before
		if v:
			dig_nudge = false   # nobody needs to be told to mark earth: the colony finds its own work
			if planner == null and world != null:
				planner = JobsPlanner.new(self)
var planner: JobsPlanner = null
## Caste -> the job it was bred for: "+" on that job picks it first, "−" frees it last, and a hatched
## specialist takes it at once (self-running colony).
const CASTE_JOB := {"digger": JobsDef.DIG, "diver": JobsDef.DIG, "soldier": JobsDef.GUARD, "carrier": JobsDef.HAUL}
var _tint_t := 0.0
## Self-running colony staffing: spare idle ants (beyond IDLE_KEEP) are put to work on their own, one
## every STAFF_EVERY seconds, where the work is (Dig for the front, Haul for a backlog). An ant the
## player freed with "−" is left idle for REST_HOLD seconds. An ant lost on a job is replaced from the
## idle ants at once, and the card says so for a while (job counts never drop silently).
const IDLE_KEEP := 2
const STAFF_EVERY := 4.0
const REST_HOLD := 60.0
const LOSS_SHOW := 30.0
const WORKER := {JobsDef.DIG: "digger", JobsDef.HAUL: "hauler", JobsDef.BUILD: "builder", JobsDef.GUARD: "guard"}
var auto_staff := true
var rest_until := {}          ## Ant -> time it stays idle (freed by the player)
var losses := {}              ## job -> {"n": lost on that job, "t": last loss, "refilled": n refilled}
var staffed := 0              ## ants the colony put to work by itself
var _staff_t := 8.0
var _staff_told := false

func setup(wd: WorldData, layer: Node2D) -> void:
	world = wd
	nav = Game.nav
	ant_layer = layer
	colony = layer as AntColony
	depot = _find_depot(Game.nest_cell)
	world.tile_changed.connect(_on_tile_changed)
	Game.upgrade_bought.connect(func(_id: String): recheck_rejected())
	if self_running and planner == null:
		planner = JobsPlanner.new(self)

func spawn_ants(n: int) -> void:
	var spots: Array[Vector2i] = []
	for r in range(0, 8):
		for dx in range(-r, r + 1):
			for dy in range(-2, 1):
				var c := rest_cell() + Vector2i(dx, dy)
				if nav.is_walkable(c) and world.is_solid(c + Vector2i.DOWN) and not spots.has(c):
					spots.append(c)
	if spots.is_empty():
		spots.append(depot)
	# spread them out: every other floor cell first, so the colony starts as a row of ants, not a heap
	var spaced: Array[Vector2i] = []
	for c in spots:
		var free := true
		for o in spaced:
			if absi(o.x - c.x) <= 1 and absi(o.y - c.y) <= 1:
				free = false
				break
		if free:
			spaced.append(c)
	for c in spots:
		if not spaced.has(c):
			spaced.append(c)
	for i in n:
		var at := spaced[i % spaced.size()]
		var a: Ant
		if colony != null:
			a = colony.spawn("worker", at)
		else:
			a = Ant.new()
			ant_layer.add_child(a)
			a.place(at)
			a.heading = Vector2.RIGHT.rotated(Game.rng.randf() * TAU)
		a.stats.speed = Game.rng.randf_range(0.94, 1.06)
		adopt(a, false)
	jobs_changed.emit()

## Put an existing ant (e.g. a freshly hatched caste adult) on the roster with its own brain.
## Its stats are kept (castes set them); a ColonyAnt is scaled by visual_scale.
func adopt(a: Ant, notify := true) -> void:
	if ants.has(a):
		return
	var ca := a as ColonyAnt
	if ca != null:
		ca._apply_caste()   # resolve the caste's size now, then scale it for readability
		ca.size *= visual_scale
	ants.append(a)
	_next_name += 1
	_names[a] = _next_name
	brains[a] = JobsBrain.new(a, self)
	_tint(a)
	if notify:
		jobs_changed.emit()
		# a hatched specialist goes straight to the work it was bred for
		if self_running and CASTE_JOB.has(a.caste):
			assign(a, CASTE_JOB[a.caste])

func ant_number(a: Ant) -> int:
	return _names.get(a, 0)

const THINK_CELLS := 2500

func _physics_process(delta: float) -> void:
	time += delta
	# deep down one walk home is thousands of cells: when several ants need a new plan at once, the ones
	# past this frame's share of searching think a frame later
	nav.walked = 0
	for a in ants.duplicate():
		if nav.walked > THINK_CELLS and brains[a].state == JobsBrain.S.THINK:
			continue
		brains[a].tick(delta)
	if planner != null:
		if planner.weather == null:
			planner.weather = get_node_or_null("../Weather")
		planner.tick(delta)
		_tint_t -= delta
		if _tint_t <= 0.0:
			_tint_t = 0.2
			for a in ants:
				_tint(a)
	if compact_spoil:
		_compact_t -= delta
		if _compact_t <= 0.0:
			_compact_t = 1.0
			_compact()
	if deep_depot:
		_stash_t -= delta
		if _stash_t <= 0.0:
			_stash_t = 2.0
			_place_stash()
	if self_running:
		_expire_stranded()
		if planner != null and auto_staff:
			_staff_t -= delta
			if _staff_t <= 0.0:
				_staff_t = STAFF_EVERY
				_auto_staff()

## Resources the next Mandibles tier still lacks (what haulers should fetch first), {} when off.
func goal_needs() -> Dictionary:
	if not goal_haul or Game.level("mandibles") >= EconUpgrades.max_level("mandibles"):
		return {}
	return EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))

## How much of a spoil resource the store should hold: the most any next price asks for (shop, Evolve tree,
## the threat answers in the Build list), plus a margin.
func spoil_keep(res: String) -> int:
	var costs: Array[Dictionary] = []
	for id in EconUpgrades.IDS:
		if not EconUpgrades.is_maxed(id):
			costs.append(EconUpgrades.next_cost(id))
	for id: String in Castes.ORDER + Castes.TRAITS.keys():
		if Castes.is_available(id):
			costs.append(Castes.cost(id))
	if ThreatDirector.inst != null:
		for id in ThreatDirector.inst._open_builds():
			costs.append(ThreatDirector.BUILDS[id].cost)
	var k := 0
	for c in costs:
		k = maxi(k, int(c.get(res, 0)))
	return k + KEEP_MARGIN

## Plain spoil the colony has plenty of: the store (plus what is in jaws) already covers every next price.
func is_surplus(res: String) -> bool:
	return compact_spoil and SPOIL.has(res) and Game.get_res(res) >= spoil_keep(res)

## Loose plain spoil beyond what the store still wants is SURPLUS (flag on the pickup): haulers leave
## it, it does not count as a backlog, and after COMPACT_AGE it is packed into the tunnel floor where it
## lies. Per resource, the pieces nearest to where haulers drop (nest or stash) fill the store's want
## first; only the rest is surplus. So a player biting a shaft through loam never buries the ore the
## colony needs under a mountain of dirt, yet every dirt the next upgrade needs still comes home.
func _compact() -> void:
	var post := haul_post()
	var held := {}
	for a in ants:
		if a.carrying != "":
			held[a.carrying] = int(held.get(a.carrying, 0)) + a.carry_amount
	var by_res := {}
	for it in Game.pickups.items:
		if not it.has("born"):
			it["born"] = time
		if SPOIL.has(it.res) and not it.claimed:
			if not by_res.has(it.res):
				by_res[it.res] = []
			by_res[it.res].append(it)
	var packed := 0
	var at := Vector2.ZERO
	for res: String in by_res:
		var want := spoil_keep(res) - Game.get_res(res) - int(held.get(res, 0))
		for it in Game.pickups.items:
			if it.claimed and it.res == res:
				want -= int(it.amount)   # already on its way
		var list: Array = by_res[res]
		list.sort_custom(func(x, y): return Vector2(x.cell - post).length_squared() < Vector2(y.cell - post).length_squared())
		for it in list:
			if want > 0:
				want -= int(it.amount)
				it["surplus"] = false
				continue
			it["surplus"] = true
			if time - float(it.born) >= COMPACT_AGE and packed < 40:
				Game.pickups.take(it)
				packed += 1
				at = WorldData.cell_to_pos(it.cell)
	packed_total += packed
	if packed > 0 and not self_running:
		floater.emit("packed down", at + Vector2(0, -6), Color(0.85, 0.75, 0.6), null)

## Real ants wear their job: the body takes a light wash of the job colour (the ant shader also paints
## the abdomen and the rim in it, so a digger reads orange, a hauler blue... with no badge). In the
## self-running colony the tint follows what the ant is DOING: an idle ant digging or carrying wears a
## weaker wash of that work's colour; an ant stuck on a problem slowly pulses pale red.
func _tint(a: Ant) -> void:
	var ca := a as ColonyAnt
	if ca == null:
		return
	var job: String = a.job
	var k := 0.0 if job == JobsDef.IDLE else 0.55
	var b: JobsBrain = brains.get(a)
	if self_running and b != null and job == JobsDef.IDLE and b.helping != "":
		job = JobsDef.HAUL if b.helping == "forage" else b.helping
		k = 0.38
	var col: Color = JobsDef.COLOR.get(job, JobsDef.COLOR[JobsDef.IDLE])
	var t := Color(1, 1, 1).lerp(Color(col.r * 1.5, col.g * 1.5, col.b * 1.5), k)
	if self_running and b != null and b.warn and b.status != "":
		t = t.lerp(Color(1.35, 0.75, 0.7), 0.35 + 0.25 * sin(time * 4.0))
	ca.tint = t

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
	_tint(a)
	ant_assigned.emit(a, job)   # JobsLabels answers with a ring burst on the ant (no text: less clutter)
	Game.emit_event("job_assigned", {"ant": a, "job": job})
	jobs_changed.emit()

## "+": the idle ant closest to where the job's work is; an idle ant of the caste bred for the job
## (digger for Dig, soldier for Guard, carrier for Haul) always wins. Returns null if nobody is idle.
func assign_nearest(job: String) -> Ant:
	var focus := job_focus(job)
	var best: Ant = null
	var bd := INF
	for a in ants:
		if a.job != JobsDef.IDLE:
			continue
		var d := Vector2(a.cell - focus).length()
		if CASTE_JOB.get(a.caste, "") == job:
			d -= 10000.0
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
		if CASTE_JOB.get(a.caste, "") == job:
			s += 100.0   # the specialist bred for this job is the last to be taken off it
		if s < bs:
			bs = s
			best = a
	if best != null:
		assign(best, JobsDef.IDLE)
		rest_until[best] = time + REST_HOLD   # the player freed it: the colony leaves it be for a while
	return best

## An ant drowned or was otherwise lost: drop its claims and take it off the roster.
func lose_ant(a: Ant, cause: String) -> void:
	if not ants.has(a):
		return
	var job: String = a.job
	rest_until.erase(a)
	brains[a].drop_everything()
	brains[a].reset()
	ants.erase(a)
	brains.erase(a)
	posts.erase(a)
	lost += 1
	if selected == a:
		select(null)
	floater.emit("swept away!" if cause == "water" else "lost!", a.position, Color("9fd4ff"), null)
	ant_lost.emit(a, cause)
	Game.emit_event("ant_lost", {"ant": a, "cause": cause})
	if self_running and job != JobsDef.IDLE:
		_note_loss(job, cause)
	jobs_changed.emit()
	a.queue_free()

## A job lost an ant: remember it for the card, and move an idle ant into the gap (self-running game).
func _note_loss(job: String, cause: String) -> void:
	var l: Dictionary = losses.get(job, {"n": 0, "t": 0.0, "refilled": 0, "cause": cause})
	if time - float(l.t) > LOSS_SHOW:
		l = {"n": 0, "t": 0.0, "refilled": 0, "cause": cause}
	l.n += 1
	l.t = time
	l.cause = cause
	var sub := _spare_idle(job_focus(job), job, true)
	if sub != null:
		assign(sub, job)
		l.refilled += 1
		toast.emit("A %s was %s: an idle ant took its place" % [WORKER.get(job, "worker"), "swept away" if cause == "water" else "lost"], 1)
	else:
		toast.emit("A %s was %s: %s %d now" % [WORKER.get(job, "worker"), "swept away" if cause == "water" else "lost", JobsDef.NAME[job], count(job)], 1)
	losses[job] = l

## Recent losses on a job for its card: "2 drowned" (empty when none lately).
func loss_note(job: String) -> String:
	var l: Dictionary = losses.get(job, {})
	if l.is_empty() or time - float(l.t) > LOSS_SHOW:
		return ""
	var what := "drowned" if l.cause == "water" else "lost"
	return "%d %s" % [l.n, what]   # (the message line says an idle ant took the place; the count shows it)

## An idle ant free to be put to work (not freed by the player lately, not fleeing or carrying brood),
## the one nearest `focus`, bred-for-the-job castes first. `any` ignores the player's rest hold.
func _spare_idle(focus: Vector2i, job: String, any := false) -> Ant:
	var best: Ant = null
	var bd := INF
	for a in ants:
		if a.job != JobsDef.IDLE or (not any and time < float(rest_until.get(a, 0.0))):
			continue
		var b: JobsBrain = brains[a]
		if b.fear != "" or b.brood_held != null:
			continue
		var d := Vector2(a.cell - focus).length()
		if CASTE_JOB.get(a.caste, "") == job:
			d -= 10000.0
		if d < bd:
			bd = d
			best = a
	return best

## Spare idle ants go to work on their own: Haul when loose spoil is piling up, else Dig while the
## colony has work it found for itself (the front, ore, galleries). Keeps IDLE_KEEP ants free.
func _auto_staff() -> void:
	if count(JobsDef.IDLE) <= IDLE_KEEP:
		return
	var job := ""
	var loose := unclaimed_pickups()
	var dig := count(JobsDef.DIG)
	var haul := count(JobsDef.HAUL)
	var dig_work := planner.open_work() > 0 or dig_marks.size() > rejected.size() + dig_claims.size()
	# idle ants were mostly carrying spoil anyway: spoil lying about (the goal's materials) comes first,
	# so the shop keeps its pace; only a colony with nothing to carry sends its spares to the front
	if loose > 6 and haul < dig * 2 + 3:
		job = JobsDef.HAUL
	elif dig_work:
		job = JobsDef.DIG    # the front, ore, galleries: diggers carry their own spoil from it
	elif loose > 0 and haul < dig:
		job = JobsDef.HAUL
	if job == "":
		return
	var a := _spare_idle(job_focus(job), job)
	if a == null:
		return
	assign(a, job)
	staffed += 1
	if not _staff_told and time > 30.0:
		_staff_told = true
		toast.emit("Spare ants go to work on their own (− on a card frees one)", 0)

func select(o: Object) -> void:
	selected = o
	selected_t = time
	selection_changed.emit()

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
			return rally_cell()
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
		if job != "" and a.job != JobsDef.IDLE:
			d += radius   # any idle ant in reach beats any busy one
		if d < bd:
			bd = d
			best = a
	return best

func raider_near_pos(world_pos: Vector2, radius: float) -> JobsRaider:
	for r in raiders:
		if is_instance_valid(r) and r.visible_in_world() and (r as JobsRaider).position.distance_to(world_pos) <= radius:
			return r
	return null

# ---------------------------------------------------------------- hazards

func water_at(c: Vector2i) -> float:
	return sim.water_at(c) if sim != null else 0.0

func is_dangerous(c: Vector2i) -> bool:
	return water_at(c) >= DANGER_WATER

## The closest active raider within r tiles of a cell, or null.
func raider_near(c: Vector2i, r: float) -> JobsRaider:
	var best: JobsRaider = null
	var bd := r
	for x in raiders:
		var rd := x as JobsRaider
		if rd == null or not rd.is_threat():
			continue
		var d := Vector2(rd.cell - c).length()
		if d <= bd:
			bd = d
			best = rd
	return best

## Nearest dry footing reachable from `from` (breadth-first over walkable cells), staying away
## from `avoid` (a raider cell) by at least `avoid_r` tiles when given. Prefers higher ground.
func refuge(from: Vector2i, avoid := NO_CELL, avoid_r := 0.0) -> Vector2i:
	var seen := {from: true}
	var q: Array[Vector2i] = [from]
	var best := NO_CELL
	var bs := INF
	var i := 0
	while i < q.size() and i < 700:
		var c := q[i]
		i += 1
		# any dry footing counts: ants happily cling to walls and ceilings above the water line
		var ok := water_at(c) < 0.05 and water_at(c + Vector2i.DOWN) < 0.3
		if ok and avoid != NO_CELL and Vector2(c - avoid).length() < avoid_r:
			ok = false
		if ok and c != from:
			# path length ~ index order; small bonus for climbing
			var s := float(i) + float(c.y - from.y) * 2.0
			if s < bs:
				bs = s
				best = c
			if i > 120 and best != NO_CELL:
				break
		for d in N8:
			var n := c + d
			if not seen.has(n) and nav.is_walkable(n):
				seen[n] = true
				q.append(n)
	return best

# ---------------------------------------------------------------- designations

## Returns "ok", "rejected", or "" (nothing changed). `own`: the game marks it, not the player.
func designate_dig(c: Vector2i, own := false) -> String:
	if not own:
		own_marks.erase(c)
	elif is_needed(c):
		return ""
	if not world.in_bounds(c) or c.y < world.surface_y or dig_marks.has(c):
		return ""
	var t := world.get_tile(c)
	if t == Tiles.AIR or t == Tiles.BEDROCK or (hold_dig.is_valid() and hold_dig.call(c)):
		return ""
	build_marks.erase(c)
	dig_marks[c] = true
	if own:
		own_marks[c] = true
	_reach_dirty = true
	world.set_flag(c, WorldData.FLAG_DESIGNATED, true)
	marks_changed.emit()
	if not world.can_dig(c, Game.dig_tier):
		rejected[c] = true
		Game.emit_event("dig_rejected", {"cell": c, "tile": t})
		return "rejected"
	return "ok"

func is_needed(c: Vector2i) -> bool:
	return needed.is_valid() and needed.call(c)

## Drops an order the colony gave itself on a tile that something built since then needs. True when it did.
func give_way(c: Vector2i) -> bool:
	if (dig_marks.has(c) and not own_marks.has(c)) or not is_needed(c):
		return false
	if planner != null:
		planner.forget(c)
	if dig_marks.erase(c):
		own_marks.erase(c)
		rejected.erase(c)
		world.set_flag(c, WorldData.FLAG_DESIGNATED, false)
		_reach_dirty = true
		marks_changed.emit()
	return true

func designate_build(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.y < world.surface_y - 1 or build_marks.has(c) or not world.is_open(c) \
			or (not_found.is_valid() and not_found.call(c)):
		return false
	build_marks[c] = 0.0
	marks_changed.emit()
	# anyone resting where the wall will go moves off now (not when the builder arrives)
	for a in ants:
		if not a.moving and absi(a.cell.x - c.x) <= 2 and absi(a.cell.y - c.y) <= 2 \
				and brains[a].state == JobsBrain.S.WAIT and (a.job == JobsDef.IDLE or brains[a].status == ""):
			brains[a].move_along()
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
	if haul_flag != NO_CELL and Vector2(haul_flag - c).length() < 1.5:
		haul_flag = NO_CELL
		changed = true
	if changed:
		_reach_dirty = true
		marks_changed.emit()
	return changed

func set_guard_flag(c: Vector2i) -> void:
	var f := nearest_walkable(c, 6)
	if f == NO_CELL:
		toast.emit("Can't rally there: no footing.", 1)
		return
	guard_flag = f
	marks_changed.emit()
	for a in ants:
		if a.job == JobsDef.GUARD:
			brains[a].reset()

## Haul flag: haulers carry brood here at once, and clear loose spoil around it before anything else.
## Every hauler re-plans now, so the player sees the order being carried out straight away.
func set_haul_flag(c: Vector2i) -> void:
	var f := nearest_walkable(c, 6)
	if f == NO_CELL:
		toast.emit("Can't carry there: no footing.", 1)
		return
	haul_flag = f
	marks_changed.emit()
	for a in ants:
		if a.job == JobsDef.HAUL and brains[a].brood_held == null and a.carrying == "":
			brains[a].reset()

## Guard posts around the rally point: a shield wall. The flag's own column first (floor, then up
## the walls / roof), then the columns either side, so guards stand shoulder to shoulder ACROSS the
## tunnel instead of milling about. Each guard keeps the slot of its place in the roster.
func guard_post(a: Ant) -> Vector2i:
	var rally := rally_cell()
	var guards: Array = []
	for o in ants:
		if o.job == JobsDef.GUARD:
			guards.append(o)
	guards.sort_custom(func(x, y): return ant_number(x) < ant_number(y))
	var i := guards.find(a)
	if i < 0:
		return rally
	var key := [rally, guards.size(), world_version, int(time / 3.0)]   # re-check now and then: water moves
	if key != _guard_key:
		_guard_key = key
		_guard_slots = _make_guard_slots(rally, guards.size())
	return _guard_slots[i] if i < _guard_slots.size() else rally

var _guard_key: Array = []
var _guard_slots: Array[Vector2i] = []
var world_version := 0        ## bumped on every tile change (cheap cache key)

func _make_guard_slots(rally: Vector2i, n: int) -> Array[Vector2i]:
	var cands: Array = []
	var seen := {rally: true}
	var q: Array[Vector2i] = [rally]
	var i := 0
	while i < q.size() and i < 200:
		var c := q[i]
		i += 1
		var d := c - rally
		if not is_dangerous(c):
			var floor_bonus := 0.0 if world.is_solid(c + Vector2i.DOWN) else 0.6
			cands.append([absf(d.x) * 2.5 + absf(d.y) + floor_bonus, c])
		for o in N8:
			var nn := c + o
			if not seen.has(nn) and nav.is_walkable(nn) and absi(nn.x - rally.x) <= 4 and absi(nn.y - rally.y) <= 4:
				seen[nn] = true
				q.append(nn)
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var out: Array[Vector2i] = []
	# big ants (visual_scale) don't fit in adjacent cells: skip cells hugging a slot already taken
	var gap := 1 if visual_scale > 1.2 else 0
	for pass_i in 2:
		for e in cands:
			if out.size() >= n:
				break
			var c: Vector2i = e[1]
			if out.has(c):
				continue
			var ok := true
			if pass_i == 0 and gap > 0:
				for o in out:
					if absi(o.x - c.x) <= gap and absi(o.y - c.y) <= gap and (o.x != c.x or absi(o.y - c.y) <= 1):
						ok = false
						break
			if ok:
				out.append(c)
	while out.size() < n:
		out.append(rally)
	return out

## Where haulers lay a brood they carry: beside the haul flag (each brood on its own spot) while the
## flag is dry, else the nearest high dry ground.
func brood_drop(from: Vector2i) -> Vector2i:
	if haul_flag != NO_CELL and water_at(haul_flag) < 0.05:
		var best := NO_CELL
		var bs := INF
		for dy in range(-2, 3):
			for dx in range(-3, 4):
				var c := haul_flag + Vector2i(dx, dy)
				if not nav.is_walkable(c) or water_at(c) >= 0.05:
					continue
				var n := 0
				for b in brood:
					if not b.lost and b.carrier == null and b.cell == c:
						n += 1
				var s := absf(dx) + absf(dy) * 1.5 + n * 2.5 + (0.0 if world.is_solid(c + Vector2i.DOWN) else 2.0)
				if s < bs:
					bs = s
					best = c
		if best != NO_CELL:
			return best
	return brood_shelter(from)

## Brood the haulers should move now: wet brood first (anywhere), then brood not yet at the haul flag.
func brood_to_move(from: Vector2i) -> Dictionary:
	var bd := brood_in_danger(from)
	if not bd.is_empty() or haul_flag == NO_CELL or water_at(haul_flag) >= 0.05:
		return bd
	var best := {}
	var bdist := INF
	for b in brood:
		if b.lost or b.carrier != null or b.claim != null:
			continue
		if Vector2(b.cell - haul_flag).length() <= BROOD_AT_FLAG:
			continue
		var d := Vector2(b.cell - from).length()
		if d < bdist:
			bdist = d
			best = b
	return best

## Brood still to be carried to the haul flag (0 when no flag / no brood).
func brood_pending() -> int:
	if haul_flag == NO_CELL:
		return 0
	var n := 0
	for b in brood:
		if not b.lost and Vector2(b.cell - haul_flag).length() > BROOD_AT_FLAG:
			n += 1
	return n

func rest_cell() -> Vector2i:
	return rest_spot if rest_spot != NO_CELL else depot

## Guards hold the flag; with no flag they stand by the store.
func rally_cell() -> Vector2i:
	return guard_flag if guard_flag != NO_CELL else depot

## Called after a dig upgrade: marked tiles that are now diggable become live orders.
func recheck_rejected() -> void:
	var freed := 0
	for c in rejected.keys():
		if world.can_dig(c, Game.dig_tier):
			rejected.erase(c)
			freed += 1
	_reach_dirty = true
	if freed > 0:
		toast.emit("Stronger mandibles: %d blocked tiles can be dug now." % freed, 2)
		marks_changed.emit()

func _on_tile_changed(c: Vector2i) -> void:
	world_version += 1
	if planner != null and world.is_open(c):
		planner.forget(c)
		if not dig_marks.has(c):
			dig_claims.erase(c)
	if dig_marks.has(c) and world.is_open(c):
		dig_marks.erase(c)
		own_marks.erase(c)
		rejected.erase(c)
		dig_claims.erase(c)
		marks_changed.emit()
	if build_marks.has(c) and world.is_solid(c):
		build_marks.erase(c)
		build_claims.erase(c)
		marks_changed.emit()
	# opening ground can make other marks reachable again
	unreachable.clear()
	_reach_dirty = true
	# reach is kept incrementally while ground only opens (a deep bore is thousands of cells); ground
	# that closes (a seal, a wall) forces a full recompute
	if world.is_open(c):
		_reach_seeds.append(c)
	else:
		_reach_full = true

# ---------------------------------------------------------------- dig claims

## A tile ants should dig: a player mark, or an order the self-running colony gave itself.
func is_dig_order(c: Vector2i) -> bool:
	return dig_marks.has(c) or (planner != null and planner.is_order(c))

func dig_claimers(c: Vector2i) -> int:
	return (dig_claims[c] as Dictionary).size() if dig_claims.has(c) else 0

func claim_dig(c: Vector2i, a: Ant, stand: Vector2i) -> void:
	if not dig_claims.has(c):
		dig_claims[c] = {}
	dig_claims[c][a] = stand

func release_dig(c: Vector2i, a: Ant) -> void:
	if dig_claims.has(c):
		(dig_claims[c] as Dictionary).erase(a)
		if (dig_claims[c] as Dictionary).is_empty():
			dig_claims.erase(c)

func holds_dig(c: Vector2i, a: Ant) -> bool:
	return dig_claims.has(c) and (dig_claims[c] as Dictionary).has(a)

## Cells where other diggers already stand (or are heading) to work.
func _taken_stands() -> Dictionary:
	var out := {}
	for c in dig_claims:
		for a in dig_claims[c]:
			out[dig_claims[c][a]] = true
	return out

# ---------------------------------------------------------------- queries used by brains

## A marked tile is on the frontier when an ant can stand next to it (diagonals included: ants
## can bite a corner).
func is_frontier(c: Vector2i) -> bool:
	for d in N8:
		if nav.is_walkable(c + d):
			return true
	return false

func dig_stand(c: Vector2i, from: Vector2i, taken := {}) -> Vector2i:
	var best := NO_CELL
	var bd := INF
	for d in N8:
		var s := c + d
		if taken.has(s) or not nav.is_walkable(s):
			continue
		var dd := Vector2(s - from).length_squared()
		if d.x != 0 and d.y != 0:
			dd += 6.0     # corners only when the sides are busy
		if d.y == -1 and d.x == 0:
			dd -= 0.5     # standing on top of the tile looks most natural
		if dd < bd:
			bd = dd
			best = s
	return best

## Walkable cells connected to the store (BFS over the nav grid, refreshed at most once a second).
func reach(force := false) -> Dictionary:
	if (_reach_dirty and (force or time - _reach_t > 0.25)) or time - _reach_t > 1.5:
		_recompute_reach()
	return _reach

## Can an ant walk from a to b? Answered from the reach where it can be (ants step in all eight
## directions, as the reach does), so asking costs nothing however long the way is; only ants cut off
## from the store, or ground that changed a moment ago, need a path searched.
func can_reach(a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	var r := reach()
	if not _reach_dirty:
		var ra := r.has(a)
		var rb := r.has(b)
		if ra and rb:
			return true
		if ra or rb:
			return false
	return not nav.find_path(a, b).is_empty()

## Live dig marks the colony cannot get at: not touching any tunnel connected to the store, and not
## joined to such a mark through other marks either. Diggers skip them; the overlay and card flag them.
func stranded() -> Dictionary:
	reach()
	return _stranded

func is_stranded(c: Vector2i) -> bool:
	return stranded().has(c)

var _reach_seeds: Array[Vector2i] = []   ## cells opened since the last reach update
var _reach_full := true                  ## something closed (or first run): walk the whole reach again
var _reach_depot := Vector2i(-1, -1)

func _recompute_reach() -> void:
	_reach_dirty = false
	_reach_t = time
	if not (nav.is_walkable(depot) and world.is_solid(depot + Vector2i.DOWN)):
		depot = _find_depot(Game.nest_cell)   # its floor was dug away, or the cell was filled in
	var seen := {depot: true}
	var q: Array[Vector2i] = [depot]
	if not _reach_full and _reach_depot == depot and _reach.has(depot):
		# incremental: around each opened cell, drop cells that stopped being walkable and grow the
		# reach from any newly walkable cell touching it
		seen = _reach
		q.clear()
		for sc in _reach_seeds:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var n := sc + Vector2i(dx, dy)
					if seen.has(n) and not nav.is_walkable(n) and n != depot:
						seen.erase(n)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var n := sc + Vector2i(dx, dy)
					if seen.has(n) or not nav.is_walkable(n):
						continue
					for d in N8:
						if seen.has(n + d):
							seen[n] = true
							q.append(n)
							break
	_reach_seeds.clear()
	_reach_full = false
	_reach_depot = depot
	_spread(seen, q)
	_reach = seen
	_stranded.clear()
	var ok := {}
	var mq: Array[Vector2i] = []
	for c in dig_marks:
		if rejected.has(c):
			continue
		for d in N8:
			if seen.has(c + d):
				ok[c] = true
				mq.append(c)
				break
	var j := 0
	while j < mq.size():
		var c := mq[j]
		j += 1
		for d in N4:
			var n := c + d
			if dig_marks.has(n) and not ok.has(n) and not rejected.has(n):
				ok[n] = true
				mq.append(n)
	for c in dig_marks:
		if not rejected.has(c) and not ok.has(c):
			_stranded[c] = true
	_settle_flags()

## A flag whose floor was dug away, or whose cell was filled in, moves to the nearest footing ants can get
## to: nobody could stand by it where it was. With none near it is taken down, and the player is told.
func _settle_flags() -> void:
	var guard := guard_flag
	var haul := haul_flag
	if guard != NO_CELL and not nav.is_walkable(guard):
		guard_flag = nearest_walkable(guard, 6, true)
		if guard_flag == NO_CELL:
			toast.emit("The rally flag lost its footing: plant it again", 1)
	if haul != NO_CELL and not nav.is_walkable(haul):
		haul_flag = nearest_walkable(haul, 6, true)
		if haul_flag == NO_CELL:
			toast.emit("The haul flag lost its footing: plant it again", 1)
	if guard_flag != guard or haul_flag != haul:
		marks_changed.emit()

## Adds every walkable cell connected to the cells in q to `seen`.
func _spread(seen: Dictionary, q: Array[Vector2i]) -> void:
	var i := 0
	while i < q.size():
		var c := q[i]
		i += 1
		for d in N8:
			var n := c + d
			if not seen.has(n) and nav.is_walkable(n):
				seen[n] = true
				q.append(n)

## Nearest diggable frontier tile with room for another digger, by path length. {cell, stand} or {}.
func find_dig_target(a: Ant, skip: Dictionary) -> Dictionary:
	var taken := _taken_stands()
	var cands: Array = []
	reach()
	for c in dig_marks:
		if rejected.has(c) or skip.has(c) or dig_claimers(c) >= DIGGERS_PER_TILE or _stranded.has(c):
			continue
		var st := dig_stand(c, a.cell, taken)
		if st == NO_CELL:
			continue
		# an empty tile beats helping on a claimed one; shallow first so shafts open top-down
		var score := Vector2(c - a.cell).length_squared() + dig_claimers(c) * 30.0
		cands.append([score, c, st])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var best := {}
	var bl := INF
	for i in mini(6, cands.size()):
		var c: Vector2i = cands[i][1]
		var st: Vector2i = cands[i][2]
		var p := nav.find_path(a.cell, st)
		if p.is_empty() and a.cell != st:
			skip[c] = time + 3.0
			unreachable[c] = time + 3.0
			continue
		unreachable.erase(c)
		var score: float = p.size() + (c.y - a.cell.y) * 0.15 + dig_claimers(c) * 6.0
		if score < bl:
			bl = score
			best = {"cell": c, "stand": st}
	return best

## Dig work breakdown for the card / bubbles.
func dig_summary() -> Dictionary:
	var s := {"live": 0, "face": 0, "behind": 0, "no_path": 0, "hard": rejected.size(), "working": 0, "stranded": 0}
	var cut := stranded()
	for c in dig_marks:
		if rejected.has(c):
			continue
		s.live += 1
		if cut.has(c):
			s.stranded += 1
			continue
		if dig_claims.has(c):
			s.working += 1
		if float(unreachable.get(c, -1.0)) > time:
			s.no_path += 1
		elif is_frontier(c):
			s.face += 1
		else:
			s.behind += 1
	return s

## Why a digger has nothing to do (shown above it).
func dig_idle_reason() -> Array:
	if dig_marks.is_empty():
		return ["", false]
	var s := dig_summary()
	if s.live == 0:
		return ["too hard!", true]
	if (s.no_path > 0 or s.stranded > 0) and s.face == 0:
		return ["can't reach", true]
	if s.face > 0:
		return ["face full", false]
	return ["", false]

func find_pickup(a: Ant, skip: Dictionary, only_res: Array = [], max_d := INF) -> Dictionary:
	var cands: Array = []
	var need := goal_needs()
	# builders short of material get first pick of loose dirt/clay (it goes straight into the wall
	# instead of on a round trip through the store)
	var save_for_walls := a.job != JobsDef.BUILD and builders_short()
	for it in Game.pickups.items:
		if it.claimed or skip.has(it.cell):
			continue
		if not only_res.is_empty() and not only_res.has(it.res):
			continue
		if save_for_walls and JobsDef.BUILD_MATERIALS.has(it.res):
			continue
		if only_res.is_empty() and it.get("surplus", false):
			continue   # packed into the floor where it lies (_compact): not worth a trip
		if is_dangerous(it.cell):
			continue
		var d2 := Vector2(it.cell - a.cell).length_squared()
		if d2 > max_d * max_d:
			continue
		# spoil by the haul flag is what the player asked for: it goes first
		if haul_flag != NO_CELL and a.job == JobsDef.HAUL and Vector2(it.cell - haul_flag).length() <= HAUL_FLAG_R:
			d2 /= 25.0
		# what the next goal needs is worth a walk four times as long
		if need.has(it.res):
			d2 /= 16.0
		cands.append([d2, it])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(4, cands.size()):
		var it: Dictionary = cands[i][1]
		var acc := nearest_walkable(it.cell, 2)
		if acc == NO_CELL:
			skip[it.cell] = time + 3.0
			continue
		if not can_reach(a.cell, acc):
			skip[it.cell] = time + 3.0
			continue
		return it
	return {}

## Builders have walls to raise and nothing to raise them with (no material in the store or in hand).
func builders_short() -> bool:
	if build_marks.is_empty() or material_stock() > 0:
		return false
	for a in ants:
		if a.job == JobsDef.BUILD and a.carrying == "":
			return true
	return false

## Wall tiles still marked that no dirt/clay is lined up for yet (store + loose + in builders' jaws).
func wall_dirt_short() -> int:
	var have := material_stock() + loose_material()
	for a in ants:
		if a.job == JobsDef.BUILD and JobsDef.BUILD_MATERIALS.has(a.carrying):
			have += a.carry_amount
	return maxi(0, build_marks.size() - have)

func loose_material() -> int:
	var n := 0
	for it in Game.pickups.items:
		if not it.claimed and JobsDef.BUILD_MATERIALS.has(it.res):
			n += 1
	return n

## Loose loads waiting for a hauler. Surplus spoil (packed into the floor instead) is not counted
## unless `all`: it is nobody's job to carry it.
func unclaimed_pickups(all := false) -> int:
	var n := 0
	for it in Game.pickups.items:
		if not it.claimed and (all or not it.get("surplus", false)):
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

## A build site is workable when it touches solid ground (walls grow from existing earth).
func build_supported(c: Vector2i) -> bool:
	for d in N4:
		if world.is_solid(c + d):
			return true
	return false

## Wall marks that touch no earth, nor a wall mark that leads to some: nobody can ever build them.
func loose_walls() -> Dictionary:
	var loose := build_marks.duplicate()
	var q: Array[Vector2i] = []
	q.assign(build_marks.keys().filter(build_supported))
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		if loose.erase(c):
			for d in N4:
				q.append(c + d)
	return loose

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
		if not can_reach(a.cell, st):
			skip[cands[i][1]] = time + 3.0
			continue
		return {"cell": cands[i][1], "stand": st}
	return {}

## The footing nearest to c within r tiles; `in_reach`: only where ants can get to from the store.
func nearest_walkable(c: Vector2i, r: int, in_reach := false) -> Vector2i:
	var known := reach(true) if in_reach else {}
	if nav.is_walkable(c) and (not in_reach or known.has(c)):
		return c
	var best := NO_CELL
	var bd := INF
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var p := c + Vector2i(dx, dy)
			if nav.is_walkable(p) and (not in_reach or known.has(p)):
				var d := Vector2(dx, dy).length_squared() + (0.0 if world.is_solid(p + Vector2i.DOWN) else 0.4)
				if d < bd:
					bd = d
					best = p
	return best

## A parking spot for a waiting ant near `center`: walkable, dry, reachable, and at least one cell
## clear of every other ant's spot, so a waiting crowd fans out over floor, walls and roof instead
## of stacking on one floor row. `floor_only` keeps it on ground (haulers by the store, guards).
func post_near(a: Ant, center: Vector2i, r: int, floor_only: bool) -> Vector2i:
	var taken := {}
	for o in posts:
		if o != a and is_instance_valid(o):
			taken[posts[o]] = true
	var best := NO_CELL
	var bs := INF
	for i in 24:
		var p := center + Vector2i(Game.rng.randi_range(-r, r), Game.rng.randi_range(-r, r))
		if not nav.is_walkable(p) or is_dangerous(p) or _near_build_mark(p):
			continue
		if floor_only and not world.is_solid(p + Vector2i.DOWN):
			continue
		# big (visual_scale) ants need about three cells each to rest side by side without a heap
		var crowd := 0
		var reach := 3 if visual_scale > 1.4 else 1
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				if (dx != 0 or dy != 0) and taken.has(p + Vector2i(dx, dy)):
					crowd += 1
		if taken.has(p):
			crowd += 4
		var sc := crowd * 10.0 + Vector2(p - center).length() * 0.3 + Game.rng.randf()
		if not floor_only and a.job == JobsDef.IDLE and world.is_solid(p + Vector2i.DOWN) and world.is_open(p + Vector2i.UP):
			sc += 4.0   # resting ants keep off the floor (the road everyone walks) and hang on walls/roof
		if sc < bs and can_reach(a.cell, p):
			bs = sc
			best = p
			if crowd == 0:
				break
	if best != NO_CELL:
		posts[a] = best
	return best

## Waiting ants keep two cells clear of planned walls (or they block the builder, or end up shut in
## on the wrong side of the wall).
func _near_build_mark(p: Vector2i) -> bool:
	for c in build_marks:
		if absi(c.x - p.x) <= 2 and absi(c.y - p.y) <= 2:
			return true
	return false

func clear_post(a: Ant) -> void:
	posts.erase(a)

# ---------------------------------------------------------------- brood rescue

## Brood that is getting wet and nobody is fetching yet (nearest to `from`), or {}.
func brood_in_danger(from: Vector2i) -> Dictionary:
	var best := {}
	var bd := INF
	for b in brood:
		if b.lost or b.carrier != null or b.claim != null:
			continue
		# water on the floor anywhere near it means it is coming: move it before it is soaked
		var wet := 0.0
		for dx in range(-3, 4):
			wet = maxf(wet, water_at(b.cell + Vector2i(dx, 0)))
		if wet < 0.05:
			continue
		var d := Vector2(b.cell - from).length()
		if d < bd:
			bd = d
			best = b
	return best

## Highest dry spot within reach where brood can be laid (ground preferred, a dry wall will do),
## away from any raider. Returns NO_CELL if there is nowhere dry.
func brood_shelter(from: Vector2i) -> Vector2i:
	var seen := {from: true}
	var q: Array[Vector2i] = [from]
	var best := NO_CELL
	var bs := INF
	var i := 0
	var rd := raider_near(from, 40.0)
	while i < q.size() and i < 900:
		var c := q[i]
		i += 1
		var dry := water_at(c) < 0.02 and water_at(c + Vector2i.DOWN) < 0.05 and water_at(c + Vector2i.LEFT) < 0.05 \
			and water_at(c + Vector2i.RIGHT) < 0.05
		# a few rows above the water is enough: nearest such spot wins, so trips stay short
		if dry and c.y >= world.surface_y and c.y <= from.y - 3 and (rd == null or Vector2(c - rd.cell).length() > 6.0):
			var taken := false
			for b in brood:
				if not b.lost and b.carrier == null and b.cell == c and b.moved:
					taken = true
			var s := float(i) * 0.1 + float(c.y) * 0.5 + (6.0 if taken else 0.0)
			if s < bs:
				bs = s
				best = c
		for d in N8:
			var n := c + d
			if not seen.has(n) and nav.is_walkable(n):
				seen[n] = true
				q.append(n)
	return best

func random_walkable_near(c: Vector2i, r: int, from: Vector2i) -> Vector2i:
	for i in 14:
		var p := c + Vector2i(Game.rng.randi_range(-r, r), Game.rng.randi_range(-r, r))
		if nav.is_walkable(p) and world.is_solid(p + Vector2i.DOWN) and not is_dangerous(p) \
				and can_reach(from, p):
			return p
	return NO_CELL

## Where a hauler drops a load of `res`: the resource's own heap when the Economy piece is in the
## scene, else the depot.
func drop_cell(res: String, from := NO_CELL) -> Vector2i:
	if from != NO_CELL and _use_stash(from):
		return stash
	if use_economy and Economy.instance != null and Economy.instance.storage != null:
		var c := nearest_walkable(Economy.drop_cell_for(res), 2)
		if c != NO_CELL:
			return c
	return depot

## Economy hook: every delivery goes through here.
func deposit(a: Ant, res: String, amount: int) -> void:
	if stash != NO_CELL and Vector2(a.cell - stash).length() <= 2.5:
		Economy.deposit_stash(a, res, amount, stash)   # credited at once: the stash lifts it home
		return
	if use_economy and Economy.instance != null and Economy.instance.fx != null:
		Economy.deposit(a, res, amount)   # heap + HUD juice; credited when the load lands
		return
	Game.add_res(res, amount)
	Game.emit_event("deposit", {"ant": a, "res": res, "amount": amount, "cell": depot})
	floater.emit("+%d %s" % [amount, res], WorldData.cell_to_pos(depot) + Vector2(0, -12), JobsDef.res_color(res).lightened(0.2), null)

## The floor cell nearest the nest; where a wall splits the nest, on the side with the most ants.
func _find_depot(nest: Vector2i) -> Vector2i:
	var best := nest
	var bd := INF
	var most := 0
	var crowd := {}   # cell -> ants on its side
	for dy in range(-2, 8):
		for dx in range(-6, 7):
			var p := nest + Vector2i(dx, dy)
			if nav.is_walkable(p) and world.is_solid(p + Vector2i.DOWN):
				if not crowd.has(p):
					var side := {p: true}
					var q: Array[Vector2i] = [p]
					_spread(side, q)
					var n := 0
					for a in ants:
						n += int(side.has(a.cell))
					for c in side:
						crowd[c] = n
				var d := Vector2(dx, dy).length_squared()
				if crowd[p] > most or (crowd[p] == most and d < bd):
					most = crowd[p]
					bd = d
					best = p
	return best

# ---------------------------------------------------------------- deep depot (stash) + stale marks

## A hauler at `from` drops at the stash rather than the nest when the stash is the nearer of the two
## (the stash lifts everything home, so the nearer drop is always the better one).
func _use_stash(from: Vector2i) -> bool:
	return stash != NO_CELL and _reach.has(stash) and absi(from.y - stash.y) < absi(from.y - depot.y)

## Where haulers with nothing to carry wait: by the stash near the dig front once there is one.
func haul_post() -> Vector2i:
	return stash if stash != NO_CELL and _reach.has(stash) else depot

## Keep the stash a few rows above the deepest tunnel once the front is deep; move it down as the
## front goes on. EconStash draws it (and Economy credits what lands on it).
func _place_stash() -> void:
	var r := reach()
	var deep := depot
	for c: Vector2i in r:
		if c.y > deep.y:
			deep = c
	var old := stash
	if deep.y - depot.y < STASH_MIN:
		stash = NO_CELL
	elif stash == NO_CELL or not r.has(stash) or deep.y - stash.y > STASH_MOVE or is_dangerous(stash):
		var want := Vector2(deep.x, deep.y - STASH_BACK)
		var best := NO_CELL
		var bd := INF
		for c: Vector2i in r:
			# nearest dry floor to the spot (water pooling at the front pushes it up a little)
			var d := Vector2(c).distance_squared_to(want) + (0.0 if c.y <= want.y else 40.0)
			if d < bd and world.is_solid(c + Vector2i.DOWN) and not is_dangerous(c):
				bd = d
				best = c
		if best != NO_CELL and (stash == NO_CELL or best.y > stash.y or not r.has(stash) or is_dangerous(stash)):
			stash = best
	if stash != old:
		EconStash.cell = stash
		if stash != NO_CELL:
			Game.emit_event("stash_moved", {"cell": stash, "first": old == NO_CELL})

## Marks no tunnel leads to (or that no path reaches), and walls in mid-air, clear themselves after
## STRANDED_TTL seconds, so the Dig card never sits on a red "n unreachable" the player cannot do anything about.
func _expire_stranded() -> void:
	if int(time * 2.0) == int((time - get_physics_process_delta_time()) * 2.0):
		return   # twice a second is plenty
	var cut := stranded()
	var gone: Array[Vector2i] = []
	for c in dig_marks:
		var bad := cut.has(c) or float(unreachable.get(c, -1.0)) > time - 4.0   # (a failed path counts a while)
		if not bad or rejected.has(c):
			_stranded_since.erase(c)
			continue
		var t0: float = _stranded_since.get(c, time)
		_stranded_since[c] = t0
		if time - t0 > STRANDED_TTL:
			gone.append(c)
	for c in gone:
		_stranded_since.erase(c)
		clear_marks(c)
	var since := {}
	for c: Vector2i in loose_walls():
		since[c] = _loose_since.get(c, time)
		if time - float(since[c]) > STRANDED_TTL:
			build_marks.erase(c)   # (not clear_marks: a flag beside it stays)
			marks_changed.emit()
	_loose_since = since
