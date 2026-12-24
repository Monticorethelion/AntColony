class_name FluidSim
extends Node
## Mass-based cellular water simulation on WorldData.water.
##
## Each open cell holds a water mass (1.0 = full). Every fixed step water
##  1. falls into the cell below (up to what that cell can hold),
##  2. spreads sideways toward lower neighbours (equalising levels),
##  3. pushes up when a cell is over-full. Cells are slightly compressible
##     (MAX_COMPRESS per row of depth), which is what carries pressure so
##     water levels out across U-bends and rises up the far arm.
## Only "active" cells are processed: a cell wakes when it or a neighbour
## changed mass last step, so a settled lake costs nothing.
## Mass is conserved except where drains remove it or soil soaks it up.
##
## Structures owned here (they live in open cells, flagged FLAG_STRUCTURE):
##  - drain: a grate over a pipe to a buried soak tank. Swallows up to its rate of water
##    per second while the tank has room; the tank seeps slowly into deep rock, so a
##    full tank backs up and the drain slows to that seep rate.
##  - gutter: a sloped channel; water in it cannot fall through and is pushed
##    sideways in the gutter's direction; water cannot come up through it.
##
## Gameplay hooks: water_at(cell), depth_at(cell), in_danger(cell),
## _emit("flooded", {cell, depth}) / ("flood_cleared", {cell}).

signal structures_changed

const MAX_MASS := 1.0
const MAX_COMPRESS := 0.04   ## extra mass a cell holds per full cell above it
const MIN_FLOW := 0.005
const MAX_SPEED := 1.0       ## max mass moved vertically per step
const SIDE_RATE := 0.4       ## fraction of a level difference moved sideways per step
const MOMENTUM := 0.8       ## share of last step's sideways flow carried into this step
const EPS := 0.0002          ## changes smaller than this let a cell fall asleep
const SIM_HZ := 60.0
const FLOOD_ON := 0.85       ## cell counts as flooded above this mass
const FLOOD_OFF := 0.3
const DANGER_DEPTH := 0.55   ## an ant standing in this much water is in danger
const SOIL_CAP := 0.35       ## water mass one soil tile soaks up before it is saturated
const ABSORB_RATE := 0.06    ## mass per sim-second a soil face soaks up
const DRY_RATE := 0.01       ## wetness lost per sim-second
const SCAN_STEPS := 40       ## the slow housekeeping scan covers the grid every N steps
const DEFAULT_DRAIN_RATE := 5.0   ## mass per sim-second a drain grate can swallow
const DRAIN_CAP := 60.0           ## a drain's buried soak tank holds this much
const DRAIN_SOAK := 0.8           ## mass per sim-second a tank seeps away into deep rock
const FILM_MASS := 0.1       ## floor water below this is a film that dries off / soaks in
const FILM_DRY := 0.15       ## mass per sim-second a film loses once the rain has stopped
const SEEP_RATE := 2.5      ## mass per sim-second an open-air pond loses into the ground (after rain)
const LEVEL_RATE := 0.6      ## share of the gap to its run's mean a surface cell closes per step
const FRONT_FRAC := 0.3      ## run-end cells under this share of the mean are a spreading front
const UNSUPPORTED := 0.2     ## share of an unsupported neighbour's mass that resists sideways inflow
const SUMP_EVERY := 20       ## steps between re-finding each body of tunnel water's lowest point

const K_NONE := 0
const K_GUTTER_R := 1
const K_GUTTER_L := 2
const K_DRAIN := 3

var world: WorldData
var time_scale := 1.0             ## sim-seconds per real second
var paused := false
var rain_rate := 0.0              ## mass per column per sim-second (set by FluidWeather)
## Open ground soaks up this much mass per sim-second WHILE it rains (0: ponds only soak away after
## the rain). A game with a flat surface sets it a little under the rain rate, so rain on open ground
## becomes a thin film that runs to the openings instead of filling the sky above the grass as a sea.
var rain_soak := 0.0
var rain_profile := PackedFloat32Array()  ## per-column multiplier for rain_rate
var wet := PackedFloat32Array()   ## 0..1 wetness of solid cells (for rendering, soil saturation)
var flooded := PackedByteArray()
var flooded_count := 0
var drains := {}                  ## idx -> rate (mass / sim-second)
var drain_flow := {}              ## idx -> smoothed recent removal (mass / sim-second), for visuals
var drain_store := {}             ## idx -> mass in that drain's soak tank (0..DRAIN_CAP)
var gutters := {}                 ## idx -> dir (-1 / +1)
## Cisterns (the main game): drain tanks keep what they catch (no seep into the rock); the colony's
## gardens drink it (take_from_tank) and pay food for it. tank_cap is each tank's size.
var keep_tanks := false
var tank_dir := {}                ## idx -> Vector2i: where a drain's tank lies (down; or a side wall for a shaft cistern)
var tank_cap := DRAIN_CAP
var vflow := PackedFloat32Array()   ## mass each cell dropped into the cell below last step (renderers: falling vs resting)
var total_drained := 0.0
var total_absorbed := 0.0
var total_rained := 0.0
## Natural sumps: each body of tunnel water slowly soaks into the ground at its LOWEST point only
## (where it rests on natural earth; never through a built seal or bedrock), so water that gets in
## stays until it has run down to a low point, and even there leaves slowly. Mass per sim-second
## per body (0 = off). A deep body pushes a little harder (pressure), a puddle trickles.
var sump_rate := 0.0
## Mass per sim-second an open-air pond loses into the ground once the rain has stopped.
var open_seep_rate := SEEP_RATE
var sumps := {}                   ## idx -> current seep at that low point (mass / sim-second)
## "The deep earth drinks": below this row (-1 = off) a body of tunnel water soaks away faster the
## deeper its low point lies (x1 more per deep_seep_span rows), and every wall face of natural earth
## it wets below the row drinks wall_seep more (scaled by how porous that rock is). A flooded deep
## bore drains on its own in tens of seconds instead of standing for minutes.
var deep_seep_row := -1
var deep_seep_span := 30.0
var wall_seep := 0.0
## When non-empty: only bodies touching one of these cells (Vector2i keys, e.g. the colony's reach)
## get the deep boost, so a sealed aquifer the colony has not broken into stays full.
var seep_ok := {}
## Sump pits the colony dug beside a flooded bore: idx -> rate (mass / sim-second). Water reaching
## a pit drains away into the porous rock under it (no tank: it never fills).
var pits := {}
var pit_flow := {}                ## idx -> smoothed recent intake (mass / sim-second), for visuals
var total_seeped := 0.0
var steps := 0
var frame_usec := 0               ## sim CPU time spent in the last physics frame (profiling)
## > 0: the slow housekeeping scan and the sump search only cover rows above this. A tall world sets
## it just below its dig front: sealed water deeper down sits still (asleep) until the colony gets near.
## Moving water anywhere is still simulated (the active-cell list does not depend on it).
var scan_rows := 0
## A tall (streamed) world: water only moves in rows above keep_top and inside `band` (the rows round
## the dig front); elsewhere it freezes where it stands (costs nothing) and resumes when set_band()
## brings the band over it again. band.x < 0 = all water moves (the default). Water set free out there, by
## opening the wall that held it, does move on (`_loose`), so a lake passed long ago still pours out.
var keep_top := 0
var band := Vector2i(-1, -1)

var _kind := PackedByteArray()
var _hflow := PackedFloat32Array()  ## signed flow across the edge (i -> i+1) last step
var _mark := PackedInt32Array()
var _tmark := PackedInt32Array()
var _stamp := 1
var _next := PackedInt32Array()
var _rain_cell := PackedInt32Array()
var _ground := PackedInt32Array()   ## per column: first solid row from the top
var _under := PackedInt32Array()    ## per column: first row that counts as underground
var _rain_acc := 0.0
var _acc := 0.0
var _scan_row := 0
var _lmark := PackedInt32Array()
var _loose := PackedByteArray()     ## 1: water outside the live band that moves all the same (it was set free there)
var _w := 0
var _h := 0

func setup(wd: WorldData) -> void:
	world = wd
	_w = wd.width
	_h = wd.height
	var n := _w * _h
	wet.resize(n)
	flooded.resize(n)
	_kind.resize(n)
	_hflow.resize(n)
	_mark.resize(n)
	_tmark.resize(n)
	_lmark.resize(n)
	_loose.resize(n)
	vflow.resize(n)
	rain_profile.resize(_w)
	rain_profile.fill(1.0)
	_rain_cell.resize(_w)
	_ground.resize(_w)
	_under.resize(_w)
	_refresh_rain_cells()
	world.tile_changed.connect(_on_tile_changed)
	world.grown.connect(_on_world_grown)
	add_to_group("fluid_sim")
	var g := _game()
	if g:
		g.set_meta("fluid_sim", self)
	# wake every cell that already holds water
	for i in n:
		if world.water[i] > 0.0:
			_wake(i)

## The world grew downward (a streamed deep world): extend the per-cell arrays (row-major, so every
## existing cell keeps its index).
func _on_world_grown(_old_h: int) -> void:
	_h = world.height
	var n := _w * _h
	wet.resize(n)
	flooded.resize(n)
	_kind.resize(n)
	_hflow.resize(n)
	_mark.resize(n)
	_tmark.resize(n)
	_lmark.resize(n)
	_loose.resize(n)
	vflow.resize(n)
	# water the new rows start with (sealed flooded caves, set at rest) stays asleep until a dig
	# beside it wakes it (_on_tile_changed): far-off aquifers cost nothing

func _frozen_row(y: int) -> bool:
	return band.x >= 0 and y >= keep_top and (y < band.x or y > band.y)

## Move the live band (see `band`); water in rows it newly covers wakes up.
func set_band(b: Vector2i) -> void:
	if b == band:
		return
	var old := band
	band = b
	if b.x < 0:
		return
	var span := _w - 2
	var m := world.water
	for y in range(maxi(b.x, keep_top), mini(b.y + 1, _h)):
		if old.x >= 0 and y >= old.x and y <= old.y:
			continue
		var r0 := y * _w + 1
		if m.slice(r0, r0 + span).count(0.0) == span:
			continue
		for i in range(r0, r0 + span):
			if m[i] > 0.0:
				_wake(i)

## The sim registered by the running scene (or null).
static func get_instance() -> FluidSim:
	var g := _game()
	if g and g.has_meta("fluid_sim"):
		var s = g.get_meta("fluid_sim")
		if is_instance_valid(s):
			return s
	return null

# ---------------------------------------------------------------- queries

## Water mass in a cell (0 = dry, 1 = full, slightly above 1 when under pressure).
func water_at(c: Vector2i) -> float:
	if world == null or not world.in_bounds(c):
		return 0.0
	return world.water[world.idx(c)]

## Static convenience for systems that only know Game.world.
static func water_at_world(c: Vector2i) -> float:
	var g := _game()
	if g == null:
		return 0.0
	var wd: WorldData = g.get("world")
	if wd == null or not wd.in_bounds(c):
		return 0.0
	return wd.water[wd.idx(c)]

## Height of the water column (in cells) from this cell up to the surface.
func depth_at(c: Vector2i) -> float:
	var d := 0.0
	var p := c
	while world.in_bounds(p) and world.is_open(p):
		var m := world.water[world.idx(p)]
		if m < 0.02:
			break
		d += minf(m, 1.0)
		if m < 0.9:
			break
		p.y -= 1
	return d

## True when an ant standing in this cell is in deep water (should flee / may drown).
func in_danger(c: Vector2i) -> bool:
	return water_at(c) >= DANGER_DEPTH

## Movement multiplier an ant brain can apply in water (1 = dry, ~0.35 when submerged).
func wade_factor(c: Vector2i) -> float:
	return lerpf(1.0, 0.35, clampf(water_at(c), 0.0, 1.0))

func is_drain(c: Vector2i) -> bool:
	return world.in_bounds(c) and _kind[world.idx(c)] == K_DRAIN

func gutter_dir(c: Vector2i) -> int:
	return gutters.get(world.idx(c), 0) if world.in_bounds(c) else 0

## Total water mass in open cells at or below row y0 (e.g. "water in the tunnels").
func mass_below(y0: int) -> float:
	var s := 0.0
	var m := world.water
	for i in range(maxi(y0, 0) * _w, _w * _h):
		s += m[i]
	return s

## Mass per sim-second an open-air pond loses into the ground right now: the full seep
## once the rain stops, tapering in as the rain eases, never less than rain_soak.
func _open_seep() -> float:
	if rain_rate < 0.05:
		return open_seep_rate
	return maxf(rain_soak, open_seep_rate * clampf(1.0 - rain_rate / 0.35, 0.0, 1.0))

## The open cells inside `box` that water in the cells `from` could run to, or come from: `from` and all open
## ground joined to it. (Ants step past a corner where two tiles meet, water does not.) Stops once it finds `to`.
func joined(from: Array[Vector2i], box: Rect2i, to := Vector2i(-1, -1)) -> Dictionary:
	var seen := {}
	for c in from:
		if world.is_open(c) and box.has_point(c):
			seen[c] = true
	var todo := seen.keys()
	var next := 0
	while next < todo.size() and not seen.has(to):   # (nearest first: `to` is often close, and a colony can be deep)
		var c: Vector2i = todo[next]
		next += 1
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and box.has_point(n) and world.is_open(n):
				seen[n] = true
				todo.append(n)
	return seen

## Fill of a drain's soak tank, 0..1.
func drain_fill(c: Vector2i) -> float:
	if not world.in_bounds(c):
		return 0.0
	return drain_store.get(world.idx(c), 0.0) / tank_cap

## A cell inside the ground (a tunnel), as opposed to open sky over the surface.
## A column is underground below its own roof, and a narrow shaft is underground once
## it is below the ground on both sides (within a few columns). Lake water lying on a
## stepped valley floor is not.
func is_underground(x: int, y: int) -> bool:
	return y >= world.surface_y and y >= _under[x]

## Water mass inside tunnels (excludes surface puddles and lakes; with scan_rows set, also the still
## water sealed in deep caves below it, and without the cells in `but`: idx -> true).
func mass_underground(but := {}) -> float:
	var s := 0.0
	var m := world.water
	var y_end := _h if scan_rows <= 0 else mini(scan_rows, _h)
	var span := _w - 2
	# row-major with dry rows skipped natively (a tall world's bore is thousands of dry rows)
	for y in range(world.surface_y, y_end):
		var row := y * _w
		if m.slice(row + 1, row + _w - 1).count(0.0) == span:
			continue
		for x in range(1, _w - 1):
			if y >= _under[x] and not but.has(row + x):
				s += m[row + x]
	return s

func total_mass() -> float:
	return mass_below(0)

# ---------------------------------------------------------------- editing

## Add (or with negative amount, remove) water mass at a cell.
func add_water(c: Vector2i, amount: float) -> void:
	if not world.is_open(c):
		return
	var m := world.water
	var i := world.idx(c)
	m[i] = maxf(0.0, m[i] + amount)
	world.water = m
	_wake_around(i)

func add_drain(c: Vector2i, rate: float = DEFAULT_DRAIN_RATE) -> bool:
	if not world.is_open(c) or _kind[world.idx(c)] != K_NONE:
		return false
	var i := world.idx(c)
	drains[i] = rate
	drain_flow[i] = 0.0
	drain_store[i] = 0.0
	_kind[i] = K_DRAIN
	world.set_flag(c, WorldData.FLAG_STRUCTURE, true)
	_wake_around(i)
	structures_changed.emit()
	return true

func add_gutter(c: Vector2i, dir: int) -> bool:
	if not world.is_open(c) or _kind[world.idx(c)] != K_NONE:
		return false
	var i := world.idx(c)
	gutters[i] = 1 if dir >= 0 else -1
	_kind[i] = K_GUTTER_R if dir >= 0 else K_GUTTER_L
	world.set_flag(c, WorldData.FLAG_STRUCTURE, true)
	_wake_around(i)
	structures_changed.emit()
	return true

## A sump pit at an open cell: water reaching it soaks away at `rate` mass per sim-second.
func add_pit(c: Vector2i, rate: float) -> void:
	if not world.is_open(c):
		return
	var i := world.idx(c)
	pits[i] = rate
	pit_flow[i] = 0.0
	_wake_around(i)

func is_pit(c: Vector2i) -> bool:
	return world.in_bounds(c) and pits.has(world.idx(c))

func remove_structure(c: Vector2i) -> bool:
	if not world.in_bounds(c):
		return false
	var i := world.idx(c)
	if _kind[i] == K_NONE:
		return false
	_kind[i] = K_NONE
	drains.erase(i)
	drain_flow.erase(i)
	drain_store.erase(i)
	tank_dir.erase(i)
	gutters.erase(i)
	world.set_flag(c, WorldData.FLAG_STRUCTURE, false)
	_wake_around(i)
	structures_changed.emit()
	return true

## Tile c is open now. A drain whose tank lay in that rock (three tiles deep from the grate, or from the edge
## of the shaft it hangs in and then three high: what FluidTools asks for) has nothing to hold it, and is gone.
func _dig_up_tanks(c: Vector2i) -> void:
	for i: int in drains.keys():
		if _tank_lies_in(i, c):
			var cell := Vector2i(i % _w, i / _w)
			remove_structure(cell)
			_emit("fluid_removed", {"tool": "cistern" if keep_tanks else "drain", "cell": cell})

func _tank_lies_in(i: int, c: Vector2i) -> bool:
	var d: Vector2i = tank_dir.get(i, Vector2i(0, 1))
	var edge := Vector2i(i % _w, i / _w)
	if absi(c.y - edge.y) > 3:
		return false
	while d.y == 0 and edge + d != c and world.is_open(edge + d):
		edge += d
	var at := c - edge
	var deep := at.x * d.x + at.y * d.y
	return deep >= 1 and deep <= 3 and absi(at.x * d.y + at.y * d.x) <= absi(d.x)

## A tank lies in the rock of tile c: dug away, it would take its drain along (_dig_up_tanks).
func is_tank_rock(c: Vector2i) -> bool:
	for i: int in drains:
		if _tank_lies_in(i, c):
			return true
	return false

func _on_tile_changed(c: Vector2i) -> void:
	var i := world.idx(c)
	if world.tiles[i] == Tiles.AIR:
		_dig_up_tanks(c)
	if world.tiles[i] != Tiles.AIR:
		if _kind[i] != K_NONE:
			remove_structure(c)
		pits.erase(i)
		pit_flow.erase(i)
		# a wall was built into water: push the water out (up first, then sideways)
		var m := world.water
		var v := m[i]
		if v > 0.0:
			m[i] = 0.0
			var targets: Array[int] = []
			for d in [-_w, -1, 1, _w]:
				var j: int = i + d
				if j >= 0 and j < m.size() and world.tiles[j] == Tiles.AIR:
					targets.append(j)
			for j in targets:
				m[j] += v / targets.size()
			world.water = m
		wet[i] = maxf(wet[i], 0.0)
	elif _frozen_row(c.y):
		for j in [i - 1, i + 1, i - _w, i + _w]:
			if j >= 0 and j < _loose.size() and world.water[j] > 0.0:
				_loose[j] = 1
	_refresh_rain_cells()
	_wake_around(i)

# ---------------------------------------------------------------- stepping

func _physics_process(delta: float) -> void:
	if world == null or paused:
		return
	_acc += delta * time_scale
	var dt := 1.0 / SIM_HZ
	var n := 0
	var t0 := Time.get_ticks_usec()
	while _acc >= dt and n < 6:
		_acc -= dt
		step(dt)
		n += 1
	frame_usec = Time.get_ticks_usec() - t0
	if n == 6:
		_acc = 0.0

## One fixed simulation step.
func step(dt: float) -> void:
	steps += 1
	var w := _w
	var h := _h
	var t := world.tiles
	var kind := _kind
	var m := world.water
	var nw := m.duplicate()
	var active := _next
	_next = PackedInt32Array()
	_stamp += 1
	var touched := PackedInt32Array()
	var air := Tiles.AIR
	var hf := _hflow
	var hfn := PackedFloat32Array()
	hfn.resize(w * h)
	var vfn := PackedFloat32Array()
	vfn.resize(w * h)

	var frz := band.x >= 0
	for i in active:
		var rem: float = m[i]
		if rem <= 0.0 or t[i] != air:
			continue
		var y: int = i / w
		if frz and y >= keep_top and (y < band.x or y > band.y) and _loose[i] == 0:
			continue   # outside the live band: frozen until set_band() wakes it
		var x: int = i - y * w
		var k: int = kind[i]
		var moved := false
		# 1. fall
		if y < h - 1 and k != K_GUTTER_R and k != K_GUTTER_L:
			var b := i + w
			if t[b] == air:
				var mb: float = m[b]
				var f := _stable(rem + mb) - mb
				if f > MIN_FLOW and mb > 0.6:
					# gentler when settling into water: cells feeding one cell from above
					# and below at once would otherwise overshoot into a checkerboard
					f *= 0.5 if mb < 0.5 else 0.3
				f = clampf(f, 0.0, minf(MAX_SPEED, rem))
				if f > 0.0:
					nw[i] -= f
					nw[b] += f
					rem -= f
					vfn[i] = f
					if f > EPS:
						touched.append(b)
						moved = true
		# 2. spread sideways
		if rem > 0.0:
			if k == K_GUTTER_R or k == K_GUTTER_L:
				# gutter: everything slides toward its low end
				var j := i + (1 if k == K_GUTTER_R else -1)
				if t[j] == air:
					var f := minf(rem, maxf(0.0, MAX_MASS - m[j]) * 0.9 + 0.05)
					if f > 0.0:
						nw[i] -= f
						nw[j] += f
						rem -= f
						# launch it with momentum so the diverted water keeps running
						if j > i:
							hfn[i] = f
						else:
							hfn[j] = -f
						if f > EPS:
							touched.append(j)
							moved = true
				# channel end runs into a wall: the overflow spills down off its end. Where it
				# feeds a tunnel, a full tunnel backs water up over the trough instead (the
				# trough is a floor across the shaft), so a slope never leaks past itself
				if rem > 0.0 and t[j] != air and y < h - 1:
					var b := i + w
					if t[b] == air:
						var f := clampf(_stable(rem + m[b]) - m[b], 0.0, rem) * 0.5
						if f > 0.0:
							nw[i] -= f
							nw[b] += f
							rem -= f
							if f > EPS:
								touched.append(b)
								moved = true
			else:
				# level difference plus carried momentum (flux across each edge from last step):
				# moving water keeps moving, so sheets run off slopes and waves slosh.
				var mi: float = m[i]
				var fl := 0.0
				var fr := 0.0
				# a neighbour with nothing holding it up (open air or a falling stream below)
				# pushes back with almost no pressure: water beside an emptying shaft pours
				# into it instead of standing as a wall next to the falling column
				if x > 0:
					var l := i - 1
					if t[l] == air and kind[l] != K_GUTTER_R:
						var ml: float = m[l]
						if y < h - 1 and t[l + w] == air and m[l + w] < 0.95:
							ml *= UNSUPPORTED
						fl = (mi - ml) * SIDE_RATE - (hf[l] * 0.5 + (hf[l - 1] + hf[i]) * 0.25) * MOMENTUM
				if x < w - 1:
					var r := i + 1
					if t[r] == air and kind[r] != K_GUTTER_L:
						var mr: float = m[r]
						if y < h - 1 and t[r + w] == air and m[r + w] < 0.95:
							mr *= UNSUPPORTED
						fr = (mi - mr) * SIDE_RATE + (hf[i] * 0.5 + (hf[i - 1] + hf[r]) * 0.25) * MOMENTUM
				fl = maxf(fl, 0.0)
				fr = maxf(fr, 0.0)
				var tot := fl + fr
				if tot > rem:
					var sc := rem / tot
					fl *= sc
					fr *= sc
				if fl > 0.0:
					nw[i] -= fl
					nw[i - 1] += fl
					hfn[i - 1] = -fl
					rem -= fl
					if fl > EPS:
						touched.append(i - 1)
						moved = true
				if fr > 0.0:
					nw[i] -= fr
					nw[i + 1] += fr
					hfn[i] = fr
					rem -= fr
					if fr > EPS:
						touched.append(i + 1)
						moved = true
		# 3. pressure pushes up
		if rem > 0.0 and y > 0:
			var a := i - w
			var ka: int = kind[a]
			if t[a] == air and ka != K_GUTTER_R and ka != K_GUTTER_L:
				var f := rem - _stable(rem + m[a])
				if f > MIN_FLOW:
					f *= 0.3
				f = clampf(f, 0.0, minf(MAX_SPEED, rem))
				if f > 0.0:
					nw[i] -= f
					nw[a] += f
					if f > EPS:
						touched.append(a)
						moved = true
		if moved:
			touched.append(i)

	_level_rows(nw, active, touched)

	# drains: suction is shared by the grate cell and the cells beside/above it, so the
	# pool funnels down smoothly instead of a hole being punched under the water
	for i in drains:
		# the tank seeps away; the grate takes no more than the tank can hold
		var store: float = drain_store[i] if keep_tanks else maxf(drain_store[i] - DRAIN_SOAK * dt, 0.0)
		var cap: float = maxf(minf(drains[i] * dt, tank_cap - store), 0.0)
		var total := 0.0
		for j in [i, i - 1, i + 1]:
			if t[j] != air or nw[j] <= 0.0:
				continue
			var share := cap * (0.5 if j == i else 0.25)
			var take := minf(nw[j], share)
			if take > 0.0:
				nw[j] -= take
				total += take
				touched.append(j)
		total_drained += total
		drain_store[i] = store + total
		drain_flow[i] = lerpf(drain_flow[i], total / dt, 0.08)

	# natural sumps: the lowest cell of each body of tunnel water seeps into the ground
	if sump_rate > 0.0:
		if steps % SUMP_EVERY == 0:
			_find_sumps(nw)
		for i in sumps:
			var take := minf(nw[i], sumps[i] * dt)
			if take > 0.0:
				nw[i] -= take
				total_seeped += take
				touched.append(i)
	elif not sumps.is_empty():
		sumps.clear()

	# sump pits: the pit cell and the water resting right over it soak away fast
	for i in pits:
		var total := 0.0
		var cap: float = pits[i] * dt
		for j in [i, i - w]:
			if t[j] != air or nw[j] <= 0.0 or cap <= 0.0:
				continue
			var take := minf(nw[j], cap)
			nw[j] -= take
			cap -= take
			total += take
			touched.append(j)
		total_seeped += total
		pit_flow[i] = lerpf(pit_flow.get(i, 0.0), total / dt, 0.08)

	# rain
	if rain_rate > 0.0:
		for x in w:
			var ri := _rain_cell[x]
			if ri < 0:
				continue
			var a := rain_rate * rain_profile[x] * dt
			nw[ri] += a
			total_rained += a
			touched.append(ri)

	_housekeeping(nw, dt, touched)

	# wake changed cells and their wet neighbours for the next step
	var stamp := _stamp
	var mark := _mark
	var nxt := _next
	var nmax := w * h
	var tm := _tmark
	for i in touched:
		if tm[i] == stamp:
			continue
		tm[i] = stamp
		if frz and _loose[i] == 1:   # loose water carries on into the cells it runs to
			for j in [i - 1, i + 1, i - w, i + w]:
				if j >= 0 and j < nmax and nw[j] > 0.0 and _frozen_row(j / w):
					_loose[j] = 1
			if nw[i] <= 0.0:
				_loose[i] = 0
		if mark[i] != stamp and nw[i] > 0.0:
			mark[i] = stamp
			nxt.append(i)
		var j := i - 1
		if j >= 0 and mark[j] != stamp and nw[j] > 0.0:
			mark[j] = stamp
			nxt.append(j)
		j = i + 1
		if j < nmax and mark[j] != stamp and nw[j] > 0.0:
			mark[j] = stamp
			nxt.append(j)
		j = i - w
		if j >= 0 and mark[j] != stamp and nw[j] > 0.0:
			mark[j] = stamp
			nxt.append(j)
		j = i + w
		if j < nmax and mark[j] != stamp and nw[j] > 0.0:
			mark[j] = stamp
			nxt.append(j)
	_tmark = tm
	_next = nxt
	_mark = mark
	_hflow = hfn
	vflow = vfn
	world.water = nw

## Finds the low point of every connected body of tunnel water (4-neighbour flood fill over
## wet underground cells) and sets its seep: the deepest wet cell resting on natural ground,
## the one nearest the middle of that bottom row. Bodies resting only on built walls, bedrock
## or a structure keep their water.
func _find_sumps(nw: PackedFloat32Array) -> void:
	sumps.clear()
	var w := _w
	var t := world.tiles
	var seen := _lmark
	_stamp += 1
	var st := _stamp
	var stack := PackedInt32Array()
	var y_end := _h - 1 if scan_rows <= 0 else mini(scan_rows, _h - 1)
	var span := w - 2
	for y in range(world.surface_y, y_end):
		if nw.slice(y * w + 1, y * w + w - 1).count(0.0) == span:
			continue   # a dry row (most of a tall world): skipped natively
		for x in range(1, w - 1):
			if y < _under[x]:
				continue
			var i0 := y * w + x
			if seen[i0] == st or nw[i0] < 0.02 or t[i0] != Tiles.AIR:
				continue
			seen[i0] = st
			stack.append(i0)
			var low := -1
			var lows := PackedInt32Array()
			var mass := 0.0
			var walls := 0.0          # porous natural-earth wall faces wetted below deep_seep_row
			var ok := seep_ok.is_empty()
			while not stack.is_empty():
				var i := stack[stack.size() - 1]
				stack.resize(stack.size() - 1)
				mass += nw[i]
				var cy := i / w
				var b := i + w
				var ft := t[b]
				if deep_seep_row >= 0 and cy >= deep_seep_row and nw[i] > 0.3:
					for sj in [i - 1, i + 1]:
						var wt: int = t[sj]
						if wt != Tiles.AIR and wt != Tiles.BUILT_WALL and wt != Tiles.BEDROCK:
							walls += soak_factor(wt)
					if not ok:
						ok = seep_ok.has(Vector2i(i - cy * w, cy))
				if ft != Tiles.AIR and ft != Tiles.BUILT_WALL and ft != Tiles.BEDROCK and _kind[i] == K_NONE:
					if cy > low:
						low = cy
						lows.clear()
					if cy == low:
						lows.append(i)
				for j in [i - 1, i + 1, i - w, b]:
					if j < w or j >= w * (_h - 1) or seen[j] == st or t[j] != Tiles.AIR or nw[j] < 0.02:
						continue
					var jx: int = j % w
					if jx <= 0 or jx >= w - 1 or not is_underground(jx, j / w):
						continue
					seen[j] = st
					stack.append(j)
			if lows.is_empty():
				continue
			# a body whose bottom is still being reached by falling water has no settled low
			# point yet: its low point is wherever it lands, still the deepest row
			# the most absorbent floor along that bottom row (loam before clay), middle-most
			var best := -1.0
			var cand := PackedInt32Array()
			for li in lows:
				var sf := soak_factor(t[li + w])
				if sf > best + 0.001:
					best = sf
					cand.clear()
				if absf(sf - best) <= 0.001:
					cand.append(li)
			var pick := cand[cand.size() / 2]
			var floor_t := t[pick + w]
			var rate := sump_rate * soak_factor(floor_t) * clampf(0.35 + mass / 40.0, 0.35, 1.6)
			if deep_seep_row >= 0 and ok:
				var py := pick / w
				rate *= 1.0 + maxf(0.0, float(py - deep_seep_row)) / deep_seep_span
				rate += wall_seep * walls
				rate = minf(rate, mass * 0.25 + 0.05)   # never faster than a quarter of the body per sim-second
			sumps[pick] = rate
	_lmark = seen

## How readily a floor of tile type t lets standing water soak away (loam 1, clay holds water).
static func soak_factor(t: int) -> float:
	match t:
		Tiles.SOIL, Tiles.ROOT, Tiles.FUNGUS:
			return 1.0
		Tiles.CLAY:
			return 0.35
		Tiles.GRANITE:
			return 0.25
	return 0.5

## Total natural seep right now (mass / sim-second), for HUDs.
func sump_flow() -> float:
	var s := 0.0
	for i in sumps:
		s += sumps[i]
	return s

## Room left in all drains' soak tanks (mass).
## With working_only, only drains that are swallowing water right now count.
func drain_room(working_only := false) -> float:
	var s := 0.0
	for i in drain_store:
		if working_only and drain_flow.get(i, 0.0) < 0.1:
			continue
		s += maxf(tank_cap - drain_store[i], 0.0)
	return s

## Water held in all tanks (cisterns).
func tank_total() -> float:
	var s := 0.0
	for i in drain_store:
		s += drain_store[i]
	return s

## Take up to `amount` out of the tank of drain idx `i` (a garden drinking a cistern); returns what it got.
func take_from_tank(i: int, amount: float) -> float:
	var have: float = drain_store.get(i, 0.0)
	var got := minf(have, maxf(amount, 0.0))
	if got > 0.0:
		drain_store[i] = have - got
		_wake_around(i)   # a full tank that backed water up can swallow again
	return got

## Total drain intake right now (smoothed, mass / sim-second), for HUDs.
func drain_flow_total() -> float:
	var s := 0.0
	for i in drain_flow:
		s += drain_flow[i]
	return s

## Pressure levelling: in a real pool the free surface is flat because pressure
## evens it out far faster than cell-to-cell flow can carry water across.
## Every step, each connected stretch of resting surface cells is pulled most of
## the way to one common surface height. A stretch may step up or down one row
## between neighbouring columns (a pool whose top row is part-drained still
## levels across), but never over a solid step, so spills off ledges stay real
## falls. Columns at a stretch's ends holding far less than their neighbour are
## the advancing front and are left to the normal flow, so a spreading sheet
## still visibly travels. Mass is conserved exactly.
func _level_rows(nw: PackedFloat32Array, active: PackedInt32Array, touched: PackedInt32Array) -> void:
	var lm := _lmark
	var stamp := _stamp
	var w := _w
	var t := world.tiles
	var cells := PackedInt32Array()
	for i0 in active:
		if lm[i0] == stamp:
			continue
		var i := _surface_of(nw, i0)
		if i < 0 or lm[i] == stamp:
			continue
		cells.clear()
		cells.append(i)
		lm[i] = stamp
		# grow left, then right
		for dir in [-1, 1]:
			var cur := i
			while true:
				var nx := _neighbour_surface(nw, cur, dir)
				if nx < 0 or lm[nx] == stamp:
					break
				lm[nx] = stamp
				if dir < 0:
					cells.insert(0, nx)
				else:
					cells.append(nx)
				cur = nx
		var n := cells.size()
		if n < 2:
			continue
		# surface height of each column (rows counted upward) and how far it may move
		var lv := PackedFloat32Array()
		var up := PackedFloat32Array()
		var dn := PackedFloat32Array()
		lv.resize(n)
		up.resize(n)
		dn.resize(n)
		var lo := INF
		var hi := -INF
		for k in n:
			var c := cells[k]
			var m: float = nw[c]
			lv[k] = float(_h - c / w) + m
			var a := c - w
			up[k] = (1.0 - m) + (0.9 if t[a] == Tiles.AIR and _kind[a] != K_GUTTER_L and _kind[a] != K_GUTTER_R else 0.0)
			up[k] = maxf(up[k], 0.0)
			var b := c + w
			dn[k] = m + (minf(nw[b], 1.0) * 0.9 if t[b] == Tiles.AIR else 0.0)
			lo = minf(lo, lv[k])
			hi = maxf(hi, lv[k])
		if hi - lo < 0.002:
			continue
		# common level T with sum of clamped changes = 0 (bisection; monotone in T)
		var t_lo := lo
		var t_hi := hi
		for _it in 14:
			var mid := (t_lo + t_hi) * 0.5
			var s := 0.0
			for k in n:
				s += clampf(mid - lv[k], -dn[k], up[k])
			if s > 0.0:
				t_hi = mid
			else:
				t_lo = mid
		var target := (t_lo + t_hi) * 0.5
		var deltas := PackedFloat32Array()
		deltas.resize(n)
		var sum := 0.0
		for k in n:
			deltas[k] = clampf(target - lv[k], -dn[k], up[k]) * LEVEL_RATE
			sum += deltas[k]
		# bisection leaves a tiny residual: take it from the largest donor
		var big := 0
		for k in n:
			if deltas[k] < deltas[big]:
				big = k
		deltas[big] -= sum
		for k in n:
			var d := deltas[k]
			if absf(d) < EPS * 0.25:
				continue
			var c := cells[k]
			var m: float = nw[c]
			if d > 0.0:
				var room := maxf(1.0 - m, 0.0)
				if d <= room or t[c - w] != Tiles.AIR:
					nw[c] = m + d
				else:
					nw[c] = m + room
					nw[c - w] += d - room
					touched.append(c - w)
			else:
				if -d <= m or t[c + w] != Tiles.AIR:
					nw[c] = m + d
				else:
					nw[c] = 0.0
					nw[c + w] += m + d
					touched.append(c + w)
			touched.append(c)
	_lmark = lm

## The resting surface cell of the column holding cell i (i itself, or the cell just
## above/below it), or -1 when that water is falling, buried or absent.
func _surface_of(nw: PackedFloat32Array, i: int) -> int:
	if _is_surface(nw, i):
		return i
	if i >= _w and _is_surface(nw, i - _w):
		return i - _w
	if i < _w * (_h - 1) and _is_surface(nw, i + _w):
		return i + _w
	return -1

## Surface cell of the next column over that is hydraulically joined to surface c.
func _neighbour_surface(nw: PackedFloat32Array, c: int, dir: int) -> int:
	var t := world.tiles
	var j := c + dir
	var x := j % _w
	if x <= 0 or x >= _w - 1:
		return -1
	var m: float = nw[c]
	# same row
	if _is_surface(nw, j):
		# a thin sheet creeping out over dry floor is the front: leave it to the flow
		if t[j + _w] != Tiles.AIR and nw[j] < m * FRONT_FRAC and m < 0.98:
			return -1
		return j
	# neighbour's surface one row up: joined through our row, which must be water there
	if t[j] == Tiles.AIR and nw[j] >= 0.95 and _is_surface(nw, j - _w):
		return j - _w
	# one row down: joined through the row below us, which must be water (not floor)
	if t[c + _w] == Tiles.AIR and t[j] == Tiles.AIR and _is_surface(nw, j + _w):
		return j + _w
	return -1

## A resting surface cell: open, wet, sitting on a floor or a full cell, with only
## air, a ceiling or falling water above it.
func _is_surface(nw: PackedFloat32Array, i: int) -> bool:
	if i < _w or i >= _w * (_h - 1):
		return false
	var t := world.tiles
	if t[i] != Tiles.AIR or nw[i] < 0.002:
		return false
	var k := _kind[i]
	if k == K_GUTTER_L or k == K_GUTTER_R:
		return false
	var b := i + _w
	if t[b] == Tiles.AIR:
		var kb := _kind[b]
		if kb == K_GUTTER_L or kb == K_GUTTER_R or nw[b] < 0.95:
			return false
	var u := i - _w
	if t[u] != Tiles.AIR or nw[u] < 0.002:
		return true
	# water above that rests on this cell is the real surface; falling water is not
	return nw[i] < 0.95

## Edge flux blurred with its neighbouring edges: keeps the momentum of real currents
## but cancels the cell-to-cell zigzag mode that pure momentum would sustain.
static func _smooth_flux(hf: PackedFloat32Array, e: int) -> float:
	return hf[e] * 0.5 + (hf[e - 1] + hf[e + 1]) * 0.25

## Mass the lower of two stacked cells holds when they share `total` (slight compression).
static func _stable(total: float) -> float:
	if total <= MAX_MASS:
		return MAX_MASS
	elif total < 2.0 * MAX_MASS + MAX_COMPRESS:
		return (MAX_MASS * MAX_MASS + total * MAX_COMPRESS) / (MAX_MASS + MAX_COMPRESS)
	return (total + MAX_COMPRESS) * 0.5

## Rolling slow scan over a few rows per step: soil absorption, drying, damp walls,
## flood events. Covers the whole grid every SCAN_STEPS steps.
func _housekeeping(nw: PackedFloat32Array, dt: float, touched: PackedInt32Array) -> void:
	var w := _w
	var hh := _h if scan_rows <= 0 else clampi(scan_rows, 1, _h)
	var rows := ceili(float(hh) / SCAN_STEPS)
	var sdt := dt * SCAN_STEPS
	var t := world.tiles
	if _scan_row >= hh:
		_scan_row = 0
	var span := w - 2
	for _r in rows:
		var y := _scan_row
		_scan_row = (_scan_row + 1) % hh
		var r0 := y * w + 1
		if _frozen_row(y):
			continue
		if nw.slice(r0, r0 + span).count(0.0) == span and wet.slice(r0, r0 + span).count(0.0) == span and flooded.slice(r0, r0 + span).count(0) == span:
			continue   # nothing wet or watery in this row: nothing to dry, seep or wake
		for x in range(1, w - 1):
			var i := y * w + x
			if t[i] != Tiles.AIR:
				var wv := wet[i]
				if wv > 0.0:
					wet[i] = maxf(0.0, wv - DRY_RATE * sdt)
					# dampness creeps a little way into neighbouring earth (visual only)
					if wv > 0.25 and t[i] != Tiles.BEDROCK:
						for j in [i + w, i - 1, i + 1, i - w]:
							if j >= 0 and j < nw.size() and t[j] != Tiles.AIR and t[j] != Tiles.BEDROCK:
								wet[j] = maxf(wet[j], wv * 0.6)
				continue
			var v: float = nw[i]
			if v < 0.004:
				if flooded[i] == 1:
					_unflood(i)
				continue
			var on_floor := y < _h - 1 and t[i + w] != Tiles.AIR
			# safety net: a sleeping cell next to room it could flow into is woken, so
			# no wall of water can stand beside open air whatever put it to sleep
			if not on_floor and y < _h - 1 and nw[i + w] < 0.95:
				touched.append(i)
			elif (t[i - 1] == Tiles.AIR and nw[i - 1] < v - 0.05) or (t[i + 1] == Tiles.AIR and nw[i + 1] < v - 0.05):
				touched.append(i)
			if on_floor:
				var take := 0.0
				if v < FILM_MASS:
					# a last thin film on a floor dries off instead of lingering as a sheen
					take = minf(v, FILM_DRY * sdt * (1.0 if rain_rate < 0.05 else 0.2))
				elif _open_seep() > 0.0 and not is_underground(x, y) and t[i + w] != Tiles.BUILT_WALL and t[i + w] != Tiles.BEDROCK:
					# open-air ponds soak into the ground once the rain stops. The loss is
					# taken off the top of the column, so the pond's level sinks smoothly
					# instead of a hole opening at its floor (which read as falling water)
					wet[i + w] = 1.0
					var top := i
					while top - w >= 0 and t[top - w] == Tiles.AIR and nw[top - w] > 0.004:
						top -= w
					if top != i:
						var tk := minf(nw[top], _open_seep() * sdt)
						nw[top] -= tk
						total_absorbed += tk
						touched.append(top)
						continue
					take = minf(v, _open_seep() * sdt)
				if take > 0.0:
					nw[i] -= take
					v -= take
					total_absorbed += take
					touched.append(i)
					if v < 0.004:
						continue
			# walls touching water get damp; soil soaks a little up
			for j in [i + w, i - 1, i + 1, i - w]:
				if j < 0 or j >= nw.size():
					continue
				var tj := t[j]
				if tj == Tiles.AIR:
					continue
				if tj == Tiles.SOIL or tj == Tiles.FUNGUS or tj == Tiles.ROOT:
					var room := (1.0 - wet[j]) * SOIL_CAP
					var take := minf(minf(v, ABSORB_RATE * sdt), room)
					if take > 0.0 and j != i - w:
						nw[i] -= take
						v -= take
						total_absorbed += take
						wet[j] += take / SOIL_CAP
						touched.append(i)
					wet[j] = maxf(wet[j], minf(1.0, v * 2.0))
				else:
					wet[j] = maxf(wet[j], minf(0.8, v * 1.5))
			# flood bookkeeping (underground only, not puddles/lakes under open sky)
			if is_underground(x, y):
				if flooded[i] == 0 and v >= FLOOD_ON:
					flooded[i] = 1
					flooded_count += 1
					_emit("flooded", {"cell": Vector2i(x, y), "depth": depth_at_mass(nw, x, y)})
				elif flooded[i] == 1 and v < FLOOD_OFF:
					_unflood(i)
			elif flooded[i] == 1:
				_unflood(i)   # a roof was dug away: this is open-air water now

## The Game autoload, looked up dynamically so the sim also runs in bare test harnesses.
static func _game() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Game") if tree else null

func _emit(kind: String, data: Dictionary) -> void:
	var g := _game()
	if g:
		g.call("emit_event", kind, data)

func _unflood(i: int) -> void:
	flooded[i] = 0
	flooded_count -= 1
	_emit("flood_cleared", {"cell": Vector2i(i % _w, i / _w)})

func depth_at_mass(nw: PackedFloat32Array, x: int, y: int) -> float:
	var d := 0.0
	var yy := y
	while yy >= 0:
		var i := yy * _w + x
		if world.tiles[i] != Tiles.AIR or nw[i] < 0.02:
			break
		d += minf(nw[i], 1.0)
		if nw[i] < 0.9:
			break
		yy -= 1
	return d

## Rain lands in the open cell just above the ground in each column (or at the
## surface line if the column opens into a tunnel — the sim then pours it down).
func _refresh_rain_cells() -> void:
	for x in _w:
		_rain_cell[x] = -1
		var y := 0
		while y < _h and world.tiles[y * _w + x] == Tiles.AIR:
			y += 1
		_ground[x] = y
		if x == 0 or x == _w - 1:
			continue
		y = mini(y - 1, world.surface_y - 1)
		if y >= 0:
			_rain_cell[x] = y * _w + x
	for x in _w:
		var lo_l := _h
		var lo_r := _h
		for d in range(1, 5):
			if x - d >= 0:
				lo_l = mini(lo_l, _ground[x - d])
			if x + d < _w:
				lo_r = mini(lo_r, _ground[x + d])
		_under[x] = mini(_ground[x], maxi(lo_l, lo_r))

func _wake(i: int) -> void:
	if i >= 0 and i < _mark.size() and _mark[i] != _stamp:
		_mark[i] = _stamp
		_next.append(i)

func _wake_around(i: int) -> void:
	for j in [i, i - 1, i + 1, i - _w, i + _w, i - _w - 1, i - _w + 1, i + _w - 1, i + _w + 1]:
		_wake(j)
