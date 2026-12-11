class_name AntColony
extends Node2D
## Holds, ticks and renders a colony of ColonyAnts. Drop it into any scene at the origin once
## Game.setup_world() has run; it finds the world through Game.world / Game.nav.
##  - spawn(caste, cell) -> ColonyAnt  (ants are children; the core Ant API drives them)
##  - all ants render in one MultiMesh draw call (AntRenderer) and stamp pheromone trails (PheromoneField)
##  - ants whose job is "idle" get ambient life (AntLife) when `ambient` is true
##  - a crowd pass keeps ants from stacking: queues, lanes, walk-over / far-side passing, surface
##    stick (see _crowd / _project); meeting ants sometimes stop for an antenna greeting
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

var renderer: AntRenderer
var pheromones: PheromoneField
var props: NestProps
var life: AntLife
var _t := 0.0
var _frame := 0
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
	props = NestProps.new()
	props.name = "Props"
	add_child(props)
	renderer = AntRenderer.new()
	renderer.name = "AntRenderer"
	add_child(renderer)
	life = AntLife.new(self)
	if OS.get_cmdline_user_args().has("--crowd-metric"):
		_metric = CrowdMetric.new(self)

func spawn(caste: String, c: Vector2i, role := "") -> ColonyAnt:
	var a := ColonyAnt.new()
	a.caste = caste
	a.managed = true
	add_child(a)
	a.set_process(false)   # after add_child: _ready would re-enable it
	a.place(c)
	a.role = role if role != "" else AntLife.default_role(caste)
	ants.append(a)
	renderer.ensure_capacity(ants.size())
	a.tree_exiting.connect(func():
		ants.erase(a)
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
		if a.job != "idle" or a.carrying != "" or not (a.role == "forager" or a.role == "commuter" or a.role == "scout"):
			continue
		cands.append([Vector2(a.cell - src).length(), a])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	var sent := 0
	for e in cands:
		if sent >= count:
			break
		var a: ColonyAnt = e[1]
		var t := Vector2i(-1, -1)
		for o in [0, -1, 1, -2, 2, -3, 3]:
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
			claim(a, t)
			sent += 1
	return sent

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
	var n := ants.size()
	renderer.ensure_capacity(n)
	if not pheromones.is_ready() and Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	var trail_on := trails and pheromones.is_ready()
	if trail_on:
		pheromones.begin(n)
	_crowd()
	for a in ants:
		a.tick(dt, _t)
		if ambient and a.job == "idle":
			life.update(a, dt)
	_project()
	# ground ants first, then ants climbing over others (drawn on top of the ant beneath them)
	var buf := renderer.buf
	var k := 0
	# far side of the open surface first, then ground ants, then ants climbing over others
	for pass_i in 3:
		for a in ants:
			var layer := 2 if a.height > 0.02 else (0 if a.far > 0.02 else 1)
			if layer != pass_i:
				continue
			_write(buf, k * AntRenderer.FLOATS, a)
			k += 1
	renderer.buf = buf
	renderer.commit(n)
	if trail_on:
		for a in ants:
			if a.cur_speed > 0.0:
				_lay_trail(a)
		pheromones.commit()
	if _metric != null:
		_metric.step()

func _write(buf: PackedFloat32Array, o: int, a: ColonyAnt) -> void:
	var r := a.draw_rot()
	var sc := a.size * (1.0 + 0.08 * a.height - 0.12 * a.far)
	var cs := cos(r) * sc
	var sn := sin(r) * sc
	# a climber walks on the back of the ant beneath it: lifted off the surface by about one body
	# height. An ant on the far side of the open ground sits a little higher up the screen (further
	# away), a touch smaller and dimmer, and is drawn behind the near ones.
	var p := a.position + a.up * (3.2 * a.size * a.height + 3.0 * a.far)
	buf[o] = cs
	buf[o + 1] = -sn
	buf[o + 2] = 0.0
	buf[o + 3] = p.x
	buf[o + 4] = sn
	buf[o + 5] = cs
	buf[o + 6] = 0.0
	buf[o + 7] = p.y
	var dim := 1.0 - 0.22 * a.far
	buf[o + 8] = a.tint.r * dim
	buf[o + 9] = a.tint.g * dim
	buf[o + 10] = a.tint.b * dim
	buf[o + 11] = a.height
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
	if a.trail_acc < 2.0:
		return
	a.trail_acc = 0.0
	var laden := a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay"
	var p := a.position - Vector2.from_angle(a.body_rot) * 4.5 * a.size   # from the gaster tip
	if laden:
		pheromones.deposit(p, true, 1.0)
	elif a.role == "forager" or a.role == "scout":
		pheromones.deposit(p, false, 0.8)
	elif a.carrying == "dirt" or a.carrying == "clay" or a.role == "nurse":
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
##  - head-on on the same surface: brief stop + antenna drum, then the yielding ant walks over the top
##  - catching up with a parked ant: an ambient ant that is nearly there just stops short (queues);
##    otherwise it climbs over the resting nestmate, as real ants do
## Parked ants spread out along their floor.
func _crowd() -> void:
	_hash(false)
	for a in ants:
		a.sep_target = Vector2.ZERO if a.moving else a.up.orthogonal() * a.home_slide()
		a.dodge = Vector2.ZERO
		a.block = 1.0
		a.crowded = false
		a.wait_t = a.wait_t + 1.0 / 60.0 if a.waiting else 0.0
		a.waiting = false
		a.jam_t = a.jam_t + 1.0 / 60.0 if (a.moving and a.cur_speed < 3.0 and a.greet_t <= 0.0 and a.pause_t <= 0.0) else 0.0
		# a climb ends as soon as the ant beneath is behind us: step straight back down onto the surface
		var co := a.climb_over
		if a.climb_t > 0.0 and co != null and is_instance_valid(co) and a.greet_t <= 0.0 \
				and (co.position - a.position).dot(Vector2.from_angle(a.body_rot)) < -8.0 * a.size:
			a.climb_t = minf(a.climb_t, 0.05)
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
					if a.position.distance_squared_to(b.position) < 400.0:
						a.crowded = true
					if a.moving and b.moving:
						if j > i:
							_meet(a, b)
					elif a.moving:
						_meet_parked(a, b)
	for a in ants:
		a.sep_target = a.sep_target.limit_length(12.0)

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

func _follow(f: ColonyAnt, lead: ColonyAnt, d: Vector2, dist: float, s: float) -> void:
	if f.climb_t > 0.0:
		return
	var tf := Vector2.from_angle(f.body_rot)
	var dl := lead.line_pos - f.line_pos
	var on_line := dl.dot(tf) > 0.0 and absf(dl.dot(tf.orthogonal())) < 6.0 * s
	var on_body := d.dot(tf) > 0.0 and absf(d.dot(tf.orthogonal())) < 6.0 * s
	if not on_line and not on_body:
		return
	# whichever is closer: the contact lines (where they walk) or the drawn, crowd-pushed bodies
	var gap := minf(dl.length() if on_line else INF, dist if on_body else INF)
	var k := clampf((gap - 17.0 * s) / (5.0 * s), 0.0, 1.0)
	if k < 0.05 and f.jam_t > 1.4 and f.caste != "queen":
		# held up for too long (a knot at a junction): walk over the one in front and move on
		f.climb_over = lead
		f.meet_with = lead
		f.climb_t = 0.6
		f.jam_t = 0.0
		return
	f.block = minf(f.block, k)

## A walker closing in on a resting ant that lies in its way.
func _meet_parked(a: ColonyAnt, b: ColonyAnt) -> void:
	if a.far_t > 0.0 or b.far > 0.05:
		return
	if a.climb_t > 0.0 or a.caste == "queen" or a.meet_with == b:
		return
	var d := b.position - a.position
	var ta := Vector2.from_angle(a.body_rot)
	var ahead := d.dot(ta)
	var s := (a.size + b.size) * 0.5
	if ahead <= 0.0 or ahead > 19.0 * s or absf(d.dot(ta.orthogonal())) > 5.0 * s or a.up.dot(b.up) < 0.7:
		return
	if ambient and a.job == "idle" and a.path.size() <= 2 and a.errand in QUEUE_ERRANDS:
		# nearly there and the spot is taken: queue up right here instead of piling onto it
		a.stop()
		return
	# wait a moment for the resting ant to move on (most rest < 1 s); only then walk over it
	if a.wait_t < 0.9:
		a.block = minf(a.block, clampf((ahead - 16.0 * s) / (4.0 * s), 0.0, 1.0))
		a.waiting = true
		return
	if ahead < 16.0 * s:
		a.meet_with = b
		a.climb_over = b
		a.climb_t = 0.75

## Two ants about to collide head-on on the same surface: brief stop + antenna touch, then the
## yielding one (unladen / smaller) walks over the other.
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
	var pause := 0.0
	if a.greet_cd <= 0.0 and b.greet_cd <= 0.0 and randf() < greet_chance:
		pause = randf_range(0.2, 0.35)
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
	if _open_ground(y) and _open_ground(o):
		# out on the open surface there is room in depth: one of them passes on the far side
		if o.far_t > 0.0 or o.far > 0.5:
			if y.far_t > 0.0 or y.far > 0.5:
				y.far_t = 0.0   # both out there: the yielding one comes back to the near side
		else:
			y.far_t = pause + 1.0
		return
	y.climb_t = pause + 0.8
	y.climb_over = o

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
	if n >= 2:
		var cen := PackedVector2Array()
		var rad := PackedFloat32Array()
		cen.resize(n * 3)
		rad.resize(n * 3)
		for it in 2:
			_hash(false)
			for i in n:
				_circles(ants[i], cen, rad, i * 3)
			for i in n:
				var a := ants[i]
				var k := Vector2i((a.position / CROWD_CELL).floor())
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var b_list = _buckets.get(k + Vector2i(dx, dy))
						if b_list == null:
							continue
						for j: int in b_list:
							if j > i:
								_separate(i, j, cen, rad)
	for a in ants:
		a.push = a.push.limit_length(9.0)
		_keep_out(a)
		_stick(a)

func _circles(a: ColonyAnt, cen: PackedVector2Array, rad: PackedFloat32Array, o: int) -> void:
	var f := Vector2.from_angle(a.body_rot) * a.size
	var sh: Vector4 = AntCastes.SHAPE[a.caste_index]
	# radii include ~1 px of personal space so crowds stay readable as separate ants, not a pile
	cen[o] = a.position - f * (2.1 + 2.3 * sh.z)
	rad[o] = (1.75 * sh.z + 0.3) * a.size + 1.0
	cen[o + 1] = a.position + f * 0.4
	rad[o + 1] = 1.35 * a.size + 1.0
	cen[o + 2] = a.position + f * (2.35 + 1.3 * sh.x)
	rad[o + 2] = (1.3 * sh.x + 0.2) * a.size + 1.0

func _separate(i: int, j: int, cen: PackedVector2Array, rad: PackedFloat32Array) -> void:
	var a := ants[i]
	var b := ants[j]
	if (a.climb_over == b and a.climb_t > 0.0) or (b.climb_over == a and b.climb_t > 0.0):
		return
	if (a.far > 0.05) != (b.far > 0.05):
		return   # one is on the far side of the open ground: they pass in depth
	if a.position.distance_squared_to(b.position) > 900.0:
		return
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
		return
	# walking head-on into each other: one walks over the other instead of shoving
	if a.moving and b.moving and a.meet_with != b and b.meet_with != a and a.up.dot(b.up) > 0.7 \
			and Vector2.from_angle(a.body_rot).dot(Vector2.from_angle(b.body_rot)) < -0.3:
		_give_way(a, b)
		return
	var ma := _mobility(a)
	var mb := _mobility(b)
	if ma + mb <= 0.0:
		return
	var wa := ma / (ma + mb)
	var corr := nrm * best
	var ca := _along(a, -corr * wa)
	var cb := _along(b, corr * (1.0 - wa))
	a.push += ca
	a.position += ca
	b.push += cb
	b.position += cb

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
