class_name AntColony
extends Node2D
## Holds, ticks and renders a colony of ColonyAnts. Drop it into any scene at the origin once
## Game.setup_world() has run; it finds the world through Game.world / Game.nav.
##  - spawn(caste, cell) -> ColonyAnt  (ants are children; the core Ant API drives them)
##  - ants are drawn side-on in two MultiMesh draw calls (AntRenderer): ants further from the glass
##    (passing behind another ant, the queen or the brood pile) go in `renderer_back`, BEHIND the nest
##    props; everyone else in `renderer`, the queen first. They also stamp pheromone trails.
##  - ants whose job is "idle" get ambient life (AntLife) when `ambient` is true
##  - a crowd pass keeps ants from stacking: queues with personal space, lanes, head-on meetings
##    (stop, antennate, then the yielder sidesteps into depth and they pass), surface stick (see
##    _crowd / _project). Nobody ever walks over anybody.
##  - props.reserved rects (queen's body, brood pile) are obstacles: ants crossing them walk behind
##  - claim()/pick() reserve destination cells so resting ants spread out instead of heaping
##  - recruit_food(cell) sends the nearest idle foragers rushing to fresh food
##  - `-- --crowd-metric` prints overlap / float / climb / still stats (CrowdMetric)

signal ant_spawned(ant: ColonyAnt)
signal ant_event(ant: ColonyAnt, kind: String)

var ants: Array[ColonyAnt] = []
var ambient := true
var trails := true
var greet_chance := 0.4
var ambient_digging := false       ## idle diggers really dig at the "dig" site (demo/showcase)
var sites := {}                    ## name -> Array[Vector2i] of walkable cells
var floor_sites := {}              ## name -> subset standing on a floor
var midden_cell := Vector2i(-1, -1)
## Background nest-life ants (NestLife, not on any roster). -1 = automatic: 16 when this colony runs
## inside the real game (the project's main scene), none in demos. Set >= 0 before _ready to force.
var nest_life_count := -1
var nest_life: NestLife
var crew: FrontCrew                ## dig-front crew (start_crew): ants that follow the player's bore

var renderer: AntRenderer
var renderer_back: AntRenderer
var pheromones: PheromoneField
var props: NestProps
var life: AntLife
var _t := 0.0
var _frame := 0
var _ground: WorldData = null
var _buckets := {}
var _met := {}                     ## "id:id" -> time a pair last resolved a head-on meeting
var _claims := {}                  ## cell -> ColonyAnt that is heading to / resting on it
var _metric: CrowdMetric           ## dev aid: `-- --crowd-metric` prints overlap / float stats

func _ready() -> void:
	pheromones = PheromoneField.new()
	pheromones.name = "Pheromones"
	add_child(pheromones)
	if Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	var glow := Node2D.new()
	glow.name = "CourtGlow"
	add_child(glow)
	renderer_back = AntRenderer.new()
	renderer_back.name = "AntRendererBack"
	add_child(renderer_back)
	props = NestProps.new()
	props.name = "Props"
	add_child(props)
	glow.draw.connect(func(): props.draw_glow(glow))
	props.glow_layer = glow
	renderer = AntRenderer.new()
	renderer.name = "AntRenderer"
	add_child(renderer)
	life = AntLife.new(self)
	if OS.get_cmdline_user_args().has("--crowd-metric"):
		_metric = CrowdMetric.new(self)
	_start_nest_life.call_deferred()

func _start_nest_life() -> void:
	var n := nest_life_count
	if n < 0:
		var cs := get_tree().current_scene
		var main_path := str(ProjectSettings.get_setting("application/run/main_scene", ""))
		n = 16 if cs != null and main_path != "" and cs.scene_file_path == main_path else 0
	if n <= 0 or Game.world == null or Game.nav == null:
		return
	# match the roster's on-screen scale (e.g. JobsSystem.visual_scale)
	var k := 0.0
	var m := 0
	for a in ants:
		if not a.background and a.caste != "queen":
			k += a.size / AntCastes.SIZE[a.caste_index]
			m += 1
	nest_life = NestLife.new(self)
	nest_life.populate(n, k / m if m > 0 else 1.0)

## Readability against busy terrain, 0..1: a soft dark pool behind every ant and a stronger rim.
func set_contrast(k: float) -> void:
	for r: AntRenderer in [renderer, renderer_back]:
		var m := r.material as ShaderMaterial
		m.set_shader_parameter("halo", k)
		m.set_shader_parameter("rim_boost", k * 0.8)

var draw_scale := 1.0              ## drawn size multiplier for every ant (deep down: bigger, see set_lantern)

## Deep, dark rock 0..1: ants carry a faint bioluminescent lantern (a cool light pool and rim) and
## are drawn up to 25% larger, so a busy dig front reads at phone size in near-black rock.
func set_lantern(k: float) -> void:
	draw_scale = 1.0 + 0.25 * k
	for r: AntRenderer in [renderer, renderer_back]:
		(r.material as ShaderMaterial).set_shader_parameter("lantern", k)

## Start the dig-front crew (FrontCrew): `count` ants that follow `front` (set crew.front as it moves).
func start_crew(count: int, front: Vector2i, fallback: Vector2i) -> FrontCrew:
	if crew != null:
		return crew
	var k := 0.0
	var m := 0
	for a in ants:
		if not a.background and a.caste != "queen":
			k += a.size / AntCastes.SIZE[a.caste_index]
			m += 1
	crew = FrontCrew.new(self)
	crew.front = front
	crew.populate(count, k / m if m > 0 else 1.0, fallback)
	return crew

func spawn(caste: String, c: Vector2i, role := "") -> ColonyAnt:
	var a := ColonyAnt.new()
	a.caste = caste
	a.managed = true
	add_child(a)
	a.set_process(false)   # after add_child: _ready would re-enable it
	a.place(c)
	a.role = role if role != "" else AntLife.default_role(caste)
	if not is_claimed(c):
		claim(a, c)
	ants.append(a)
	renderer.ensure_capacity(ants.size())
	renderer_back.ensure_capacity(ants.size())
	a.tree_exiting.connect(func():
		ants.erase(a)
		release_court_spot(a)
		claim(a, Vector2i(-1, -1)))
	ant_spawned.emit(a)
	return a

## Register a named group of cells (only walkable ones are kept).
func add_site(site: String, cells: Array) -> void:
	var w: Array[Vector2i] = []
	var f: Array[Vector2i] = []
	for c: Vector2i in cells:
		if Game.nav.is_walkable(c):
			w.append(c)
			if Game.world.is_solid(c + Vector2i(0, 1)):
				f.append(c)
	sites[site] = w
	floor_sites[site] = f

## Add freshly opened cells around c to a site, keeping only the newest `keep` cells.
func extend_site(site: String, c: Vector2i, keep: int) -> void:
	var w: Array = sites.get(site, [])
	var f: Array = floor_sites.get(site, [])
	for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var n: Vector2i = c + d
		if Game.nav.is_walkable(n) and not w.has(n):
			w.append(n)
			if Game.world.is_solid(n + Vector2i(0, 1)):
				f.append(n)
	while w.size() > keep:
		w.remove_at(0)
	while f.size() > keep:
		f.remove_at(0)
	sites[site] = w
	floor_sites[site] = f

## Send up to `count` nearby idle diggers/workers to dig out solid tile `target`. Returns how many went.
func request_dig(target: Vector2i, count := 3) -> int:
	var cands: Array = []
	for a in ants:
		if a.job != "idle" or a.errand == "dig_at" or a.caste == "queen" or a.caste == "nurse":
			continue
		var pri := 0.0 if a.role == "digger" else 30.0
		cands.append([Vector2(a.cell - target).length() + pri, a])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var sent := 0
	for e in cands:
		if sent >= count:
			break
		var a: ColonyAnt = e[1]
		var stand := Game.nav.stand_cell_for(target, a.cell)
		if stand.x < 0:
			return 0
		a.carrying = "" if a.role == "digger" else a.carrying
		a.dwell = 0.0
		a.errand = "dig_at"
		a.errand_cell = target
		a.look = Vector2.ZERO
		if a.go_to(stand, Game.nav):
			sent += 1
		else:
			a.errand = ""
	return sent

## A random cell of a site. Cells another ambient ant has claimed as its destination (or is resting
## on) are skipped when possible, so ants spread over a chamber instead of heaping on one spot.
## Fresh food found: the nearest idle, empty-handed foragers / commuters drop what they are doing and
## rush to it (spread over its feeding spots). Returns how many were recruited.
func recruit_food(src: Vector2i, count := 8) -> int:
	var cands: Array = []
	for a in ants:
		if a.job != "idle" or a.carrying != "" or a.caste == "queen" or a.court_spot >= 0 \
				or not (a.role == "forager" or a.role == "commuter" or a.role == "scout" or a.role == "guard"):
			continue
		var d := Vector2(a.cell - src).length()
		if d < 45.0:
			cands.append([d, a])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var sent := 0
	for e in cands:
		if sent >= count:
			break
		var a: ColonyAnt = e[1]
		var t := Vector2i(-1, -1)
		for o in [0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5]:
			var c := src + Vector2i(o, 0)
			if Game.nav.is_walkable(c) and not is_claimed(c, a):
				t = c
				break
		if t.x < 0:
			break   # every feeding spot is spoken for
		if a.go_to(t, Game.nav):
			a.role = "forager"
			a.errand = "food"
			a.errand_cell = src
			a.dwell = 0.0
			a.look = Vector2.ZERO
			a.pause_t = 0.0
			a.dwell = 0.0
			a.rush_t = 9.0   # dash there and back: the first loads come home within seconds
			claim(a, t)
			sent += 1
	return sent

## The queen's court: resting spots AROUND her (never on her). One attendant antennates her face, one
## grooms her gaster tip, a few stand along her flank on the far side of her body (drawn behind
## her). Each spot: {"pos": Vector2, "face": Vector2 (toward her), "ant": ColonyAnt or null}.
var court_spots: Array[Dictionary] = []

func setup_court(q: ColonyAnt) -> void:
	court_spots.clear()
	var fwd := Vector2.from_angle(q.body_rot)
	fwd = Vector2(signf(fwd.x) if fwd.x != 0.0 else 1.0, 0.0)
	var s := q.size
	var at := func(off: float, back := false) -> void:
		var p := q.line_pos + fwd * off
		var face := Vector2(signf((q.line_pos - fwd * 1.5 * s - p).x), 0.0)
		court_spots.append({"pos": p, "face": face if face.x != 0.0 else fwd, "ant": null, "back": back})
	at.call(6.6 * s + 6.0)          # face to face at her head
	at.call(-10.2 * s - 15.0)       # behind her gaster tip, beyond the fresh eggs
	# a second rank on each side, a body length out, waiting their turn (never under or on her)
	at.call(6.6 * s + 26.0)
	at.call(-10.2 * s - 35.0)

func take_court_spot(a: ColonyAnt) -> int:
	release_court_spot(a)
	var free: Array[int] = []
	for i in court_spots.size():
		var o = court_spots[i].ant
		if o == null or not is_instance_valid(o) or o.court_spot != i:
			free.append(i)
	if free.is_empty():
		return -1
	# fill the spots touching her first
	var i: int = free[0] if randf() < 0.7 else free[randi() % free.size()]
	court_spots[i].ant = a
	a.court_spot = i
	return i

func release_court_spot(a: ColonyAnt) -> void:
	if a.court_spot >= 0 and a.court_spot < court_spots.size() and court_spots[a.court_spot].ant == a:
		court_spots[a.court_spot].ant = null
	a.court_spot = -1

## Lay an established scent trail along the nav route between two cells (as if `passes` foragers had
## already walked it), so a colony starts with its highways instead of a blank floor.
func lay_route(from: Vector2i, to: Vector2i, food: bool, passes := 3.0) -> void:
	if Game.nav == null or not pheromones.is_ready():
		return
	# walk a stand-in ant along the route so the scent follows the same lanes and surfaces real
	# foragers take (it is never added to the tree)
	var g := ColonyAnt.new()
	g.caste = "worker"
	g.place(from)
	if g.go_to(to, Game.nav) and g._pts.size() > 1:
		var prev := Vector2.INF
		for i in g._pts.size() - 1:
			for k in 4:
				var t := k / 4.0
				var gr: Vector2 = g._grips[i].slerp(g._grips[i + 1], t) if g._grips[i].dot(g._grips[i + 1]) > -0.9 else g._grips[i]
				var p := g._spline(i, t) + gr * ColonyAnt.FOOT_DEPTH * g.size * 0.85
				if prev != Vector2.INF:
					var n := maxi(int(prev.distance_to(p) / 2.0), 1)
					for m in n:
						pheromones.queue_stamp(prev.lerp(p, float(m) / n), food, passes)
				prev = p
	g.free()

func pick(site: String, floor_only := false) -> Vector2i:
	var arr: Array = floor_sites.get(site, []) if floor_only else sites.get(site, [])
	if arr.is_empty():
		arr = sites.get(site, [])
	if arr.is_empty():
		return Vector2i(-1, -1)
	var c: Vector2i = arr[randi() % arr.size()]
	for attempt in 10:
		if not is_claimed(c):
			return c
		c = arr[randi() % arr.size()]
	return c

## Reserve cell c for ant a (releases a's previous claim). Pass (-1, -1) to just release.
func claim(a: ColonyAnt, c: Vector2i) -> void:
	if _claims.get(a.claim_cell) == a:
		_claims.erase(a.claim_cell)
	a.claim_cell = c
	if c.x >= 0:
		_claims[c] = a

func is_claimed(c: Vector2i, by: ColonyAnt = null) -> bool:
	var o = _claims.get(c)
	return o != null and o != by and is_instance_valid(o)

func nearest_food(from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for c: Vector2i in props.food_sources:
		# a little randomness so foragers spread over several sources
		var d := Vector2(c - from).length() * randf_range(0.7, 1.3)
		if d < bd:
			bd = d
			best = c
	return best

## Ticked on the fixed physics step: motion per frame is deterministic and never slows down into
## slow-motion when rendering hiccups (a capped variable dt did exactly that on slow GPUs).
func _physics_process(dt: float) -> void:
	_t += dt
	_frame += 1
	if _ground != Game.world:
		_ground = Game.world
		_ground.tile_changed.connect(func(_c: Vector2i) -> void: ColonyAnt.ground_rev += 1)
	if _frame % 30 == 0:
		ColonyAnt.ground_rev += 1   # (rooms carved in one go do not report every tile)
	var n := ants.size()
	renderer.ensure_capacity(n)
	renderer_back.ensure_capacity(n)
	if not pheromones.is_ready() and Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	var trail_on := trails and pheromones.is_ready()
	if trail_on:
		pheromones.begin(n)
	var view := (get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()).grow(48.0)
	var shown := is_visible_in_tree()
	for a in ants:
		a.seen = shown and view.has_point(a.position)
	_crowd()
	var zones: Array[Rect2] = props.reserved.duplicate()
	for q in ants:
		if q.caste == "queen":
			# the queen's body is an obstacle: anyone crossing her spot walks behind her
			var c := q.line_pos - Vector2.from_angle(q.body_rot) * 1.6 * q.size
			zones.append(Rect2(c - Vector2(8.0, 4.5) * q.size, Vector2(16.0, 9.0) * q.size))
	for a in ants:
		a.zone_back = false
		if a.court_spot >= 0 and not a.moving and court_spots[a.court_spot].back:
			a.zone_back = true
		elif a.caste != "queen" and not zones.is_empty():
			for r in zones:
				if r.has_point(a.position):
					a.zone_back = true
					break
		a.tick(dt, _t)
		if ambient and a.job == "idle":
			life.update(a, dt)
		elif a.background and nest_life != null:
			nest_life.update(a, dt)
		elif crew != null and a.job == FrontCrew.JOB:
			crew.update(a, dt)
	if nest_life != null:
		nest_life.step(dt)
	if crew != null:
		crew.step(dt)
	_project()
	# back layer (behind the props): ants deeper in the nest's thickness. Front layer: queen first,
	# then everyone else, so a worker beside her is never hidden under her
	var bb := renderer_back.buf
	var fb := renderer.buf
	var kb := 0
	var kf := 0
	for pass_i in 2:
		for a in ants:
			if not a.seen:
				continue
			if a.far > 0.5:
				if pass_i == 0:
					_write(bb, kb * AntRenderer.FLOATS, a)
					kb += 1
				continue
			if (a.caste == "queen") != (pass_i == 0):
				continue
			_write(fb, kf * AntRenderer.FLOATS, a)
			kf += 1
	renderer_back.buf = bb
	renderer_back.commit(kb)
	renderer.buf = fb
	renderer.commit(kf)
	if trail_on:
		for a in ants:
			if a.cur_speed > 0.0:
				_lay_trail(a)
		pheromones.commit()
	if _metric != null:
		_metric.step()

## Side-view instance: local +x = heading (foreshortened during a turn-round flip), local +y = toward
## the surface the ant stands on. An ant further back sits a little higher (further away on the
## floor), a touch smaller and hazier.
func _write(buf: PackedFloat32Array, o: int, a: ColonyAnt) -> void:
	var r := a.draw_rot()
	var sc := a.size * (1.0 - 0.12 * a.far) * draw_scale
	var fx := Vector2.from_angle(r) * sc * a.flip_scale
	var dy := a.down_axis(r) * sc
	var p := a.position + a.up * (4.5 * a.far)
	buf[o] = fx.x
	buf[o + 1] = dy.x
	buf[o + 2] = 0.0
	buf[o + 3] = p.x
	buf[o + 4] = fx.y
	buf[o + 5] = dy.y
	buf[o + 6] = 0.0
	buf[o + 7] = p.y
	var dim := 1.0 - 0.26 * a.far
	buf[o + 8] = a.tint.r * dim
	buf[o + 9] = a.tint.g * dim
	buf[o + 10] = a.tint.b * dim
	buf[o + 11] = a.far
	var cu := a.shader_custom()
	buf[o + 12] = cu.r
	buf[o + 13] = cu.g
	buf[o + 14] = cu.b
	buf[o + 15] = cu.a

## Real ants mark routes that matter: laden foragers lay a strong food trail on the way home,
## outbound foragers/scouts a lighter one. Marks are dropped every 2 px of travel (overlapping into a continuous scent
## line), so the trail's density literally counts the traffic: busy routes become solid highways.
func _lay_trail(a: ColonyAnt) -> void:
	a.trail_acc += a.cur_speed / 60.0
	if a.trail_acc < 1.6:
		return
	a.trail_acc = 0.0
	if a.role == "nurse" or a.caste == "queen":
		return   # nest chores leave no recruitment trail
	var laden := a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay" and a.carrying != "egg"
	# the scent is dragged from the gaster tip along the ground: a thin line right under the feet
	var p := a.position - Vector2.from_angle(a.body_rot) * 3.0 * a.size - a.up * ColonyAnt.FOOT_DEPTH * a.size * 0.7
	if laden:
		pheromones.deposit(p, true, 1.0 if a.rush_t > 0.0 else 0.8)
	elif a.rush_t > 0.0:
		pheromones.deposit(p, true, 0.55)   # recruits mark the way to the new food as they run
	elif a.role == "forager" or a.role == "scout":
		pheromones.deposit(p, false, 0.4)

const CROWD_CELL := 20.0
const QUEUE_ERRANDS := ["walk", "attend", "feed", "store", "midden"]

func _hash(use_line: bool) -> void:
	_buckets.clear()
	for i in ants.size():
		var a := ants[i]
		var k := Vector2i(((a.line_pos if use_line else a.position) / CROWD_CELL).floor())
		if _buckets.has(k):
			_buckets[k].append(i)
		else:
			_buckets[k] = [i]

## Encounter pass (before moving). Lanes (ColonyAnt._lane_shift) put opposing streams on opposite
## walls, so most ants never meet. When they do:
##  - same way, same surface: the follower keeps a body-length gap (a file, not a pile)
##  - head-on on the same surface: stop head to head + antenna drum, then the yielder sidesteps (depth)
##  - catching up with a parked ant: an ambient ant that is nearly there just stops short (queues);
##    otherwise it waits a moment, then slips past the resting nestmate on its far side
## Parked ants spread out along their floor.
func _crowd() -> void:
	_hash(false)
	for a in ants:
		if a.moving:
			a.sep_target = Vector2.ZERO
		elif a.rest_offset != Vector2.ZERO:
			a.sep_target = a.rest_offset
		else:
			a.sep_target = a.up.orthogonal() * a.home_slide()
		a.dodge = Vector2.ZERO
		a.block = 1.0
		a.crowded = false
		a.wait_t = a.wait_t + 1.0 / 60.0 if a.waiting else 0.0
		a.waiting = false
		a.jam_t = a.jam_t + 1.0 / 60.0 if (a.moving and a.cur_speed < 3.0 and a.greet_t <= 0.0 and a.pause_t <= 0.0) else 0.0
		# a sidestep into depth ends as soon as the ant passed is behind us
		var mw := a.meet_with
		if a.far_t > 0.0 and mw != null and is_instance_valid(mw) and a.greet_t <= 0.0 \
				and (mw.position - a.position).dot(Vector2.from_angle(a.body_rot)) < -16.0 * a.size:
			a.far_t = minf(a.far_t, 0.1)
	var n := ants.size()
	for i in n:
		var a := ants[i]
		var k := Vector2i((a.position / CROWD_CELL).floor())
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var b_list = _buckets.get(k + Vector2i(dx, dy))
				if b_list == null:
					continue
				for j: int in b_list:
					if j == i:
						continue
					var b := ants[j]
					if a.zone_back and b.zone_back:
						continue   # both behind the queen / brood: hidden, they simply slip past
					if a.position.distance_squared_to(b.position) < 400.0:
						a.crowded = true
					if a.moving and b.moving:
						if j > i:
							_meet(a, b)
					elif a.moving:
						_meet_parked(a, b)
	for a in ants:
		a.sep_target = a.sep_target.limit_length(16.0)

func _meet(a: ColonyAnt, b: ColonyAnt) -> void:
	if (a.far > 0.05 or a.far_t > 0.0) != (b.far > 0.05 or b.far_t > 0.0):
		return
	var d := b.position - a.position
	var dist := d.length()
	var s := (a.size + b.size) * 0.5
	if dist > 24.0 * s:
		return
	var ta := Vector2.from_angle(a.body_rot)
	var tb := Vector2.from_angle(b.body_rot)
	var cosab := ta.dot(tb)
	if cosab > -0.3:
		# not oncoming: whoever has the other in front of it (even round a bend) keeps a body-length
		# gap, so a lane is a file of separate ants, never a pile
		# only ONE of the pair may wait for the other (crossing paths would otherwise lock both)
		var ra := d.dot(ta) / maxf(dist, 0.01)
		var rb := -d.dot(tb) / maxf(dist, 0.01)
		if ra >= rb:
			_follow(a, b, d, dist, s)
		else:
			_follow(b, a, -d, dist, s)
		return
	if cosab < -0.3 and d.dot(ta) > 0.0 and d.dot(tb) < 0.0 and a.meet_with != b and b.meet_with != a and a.up.dot(b.up) > 0.7:
		var lat := absf(d.dot(ta.orthogonal()))
		if dist < 19.0 * s and lat < 6.0 * s:
			_give_way(a, b)

const FOLLOW_GAP := 21.0           ## centre-to-centre gap in a file (x size): ~ a body length of air

func _follow(f: ColonyAnt, lead: ColonyAnt, d: Vector2, dist: float, s: float) -> void:
	var tf := Vector2.from_angle(f.body_rot)
	var dl := lead.line_pos - f.line_pos
	var on_line := dl.dot(tf) > 0.0 and absf(dl.dot(tf.orthogonal())) < 6.0 * s
	var on_body := d.dot(tf) > 0.0 and absf(d.dot(tf.orthogonal())) < 6.0 * s
	if not on_line and not on_body:
		return
	# whichever is closer: the contact lines (where they walk) or the drawn, crowd-pushed bodies
	var gap := minf(dl.length() if on_line else INF, dist if on_body else INF)
	var k := clampf((gap - FOLLOW_GAP * s) / (5.0 * s), 0.0, 1.0)
	if k < 0.05 and f.jam_t > 1.4 and f.caste != "queen":
		# held up for too long (a knot at a junction): step aside into depth and slip past
		f.meet_with = lead
		f.far_t = 1.2
		f.jam_t = 0.0
		return
	f.block = minf(f.block, k)

## A walker closing in on a resting ant that lies in its way.
func _meet_parked(a: ColonyAnt, b: ColonyAnt) -> void:
	if a.far_t > 0.0 or b.far > 0.05:
		return
	if a.caste == "queen" or a.meet_with == b:
		return
	var d := b.position - a.position
	var ta := Vector2.from_angle(a.body_rot)
	var ahead := d.dot(ta)
	var s := (a.size + b.size) * 0.5
	if ahead <= 0.0 or ahead > FOLLOW_GAP * s or absf(d.dot(ta.orthogonal())) > 5.0 * s or a.up.dot(b.up) < 0.7:
		return
	if ambient and a.job == "idle" and a.path.size() <= 2 and a.errand in QUEUE_ERRANDS:
		# nearly there and the spot is taken: queue up right here instead of piling onto it
		a.stop()
		return
	# wait a moment for the resting ant to move on (most rest < 1 s); then antennate it and sidestep
	# past it in depth (never over it)
	if a.wait_t < 0.9:
		a.block = minf(a.block, clampf((ahead - (FOLLOW_GAP - 3.0) * s) / (4.0 * s), 0.0, 1.0))
		a.waiting = true
		return
	a.meet_with = b
	a.far_t = 1.3

## Two ants about to collide head-on on the same surface: they stop head to head and drum antennae,
## then the yielding one (unladen / smaller) sidesteps into depth and they pass.
func _give_way(a: ColonyAnt, b: ColonyAnt) -> void:
	# each pair resolves one meeting at a time (in a knot of several ants partners change every frame)
	var ia := a.get_instance_id()
	var ib := b.get_instance_id()
	var key := "%d:%d" % [mini(ia, ib), maxi(ia, ib)]
	if _t - float(_met.get(key, -9.0)) < 0.9:
		return
	_met[key] = _t
	if _met.size() > 4000:
		_met.clear()
	a.meet_with = b
	b.meet_with = a
	var pause := 0.08
	if a.greet_cd <= 0.0 and b.greet_cd <= 0.0 and randf() < maxf(greet_chance, 0.35):
		pause = randf_range(0.35, 0.6)
		a.greet_t = pause
		b.greet_t = pause
		a.greet_cd = randf_range(2.5, 6.0)
		b.greet_cd = randf_range(2.5, 6.0)
	var y := a
	var o := b
	if _right_of_way(a) > _right_of_way(b) or (_right_of_way(a) == _right_of_way(b) and a.size > b.size):
		y = b
		o = a
	if y.caste == "queen":
		var t := y
		y = o
		o = t
	a.greet_t = maxf(a.greet_t, pause)
	b.greet_t = maxf(b.greet_t, pause)
	if o.far_t > 0.0 or o.far > 0.5:
		# the other one is already back there: the yielder stays at the glass
		y.far_t = 0.0
		o.far_t = maxf(o.far_t, pause + 1.2)
	else:
		y.far_t = pause + 1.2

## Standing on the open surface (ground below, sky above): ants can pass side by side in depth.
func _open_ground(a: ColonyAnt) -> bool:
	var c := WorldData.pos_to_cell(a.line_pos)
	return c.y < Game.world.surface_y and Game.world.is_open(c + Vector2i(0, -1)) and a.up.y < -0.5

func _right_of_way(a: ColonyAnt) -> int:
	if a.caste == "queen":
		return 3
	if a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay":
		return 2   # laden foragers keep their line; the empty ones yield
	return 1 if a.carrying != "" else 0

## Hard non-overlap: bodies are three circles (gaster, thorax, head). Every overlapping pair is
## pushed apart ALONG the surface each ant stands on (never off it into the open tunnel; parked ants
## give way more than walkers; the queen never moves). Then every ant is kept out of the rock and
## within a few px of it: feet always on a floor, wall or ceiling, never hanging in mid-air.
func _project() -> void:
	var n := ants.size()
	# bodies are pushed apart every second frame; `push` carries that over the frame between
	if n >= 2 and _frame % 2 == 0:
		# who stands near whom, found once; the three passes then only look at those pairs
		_hash(false)
		var pairs := PackedInt32Array()
		var near := PackedInt32Array()
		for i in n:
			if not ants[i].seen:
				continue
			var p := ants[i].position
			var k := Vector2i((p / CROWD_CELL).floor())
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var b_list = _buckets.get(k + Vector2i(dx, dy))
					if b_list == null:
						continue
					for j: int in b_list:
						if j > i and p.distance_squared_to(ants[j].position) < 1100.0:
							pairs.append(i)
							pairs.append(j)
		var seen := {}
		for i in pairs:
			if not seen.has(i):
				seen[i] = true
				near.append(i)
		if not pairs.is_empty():
			var cen := PackedVector2Array()
			var rad := PackedFloat32Array()
			cen.resize(n * 3)
			rad.resize(n * 3)
			for it in 3:
				for i in near:
					_circles(ants[i], cen, rad, i * 3)
				var moved := false
				for p in range(0, pairs.size(), 2):
					if _separate(pairs[p], pairs[p + 1], cen, rad):
						moved = true
				if not moved:
					break
	for i in n:
		var a := ants[i]
		a.push = a.push.limit_length(14.0)
		if not a.seen:
			continue
		# the ground under each ant is searched every second frame; between, the last correction holds
		if (i + _frame) % 2 == 0 and a.fit_rev == ColonyAnt.ground_rev and a.position.distance_squared_to(a.fit_in) < 9.0:
			a.position += a.fit_out - a.fit_in
			continue
		if a.position == a.fit_in and a.fit_rev == ColonyAnt.ground_rev:
			a.position = a.fit_out
			continue
		a.fit_in = a.position
		a.fit_rev = ColonyAnt.ground_rev
		_keep_out(a)
		_stick(a)
		a.fit_out = a.position

func _circles(a: ColonyAnt, cen: PackedVector2Array, rad: PackedFloat32Array, o: int) -> void:
	var f := Vector2.from_angle(a.body_rot) * a.size
	var sh: Vector4 = AntCastes.SHAPE[a.caste_index]
	# radii include ~1 px of personal space so crowds stay readable as separate ants, not a pile
	# side view: gaster behind, mesosoma over the legs, head in front (see ant_body.gdshader)
	cen[o] = a.position - f * (1.7 + 2.6 * sh.z)
	rad[o] = (2.1 * sh.z + 0.2) * a.size + 1.5
	cen[o + 1] = a.position + f * 0.3
	rad[o + 1] = 1.6 * a.size + 1.5
	cen[o + 2] = a.position + f * (2.4 + 1.25 * sh.x)
	rad[o + 2] = (1.2 * sh.x + 0.3) * a.size + 1.5

## Push two overlapping ants apart; false when they do not touch.
func _separate(i: int, j: int, cen: PackedVector2Array, rad: PackedFloat32Array) -> bool:
	var a := ants[i]
	var b := ants[j]
	if a.zone_back and b.zone_back:
		return false
	if (a.far > 0.05) != (b.far > 0.05):
		return false   # one is on the far side of the open ground: they pass in depth
	if a.position.distance_squared_to(b.position) > 900.0:
		return false
	var best := 0.0
	var nrm := Vector2.ZERO
	for p in 3:
		for q in 3:
			var d := cen[j * 3 + q] - cen[i * 3 + p]
			var r := rad[i * 3 + p] + rad[j * 3 + q]
			var l2 := d.length_squared()
			if l2 < r * r:
				var l := sqrt(l2)
				var pen := r - l
				if pen > best:
					best = pen
					nrm = d / l if l > 0.01 else a.up.orthogonal()
	if best <= 0.0:
		return false
	# walking head-on into each other: stop, antennate, one sidesteps instead of shoving
	if a.moving and b.moving and a.meet_with != b and b.meet_with != a and a.up.dot(b.up) > 0.7 \
			and Vector2.from_angle(a.body_rot).dot(Vector2.from_angle(b.body_rot)) < -0.3:
		_give_way(a, b)
	# two resting nest workers ended up on one spot: the newcomer gets up and finds its own place
	if best > 1.0 and ambient and not a.moving and not b.moving and a.job == "idle" and b.job == "idle" \
			and a.caste != "queen" and b.caste != "queen":
		var leave := a if (a.idle_t < b.idle_t and a.court_spot < 0) or b.court_spot >= 0 else b
		if leave.court_spot < 0 and leave.work_t <= 0.0:
			leave.dwell = minf(leave.dwell, 0.0)
	var ma := _mobility(a)
	var mb := _mobility(b)
	if ma + mb <= 0.0:
		return false
	var wa := ma / (ma + mb)
	var corr := nrm * best
	var ca := _along(a, -corr * wa)
	var cb := _along(b, corr * (1.0 - wa))
	a.push += ca
	a.position += ca
	b.push += cb
	b.position += cb
	return true

## Keep only the part of a correction that slides the ant along its own surface, so crowding never
## lifts an ant off into the open tunnel nor presses it into the rock.
func _along(a: ColonyAnt, v: Vector2) -> Vector2:
	return a.up.orthogonal() * v.dot(a.up.orthogonal())

func _mobility(a: ColonyAnt) -> float:
	if a.caste == "queen":
		return 0.0
	var m := 0.6 if a.moving else 1.0
	if a.work_t > 0.0:
		m *= 0.5   # an ant busy biting dirt holds its ground
	return m

## Keep an ant's body out of solid tiles (pushes never shove an ant into the wall).
func _keep_out(a: ColonyAnt) -> void:
	var w := Game.world
	var r := 2.0 * a.size
	var ts := float(Tiles.TILE_SIZE)
	var c := WorldData.pos_to_cell(a.position)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nc := c + Vector2i(dx, dy)
			if not w.is_solid(nc):
				continue
			var r0 := Vector2(nc) * ts
			var q := a.position.clamp(r0, r0 + Vector2(ts, ts))
			var d := a.position - q
			var l := d.length()
			if l < r and l > 0.01:
				a.position += d / l * (r - l)

## Feet on the ground: an ant's centre may never be more than ~3 px (x size) from solid rock.
## Not stored in `push`, so it is re-applied fresh every frame and never accumulates.
func _stick(a: ColonyAnt) -> void:
	var w := Game.world
	var p := a.position
	var c := WorldData.pos_to_cell(p)
	var ts := float(Tiles.TILE_SIZE)
	var best := INF
	var bq := p
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var nc := c + Vector2i(dx, dy)
			if w.is_solid(nc):
				var r0 := Vector2(nc) * ts
				var q := p.clamp(r0, r0 + Vector2(ts, ts))
				var d := q.distance_squared_to(p)
				if d < best:
					best = d
					bq = q
	if best == INF:
		return
	var gap := sqrt(best)
	var lim := STICK_GAP * a.size
	if gap > lim:
		a.position += (bq - p) / gap * (gap - lim)

const STICK_GAP := 3.3
