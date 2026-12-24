extends BandThreat
## Band 5, Cinder Mantle: LAVA BREACHES.
## Lava pockets behind the Mantle's walls break into the tunnels near the dig front. Lava is a second,
## slow, glowing fluid (an overlay here, not FluidSim water): it runs downhill, scorches ants it catches
## and cools into basalt plugs where it comes to rest.
##   TELEGRAPH  a wall near the dig glows red-hot and cracks, shedding sparks (about 15 s).
##   EVENT      it breaks: lava pours out for ~15 s. An ant caught in it drops its load, is flung out and
##              burns (slow for a while); caught a third time it is lost. Lava left standing ~18 s sets
##              into basalt (hard rock across the tunnel).
##   ANSWERS    Ember door (build): a heat-proof door across a tunnel: ants pass, lava doesn't
##              Quench tank (build): a clay water tank that bursts when lava comes near; water quenches
##              lava into obsidian on the spot (any water does: cisterns, a breached lake, the Drain tool)
##              Ember Carapace (shop): ants caught by lava scramble out unhurt
##              Catch basin (tactic): dig a pit below the hot wall: the lava pools there and sets
##   RESOLVED   the breach runs dry and the lava sets ("the breach is spent"); the band counts handled
##              once a door, a tank or the carapace is in place.

const MAX_BREACHES := 6
const FIRST_GAP := 14.0
const GAP := Vector2(45.0, 62.0)
const WARN := 15.0
const POUR := 15.0
const RATE := 0.75            ## lava per second out of a breach
const STEP := 0.1
const SET_AGE := 18.0
const SET_MIN := 0.45
const BURN := 10.0            ## s an ant burns (slowed) after being caught
const LOSE_AFTER := 4         ## caught this many times within 40 s: the ant is lost
const TANK_R := 4.5
const TANK_WATER := 7.0
const ACC := Color("ff6a2a")

var js: JobsSystem
var lava := {}                ## Vector2i -> amount (0..1)
var age := {}
var breaches: Array[Dictionary] = []   ## {wall, out, t, state: warn/pour/spent}
var burns := {}               ## Ant -> {t: seconds left, hits: Array[float] (times caught)}
var steam: Array[Dictionary] = []      ## {p, t}
var _t := 0.0
var _clock := FIRST_GAP
var _step_t := 0.0
var _made := 0
var _quench_said := false
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	id = "lava"
	band_tier = 5
	title = "Lava breaches"
	blurb = "Lava pockets break through the Mantle's walls. Lava scorches the ants it catches (four times and they are lost) and cools into basalt plugs."
	answers = [
		{"kind": "build", "name": "Ember door", "how": "A heat-proof door across a tunnel: ants pass, lava doesn't"},
		{"kind": "build", "name": "Quench tank", "how": "Bursts when lava comes near: water turns lava into obsidian (any water does)"},
		{"kind": "upgrade", "name": "Ember Carapace", "how": "Ants caught by lava scramble out unhurt"},
		{"kind": "tactic", "name": "Catch basin", "how": "Dig a pit below a glowing wall: the lava pools there and sets out of your way"},
	]

func accent() -> Color:
	return ACC

func setup(main: Node) -> void:
	super.setup(main)
	js = main.js
	_rng.seed = 5501
	ThreatDirector.add_build("ember_door", "Ember door", _door_icon, {"stone": 16, "iron": 6}, _door_ok, _door_place, _door_draw,
		"Ants pass, lava doesn't", 5, _spans)
	ThreatDirector.add_build("quench_tank", "Quench tank", _tank_icon, {"clay": 12, "stone": 8}, _tank_ok, _tank_place, _tank_draw,
		"Water bursts out when lava comes near", 5)
	EconUpgradeIcons.custom["carapace"] = _carapace_icon
	world.tile_changed.connect(func(c: Vector2i) -> void:
		if world.is_solid(c):
			lava.erase(c)
			age.erase(c))

func _in_band(r: int) -> bool:
	var b := ThreatDirector.band_rows(band_tier)
	return r >= b.x and r <= b.y

# ------------------------------------------------------------------ tick

func tick(dt: float) -> void:
	_t += dt
	var deep := ThreatDirector.deepest()
	var b := ThreatDirector.band_rows(band_tier)
	if deep >= b.x + 4 and deep <= b.y + 20 and _made < MAX_BREACHES:
		_clock -= dt
		if _clock <= 0.0:
			_clock = _rng.randf_range(GAP.x, GAP.y)
			_new_breach()
	for br in breaches:
		br.t = float(br.t) + dt
		match str(br.state):
			"warn":
				if float(br.t) >= WARN:
					br.state = "pour"
					br.t = 0.0
					if world.is_solid(br.wall):
						world.set_tile(br.wall, Tiles.AIR)
					main.fx.punch(0.45, Vector2(0, 4))
					main.fx.sfx.play("boom", 0.8, -2.0)
					ThreatDirector.say("Lava breaks through the wall!", MsgLine.ALARM, ACC, "lock", 3.0)
			"pour":
				if world.is_open(br.wall):
					_add(br.wall, RATE * dt)
				if float(br.t) >= POUR:
					br.state = "spent"
					ThreatDirector.say("The lava breach is spent: what's left will set into basalt", MsgLine.NORMAL, ACC, "info", 2.6)
	_run_lava(dt)
	_tick_tanks()
	_tick_ants(dt)
	if not handled and _made > 0 and (Game.level("carapace") > 0 or not ThreatDirector.placed("ember_door").is_empty() or not ThreatDirector.placed("quench_tank").is_empty()):
		handled = true
		ThreatDirector.say("Lava breaches answered: the colony can take the heat", MsgLine.HIGH, Color("9be07e"), "check", 3.0)
	queue_redraw()

func _new_breach() -> void:
	var deep := ThreatDirector.deepest()
	var front: Vector2i = main._front if main._front.x >= 0 else Vector2i(SliceWorld.SHAFT_X, deep)
	var best := {}
	var bs := -INF
	var reach := js.reach()
	for i in 240:
		var c := Vector2i(front.x + _rng.randi_range(-10, 10), deep - _rng.randi_range(4, 18))
		if not reach.has(c) or not _in_band(c.y):
			continue
		for d: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0)]:
			var w := c + d
			var t := world.get_tile(w)
			if not world.is_solid(w) or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) > 5:
				continue
			if main.deep_flood.blocked.is_valid() and main.deep_flood.blocked.call(w):
				continue
			var sc := -absf(c.x - front.x) * 0.2 - absf(c.y - (deep - 9)) * 0.25 + _rng.randf() * 3.0
			if sc > bs:
				bs = sc
				best = {"wall": w, "out": c}
	if best.is_empty():
		_clock = 6.0
		return
	_made += 1
	breaches.append({"wall": best.wall, "out": best.out, "t": 0.0, "state": "warn"})
	ThreatDirector.announce(self)
	ThreatDirector.say("A wall near the dig glows red-hot: lava is about to break through", MsgLine.HIGH, ACC, "lock", 3.2)

func _add(c: Vector2i, a: float) -> void:
	lava[c] = minf(1.0, float(lava.get(c, 0.0)) + a)

func _door_at(c: Vector2i) -> bool:
	for d: Dictionary in ThreatDirector.placed("ember_door"):
		if (d.data.cells as Array).has(c):
			return true
	return false

func _open_for_lava(c: Vector2i) -> bool:
	return world.is_open(c) and not _door_at(c)

func _run_lava(dt: float) -> void:
	_step_t += dt
	while _step_t >= STEP:
		_step_t -= STEP
		_flow(STEP)
	for s in steam:
		s.t = float(s.t) + dt
	steam = steam.filter(func(s: Dictionary) -> bool: return float(s.t) < 1.2)

## No new breaches, but the lava that is out runs down and sets. (The ants it had burnt are well again: _lift().)
func rest(dt: float) -> void:
	if lava.is_empty() and steam.is_empty() and burns.is_empty():
		return
	_t += dt
	burns.clear()
	_run_lava(dt)
	queue_redraw()

## Lava drops, then spreads to its sides (thinner than resin), quenches where it meets water, and sets
## into basalt where it comes to rest.
func _flow(dt: float) -> void:
	if lava.is_empty():
		return
	var cells: Array = lava.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)
	for c: Vector2i in cells:
		if not lava.has(c):
			continue
		var a: float = lava[c]
		# water quenches it: obsidian on the spot, steam
		var wet: float = main.sim.water_at(c)
		var wc := c
		if wet < 0.08:
			for n: Vector2i in [c + Vector2i(0, -1), c + Vector2i(-1, 0), c + Vector2i(1, 0), c + Vector2i(0, 1)]:
				if main.sim.water_at(n) >= 0.08:
					wet = main.sim.water_at(n)
					wc = n
					break
		if wet >= 0.08:
			main.sim.add_water(wc, -minf(wet, 0.5))
			lava.erase(c)
			age.erase(c)
			steam.append({"p": WorldData.cell_to_pos(c), "t": 0.0})
			if a >= 0.3 and not _ant_in(c):
				world.set_tile(c, Tiles.OBSIDIAN)
			if not _quench_said:
				_quench_said = true
				ThreatDirector.say("Water quenches the lava into obsidian (it pays stone)", MsgLine.HIGH, Color("8fd0ff"), "check", 3.0)
			main.fx.sfx.play("clink", 1.8, -8.0)
			continue
		var below := c + Vector2i(0, 1)
		if _open_for_lava(below):
			var room := 1.0 - float(lava.get(below, 0.0))
			var mv := minf(a, minf(room, a * 0.16 + 0.25 * dt))   # slow and heavy: a cell or two a second
			if mv > 0.001:
				_add(below, mv)
				a -= mv
		if a > 0.06:
			for dx in [-1, 1]:
				var s := c + Vector2i(dx, 0)
				if _open_for_lava(s):
					var o := float(lava.get(s, 0.0))
					if o < a - 0.04:
						var mv2 := (a - o) * 0.12
						_add(s, mv2)
						a -= mv2
		a -= 0.003 * dt
		if a >= SET_MIN:
			age[c] = float(age.get(c, 0.0)) + dt
		else:
			age[c] = float(age.get(c, 0.0)) + dt * 0.5
		if a <= 0.02:
			lava.erase(c)
			age.erase(c)
			continue
		lava[c] = a
		if float(age.get(c, 0.0)) >= SET_AGE and not _ant_in(c) and not _pouring_into(c):
			lava.erase(c)
			age.erase(c)
			if a >= SET_MIN:
				world.set_tile(c, Tiles.BASALT)

func _pouring_into(c: Vector2i) -> bool:
	for br in breaches:
		if br.state == "pour" and br.wall == c:
			return true
	return false

func _ant_in(c: Vector2i) -> bool:
	for a in js.ants:
		if a.cell == c:
			return true
	return false

## A caught ant drops its load, is flung to the nearest safe floor and burns for a while; caught again
## and again it is lost. Ember Carapace: flung out unhurt.
func _tick_ants(dt: float) -> void:
	var armour := Game.level("carapace") > 0
	for a in js.ants.duplicate():
		var ac: Vector2i = a.cell
		var pc := WorldData.pos_to_cell(a.position)
		if float(lava.get(pc, 0.0)) > float(lava.get(ac, 0.0)):
			ac = pc
		if float(lava.get(ac, 0.0)) < 0.25:
			continue
		var safe := _safe_from(ac)
		if safe.x < 0:
			continue
		var bd: Dictionary = burns.get(a, {"t": 0.0, "hits": []})
		var hits: Array = (bd.hits as Array).filter(func(h: float) -> bool: return _t - h < 40.0)
		if armour:
			js.floater.emit("too hot!", a.position + Vector2(0, -10), Color("ffd08a"), null)
		else:
			hits.append(_t)
			bd.t = BURN
			js.floater.emit("scorched!", a.position + Vector2(0, -10), ACC, null)
		bd.hits = hits
		burns[a] = bd
		steam.append({"p": a.position, "t": 0.0, "fire": true})
		if hits.size() >= LOSE_AFTER:
			burns.erase(a)
			ThreatDirector.slow(a, "lava", 1.0, 1.0)
			js.lose_ant(a, "lava")
			ThreatDirector.say("An ant was lost to the lava", MsgLine.HIGH, ACC, "lock", 2.4)
			continue
		if js.brains.has(a):
			js.brains[a].drop_everything()   # the load is dropped where it was caught
			js.brains[a].reset()
		a.place(safe)
	for a in burns.keys():
		if not is_instance_valid(a):
			burns.erase(a)
			continue
		var bd: Dictionary = burns[a]
		bd.t = maxf(0.0, float(bd.t) - dt)
		ThreatDirector.slow(a, "lava", 0.45 if float(bd.t) > 0.0 else 1.0, 0.6 if float(bd.t) > 0.0 else 1.0)
		if float(bd.t) <= 0.0 and (bd.hits as Array).filter(func(h: float) -> bool: return _t - h < 40.0).is_empty():
			burns.erase(a)

## Nearest walkable cell with no lava, preferring higher ground (BFS over open cells, short range).
func _safe_from(c: Vector2i) -> Vector2i:
	var seen := {c: true}
	var q: Array[Vector2i] = [c]
	var i := 0
	while i < q.size() and i < 300:
		var cur := q[i]
		i += 1
		if cur != c and world.is_walkable(cur) and float(lava.get(cur, 0.0)) < 0.05 and float(lava.get(cur + Vector2i(0, 1), 0.0)) < 0.05:
			return cur
		for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			var n := cur + d
			if not seen.has(n) and world.is_open(n):
				seen[n] = true
				q.append(n)
	return Vector2i(-1, -1)

func _tick_tanks() -> void:
	for tk: Dictionary in ThreatDirector.placed("quench_tank"):
		if tk.data.get("burst", false):
			tk.data.drain = float(tk.data.get("drain", 0.0)) + 0.016
			if float(tk.data.drain) > 3.0:
				ThreatDirector.remove_placed(tk)
			continue
		var near := false
		for c: Vector2i in lava:
			if Vector2(c - (tk.cell as Vector2i)).length() <= TANK_R:
				near = true
				break
		if near:
			tk.data.burst = true
			var cc: Vector2i = tk.cell
			for i in 7:
				main.sim.add_water(cc, TANK_WATER / 7.0)
			main.fx.sfx.play("crunch", 1.2, -4.0)
			js.floater.emit("SPLASH!", WorldData.cell_to_pos(cc) + Vector2(0, -12), Color("8fd0ff"), null)
			ThreatDirector.say("The quench tank bursts over the lava", MsgLine.HIGH, Color("8fd0ff"), "check", 2.4)

# ------------------------------------------------------------------ status / chip

func status() -> String:
	for br in breaches:
		if br.state == "warn":
			return "Wall glowing red-hot: lava in %ds" % maxi(0, int(WARN - float(br.t)))
	for br in breaches:
		if br.state == "pour":
			return "Lava breach pouring!"
	if not lava.is_empty():
		return "Lava cooling into basalt"
	var n := 0
	for a in burns:
		if float(burns[a].t) > 0.0:
			n += 1
	if n > 0:
		return "%d ant%s burned" % [n, "" if n == 1 else "s"]
	return ""

func urgency() -> float:
	for br in breaches:
		if br.state == "pour":
			return 1.0
	for br in breaches:
		if br.state == "warn":
			return 0.8
	return 0.4 if not lava.is_empty() else 0.0

func focus_cell() -> Vector2i:
	for st in ["pour", "warn"]:
		for br in breaches:
			if br.state == st:
				return br.out
	return lava.keys()[0] if not lava.is_empty() else Vector2i(-1, -1)

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 40.0
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-16, 14) * k, c + Vector2(-6, -14) * k, c + Vector2(0, -4) * k,
		c + Vector2(6, -16) * k, c + Vector2(16, 14) * k]), Color("4a2a22"))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-3, -6) * k, c + Vector2(3, -8) * k, c + Vector2(8, 14) * k, c + Vector2(-8, 14) * k]), ACC)
	ci.draw_circle(c + Vector2(0, -12) * k, 3 * k, Color("ffd040"))
	ci.draw_circle(c + Vector2(-7, -17) * k, 2 * k, Color("ffd040"))

# ------------------------------------------------------------------ world drawing

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in lava:
		var a: float = lava[c]
		var p := WorldData.cell_to_pos(c)
		var setk := clampf(float(age.get(c, 0.0)) / SET_AGE, 0.0, 1.0)
		var h := ts * clampf(a, 0.3, 1.0)
		var hot := Color("ff7a1a").lerp(Color("7a2a14"), setk * 0.8)
		var r := Rect2(p.x - ts * 0.5, p.y + ts * 0.5 - h, ts, h)
		if _open_for_lava(c + Vector2i(0, 1)) and float(lava.get(c + Vector2i(0, 1), 0.0)) < 0.9:
			var w := ts * clampf(0.3 + a * 0.6, 0.3, 0.85)   # a glowing tongue running down the middle
			r = Rect2(p.x - w * 0.5, p.y - ts * 0.5, w, ts)
		draw_circle(p, ts * 0.9, Color(1, 0.4, 0.1, 0.12 * (1.0 - setk)))
		draw_rect(r, hot)
		var fl := 0.5 + 0.5 * sin(_t * 6.0 + c.x * 1.7 + c.y)
		draw_line(Vector2(r.position.x + 1, r.position.y + 1), Vector2(r.end.x - 1, r.position.y + 1), Color(1, 0.9, 0.4, (0.5 + 0.4 * fl) * (1.0 - setk)), 1.4)
		if setk > 0.4:
			draw_line(r.position + Vector2(2, h * 0.5), r.end - Vector2(3, h * 0.3), Color(0.15, 0.06, 0.04, setk), 1.0)
	for br in breaches:
		var wp := WorldData.cell_to_pos(br.wall)
		match str(br.state):
			"warn":
				var k := clampf(float(br.t) / WARN, 0.0, 1.0)
				var glow := Color(1, 0.3 + 0.3 * k, 0.05, 0.25 + 0.5 * k * (0.7 + 0.3 * sin(_t * 8.0)))
				draw_circle(wp, ts * (0.8 + 0.5 * k), Color(1, 0.35, 0.1, 0.18 + 0.2 * k))
				draw_rect(Rect2(wp - Vector2(ts, ts) * 0.5, Vector2(ts, ts)), glow)
				for i in int(2 + 4 * k):   # cracks spreading across the hot face
					var ang := i * 1.7
					draw_line(wp, wp + Vector2(cos(ang), sin(ang)) * ts * (0.3 + 0.4 * k), Color(1, 0.85, 0.3, 0.9), 1.0)
				for i in 3:   # sparks
					var sk := fmod(_t * 1.5 + i * 0.33, 1.0)
					draw_circle(wp + Vector2(sin(i * 3.1) * 6.0, -sk * 14.0), 0.9, Color(1, 0.8, 0.3, 1.0 - sk))
				draw_arc(wp, ts * 1.3, -PI * 0.5, -PI * 0.5 + TAU * k, 24, Color(1, 0.55, 0.2, 0.9), 1.6)
			"pour":
				draw_circle(wp, ts * 0.9, Color(1, 0.5, 0.1, 0.4 + 0.2 * sin(_t * 10.0)))
	for s in steam:
		var k := float(s.t) / 1.2
		var col := Color(1, 0.6, 0.2, 0.8 * (1.0 - k)) if s.get("fire", false) else Color(0.9, 0.92, 0.95, 0.7 * (1.0 - k))
		for i in 4:
			draw_circle((s.p as Vector2) + Vector2(sin(i * 2.0) * 4.0 * (1.0 + k), -k * 16.0 - i * 2.0), 2.0 + k * 3.0, col)
	for a in burns:
		if is_instance_valid(a) and float(burns[a].t) > 0.0:
			var fk := float(burns[a].t) / BURN
			draw_circle(a.position + Vector2(0, -2), 3.0 + sin(_t * 12.0) * 0.8, Color(1, 0.5, 0.1, 0.5 * fk))

# ------------------------------------------------------------------ Ember door (build)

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

func _door_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Doors go in an open tunnel"
	if _span(c).size() > 4:
		return "Too wide here: pick a narrow tunnel"
	if _door_at(c):
		return "There is a door here already"
	return ""

func _door_place(c: Vector2i) -> Variant:
	if _door_ok(c) != "":
		return null
	var cells := _span(c)
	for k in cells:
		lava.erase(k)
	return {"cells": cells}

func _door_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var ghost: bool = data.get("ghost", false)
	var cells: Array = (_span(c) if world.is_open(c) else [c]) if ghost else data.cells
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 1.0
	for k: Vector2i in cells:
		var p := WorldData.cell_to_pos(k)
		var r := Rect2(p - Vector2(ts, ts) * 0.5, Vector2(ts, ts))
		if ghost:
			ci.draw_rect(r, Color(tint, 0.3))
		# riveted basalt slats with a hot rim where lava presses on them
		ci.draw_rect(r.grow(-1.5), Color(Color("3a2e2a") * tint, 0.85 * a))
		ci.draw_line(Vector2(r.position.x + 2, p.y), Vector2(r.end.x - 2, p.y), Color(Color("7a6a62") * tint, a), 1.2)
		ci.draw_circle(r.position + Vector2(3, 3), 0.9, Color(Color("c0b0a0") * tint, a))
		ci.draw_circle(r.end - Vector2(3, 3), 0.9, Color(Color("c0b0a0") * tint, a))
		if not ghost:
			for n: Vector2i in [k + Vector2i(1, 0), k + Vector2i(-1, 0), k + Vector2i(0, -1), k + Vector2i(0, 1)]:
				if float(lava.get(n, 0.0)) > 0.1:
					ci.draw_rect(r, Color(1, 0.5, 0.15, 0.4 + 0.2 * sin(_t * 7.0)), false, 1.6)
					break

func _door_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_rect(Rect2(c + Vector2(-14, -18) * k, Vector2(28, 36) * k), Color("3a2e2a"))
	ci.draw_rect(Rect2(c + Vector2(-14, -18) * k, Vector2(28, 36) * k), Color("ff8a4a"), false, 2.5 * k)
	ci.draw_line(c + Vector2(-12, 0) * k, c + Vector2(12, 0) * k, Color("9a8a80"), 2.5 * k)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-22, 18) * k, c + Vector2(-16, 8) * k, c + Vector2(-16, 18) * k]), ACC)

# ------------------------------------------------------------------ Quench tank (build)

func _tank_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Tanks go in an open tunnel"
	for t: Dictionary in ThreatDirector.placed("quench_tank"):
		if t.cell == c:
			return "There is a tank here already"
	return ""

func _tank_place(c: Vector2i) -> Variant:
	return {"burst": false} if _tank_ok(c) == "" else null

func _tank_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var p := WorldData.cell_to_pos(c)
	var ghost: bool = data.get("ghost", false)
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 1.0
	if ghost:
		ci.draw_arc(p, TANK_R * ts, 0, TAU, 36, Color(tint, 0.45), 1.0)
	if data.get("burst", false):
		ci.draw_arc(p + Vector2(0, 2), ts * 0.45, PI * 0.1, PI * 0.9, 8, Color(0.55, 0.38, 0.28, 0.8), 1.6)
		return
	var r := Rect2(p - Vector2(ts * 0.45, ts * 0.55), Vector2(ts * 0.9, ts * 1.0))
	ci.draw_rect(r, Color(Color("8a5a3a") * tint, a))
	ci.draw_rect(Rect2(r.position + Vector2(1.5, 3), Vector2(r.size.x - 3, r.size.y - 4.5)), Color(Color("4a9ad8") * tint, a))
	ci.draw_line(r.position + Vector2(2, 4.5 + sin(_t * 3.0) * 0.5), Vector2(r.end.x - 2, r.position.y + 4.5), Color(0.8, 0.95, 1, 0.8 * a), 1.0)
	ci.draw_rect(r, Color(Color("d0a070") * tint, a), false, 1.0)

func _tank_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_rect(Rect2(c + Vector2(-13, -16) * k, Vector2(26, 32) * k), Color("8a5a3a"))
	ci.draw_rect(Rect2(c + Vector2(-10, -9) * k, Vector2(20, 22) * k), Color("4a9ad8"))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(16, 18) * k, c + Vector2(22, 6) * k, c + Vector2(26, 18) * k]), ACC)

func _carapace_icon(ci: CanvasItem, c: Vector2, s: float, _lvl: int, a := 1.0) -> void:
	# a glowing ember-plated shell
	ci.draw_circle(c, s * 0.34, Color(0.25, 0.12, 0.08, a))
	ci.draw_arc(c, s * 0.34, PI, TAU, 16, Color(1, 0.55, 0.2, a), maxf(2.0, s * 0.06))
	for i in 3:
		var y := -s * 0.12 + i * s * 0.12
		ci.draw_line(c + Vector2(-s * 0.26, y), c + Vector2(s * 0.26, y), Color(0.9, 0.4, 0.15, 0.8 * a), maxf(1.0, s * 0.035))
	ci.draw_circle(c + Vector2(0, s * 0.4), s * 0.08, Color(1, 0.75, 0.3, a))

# ------------------------------------------------------------------ pacing bot

## The pacing bot: a quench tank just above each glowing wall it can pay for, and Ember Carapace when
## it does not eat the next Mandibles.
func bot_act(_bot: Node) -> String:
	for br in breaches:
		if br.state != "warn" or br.get("bot", false):
			continue
		br.bot = true
		if Game.can_afford(ThreatDirector.BUILDS["quench_tank"].cost):
			for up in [2, 1, 0]:
				var c: Vector2i = br.out + Vector2i(0, -up)
				if world.is_open(c) and ThreatDirector.inst.place_now("quench_tank", c) == "":
					return "quench tank by the hot wall at %s" % str(c)
	if _made > 0 and EconUpgrades.can_buy("carapace") and not _bot.call("_competes", EconUpgrades.next_cost("carapace"), EconUpgrades.next_cost("mandibles") if not EconUpgrades.is_maxed("mandibles") else {}):
		_bot.call("_buy", "carapace")
		return "bought Ember Carapace"
	return ""
