extends BandThreat
## Band 4, Sporelight Grottoes: SPORE BLOOMS.
## Puffballs swell on the grotto walls by the colony's tunnels and burst into drifting spore clouds; ants
## that breathe them sicken (slow, weak jaws) until they have had clean air for a while.
##   TELEGRAPH  a puffball swells and glows on a wall near the dig (about 14 s): bite it now and it pops
##              harmlessly (and pays fungus).
##   EVENT      it bursts: a green cloud spreads through the open tunnels, drifting up, thinning slowly.
##              Ants in it sicken: half speed and weak jaws, until ~15 s after they leave it.
##   ANSWERS    Vent shaft (build): pulls the cloud out around it (visible updraft)
##              Spore curtain (build): a hanging door, ants pass, spores don't
##              Spore Filters (shop): ants sicken four times slower and recover faster
##              Divers (caste): they hold their breath, spores don't touch them
##              Pop it early (tactic): bite the swelling puffball before it bursts
##              (Glow Lanterns III also burn spores off around every lamp)
##   RESOLVED   the cloud thins away ("the air clears"); the band counts handled once a vent, a curtain
##              or the filters are in place.

const MAX_BLOOMS := 6
const FIRST_GAP := 12.0
const GAP := Vector2(40.0, 58.0)
const WARN := 14.0
const BURST := 10.0           ## spore mass a puffball releases
const STEP := 0.12
const DIFFUSE := 0.18
const RISE := 0.1             ## share of a cell's outflow that prefers the cell above (spores hang, barely rising)
const DECAY := 0.008          ## per second
const SICK_AT := 0.06         ## density an ant notices
const SICK_FULL := 1.0
const RECOVER := 0.07         ## sickness lost per second in clean air
const VENT_R := 6.0
const VENT_RATE := 0.9
const ACC := Color("8af07a")

var js: JobsSystem
var gas := {}                 ## Vector2i -> density
var sick := {}                ## Ant -> sickness (0..1.5)
var blooms: Array[Dictionary] = []  ## {wall, out, t, state: warn/burst/gone/popped}
var _t := 0.0
var _clock := FIRST_GAP
var _step_t := 0.0
var _made := 0
var _cleared_said := true
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	id = "spores"
	band_tier = 4
	title = "Spore blooms"
	blurb = "Puffballs swell on the grotto walls and burst into spore clouds. Ants that breathe them sicken: slow, weak jaws, until they get clean air."
	answers = [
		{"kind": "tactic", "name": "Pop it early", "how": "Bite a swelling puffball before it bursts: no cloud, and it pays fungus"},
		{"kind": "build", "name": "Vent shaft / Spore curtain", "how": "A vent pulls the cloud out; a curtain hangs in a tunnel: ants pass, spores don't"},
		{"kind": "upgrade", "name": "Spore Filters", "how": "Ants sicken four times slower and recover faster (Glow Lanterns III burn spores too)"},
		{"kind": "caste", "name": "Divers", "how": "Divers hold their breath: spores don't touch them", "where": "Menu > Evolve, Menu > Brood"},
	]

func accent() -> Color:
	return ACC

func setup(main: Node) -> void:
	super.setup(main)
	js = main.js
	_rng.seed = 4409
	ThreatDirector.add_build("spore_vent", "Vent shaft", _vent_icon, {"stone": 14, "fiber": 6}, _vent_ok, _vent_place, _vent_draw,
		"Pulls spore clouds out around it", 4)
	ThreatDirector.add_build("spore_curtain", "Spore curtain", _curtain_icon, {"fiber": 10, "fungus": 4}, _curtain_ok, _curtain_place, _curtain_draw,
		"Ants pass, spores don't", 4, _spans)
	EconUpgradeIcons.custom["filters"] = _filters_icon
	world.tile_dug.connect(_on_dug)
	world.tile_changed.connect(func(c: Vector2i) -> void:
		if world.is_solid(c):
			gas.erase(c))

func _in_band(r: int) -> bool:
	var b := ThreatDirector.band_rows(band_tier)
	return r >= b.x and r <= b.y

# ------------------------------------------------------------------ tick

func tick(dt: float) -> void:
	_t += dt
	var deep := ThreatDirector.deepest()
	var b := ThreatDirector.band_rows(band_tier)
	if deep >= b.x + 4 and deep <= b.y + 20 and _made < MAX_BLOOMS:
		_clock -= dt
		if _clock <= 0.0:
			_clock = _rng.randf_range(GAP.x, GAP.y)
			_new_bloom()
	for bl in blooms:
		bl.t = float(bl.t) + dt
		if bl.state == "warn" and float(bl.t) >= WARN:
			if world.is_solid(bl.wall):
				bl.state = "burst"
				bl.t = 0.0
				main.fx.sfx.play("crunch", 1.7, -6.0)
				main.fx.punch(0.2, Vector2(0, 2))
				ThreatDirector.say("A puffball burst! Spores drift through the tunnels", MsgLine.ALARM, ACC, "fungus", 3.0)
				_cleared_said = false
			else:
				bl.state = "popped"
		elif bl.state == "burst":
			if float(bl.t) < 3.0 and world.is_open(bl.out):
				gas[bl.out] = float(gas.get(bl.out, 0.0)) + BURST / 3.0 * dt
			elif float(bl.t) >= 3.0:
				bl.state = "gone"
	_run_spores(dt)
	_tick_ants(dt)
	if not _cleared_said and gas.is_empty():
		_cleared_said = true
		ThreatDirector.say("The spore cloud has thinned: the air is clear", MsgLine.NORMAL, Color("9be07e"), "check", 2.6)
	if not handled and _made > 0 and (Game.level("filters") > 0 or not ThreatDirector.placed("spore_vent").is_empty() or not ThreatDirector.placed("spore_curtain").is_empty()):
		handled = true
		ThreatDirector.say("Spore blooms answered: your colony breathes easier", MsgLine.HIGH, Color("9be07e"), "check", 3.0)
	queue_redraw()

func _run_spores(dt: float) -> void:
	_step_t += dt
	while _step_t >= STEP:
		_step_t -= STEP
		_diffuse(STEP)

## No new blooms, but the cloud that is out thins away. (The ants it had made sick are well again: _lift().)
func rest(dt: float) -> void:
	if gas.is_empty() and sick.is_empty():
		return
	_t += dt
	sick.clear()
	_run_spores(dt)
	queue_redraw()

func _new_bloom() -> void:
	var deep := ThreatDirector.deepest()
	var front: Vector2i = main._front if main._front.x >= 0 else Vector2i(SliceWorld.SHAFT_X, deep)
	var best := {}
	var bs := -INF
	var reach := js.reach()
	for i in 220:
		var c := Vector2i(front.x + _rng.randi_range(-10, 10), deep - _rng.randi_range(1, 8))   # by the dig face, where the ants work
		if not reach.has(c) or not _in_band(c.y):
			continue
		for d: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
			var w := c + d
			var t := world.get_tile(w)
			if not world.is_solid(w) or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) > 4:
				continue
			var taken := false
			for o in blooms:
				if o.wall == w:
					taken = true
			if taken:
				continue
			var sc := -absf(c.x - front.x) * 0.25 - absf(c.y - (deep - 4)) * 0.3 + _rng.randf() * 3.0
			if sc > bs:
				bs = sc
				best = {"wall": w, "out": c}
	if best.is_empty():
		_clock = 6.0
		return
	_made += 1
	blooms.append({"wall": best.wall, "out": best.out, "t": 0.0, "state": "warn"})
	ThreatDirector.announce(self)
	ThreatDirector.say("A puffball swells on the wall: bite it before it bursts!", MsgLine.HIGH, ACC, "fungus", 3.2)

func _on_dug(c: Vector2i, _old: int) -> void:
	for bl in blooms:
		if bl.wall == c and bl.state == "warn":
			bl.state = "popped"
			Game.add_res("fungus", 2)
			js.floater.emit("popped! +2 fungus", WorldData.cell_to_pos(c) + Vector2(0, -12), ACC, null)
			ThreatDirector.say("Puffball popped before it burst: +2 fungus", MsgLine.HIGH, Color("9be07e"), "check", 2.6)

func _blocked_edge(a: Vector2i, b: Vector2i, curtains: Array) -> bool:
	for cu: Dictionary in curtains:
		if (cu.data.cells as Array).has(a) != (cu.data.cells as Array).has(b):
			return true
		if (cu.data.cells as Array).has(a) and (cu.data.cells as Array).has(b):
			continue
	return false

## Spores spread to open neighbours (a curtain stops them), drift upward, thin out; vents and warm
## lamps take them away.
func _diffuse(dt: float) -> void:
	if gas.is_empty():
		return
	var curtains := ThreatDirector.placed("spore_curtain")
	var vents := ThreatDirector.placed("spore_vent")
	var burn := Game.level("lanterns") >= 3
	var lamps: Array = main.late.lamps if burn else []
	var nw := {}
	for c: Vector2i in gas:
		var d: float = gas[c]
		var keep := d
		var outs: Array[Vector2i] = []
		for n: Vector2i in [c + Vector2i(0, -1), c + Vector2i(-1, 0), c + Vector2i(1, 0), c + Vector2i(0, 1)]:
			if world.is_open(n) and (curtains.is_empty() or not _blocked_edge(c, n, curtains)):
				outs.append(n)
		for n in outs:
			var o := float(gas.get(n, 0.0))
			if o < d:
				var f := (d - o) * DIFFUSE * (1.0 + RISE if n.y < c.y else (1.0 - RISE if n.y > c.y else 1.0)) * 0.5
				nw[n] = float(nw.get(n, 0.0)) + f
				keep -= f
		nw[c] = float(nw.get(c, 0.0)) + keep
	gas.clear()
	for c: Vector2i in nw:
		var d: float = nw[c] * (1.0 - DECAY * dt)
		var p := WorldData.cell_to_pos(c)
		for v: Dictionary in vents:
			var dist := Vector2(c - (v.cell as Vector2i)).length()
			if dist <= VENT_R:
				d -= VENT_RATE * dt * (1.0 - dist / (VENT_R + 1.0))
				v.data.pull = float(v.data.get("pull", 0.0)) + 0.02
		for l: Dictionary in lamps:
			if (l.p as Vector2).distance_to(p) < 48.0:
				d -= 0.5 * dt
		if d > 0.01:
			gas[c] = d

func _tick_ants(dt: float) -> void:
	var filt := Game.level("filters") > 0
	for a in js.ants:
		var d := maxf(float(gas.get(a.cell, 0.0)), float(gas.get(WorldData.pos_to_cell(a.position), 0.0)))
		var s := float(sick.get(a, 0.0))
		if a.caste == "diver":
			d = 0.0
		if d >= SICK_AT:
			s = minf(1.5, s + (0.15 + d) * dt * (0.25 if filt else 1.0) * 1.4)
		else:
			s = maxf(0.0, s - RECOVER * dt * (2.0 if filt else 1.0))
		if s > 0.0:
			sick[a] = s
		else:
			sick.erase(a)
		var k := clampf(s / SICK_FULL, 0.0, 1.0)
		if k > 0.25:
			ThreatDirector.slow(a, "spores", lerpf(1.0, 0.5, k), lerpf(1.0, 0.45, k))
		else:
			ThreatDirector.slow(a, "spores", 1.0, 1.0)
	for a in sick.keys():
		if not is_instance_valid(a):
			sick.erase(a)

func _sick_count() -> int:
	var n := 0
	for a in sick:
		if float(sick[a]) > 0.25:
			n += 1
	return n

# ------------------------------------------------------------------ status / chip

func status() -> String:
	for bl in blooms:
		if bl.state == "warn":
			return "Puffball swelling: bite it! %ds" % maxi(0, int(WARN - float(bl.t)))
	if not gas.is_empty():
		var n := _sick_count()
		return "Spore cloud: %d ant%s sick" % [n, "" if n == 1 else "s"] if n > 0 else "Spore cloud drifting"
	var n2 := _sick_count()
	if n2 > 0:
		return "%d ant%s recovering from spores" % [n2, "" if n2 == 1 else "s"]
	return ""

func urgency() -> float:
	for bl in blooms:
		if bl.state == "warn":
			return 0.8
	if not gas.is_empty():
		return 0.6
	return 0.2 if not sick.is_empty() else 0.0

func focus_cell() -> Vector2i:
	for bl in blooms:
		if bl.state == "warn" or bl.state == "burst":
			return bl.out
	var best := Vector2i(-1, -1)
	var bd := 0.0
	for c: Vector2i in gas:
		if float(gas[c]) > bd:
			bd = gas[c]
			best = c
	return best

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 40.0
	ci.draw_circle(c + Vector2(0, -2) * k, 12 * k, Color("5ac06a"))
	ci.draw_circle(c + Vector2(-4, -6) * k, 3 * k, Color("c8ffb0"))
	ci.draw_rect(Rect2(c + Vector2(-4, 8) * k, Vector2(8, 9) * k), Color("e8f0d0"))
	for i in 5:
		var a := -2.4 + i * 0.4
		ci.draw_circle(c + Vector2(cos(a), sin(a)) * 18 * k, 2.2 * k, Color(ACC, 0.8))

# ------------------------------------------------------------------ world drawing

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in gas:
		var d: float = gas[c]
		var p := WorldData.cell_to_pos(c)
		var a := clampf(0.12 + d * 0.8, 0.0, 0.6)
		draw_rect(Rect2(p - Vector2(ts, ts) * 0.5, Vector2(ts, ts)), Color(0.45, 0.85, 0.35, a * 0.6))
		if d > 0.05:   # billowing puffs spill a little past the cell, so the cloud reads as gas, not tiles
			var wob := Vector2(sin(_t * 1.7 + c.x * 1.3), cos(_t * 1.3 + c.y * 0.9)) * 3.0
			draw_circle(p + wob, ts * (0.55 + 0.35 * clampf(d, 0.0, 1.0)), Color(0.6, 1.0, 0.45, a * 0.55))
			if (c.x + c.y) % 3 == 0:
				draw_circle(p - wob, 1.1, Color(0.85, 1.0, 0.6, minf(1.0, d * 2.0)))
	for bl in blooms:
		var wp := WorldData.cell_to_pos(bl.wall)
		var op := WorldData.cell_to_pos(bl.out)
		var cap := wp.lerp(op, 0.45)
		if bl.state == "warn":
			var k := clampf(float(bl.t) / WARN, 0.0, 1.0)
			var r := 3.5 + 5.0 * k + sin(_t * (4.0 + 8.0 * k)) * 0.8 * k
			draw_circle(cap, r + 6.0, Color(0.5, 1.0, 0.4, 0.12 + 0.2 * k))
			draw_circle(cap, r, Color("4fae5c"))
			draw_circle(cap + Vector2(-r * 0.3, -r * 0.3), r * 0.35, Color(0.85, 1.0, 0.7, 0.8))
			for i in 6:
				var ang := _t * 0.8 + i * 1.05
				draw_circle(cap + Vector2(cos(ang), sin(ang)) * (r + 4.0 + 2.0 * sin(_t * 3.0 + i)), 0.9, Color(0.8, 1.0, 0.6, 0.8))
			draw_arc(cap, r + 9.0, -PI * 0.5, -PI * 0.5 + TAU * k, 24, Color(1, 0.55, 0.35, 0.9), 1.6)
		elif bl.state == "burst" or bl.state == "gone":
			draw_arc(cap, 4.0, PI * 0.1, PI * 0.9, 8, Color(0.5, 0.6, 0.4, 0.8), 1.5)
	# sick ants: a sickly green halo and a wobbling spore dot over the head
	for a in sick:
		if is_instance_valid(a) and float(sick[a]) > 0.25:
			var k := clampf(float(sick[a]), 0.0, 1.0)
			draw_circle(a.position, 7.0, Color(0.5, 1.0, 0.3, 0.18 * k))
			draw_circle(a.position + Vector2(sin(_t * 5.0 + a.get_instance_id()) * 2.0, -9.0), 1.6, Color(0.6, 1.0, 0.4, 0.9 * k))

# ------------------------------------------------------------------ Vent shaft (build)

func _vent_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Vents go in an open tunnel"
	for v: Dictionary in ThreatDirector.placed("spore_vent"):
		if Vector2(v.cell - c).length() < 3.0:
			return "There is a vent here already"
	return ""

func _vent_place(c: Vector2i) -> Variant:
	return {"pull": 0.0} if _vent_ok(c) == "" else null

func _vent_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var p := WorldData.cell_to_pos(c)
	var ghost: bool = data.get("ghost", false)
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 1.0
	if ghost:
		ci.draw_arc(p, VENT_R * ts, 0, TAU, 40, Color(tint, 0.4), 1.0)
	# a ring grille with turning vanes
	ci.draw_circle(p, ts * 0.62, Color(Color("3a3a3a") * tint, a))
	ci.draw_arc(p, ts * 0.62, 0, TAU, 16, Color(Color("b0b8a8") * tint, a), 1.4)
	var spin := _t * (6.0 if float(data.get("pull", 0.0)) > 0.0 else 1.5)
	for i in 4:
		var ang := spin + i * PI * 0.5
		ci.draw_line(p, p + Vector2(cos(ang), sin(ang)) * ts * 0.5, Color(Color("d8e0c8") * tint, a), 1.4)
	if not ghost and float(data.get("pull", 0.0)) > 0.0:
		data.pull = maxf(0.0, float(data.pull) - 0.05)
		for i in 5:   # updraft: spores sucked toward the grille
			var k := fmod(_t * 1.4 + i * 0.2, 1.0)
			var ang2 := i * 1.26 + _t
			var q := p + Vector2(cos(ang2), sin(ang2)) * ts * 3.0 * (1.0 - k)
			ci.draw_circle(q, 1.2, Color(0.7, 1.0, 0.5, 0.9 * (1.0 - k)))

func _vent_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_circle(c, 18 * k, Color("3a3a3a"))
	ci.draw_arc(c, 18 * k, 0, TAU, 24, Color("c8d0b8"), 3 * k)
	for i in 4:
		var ang := 0.4 + i * PI * 0.5
		ci.draw_line(c, c + Vector2(cos(ang), sin(ang)) * 15 * k, Color("e0e8d0"), 3 * k)
	ci.draw_circle(c + Vector2(-13, -13) * k, 3 * k, ACC)
	ci.draw_circle(c + Vector2(14, -10) * k, 2.5 * k, ACC)

# ------------------------------------------------------------------ Spore curtain (build)

func _span(c: Vector2i) -> Array[Vector2i]:
	var hz: Array[Vector2i] = [c]
	var vt: Array[Vector2i] = [c]
	for dir in [-1, 1]:
		var k := 1
		while k <= 4 and world.is_open(c + Vector2i(dir * k, 0)):
			hz.append(c + Vector2i(dir * k, 0))
			k += 1
		k = 1
		while k <= 4 and world.is_open(c + Vector2i(0, dir * k)):
			vt.append(c + Vector2i(0, dir * k))
			k += 1
	return hz if hz.size() <= vt.size() else vt

func _spans(e: Dictionary) -> bool:
	return _span(e.cell).size() <= 4

func _curtain_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Curtains hang in an open tunnel"
	if _span(c).size() > 4:
		return "Too wide here: pick a narrow tunnel"
	for k: Dictionary in ThreatDirector.placed("spore_curtain"):
		if (k.data.cells as Array).has(c):
			return "There is a curtain here already"
	return ""

func _curtain_place(c: Vector2i) -> Variant:
	return {"cells": _span(c)} if _curtain_ok(c) == "" else null

func _curtain_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var ghost: bool = data.get("ghost", false)
	var cells: Array = (_span(c) if world.is_open(c) else [c]) if ghost else data.cells
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 0.92
	for k: Vector2i in cells:
		var p := WorldData.cell_to_pos(k)
		var r := Rect2(p - Vector2(ts, ts) * 0.5, Vector2(ts, ts))
		if ghost:
			ci.draw_rect(r, Color(tint, 0.25))
		# woven fiber strands, swaying a little
		for i in 4:
			var x := r.position.x + 1.5 + i * 3.0
			var sway := sin(_t * 2.0 + i + k.y) * 0.8
			ci.draw_line(Vector2(x, r.position.y), Vector2(x + sway, r.end.y), Color(Color("dcbc72") * tint, a), 1.6)
		ci.draw_line(Vector2(r.position.x, r.position.y + 1), Vector2(r.end.x, r.position.y + 1), Color(Color("8a6a3a") * tint, a), 1.6)

func _curtain_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_line(c + Vector2(-18, -16) * k, c + Vector2(18, -16) * k, Color("8a6a3a"), 4 * k)
	for i in 6:
		var x := -15.0 + i * 6.0
		ci.draw_line(c + Vector2(x, -16) * k, c + Vector2(x + sin(i) * 2.0, 17) * k, Color("dcbc72"), 3 * k)
	ci.draw_circle(c + Vector2(20, 4) * k, 3 * k, ACC)

func _filters_icon(ci: CanvasItem, c: Vector2, s: float, _lvl: int, a := 1.0) -> void:
	# an ant head with a fiber mask
	ci.draw_circle(c, s * 0.3, Color(0.35, 0.22, 0.15, a))
	ci.draw_rect(Rect2(c + Vector2(-s * 0.26, s * 0.02), Vector2(s * 0.52, s * 0.2)), Color(0.86, 0.74, 0.45, a))
	for i in 4:
		ci.draw_line(c + Vector2(-s * 0.2 + i * s * 0.13, s * 0.03), c + Vector2(-s * 0.2 + i * s * 0.13, s * 0.21), Color(0.55, 0.42, 0.22, a), maxf(1.0, s * 0.03))
	ci.draw_circle(c + Vector2(-s * 0.12, -s * 0.1), s * 0.06, Color(1, 1, 1, a))
	ci.draw_circle(c + Vector2(s * 0.12, -s * 0.1), s * 0.06, Color(1, 1, 1, a))
	for i in 5:
		var ang := -2.6 + i * 0.45
		ci.draw_circle(c + Vector2(cos(ang), sin(ang)) * s * 0.42, s * 0.04, Color(ACC, a))

# ------------------------------------------------------------------ pacing bot

## The pacing bot: marks a swelling puffball for the diggers (pop it early), puts a vent by a cloud,
## and buys Spore Filters when they don't eat the next Mandibles.
func bot_act(_bot: Node) -> String:
	for bl in blooms:
		if bl.state == "warn" and not bl.get("bot", false):
			bl.bot = true
			js.designate_dig(bl.wall)
			return "marked the puffball at %s to pop it" % str(bl.wall)
	if not gas.is_empty() and ThreatDirector.placed("spore_vent").is_empty() and Game.can_afford(ThreatDirector.BUILDS["spore_vent"].cost):
		var c := focus_cell()
		if c.x >= 0 and ThreatDirector.inst.place_now("spore_vent", c) == "":
			return "vent shaft by the spore cloud at %s" % str(c)
	if _made > 0 and EconUpgrades.can_buy("filters") and not _bot.call("_competes", EconUpgrades.next_cost("filters"), EconUpgrades.next_cost("mandibles") if not EconUpgrades.is_maxed("mandibles") else {}):
		_bot.call("_buy", "filters")
		return "bought Spore Filters"
	return ""
