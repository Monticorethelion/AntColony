class_name AntColony
extends Node2D
## Holds, ticks and renders a colony of ColonyAnts. Drop it into any scene at the origin once
## Game.setup_world() has run; it finds the world through Game.world / Game.nav.
##  - spawn(caste, cell) -> ColonyAnt  (ants are children; the core Ant API drives them)
##  - all ants render in one MultiMesh draw call (AntRenderer) and stamp pheromone trails (PheromoneField)
##  - ants whose job is "idle" get ambient life (AntLife) when `ambient` is true
##  - a crowd pass keeps ants from stacking; meeting ants sometimes stop for an antenna greeting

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
	a.tree_exiting.connect(func(): ants.erase(a))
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

func pick(site: String, floor_only := false) -> Vector2i:
	var arr: Array = floor_sites.get(site, []) if floor_only else sites.get(site, [])
	if arr.is_empty():
		arr = sites.get(site, [])
	if arr.is_empty():
		return Vector2i(-1, -1)
	return arr[randi() % arr.size()]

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
	for pass_i in 2:
		for a in ants:
			if (a.height > 0.02) != (pass_i == 1):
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

func _write(buf: PackedFloat32Array, o: int, a: ColonyAnt) -> void:
	var r := a.draw_rot()
	var sc := a.size * (1.0 + 0.2 * a.height)
	var cs := cos(r) * sc
	var sn := sin(r) * sc
	var p := a.position - a.up * 1.5 * a.height
	buf[o] = cs
	buf[o + 1] = -sn
	buf[o + 2] = 0.0
	buf[o + 3] = p.x
	buf[o + 4] = sn
	buf[o + 5] = cs
	buf[o + 6] = 0.0
	buf[o + 7] = p.y
	buf[o + 8] = a.tint.r
	buf[o + 9] = a.tint.g
	buf[o + 10] = a.tint.b
	buf[o + 11] = a.height
	var cu := a.shader_custom()
	buf[o + 12] = cu.r
	buf[o + 13] = cu.g
	buf[o + 14] = cu.b
	buf[o + 15] = cu.a

## Real ants mark routes that matter: laden foragers lay a strong food trail on the way home,
## outbound foragers/scouts a lighter one. Marks are dropped every few px of travel (a dotted scent
## line), so the trail's density literally counts the traffic: busy routes become solid highways.
func _lay_trail(a: ColonyAnt) -> void:
	a.trail_acc += a.cur_speed / 60.0
	if a.trail_acc < 3.0:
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

func _hash(use_line: bool) -> void:
	_buckets.clear()
	for i in ants.size():
		var a := ants[i]
		var k := Vector2i(((a.line_pos if use_line else a.position) / CROWD_CELL).floor())
		if _buckets.has(k):
			_buckets[k].append(i)
		else:
			_buckets[k] = [i]

## Encounter pass (before moving): same-direction walkers queue (the follower slows); ants meeting
## head-on stop, drum antennae, and one of them gives way (sidestep or climb over). Parked ants
## spread out along the floor.
func _crowd() -> void:
	_hash(false)
	for a in ants:
		a.sep_target = Vector2.ZERO if a.moving else a.up.orthogonal() * a.home_slide()
		if a.dodge_t > 0.0:
			# once the other ant is behind us, step back onto our surface
			var m := a.meet_with
			if m != null and is_instance_valid(m) and (m.position - a.position).dot(Vector2.from_angle(a.body_rot)) < -4.0 * a.size:
				a.dodge_t = minf(a.dodge_t, 0.15)
			a.sep_target += a.dodge
		a.block = 1.0
	var n := ants.size()
	for i in n:
		var a := ants[i]
		if not a.moving:
			continue
		var k := Vector2i((a.position / CROWD_CELL).floor())
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var b_list = _buckets.get(k + Vector2i(dx, dy))
				if b_list == null:
					continue
				for j: int in b_list:
					if j > i and ants[j].moving:
						_meet(a, ants[j])
	for a in ants:
		a.sep_target = a.sep_target.limit_length(12.0)

func _meet(a: ColonyAnt, b: ColonyAnt) -> void:
	var d := b.position - a.position
	var dist := d.length()
	var s := (a.size + b.size) * 0.5
	if dist > 22.0 * s:
		return
	var ta := Vector2.from_angle(a.body_rot)
	var tb := Vector2.from_angle(b.body_rot)
	var cosab := ta.dot(tb)
	if cosab > 0.35:
		# same way: whoever is behind keeps its distance (a file, not a pile); if the one in front
		# has stopped, the follower steps out and overtakes instead of piling up behind it
		if dist < 20.0 * s:
			var fol := a if d.dot(ta) > 0.0 else b
			var lead := b if fol == a else a
			if lead.cur_speed < 8.0 and fol.dodge_t <= 0.0 and fol.meet_with == null and dist < 18.0 * s:
				var room := _free(fol)
				if room >= 6.0 * s:
					fol.meet_with = lead
					fol.dodge = fol.up * minf(room, 7.0 * s)
					fol.dodge_t = 0.9
			if fol.dodge_t <= 0.0:
				fol.block = minf(fol.block, clampf((dist - 15.0 * s) / (5.0 * s), 0.0, 1.0))
		return
	if cosab < -0.3 and d.dot(ta) > 0.0 and d.dot(tb) < 0.0 and a.meet_with != b and b.meet_with != a:
		var lat := absf(d.dot(ta.orthogonal()))
		if dist < 19.0 * s and lat < 8.0 * s:
			_give_way(a, b)

## Two ants about to collide head-on: brief stop + antenna touch, then one yields. It steps out
## across the tunnel if there is room, otherwise it climbs over the other.
func _give_way(a: ColonyAnt, b: ColonyAnt) -> void:
	a.meet_with = b
	b.meet_with = a
	var pause := 0.0
	if a.greet_cd <= 0.0 and b.greet_cd <= 0.0 and randf() < greet_chance:
		pause = randf_range(0.25, 0.45)
		a.greet_t = pause
		b.greet_t = pause
		a.greet_cd = randf_range(2.5, 6.0)
		b.greet_cd = randf_range(2.5, 6.0)
	var y := a
	var o := b
	if _right_of_way(a) > _right_of_way(b) or (_right_of_way(a) == _right_of_way(b) and _free(b) > _free(a)):
		y = b
		o = a
	var need := 5.4 * (y.size + o.size) * 0.5
	for attempt in 2:
		var room := _free(y)
		if room >= need * 0.85 and y.caste != "queen":
			y.dodge = y.up * minf(room, need + 1.5)
			y.dodge_t = pause + 0.9
			return
		var t := y
		y = o
		o = t
	# no room either side (1-wide crawlway): the smaller / unladen one walks over the top
	if _right_of_way(a) > _right_of_way(b) or (_right_of_way(a) == _right_of_way(b) and a.size > b.size):
		y = b
		o = a
	else:
		y = a
		o = b
	if y.caste == "queen":
		return
	y.climb_t = pause + 0.9
	y.climb_over = o

func _right_of_way(a: ColonyAnt) -> int:
	if a.caste == "queen":
		return 3
	if a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay":
		return 2   # laden foragers keep their line; the empty ones step aside
	return 1 if a.carrying != "" else 0

## How far an ant can step out from its surface into the open tunnel (px), keeping its legs clear.
func _free(a: ColonyAnt) -> float:
	var w := Game.world
	var dir := a.up
	var step := 1.5
	var dd := 2.0
	while dd <= 16.0:
		if w.is_solid(WorldData.pos_to_cell(a.line_pos + dir * dd)):
			return dd - 3.6 * a.size
		dd += step
	return 16.0

## Hard non-overlap: bodies are three circles (gaster, thorax, head). Every overlapping pair is
## pushed apart (parked ants give way more than walkers; the queen never moves), then pushed back
## out of the walls. Legs may interleave like real ants' do; bodies never interpenetrate.
func _project() -> void:
	var n := ants.size()
	if n < 2:
		return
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
		if a.push.length_squared() > 0.09:
			_keep_out(a)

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
	if (a.climb_over == b and a.height > 0.25) or (b.climb_over == a and b.height > 0.25):
		return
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
	# walking head-on into each other: resolve sideways (one gives way), not by shoving backwards
	if a.moving and b.moving and a.meet_with != b and Vector2.from_angle(a.body_rot).dot(Vector2.from_angle(b.body_rot)) < -0.3:
		_give_way(a, b)
	var ma := _mobility(a)
	var mb := _mobility(b)
	if ma + mb <= 0.0:
		return
	var wa := ma / (ma + mb)
	var corr := nrm * best
	a.push -= corr * wa
	a.position -= corr * wa
	b.push += corr * (1.0 - wa)
	b.position += corr * (1.0 - wa)

func _mobility(a: ColonyAnt) -> float:
	if a.caste == "queen":
		return 0.0
	var m := 0.6 if a.moving else 1.0
	if a.dodge_t > 0.0:
		m += 0.6
	if a.work_t > 0.0:
		m *= 0.5   # an ant busy biting dirt holds its ground
	return m

## Keep a pushed ant's body out of solid tiles (pushes never shove an ant into the wall).
func _keep_out(a: ColonyAnt) -> void:
	var w := Game.world
	var r := 2.4 * a.size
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
				var fix := d / l * (r - l)
				a.position += fix
				a.push += fix

