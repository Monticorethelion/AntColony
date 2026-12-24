class_name BThreat
extends BandThreat
## Shared helpers for the deep-band threats VI..X (THREATS B: t06..t10). Each threat extends this and
## keeps its own rules; this file only holds the plumbing they all need: the band's rows, the live dig
## front, ants near a spot, per-ant speed multipliers that never fight the job brains, world-space
## text / icons / rings, a phase for the chip, and a tiny world-space tap target ("world buttons").

const TS := float(Tiles.TILE_SIZE)
const FONT_PX := 11            ## world-space text size (x ~2.2 zoom = ~24 screen px)

var t := 0.0                   ## seconds since setup
var band: Dictionary
var top_row := 0               ## first row of the band (below its gate)
var bot_row := 0               ## last row of the band
var phase := "calm"            ## calm / telegraph / event / resolved (for the chip and the bot)
var resolved_n := 0            ## times the player beat it
var _fx: Array[Dictionary] = []   ## short-lived world effects: {kind, p, t0, dur, col, txt}

func setup(_main: Node) -> void:
	super.setup(_main)
	band = SliceDeepBands.by_tier(band_tier)
	var i := SliceDeepBands.BANDS.find(band)
	top_row = int(band["gate"]) + 2
	bot_row = SliceDeepBands.last_row(i)
	z_index = 3
	_register_icons()

## Shop icons of every band VI..X answer upgrade, whichever of these threats loads first (the shop
## may list an upgrade before its own band's threat exists).
func _register_icons() -> void:
	var ic: Dictionary = EconUpgradeIcons.custom
	for k: String in ["shoring", "repellent", "cuticle", "gaspump"]:
		var cb: Variant = ic.get(k)
		if cb == null or not (cb as Callable).is_valid():
			ic[k] = Callable(self, "_icon_" + k)

func _icon_shoring(ci: CanvasItem, c: Vector2, sz: float, lvl: int, a: float) -> void:
	BThreatArt.shoring_icon(ci, c, sz, lvl, a)

func _icon_repellent(ci: CanvasItem, c: Vector2, sz: float, lvl: int, a: float) -> void:
	BThreatArt.repellent_icon(ci, c, sz, lvl, a)

func _icon_cuticle(ci: CanvasItem, c: Vector2, sz: float, lvl: int, a: float) -> void:
	BThreatArt.cuticle_icon(ci, c, sz, lvl, a)

func _icon_gaspump(ci: CanvasItem, c: Vector2, sz: float, lvl: int, a: float) -> void:
	BThreatArt.gaspump_icon(ci, c, sz, lvl, a)

func rows() -> Vector2i:
	return Vector2i(top_row, bot_row + 1)

## The live dig front (the tile the player last bit, or the deepest tunnel), or (-1, -1).
func front() -> Vector2i:
	var f: Vector2i = main._front if main != null and "_front" in main else Vector2i(-1, -1)
	return f

## The front is inside this band (with `margin` rows of slack above its first row).
func front_in_band(margin := 0) -> bool:
	var f := front()
	return f.x >= 0 and f.y >= top_row - margin and f.y <= bot_row

func in_band(c: Vector2i) -> bool:
	return c.y >= top_row and c.y <= bot_row

## Every ant that can be hurt: the jobs roster and the dig-front crew (FrontCrew: the handful of ants
## that follow the player's bore; deep down they are usually the only ants at the front).
func ants() -> Array:
	return roster() + crew_ants()

## The jobs roster only (castes, guards, diggers: the ants the player commands).
func roster() -> Array:
	return main.js.ants if main != null and main.js != null else []

func crew_ants() -> Array:
	if main == null or main.crew == null:
		return []
	return (main.crew as FrontCrew).ants.filter(func(a: Ant) -> bool: return is_instance_valid(a))

func is_crew(a: Ant) -> bool:
	return a.job == FrontCrew.JOB

func ants_near(p: Vector2, r: float) -> Array:
	var out := []
	for a: Ant in ants():
		if is_instance_valid(a) and a.position.distance_to(p) <= r:
			out.append(a)
	return out

## Roster ants of a caste (the crew's look-alike carriers don't count: they are not the player's).
func caste_count(caste: String) -> int:
	var n := 0
	for a: Ant in roster():
		if is_instance_valid(a) and a.caste == caste:
			n += 1
	return n

## Nearest roster ant (of a caste / job), or of anyone at all (crew included) with neither given.
func nearest_ant(p: Vector2, caste := "", job := "") -> Ant:
	var best: Ant = null
	var bd := INF
	for a: Ant in (roster() if caste != "" or job != "" else ants()):
		if not is_instance_valid(a) or (caste != "" and a.caste != caste) or (job != "" and a.job != job):
			continue
		var d := a.position.distance_squared_to(p)
		if d < bd:
			bd = d
			best = a
	return best

## A caste answer far from the trouble (a Diver back at the nest, 1500 rows up) hurries down: when it
## is off screen and more than `far` tiles away it is moved to a tunnel cell a little above `near`
## that is also off screen and walks the rest (the FrontCrew catch-up rule: nothing pops in where the
## player can see it). Returns true when the ant is now close (or was moved).
func summon(a: Ant, near: Vector2i, far := 40.0) -> bool:
	if a == null or not is_instance_valid(a):
		return false
	if Vector2(a.cell - near).length() <= far:
		return true
	var vr := view_rect().grow(TS * 3.0)
	if vr.has_point(a.position):
		return false
	var c := offscreen_above(near, vr)
	if c.x < 0:
		return false
	a.stop()
	a.place(c)
	if main.js != null and main.js.brains.has(a):
		main.js.brains[a].reset()
	return true

## An open, walkable tunnel cell 6..60 rows above `near`, outside `vr` (or (-1,-1)).
func offscreen_above(near: Vector2i, vr: Rect2) -> Vector2i:
	var xs: Array[int] = [SliceWorld.SHAFT_X, SliceWorld.SHAFT_X + 1]   # the bore itself first
	for k in range(0, 13):
		xs.append(near.x + k)
		if k > 0:
			xs.append(near.x - k)
	for dy in range(6, 61):
		for x: int in xs:
			var c := Vector2i(x, near.y - dy)
			if not world.in_bounds(c) or not world.is_open(c):
				continue
			if vr.has_point(WorldData.cell_to_pos(c)):
				continue
			if main.js != null and not main.js.nav.is_walkable(c):
				continue
			return c
	return Vector2i(-1, -1)

## A speed (and dig) multiplier on one ant under `key` (1.0 clears it): the director's shared slow, so
## every threat's factors multiply and the ant's own stats come back when all are cleared.
var _muls := {}   ## Ant -> {key: [speed_k, dig_k]} that this threat set (for clear_muls / get_mul)

func set_mul(a: Ant, key: String, k: float, dig_k := -1.0) -> void:
	if not is_instance_valid(a):
		return
	var dk := k if dig_k < 0.0 else dig_k
	var mine: Dictionary = _muls.get(a, {})
	if is_equal_approx(k, 1.0) and is_equal_approx(dk, 1.0):
		if not mine.has(key):
			return
		mine.erase(key)
	else:
		mine[key] = [k, dk]
	_muls[a] = mine
	ThreatDirector.slow(a, key, k, dk)

func get_mul(a: Ant, key: String) -> float:
	var mine: Dictionary = _muls.get(a, {})
	return float(mine[key][0]) if mine.has(key) else 1.0

## Take the ants that have died out of `d` (Ant -> anything), before a loop puts its keys into an Ant variable.
func drop_dead(d: Dictionary) -> void:
	for a in d.keys():
		if not is_instance_valid(a):
			d.erase(a)

## Drop every multiplier this threat set under `key`.
func clear_muls(key: String) -> void:
	drop_dead(_muls)
	for a: Ant in _muls.keys():
		if not is_instance_valid(a):
			_muls.erase(a)
			continue
		set_mul(a, key, 1.0)

func say(text: String, pri := MsgLine.HIGH, secs := 3.0, col := Color("f2c544"), icon := "info") -> void:
	MsgLine.say(text, pri, secs, col, icon)

## The first-encounter threat card (once), then a line on the message line.
func announce() -> void:
	ThreatDirector.announce(self)

## Place a registered build through the director (the scripted players): "" = built and paid.
func build_now(build_id: String, c: Vector2i) -> String:
	if ThreatDirector.inst == null:
		return "no director"
	return ThreatDirector.inst.place_now(build_id, c)

func floater(text: String, p: Vector2, col := Color.WHITE) -> void:
	if main != null and main.js != null:
		main.js.floater.emit(text, p, col, null)

func shake(k: float) -> void:
	if main != null and main.fx != null:
		main.fx.punch(k, Vector2(0, 5))

func sfx(id: String, pitch := 1.0, db := 0.0) -> void:
	if main != null and main.fx != null and main.fx.sfx != null:
		main.fx.sfx.play(id, pitch, db)

## An ant is lost. A crew ant stands for the colony: one roster ant (an idle one first) is lost in its
## place and the crew ant is carried off out of sight (the crew keeps its size).
func lose_ant(a: Ant, cause: String) -> void:
	if main == null or main.js == null or not is_instance_valid(a):
		return
	if not is_crew(a):
		main.js.lose_ant(a, cause)
		return
	var pick: Ant = null
	for o: Ant in roster():
		if is_instance_valid(o) and o.caste == "worker" and (pick == null or o.job == JobsDef.IDLE):
			pick = o
			if o.job == JobsDef.IDLE:
				break
	floater("lost!", a.position, Color("ff8a70"))
	if pick != null:
		main.js.lose_ant(pick, cause)
	var c := offscreen_above(a.cell, view_rect().grow(TS * 3.0))
	if c.x >= 0:
		a.stop()
		a.place(c)

## A short world effect drawn by draw_fx(): "ring" (expanding ring), "text" (rising text), "burst".
func fx(kind: String, p: Vector2, col: Color, dur := 1.0, txt := "", r := 18.0) -> void:
	_fx.append({"kind": kind, "p": p, "t0": t, "dur": dur, "col": col, "txt": txt, "r": r})

func tick_fx() -> void:
	_fx = _fx.filter(func(e: Dictionary) -> bool: return t - float(e.t0) < float(e.dur))

func draw_fx() -> void:
	for e: Dictionary in _fx:
		var k := clampf((t - float(e.t0)) / float(e.dur), 0.0, 1.0)
		var col: Color = e.col
		match str(e.kind):
			"ring":
				draw_arc(e.p, float(e.r) * (0.3 + k), 0, TAU, 28, Color(col, 1.0 - k), 2.0)
			"burst":
				draw_circle(e.p, float(e.r) * (0.4 + k * 0.8), Color(col, 0.45 * (1.0 - k)))
				draw_arc(e.p, float(e.r) * (0.5 + k), 0, TAU, 24, Color(col.lightened(0.3), 0.8 * (1.0 - k)), 2.5)
			"text":
				text_at(str(e.txt), e.p + Vector2(0, -18.0 * k), Color(col, 1.0 - k * k), FONT_PX)

## Centred world-space text with a dark outline (readable on any rock).
func text_at(s: String, p: Vector2, col: Color, size := FONT_PX) -> void:
	var f := ThemeDB.fallback_font
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := p - Vector2(w * 0.5, -size * 0.35)
	# words (not glyphs like "!" or "z") go through the one alert lane (budget, priority, modal sheets)
	if s.length() > 2 and not WorldLabels.ask("b%d:%s" % [band_tier, s.get_slice(" ", 0)], WorldLabels.HINT, WorldLabels.world_rect(self, p, w + 4.0, size * 1.3), "threat:%d" % band_tier):
		return
	draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(0, 0, 0, col.a * 0.85))
	draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## A warning pin over a spot: pulsing ring, a "!" badge and an optional label under it.
func warn_pin(p: Vector2, col: Color, label := "", urgent := 0.0) -> void:
	var pulse := 0.5 + 0.5 * sin(t * (6.0 + urgent * 10.0))
	draw_arc(p, 10.0 + pulse * 4.0, 0, TAU, 24, Color(col, 0.55 + 0.4 * pulse), 2.0)
	var b := p + Vector2(0, -24)
	draw_circle(b, 8.0, Color(0, 0, 0, 0.7))
	draw_circle(b, 6.6, col)
	draw_rect(Rect2(b + Vector2(-1.1, -4.2), Vector2(2.2, 5.0)), Color(0.1, 0.05, 0.02))
	draw_rect(Rect2(b + Vector2(-1.1, 1.8), Vector2(2.2, 2.0)), Color(0.1, 0.05, 0.02))
	if label != "":
		text_at(label, b + Vector2(0, -16), col, 9)

## World rect currently on screen (for culling).
func view_rect() -> Rect2:
	var xf := get_viewport().get_canvas_transform()
	var inv := xf.affine_inverse()
	var sz := get_viewport_rect().size
	return Rect2(inv * Vector2.ZERO, inv.basis_xform(sz)).grow(40)

## Screen point -> world point.
func to_world(sp: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * sp

## Base phase/tick bookkeeping; subclasses call super.tick(delta) first.
func tick(delta: float) -> void:
	# the threat card holds the screen: the threat's clocks wait while the player reads it (fair)
	if ThreatDirector.inst != null and ThreatDirector.inst.card_showing():
		_frozen = true
		return
	_frozen = false
	t += delta
	tick_fx()
	queue_redraw()
	if _log and phase != _logged:
		_logged = phase
		print("THREAT %s t=%.1f phase=%s status='%s'" % [id, t, phase, status()])

## --threat-log: CPU spent in the threat's own work (prof_add), reported every 30 s
var _prof_us := 0
var _prof_t := 0.0

func prof_add(us: int) -> void:
	if not _log:
		return
	_prof_us += us
	if t - _prof_t >= 30.0:
		print("THREAT %s cpu %.2f ms/s (%d gas/mites/ants)" % [id, _prof_us / 1000.0 / maxf(1.0, t - _prof_t), _prof_n()])
		_prof_us = 0
		_prof_t = t

func _prof_n() -> int:
	return 0

var _frozen := false   ## true while the threat card is up (subclasses skip their tick)
var _log := OS.get_cmdline_user_args().has("--threat-log")
var _logged := "calm"

## The pacing bot's hook: do what a sensible player would against this threat (buy, build, assign).
## Returns a short note when it acted ("" = nothing done).
func bot_act(_bot: Node) -> String:
	return ""
