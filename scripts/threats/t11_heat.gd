extends BandThreat
## Band 11, Furnace Seas: HEAT.
## Below the peridot crust the rock is hot. Every ant in the band slowly heats up (a little bar over it
## turns from yellow to red, the ant glows); a hot ant slows down, a full one FAINTS for a few seconds
## (steam puffs, it can't work). In wide caverns a MAGMA TIDE rises every so often: the cavern floor
## glows and bubbles (telegraph), then a molten sheet climbs a few cells - ants caught in it overheat at
## once and one left fainted in it is lost.
## Answers (the threat card lists them):
##   upgrade  Heat Shield (Shop): I heat builds half as fast, II ants never faint
##   build    Cooling Vent (Build tool): a frosty vent; ants within 7 cells cool fast (blue sparkle)
##   caste    Divers: their wet air film keeps them cool (they heat 4x slower)
##   tactic   narrow bores: the magma tide only rises in wide caverns; water near ants cools them too
## Resolved: an answer in place and no ant fainted for a while -> "Heat under control" (+stone, +iron).

const HEAT_TIME := 45.0        ## seconds for an unprotected ant at the top of the band to heat fully
const COOL_TIME := 7.0         ## seconds to cool fully by a vent / water
const COOL_OUT := 14.0         ## ...or anywhere above the band
const FAINT_T := 6.0
const VENT_R := 7.0            ## cells
const TIDE_EVERY := Vector2(55.0, 80.0)
const TIDE_WARN := 12.0   ## (readability: long enough to see it, get the ants out or place a vent)
const TIDE_RISE := 7.0
const TIDE_HOLD := 6.0
const TIDE_MAX := 3            ## cells the tide climbs over the cavern floor
const TIDE_KILL := 3.5         ## seconds fainted inside the tide before the ant is lost
const CALM_FOR := 40.0         ## seconds with an answer in place and no faint -> resolved
const KEY := "t11_heat"

var heat := {}                 ## Ant -> 0..1
var faint := {}                ## Ant -> seconds left fainted
var in_tide := {}              ## Ant -> seconds fainted inside the tide
var _vents: Array[Vector2i] = []   ## placed Cooling Vents (refreshed from ThreatDirector.placed each tick)
var faints := 0
var lost := 0
var phase := 0                 ## 0 far, 1 telegraph shown, 2 event (in the band)
var resolved := false
var _calm_t := 0.0
var _t := 0.0
var _gate := 3280
var _last := 3899
var _told_hot := false
var _told_faint := false
# magma tide
var tide := {}                 ## {} or {cells: Array[Vector2i], floor: int, t: float, stage: 0 warn 1 rise 2 hold 3 fall}
var _tide_clock := 40.0
var _puffs: Array[Dictionary] = []   ## steam puffs {p, t}
var _over: Node2D                     ## draws above the ants

func _init() -> void:
	id = "heat"
	band_tier = 11
	title = "Furnace heat"
	blurb = "Ants overheat in the hot rock: hot ants slow, full ones faint. Magma tides rise in wide caverns."
	answers = [
		{"kind": "upgrade", "name": "Heat Shield", "how": "Heat builds half as fast; tier II: no fainting"},
		{"kind": "build", "name": "Cooling Vent", "how": "Ants within 7 cells of it cool off fast"},
		{"kind": "caste", "name": "Divers", "how": "Their wet air film keeps them cool (4x slower heat)"},
		{"kind": "tactic", "name": "Narrow bores, water", "how": "Magma tides only rise in wide caverns; water near ants cools them"},
	]

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	_register_build()
	CThreatIcons.register()
	_over = CThreatKit.overlay(self, _draw_over)

func accent() -> Color:
	return Color("ff7a3a")

func urgency() -> float:
	if not tide.is_empty() and int(tide.stage) <= 2:
		return 1.0
	var f := CThreatKit.front(main)
	if f.y > _last + 2:
		return 0.15   # the colony has dug on below the Furnace: ants passing through still heat, quietly
	return 0.8 if not faint.is_empty() else (0.4 if phase >= 2 and not resolved else 0.1)

func focus_cell() -> Vector2i:
	if not tide.is_empty():
		return tide.at
	return CThreatKit.front(main)

## A thermometer with a flame behind it.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var fl := PackedVector2Array()
	for i in 12:
		var ang := i * TAU / 12.0
		var r := s * (0.42 if i % 2 == 0 else 0.3)
		fl.append(c + Vector2(cos(ang - PI / 2), sin(ang - PI / 2)) * r)
	ci.draw_colored_polygon(fl, Color(1.0, 0.45, 0.12, 0.85))
	ci.draw_line(c + Vector2(0, -0.3 * s), c + Vector2(0, 0.12 * s), Color(1, 0.95, 0.85), maxf(3.0, s * 0.16))
	ci.draw_circle(c + Vector2(0, 0.2 * s), s * 0.13, Color(1, 0.95, 0.85))
	ci.draw_line(c + Vector2(0, -0.1 * s), c + Vector2(0, 0.14 * s), Color(0.9, 0.15, 0.08), maxf(2.0, s * 0.08))
	ci.draw_circle(c + Vector2(0, 0.2 * s), s * 0.08, Color(0.9, 0.15, 0.08))

func status() -> String:
	# (what is happening now comes before the lasting good news)
	if not tide.is_empty() and int(tide.stage) == 0:
		return "Magma tide in %ds: get out!" % ceili(maxf(0.0, TIDE_WARN - float(tide.t)))
	if not tide.is_empty() and int(tide.stage) <= 1:
		return "Magma tide rising!"
	if not tide.is_empty() and int(tide.stage) == 2:
		return "Magma tide: keep out!"
	var hot := 0
	for a in heat:
		if is_instance_valid(a) and float(heat[a]) > 0.6:
			hot += 1
	if faint.size() > 0:
		return "%d fainted from heat" % faint.size()
	if resolved:
		return "Heat under control"
	if hot > 0:
		return "%d ants overheating" % hot
	if phase >= 2:
		return "Hot rock: ants heat up"
	return "Heat below: ants will overheat" if phase == 1 else ""

# ------------------------------------------------------------------ answers

func shield() -> int:
	return Game.level("heatshield")

const BUILD_ID := "cool_vent"
const VENT_COST := {"stone": 14, "iron": 6}

func _register_build() -> void:
	ThreatDirector.add_build(BUILD_ID, "Cooling Vent", _vent_icon, VENT_COST, _can_vent, _place_vent,
		_draw_vent, "Ants within 7 cells cool off fast", band_tier)

func _can_vent(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

func _place_vent(c: Vector2i) -> Variant:
	CThreatKit.floater(main, "cool air!", WorldData.cell_to_pos(c) + Vector2(0, -16), Color("9fe8ff"))
	CThreatKit.sfx(main, "chime", 1.3, -4.0)
	return {}

func _vent_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.38, -0.05) * s, Vector2(0.76, 0.34) * s), Color("2a4a5a"))
	ci.draw_rect(Rect2(c + Vector2(-0.38, -0.05) * s, Vector2(0.76, 0.34) * s), Color("9fe8ff"), false, maxf(2.0, s * 0.05))
	for k in 3:
		var x := (-0.22 + 0.22 * k) * s
		ci.draw_line(c + Vector2(x, -0.12 * s), c + Vector2(x + 0.06 * s, -0.42 * s), Color(0.75, 0.95, 1.0, 0.9), maxf(2.0, s * 0.05))

func _draw_vent(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c)
	var ghost := bool(data.get("ghost", false))
	var a := 0.6 if ghost else 1.0
	ci.draw_circle(p, VENT_R * CThreatKit.T, Color(0.55, 0.85, 1.0, 0.06 * a))
	ci.draw_arc(p, VENT_R * CThreatKit.T, 0, TAU, 48, Color(0.6, 0.9, 1.0, (0.3 + 0.12 * sin(_t * 2.0)) * a), 1.5)
	var base := Rect2(p + Vector2(-7, -1), Vector2(14, 7))
	ci.draw_rect(base, Color(Color("2a4a5a"), a))
	ci.draw_rect(base, Color(Color("9fe8ff"), a), false, 1.5)
	for k in 3:
		var ph := fmod(_t * 0.8 + k / 3.0, 1.0)
		var q := p + Vector2(sin(_t + k * 2.0) * 3.0, -3.0 - ph * 18.0)
		ci.draw_circle(q, 2.0 + ph * 3.0, Color(0.75, 0.95, 1.0, 0.45 * (1.0 - ph) * a))

func _cool_spot(a: Ant) -> int:
	## 1 = by a vent, 2 = by water, 0 = none
	for v in _vents:
		if Vector2(a.cell - v).length() <= VENT_R:
			return 1
	var w := world
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := a.cell + Vector2i(dx, dy)
			if w.in_bounds(c) and w.water[w.idx(c)] > 0.1:
				return 2
	return 0

func _caste_k(a: Ant) -> float:
	return 0.25 if a.caste == "diver" else 1.0

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_t += delta
	var f := CThreatKit.front(main)
	_vents = CThreatKit.placed_cells(BUILD_ID)
	if phase == 0 and f.y >= _gate - 60 and f.y < _last:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say("Heat ahead: below the peridot crust ants overheat and faint", MsgLine.HIGH, 3.6, Color("ff8a4a"), "info")
	if phase <= 1 and f.y >= _gate + 2 and f.y <= _last:
		phase = 2
		active = true
	_tick_heat(delta)
	_tick_tide(delta, f)
	_tick_resolve(delta)
	for p in _puffs:
		p.t += delta
	_puffs = _puffs.filter(func(p: Dictionary) -> bool: return float(p.t) < 1.4)
	queue_redraw()
	_over.queue_redraw()

func _tick_heat(delta: float) -> void:
	var lvl := shield()
	var gain_k := 0.5 if lvl >= 1 else 1.0
	for a: Ant in CThreatKit.ants(main):
		var h := float(heat.get(a, 0.0))
		var y := a.cell.y
		var inside := y >= _gate + 2 and y <= _last
		var spot := _cool_spot(a) if inside or h > 0.0 else 0
		if inside and spot == 0:
			var depth_k := 1.0 + float(y - _gate) / 500.0
			h += delta / HEAT_TIME * depth_k * gain_k * _caste_k(a)
		elif spot > 0:
			h -= delta / COOL_TIME
			if h > 0.05 and randf() < delta * 3.0:
				_puffs.append({"p": a.position + Vector2(randf_range(-4, 4), -6), "t": 0.0, "cool": true})
		else:
			h -= delta / COOL_OUT
		if lvl >= 2:
			h = minf(h, 0.8)
		h = clampf(h, 0.0, 1.0)
		if faint.has(a):
			faint[a] = float(faint[a]) - delta
			if randf() < delta * 4.0:
				_puffs.append({"p": a.position + Vector2(randf_range(-4, 4), -4), "t": 0.0, "cool": false})
			if float(faint[a]) <= 0.0:
				faint.erase(a)
				h = 0.55
		elif h >= 1.0:
			faint[a] = FAINT_T
			faints += 1
			_calm_t = 0.0
			CThreatKit.floater(main, "fainted!", a.position + Vector2(0, -12), Color("ff7a4a"))
			if not _told_faint:
				_told_faint = true
				MsgLine.say("An ant fainted from the heat: build a Cooling Vent or buy a Heat Shield", MsgLine.HIGH, 4.0, Color("ff8a4a"), "info")
		elif h > 0.6 and not _told_hot:
			_told_hot = true
			MsgLine.say("Ants are overheating in the Furnace: hot ants slow down", MsgLine.NORMAL, 3.0, Color("ffb04a"), "info")
		if h <= 0.0 and not faint.has(a):
			heat.erase(a)
		else:
			heat[a] = h
		# hot ants slow: from 50% heat down to 45% speed; fainted ones stand still and can't dig
		var k := 1.0
		if faint.has(a):
			k = 0.04
		elif h > 0.5:
			k = lerpf(1.0, 0.45, (h - 0.5) / 0.5)
		CThreatKit.slow(a, KEY, k, 0.05 if faint.has(a) else (k if h > 0.5 else 1.0))
	for a in heat.keys():
		if not is_instance_valid(a):
			heat.erase(a)
			faint.erase(a)
			in_tide.erase(a)

# ------------------------------------------------------------------ magma tide

func _tick_tide(delta: float, f: Vector2i) -> void:
	if phase < 2:
		return
	if tide.is_empty():
		_tide_clock -= delta
		if _tide_clock <= 0.0:
			_tide_clock = randf_range(TIDE_EVERY.x, TIDE_EVERY.y)
			_start_tide(f)
		return
	tide.t = float(tide.t) + delta
	var st := int(tide.stage)
	var dur: float = [TIDE_WARN, TIDE_RISE, TIDE_HOLD, TIDE_RISE * 0.6][st]
	if float(tide.t) >= dur:
		tide.t = 0.0
		tide.stage = st + 1
		if st == 0:
			MsgLine.say("Magma tide! Get the ants out of the cavern", MsgLine.ALARM, 3.0, Color("ff6a2a"), "info")
			CThreatKit.sfx(main, "boom", 0.6, -3.0)
			CThreatKit.shake(main, 0.25, Vector2(0, 3))
		if st == 3:
			tide = {}
			in_tide.clear()
			return
	var lv := tide_level()
	if lv <= 0.0:
		return
	var floor_y := int(tide.floor)
	var cells: Dictionary = tide.cells
	for a: Ant in CThreatKit.ants(main):
		if not cells.has(a.cell) or float(floor_y - a.cell.y) >= lv:
			in_tide.erase(a)
			continue
		var h := float(heat.get(a, 0.0))
		heat[a] = minf(1.0, h + delta * (0.35 if shield() >= 2 else 0.7))
		if faint.has(a):
			in_tide[a] = float(in_tide.get(a, 0.0)) + delta
			if float(in_tide[a]) >= TIDE_KILL * (2.0 if shield() >= 1 else 1.0):
				in_tide.erase(a)
				heat.erase(a)
				faint.erase(a)
				lost += 1
				CThreatKit.floater(main, "burned!", a.position + Vector2(0, -12), Color("ff5a2a"))
				CThreatKit.lose(main, a, "heat")

## Current tide height in cells over the cavern floor (0 while it only glows).
func tide_level() -> float:
	if tide.is_empty():
		return 0.0
	var st := int(tide.stage)
	var t := float(tide.t)
	match st:
		1:
			return TIDE_MAX * clampf(t / TIDE_RISE, 0.0, 1.0)
		2:
			return float(TIDE_MAX)
		3:
			return TIDE_MAX * (1.0 - clampf(t / (TIDE_RISE * 0.6), 0.0, 1.0))
	return 0.0

## The tide picks the widest cavern near the front (wide = 5+ open cells across). Narrow bores are safe.
func _start_tide(f: Vector2i) -> void:
	var best := Vector2i(-1, -1)
	var bd := INF
	var w := world
	for dy in range(-30, 31, 2):
		for dx in range(-30, 31, 2):
			var c := f + Vector2i(dx, dy)
			if c.y < _gate + 2 or c.y > _last or not w.in_bounds(c) or not w.is_open(c):
				continue
			if w.is_open(c + Vector2i(0, 1)):
				continue   # a floor cell
			if CThreatKit.span_w(w, c, 6) < 5:
				continue
			var d := Vector2(c - f).length()
			if d < bd:
				bd = d
				best = c
	if best.x < 0:
		return
	# flood the cavern's low part from that floor cell (wide rows only, within 16 cells)
	var seen := {best: true}
	var q: Array[Vector2i] = [best]
	var floor_y := best.y
	while not q.is_empty() and seen.size() < 600:
		var c: Vector2i = q.pop_back()
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if seen.has(n) or not w.in_bounds(n) or not w.is_open(n) or Vector2(n - best).length() > 16.0:
				continue
			if n.y < best.y - TIDE_MAX - 1 or CThreatKit.span_w(w, n, 4) < 4:
				continue
			seen[n] = true
			floor_y = maxi(floor_y, n.y)
			q.append(n)
	tide = {"cells": seen, "floor": floor_y, "t": 0.0, "stage": 0, "at": best}
	MsgLine.say("The cavern floor glows: a magma tide is coming", MsgLine.HIGH, 3.0, Color("ff8a3a"), "info")

# ------------------------------------------------------------------ resolve

func _tick_resolve(delta: float) -> void:
	if resolved or phase < 2:
		return
	handled = shield() >= 1 or not _vents.is_empty() or _diver_share() >= 0.3
	if not handled:
		_calm_t = 0.0
		return
	if faint.is_empty():
		_calm_t += delta
	if _calm_t >= CALM_FOR:
		resolved = true
		Game.add_res("stone", 12)
		Game.add_res("iron", 6)
		MsgLine.say("Heat under control! The Furnace pays: +12 stone, +6 iron", MsgLine.HIGH, 3.6, Color("9be07e"), "check")
		CThreatKit.sfx(main, "chime", 1.0, 0.0)

func _diver_share() -> float:
	var n := 0
	var d := 0
	for a: Ant in CThreatKit.ants(main):
		n += 1
		if a.caste == "diver":
			d += 1
	return float(d) / maxf(1.0, n)

# ------------------------------------------------------------------ draw

func _draw() -> void:
	var v := CThreatKit.view(main)
	var tt := _t
	# telegraph: heat haze glowing up through the crust, shimmer rising off the band's rock
	if phase >= 1:
		var T := float(CThreatKit.T)
		var gy := _gate * T
		var y0 := maxf(v.position.y, gy - 26.0 * T)
		var y1 := minf(v.end.y, (_last + 1) * T)
		if y1 > y0:
			var pulse := 0.5 + 0.5 * sin(tt * 2.2)
			for k in 6:
				var hh := (6 - k) * 2.2 * T
				draw_rect(Rect2(v.position.x, gy - hh, v.size.x, hh + 3.0 * T), Color(1.0, 0.4, 0.1, 0.025 + 0.012 * pulse))
			var n := 16
			for i in n:
				var x := v.position.x + v.size.x * (float(i) + 0.5) / n
				var span := maxf(y1 - y0, 1.0)
				var yy := y1 - fmod(tt * 30.0 + i * 97.0, span)
				var pts := PackedVector2Array()
				for k in 7:
					pts.append(Vector2(x + sin(tt * 3.0 + k * 1.3 + i) * 3.5, yy - k * 7.0))
				var fade := clampf((yy - y0) / (3.0 * T), 0.0, 1.0)
				draw_polyline(pts, Color(1.0, 0.6, 0.25, 0.32 * fade), 2.0)
	# magma tide
	if not tide.is_empty():
		var lv := tide_level()
		var floor_y := int(tide.floor)
		var glow_a := 0.25 + 0.2 * sin(tt * 8.0) if int(tide.stage) == 0 else 0.0
		for c: Vector2i in tide.cells:
			var r := Rect2(Vector2(c) * CThreatKit.T, Vector2.ONE * CThreatKit.T)
			if not v.intersects(r):
				continue
			var hgt := float(floor_y - c.y)
			if glow_a > 0.0 and c.y == floor_y or (glow_a > 0.0 and not world.is_open(c + Vector2i(0, 1))):
				draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.55), Vector2(r.size.x, r.size.y * 0.45)), Color(1.0, 0.45, 0.1, glow_a))
				if randf() < 0.04:
					_puffs.append({"p": r.get_center() + Vector2(0, 3), "t": 0.0, "cool": false})
			if lv > hgt:
				var fill := clampf(lv - hgt, 0.0, 1.0)
				var rr := Rect2(r.position + Vector2(0, r.size.y * (1.0 - fill)), Vector2(r.size.x, r.size.y * fill))
				draw_rect(rr, Color(1.0, 0.42 + 0.08 * sin(tt * 3.0 + c.x), 0.08, 0.85))
				if fill < 1.0 or not world.is_open(c + Vector2i(0, -1)) or float(floor_y - c.y + 1) >= lv:
					draw_line(rr.position, Vector2(rr.end.x, rr.position.y), Color(1.0, 0.85, 0.4, 0.9), 1.5)

## Above the ants: heat bars, the glow of hot ants, steam / cool puffs.
func _draw_over() -> void:
	var o := _over
	var v := CThreatKit.view(main)
	for a in heat:
		if not is_instance_valid(a):
			continue
		var p: Vector2 = a.position
		if not v.has_point(p):
			continue
		var h := float(heat[a])
		if h < 0.2 and not faint.has(a):
			continue
		o.draw_circle(p, 7.0 + 3.0 * h, Color(1.0, 0.35, 0.1, 0.1 + 0.22 * h))
		var bar := Rect2(p + Vector2(-8, -15), Vector2(16, 3.5))
		o.draw_rect(bar.grow(1), Color(0, 0, 0, 0.7))
		o.draw_rect(Rect2(bar.position, Vector2(bar.size.x * h, bar.size.y)), Color(1.0, 0.85, 0.2).lerp(Color(1.0, 0.25, 0.1), h))
		if faint.has(a):
			o.draw_circle(p + Vector2(0, -22), 5.0, Color(0.35, 0.08, 0.04, 0.85))
			o.draw_string(ThemeDB.fallback_font, p + Vector2(-2.5, -18), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.7, 0.4))
	for pf in _puffs:
		var k := float(pf.t) / 1.4
		var col := Color(0.8, 0.95, 1.0, 0.55 * (1.0 - k)) if bool(pf.cool) else Color(0.9, 0.85, 0.8, 0.5 * (1.0 - k))
		o.draw_circle((pf.p as Vector2) + Vector2(sin(k * 6.0) * 2.0, -k * 16.0), 2.0 + k * 4.0, col)

func _exit_tree() -> void:
	CThreatKit.clear_key(main, KEY)

## Pacing bot: Heat Shield when it can spare it, a Cooling Vent by the dig front every ~30 rows.
func bot_act(_bot: Node) -> String:
	var f := CThreatKit.front(main)
	if phase < 2 or f.y < _gate or f.y > _last:
		return ""
	return CThreatKit.bot_answer(main, "heatshield", BUILD_ID, f + Vector2i(0, -3), 30.0)
