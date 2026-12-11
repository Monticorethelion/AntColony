class_name JobsStormFx
extends Node2D
## Storm Night tells, drawn over the water (world space). The level's trap must be SEEN, not found
## by accident:
##  - the old root crack weeps before the storm: its walls glisten, a dark damp stain spreads on the
##    hall roof round its mouth, and fat drops form, fall and splash on the floor by the brood
##    (faster as the storm nears); in the storm it becomes a real stream with a splash at its foot;
##  - standing water in the hall gets a bright, rippling surface line and a tinted body, so even an
##    ankle-deep flood reads at one-screen zoom;
##  - brood sitting in water flash red with a shrinking life ring.
## Walls change all of it: drops stop below a walled crack cell, stream stops above it.

var js: JobsSystem
var scen: JobsScenario
var weather: FluidWeather
var _t := 0.0
var _drops: Array = []        ## {y, v, t, x} falling drops (world px)
var _splash: Array = []       ## {p, t}
var _next_drop := 0.6
var _drip_say := 3.0          ## seconds until the next "drip" floater
var _stain := 0.0             ## 0..1 how far the damp stain has spread

const TS := Tiles.TILE_SIZE
const GRAV := 520.0
const WATER := Color(0.55, 0.82, 1.0)

func setup(sys: JobsSystem, s: JobsScenario, wx: FluidWeather) -> void:
	js = sys
	scen = s
	weather = wx

## Crack path, top to bottom, cut short at the first solid (walled) cell.
func _open_path() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in JobsStormLevel.crack_cells():
		if js.world.is_solid(c):
			break
		out.append(c)
	return out

func crack_open() -> bool:
	return _open_path().size() == JobsStormLevel.crack_cells().size()

func mouth() -> Vector2:
	var m: Vector2i = JobsStormLevel.CRACK_BEND[JobsStormLevel.CRACK_BEND.size() - 1]
	return Vector2(m.x * TS + TS * 0.5, (m.y + 1) * TS)

func _floor_y(x: float) -> float:
	# the hall floor, or the water surface on it if the hall is flooding
	var cx := int(x / TS)
	var y := JobsStormLevel.FLOOR_Y
	var depth := 0.0
	for r in range(y, JobsStormLevel.CHAMBER.position.y - 1, -1):
		depth += clampf(js.water_at(Vector2i(cx, r)), 0.0, 1.0)
	return (y + 1) * TS - depth * TS

func _process(dt: float) -> void:
	if js == null:
		return
	_t += dt
	var open := crack_open()
	var running := scen.started and scen.result.is_empty()
	var storm_k := 0.0
	if running:
		storm_k = clampf(1.0 - scen.storm_in() / maxf(scen.storm_at, 1.0), 0.0, 1.0)
	if scen.storm_active():
		storm_k = 1.0
	_stain = move_toward(_stain, (0.35 + 0.65 * storm_k) if open else 0.0, dt * 0.4)
	# weeping: drops form at the mouth and fall; the closer the storm, the faster
	if open and running and not _stream_on():
		_next_drop -= dt
		if _next_drop <= 0.0:
			_next_drop = lerpf(1.3, 0.45, storm_k)
			_drops.append({"x": mouth().x + randf_range(-1.2, 1.2), "y": mouth().y, "v": 0.0, "t": 0.0})
		_drip_say -= dt
		if _drip_say <= 0.0 and scen.storm_in() > 0.0:
			_drip_say = 4.5
			js.floater.emit("drip", mouth() + Vector2(10, 8), WATER, null)
	for d in _drops:
		d.t += dt
		if d.t > 0.35:            # it hangs and swells at the lip first
			d.v += GRAV * dt
			d.y += d.v * dt
	var keep: Array = []
	for d in _drops:
		if d.y >= _floor_y(d.x) - 1.0:
			_splash.append({"p": Vector2(d.x, _floor_y(d.x)), "t": 0.0})
		else:
			keep.append(d)
	_drops = keep
	if _stream_on() and randf() < dt * 14.0:
		_splash.append({"p": Vector2(mouth().x + randf_range(-2, 2), _floor_y(mouth().x)), "t": 0.0})
	for s in _splash:
		s.t += dt
	_splash = _splash.filter(func(s): return s.t < 0.45)
	queue_redraw()

func _stream_on() -> bool:
	if not crack_open():
		return false
	return _crack_water() > 0.02

func _crack_water() -> float:
	var m := 0.0
	for c in JobsStormLevel.crack_cells():
		m = maxf(m, js.water_at(c))
	return m

func _draw() -> void:
	if js == null or scen == null:
		return
	_draw_crack()
	_draw_hall_water()
	_draw_brood_alarm()

func _draw_crack() -> void:
	var path := _open_path()
	var all := JobsStormLevel.crack_cells()
	var m := mouth()
	var wet_k := maxf(_stain, 0.25)
	# damp stain soaking the roof round the crack's mouth (darkens the earth like real seepage)
	if _stain > 0.01:
		for i in 5:
			var r := (10.0 + i * 6.0) * (0.5 + 0.5 * _stain)
			draw_circle(m + Vector2(0, -2), r, Color(0.02, 0.05, 0.12, 0.13 * _stain))
		# a darker wet streak down the walls of the crack itself
		for c in all:
			var rc := Rect2(Vector2(c) * TS, Vector2(TS, TS)).grow(3.0)
			draw_rect(rc, Color(0.02, 0.06, 0.14, 0.22 * _stain))
	# glistening walls: thin wet highlights on both sides of every open crack cell, with a sheen that
	# slides down the crack (the eye follows it from the slope to the hall roof)
	var sheen := fmod(_t * 0.7, 1.0)
	for i in path.size():
		var c: Vector2i = path[i]
		var r := Rect2(Vector2(c) * TS, Vector2(TS, TS))
		var k := float(i) / maxf(1.0, all.size() - 1.0)
		var glint := clampf(1.0 - absf(k - sheen) * 5.0, 0.0, 1.0)
		var a := (0.35 + 0.5 * glint) * wet_k
		draw_line(r.position + Vector2(1.2, 0), Vector2(r.position.x + 1.2, r.end.y), Color(WATER, a), 1.2)
		draw_line(Vector2(r.end.x - 1.2, r.position.y), r.end - Vector2(1.2, 0), Color(WATER, a), 1.2)
	# in the storm: a real stream down the crack and out of its mouth onto the floor
	var cw := _crack_water()
	if path.size() > 0 and cw > 0.02:
		var pts := PackedVector2Array()
		for c in path:
			pts.append(WorldData.cell_to_pos(c))
		var w := clampf(2.5 + cw * 10.0, 2.5, 7.0)
		if path.size() == all.size():
			pts.append(m)
			var fy := _floor_y(m.x)
			pts.append(Vector2(m.x, fy))
		if pts.size() >= 2:
			draw_polyline(pts, Color(0.1, 0.25, 0.45, 0.8), w + 2.0)
			draw_polyline(pts, Color(0.45, 0.72, 0.95, 0.95), w)
			# bright dashes running down the stream
			for i in range(pts.size() - 1):
				var a2: Vector2 = pts[i]
				var b2: Vector2 = pts[i + 1]
				var L := a2.distance_to(b2)
				var off := fmod(_t * 60.0 + i * 7.0, 10.0)
				var s := off
				while s < L:
					var p0 := a2.lerp(b2, s / L)
					var p1 := a2.lerp(b2, minf(L, s + 4.0) / L)
					draw_line(p0, p1, Color(0.9, 0.97, 1.0, 0.85), maxf(1.0, w * 0.35))
					s += 10.0
	# drops: a bead that swells at the lip, then a streak as it falls
	for d in _drops:
		var p := Vector2(d.x, d.y)
		if d.t <= 0.35:
			var sw: float = 0.8 + 1.8 * (d.t / 0.35)
			draw_circle(p + Vector2(0, sw * 0.6), sw + 0.8, Color(0.05, 0.12, 0.25, 0.8))
			draw_circle(p + Vector2(0, sw * 0.6), sw, Color(WATER, 0.95))
		else:
			var tail: float = clampf(d.v * 0.025, 1.0, 6.0)
			draw_line(p - Vector2(0, tail), p, Color(WATER, 0.6), 2.0)
			draw_circle(p, 2.4, Color(0.05, 0.12, 0.25, 0.8))
			draw_circle(p, 1.8, Color(0.75, 0.92, 1.0, 1.0))
	for s in _splash:
		var k2: float = s.t / 0.45
		draw_arc(s.p, 2.0 + k2 * 9.0, PI, TAU, 12, Color(WATER, 0.9 * (1.0 - k2)), 1.4)
		for side in [-1.0, 1.0]:
			var q: Vector2 = s.p + Vector2(side * (2.0 + k2 * 7.0), -6.0 * k2 + 10.0 * k2 * k2)
			draw_circle(q, 1.1, Color(WATER, 1.0 - k2))

## Standing water in the hall: a tinted body and a bright rippling surface line per column, so even
## ankle-deep water is unmistakable at one-screen zoom.
func _draw_hall_water() -> void:
	var ch := JobsStormLevel.CHAMBER
	var line := PackedVector2Array()
	for x in range(ch.position.x, JobsStormLevel.EXIT.end.x):
		var depth := 0.0
		for y in range(JobsStormLevel.FLOOR_Y, ch.position.y - 1, -1):
			var c := Vector2i(x, y)
			if js.world.is_solid(c):
				continue
			depth += clampf(js.water_at(c), 0.0, 1.0)
		var floor_y := (JobsStormLevel.FLOOR_Y + 1) * TS
		if JobsStormLevel.SILL.has(Vector2i(x, JobsStormLevel.FLOOR_Y)) and js.world.is_solid(Vector2i(x, JobsStormLevel.FLOOR_Y)):
			floor_y = JobsStormLevel.FLOOR_Y * TS
		if depth < 0.12:
			if line.size() > 0:
				_flush_line(line)
				line = PackedVector2Array()
			continue
		var top := floor_y - depth * TS
		draw_rect(Rect2(x * TS, top, TS, floor_y - top), Color(0.25, 0.55, 0.95, 0.22))
		var wv := sin(_t * 3.0 + x * 0.9) * 0.8
		line.append(Vector2(x * TS, top + wv))
		line.append(Vector2(x * TS + TS, top + sin(_t * 3.0 + (x + 1) * 0.9) * 0.8))
	if line.size() > 0:
		_flush_line(line)

func _flush_line(line: PackedVector2Array) -> void:
	draw_polyline(line, Color(0.05, 0.15, 0.3, 0.6), 3.0)
	draw_polyline(line, Color(0.8, 0.95, 1.0, 0.95), 1.6)

## Brood in water flash red with a ring that empties as they drown.
func _draw_brood_alarm() -> void:
	var flash := 0.5 + 0.5 * sin(_t * 12.0)
	for b in scen.brood:
		if b.lost or b.carrier != null:
			continue
		if js.water_at(b.cell) < 0.25:
			continue
		var p: Vector2 = b.pos
		draw_circle(p, 7.0, Color(1.0, 0.25, 0.2, 0.25 * flash))
		draw_arc(p, 7.5, 0, TAU, 20, Color(0, 0, 0, 0.6), 2.6)
		draw_arc(p, 7.5, -PI * 0.5, -PI * 0.5 + TAU * clampf(b.health, 0.0, 1.0), 20,
			Color(1.0, 0.35, 0.25).lerp(Color(1, 0.9, 0.5), flash * 0.5), 1.8)
