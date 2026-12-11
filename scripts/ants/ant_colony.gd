class_name AntColony
extends Node2D
## Holds, ticks and renders a colony of ColonyAnts. Drop it into any scene at the origin once
## Game.setup_world() has run; it finds the world through Game.world / Game.nav.
##  - spawn(caste, cell) -> ColonyAnt  (ants are children; the core Ant API drives them)
##  - all ants render in one MultiMesh draw call (AntRenderer) and stamp pheromone trails (PheromoneField)
##  - ants whose job is "idle" get ambient life (AntLife) when `ambient` is true
##  - meeting ants sometimes stop for an antenna greeting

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

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_t += dt
	_frame += 1
	var n := ants.size()
	renderer.ensure_capacity(n)
	if not pheromones.is_ready() and Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	var trail_on := trails and pheromones.is_ready()
	if trail_on:
		pheromones.begin(n)
	var buf := renderer.buf
	var deposit := trail_on and (_frame & 1) == 0
	for i in n:
		var a := ants[i]
		a.tick(dt, _t)
		if ambient and a.job == "idle":
			life.update(a, dt)
		var o := i * AntRenderer.FLOATS
		var cs := cos(a.body_rot)
		var sn := sin(a.body_rot)
		var fx := a.x_scale()
		var sy := a.size
		var p := a.position
		buf[o] = cs * fx
		buf[o + 1] = -sn * sy
		buf[o + 2] = 0.0
		buf[o + 3] = p.x
		buf[o + 4] = sn * fx
		buf[o + 5] = cs * sy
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
			# stamp just above the surface the ant walks on, so the glow lies along the tunnel floor
			var fp := a.line_pos - a.up * (Tiles.TILE_SIZE * 0.5 - 3.0)
			pheromones.deposit(fp, a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay")
	renderer.buf = buf
	renderer.commit(n)
	if trail_on:
		pheromones.commit()
	if _frame % 4 == 0:
		_greetings()

## Ants walking head-on into each other in the same cell sometimes stop and drum antennae.
func _greetings() -> void:
	_buckets.clear()
	for a in ants:
		if not a.moving or a.greet_cd > 0.0:
			continue
		var k := a.cell.x + a.cell.y * 4096
		if _buckets.has(k):
			var b: ColonyAnt = _buckets[k]
			if b.facing != a.facing and b.greet_cd <= 0.0 and randf() < greet_chance:
				var tan_a := Vector2(cos(a.body_rot), sin(a.body_rot)) * a.facing
				if (b.line_pos - a.line_pos).dot(tan_a) > -2.0:
					var g := randf_range(0.45, 0.85)
					a.greet_t = g
					b.greet_t = g
				a.greet_cd = randf_range(3.0, 7.0)
				b.greet_cd = randf_range(3.0, 7.0)
				_buckets.erase(k)
		else:
			_buckets[k] = a
