class_name AntColony
extends Node2D
## Holds, ticks and renders a colony of ColonyAnts. Drop it into any scene at the origin once
## Game.setup_world() has run; it finds the world through Game.world / Game.nav.
##  - spawn(caste, cell) -> ColonyAnt  (ants are children; the core Ant API drives them)
##  - ants are drawn side-on in two MultiMesh draw calls (AntRenderer): ants further from the glass
##    (nest life, or passing behind another ant) go in `renderer_back`; everyone else in `renderer`.
##    They also stamp pheromone trails.
##  - a crowd pass keeps ants from stacking: queues with personal space, lanes, head-on meetings
##    (stop, antennate, then the yielder sidesteps into depth and they pass), surface stick (see
##    _crowd / _project). Nobody ever walks over anybody.
##  - claim() reserves destination cells so resting ants spread out instead of heaping
##  - `-- --crowd-metric` prints overlap / float / climb / still stats (CrowdMetric)

signal ant_spawned(ant: ColonyAnt)

const NEST_LIFE := 16              ## how many background nest-life ants

var ants: Array[ColonyAnt] = []
var trails := true
var greet_chance := 0.4
var nest_life: NestLife           ## background ants (not on any roster)
var crew: FrontCrew                ## dig-front crew (start_crew): ants that follow the player's bore

var renderer: AntRenderer
var renderer_back: AntRenderer
var pheromones: PheromoneField
var _t := 0.0
var _met := {}                     ## "id:id" -> time a pair last resolved a head-on meeting
var _claims := {}                  ## cell -> ColonyAnt that is heading to / resting on it
var _metric: CrowdMetric           ## dev aid: `-- --crowd-metric` prints overlap / float stats

func _ready() -> void:
	pheromones = PheromoneField.new()
	pheromones.name = "Pheromones"
	add_child(pheromones)
	if Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	renderer_back = AntRenderer.new()
	renderer_back.name = "AntRendererBack"
	add_child(renderer_back)
	renderer = AntRenderer.new()
	renderer.name = "AntRenderer"
	add_child(renderer)
	if OS.get_cmdline_user_args().has("--crowd-metric"):
		_metric = CrowdMetric.new(self)
	_start_nest_life.call_deferred()

func _start_nest_life() -> void:
	nest_life = NestLife.new(self)
	nest_life.populate(NEST_LIFE, _roster_scale())

## How much larger than their caste's size the roster ants are drawn (JobsSystem.visual_scale).
func _roster_scale() -> float:
	var k := 0.0
	var m := 0
	for a in ants:
		if not a.background:
			k += a.size / AntCastes.SIZE[a.caste_index]
			m += 1
	return k / m if m > 0 else 1.0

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
	crew = FrontCrew.new(self)
	crew.front = front
	crew.populate(count, _roster_scale(), fallback)
	return crew

func spawn(caste: String, c: Vector2i, role := "") -> ColonyAnt:
	var a := ColonyAnt.new()
	a.caste = caste
	add_child(a)
	a.place(c)
	a.role = role if role != "" else _default_role(caste)
	if not is_claimed(c):
		claim(a, c)
	ants.append(a)
	renderer.ensure_capacity(ants.size())
	renderer_back.ensure_capacity(ants.size())
	a.tree_exiting.connect(func():
		ants.erase(a)
		claim(a, Vector2i(-1, -1)))
	ant_spawned.emit(a)
	return a

## Role a new ant starts with (JobsBrain changes it with its job); only foragers and scouts lay scent.
static func _default_role(caste: String) -> String:
	match caste:
		"carrier":
			return "forager"
		"nurse":
			return "nurse"
		"digger":
			return "digger"
		"soldier":
			return "guard"
		"worker":
			return "forager" if randf() < 0.4 else "commuter"
	return "commuter"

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

## Ticked on the fixed physics step: motion per frame is deterministic and never slows down into
## slow-motion when rendering hiccups (a capped variable dt did exactly that on slow GPUs).
func _physics_process(dt: float) -> void:
	_t += dt
	var n := ants.size()
	renderer.ensure_capacity(n)
	renderer_back.ensure_capacity(n)
	if not pheromones.is_ready() and Game.world != null:
		pheromones.setup(Vector2(Game.world.width, Game.world.height) * Tiles.TILE_SIZE)
	var trail_on := trails and pheromones.is_ready()
	if trail_on:
		pheromones.begin(n)
	_crowd()
	for a in ants:
		a.tick(dt, _t)
		if a.background and nest_life != null:
			nest_life.update(a, dt)
		elif crew != null and a.job == FrontCrew.JOB:
			crew.update(a, dt)
	if nest_life != null:
		nest_life.step(dt)
	if crew != null:
		crew.step(dt)
	_project()
	var bb := renderer_back.buf
	var fb := renderer.buf
	var kb := 0
	var kf := 0
	for a in ants:
		if a.far > 0.5:
			_write(bb, kb * AntRenderer.FLOATS, a)
			kb += 1
		else:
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

## Real ants mark routes that matter: laden ants lay a strong food trail on the way home, empty
## foragers/scouts a lighter one. Marks are dropped every 2 px of travel (overlapping into a continuous scent
## line), so the trail's density literally counts the traffic: busy routes become solid highways.
func _lay_trail(a: ColonyAnt) -> void:
	a.trail_acc += a.cur_speed / 60.0
	if a.trail_acc < 1.6:
		return
	a.trail_acc = 0.0
	if a.role == "nurse":
		return   # nest chores leave no recruitment trail
	var laden := a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay" and a.carrying != "egg"
	# the scent is dragged from the gaster tip along the ground: a thin line right under the feet
	var p := a.position - Vector2.from_angle(a.body_rot) * 3.0 * a.size - a.up * ColonyAnt.FOOT_DEPTH * a.size * 0.7
	if laden:
		pheromones.deposit(p, true, 0.8)
	elif a.role == "forager" or a.role == "scout":
		pheromones.deposit(p, false, 0.4)

const CROWD_CELL := 20.0

# Crowd grid over the whole world (plus a margin): the first ant of each cell, then a chain to the next
# ant of the same cell, always in ascending index order. Scratch data of the ants, by index.
var _head := PackedInt32Array()
var _cols := 0
var _in_cell := PackedInt32Array()
var _next := PackedInt32Array()
var _pos := PackedVector2Array()
var _pos0 := PackedVector2Array()  ## positions at the start of a push pass
var _reach := PackedFloat32Array() ## how far from its centre an ant can touch another one
var _shaped := PackedByteArray()   ## body circles of the ant are worked out for this tick
var _circ := PackedVector2Array()  ## gaster, thorax, head: offsets from the centre...
var _rad := PackedFloat32Array()   ## ...and radii

func _grid_cell(p: Vector2) -> int:
	var g := (p / CROWD_CELL).floor()
	return clampi(int(g.x) + 2, 1, _cols - 2) + clampi(int(g.y) + 2, 1, _head.size() / _cols - 2) * _cols

## Sort the ants into the grid by their `_pos`.
func _fill_grid() -> void:
	for c in _in_cell:
		_head[c] = -1
	var w := Game.world
	_cols = ceili(w.width * Tiles.TILE_SIZE / CROWD_CELL) + 4
	var need := _cols * (ceili(w.height * Tiles.TILE_SIZE / CROWD_CELL) + 4)
	if _head.size() != need:
		_head.resize(need)
		_head.fill(-1)
	var n := _pos.size()
	_in_cell.resize(n)
	_next.resize(n)
	for i in range(n - 1, -1, -1):
		var c := _grid_cell(_pos[i])
		_in_cell[i] = c
		_next[i] = _head[c]
		_head[c] = i

## Encounter pass (before moving). Lanes (ColonyAnt._lane_shift) put opposing streams on opposite
## walls, so most ants never meet. When they do:
##  - same way, same surface: the follower keeps a body-length gap (a file, not a pile)
##  - head-on on the same surface: stop head to head + antenna drum, then the yielder sidesteps (depth)
##  - catching up with a parked ant: it waits a moment, then slips past the resting nestmate on its
##    far side
## Parked ants spread out along their floor.
func _crowd() -> void:
	var n := ants.size()
	if n == 0:
		return
	_pos.resize(n)
	_reach.resize(n)
	for i in n:
		var a := ants[i]
		_pos[i] = a.position
		_reach[i] = 12.2 * a.size   # nobody reacts to an ant further than 24 px x their mean size
		a.sep_target = Vector2.ZERO if a.moving else a.up.orthogonal() * a.home_slide()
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
	_fill_grid()
	for i in n:
		var top := _in_cell[i] - _cols - 1
		for row in range(top, top + 3 * _cols, _cols):
			for k in range(row, row + 3):
				var j := _head[k]
				while j >= 0:
					if j != i:
						var d2 := _pos[i].distance_squared_to(_pos[j])
						var a := ants[i]
						if d2 < 400.0:
							a.crowded = true
						var r := _reach[i] + _reach[j]
						if a.moving and d2 < r * r:
							if not ants[j].moving:
								_meet_parked(a, ants[j])
							elif j > i:
								_meet(a, ants[j])
					j = _next[j]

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
	if k < 0.05 and f.jam_t > 1.4:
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
	if a.meet_with == b:
		return
	var d := b.position - a.position
	var ta := Vector2.from_angle(a.body_rot)
	var ahead := d.dot(ta)
	var s := (a.size + b.size) * 0.5
	if ahead <= 0.0 or ahead > FOLLOW_GAP * s or absf(d.dot(ta.orthogonal())) > 5.0 * s or a.up.dot(b.up) < 0.7:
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
	a.greet_t = maxf(a.greet_t, pause)
	b.greet_t = maxf(b.greet_t, pause)
	if o.far_t > 0.0 or o.far > 0.5:
		# the other one is already back there: the yielder stays at the glass
		y.far_t = 0.0
		o.far_t = maxf(o.far_t, pause + 1.2)
	else:
		y.far_t = pause + 1.2

func _right_of_way(a: ColonyAnt) -> int:
	if a.carrying != "" and a.carrying != "dirt" and a.carrying != "clay":
		return 2   # laden foragers keep their line; the empty ones yield
	return 1 if a.carrying != "" else 0

## Hard non-overlap: bodies are three circles (gaster, thorax, head). Every overlapping pair is
## pushed apart ALONG the surface each ant stands on (never off it into the open tunnel; parked ants
## give way more than walkers). Then every ant is kept out of the rock and
## within a few px of it: feet always on a floor, wall or ceiling, never hanging in mid-air.
func _project() -> void:
	var n := ants.size()
	_pos.resize(n)
	_reach.resize(n)
	for i in n:
		var a := ants[i]
		_pos[i] = a.position
		var sh: Vector4 = AntCastes.SHAPE[a.caste_index]
		_reach[i] = maxf(1.9 + 4.7 * sh.z, 2.7 + 2.45 * sh.x) * a.size + 1.6   # (0.1 px to spare)
	if n >= 2:
		_circ.resize(n * 3)
		_rad.resize(n * 3)
		_shaped.resize(n)
		_shaped.fill(0)
		for it in 3:
			if not _push_apart(n):
				break   # nobody touched: another pass would find the same
	for i in n:
		var a := ants[i]
		a.push = a.push.limit_length(14.0)
		var p := _on_rock(_pos[i], a.size)
		if p != a.position:
			a.position = p

## One pass over every close pair. True if any two bodies overlapped.
func _push_apart(n: int) -> bool:
	_fill_grid()
	_pos0 = _pos.duplicate()
	var hit := false
	for i in n:
		var top := _grid_cell(_pos[i]) - _cols - 1
		for row in range(top, top + 3 * _cols, _cols):
			for k in range(row, row + 3):
				var j := _head[k]
				while j >= 0:
					if j > i:
						var r := _reach[i] + _reach[j]
						if _pos0[i].distance_squared_to(_pos0[j]) < r * r and _separate(i, j):
							hit = true
					j = _next[j]
	return hit

func _shape(i: int) -> void:
	_shaped[i] = 1
	var a := ants[i]
	var f := Vector2.from_angle(a.body_rot) * a.size
	var sh: Vector4 = AntCastes.SHAPE[a.caste_index]
	var o := i * 3
	# radii include ~1 px of personal space so crowds stay readable as separate ants, not a pile
	# side view: gaster behind, mesosoma over the legs, head in front (see ant_body.gdshader)
	_circ[o] = -f * (1.7 + 2.6 * sh.z)
	_rad[o] = (2.1 * sh.z + 0.2) * a.size + 1.5
	_circ[o + 1] = f * 0.3
	_rad[o + 1] = 1.6 * a.size + 1.5
	_circ[o + 2] = f * (2.4 + 1.25 * sh.x)
	_rad[o + 2] = (1.2 * sh.x + 0.3) * a.size + 1.5

func _separate(i: int, j: int) -> bool:
	var a := ants[i]
	var b := ants[j]
	if (a.far > 0.05) != (b.far > 0.05):
		return false   # one is on the far side of the open ground: they pass in depth
	if _pos[i].distance_squared_to(_pos[j]) > 900.0:
		return false
	if _shaped[i] == 0:
		_shape(i)
	if _shaped[j] == 0:
		_shape(j)
	var best := 0.0
	var nrm := Vector2.ZERO
	for p in range(i * 3, i * 3 + 3):
		var cp := _pos0[i] + _circ[p]
		var rp := _rad[p]
		for q in range(j * 3, j * 3 + 3):
			var d := _pos0[j] + _circ[q] - cp
			var r := rp + _rad[q]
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
	var ma := _mobility(a)
	var mb := _mobility(b)
	var wa := ma / (ma + mb)
	var corr := nrm * best
	var ca := _along(a, -corr * wa)
	var cb := _along(b, corr * (1.0 - wa))
	a.push += ca
	_pos[i] += ca
	b.push += cb
	_pos[j] += cb
	return true

## Keep only the part of a correction that slides the ant along its own surface, so crowding never
## lifts an ant off into the open tunnel nor presses it into the rock.
func _along(a: ColonyAnt, v: Vector2) -> Vector2:
	return a.up.orthogonal() * v.dot(a.up.orthogonal())

func _mobility(a: ColonyAnt) -> float:
	var m := 0.6 if a.moving else 1.0
	if a.work_t > 0.0:
		m *= 0.5   # an ant busy biting dirt holds its ground
	return m

const STICK_GAP := 3.3

## Where an ant pushed to `p` really ends up: its body stays out of solid tiles, and its feet on the ground
## (the centre may never be more than ~3 px x size from solid rock). Not stored in `push`, so it is
## re-applied fresh every frame and never accumulates.
static func _on_rock(p: Vector2, size: float) -> Vector2:
	var w := Game.world
	var tiles := w.tiles
	var wide := w.width
	var high := w.height
	var r := 2.0 * size
	var ts := float(Tiles.TILE_SIZE)
	var c := WorldData.pos_to_cell(p)
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x - 1, c.x + 2):
			if x < 0 or y < 0 or x >= wide or y >= high or tiles[y * wide + x] != Tiles.AIR:
				var r0 := Vector2(x, y) * ts
				var d := p - p.clamp(r0, r0 + Vector2(ts, ts))
				var l := d.length()
				if l < r and l > 0.01:
					p += d / l * (r - l)
	var q := AntSurface.nearest(w, p)
	if q == Vector2.INF:
		return p
	var gap := sqrt(q.distance_squared_to(p))
	var lim := STICK_GAP * size
	return p + (q - p) / gap * (gap - lim) if gap > lim else p
