extends BandThreat
## Band 3, Amberdeep Hollows: RESIN SEEPS.
## Hot resin oozes out of the pale walls near the dig front, runs downhill, gums up the ants wading in
## it and, left alone, hardens into amber plugs that close the tunnel (often the bore itself).
##   TELEGRAPH  a wall near the front beads with amber and starts to drip (about 12 s).
##   EVENT      the seep bursts and oozes for ~30 s. Ants in resin crawl at a third of their pace; resin
##              that sits ~20 s sets into amber plugs (solid amber nodules) across the tunnel.
##   ANSWERS    Drip tray (build): a trough on the floor catches resin running into it and pays it out
##              as amber
##              Glow Lanterns II (shop): lamp warmth keeps Amberdeep resin runny: it never sets and soon
##              drains away
##              Dig / Haul crews (job): plugs are amber: mark them, the diggers break them and the
##              haulers bring the amber home (it pays)
##              Catch basin (tactic): dig a pit below the seep: resin pools at the low point and sets
##              there, out of the way
##   RESOLVED   each seep dries up after its burst ("seep dried up", what the trays caught);
##              the band is handled once a tray or the lanterns are in place.

const MAX_SEEPS := 6          ## seeps over the whole band (then Amberdeep is quiet)
const FIRST_GAP := 14.0
const GAP := Vector2(42.0, 60.0)
const WARN := 12.0            ## telegraph seconds
const OOZE := 30.0            ## seconds a seep runs
const RATE := 0.22            ## resin per second out of a seep (~6-7 cells of resin per burst)
const STEP := 0.1             ## resin flow step (s)
const SET_AGE := 20.0         ## s resin sits (thick) before it sets into amber
const SET_MIN := 0.55
const SLOW := 0.35
const TRAY_PAY := 1.0         ## resin a tray turns into one amber
const ACC := Color("ffb02e")

var js: JobsSystem
var resin := {}               ## Vector2i -> amount (0..1)
var age := {}                 ## Vector2i -> seconds thick
var seeps: Array[Dictionary] = []   ## {wall, out, t, state: warn/ooze/dry, made, caught}
var _t := 0.0
var _clock := FIRST_GAP
var _step_t := 0.0
var _made := 0
var _plugs := 0
var plug_cells: Array[Vector2i] = []   ## amber plugs the resin set into (still standing)
var _rng := RandomNumberGenerator.new()
var _slowed := {}

func _init() -> void:
	id = "resin"
	band_tier = 3
	title = "Resin seeps"
	blurb = "Hot resin oozes from Amberdeep's walls. It gums up ants that wade in it, and left to sit it sets into amber plugs that close your tunnels."
	answers = [
		{"kind": "build", "name": "Drip tray", "how": "Put a trough on the floor below a seep: it catches the resin and pays it out as amber"},
		{"kind": "upgrade", "name": "Glow Lanterns II", "how": "Lamp warmth keeps resin runny: it never sets into plugs"},
		{"kind": "caste", "name": "Dig and haul the plugs", "how": "Plugs are amber: Mark them, diggers break them, haulers bring the amber home", "where": "Mark tool"},
		{"kind": "tactic", "name": "Catch basin", "how": "Dig a pit below the seep: the resin pools and sets there, out of your way"},
	]

func accent() -> Color:
	return ACC

func setup(main: Node) -> void:
	super.setup(main)
	js = main.js
	_rng.seed = 3301
	ThreatDirector.add_build("drip_tray", "Drip tray", _tray_icon, {"clay": 8, "stone": 6}, _tray_ok, _tray_place, _tray_draw,
		"Catches resin, pays it as amber", 3, ThreatDirector.on_floor)
	world.tile_changed.connect(_on_tile)

func _warm() -> bool:
	return Game.level("lanterns") >= 2

func _in_band(r: int) -> bool:
	var b := ThreatDirector.band_rows(band_tier)
	return r >= b.x and r <= b.y

# ------------------------------------------------------------------ tick

func tick(dt: float) -> void:
	_t += dt
	var deep := ThreatDirector.deepest()
	var b := ThreatDirector.band_rows(band_tier)
	if deep >= b.x + 4 and deep <= b.y + 20 and _made < MAX_SEEPS:
		_clock -= dt
		if _clock <= 0.0:
			_clock = _rng.randf_range(GAP.x, GAP.y)
			_new_seep()
	for s in seeps:
		s.t = float(s.t) + dt
		match str(s.state):
			"warn":
				if float(s.t) >= WARN:
					s.state = "ooze"
					s.t = 0.0
					main.fx.sfx.play("crunch", 1.4, -8.0)
					ThreatDirector.say("A resin seep bursts! It will set into amber plugs", MsgLine.HIGH, ACC, "amber", 3.0)
			"ooze":
				if world.is_open(s.out) and world.is_solid(s.wall):
					_add(s.out, RATE * dt)
				if float(s.t) >= OOZE or world.is_open(s.wall):
					s.state = "dry"
					s.t = 0.0
					var c := int(s.caught)
					ThreatDirector.say("The resin seep dried up" + (": your trays caught %d amber" % c if c > 0 else ""), MsgLine.NORMAL, ACC, "amber", 2.6)
	_run_resin(dt)
	_tick_ants()
	if not handled and (_warm() or not ThreatDirector.placed("drip_tray").is_empty()) and _made > 0:
		handled = true
		ThreatDirector.say("Resin seeps answered: %s" % ("the lamps keep it runny" if _warm() else "your drip trays catch it"), MsgLine.HIGH, Color("9be07e"), "check", 3.0)
	queue_redraw()

func _run_resin(dt: float) -> void:
	_step_t += dt
	while _step_t >= STEP:
		_step_t -= STEP
		_flow(STEP)

## No new seeps, but the resin that is out runs down and sets.
func rest(dt: float) -> void:
	if resin.is_empty():
		return
	_t += dt
	_run_resin(dt)
	queue_redraw()

## A new seep on a wall by the tunnels near the dig front (resin runs down toward the work).
func _new_seep() -> void:
	var deep := ThreatDirector.deepest()
	var front: Vector2i = main._front if main._front.x >= 0 else Vector2i(SliceWorld.SHAFT_X, deep)
	var best := {}
	var bs := -INF
	var reach := js.reach()
	for i in 220:
		var c := Vector2i(front.x + _rng.randi_range(-12, 12), deep - _rng.randi_range(3, 20))
		if not reach.has(c) or not _in_band(c.y):
			continue
		for d: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
			var w := c + d
			var t := world.get_tile(w)
			if not world.is_solid(w) or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) > 3:
				continue
			if _seep_at(w):
				continue
			var sc := -absf(c.x - front.x) * 0.3 + (2.0 if d.y == 0 else 0.0) + _rng.randf() * 3.0
			if sc > bs:
				bs = sc
				best = {"wall": w, "out": c}
	if best.is_empty():
		_clock = 6.0
		return
	_made += 1
	seeps.append({"wall": best.wall, "out": best.out, "t": 0.0, "state": "warn", "caught": 0.0})
	ThreatDirector.announce(self)
	ThreatDirector.say("Resin beads on a wall near the dig: a seep is about to burst", MsgLine.HIGH, ACC, "amber", 3.0)

func _seep_at(w: Vector2i) -> bool:
	for s in seeps:
		if s.wall == w:
			return true
	return false

func _add(c: Vector2i, a: float) -> void:
	resin[c] = minf(1.0, float(resin.get(c, 0.0)) + a)

func _on_tile(c: Vector2i) -> void:
	if world.is_open(c):
		plug_cells.erase(c)
	if world.is_solid(c):
		resin.erase(c)
		age.erase(c)

## Resin is thick: it drops when it can, then spreads slowly to lower neighbours; thick resin that sits
## sets into an amber plug (unless the lamps keep it warm). Trays drink what reaches them.
func _flow(dt: float) -> void:
	if resin.is_empty():
		return
	var cells: Array = resin.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)
	var trays := ThreatDirector.placed("drip_tray")
	for c: Vector2i in cells:
		if not resin.has(c):
			continue
		var a: float = resin[c]
		var below := c + Vector2i(0, 1)
		if world.is_open(below):
			var room := 1.0 - float(resin.get(below, 0.0))
			var mv := minf(a, minf(room, a * 0.11 + 0.15 * dt))   # thick: it creeps down, about a cell a second
			if mv > 0.001:
				_add(below, mv)
				a -= mv
		if a > 0.08:
			for dx in [-1, 1]:
				var s := c + Vector2i(dx, 0)
				if world.is_open(s):
					var o := float(resin.get(s, 0.0))
					if o < a - 0.05:
						var mv2 := (a - o) * 0.06
						_add(s, mv2)
						a -= mv2
		# trays drink resin in their cell or right above it
		for tr: Dictionary in trays:
			var tc: Vector2i = tr.cell
			if (c == tc or c == tc + Vector2i(0, -1) or c == tc + Vector2i(-1, 0) or c == tc + Vector2i(1, 0)) and a > 0.0:
				var take := minf(a, 0.9 * dt + a * 0.3)
				a -= take
				tr.data.fill = float(tr.data.fill) + take
				while float(tr.data.fill) >= TRAY_PAY:
					tr.data.fill = float(tr.data.fill) - TRAY_PAY
					tr.data.paid = int(tr.data.paid) + 1
					Game.add_res("amber", 1)
					js.floater.emit("+1 amber", WorldData.cell_to_pos(tc) + Vector2(0, -10), ACC, null)
					for s2 in seeps:
						if s2.state != "warn" and Vector2(s2.out - tc).length() < 20.0:
							s2.caught = float(s2.caught) + 1.0
							break
		if _warm():
			a -= 0.05 * dt   # warm resin stays runny and drains away into the rock
			age.erase(c)
		else:
			a -= 0.004 * dt
			if a >= SET_MIN:
				age[c] = float(age.get(c, 0.0)) + dt
			else:
				age.erase(c)
		if a <= 0.01:
			resin.erase(c)
			age.erase(c)
			continue
		resin[c] = a
		if float(age.get(c, 0.0)) >= SET_AGE and not _ant_in(c):
			resin.erase(c)
			age.erase(c)
			world.set_tile(c, Tiles.ORE_AMBER)
			_plugs += 1
			plug_cells.append(c)
			js.floater.emit("amber plug!", WorldData.cell_to_pos(c) + Vector2(0, -10), Color("ffcf6a"), null)
			if _plugs == 1 or _plugs % 4 == 0:
				ThreatDirector.say("Resin set into an amber plug: Mark it, diggers break it for amber", MsgLine.HIGH, ACC, "amber", 3.2)

func _ant_in(c: Vector2i) -> bool:
	for a in js.ants:
		if a.cell == c:
			return true
	return false

func _tick_ants() -> void:
	var now := {}
	for a in js.ants:
		if maxf(float(resin.get(a.cell, 0.0)), float(resin.get(WorldData.pos_to_cell(a.position), 0.0))) > 0.18:
			now[a] = true
			ThreatDirector.slow(a, "resin", SLOW, 0.6)
	for a in _slowed:
		if not now.has(a) and is_instance_valid(a):
			ThreatDirector.slow(a, "resin", 1.0, 1.0)
	_slowed = now

# ------------------------------------------------------------------ status / chip

func status() -> String:
	var warn := 0
	var ooze := 0
	for s in seeps:
		if s.state == "warn":
			warn += 1
		elif s.state == "ooze":
			ooze += 1
	if ooze > 0:
		return "Resin oozing%s: %d ants stuck" % [" (lamps keep it runny)" if _warm() else "", _slowed.size()] if _slowed.size() > 0 else "Resin seep oozing"
	if warn > 0:
		var left := WARN
		for s2 in seeps:
			if s2.state == "warn":
				left = minf(left, WARN - float(s2.t))
		return "Resin beading: bursts in %ds" % ceili(maxf(0.0, left))
	if resin.size() > 0:
		return "Resin %s" % ("draining away" if _warm() else "setting into amber")
	if not plug_cells.is_empty():
		return "%d amber plug%s: Mark them to dig" % [plug_cells.size(), "" if plug_cells.size() == 1 else "s"]
	return ""

func urgency() -> float:
	for s in seeps:
		if s.state == "ooze":
			return 0.7
	for s in seeps:
		if s.state == "warn":
			return 0.5
	return 0.2 if resin.size() > 0 else 0.0

func focus_cell() -> Vector2i:
	for st in ["ooze", "warn"]:
		for s in seeps:
			if s.state == st:
				return s.out
	return resin.keys()[0] if resin.size() > 0 else Vector2i(-1, -1)

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 40.0
	ci.draw_circle(c + Vector2(0, 6) * k, 11 * k, ACC)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -16) * k, c + Vector2(9, 2) * k, c + Vector2(-9, 2) * k]), ACC)
	ci.draw_circle(c + Vector2(-4, 4) * k, 3 * k, Color(1, 0.95, 0.7, 0.9))

# ------------------------------------------------------------------ world drawing

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var warm := _warm()
	for c: Vector2i in resin:
		var a: float = resin[c]
		var p := WorldData.cell_to_pos(c)
		var h := ts * clampf(a, 0.25, 1.0)
		var setk := clampf(float(age.get(c, 0.0)) / SET_AGE, 0.0, 1.0)
		var col := Color("ffb02e").lerp(Color("b86a10"), setk * 0.7)
		col.a = 0.8 + 0.2 * a
		var falling := world.is_open(c + Vector2i(0, 1)) and float(resin.get(c + Vector2i(0, 1), 0.0)) < 0.9
		var r := Rect2(p.x - ts * 0.5, p.y + ts * 0.5 - h, ts, h)
		if falling:   # a thick strand dripping down the middle of the cell
			var w := ts * clampf(0.25 + a * 0.6, 0.25, 0.8)
			r = Rect2(p.x - w * 0.5, p.y - ts * 0.5, w, ts)
		draw_circle(p, ts * 0.8, Color(1, 0.65, 0.15, 0.12))
		draw_rect(r, col)
		draw_rect(r, Color(0.35, 0.18, 0.02, 0.8), false, 1.0)
		if warm and int(_t * 3.0 + c.x) % 3 == 0:
			var wy := fmod(_t * 10.0 + c.x * 3.0, 10.0)
			draw_line(p + Vector2(-2, -wy), p + Vector2(2, -wy - 3), Color(1, 0.8, 0.4, 0.35), 1.0)
		if setk > 0.5:   # setting: a crust creeps over it
			draw_rect(r, Color(0.45, 0.25, 0.05, (setk - 0.5) * 0.8), false, 1.0)
	for c: Vector2i in plug_cells:   # a set plug: a glossy amber lens with a crust ring, so it reads as resin
		var p2 := WorldData.cell_to_pos(c)
		draw_rect(Rect2(p2 - Vector2(ts, ts) * 0.5, Vector2(ts, ts)), Color(0.85, 0.5, 0.08, 0.55))
		draw_circle(p2 + Vector2(-2, -2), 1.8, Color(1, 0.95, 0.7, 0.7))
		draw_rect(Rect2(p2 - Vector2(ts, ts) * 0.5, Vector2(ts, ts)), Color(0.5, 0.25, 0.03, 0.9), false, 1.2)
	for s in seeps:
		var wp := WorldData.cell_to_pos(s.wall)
		var op := WorldData.cell_to_pos(s.out)
		var mid := wp.lerp(op, 0.5)
		match str(s.state):
			"warn":
				# (sized to read at play zoom: a hot glowing weep in the wall, swelling beads and a
				# pulsing double ring, growing as the ooze nears)
				var k := clampf(float(s.t) / WARN, 0.0, 1.0)
				var pul := 0.5 + 0.5 * sin(_t * (5.0 + 6.0 * k))
				draw_circle(mid, 16 + 4 * pul, Color(1, 0.6, 0.12, 0.16 + 0.2 * k))
				draw_line(wp, mid, Color(1, 0.72, 0.22, 0.5 + 0.4 * k), 2.0 + 2.0 * k)
				for i in 5:
					var bp := mid + Vector2(sin(i * 2.1 + _t) * 6.0, -6.0 + i * 3.0)
					draw_circle(bp, 1.8 + 2.6 * k, Color(1, 0.72, 0.2, 0.95))
				var dy := fmod(_t * 18.0, 18.0)
				draw_circle(mid + Vector2(0, dy), 2.2, Color(1, 0.78, 0.3, 0.95))
				draw_arc(mid, 18 + 3 * pul, 0, TAU, 28, Color(1, 0.72, 0.22, 0.6 + 0.4 * pul), 2.4)
				draw_arc(mid, 26 + 6 * pul, 0, TAU, 28, Color(1, 0.6, 0.15, 0.35 * (1.0 - pul)), 2.0)
			"ooze":
				draw_circle(mid, 14 + 3 * sin(_t * 4.0), Color(1, 0.6, 0.1, 0.25))
				draw_line(wp, op, Color(1, 0.75, 0.25, 0.95), 5.0)
				draw_circle(mid, 6.0, Color(1, 0.7, 0.15, 0.95))
				draw_circle(mid + Vector2(-1.5, -1.5), 2.0, Color(1, 0.95, 0.7, 0.9))
			"dry":
				draw_circle(mid, 2.5, Color(0.6, 0.35, 0.1, 0.8))

# ------------------------------------------------------------------ Drip tray (build)

func _tray_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Trays go on an open floor"
	if not world.is_solid(c + Vector2i(0, 1)):
		return "Trays need a floor under them"
	for t: Dictionary in ThreatDirector.placed("drip_tray"):
		if t.cell == c:
			return "There is a tray here already"
	return ""

func _tray_place(c: Vector2i) -> Variant:
	if _tray_ok(c) != "":
		return null
	return {"fill": 0.0, "paid": 0}

func _tray_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var p := WorldData.cell_to_pos(c)
	var ghost: bool = data.get("ghost", false)
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 1.0
	var y0 := p.y + ts * 0.5
	var pts := PackedVector2Array([Vector2(p.x - ts * 0.75, y0 - ts * 0.55), Vector2(p.x + ts * 0.75, y0 - ts * 0.55),
		Vector2(p.x + ts * 0.5, y0), Vector2(p.x - ts * 0.5, y0)])
	ci.draw_colored_polygon(pts, Color(Color("6b4a2e") * tint, a))
	var f := clampf(float(data.get("fill", 0.0)) / TRAY_PAY, 0.0, 1.0)
	if f > 0.02:
		var fy := y0 - ts * 0.5 * f
		ci.draw_rect(Rect2(p.x - ts * 0.5 - 0.15 * ts * f, fy, ts + 0.3 * ts * f, y0 - fy - 1), Color(1, 0.7, 0.18, 0.95))
	ci.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(Color("d0a060") * tint, a), 1.2)
	if not ghost and int(data.get("paid", 0)) > 0:
		ci.draw_circle(p + Vector2(0, -ts * 0.4), 1.6, Color(1, 0.8, 0.3, 0.6 + 0.4 * sin(_t * 4.0)))

func _tray_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-20, -4) * k, c + Vector2(20, -4) * k, c + Vector2(13, 14) * k, c + Vector2(-13, 14) * k]), Color("8a6038"))
	ci.draw_rect(Rect2(c + Vector2(-15, 0) * k, Vector2(30, 9) * k), ACC)
	ci.draw_circle(c + Vector2(0, -14) * k, 4 * k, ACC)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -22) * k, c + Vector2(3.5, -14) * k, c + Vector2(-3.5, -14) * k]), ACC)

# ------------------------------------------------------------------ pacing bot

## The pacing bot: a drip tray on the floor under each seep it can pay for (plugs in the bore are
## bitten through by its drill like any rock).
func bot_act(_bot: Node) -> String:
	for s in seeps:
		if s.state == "dry" or s.get("bot", false):
			continue
		s.bot = true
		var f: Vector2i = s.out
		while world.is_open(f + Vector2i(0, 1)) and f.y < int(s.out.y) + 20:
			f += Vector2i(0, 1)
		if Game.can_afford(ThreatDirector.BUILDS["drip_tray"].cost) and ThreatDirector.inst.place_now("drip_tray", f) == "":
			return "drip tray under the resin seep at %s" % str(f)
	return ""
