extends BThreat
## Band X, Olivine Mantle - GAS POCKETS. Methane sits in pockets in the green rock, right across the
## shaft line. Dig into one and the gas floods the tunnels as a green haze: ants in it choke (slow, then
## faint), and a spark - the player's own jaws biting in it, or a lit lantern - sets it off.
##   TELEGRAPH  near a pocket the rock hisses and green bubbles leak from cracks: "gas pocket ahead"
##   EVENT      the pocket breaks: gas spreads through the tunnels (rising), ants choke; a spark in thick
##              gas explodes it (boom, fire through every gassed tunnel, ants in it knocked out, one in
##              the thickest lost)
##   ANSWERS    build   Vent         a vent shaft in a tunnel pulls the gas out around it
##              upgrade Gas Pump     pumps gas off the dig front (II: faster, the whole bore)
##              caste   Diver        a Diver's air bubble: divers work in gas unharmed
##              tactic  Burn it off  with the ants clear of the haze, bite it on purpose: a clean burn
##   RESOLVED   the gas cleared (vented / pumped / burnt off with nobody in it): "+amber" (peridot)

const POCKET_EVERY := 46          ## rows between pockets along the shaft line
const POCKET_R := 3
const POCKET_GAS := 46.0          ## gas released by a pocket
const RELEASE_T := 3.0
const STEP := 0.2                 ## diffusion step (s)
const DECAY := 0.012              ## per second, the rock breathes a little of it away
const CHOKE := 0.35               ## gas that slows ants
const DENSE := 0.8                ## gas that makes ants faint (after FAINT_AFTER s)
const FAINT_AFTER := 5.0
const SPARK := 0.3                ## gas a spark sets off
const VENT_R := 7.0
const VENT_RATE := 1.4            ## gas removed per second per vent (spread over its cells)
const VENT_COST := {"stone": 12, "fiber": 6}   ## not iron/amber: the Mandibles XI gate needs them

var gas := {}                     ## Vector2i -> amount (0 .. ~1.5)
var pockets: Array[Dictionary] = []   ## {c, done, told}
var _release: Array[Dictionary] = []  ## {c, left}
var _step_t := 0.0
var _choke := {}                  ## Ant -> seconds in dense gas
var _slowed := {}                 ## Ant -> true while it chokes in the haze (cough puffs)
var _out := {}                    ## Ant -> time it wakes
var _burn: Array[Dictionary] = [] ## {c, t}: fire sweeping the gassed tunnels
var _bubbles: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var breaches := 0
var blasts := 0
var skirted := 0
var burnoffs := 0
var total := 0.0
var _had_gas := false
var _pocket_near := -1
var _no_reward := false

func _init() -> void:
	id = "gas"
	band_tier = 10
	title = "Gas pockets"
	blurb = "Methane pockets: the gas chokes ants, and a spark makes it explode"
	answers = [
		{"kind": "build", "name": "Vent", "how": "A vent shaft in a tunnel pulls the gas out"},
		{"kind": "upgrade", "name": "Gas Pump", "how": "Shop: pumps gas off the dig front"},
		{"kind": "caste", "name": "Diver", "how": "Divers' air bubble: they work in gas unharmed", "where": "Menu > Evolve, Brood"},
		{"kind": "tactic", "name": "Skirt it", "how": "Bore round the hissing ring, never into it (or burn off gas with the ants clear)"},
	]

func setup(_main: Node) -> void:
	super.setup(_main)
	_rng.seed = 1010
	var y := top_row + 24
	while y < bot_row - 10:
		var cx := SliceWorld.SHAFT_X + _rng.randi_range(-2, 3)
		pockets.append({"c": Vector2i(cx, y + _rng.randi_range(0, 12)), "done": false, "told": false})
		y += POCKET_EVERY
	world.tile_dug.connect(_on_dug)
	if main.strike != null:
		main.strike.struck.connect(_on_strike)
	ThreatDirector.add_build("vent", "Gas Vent", _icon_vent, VENT_COST, vent_why, _place_vent, _draw_vent,
		"A vent shaft: pulls the gas out around it", band_tier)

func _icon_vent(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.vent_icon(ci, c, sz)


func accent() -> Color:
	return Color("a8e060")

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	BThreatArt.gas_icon(ci, c, s)

func urgency() -> float:
	if total > 2.0:
		return clampf(0.5 + total / 60.0, 0.5, 1.0)
	return 0.4 if _pocket_near >= 0 else 0.0

func focus_cell() -> Vector2i:
	if _pocket_near >= 0:
		return pockets[_pocket_near].c
	var best := Vector2i(-1, -1)
	var bv := 0.0
	for c: Vector2i in gas:
		if float(gas[c]) > bv:
			bv = gas[c]
			best = c
	return best

func status() -> String:
	if total > 2.0:
		return "Gas in the tunnels: %d%%" % clampi(roundi(total / POCKET_GAS * 100.0), 1, 999) + (" - don't bite in it!" if gas_at(front()) >= SPARK and not _crew_clear() else "")
	if _pocket_near >= 0:
		return "Gas pocket ahead"
	return ""

func callout() -> String:
	if total > 2.0:
		return "GAS CLOUD"
	return "GAS POCKET" if _pocket_near >= 0 else ""

func gas_at(c: Vector2i) -> float:
	return float(gas.get(c, 0.0))

## Gas around a cell (the max over it and its 8 neighbours).
func gas_near(c: Vector2i) -> float:
	var m := 0.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			m = maxf(m, gas_at(c + Vector2i(dx, dy)))
	return m

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	super.tick(delta)
	if _frozen:
		return
	handled = Game.level("gaspump") > 0 or caste_count("diver") > 0 or not ThreatDirector.placed("vent").is_empty()
	_tick_telegraph(delta)
	_tick_release(delta)
	var _u0 := Time.get_ticks_usec()
	_step_t -= delta
	if _step_t <= 0.0:
		_step_t = STEP
		_diffuse(STEP)
		_remove(STEP)
		_ants(STEP)
		_lamps()
	prof_add(Time.get_ticks_usec() - _u0)
	_tick_burn(delta)
	total = 0.0
	for v: float in gas.values():
		total += v
	if total > 1.0 or not _release.is_empty():
		_had_gas = true
		phase = "event"
	elif _had_gas and total > 0.5:
		phase = "event"
	elif _had_gas and _no_reward:
		_had_gas = false
		_no_reward = false
		gas.clear()
		phase = "calm"
	elif _had_gas:
		_had_gas = false
		gas.clear()
		phase = "resolved"
		resolved_n += 1
		Game.add_res("amber", 5)
		var f := WorldData.cell_to_pos(front())
		floater("+5 amber", f + Vector2(0, -20), Color("ffc24a"))
		say("The gas is gone: the tunnels are clear (+5 peridot amber)", MsgLine.HIGH, 3.0, Color("9be07e"), "check")
		sfx("chime", 1.0, -4.0)
	elif _pocket_near >= 0:
		phase = "telegraph"
	elif phase != "resolved":
		phase = "calm"

## No pocket breaks any more, but the gas that is out thins away. (The ants it had choked are up again: _lift().)
func rest(delta: float) -> void:
	if gas.is_empty() and _burn.is_empty() and _release.is_empty() and _out.is_empty() and _fx.is_empty():
		return
	super.tick(delta)
	if _frozen:
		return
	_out.clear()
	_slowed.clear()
	_tick_release(delta)
	_step_t -= delta
	if _step_t <= 0.0:
		_step_t = STEP
		_diffuse(STEP)
		_remove(STEP)
	_tick_burn(delta)

func _tick_telegraph(delta: float) -> void:
	var f := front()
	_pocket_near = -1
	if f.x < 0:
		return
	for i in pockets.size():
		var pk: Dictionary = pockets[i]
		if pk.done:
			continue
		var c: Vector2i = pk.c
		# the bore got past the pocket without breaking its rim: skirted
		if pk.told and f.y > c.y + POCKET_R + 1:
			pk.done = true
			skirted += 1
			resolved_n += 1
			phase = "resolved"
			Game.add_res("amber", 5)
			floater("+5 amber", WorldData.cell_to_pos(f) + Vector2(0, -20), Color("ffc24a"))
			say("Skirted the gas pocket: the bore is past it, sealed (+5 peridot amber)", MsgLine.HIGH, 3.0, Color("9be07e"), "check")
			sfx("chime", 1.0, -4.0)
			continue
		if c.y - f.y <= 12 and c.y - f.y >= -POCKET_R and absi(c.x - f.x) <= 12:
			_pocket_near = i
			if not pk.told:
				pk.told = true
				announce()
				say("The rock hisses: a gas pocket ahead! Bore round it, or vent it", MsgLine.ALARM, 3.6, accent(), "lock")
				sfx("puff", 0.5, -6.0)
			# bubbles leaking from the cracks between the pocket and the tunnels
			if _rng.randf() < delta * 8.0:
				var ang := _rng.randf() * TAU
				var p := WorldData.cell_to_pos(c) + Vector2(cos(ang), sin(ang)) * (POCKET_R + 0.5) * TS
				_bubbles.append({"p": p, "t": 0.0})
			break
	for b: Dictionary in _bubbles:
		b.t = float(b.t) + delta
		b.p = Vector2(b.p) + Vector2(sin(float(b.t) * 6.0) * 6.0, -14.0) * delta
	_bubbles = _bubbles.filter(func(b: Dictionary) -> bool: return float(b.t) < 1.4)

func _on_dug(c: Vector2i, _old: int) -> void:
	for pk: Dictionary in pockets:
		if pk.done:
			continue
		if Vector2(c - Vector2i(pk.c)).length() <= POCKET_R + 0.5:
			pk.done = true
			breaches += 1
			_release.append({"c": c, "left": POCKET_GAS})
			announce()
			say("Gas! The pocket breaks into the tunnels. Don't bite in the haze", MsgLine.ALARM, 3.4, accent(), "lock")
			sfx("puff", 0.4, 0.0)
			fx("burst", WorldData.cell_to_pos(c), accent(), 1.2, "", 30.0)
			return

func _tick_release(delta: float) -> void:
	for r: Dictionary in _release:
		var amt := minf(float(r.left), POCKET_GAS / RELEASE_T * delta)
		r.left = float(r.left) - amt
		var c: Vector2i = r.c
		if not world.is_open(c):
			continue
		gas[c] = gas_at(c) + amt
	_release = _release.filter(func(r: Dictionary) -> bool: return float(r.left) > 0.01)

## Gas spreads to open neighbours, a little more upward (it is light), and the rock breathes some away.
func _diffuse(dt: float) -> void:
	if gas.is_empty():
		return
	var next := {}
	for c: Vector2i in gas:
		var v: float = gas[c]
		if not world.is_open(c):
			continue
		var outs: Array[Vector2i] = []
		var w: Array[float] = []
		for d: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]:
			var n := c + d
			if world.is_open(n) and n.y >= top_row - 30:
				outs.append(n)
				w.append(1.4 if d == Vector2i.UP else (0.6 if d == Vector2i.DOWN else 1.0))
		var keep := v
		var flow := v * minf(0.9, 2.2 * dt)
		var ws := 0.0
		for x: float in w:
			ws += x
		for i in outs.size():
			var n: Vector2i = outs[i]
			var give := flow * w[i] / (ws + 1.0)
			# gas evens out: it only moves into cells with less of it
			if gas_at(n) < v:
				next[n] = float(next.get(n, 0.0)) + give
				keep -= give
		# thin haze breathes away into the rock fast; the thick gas lingers
		next[c] = float(next.get(c, 0.0)) + keep * (1.0 - (DECAY if v > 0.15 else 0.12) * dt)
	gas.clear()
	for c: Vector2i in next:
		if float(next[c]) > 0.03:
			gas[c] = next[c]

## Vents and the gas pump take gas away.
var _rng_bub := RandomNumberGenerator.new()

func _remove(dt: float) -> void:
	if gas.is_empty():
		return
	var sinks: Array = []
	for e: Dictionary in ThreatDirector.placed("vent"):
		sinks.append([e.cell, VENT_R, VENT_RATE])
	var lv := Game.level("gaspump")
	var f := front()
	# Divers: their air bubble carries gas off wherever they work (a Diver up the shaft hurries down)
	var near_gas := f.x >= 0 and gas_near(f) >= 0.15
	for a: Ant in roster():
		if is_instance_valid(a) and a.caste == "diver":
			if near_gas:
				summon(a, f, 30.0)
			sinks.append([a.cell, 14.0, 1.0])   # its air bubble ferries gas off from the tunnels around it
			if near_gas and gas_near(a.cell) >= 0.15 and _rng_bub.randf() < dt * 4.0:
				fx("ring", a.position + Vector2(0, -6), Color("9fe6ff"), 0.8, "", 6.0)
	if lv > 0 and f.x >= 0:
		sinks.append([f, 9.0 if lv == 1 else 40.0, 1.0 if lv == 1 else 2.6])
	for s: Array in sinks:
		var at: Vector2i = s[0]
		var r: float = s[1]
		var budget: float = float(s[2]) * dt
		var cells: Array[Vector2i] = []
		for c: Vector2i in gas:
			if Vector2(c - at).length() <= r:
				cells.append(c)
		if cells.is_empty():
			continue
		var each := budget / cells.size()
		for c in cells:
			gas[c] = maxf(0.0, float(gas[c]) - maxf(each, float(gas[c]) * 0.6 * dt))

func _ants(dt: float) -> void:
	for a: Ant in ants():
		if not is_instance_valid(a):
			continue
		if _out.has(a):
			if t >= float(_out[a]):
				_out.erase(a)
				set_mul(a, "gas", 1.0)
			continue
		var g := gas_near(a.cell) if not gas.is_empty() else 0.0
		if a.caste == "diver" or g < CHOKE:
			_choke.erase(a)
			_slowed.erase(a)
			set_mul(a, "gas", 1.0)
			continue
		set_mul(a, "gas", 0.55)
		_slowed[a] = true
		if g >= DENSE:
			_choke[a] = float(_choke.get(a, 0.0)) + dt
			if float(_choke[a]) >= FAINT_AFTER:
				_choke.erase(a)
				_out[a] = t + 6.0
				set_mul(a, "gas", 0.0)
				floater("choking!", a.position + Vector2(0, -12), accent())

## A lit lantern in the gas sets it off.
func _lamps() -> void:
	if gas.is_empty() or main.late == null:
		return
	for l: Dictionary in main.late.lamps:
		var c: Vector2i = l.cell
		if float(l.t) <= main.late.clock and gas_at(c) >= SPARK and main.late.is_lit_row(c.y):
			_ignite(c, "A lantern lit the gas")
			return

func _on_strike(c: Vector2i, _broke: bool, _perfect: bool) -> void:
	if gas.is_empty() or not active:   # (asleep, it could never wake the ants it knocks out)
		return
	var g := gas_near(c)
	if g < SPARK:
		var up := c + Vector2i.UP
		g = maxf(g, gas_near(up))
	if g >= SPARK:
		_ignite(c, "Your jaws struck a spark")

func _crew_clear() -> bool:
	for a: Ant in ants():
		if is_instance_valid(a) and a.caste != "diver" and gas_near(a.cell) >= 0.15:
			return false
	return true

## Fire sweeps through every connected gassed cell.
func _ignite(at: Vector2i, why: String) -> void:
	var start := at
	if gas_at(start) < 0.05:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if gas_at(at + Vector2i(dx, dy)) > gas_at(start):
					start = at + Vector2i(dx, dy)
	var burnt := {}
	var q: Array[Vector2i] = [start]
	burnt[start] = 0
	var i := 0
	while i < q.size():
		var c := q[i]
		i += 1
		for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var n := c + d
			if not burnt.has(n) and gas_at(n) >= 0.08:
				burnt[n] = int(burnt[c]) + 1
				q.append(n)
	var hurt := 0
	var lost := 0
	for a: Ant in ants().duplicate():
		if not is_instance_valid(a) or not burnt.has(a.cell):
			continue
		var g := gas_at(a.cell)
		if g >= 1.0 and lost == 0 and a.caste != "diver":
			lost += 1
			lose_ant(a, "gas")
			continue
		hurt += 1
		_out[a] = t + 5.0
		set_mul(a, "gas", 0.0)
	var dense := 0.0
	for c: Vector2i in burnt:
		dense += gas_at(c)
		_burn.append({"c": c, "t": t + int(burnt[c]) * 0.03})
		gas.erase(c)
	# the fire runs back into the pocket it came from: gas still leaking from it burns too (no
	# "gas is gone" while the pocket keeps pouring)
	_release = _release.filter(func(r: Dictionary) -> bool:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if burnt.has(Vector2i(r.c) + Vector2i(dx, dy)):
					return false
		return true)
	var p := WorldData.cell_to_pos(start)
	shake(clampf(0.4 + dense / 40.0, 0.4, 1.0))
	sfx("boom", 0.7, 0.0)
	if hurt == 0 and lost == 0:
		burnoffs += 1
		say("Clean burn-off: the gas is gone and nobody was in it", MsgLine.HIGH, 3.0, Color("9be07e"), "check")
		_had_gas = true   # the resolve beat (reward) fires next tick
	else:
		blasts += 1
		_no_reward = true
		var parts: Array[String] = []
		if lost > 0:
			parts.append("an ant was lost")
		if hurt > 0:
			parts.append("%d knocked out" % hurt)
		say("%s: BOOM! %s. Vent the gas, or clear the ants before a burn-off" % [why, ", ".join(parts)], MsgLine.ALARM, 4.0, Color("ffb040"), "lock")
	floater("BOOM!" if hurt + lost > 0 else "whoosh", p + Vector2(0, -16), Color("ffb040"))

func _tick_burn(_delta: float) -> void:
	_burn = _burn.filter(func(b: Dictionary) -> bool: return t - float(b.t) < 0.7)

# ------------------------------------------------------------------ vent (Build tool)

func vent_why(c: Vector2i) -> String:
	if not in_band(c) and c.y < top_row - 30:
		return "Vents clear Olivine gas"
	if not world.is_open(c):
		return "Tap an open tunnel"
	for e: Dictionary in ThreatDirector.placed("vent"):
		if Vector2(Vector2i(e.cell) - c).length() < 4.0:
			return "A vent is already here"
	return ""

func _place_vent(c: Vector2i) -> Variant:
	if vent_why(c) != "":
		return null
	fx("ring", WorldData.cell_to_pos(c), accent(), 1.0, "", VENT_R * TS)
	return {"t": t}

func _draw_vent(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c)
	var ghost: bool = d.get("ghost", false)
	var a := 0.55 if ghost else 1.0
	if ghost:
		ci.draw_arc(p, VENT_R * TS, 0, TAU, 40, Color(0.6, 1, 0.5, 0.4) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.4), 1.5)
	# a clay pipe up the wall with a cap, and swirls rising through it
	ci.draw_rect(Rect2(p + Vector2(-3.5, -14), Vector2(7, 20)), Color(0.42, 0.36, 0.25, a))
	ci.draw_rect(Rect2(p + Vector2(-5.5, -17), Vector2(11, 4)), Color(0.3, 0.26, 0.18, a))
	ci.draw_rect(Rect2(p + Vector2(-2, -12), Vector2(4, 16)), Color(0.05, 0.05, 0.03, a))
	if not ghost:
		var busy := 0.0
		for dc: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			busy = maxf(busy, gas_at(c + dc))
		for k in 3:
			var ph := fmod(t * (0.8 + busy * 2.0) + k * 0.33, 1.0)
			var q := p + Vector2(sin(t * 3.0 + k) * 1.5, 4.0 - ph * 22.0)
			ci.draw_arc(q, 2.0, 0, PI * 1.5, 8, Color(0.65, 0.95, 0.45, (0.4 + busy) * (1.0 - ph)), 1.2)

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if world == null:
		return
	var vr := view_rect()
	# the haze: a thick, rolling green cloud. Each gassed cell is a filled square (so neighbours fuse
	# into one body), with drifting puffs on top and a bright rim wherever the cloud meets clean air.
	var dirs := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	for c: Vector2i in gas:
		var v: float = gas[c]
		var p := WorldData.cell_to_pos(c)
		if not vr.has_point(p):
			continue
		var a := clampf(0.22 + v * 0.45, 0.22, 0.72)
		var r := Rect2(p - Vector2(TS, TS) * 0.5, Vector2(TS, TS))
		draw_rect(r, Color(0.42, 0.72, 0.16, a))
		# rolling puffs: two lobes per cell drifting slowly up and sideways
		for k in 2:
			var ph := t * (0.6 + 0.25 * k) + c.x * 0.9 + c.y * 1.7 + k * 2.1
			var q := p + Vector2(sin(ph) * TS * 0.3, -fmod(t * 3.0 + k * 4.0 + c.x, TS * 0.6) + TS * 0.2)
			draw_circle(q, TS * (0.38 + 0.12 * sin(ph * 1.3)) * clampf(0.6 + v, 0.6, 1.3), Color(0.68, 0.95, 0.32, a * 0.55))
		# the edge: where the next cell holds (almost) no gas, a bright wobbling rim
		for d: Vector2i in dirs:
			if gas_at(c + d) >= 0.08:
				continue
			var n := Vector2(d)
			var mid := p + n * TS * 0.5
			var side := Vector2(-n.y, n.x) * TS * 0.5
			var wob := n * sin(t * 2.4 + c.x * 1.3 + c.y * 0.7) * 1.2
			draw_line(mid - side + wob, mid + side + wob, Color(0.85, 1.0, 0.45, clampf(0.45 + v * 0.5, 0.45, 0.95)), 2.0)
			draw_line(mid - side + wob - n * 2.0, mid + side + wob - n * 2.0, Color(0.55, 0.9, 0.25, 0.35), 3.0)
	# the hidden pocket ahead: a dashed ring in the rock where it sits
	if _pocket_near >= 0:
		var pk: Dictionary = pockets[_pocket_near]
		var pc := WorldData.cell_to_pos(pk.c)
		var r := (POCKET_R + 0.5) * TS
		# (big enough to read at play zoom: a thick hissing ring and a swelling green glow)
		draw_circle(pc, r, Color(0.5, 0.8, 0.2, 0.16 + 0.08 * sin(t * 3.0)))
		for i in 16:
			var a0 := i * TAU / 16.0 + t * 0.4
			draw_arc(pc, r, a0, a0 + TAU / 32.0, 4, Color(0.78, 1.0, 0.45, 0.9), 3.0)
		draw_arc(pc, r + 4.0 + 3.0 * sin(t * 4.0), 0, TAU, 40, Color(0.7, 1.0, 0.4, 0.35), 2.0)
		warn_pin(pc + Vector2(0, -r * 0.4), accent(), "GAS", 0.3)
	for b: Dictionary in _bubbles:
		draw_arc(b.p, 1.8, 0, TAU, 8, Color(0.75, 1.0, 0.45, 1.0 - float(b.t) / 1.4), 1.0)
	# fire sweeping through the gassed tunnels
	for b: Dictionary in _burn:
		var k := (t - float(b.t)) / 0.7
		if k < 0.0:
			continue
		var p := WorldData.cell_to_pos(b.c)
		draw_circle(p, TS * (0.5 + 0.5 * k), Color(1.0, 0.6 - 0.3 * k, 0.15, 0.8 * (1.0 - k)))
		draw_circle(p, TS * 0.35 * (1.0 - k), Color(1.0, 0.95, 0.6, 0.9 * (1.0 - k)))
	for a in _out.keys():
		if not is_instance_valid(a):
			_out.erase(a)
		else:
			for i in 3:
				var ang := t * 4.0 + i * TAU / 3.0
				draw_circle(a.position + Vector2(cos(ang) * 6.0, -12 + sin(ang) * 2.0), 1.5, Color("d8ff90"))
	# choking ants cough: green puffs burst from the head every half second, and the ant shudders
	# (they move at half speed in the cloud - set_mul)
	for k0 in _slowed.keys():
		if not is_instance_valid(k0):
			_slowed.erase(k0)
			continue
		var a: Ant = k0
		if not vr.has_point(a.position) or _out.has(a):
			continue
		var ph := fmod(t * 2.0 + float(a.get_instance_id() % 7) * 0.13, 1.0)
		var head := a.position + Vector2(cos(a.rotation), sin(a.rotation)) * 6.0 + Vector2(0, -3)
		for k in 3:
			var q := head + Vector2(cos(k * 2.1 + a.rotation) * 4.0, -2.0 - k * 1.5) * (0.6 + ph * 2.2)
			draw_circle(q, 1.4 + ph * 2.6, Color(0.8, 1.0, 0.5, 0.85 * (1.0 - ph)))
		draw_arc(a.position, 7.0 + sin(t * 30.0) * 0.8, 0, TAU, 16, Color(0.75, 1.0, 0.4, 0.5), 1.2)
	draw_fx()

# ------------------------------------------------------------------ pacing bot

## The drill waits while the gas is thick at the dig face and the ants are not clear (a spark there
## would blow up the crew); with the crew clear a player bites it on purpose (burn-off).
func hold_drill() -> bool:
	var f := front()
	return f.x >= 0 and gas_near(f) >= SPARK * 0.7 and not _crew_clear()

## A sensible player: a vent by the dig front when a pocket is near or gas is in the tunnels.
func bot_act(_bot: Node) -> String:
	if (_pocket_near < 0 and total < 2.0) or not Game.can_afford(VENT_COST):
		return ""
	var f := front()
	for e: Dictionary in ThreatDirector.placed("vent"):
		if absi(int(e.cell.y) - f.y) < 24:   # one vent per ~2 pockets' worth of bore
			return ""
	for dy in range(-1, -8, -1):
		for dx in [0, 1, -1]:
			var c := f + Vector2i(dx, dy)
			if vent_why(c) == "" and build_now("vent", c) == "":
				return "built a vent at the gas"
	return ""
