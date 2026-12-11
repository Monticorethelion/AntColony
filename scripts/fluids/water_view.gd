class_name FluidWaterView
extends Node2D
## Water renderer for FluidSim. Everything is one triangle batch per frame:
##  - pooled water as one quad per column run, its top edge a smooth surface
##    (vertex heights averaged with neighbouring columns) with gentle waves and
##    ripples, depth-tinted from bright surface to dark deep water,
##  - shimmering surface highlight line,
##  - falling water as narrow streams hugging the ledge they pour from, thin
##    trickles as drips, foam + splash droplets where streams land.

var world: WorldData
var sim: FluidSim

const VIS := 0.012
const SURF := Color(0.33, 0.66, 0.86, 0.80)
const DEEP := Color(0.04, 0.16, 0.38, 0.93)
const STREAM := Color(0.62, 0.84, 0.97, 0.82)
const DEPTH_PX := 110.0

var _t := 0.0
var _dt := 0.016
var _ripple := PackedFloat32Array()
var _ripple_v := PackedFloat32Array()
var _p_pos := PackedVector2Array()
var _p_vel := PackedVector2Array()
var _p_life := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()

# triangle batch being built in _draw
var _cls := PackedByteArray()   ## per-cell class for this frame: 0 dry, 1 pooled, 2 falling
var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s
	_ripple.resize(wd.width + 1)
	_cls.resize(wd.width * wd.height)
	_ripple_v.resize(wd.width + 1)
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
		if world.is_solid(c) or (world.in_bounds(c) and world.water[world.idx(c)] > 0.6 and v.y > 0):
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

## Water in cell i is falling (nothing to rest on), rather than part of a pool.
func _falling(i: int, y: int) -> bool:
	if y >= world.height - 1 or sim._kind[i] == FluidSim.K_GUTTER_L or sim._kind[i] == FluidSim.K_GUTTER_R:
		return false
	var w := world.width
	var b := i + w
	if world.tiles[b] != Tiles.AIR or world.water[b] >= 0.6:
		return false
	# inside a pool (e.g. above a drain sucking the floor cell dry) it is still pool water
	var lp := world.tiles[i - 1] == Tiles.AIR and world.water[i - 1] >= 0.85
	var rp := world.tiles[i + 1] == Tiles.AIR and world.water[i + 1] >= 0.85
	if lp and rp:
		return false
	if (lp or rp) and y > 0 and world.tiles[i - w] == Tiles.AIR and world.water[i - w] >= 0.85:
		return false
	# a thin film on top of a pool whose surface cell is not quite full still rests on it
	# (real streams carry more mass and keep falling until they hit the surface)
	if world.water[i] < 0.15 and world.water[b] >= VIS and y + 2 < world.height:
		var bb := b + w
		if world.tiles[bb] != Tiles.AIR or world.water[bb] >= 0.6:
			return false
	return true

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

	# --- classify visible cells once: 0 dry, 1 pooled, 2 falling
	# (rows that are bone dry are skipped with one native check)
	var cls := _cls
	cls.fill(0)
	var colwet := PackedByteArray()
	colwet.resize(w)
	var span := x1 - x0 + 1
	for y in range(maxi(y0 - 8, 0), mini(y1 + 2, h)):
		var row := y * w
		if water.slice(row + x0, row + x1 + 1).count(0.0) == span:
			continue
		for x in range(x0, x1 + 1):
			var i := row + x
			if water[i] >= VIS and tiles[i] == Tiles.AIR:
				cls[i] = 2 if _falling(i, y) else 1
				colwet[x] = 1
	_cls = cls

	# --- water, column by column
	for x in range(x0, x1 + 1):
		if colwet[x] == 0:
			continue
		var y := y0
		var fall_off := 0.0
		var was_falling := false
		while y <= y1:
			var i := y * w + x
			var m: float = water[i]
			var ci := cls[i]
			if ci == 0:
				was_falling = false
				y += 1
				continue
			if ci == 2:
				if not was_falling:
					fall_off = _stream_offset(x, y)
				# falling water moves in packets cell to cell; smooth along the stream
				var ma: float = water[i - w] if y > 0 and tiles[i - w] == Tiles.AIR else m
				var mb: float = water[i + w] if tiles[i + w] == Tiles.AIR else m
				_draw_fall(x, y, (ma + 2.0 * m + minf(mb, 1.0)) * 0.25, fall_off)
				was_falling = true
				y += 1
				continue
			was_falling = false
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

	# --- splash droplets
	for k in _p_pos.size():
		var p := _p_pos[k]
		var c := Color(0.8, 0.92, 1.0, clampf(_p_life[k] * 3.0, 0.0, 0.9))
		_rect(Rect2(p, Vector2(2.2, 2.2)), c)

	if not _idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _idx, _pts, _cols)
	draw_usec = Time.get_ticks_usec() - t_start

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

func _draw_fall(x: int, y: int, m: float, off: float) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var top := y * ts
	var cx := (x + 0.5) * ts
	if m < 0.04:
		# thin trickle: individual drips sliding down
		var ph := fposmod(_t * 260.0 + x * 37.0 + y * 11.0, ts * 2.0)
		if ph < ts:
			var dx := cx + off * (ts * 0.35)
			_rect(Rect2(dx - 0.9, top + ph, 1.8, 2.6), Color(STREAM, 0.75))
	else:
		var sw := clampf(sqrt(m) * ts * 1.1 + 1.0, 2.0, ts * 0.8)
		var sx := cx + off * (ts - sw) * 0.4 - sw * 0.5
		var c := STREAM
		var c2 := Color(0.85, 0.95, 1.0, 0.9)
		# soft spray halo, then the solid core of the stream
		var g := Color(0.7, 0.88, 1.0, 0.16)
		_quad(Vector2(sx - 2, top), Vector2(sx + sw + 2, top), Vector2(sx + sw + 2, top + ts), Vector2(sx - 2, top + ts), g, g, g, g)
		# neighbouring columns pouring too: join into one sheet instead of parallel strings
		var w := world.width
		var i := y * w + x
		var sl := sx
		var sr := sx + sw
		if _cls[i - 1] == 2 and world.water[i - 1] >= 0.04:
			sl = x * ts
		if _cls[i + 1] == 2 and world.water[i + 1] >= 0.04:
			sr = (x + 1) * ts
		if sl < sx or sr > sx + sw:
			var cs := Color(STREAM, 0.7)
			_quad(Vector2(sl, top), Vector2(sr, top), Vector2(sr, top + ts), Vector2(sl, top + ts), cs, cs, cs, cs)
		# turbulent bands travelling down the core (colour at the cell's top and bottom edge)
		var dark := Color(0.36, 0.62, 0.86, 0.85)
		var k0 := 0.5 + 0.5 * sin(y * 1.9 - _t * 22.0 + x * 2.3)
		var k1 := 0.5 + 0.5 * sin((y + 1) * 1.9 - _t * 22.0 + x * 2.3)
		var ct := dark.lerp(c, k0)
		var cb := dark.lerp(c, k1)
		_quad(Vector2(sx, top), Vector2(sx + sw, top), Vector2(sx + sw, top + ts), Vector2(sx, top + ts), ct, ct, cb, cb)
		# bright streaks racing down give the stream speed
		for s in 2:
			var ph := fposmod(_t * (280.0 + s * 90.0) + x * 53.0 + s * 17.0 + y * 5.0, ts * 1.6)
			if ph < ts:
				var lx := sx + sw * (0.2 + 0.5 * s)
				_rect(Rect2(lx, top + ph, maxf(1.0, sw * 0.18), minf(6.0, ts - ph)), c2)
	# landing: foam, splashes, ripples
	var w := world.width
	var bi := (y + 1) * w + x
	var lands := y + 1 < world.height and (world.tiles[bi] != Tiles.AIR or _cls[bi] == 1)
	if lands and m > 0.02:
		var ly := (y + 1) * ts
		if world.tiles[bi] == Tiles.AIR:
			var s := _surf_y(x, y + 1)
			if not is_nan(s):
				ly = s
		var fa := clampf(m * 2.5, 0.15, 0.6) * (0.75 + 0.25 * sin(_t * 23.0 + x))
		var fw := ts * (0.5 + minf(m, 1.0))
		_quad(Vector2(cx - fw * 0.5, ly - 2), Vector2(cx + fw * 0.5, ly - 2), Vector2(cx + fw * 0.6, ly + 2.5), Vector2(cx - fw * 0.6, ly + 2.5),
			Color(1, 1, 1, fa), Color(1, 1, 1, fa), Color(1, 1, 1, 0), Color(1, 1, 1, 0))
		var rate := minf(m, 1.0) * 110.0 * _dt
		var n := int(rate) + (1 if _rng.randf() < fmod(rate, 1.0) else 0)
		for k in n:
			if _p_pos.size() > 260:
				break
			_p_pos.append(Vector2(cx + _rng.randf_range(-3, 3), ly - 1))
			_p_vel.append(Vector2(_rng.randf_range(-70, 70), _rng.randf_range(-150, -60) * (0.5 + minf(m, 1.0))))
			_p_life.append(_rng.randf_range(0.25, 0.5))
		_ripple_v[x] -= m * 120.0 * _dt
		_ripple_v[x + 1] -= m * 120.0 * _dt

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
	yl = clampf(yl, lo, hi)
	yr = clampf(yr, lo, hi)
	var bottom := (ybot + 1) * ts
	var depth := float(ybot - ytop) + mt
	# tint by absolute depth below this pool's surface, so neighbouring columns of
	# one lake match: bright at the top, darkening to DEEP over DEPTH_PX
	var ctop := SURF
	var full := ys + DEPTH_PX
	if depth < 0.4:
		ctop.a *= 0.75
	if bottom <= full:
		var cbot := SURF.lerp(DEEP, clampf((bottom - ys) / DEPTH_PX, 0.0, 1.0))
		if depth < 0.4:
			cbot.a *= 0.75
		_quad(Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, bottom), Vector2(xl, bottom), ctop, ctop, cbot, cbot)
	else:
		_quad(Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, full), Vector2(xl, full), ctop, ctop, DEEP, DEEP)
		_rect(Rect2(xl, full, ts, bottom - full), DEEP)
	# shimmer: light bands drifting just under the surface
	if depth > 1.2:
		var sh := 0.06 + 0.06 * sin(_t * 1.7 + x * 0.9)
		var sy := minf(yl, yr) + 3.0 + 2.0 * sin(_t * 1.1 + x * 0.5)
		if sy + 3.0 < bottom:
			_rect(Rect2(xl, sy, ts, 2.5), Color(0.75, 0.9, 1.0, sh))
	# surface highlight line
	if free_top or mt < 0.9:
		var a := 0.45 + 0.3 * sin(_t * 3.0 + x * 1.3)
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
