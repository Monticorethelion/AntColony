class_name FluidWaterView
extends Node2D
## Water renderer for FluidSim. Everything is one triangle batch per frame:
##  - pooled water as one quad per column run, its top edge a smooth surface
##    (vertex heights averaged with neighbouring columns) with gentle waves and
##    ripples, depth-tinted from bright surface to dark deep water,
##  - shimmering surface highlight line,
##  - falling water as one continuous ribbon per column that starts at the lip it
##    spills from and thins as it falls, thin trickles as drips; foam, mist,
##    wavelets and splash droplets where streams land,
##  - water sliding down slope troughs.

var world: WorldData
var sim: FluidSim

const VIS := 0.012
## Water colour is a function of depth below the surface of the connected body of water
## a cell belongs to (not of the column run it is drawn in), so a flooded shaft and the
## tunnels it joins are one body of the same water: bright at the free surface, a mid
## blue in a band under it, settling to DEEP further down.
const SURF := Color(0.33, 0.66, 0.86, 0.88)
const MIDC := Color(0.17, 0.45, 0.72, 0.9)
const DEEP := Color(0.11, 0.34, 0.62, 0.93)
const STREAM := Color(0.62, 0.84, 0.97, 0.82)
const BAND_PX := 40.0     ## surface band: SURF -> MIDC
const DEPTH_PX := 240.0   ## by this depth the water is DEEP
const SUBMERGED := 0.35   ## mean mass of a cell and its vertical neighbours that counts as inside a body

var _t := 0.0
var _dt := 0.016
var _ripple := PackedFloat32Array()
var _ripple_v := PackedFloat32Array()
var _p_pos := PackedVector2Array()
var _p_vel := PackedVector2Array()
var _p_life := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _sw := PackedFloat32Array()   ## smoothed stream width per column
var _sw_t := PackedFloat32Array() ## when that column last had a stream

# triangle batch being built in _draw
var _cls := PackedByteArray()   ## per-cell class for this frame: 0 dry, 1 pooled, 2 falling
var _cprev := PackedByteArray() ## last frame's class (hysteresis)
var _ccnt := PackedByteArray()  ## per-cell leaky "falling" score 0..255 (hysteresis)
var _body := PackedInt32Array() ## connected body id of each pooled cell this frame (-1 none)
var _bsurf := PackedFloat32Array()  ## per body: pixel y of its highest free surface
var _flow := PackedVector2Array()   ## smoothed current per cell (mass/step, +x right, +y down)
var _last_st := []              ## per column: last drawn stream Vector4 (bridges 1-frame gaps)
var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s
	_ripple.resize(wd.width + 1)
	_cls.resize(wd.width * wd.height)
	_cprev.resize(wd.width * wd.height)
	_ccnt.resize(wd.width * wd.height)
	_body.resize(wd.width * wd.height)
	_flow.resize(wd.width * wd.height)
	_last_st.resize(wd.width)
	_ripple_v.resize(wd.width + 1)
	_sw.resize(wd.width)
	_sw_t.resize(wd.width)
	_rng.seed = 11

func _process(delta: float) -> void:
	if world == null:
		return
	_t += delta
	_dt = delta
	# 1D ripple field along x (per vertex), damped wave equation
	var n := _ripple.size()
	for i in range(1, n - 1):
		var acc := (_ripple[i - 1] + _ripple[i + 1] - 2.0 * _ripple[i]) * 700.0 - _ripple[i] * 40.0
		acc += (_ripple_v[i - 1] + _ripple_v[i + 1] - 2.0 * _ripple_v[i]) * 12.0  # viscosity kills zigzags
		_ripple_v[i] = (_ripple_v[i] + acc * delta) * (1.0 - 2.5 * delta)
	for i in range(1, n - 1):
		_ripple[i] = clampf(_ripple[i] + _ripple_v[i] * delta, -2.0, 2.0)
	# splash particles
	var j := 0
	for i in _p_pos.size():
		var life := _p_life[i] - delta
		if life <= 0.0:
			continue
		var v := _p_vel[i] + Vector2(0, 520) * delta
		var p := _p_pos[i] + v * delta
		var c := WorldData.pos_to_cell(p)
		# droplets die on rock or once back in the water (never left drifting inside a lake)
		var wm := world.water[world.idx(c)] if world.in_bounds(c) else 0.0
		if world.is_solid(c) or wm > 0.6 or (wm > 0.25 and v.y > 0):
			continue
		_p_pos[j] = p
		_p_vel[j] = v
		_p_life[j] = life
		j += 1
	_p_pos.resize(j)
	_p_vel.resize(j)
	_p_life.resize(j)
	queue_redraw()

func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	var k := _pts.size()
	_pts.append(a)
	_pts.append(b)
	_pts.append(c)
	_pts.append(d)
	_cols.append(ca)
	_cols.append(cb)
	_cols.append(cc)
	_cols.append(cd)
	_idx.append_array([k, k + 1, k + 2, k, k + 2, k + 3])

func _rect(r: Rect2, c: Color) -> void:
	_quad(r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), c, c, c, c)

## Water in the column just above a drain is a pool being sucked down, not a stream.
func _over_drain(i: int) -> bool:
	if sim.drains.is_empty():
		return false
	var w := world.width
	for k in range(0, 9):
		var j := i + k * w
		for dx in range(-2, 3):
			if sim.drains.has(j + dx):
				return true
	return false

## Drains working this frame: Vector4(centre x px, floor y px, strength 0..1, row).
var _drain_fx: Array[Vector4] = []

## How far (px) a pool's surface is pulled down at x_px by drains under that pool:
## the surface sags into a funnel over each working grate.
func _drain_dip(x_px: float, ytop: int, ybot: int) -> float:
	var d := 0.0
	for e in _drain_fx:
		if ybot < int(e.w) - 1 or ytop > int(e.w):
			continue
		var f := 1.0 - absf(x_px - e.x) / (Tiles.TILE_SIZE * 5.0)
		if f > 0.0:
			d = maxf(d, e.z * Tiles.TILE_SIZE * 1.1 * f * f)
	return d

## Pixel y of the free surface of the pool containing (col, row); NAN if no pooled water there.
func _surf_y(col: int, row: int) -> float:
	if col < 0 or col >= world.width:
		return NAN
	var w := world.width
	if _cls[row * w + col] != 1:
		return NAN
	var r := row
	for _k in 8:
		if r <= 0 or _cls[(r - 1) * w + col] != 1:
			break
		r -= 1
	var mt := minf(world.water[r * w + col], 1.0)
	var below := (r + 1) * w + col
	if r + 1 < world.height and world.tiles[below] == Tiles.AIR and world.water[below] < 1.0 and world.water[below] >= VIS:
		return (r + 2 - minf(mt + world.water[below], 2.0)) * Tiles.TILE_SIZE
	return (r + 1 - mt) * Tiles.TILE_SIZE

func _wave(x_px: float) -> float:
	var vx := clampi(int(round(x_px / Tiles.TILE_SIZE)), 1, _ripple.size() - 2)
	var r := _ripple[vx] * 0.5 + (_ripple[vx - 1] + _ripple[vx + 1]) * 0.25
	return 0.9 * sin(_t * 2.1 + x_px * 0.045) + 0.6 * sin(_t * 3.4 - x_px * 0.11) + r

var draw_usec := 0  ## CPU time of the last _draw (profiling)

func _draw() -> void:
	if world == null:
		return
	var t_start := Time.get_ticks_usec()
	_drain_fx.clear()
	for di in sim.drains:
		var st := clampf(sim.drain_flow.get(di, 0.0) / 3.0, 0.0, 1.0)
		if st > 0.05:
			var dc := Vector2i(di % world.width, di / world.width)
			_drain_fx.append(Vector4((dc.x + 0.5) * Tiles.TILE_SIZE, (dc.y + 1) * Tiles.TILE_SIZE, st, dc.y))
	_pts = PackedVector2Array()
	_cols = PackedColorArray()
	_idx = PackedInt32Array()
	var ts := float(Tiles.TILE_SIZE)
	var w := world.width
	var h := world.height
	var tiles := world.tiles
	var water := world.water
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var tl := WorldData.pos_to_cell(xf * vr.position)
	var br := WorldData.pos_to_cell(xf * vr.end)
	var x0 := maxi(tl.x - 1, 0)
	var x1 := mini(br.x + 1, w - 1)
	var y0 := maxi(tl.y - 1, 0)
	var y1 := mini(br.y + 1, h - 1)

	# --- classify visible cells once: 0 dry, 1 pooled (part of a body), 2 falling, 3 on a slope
	var colwet := PackedByteArray()
	colwet.resize(w)
	# rows above the view are classified too, so a shaft rising out of view still
	# finds the surface of the lake it is connected to
	var ya := maxi(y0 - 16, 0)
	var yb := mini(y1 + 2, h - 1)
	_classify(x0, x1, ya, yb, colwet)
	var cls := _cls

	# --- water, column by column (streams are queued and drawn over the pools)
	var streams: Array[Vector4] = []
	for x in range(x0, x1 + 1):
		if colwet[x] == 0:
			continue
		var y := y0
		while y <= y1:
			var i := y * w + x
			var ci := cls[i]
			if ci == 0 or ci == 3:
				y += 1
				continue
			if ci == 2:
				# one continuous stream per column: bridge the packet gaps the cell sim
				# leaves in free fall, so it reads as a single ribbon of water
				var ytop := y
				var sum := 0.0
				var cnt := 0
				var last := y
				while y <= mini(y1 + 4, h - 2):
					var c2 := cls[y * w + x]
					if c2 == 2:
						sum += water[y * w + x]
						cnt += 1
						last = y
						y += 1
					elif c2 == 0 and tiles[y * w + x] == Tiles.AIR and y - last <= 2:
						y += 1
					else:
						break
				y = last + 1
				# mean over the whole run, packet gaps included: the real density of the flow
				streams.append(Vector4(x, ytop, last, sum / float(last - ytop + 1)))
				continue
			# a run of pooled cells
			var ytop := y
			var free_top := ytop > 0 and tiles[i - w] == Tiles.AIR
			while y + 1 <= h - 1:
				if cls[(y + 1) * w + x] != 1:
					break
				y += 1
			var ybot := y
			_draw_run(x, ytop, ybot, free_top)
			y += 1

	# water sliding down slopes
	for x in range(x0, x1 + 1):
		if colwet[x] == 0:
			continue
		for y in range(y0, y1 + 1):
			if cls[y * w + x] == 3:
				_draw_slope_water(x, y, water[y * w + x])
	# a thin stream the cell sim leaves empty for a frame (packets) keeps drawing for a
	# moment instead of blinking out
	var seen := {}
	for st in streams:
		seen[int(st.x)] = true
		_last_st[int(st.x)] = st
	for x in range(x0, x1 + 1):
		if seen.has(x) or _last_st[x] == null:
			continue
		if _t - _sw_t[x] > 0.12:
			_last_st[x] = null
			continue
		var ls: Vector4 = _last_st[x]
		if world.tiles[int(ls.y) * w + x] == Tiles.AIR and cls[int(ls.y) * w + x] != 1:
			streams.append(Vector4(ls.x, ls.y, ls.z, -ls.w * 0.8))  # negative: a replay
	for st in streams:
		_draw_stream(int(st.x), int(st.y), int(st.z), st.w)

	# --- splash droplets
	for k in _p_pos.size():
		var p := _p_pos[k]
		var c := Color(0.8, 0.92, 1.0, clampf(_p_life[k] * 3.0, 0.0, 0.9))
		_rect(Rect2(p, Vector2(2.2, 2.2)), c)

	if not _idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _idx, _pts, _cols)
	draw_usec = Time.get_ticks_usec() - t_start


var _raw := PackedByteArray()   ## this frame's raw (unfiltered) class per cell

## Three passes over the visible rows:
##  1. raw class from this frame's physics, bottom-up, so a cell is pooled only if it rests
##     on a floor or on pooled water (a heavy stream never reads as floating slabs);
##     A cell over a body whose vertical neighbourhood is mostly water is part of that
##     body, however fast it moves: a shaft running full between a lake and a flooded
##     tunnel moves its water in alternating packets (and even empty cells), never air;
##  2. hysteresis: the drawn class follows the raw class through a leaky score, so packet
##     noise in the cell sim can never make a cell flicker between pool and waterfall.
func _classify(x0: int, x1: int, ya: int, yb: int, colwet: PackedByteArray) -> void:
	var w := world.width
	var h := world.height
	var tiles := world.tiles
	var water := world.water
	var kind := sim._kind
	var vf := sim.vflow
	var has_drains := not sim.drains.is_empty()
	var span := x1 - x0 + 1
	if _raw.size() != w * h:
		_raw.resize(w * h)
	var raw := _raw
	raw.fill(0)
	var prev := _cprev
	var dry_row := PackedByteArray()
	dry_row.resize(h)
	# 1. raw
	for y in range(yb, ya - 1, -1):
		var row := y * w
		if water.slice(row + x0, row + x1 + 1).count(0.0) == span:
			dry_row[y] = 1
			continue
		for x in range(x0, x1 + 1):
			var i := row + x
			if tiles[i] != Tiles.AIR:
				continue
			var m: float = water[i]
			if m < VIS:
				# a full pipe draining moves its water in packets: a cell can be empty for a
				# step with water above and below it. Inside a body it stays body water.
				if y < h - 1 and y > 0 and raw[i + w] & 1 == 1 and raw[i + w] != 3 and water[i - w] > 0.2 and _column_mass(i) >= SUBMERGED:
					raw[i] = 5
				continue
			var k := kind[i]
			if k == FluidSim.K_GUTTER_L or k == FluidSim.K_GUTTER_R:
				raw[i] = 3
				continue
			var b := i + w
			var c := 2
			if y >= h - 1 or tiles[b] != Tiles.AIR:
				c = 1
			else:
				var rb := raw[b]
				if rb == 5:
					rb = 1   # body water below, however it got that class
				if (kind[b] == FluidSim.K_GUTTER_L or kind[b] == FluidSim.K_GUTTER_R) and vf[i] <= 0.12:
					c = 1   # standing on a slope plank (a floor across the shaft), not falling
				elif rb == 1 and m >= 0.9 and vf[i] <= 0.12:
					c = 1   # a full, still cell on body water: the common case, no more checks
				elif rb == 1 and _column_mass(i) >= SUBMERGED:
					# inside a body of water: however fast it moves down, it is a current in
					# standing water. Judged on the cell and its vertical neighbours together:
					# a pipe running full moves its water down in alternating packets.
					# (5 = body water on the strength of this test alone: checked below)
					c = 1 if m >= 0.9 and vf[i] <= 0.12 else 5
				elif vf[i] > 0.12 and not _over_drain(i):
					c = 2   # pouring down out of this cell through air: a stream
				elif y == yb:
					c = 1 if water[b] >= 0.9 else 2
				elif rb == 1 and (water[b] >= 0.9 or (water[b] >= 0.4 and vf[i] <= 0.12)):
					# resting on pool water (a part-drained top row still counts): the pool's
					# surface layer settling, not a spout of water standing on it
					c = 1
				if c == 2 and has_drains and water[b] >= 0.2 and rb == 1 and _over_drain(i):
					c = 1   # a pool being sucked down into a grate: still pool water
			raw[i] = c
		# side by side cells of one shaft share their fate: a thinner column beside body
		# water, itself over body water, is that body too (both sweeps, so it spreads)
		for pass_dir in [1, -1]:
			var xs: int = x0 if pass_dir > 0 else x1
			for _n in span:
				var i := row + xs
				xs += pass_dir
				if raw[i] != 2 or y >= h - 1 or (raw[i + w] != 1 and raw[i + w] != 5):
					continue
				var nb: int = i - pass_dir
				if nb >= row and nb < row + w and (raw[nb] == 1 or raw[nb] == 5) and _column_mass(i) >= SUBMERGED * 0.5:
					raw[i] = 5
	# a moving column counts as body water only if it hangs from body water (or a roof):
	# a slug of water falling down a shaft with open air above it is a falling stream,
	# not a column standing taller than the pool it is joining
	# (two rounds: a run beside one that was just confirmed, e.g. the other half of a
	# two-wide shaft, is confirmed by it)
	for round in 2:
		for x in range(x0, x1 + 1):
			var y := ya
			while y <= yb:
				var i := y * w + x
				if raw[i] != 5:
					y += 1
					continue
				# hangs from a roof or body water above, or its top is part of a wider
				# body (a lake draining down a shaft, a pool filling up)
				var above_ok := y == 0 or tiles[i - w] != Tiles.AIR or raw[i - w] == 1 \
						or (x > 0 and raw[i - 1] == 1) or (x < w - 1 and raw[i + 1] == 1) \
						or _wet_width(raw, i) >= 3
				if not above_ok and round == 0:
					while y <= yb and raw[y * w + x] == 5:
						y += 1
					continue
				while y <= yb and raw[y * w + x] == 5:
					raw[y * w + x] = 1 if above_ok else 2
					y += 1
	# 2. hysteresis into the drawn class (bottom-up again: a pooled cell is never held
	# up over open air, which would float a slab)
	var cls := _cls
	cls.fill(0)
	var sc := _ccnt
	var pooled := PackedInt32Array()
	for y in range(yb, ya - 1, -1):
		if dry_row[y] == 1:
			continue
		var row := y * w
		var any_fall := false
		for x in range(x0, x1 + 1):
			var i := row + x
			var c := raw[i]
			if c == 0:
				continue
			colwet[x] = 1
			if c == 3:
				cls[i] = 3
				continue
			var pc := prev[i]
			if pc == 1 or pc == 2:
				var v := clampi(int(sc[i]) + (60 if c == 2 else -60), 0, 255)
				sc[i] = v
				if pc == 2:
					c = 1 if v < 70 else 2
				else:
					c = 2 if v > 185 else 1
				var b := i + w
				if c == 1 and y < h - 1 and tiles[b] == Tiles.AIR and cls[b] != 1 and cls[b] != 3:
					c = 2
					sc[i] = 255
			else:
				sc[i] = 255 if c == 2 else 0
			cls[i] = c
			if c == 2:
				any_fall = true
		if any_fall:
			# water over a hole in a pool's floor (a shaft mouth, a drain) is still pool
			# water: a short run of falling cells with pool on both sides is drawn as lake,
			# and the stream starts below it (else the lake shows a dark box with ribbons)
			var x := maxi(x0, 1)
			var xe := mini(x1, w - 2)
			while x <= xe:
				if cls[row + x] != 2:
					x += 1
					continue
				var xa := x
				while x <= xe and cls[row + x] == 2:
					x += 1
				var lf := row + xa - 1
				var rt := row + x
				if x - xa <= 4 and cls[lf] == 1 and water[lf] >= 0.6 and cls[rt] == 1 and water[rt] >= 0.6:
					for k in range(xa, x):
						cls[row + k] = 1
		for x in range(x0, x1 + 1):
			if cls[row + x] == 1:
				pooled.append(row + x)
	_cls = cls
	_ccnt = sc
	_cprev = cls.duplicate()
	_label_bodies(pooled, x0, x1, ya, yb)

## Width of the row of body / maybe-body cells (raw 1 or 5) through cell i.
func _wet_width(raw: PackedByteArray, i: int) -> int:
	var w := world.width
	var row := (i / w) * w
	var n := 1
	var j := i - 1
	while j >= row and (raw[j] == 1 or raw[j] == 5):
		n += 1
		j -= 1
	j = i + 1
	while j < row + w and (raw[j] == 1 or raw[j] == 5):
		n += 1
		j += 1
	return n

## Mean water mass of cell i and the open cells up to two above and below it (each capped
## at 1.2): how much of this stretch of the column is water rather than air.
func _column_mass(i: int) -> float:
	var w := world.width
	var water := world.water
	var tiles := world.tiles
	var n := water.size()
	var s := minf(water[i], 1.2)
	var c := 1.0
	var j := i - w
	if j >= 0 and tiles[j] == Tiles.AIR:
		s += minf(water[j], 1.2)
		c += 1.0
		j -= w
		if j >= 0 and tiles[j] == Tiles.AIR:
			s += minf(water[j], 1.2)
			c += 1.0
	j = i + w
	if j < n and tiles[j] == Tiles.AIR:
		s += minf(water[j], 1.2)
		c += 1.0
		j += w
		if j < n and tiles[j] == Tiles.AIR:
			s += minf(water[j], 1.2)
			c += 1.0
	return s / c

## Label connected bodies of pooled water (4-neighbour flood fill over this frame's pooled
## cells) and find each body's surface: the highest free surface any of its cells has
## (open air or falling water above it). A body sealed to the ceiling uses its top.
func _label_bodies(pooled: PackedInt32Array, x0: int, x1: int, ya: int, yb: int) -> void:
	var w := world.width
	var ts := float(Tiles.TILE_SIZE)
	var body := _body
	body.fill(-1)
	var bs := PackedFloat32Array()
	var cls := _cls
	var tiles := world.tiles
	var water := world.water
	var stack := PackedInt32Array()
	for i0 in pooled:
		if body[i0] >= 0:
			continue
		var id := bs.size()
		var free := INF
		var ceil := INF
		body[i0] = id
		stack.append(i0)
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			var y := i / w
			var x := i - y * w
			var u := i - w
			if y == 0 or tiles[u] != Tiles.AIR:
				ceil = minf(ceil, y * ts)
			elif cls[u] != 1:
				free = minf(free, (y + 1 - minf(water[i], 1.0)) * ts)
			if x > x0 and cls[i - 1] == 1 and body[i - 1] < 0:
				body[i - 1] = id
				stack.append(i - 1)
			if x < x1 and cls[i + 1] == 1 and body[i + 1] < 0:
				body[i + 1] = id
				stack.append(i + 1)
			if y > ya and cls[u] == 1 and body[u] < 0:
				body[u] = id
				stack.append(u)
			if y < yb and cls[i + w] == 1 and body[i + w] < 0:
				body[i + w] = id
				stack.append(i + w)
		bs.append(free if free < INF else ceil)
	_bsurf = bs

## Water colour at `d` px below its body's surface.
static func _wcol(d: float) -> Color:
	if d <= BAND_PX:
		return SURF.lerp(MIDC, clampf(d / BAND_PX, 0.0, 1.0))
	return MIDC.lerp(DEEP, clampf((d - BAND_PX) / (DEPTH_PX - BAND_PX), 0.0, 1.0))

## One column of body water from a (possibly tilted) top edge down to `bottom`, coloured
## by depth below `ref`; split at the colour ramp's knees so the gradient is exact.
func _fill_column(xl: float, xr: float, yl: float, yr: float, bottom: float, ref: float, amul: float) -> void:
	var pl := Vector2(xl, yl)
	var pr := Vector2(xr, yr)
	var cl := _wcol(yl - ref)
	var cr := _wcol(yr - ref)
	cl.a *= amul
	cr.a *= amul
	var ytop := maxf(yl, yr)
	for brk in [ref + BAND_PX, ref + DEPTH_PX]:
		var by: float = brk
		if by > ytop + 0.5 and by < bottom - 0.5:
			var cb := _wcol(by - ref)
			cb.a *= amul
			_quad(pl, pr, Vector2(xr, by), Vector2(xl, by), cl, cr, cb, cb)
			pl = Vector2(xl, by)
			pr = Vector2(xr, by)
			cl = cb
			cr = cb
	var cbot := _wcol(bottom - ref)
	cbot.a *= amul
	_quad(pl, pr, Vector2(xr, bottom), Vector2(xl, bottom), cl, cr, cbot, cbot)

## Streams pour off the lip they came from: lean toward the side that holds water.
func _stream_offset(x: int, y: int) -> float:
	var w := world.width
	var lw := 0.0
	var rw := 0.0
	for dy in [0, -1]:
		var yy: int = y + dy
		if yy < 0:
			continue
		if x > 0 and world.tiles[yy * w + x - 1] == Tiles.AIR:
			lw += world.water[yy * w + x - 1]
		if x < w - 1 and world.tiles[yy * w + x + 1] == Tiles.AIR:
			rw += world.water[yy * w + x + 1]
	if lw > rw * 1.3 and lw > 0.02:
		return -1.0
	if rw > lw * 1.3 and rw > 0.02:
		return 1.0
	return 0.0

## A sheet of water riding a slope plank, with ripples sliding downhill.
func _draw_slope_water(x: int, y: int, m: float) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var c := Vector2i(x, y)
	var e := FluidStructureView.slope_edges(sim, c)
	var dir := sim.gutter_dir(c)
	var th := clampf(m * ts * 0.9, 1.5, ts * 0.5)
	var xl := x * ts
	var xr := xl + ts
	var top := Color(0.6, 0.84, 0.98, 0.9)
	_quad(Vector2(xl, e.x - th), Vector2(xr, e.y - th), Vector2(xr, e.y), Vector2(xl, e.x), top, top, Color(SURF, 0.9), Color(SURF, 0.9))
	_quad(Vector2(xl, e.x - th - 0.4), Vector2(xr, e.y - th - 0.4), Vector2(xr, e.y - th + 0.9), Vector2(xl, e.x - th + 0.9),
		Color(0.92, 0.98, 1.0, 0.85), Color(0.92, 0.98, 1.0, 0.85), Color(0.92, 0.98, 1.0, 0.85), Color(0.92, 0.98, 1.0, 0.85))
	for k in 3:
		var ph := fposmod(_t * 2.6 + k / 3.0 + x * 0.37, 1.0)
		var px := xl + ph * ts if dir > 0 else xr - ph * ts
		var py := lerpf(e.x, e.y, (px - xl) / ts) - th * 0.55
		_rect(Rect2(px - 1.5, py - 0.6, 3.0, 1.2), Color(1, 1, 1, 0.8 * sin(ph * PI)))

## Soft disc / ellipse as a triangle fan (centre colour fading to `edge`).
func _fan(c: Vector2, r: Vector2, col: Color, edge: Color, seg: int = 10) -> void:
	var k0 := _pts.size()
	_pts.append(c)
	_cols.append(col)
	for s in seg:
		var a := TAU * s / seg
		_pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
		_cols.append(edge)
	for s in seg:
		_idx.append_array([k0, k0 + 1 + s, k0 + 1 + (s + 1) % seg])

## One falling stream in column x from row ytop to ybot, average cell mass m:
## a continuous ribbon that starts at the lip it spills from, wobbles and thins as
## it falls, and ends in foam, mist and spreading wavelets where it lands.
func _draw_stream(x: int, ytop: int, ybot: int, m: float) -> void:
	var replay := m < 0.0
	m = absf(m)
	var ts := float(Tiles.TILE_SIZE)
	var w := world.width
	var air := Tiles.AIR
	# stream width follows the flow, smoothed over frames (the sim moves water in packets)
	# width tracks the mass actually falling: a shaft running full reads as full
	var target := clampf(minf(m, 1.0) * ts * 1.1 + 1.2, 1.6, ts)
	if _t - _sw_t[x] > 0.5:
		_sw[x] = target
	# slow to change: packet-to-packet mass swings must not make the fall pulse in width
	_sw[x] = lerpf(_sw[x], target, 0.1)
	if not replay:
		_sw_t[x] = _t
	var w0 := _sw[x]
	var top := ytop * ts
	var land := (ybot + 1) * ts
	var bi := (ybot + 1) * w + x
	if ybot + 1 < world.height and world.tiles[bi] == air and _cls[bi] == 1:
		var sy := _surf_y(x, ybot + 1)
		if not is_nan(sy):
			land = sy
	elif ybot + 1 < world.height and _cls[bi] == 3:
		var e := FluidStructureView.slope_edges(sim, Vector2i(x, ybot + 1))
		land = (e.x + e.y) * 0.5 - 1.0
	if m < 0.03:
		# a thin trickle: separate drips sliding down
		var len := land - top
		for k in 3:
			var ph := fposmod(_t * 230.0 + x * 37.0 + k * 41.0, maxf(len, ts))
			if ph < len:
				_rect(Rect2((x + 0.5) * ts - 0.9, top + ph, 1.8, 3.0), Color(STREAM, 0.75))
		return
	# where does it pour from? water spilling over a ledge hugs that lip
	var off := _stream_offset(x, ytop)
	var src := 0
	var above_falls := ytop > 0 and world.tiles[(ytop - 1) * w + x] == air and _cls[(ytop - 1) * w + x] == 2
	if not above_falls:
		if off < 0.0 and x > 0 and _cls[ytop * w + x - 1] == 1:
			src = -1
		elif off > 0.0 and x < w - 1 and _cls[ytop * w + x + 1] == 1:
			src = 1
	var cx := (x + 0.5) * ts + off * (ts - w0) * 0.4
	if src != 0:
		var edge := float(x) * ts if src < 0 else float(x + 1) * ts
		cx = edge - src * (w0 * 0.5 + 0.3)
		var sy := _surf_y(x + src, ytop)
		if not is_nan(sy):
			top = minf(sy, top + ts * 0.5)
		# the sheet curling over the lip, joined to the pool surface
		var hc := Color(0.85, 0.96, 1.0, 0.8)
		_quad(Vector2(edge + src * 3.0, top), Vector2(edge, top - 0.5), Vector2(cx - src * w0 * 0.5, top + 4.0), Vector2(edge + src * 2.0, top + 3.0),
			Color(SURF, 0.7), hc, Color(STREAM, 0.9), Color(SURF, 0.8))
	var height := land - top
	if height <= 0.5:
		return
	# a heavy flow fills its shaft: the column itself reads as churning water, with the
	# ribbon's streaks on top, so a shaft running full never looks empty
	if m > 0.3 and ybot > ytop:
		var a := clampf((m - 0.3) * 1.3, 0.0, 0.75)
		var ct := Color(0.3, 0.6, 0.85, a * 0.8)
		var cb := Color(0.12, 0.32, 0.6, a)
		_quad(Vector2(x * ts, top), Vector2((x + 1) * ts, top), Vector2((x + 1) * ts, land), Vector2(x * ts, land), ct, ct, cb, cb)
	var loose := src == 0 and not above_falls and not (ytop > 0 and world.tiles[(ytop - 1) * w + x] == air and world.water[(ytop - 1) * w + x] > 0.02)
	var nb_l := not loose and x > 0 and _cls[ytop * w + x - 1] == 2
	var nb_r := not loose and x < w - 1 and _cls[ytop * w + x + 1] == 2
	# a short packet of water with nothing feeding it (sloshed up, or the last of a
	# spill): a soft rounded blob settling back, never a spike standing on the surface
	if loose and ybot - ytop <= 1:
		var bm := clampf(m * float(ybot - ytop + 1), 0.0, 1.5)
		var bc := Vector2((x + 0.5) * ts, minf((ybot + 1) * ts - bm * ts * 0.5, land - 1.0))
		_fan(bc, Vector2(ts * 0.5, maxf(bm * ts * 0.45, 1.5)), Color(SURF, 0.85), Color(SURF, 0.0), 10)
		return
	var skip_body := false
	var segs := maxi(2, int(height / 6.0))
	var edge_c := Color(STREAM, 0.45)
	var core_c := Color(0.78, 0.92, 1.0, 0.9)
	var dark := Color(0.32, 0.58, 0.84, 0.85)
	var prev_l := Vector2.ZERO
	var prev_r := Vector2.ZERO
	var prev_cl := Vector2.ZERO
	var prev_cr := Vector2.ZERO
	var prev_band := dark
	for k in (0 if skip_body else segs + 1):
		var f := float(k) / segs
		var yy := top + height * f
		var d := yy - top
		var thin := lerpf(1.0, 0.55, clampf(d / (ts * 9.0), 0.0, 1.0))
		if loose:
			# a falling packet: rounded leading top, not a sharp spout
			thin *= clampf(0.55 + d / (ts * 0.8), 0.55, 1.0)
		var hw := w0 * 0.5 * thin
		var wob := sin(yy * 0.23 - _t * 17.0 + x * 1.7) * 0.7 * clampf(d / ts, 0.0, 1.0)
		var cxx := cx + wob
		var l := cxx - hw
		var r := cxx + hw
		# columns pouring side by side read as one wide sheet
		if nb_l:
			l = minf(l, x * ts)
		if nb_r:
			r = maxf(r, (x + 1) * ts)
		var pl := Vector2(l, yy)
		var pr := Vector2(r, yy)
		var cl := Vector2(lerpf(l, r, 0.3), yy)
		var cr := Vector2(lerpf(l, r, 0.62), yy)
		var band := dark.lerp(STREAM, 0.5 + 0.5 * sin(yy * 0.16 - _t * 24.0 + x * 2.3))
		if k > 0:
			_quad(prev_l, prev_r, pr, pl, edge_c, edge_c, edge_c, edge_c)
			_quad(prev_l + Vector2(0.6, 0), prev_cl, cl, pl + Vector2(0.6, 0), prev_band, prev_band, band, band)
			_quad(prev_cl, prev_cr, cr, cl, core_c.lerp(prev_band, 0.4), core_c.lerp(prev_band, 0.4), core_c.lerp(band, 0.4), core_c.lerp(band, 0.4))
			_quad(prev_cr, prev_r - Vector2(0.6, 0), pr - Vector2(0.6, 0), cr, prev_band, prev_band, band, band)
		prev_l = pl
		prev_r = pr
		prev_cl = cl
		prev_cr = cr
		prev_band = band
	# bright streaks racing down the core
	for s in (0 if skip_body else 3):
		var ph := fposmod(_t * (300.0 + s * 70.0) + x * 53.0 + s * 29.0, height + 8.0)
		if ph < height - 2.0:
			var lx := cx + (s - 1) * w0 * 0.22
			_rect(Rect2(lx - 0.5, top + ph, 1.1, minf(7.0, height - ph)), Color(0.92, 0.98, 1.0, 0.8))
	# landing
	if ybot + 1 >= world.height:
		return
	var lands_solid := world.tiles[bi] != air
	if not lands_solid and _cls[bi] != 1 and _cls[bi] != 3:
		return
	var mm := minf(m, 1.0)
	var spread := w0 * 1.3 + 4.0
	var fa := clampf(0.35 + mm, 0.35, 0.85)
	# churned white water and a mist cloud
	_fan(Vector2(cx, land), Vector2(spread, 3.2), Color(1, 1, 1, fa), Color(1, 1, 1, 0.0), 12)
	for p in 3:
		var ph := fposmod(_t * 0.9 + p * 0.33 + x * 0.17, 1.0)
		var mp := Vector2(cx + (p - 1) * spread * 0.6 + sin(_t * 2.0 + p) * 2.0, land - 2.0 - ph * ts * 0.9)
		_fan(mp, Vector2(3.0 + ph * 5.0, 2.5 + ph * 3.5), Color(0.9, 0.96, 1.0, 0.16 * (1.0 - ph) * (0.4 + mm)), Color(0.9, 0.96, 1.0, 0.0), 8)
	# wavelets running outward along the surface
	for side in [-1.0, 1.0]:
		for k in 2:
			var ph := fposmod(_t * 1.4 + k * 0.5 + x * 0.13, 1.0)
			var px: float = cx + side * (spread * 0.6 + ph * ts * 3.0)
			var pc := WorldData.pos_to_cell(Vector2(px, land - 1.0))
			if not world.is_open(pc):
				continue
			var a := (1.0 - ph) * 0.6 * (0.3 + mm)
			_rect(Rect2(px - 2.5, land - 1.2, 5.0, 1.4), Color(1, 1, 1, a))
	var rate := (0.3 + mm) * 120.0 * _dt
	var n := int(rate) + (1 if _rng.randf() < fmod(rate, 1.0) else 0)
	for k in n:
		if _p_pos.size() > 300:
			break
		_p_pos.append(Vector2(cx + _rng.randf_range(-w0 * 0.5, w0 * 0.5), land - 1.0))
		_p_vel.append(Vector2(_rng.randf_range(-85, 85), _rng.randf_range(-170, -60) * (0.5 + mm)))
		_p_life.append(_rng.randf_range(0.25, 0.55))
	if x + 1 < _ripple_v.size():
		_ripple_v[x] -= mm * 140.0 * _dt
		_ripple_v[x + 1] -= mm * 140.0 * _dt

func _draw_run(x: int, ytop: int, ybot: int, free_top: bool) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var w := world.width
	var mt := minf(world.water[ytop * w + x], 1.0)
	var lo := ytop * ts
	var hi := (ytop + 1) * ts
	var ys := (ytop + 1 - mt) * ts
	if ytop < ybot:
		# top cell is a thin layer over a not-quite-full cell: level them as one
		var mn: float = world.water[(ytop + 1) * w + x]
		if mn < 1.0:
			var tot := minf(mt + mn, 2.0)
			ys = (ytop + 2 - tot) * ts
			mt = clampf(tot - 1.0, 0.0, 1.0)
			hi = (ytop + 2) * ts
	if not free_top:
		ys = lo if mt > 0.9 else ys
	var yl := _edge_y(x, -1, ytop, ys, mt)
	var yr := _edge_y(x, 1, ytop, ys, mt)
	var xl := x * ts
	var xr := (x + 1) * ts
	if free_top:
		var amp := clampf(mt * 3.0, 0.0, 1.0) * clampf(float(ybot - ytop + 1) * 0.6, 0.35, 1.0)
		yl += _wave(xl) * amp
		yr += _wave(xr) * amp
	if free_top and not _drain_fx.is_empty():
		yl += _drain_dip(xl, ytop, ybot)
		yr += _drain_dip(xr, ytop, ybot)
		hi = (ybot + 1) * ts - 1.0
	yl = clampf(yl, lo, hi)
	yr = clampf(yr, lo, hi)
	var bottom := (ybot + 1) * ts
	var depth := float(ybot - ytop) + mt
	# colour by depth below the surface of the whole connected body, so this column
	# matches every other column of the same water (a shaft and its tunnels alike).
	# (A free surface lower in the same body, e.g. under trapped air, gets its highlight
	# line but keeps the body's colour, so there is no seam where it meets the rest.)
	var bid := _body[ytop * w + x]
	var ref := ys
	if bid >= 0:
		ref = minf(_bsurf[bid], ys)
	_fill_column(xl, xr, yl, yr, bottom, ref, 0.75 if depth < 0.4 else 1.0)
	# shimmer: light bands drifting just under a free surface
	if depth > 1.2 and free_top:
		var sh := 0.06 + 0.06 * sin(_t * 1.7 + x * 0.9)
		var sy := minf(yl, yr) + 3.0 + 2.0 * sin(_t * 1.1 + x * 0.5)
		if sy + 3.0 < bottom:
			_rect(Rect2(xl, sy, ts, 2.5), Color(0.75, 0.9, 1.0, sh))
	_draw_currents(x, ytop, ybot)
	# surface highlight line
	if free_top or mt < 0.9:
		# a film only a pixel deep gets no bright rim (it read as a pale line on the floor)
		var a := (0.45 + 0.3 * sin(_t * 3.0 + x * 1.3)) * clampf(depth / 0.15, 0.0, 1.0)
		var hc := Color(0.85, 0.96, 1.0, a)
		var hc0 := Color(0.85, 0.96, 1.0, 0.0)
		_quad(Vector2(xl, yl - 0.6), Vector2(xr, yr - 0.6), Vector2(xr, yr + 1.2), Vector2(xl, yl + 1.2), hc, hc, hc, hc)
		_quad(Vector2(xl, yl + 1.2), Vector2(xr, yr + 1.2), Vector2(xr, yr + 4.5), Vector2(xl, yl + 4.5),
			Color(hc, 0.18), Color(hc, 0.18), hc0, hc0)
		# occasional sparkle
		var sp := sin(_t * 1.3 + x * 7.7) * sin(_t * 0.7 + x * 3.1)
		if sp > 0.82:
			var px := xl + fposmod(x * 5.3, ts)
			var py := lerpf(yl, yr, (px - xl) / ts) - 0.5
			_rect(Rect2(px - 1, py - 1, 2, 2), Color(1, 1, 1, (sp - 0.82) * 5.0))

## Currents inside standing water: faint streaks drifting along the (smoothed) flow of
## each cell, so water moving through a flooded shaft or tunnel reads as a current in
## the same body, never as a waterfall.
func _draw_currents(x: int, ytop: int, ybot: int) -> void:
	var w := world.width
	var ts := float(Tiles.TILE_SIZE)
	var hf := sim._hflow
	var vf := sim.vflow
	for y in range(ytop, ybot + 1):
		var i := y * w + x
		var raw := Vector2((hf[i - 1] + hf[i]) * 0.5 if x > 0 else hf[i], vf[i])
		var f := _flow[i].lerp(raw, 0.08)
		_flow[i] = f
		var sp := f.length()
		if sp < 0.015:
			continue
		var a := clampf((sp - 0.015) * 2.2, 0.0, 0.2)
		var dir := f / sp
		var nrm := Vector2(-dir.y, dir.x)
		for k in 2:
			var ph := fposmod(_t * (0.9 + sp * 3.0) + k * 0.5 + x * 0.37 + y * 0.61, 1.0)
			var c := Vector2((x + 0.5) * ts, (y + 0.5) * ts) + dir * (ph - 0.5) * ts + nrm * (k - 0.5) * ts * 0.45
			var half := dir * 3.0
			var th := nrm * 0.6
			var col := Color(0.8, 0.93, 1.0, a * sin(ph * PI))
			_quad(c - half - th, c + half - th, c + half + th, c - half + th, col, col, col, col)

## Surface height at the shared edge with column x+dir: averaged with the neighbour's
## surface so adjacent columns form one smooth line; tapered at puddle edges.
func _edge_y(x: int, dir: int, row: int, ys: float, mt: float) -> float:
	var nx := x + dir
	if nx < 0 or nx >= world.width:
		return ys
	var ni := row * world.width + nx
	if world.tiles[ni] != Tiles.AIR:
		return ys
	var ns := _surf_y(nx, row)
	if is_nan(ns) and row + 1 < world.height:
		# neighbour's water sits a row lower (surface sloping down): meet it halfway
		ns = _surf_y(nx, row + 1)
	if is_nan(ns):
		return minf(ys + mt * Tiles.TILE_SIZE * 0.5, (row + 1) * Tiles.TILE_SIZE)
	return (ys + ns) * 0.5
