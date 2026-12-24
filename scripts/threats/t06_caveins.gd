extends BThreat
## Band VI, Glasswing Geodes - CAVE-INS. Geode rock is brittle: a flat roof wider than the safe span
## (6 tiles) over open ground creaks, then falls. A fall knocks the roof up into an arch (narrower, so a
## very wide hall comes down in stages) and piles the rock as a mound on the floor below: a gallery is
## blocked, ants under it are knocked out (one may be lost). The pile is soft geode rubble: dig it out.
##   TELEGRAPH  the span's roof cracks, dust trickles, a red line shows "8 wide / safe 6" (11 s; 17 s with
##              Diggers), the rock groans
##   EVENT      the roof falls (shake, boom), mound of rubble, ants in it knocked out
##   ANSWERS    build  Prop     a crystal-timber pillar under the roof splits the span (Build tool)
##              upgrade Shoring  ants shore every roof: safe span 6 -> 10 -> 16, braces drawn on long roofs
##              caste  Digger    diggers read the rock: longer warning, and they brace a creaking roof
##              tactic Dig narrow  roofs up to the safe span never creak
##   RESOLVED   a creaking roof propped / braced in time: "The roof holds" + crystals shaken loose (+amber)

const SAFE := [6, 10, 16]          ## safe roof span by Shoring level
const WARN := 14.0                 ## seconds of creaking before the fall
const WARN_DIGGER := 20.0
const SCAN_EVERY := 0.6
const COOLDOWN := 5.0              ## after a fall / a save, before the next creak may start
const BRACE_AFTER := 3.5           ## a Digger braces a creaking roof this long into the creak
const BRACE_GAP := 20.0            ## ...at most once per this many seconds
const PROP_COST := {"stone": 4}
const PROP_MAX_H := 14             ## a prop reaches at most this many rows from floor to roof

var props := {}                    ## Vector2i(x, roof_row + 1) -> {"x", "top", "bot", "t"}
var _scan_t := 0.0
var _cool := 0.0
var creak := {}                    ## the roof creaking now: {y, a, b, t0, dur, said}
var widest := 0                    ## widest roof seen near the front at the last scan
var falls := 0
var saves := 0
var _brace_t := -99.0
var _dust: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _knocked := {}                 ## Ant -> time it wakes
var rubble := {}                   ## Vector2i -> time it fell (loose rubble, drawn until dug)

func _init() -> void:
	id = "cave_ins"
	band_tier = 6
	title = "Cave-ins"
	blurb = "Crystal roofs wider than 6 tiles creak, then fall and bury the tunnel"
	answers = [
		{"kind": "build", "name": "Prop", "how": "Build > Prop under a creaking roof: the span holds"},
		{"kind": "upgrade", "name": "Shoring", "how": "Shop: ants shore every roof (safe 6 > 10 > 16)"},
		{"kind": "caste", "name": "Digger", "how": "Diggers read the rock: longer warning, they brace it"},
		{"kind": "tactic", "name": "Dig narrow", "how": "Roofs 6 wide or less never fall"},
	]

func setup(_main: Node) -> void:
	super.setup(_main)
	world.tile_changed.connect(func(c: Vector2i) -> void:
		if rubble.has(c) and world.is_open(c):
			rubble.erase(c))
	ThreatDirector.add_build("prop", "Prop", _icon_prop, PROP_COST, prop_why, _place_data, _draw_ghost,
		"A pillar under a wide roof: it holds", band_tier)

func _icon_prop(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.prop_icon(ci, c, sz)


func accent() -> Color:
	return Color("c8b8ff")

func urgency() -> float:
	if creak.is_empty():
		return 0.0
	return 0.5 + 0.5 * clampf((t - float(creak.t0)) / float(creak.dur), 0.0, 1.0)

func focus_cell() -> Vector2i:
	return suggest_cell()

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	BThreatArt.cavein_icon(ci, c, s)

## Build tool: a prop placed at c (the director pays). Returns its data, or null.
func _place_data(c: Vector2i) -> Variant:
	if not place_prop(c):
		return null
	return {"x": c.x}

func _draw_ghost(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	if not d.get("ghost", false):
		return   # placed props are drawn by the threat itself (with the Diggers' ones)
	var r := _prop_rows(c)
	if r.x < 0:
		r = Vector2i(c.y - 1, c.y + 1)
	var col := Color(0.6, 1, 0.5, 0.55) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.55)
	ci.draw_line(Vector2((c.x + 0.5) * TS, r.x * TS), Vector2((c.x + 0.5) * TS, (r.y + 1) * TS), col, 5.0)

func safe_span() -> int:
	return SAFE[clampi(Game.level("shoring"), 0, SAFE.size() - 1)]

func status() -> String:
	if not creak.is_empty():
		var left := maxf(0.0, float(creak.t0) + float(creak.dur) - t)
		return "Roof creaking: %d wide (safe %d) %ds" % [int(creak.b) - int(creak.a) + 1, safe_span(), ceili(left)]
	if widest > 0:
		return "Widest roof %d / safe %d" % [widest, safe_span()]
	return ""

func tick(delta: float) -> void:
	super.tick(delta)
	if _frozen:
		return
	handled = Game.level("shoring") > 0 or caste_count("digger") > 0 or not props.is_empty()
	_tick_knocked()
	_tick_particles(delta)
	_cool -= delta
	if not front_in_band(30):
		if not creak.is_empty():
			creak = {}
		phase = "calm"
		return
	var _u0 := Time.get_ticks_usec()
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = SCAN_EVERY
		_scan()
	prof_add(Time.get_ticks_usec() - _u0)
	if creak.is_empty():
		phase = "resolved" if saves > 0 and t - _last_save < 6.0 else "calm"
		return
	phase = "telegraph"
	_creak_fx(delta)
	# a Digger reads the rock and braces it
	if caste_count("digger") > 0 and t - float(creak.t0) >= BRACE_AFTER and t - _brace_t >= BRACE_GAP:
		var mid := Vector2i((int(creak.a) + int(creak.b)) / 2, int(creak.y))
		var dg := nearest_ant(WorldData.cell_to_pos(mid), "digger")
		summon(dg, mid, 30.0)   # a Digger back up the shaft hurries down (off screen)
		if dg != null and dg.position.distance_to(WorldData.cell_to_pos(mid)) < 30.0 * TS and _add_prop(mid, false):
			_brace_t = t
			floater("Digger braced it!", WorldData.cell_to_pos(mid) + Vector2(0, -10), Color("f2b33d"))
			_beam_from = dg.position
			_beam_to = WorldData.cell_to_pos(mid)
			_beam_t = t
			_saved("A Digger read the rock and braced the roof")
			return
	if t >= float(creak.t0) + float(creak.dur):
		_fall()

var _last_save := -99.0
var _beam_from := Vector2.ZERO
var _beam_to := Vector2.ZERO
var _beam_t := -99.0

# ------------------------------------------------------------------ roofs

## Flat roof spans near the front: runs of open cells whose cell above is solid rock, split by props.
## The widest one over the safe span (and touching the colony's tunnels) starts to creak.
## (Reads the tile array directly: this runs over ~2500 cells a second on a phone.)
func _scan() -> void:
	_plan_halls()
	var f := front()
	var y0 := maxi(top_row, f.y - 32)
	var y1 := mini(bot_row, f.y + 8)
	var limit := safe_span()
	var reach: Dictionary = main.js.reach()
	var tiles := world.tiles
	var W := world.width
	var best := {}
	widest = 0
	var cols := _prop_cols()
	for y in range(y0, y1 + 1):
		var row := y * W
		var up := row - W
		var x := 1
		while x < W - 1:
			if not (tiles[row + x] == Tiles.AIR and tiles[up + x] != Tiles.AIR and tiles[up + x] != Tiles.BEDROCK):
				x += 1
				continue
			var a := x
			var hit := false
			while x < W - 1 and tiles[row + x] == Tiles.AIR and tiles[up + x] != Tiles.AIR and tiles[up + x] != Tiles.BEDROCK:
				if x > a and not cols.is_empty() and _propped(x, y):
					break
				if not hit and (reach.has(Vector2i(x, y)) or reach.has(Vector2i(x, y + 1))):
					hit = true
				x += 1
			var b := x - 1
			var w := b - a + 1
			if hit:
				widest = maxi(widest, w)
				if w > limit and (best.is_empty() or w > int(best.b) - int(best.a) + 1):
					best = {"y": y, "a": a, "b": b}
			if x == a:
				x += 1
	# the creaking roof: keep it while it is still too wide (props shrink it), else start the widest
	if not creak.is_empty():
		var still := _span_at(int(creak.y), (int(creak.a) + int(creak.b)) / 2)
		if still.is_empty() or int(still.b) - int(still.a) + 1 <= limit:
			if not still.is_empty() or _held_by_prop():
				_saved("Propped! The roof holds")
			else:
				creak = {}
			return
		creak.a = still.a
		creak.b = still.b
		return
	if best.is_empty() or _cool > 0.0:
		return
	var dur := WARN_DIGGER if caste_count("digger") > 0 else WARN
	creak = {"y": best.y, "a": best.a, "b": best.b, "t0": t, "dur": dur}
	announce()
	var w2 := int(best.b) - int(best.a) + 1
	say("The crystal roof creaks: %d wide, safe is %d. Prop it or it falls!" % [w2, limit], MsgLine.ALARM, 3.6, Color("c8b8ff"), "lock")
	sfx("crunch", 0.55, -2.0)

## Columns that hold a prop (any row): a quick "no props here" test for the scan.
func _prop_cols() -> Dictionary:
	var out := {}
	for p: Dictionary in props.values():
		out[int(p.x)] = true
	return out

func _roof_cell(c: Vector2i) -> bool:
	return world.is_open(c) and world.is_solid(c + Vector2i.UP) and world.get_tile(c + Vector2i.UP) != Tiles.BEDROCK

func _propped(x: int, y: int) -> bool:
	for p: Dictionary in props.values():
		if int(p.x) == x and y >= int(p.top) and y <= int(p.bot):
			return true
	return false

func _held_by_prop() -> bool:
	for p: Dictionary in props.values():
		if t - float(p.t) < SCAN_EVERY * 2.0 + 0.1 and int(p.x) >= int(creak.a) and int(p.x) <= int(creak.b):
			return true
	return false

## The roof span through (x, y) (split by props), or {}.
func _span_at(y: int, x: int) -> Dictionary:
	if not _roof_cell(Vector2i(x, y)):
		return {}
	var a := x
	while a - 1 >= 1 and _roof_cell(Vector2i(a - 1, y)) and not _propped(a, y):
		a -= 1
	var b := x
	while b + 1 < world.width - 1 and _roof_cell(Vector2i(b + 1, y)) and not _propped(b + 1, y):
		b += 1
	return {"y": y, "a": a, "b": b}

func _saved(msg: String) -> void:
	saves += 1
	resolved_n += 1
	_last_save = t
	_cool = COOLDOWN
	var mid := WorldData.cell_to_pos(Vector2i((int(creak.a) + int(creak.b)) / 2, int(creak.y)))
	creak = {}
	phase = "resolved"
	var gem := 3
	Game.add_res("amber", gem)
	floater("+%d amber" % gem, mid + Vector2(0, -20), Color("ffc24a"))
	fx("ring", mid, Color("9be07e"), 0.9, "", 26.0)
	say("%s: crystals shake loose (+%d amber)" % [msg, gem], MsgLine.HIGH, 3.0, Color("9be07e"), "check")
	sfx("chime", 1.1, -4.0)

# ------------------------------------------------------------------ geode halls

## Crystal geode halls along the shaft line: a wide, flat-roofed chamber every ~110 rows, hollowed out
## ahead of the bore (well below what the player can see) so the bore breaks into it from above. Its
## roof reaches 8..12 tiles past the bore on one side: wider than bare rock holds, so it creaks the
## moment the colony opens it. Amber nodules stud its walls (the prize for holding it up).
const HALL_EVERY := 110
const HALL_AHEAD := 36            ## rows below the front at which a hall is hollowed out
var halls: Array[Dictionary] = []   ## {y, x0, x1, h, made}
var _halls_planned := false

func _plan_halls() -> void:
	if not _halls_planned:
		_halls_planned = true
		var rng := RandomNumberGenerator.new()
		rng.seed = 6606
		var y := top_row + 34
		while y < bot_row - 20:
			var side := 1 if rng.randf() < 0.6 else -1
			var reach := rng.randi_range(8, 12)   # roof tiles past the bore on the open side
			var sx := SliceWorld.SHAFT_X
			var x0 := sx - 3 if side > 0 else sx - 1 - reach
			var x1 := sx + 2 + reach if side > 0 else sx + 4
			halls.append({"y": y + rng.randi_range(0, 30), "x0": x0, "x1": x1, "h": 3, "made": false})
			y += HALL_EVERY
	var f := front()
	for h: Dictionary in halls:
		if h.made or int(h.y) - f.y > HALL_AHEAD or int(h.y) - f.y < 6:
			continue
		h.made = true
		_carve_hall(h)

func _carve_hall(h: Dictionary) -> void:
	var body := int(band["body"])
	var knot := int(band["knot"])
	var y0 := int(h.y)
	for y in range(y0, y0 + int(h.h)):
		for x in range(int(h.x0), int(h.x1) + 1):
			var c := Vector2i(x, y)
			var tl := world.get_tile(c)
			if tl == Tiles.AIR or tl == Tiles.BEDROCK or Tiles.tier(tl) > band_tier:
				continue
			if main.pockets != null and main.pockets.is_sealed(c):
				continue
			if world.water[world.idx(c)] > 0.01:
				continue
			world.set_tile(c, Tiles.AIR)
	# amber nodules in the side walls and floor: the hall's prize
	for x in [int(h.x0) - 1, int(h.x1) + 1]:
		for y in range(y0, y0 + int(h.h)):
			var c2 := Vector2i(x, y)
			if world.get_tile(c2) == body or world.get_tile(c2) == knot:
				if (x + y) % 2 == 0:
					world.set_tile(c2, Tiles.ORE_AMBER)

# ------------------------------------------------------------------ the fall

func _fall() -> void:
	var y := int(creak.y)
	var a := int(creak.a)
	var b := int(creak.b)
	creak = {}
	_cool = COOLDOWN
	phase = "event"
	falls += 1
	var body := int(band["body"])
	var removed := 0
	# the roof breaks up into an arch: two rows over the middle of the span
	for k in 2:
		var ry := y - 1 - k
		for x in range(a + 1 + k, b - k):
			var c := Vector2i(x, ry)
			var tl := world.get_tile(c)
			if tl == Tiles.AIR or tl == Tiles.BEDROCK or tl == Tiles.BUILT_WALL or Tiles.tier(tl) > band_tier:
				continue
			world.set_tile(c, Tiles.AIR)
			removed += 1
			_debris.append({"p": WorldData.cell_to_pos(c), "v": Vector2(randf_range(-30, 30), randf_range(0, 40)), "t": 0.0})
	# ...and piles on the floor below as a mound, highest in the middle
	var mid := (a + b) * 0.5
	var heights := {}
	var floor_y := {}
	for x in range(a, b + 1):
		var fy := y
		while fy < y + 24 and world.is_open(Vector2i(x, fy + 1)):
			fy += 1
		floor_y[x] = fy
		heights[x] = 0
	var buried: Array[Vector2i] = []
	var n := maxi(removed, (b - a + 1) * 2)
	for i in n:
		var bx := -1
		var bs := INF
		for x in range(a, b + 1):
			var top := int(floor_y[x]) - int(heights[x])
			if top < y:
				continue
			var s := float(heights[x]) + absf(x - mid) * 0.55
			if s < bs:
				bs = s
				bx = x
		if bx < 0:
			break
		var c2 := Vector2i(bx, int(floor_y[bx]) - int(heights[bx]))
		heights[bx] = int(heights[bx]) + 1
		if world.is_open(c2):
			world.set_tile(c2, body)
			buried.append(c2)
	var at := WorldData.cell_to_pos(Vector2i(int(mid), y))
	shake(0.9)
	sfx("boom", 0.8, 0.0)
	fx("burst", at, Color("c8b8ff"), 1.0, "", 40.0)
	for i in 18:
		_dust.append({"p": at + Vector2(randf_range(-6, 6) * float(b - a) , randf_range(-12, 8)), "v": Vector2(randf_range(-20, 20), randf_range(-10, 20)), "t": 0.0, "life": randf_range(1.2, 2.4)})
	# ants caught under it: knocked out; one buried deep is lost
	var zone := Rect2(Vector2((a - 0.5) * TS, (y - 2) * TS), Vector2((b - a + 2) * TS, (int(floor_y[int(mid)]) - y + 3) * TS))
	var lost := 0
	var hurt := 0
	for ant: Ant in ants().duplicate():
		if not is_instance_valid(ant) or not zone.has_point(ant.position):
			continue
		if buried.has(ant.cell) and lost == 0 and randf() < 0.5:
			lost += 1
			lose_ant(ant, "cave-in")
			continue
		hurt += 1
		_knocked[ant] = t + 4.0
		set_mul(ant, "cave", 0.0)
	var what := "The roof fell! Rubble blocks the tunnel"
	if lost > 0:
		what += ", an ant is buried"
	elif hurt > 0:
		what += ", %d ants knocked out" % hurt
	say(what + ". Prop wide roofs, or keep them narrow", MsgLine.ALARM, 3.8, Color("ff9a7a"), "lock")
	# the rubble is soft geode: bite it out again (drawn as loose rubble until it is cleared)
	for c3: Vector2i in buried:
		rubble[c3] = t

func _tick_knocked() -> void:
	drop_dead(_knocked)
	for ant: Ant in _knocked.keys():
		if not is_instance_valid(ant):
			_knocked.erase(ant)
		elif t >= float(_knocked[ant]):
			set_mul(ant, "cave", 1.0)
			_knocked.erase(ant)

# ------------------------------------------------------------------ props (Build tool)

## Why a prop cannot stand at c ("" = it can). c is an open cell under a roof.
func prop_why(c: Vector2i) -> String:
	if not in_band(c):
		return "Props hold Glasswing roofs"
	if not world.is_open(c):
		return "Tap open ground under a roof"
	var r := _prop_rows(c)
	if r.x < 0:
		return "No roof close above"
	for p: Dictionary in props.values():
		if int(p.x) == c.x and r.x <= int(p.bot) and r.y >= int(p.top):
			return "Already propped"
	return ""

## [roof row + 1, floor row] of a prop standing at c, or (-1, -1).
func _prop_rows(c: Vector2i) -> Vector2i:
	var top := c.y
	while top > c.y - PROP_MAX_H and world.is_open(Vector2i(c.x, top - 1)):
		top -= 1
	if world.is_open(Vector2i(c.x, top - 1)):
		return Vector2i(-1, -1)
	var bot := c.y
	while bot < c.y + PROP_MAX_H and world.is_open(Vector2i(c.x, bot + 1)):
		bot += 1
	if bot - top > PROP_MAX_H:
		return Vector2i(-1, -1)
	return Vector2i(top, bot)

## Put a prop at c (tool placement: paid by the caller). True when it stands.
func place_prop(c: Vector2i) -> bool:
	return _add_prop(c, true)

func _add_prop(c: Vector2i, by_player: bool) -> bool:
	# a tap on a creaking roof's line lands on the cell under it
	if prop_why(c) != "":
		return false
	var r := _prop_rows(c)
	props[Vector2i(c.x, r.x)] = {"x": c.x, "top": r.x, "bot": r.y, "t": t}
	fx("ring", WorldData.cell_to_pos(Vector2i(c.x, r.x)), Color("f2d27a"), 0.8, "", 16.0)
	sfx("clink", 0.9, -4.0)
	if by_player:
		floater("Prop", WorldData.cell_to_pos(Vector2i(c.x, r.x)) + Vector2(0, -8), Color("f2d27a"))
	_scan_t = 0.0   # re-measure the roofs now
	world.tile_changed.emit(c)   # (nav / views do not care; this just wakes listeners that do)
	return true

## The best cell to prop the creaking roof (its middle), or (-1, -1).
func suggest_cell() -> Vector2i:
	if creak.is_empty():
		return Vector2i(-1, -1)
	return Vector2i((int(creak.a) + int(creak.b)) / 2, int(creak.y))

# ------------------------------------------------------------------ drawing

func _creak_fx(delta: float) -> void:
	var k := (t - float(creak.t0)) / float(creak.dur)
	if randf() < delta * (4.0 + 14.0 * k):
		var x := randf_range(float(creak.a), float(creak.b) + 1.0)
		_dust.append({"p": Vector2(x * TS, float(creak.y) * TS + 1.0), "v": Vector2(randf_range(-3, 3), randf_range(10, 25)), "t": 0.0, "life": randf_range(0.8, 1.6)})
	if fmod(t, 1.6 - k) < delta:
		sfx("crunch", 0.5 + k * 0.2, -10.0 + k * 6.0)
		if k > 0.6:
			shake(0.15)

func _tick_particles(delta: float) -> void:
	for d: Dictionary in _dust:
		d.t = float(d.t) + delta
		d.v = Vector2(d.v) + Vector2(0, 40) * delta
		d.p = Vector2(d.p) + Vector2(d.v) * delta
	_dust = _dust.filter(func(d: Dictionary) -> bool: return float(d.t) < float(d.get("life", 1.2)))
	for d: Dictionary in _debris:
		d.t = float(d.t) + delta
		d.v = Vector2(d.v) + Vector2(0, 260) * delta
		d.p = Vector2(d.p) + Vector2(d.v) * delta
	_debris = _debris.filter(func(d: Dictionary) -> bool: return float(d.t) < 0.7)

func _draw() -> void:
	if world == null:
		return
	drop_dead(_knocked)
	var vr := view_rect()
	var lvl := Game.level("shoring")
	# shoring braces: timber brackets on every roof longer than the bare-rock safe span
	if lvl > 0 and front_in_band(30):
		_draw_shoring(vr)
	for p: Dictionary in props.values():
		var top := Vector2((float(p.x) + 0.5) * TS, float(p.top) * TS)
		var bot := Vector2((float(p.x) + 0.5) * TS, (float(p.bot) + 1.0) * TS)
		if not vr.has_point(top) and not vr.has_point(bot):
			continue
		_draw_prop(top, bot)
	if not creak.is_empty():
		var k := clampf((t - float(creak.t0)) / float(creak.dur), 0.0, 1.0)
		var y := float(creak.y) * TS
		var x0 := float(creak.a) * TS
		var x1 := (float(creak.b) + 1.0) * TS
		var red := Color(1.0, 0.35 + 0.3 * (1.0 - k), 0.3, 0.7 + 0.3 * sin(t * 12.0))
		# cracks spreading through the roof
		var rng := RandomNumberGenerator.new()
		rng.seed = int(creak.a) * 977 + int(creak.y)
		var n := int(4 + 10 * k)
		for i in n:
			var cx := rng.randf_range(x0, x1)
			var p0 := Vector2(cx, y)
			var p1 := p0 + Vector2(rng.randf_range(-8, 8), -rng.randf_range(4, 14) * (0.4 + k))
			var p2 := p1 + Vector2(rng.randf_range(-6, 6), -rng.randf_range(2, 8))
			draw_polyline(PackedVector2Array([p0, p1, p2]), Color(0.08, 0.04, 0.1, 0.9), 1.6)
			draw_line(p0, p1, Color(red, 0.5), 0.8)
		# the span line with its width
		var dash := 6.0
		var xx := x0
		while xx < x1:
			draw_line(Vector2(xx, y + 1.5), Vector2(minf(xx + dash * 0.6, x1), y + 1.5), red, 2.0)
			xx += dash
		draw_line(Vector2(x0, y - 3), Vector2(x0, y + 6), red, 2.0)
		draw_line(Vector2(x1, y - 3), Vector2(x1, y + 6), red, 2.0)
		var w := int(creak.b) - int(creak.a) + 1
		var lab := "%d wide / safe %d" % [w, safe_span()]
		var lw := ThemeDB.fallback_font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var mid := Vector2(x1 + lw * 0.5 + 10.0, y + 4)
		draw_rect(Rect2(mid - Vector2(lw * 0.5 + 4, 8), Vector2(lw + 8, 15)), Color(0.12, 0.03, 0.03, 0.85))
		text_at(lab, mid, Color(1, 0.85, 0.8), 9)
		# where a prop would go: a ghost pillar under the middle
		var sc := suggest_cell()
		var r := _prop_rows(sc)
		if r.x >= 0:
			var gt := Vector2((sc.x + 0.5) * TS, r.x * TS)
			var gb := Vector2((sc.x + 0.5) * TS, (r.y + 1) * TS)
			draw_line(gt, gb, Color(0.95, 0.85, 0.5, 0.25 + 0.2 * sin(t * 6.0)), 5.0)
			text_at("prop?", gb + Vector2(0, 8), Color(0.95, 0.85, 0.5, 0.8), 8)
		warn_pin(Vector2((x0 + x1) * 0.5, y - 6), Color("ff8a6a"), "%ds" % ceili(float(creak.t0) + float(creak.dur) - t), k)
	if t - _beam_t < 1.2:   # the Digger's look at the rock
		var a := 1.0 - (t - _beam_t) / 1.2
		var n := int(_beam_from.distance_to(_beam_to) / 7.0)
		for i in n:
			draw_circle(_beam_from.lerp(_beam_to, float(i) / maxf(1.0, n)), 1.6, Color(1.0, 0.75, 0.3, a))
		text_at("!", _beam_from + Vector2(0, -14), Color(1.0, 0.75, 0.3, a), 12)
	for d: Dictionary in _dust:
		draw_circle(d.p, 1.3, Color(0.85, 0.82, 0.95, 0.7 * (1.0 - float(d.t) / float(d.get("life", 1.2)))))
	for d: Dictionary in _debris:
		draw_rect(Rect2(Vector2(d.p) - Vector2(4, 4), Vector2(8, 8)), Color(0.5, 0.46, 0.66))
		draw_rect(Rect2(Vector2(d.p) - Vector2(4, 4), Vector2(8, 8)), Color(0.15, 0.1, 0.2), false, 1.0)
	for c4: Vector2i in rubble:
		var rp := Vector2(c4) * TS
		if not vr.has_point(rp):
			continue
		var rr := RandomNumberGenerator.new()
		rr.seed = c4.x * 7919 + c4.y
		for i in 3:
			var q := rp + Vector2(rr.randf_range(1, 8), rr.randf_range(1, 8))
			draw_rect(Rect2(q, Vector2(4, 3)), Color(0.75, 0.7, 0.9, 0.55))
		draw_rect(Rect2(rp + Vector2(0.5, 0.5), Vector2(TS - 1, TS - 1)), Color(0.85, 0.75, 1.0, 0.35), false, 1.0)
	for ant: Ant in _knocked:
		if is_instance_valid(ant):
			_draw_stars(ant.position + Vector2(0, -12))
	draw_fx()

func _draw_prop(top: Vector2, bot: Vector2) -> void:
	var w := 4.0
	draw_line(top, bot, Color(0.18, 0.11, 0.06), w + 2.0)
	draw_line(top, bot, Color("c89a5a"), w)
	draw_line(top + Vector2(-1, 0), bot + Vector2(-1, 0), Color("e8c890"), 1.0)
	# head plate and foot plate, a crystal wedge in the head
	draw_rect(Rect2(top + Vector2(-7, 0), Vector2(14, 3)), Color("8a6a3a"))
	draw_rect(Rect2(bot + Vector2(-7, -3), Vector2(14, 3)), Color("8a6a3a"))
	draw_colored_polygon(PackedVector2Array([top + Vector2(-3, 3), top + Vector2(3, 3), top + Vector2(0, 8)]), Color("c8b8ff"))

func _draw_shoring(vr: Rect2) -> void:
	var f := front()
	var y0 := maxi(top_row, f.y - 40)
	var y1 := mini(bot_row, f.y + 10)
	var base: int = SAFE[0]
	for y in range(y0, y1 + 1):
		var x := 1
		while x < world.width - 1:
			if not _roof_cell(Vector2i(x, y)):
				x += 1
				continue
			var a := x
			while x < world.width - 1 and _roof_cell(Vector2i(x, y)):
				x += 1
			var b := x - 1
			if b - a + 1 > base:
				var yy := float(y) * TS
				if yy < vr.position.y or yy > vr.end.y:
					continue
				# a timber beam along the roof with brackets every few tiles
				draw_line(Vector2(a * TS + 2, yy + 1.5), Vector2((b + 1) * TS - 2, yy + 1.5), Color("a07a44"), 3.0)
				var bx := a
				while bx <= b:
					var px := (bx + 0.5) * TS
					draw_line(Vector2(px - 4, yy + 1.5), Vector2(px, yy + 6), Color("8a6a3a"), 1.6)
					draw_line(Vector2(px + 4, yy + 1.5), Vector2(px, yy + 6), Color("8a6a3a"), 1.6)
					bx += 3

func _draw_stars(p: Vector2) -> void:
	for i in 3:
		var ang := t * 4.0 + i * TAU / 3.0
		var q := p + Vector2(cos(ang) * 7.0, sin(ang) * 2.5)
		draw_circle(q, 1.8, Color("fff2a0"))

# ------------------------------------------------------------------ pacing bot

## A sensible player: buy Shoring when it is on sale and cheap enough, prop a creaking roof.
func bot_act(_bot: Node) -> String:
	if not front_in_band(30):
		return ""
	if not creak.is_empty():
		var c := suggest_cell()
		if c.x >= 0 and Game.can_afford(PROP_COST) and prop_why(c) == "" and build_now("prop", c) == "":
			return "propped a creaking roof"
	return ""
