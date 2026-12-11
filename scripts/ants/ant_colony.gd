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
var greet_chance := 0.55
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
	var buf := renderer.buf
	var deposit := trail_on and (_frame & 1) == 0
	for i in n:
		var a := ants[i]
		a.tick(dt, _t)
		if ambient and a.job == "idle":
			life.update(a, dt)
		var o := i * AntRenderer.FLOATS
		var r := a.draw_rot()
		var cs := cos(r) * a.size
		var sn := sin(r) * a.size
		var p := a.position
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
		buf[o + 11] = 1.0
		var cu := a.shader_custom()
		buf[o + 12] = cu.r
		buf[o + 13] = cu.g
		buf[o + 14] = cu.b
		buf[o + 15] = cu.a
		if deposit and a.cur_speed > 0.0:
			_lay_trail(a)
	renderer.buf = buf
	renderer.commit(n)
	if trail_on:
		pheromones.commit()

## Real ants mark routes that matter: laden foragers lay a strong food trail on the way home,
## outbound foragers/scouts a faint one. Others leave nothing, so trails show the actual highways.
func _lay_trail(a: ColonyAnt) -> void:
	var laden := a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay"
	if laden:
		pheromones.deposit(a.position, true, 1.0)
	elif a.role == "forager" or a.role == "scout":
		pheromones.deposit(a.position, false, 0.7)
	elif a.carrying == "dirt" or a.carrying == "clay":
		pheromones.deposit(a.position, false, 0.35)

const CROWD_CELL := 8.0

## Crowd pass on a spatial hash: ants never stack. Same-direction walkers queue (the follower slows);
## everyone else is nudged apart (never into the surface), so passing ants squeeze by each other and
## ants parked at one spot spread along the floor. Ants meeting head-on sometimes drum antennae.
func _crowd() -> void:
	_buckets.clear()
	var n := ants.size()
	for i in n:
		var a := ants[i]
		a.sep_target = Vector2.ZERO if a.moving else a.up.orthogonal() * a.home_slide()
		a.block = 1.0
		var k := Vector2i((a.line_pos / CROWD_CELL).floor())
		if _buckets.has(k):
			_buckets[k].append(i)
		else:
			_buckets[k] = [i]
	for i in n:
		var a := ants[i]
		var k := Vector2i((a.line_pos / CROWD_CELL).floor())
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var b_list = _buckets.get(k + Vector2i(dx, dy))
				if b_list == null:
					continue
				for j: int in b_list:
					if j > i:
						_pair(a, ants[j])
	for a in ants:
		a.sep_target = a.sep_target.limit_length(7.0)

func _pair(a: ColonyAnt, b: ColonyAnt) -> void:
	var pa := a.line_pos + (Vector2.ZERO if a.moving else a.up.orthogonal() * a.home_slide())
	var pb := b.line_pos + (Vector2.ZERO if b.moving else b.up.orthogonal() * b.home_slide())
	var d := pb - pa
	var dist := d.length()
	var r := 7.0 * (a.size + b.size) * 0.5
	if dist >= r:
		return
	var over := r - dist
	var nrm := d / dist if dist > 0.01 else a.up.orthogonal()
	if a.moving and b.moving:
		var ta := Vector2.from_angle(a.body_rot)
		var tb := Vector2.from_angle(b.body_rot)
		var cosab := ta.dot(tb)
		if cosab > 0.35:
			# same way: whoever is behind waits its turn
			var f := clampf((dist - 2.0) / r, 0.15, 1.0)
			if d.dot(ta) > 0.0:
				a.block = minf(a.block, f)
			else:
				b.block = minf(b.block, f)
			return
		if cosab < -0.6 and dist < r * 0.75 and a.greet_cd <= 0.0 and b.greet_cd <= 0.0:
			if randf() < greet_chance:
				var g := randf_range(0.35, 0.7)
				a.greet_t = g
				b.greet_t = g
			a.greet_cd = randf_range(3.0, 7.0)
			b.greet_cd = randf_range(3.0, 7.0)
	# split the push; a walker yields less than a parked ant (it is already on its way past)
	var wa := 0.35 if a.moving and not b.moving else (0.65 if b.moving and not a.moving else 0.5)
	a.sep_target -= nrm * over * wa
	b.sep_target += nrm * over * (1.0 - wa)
