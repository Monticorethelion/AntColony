class_name DigStrike
extends Node2D
## The player's own mandible: TAP the dig face to STRIKE the tile under your finger.
## A strike lands at once (no waiting for an ant): the jaws snap shut on the tile, it cracks, chips and
## clods fly, the camera thuds and freezes for a beat - all scaled by the tile's hardness. Soft loam
## bursts in one strike; clay takes two; slate four; granite eight. Strikes cost energy (pips that
## refill), and a second strike landed on the beat (when the shrinking ring meets the tile) is a
## PERFECT: double damage. So it's timing, not spamming. A tile beyond the mandibles' tier rings off
## with a clank and a padlock: the gate is felt in your own hand.
##
## HOLD a finger on the face and the jaws keep biting on their own (a steady, slower rhythm that goes on
## straight through each broken tile in the same direction, like a drill); tapping on the beat is faster.
## Soft earth is cheap (half a pip) and a strike's spare force carries on into the next tile, so loam
## flies; hard layers cost full pips and several bites.
##
## Only tiles on a tunnel the colony can walk to can be struck (no digging from inside the rock).
## Input: grabs a touch that lands on a strikeable face in _input (before the scene's tools see it).
## If that finger then drags (or a second finger lands), the gesture is handed back to the tools
## untouched by re-injecting it, so marking strokes and panning still work from the face.

signal struck(cell: Vector2i, broke: bool, perfect: bool)
signal bounced(cell: Vector2i)          ## the jaws rang off a tile beyond the mandibles' tier

const MAX_ENERGY := 8
const REGEN := 0.7            ## seconds per pip
const SOFT_HP := 1.5          ## tiles this soft (loam, fungus) cost half a pip
const SOFT_COST := 0.5
const CARRY := 0.75           ## share of a strike's spare force that carries into the next tile
const CARRY_TILES := 2        ## ...for at most this many tiles
const HOLD_EVERY := 0.7       ## a held finger bites this often (slower than the PERFECT beat)
const STRIKE_DMG := 1.5       ## damage per strike at dig_power 1 (soil 1 hp, clay 2.5, rock 6, granite 12)
const COOLDOWN := 0.12
const BEAT := 0.5             ## seconds from one strike to the sweet spot of the next
const SWEET := 0.12           ## +- window around BEAT that counts as PERFECT
const SNAP_PX := 36.0         ## screen px: a tap this close to a strikeable tile hits it
const TAP_SLOP := 18.0
const TOP_ROWS := 3           ## the nest mouth rows are never struck (the seal must keep fitting)

var world: WorldData
var fx: DigFx
var allow := Callable()        ## () -> bool: strikes allowed right now (tool, menus)
var screen_ok := Callable()    ## (screen pos) -> bool: the point is over the world, not the UI
var sealed := Callable()       ## (cell) -> bool: an open cell that is not a tunnel yet (sealed cave)
var on_strike := Callable()    ## (cell) -> void: e.g. mark the tile so the diggers follow up
var on_break := Callable()     ## (cell, dir into the rock) -> void: a tile the jaws broke (e.g. widen it)
var suggest := Callable()      ## () -> Vector2i: a face for the "TAP TO BITE" hint before anything is bitten
var hold_enabled := true       ## a held finger keeps biting
## A held drill boring sideways turns DOWN once it is through the tile under the finger, whenever the
## floor below can be bitten (depth is the goal; a finger held further along still bores sideways).
var prefer_down := true
var broken := 0                ## tiles broken by the jaws so far
var energy := float(MAX_ENERGY)
var strikes := 0               ## strikes landed so far (the "TAP!" hint retires once learned)
var hint_enabled := true
var hint_top := 200.0          ## the hint only points at faces between these screen rows
var hint_bottom := 980.0
## Screen rect a held drill keeps biting inside (empty: anywhere). The view does not move under a held
## finger, so a bore that runs out of view pauses there: lift, the camera follows, hold again.
var hold_rect := Rect2()
var _hold_edge := false        ## the held drill reached the edge of the view this hold (told once)

var _ui: CanvasLayer
var _ctl: Control
var _font: Font
var _time := 0.0
var _last_strike := -10.0
var _beat_t := -10.0           ## time of the last landed strike (the PERFECT ring runs from it)
var _beat_cell := Vector2i(-1, -1)
var _snaps: Array[Dictionary] = []     ## jaw snaps (world space)
var _cracks := {}              ## cell -> {"lines": Array[PackedVector2Array], "t": time}
var _bars := {}                ## cell -> time: hp bar shown over a hard tile after a strike
var _texts: Array[Dictionary] = []     ## screen-space pops ("PERFECT!", "TOO HARD")
var _pips_t := -10.0
var _pips_world := Vector2.ZERO
var _pips_flash := -10.0       ## out of energy: the pips blink red
var _recent := {}              ## cell -> time it was last bitten by anyone
var _hint_cell := Vector2i(-1, -1)
var _hint_scan := 0.0
var _idle_t := 0.0
var _own := -1                 ## touch index this node has taken
var _own_start := Vector2.ZERO
var _skip := 0                 ## re-injected presses to let through untouched
var _own_pos := Vector2.ZERO   ## where the owned finger is now
var _hold_cell := Vector2i(-1, -1)   ## the tile a held finger is working
var _hold_dir := Vector2i.ZERO       ## ...and the direction it bores in (into the rock)
var _hold_dead := false        ## the held bite rang off a gate: stop until the finger lifts
var _rng := RandomNumberGenerator.new()

func setup(wd: WorldData, dig_fx: DigFx) -> void:
	world = wd
	fx = dig_fx
	z_index = 3
	_rng.seed = 77
	_font = ThemeDB.fallback_font
	_ui = CanvasLayer.new()
	_ui.layer = 8
	add_child(_ui)
	_ctl = Control.new()
	_ctl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctl.draw.connect(_draw_ui)
	_ui.add_child(_ctl)
	wd.tile_damaged.connect(func(c: Vector2i, _f: float) -> void: _recent[c] = _time)
	wd.tile_changed.connect(func(c: Vector2i) -> void:
		_cracks.erase(c)
		_bars.erase(c)
		_recent.erase(c))

# ------------------------------------------------------------------ input

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			if _skip > 0:
				_skip -= 1
				return
			if _own >= 0:
				# a second finger: give the first one back to the tools, then let this one follow it
				_handoff(_own_start, e)
				return
			if not _can_take(e.position):
				return
			var c := pick(e.position)
			if c.x < 0:
				return
			_own = e.index
			_own_start = e.position
			_own_pos = e.position
			_hold_dead = false
			_hold_edge = false
			_hold_cell = c
			_hold_dir = Vector2i.ZERO
			get_viewport().set_input_as_handled()
			strike(c)
		elif e.index == _own:
			_own = -1
			get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == _own:
		get_viewport().set_input_as_handled()
		_own_pos = e.position
		if e.position.distance_to(_own_start) > TAP_SLOP:
			_handoff(e.position, null)

## Re-inject the owned touch as if the tools had seen it all along (press at its start, then a drag to
## where it is now), plus an optional extra event that must come after it.
func _handoff(now: Vector2, extra: InputEvent) -> void:
	var idx := _own
	_own = -1
	var p := InputEventScreenTouch.new()
	p.index = idx
	p.position = _own_start
	p.pressed = true
	_skip += 1
	Input.parse_input_event(p)
	if now.distance_to(_own_start) > 0.5:
		var d := InputEventScreenDrag.new()
		d.index = idx
		d.position = now
		d.relative = now - _own_start
		Input.parse_input_event(d)
	if extra != null:
		get_viewport().set_input_as_handled()
		_skip += 1
		Input.parse_input_event(extra)

func _can_take(p: Vector2) -> bool:
	if world == null or Economy.is_staging():
		return false
	if allow.is_valid() and not allow.call():
		return false
	if screen_ok.is_valid() and not screen_ok.call(p):
		return false
	return true

# ------------------------------------------------------------------ targeting

## The strikeable tile under (or right next to) a screen point, or (-1, -1).
func pick(sp: Vector2) -> Vector2i:
	var xf := get_viewport().get_canvas_transform()
	var wp := xf.affine_inverse() * sp
	var c0 := WorldData.pos_to_cell(wp)
	var zoom := xf.get_scale().x
	var cands: Array = []
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := c0 + Vector2i(dx, dy)
			if not _face_ok(c):
				continue
			var r := Rect2(Vector2(c) * Tiles.TILE_SIZE, Vector2.ONE * Tiles.TILE_SIZE)
			var q := Vector2(clampf(wp.x, r.position.x, r.end.x), clampf(wp.y, r.position.y, r.end.y))
			var d := q.distance_to(wp) * zoom
			if d > SNAP_PX:
				continue
			# prefer a tile already being worked (marked / cracked) and one the jaws can bite
			if world.has_flag(c, WorldData.FLAG_DESIGNATED) or world.damage[world.idx(c)] > 0.0:
				d -= 8.0
			if Tiles.tier(world.get_tile(c)) > Game.dig_tier:
				d += 10.0
			elif prefer_down and _tunnel(c + Vector2i.UP):
				d -= 6.0   # a floor under the finger beats the wall beside it: the drill goes down
			cands.append([d, c])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in cands:
		var c: Vector2i = k[1]
		if _reachable_face(c) != Vector2i(-99, -99):
			return c
	return Vector2i(-1, -1)

## A tile the jaws can bite right now (within the tier, on a tunnel the colony can walk to).
func can_strike(c: Vector2i) -> bool:
	return _face_ok(c) and Tiles.tier(world.get_tile(c)) <= Game.dig_tier and _reachable_face(c) != Vector2i(-99, -99)

## Cheap test: a solid, struck-able tile with an open tunnel cell beside it.
func _face_ok(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.y < world.surface_y + TOP_ROWS:
		return false
	var t := world.get_tile(c)
	if t == Tiles.AIR or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.hp(t) == INF:
		return false
	if world.has_flag(c, WorldData.FLAG_STRUCTURE) or Economy.is_hidden(c):
		return false
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if _tunnel(c + d):
			return true
	return false

func _tunnel(n: Vector2i) -> bool:
	if not world.is_open(n) or n.y < world.surface_y:
		return false
	return not (sealed.is_valid() and sealed.call(n))

## Direction (tile -> open side) of a tunnel cell beside `c` that the colony can walk to, or
## (-99, -99) if none is reachable.
func _reachable_face(c: Vector2i) -> Vector2i:
	var origin := _origin()
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var n: Vector2i = c + d
		if not _tunnel(n):
			continue
		if Game.nav == null or origin.x < 0:
			return d
		var stand := n if Game.nav.is_walkable(n) else Game.nav.stand_cell_for(c, n)
		if stand.x >= 0 and not Game.nav.find_path(origin, stand).is_empty():
			return d
	return Vector2i(-99, -99)

func _origin() -> Vector2i:
	if Game.nav == null:
		return Vector2i(-1, -1)
	var n := Game.nest_cell
	for r in 5:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if Game.nav.is_walkable(n + Vector2i(dx, dy)):
					return n + Vector2i(dx, dy)
	return Vector2i(-1, -1)

# ------------------------------------------------------------------ the strike

## Strike a tile now (also used by scripted play). Returns true if it broke.
func strike(c: Vector2i) -> bool:
	if _time - _last_strike < COOLDOWN:
		return false
	var dir := _reachable_face(c)
	if dir == Vector2i(-99, -99):
		return false
	var face := Vector2(dir)
	var t := world.get_tile(c)
	var hp := Tiles.hp(t)
	var center := WorldData.cell_to_pos(c)
	_last_strike = _time
	_idle_t = 0.0
	_pips_world = center
	if Tiles.tier(t) > Game.dig_tier:
		# the jaws bounce off: clank, sparks, padlock (DigFx) and a recoil - no energy spent
		DigFx.reject(c)
		_snaps.append({"p": center, "face": face, "t": 0.0, "hard": 1.0, "bounce": true})
		fx.punch(0.32, face * 5.0)
		fx.sfx.play("clink", 0.8, 0.0)
		_pop_text(center, "TOO HARD", UiColors.ALARM)
		_hold_dead = true
		bounced.emit(c)
		return false
	var cost := SOFT_COST if hp <= SOFT_HP else 1.0
	if energy < cost:
		_pips_flash = _time
		_pips_t = _time
		if _own >= 0 and _hold_dir != Vector2i.ZERO:
			_last_strike = _time - HOLD_EVERY + 0.1   # a held finger just waits for its breath, quietly
			return false
		fx.sfx.play("puff", 1.0, -4.0)
		_pop_text(center, "CATCH YOUR BREATH", UiColors.CREAM)
		return false
	energy -= cost
	_pips_t = _time
	var perfect := strikes > 0 and absf((_time - _beat_t) - BEAT) <= SWEET
	strikes += 1
	var hard := clampf((hp - 1.0) / 8.0, 0.0, 1.0)
	var dmg := STRIKE_DMG * (0.7 + 0.3 * Game.dig_power) * (2.0 if perfect else 1.0)
	var i := world.idx(c)
	var left := maxf(hp - world.damage[i], 0.0)
	var broke := dmg >= left - 0.001
	# the snap and impact go first, so the break pop (DigFx._on_dug) lands on top of them
	_snaps.append({"p": center, "face": face, "t": 0.0, "hard": hard, "bounce": false})
	fx.strike_fx(c, t, face, perfect)
	fx.sfx.play("strike", lerpf(1.2, 0.72, hard) * (1.12 if perfect else 1.0), 2.0)
	fx.hitstop = maxf(fx.hitstop, 0.035 + hard * 0.07 + (0.03 if perfect else 0.0))
	fx.punch(0.2 + hard * 0.3, -face * (3.0 + hard * 4.0))
	if not broke:
		_add_cracks(c, face)
		_bars[c] = _time
	world.apply_dig(c, dmg if not broke else left + 0.01, Game.dig_tier)
	var into := -dir   # the way the jaws bore (into the rock)
	if broke:
		if hp >= 2.5:
			fx.sfx.play("boom", lerpf(1.15, 0.8, hard), -1.0)
		fx.punch(0.3 + hard * 0.35, Vector2(0, 3.0 + hard * 4.0))
		fx.burst_tile(t, c, 1.5)
		broken += 1
		if on_break.is_valid():
			on_break.call(c, into)
		_carry(c, into, (dmg - left) * CARRY)
	elif on_strike.is_valid():
		on_strike.call(c)
	_hold_cell = c
	_hold_dir = into
	if perfect:
		_pop_text(center, "PERFECT!", UiColors.HONEY)
	_beat_t = _time
	_beat_cell = c
	struck.emit(c, broke, perfect)
	return broke

## A strike's spare force runs on into the next tiles the same way (soft earth bursts two or three at a
## time on a PERFECT); it stops at anything the mandibles can't bite.
func _carry(from: Vector2i, into: Vector2i, force: float) -> void:
	var c := from
	for k in CARRY_TILES:
		c += into
		if force < 0.2 or not _face_ok(c) or sealed.is_valid() and sealed.call(c):
			return
		var t := world.get_tile(c)
		if Tiles.tier(t) > Game.dig_tier:
			return
		var i := world.idx(c)
		var left := maxf(Tiles.hp(t) - world.damage[i], 0.0)
		if force < left - 0.001:
			world.apply_dig(c, force, Game.dig_tier)
			_add_cracks(c, Vector2(-into))
			return
		world.apply_dig(c, left + 0.01, Game.dig_tier)
		fx.burst_tile(t, c, 1.0)
		broken += 1
		if on_break.is_valid():
			on_break.call(c, into)
		force = (force - left) * CARRY

## A held finger: bite the same tile again, or bore on into the next one the same way; fall back to
## whatever face is under the finger.
func _tick_hold() -> void:
	if _own < 0 or not hold_enabled or _hold_dead or _time - _last_strike < HOLD_EVERY:
		return
	if not _can_take(_own_pos):
		return
	var c := Vector2i(-1, -1)
	if _hold_cell.x >= 0 and world.is_solid(_hold_cell) and _face_ok(_hold_cell):
		c = _hold_cell
	elif _hold_dir != Vector2i.ZERO and prefer_down and _hold_dir.y == 0 and _turn_down_ok():
		c = _hold_cell + Vector2i.DOWN
		_hold_dir = Vector2i.DOWN
	elif _hold_dir != Vector2i.ZERO:
		var n := _hold_cell + _hold_dir
		while world.in_bounds(n) and world.is_open(n) and n.distance_to(_hold_cell) < 4.0:
			n += _hold_dir   # a carried break may have opened the next tiles already
		if _face_ok(n):
			c = n
	if c.x < 0:
		c = pick(_own_pos)
	if c.x < 0:
		return
	if hold_rect.size.x > 0.0 and not hold_rect.has_point(get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)):
		if not _hold_edge:
			_hold_edge = true
			_pop_text(get_viewport().get_canvas_transform().affine_inverse() * (_own_pos + Vector2(0, -40)), "LIFT TO FOLLOW", UiColors.SHINE)
		return
	strike(c)

## The sideways drill is at (or past) the finger and the floor under the opened tile can be bitten.
func _turn_down_ok() -> bool:
	if _hold_cell.x < 0 or not world.is_open(_hold_cell):
		return false
	var fc := WorldData.pos_to_cell(get_viewport().get_canvas_transform().affine_inverse() * _own_pos)
	if (fc.x - _hold_cell.x) * _hold_dir.x > 0:
		return false   # the finger is further along: keep boring toward it
	var below := _hold_cell + Vector2i.DOWN
	if not _face_ok(below) or Tiles.tier(world.get_tile(below)) > Game.dig_tier:
		return false
	return not (sealed.is_valid() and sealed.call(below))

## Jagged crack lines spreading from the struck face into the tile (and a little past it); each
## strike adds more, so a hard tile visibly splits apart before it goes.
func _add_cracks(c: Vector2i, face: Vector2) -> void:
	var e: Dictionary = _cracks.get(c, {"lines": [], "t": 0.0})
	e.t = _time
	var ts := float(Tiles.TILE_SIZE)
	var center := WorldData.cell_to_pos(c)
	var hit := center + face * ts * 0.5
	var n := 3 if (e.lines as Array).is_empty() else 2
	for k in n:
		var ang := (-face).angle() + _rng.randf_range(-1.1, 1.1)
		var pts := PackedVector2Array([hit])
		var p := hit
		var steps := _rng.randi_range(3, 5)
		for s in steps:
			ang += _rng.randf_range(-0.6, 0.6)
			p += Vector2.from_angle(ang) * _rng.randf_range(2.2, 3.6)
			p.x = clampf(p.x, center.x - ts * 0.62, center.x + ts * 0.62)
			p.y = clampf(p.y, center.y - ts * 0.62, center.y + ts * 0.62)
			pts.append(p)
		(e.lines as Array).append(pts)
	_cracks[c] = e

func _pop_text(world_pos: Vector2, text: String, col: Color) -> void:
	for k in range(_texts.size() - 1, -1, -1):
		if _texts[k].text == text:
			_texts.remove_at(k)   # one live copy: a repeat re-pops it at the new spot
	_texts.append({"w": world_pos, "text": text, "col": col, "t": 0.0})

# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	_time += delta
	_idle_t += delta
	energy = minf(energy + delta / REGEN, float(MAX_ENERGY))
	_tick_hold()
	for k in range(_snaps.size() - 1, -1, -1):
		_snaps[k].t += delta
		if _snaps[k].t > 0.3:
			_snaps.remove_at(k)
	for k in range(_texts.size() - 1, -1, -1):
		_texts[k].t += delta
		if _texts[k].t > 1.0:
			_texts.remove_at(k)
	for c in _cracks.keys():
		if _time - float(_cracks[c].t) > 6.0:
			_cracks.erase(c)
	_hint_scan -= delta
	if _hint_scan <= 0.0:
		_hint_scan = 0.4
		_hint_cell = _find_hint()
	queue_redraw()
	_ctl.queue_redraw()

## A live dig face on screen to point the "TAP!" hint at (most recently bitten), or (-1, -1).
func _find_hint() -> Vector2i:
	if not hint_enabled or strikes >= 4 or world == null:
		return Vector2i(-1, -1)
	if allow.is_valid() and not allow.call():
		return Vector2i(-1, -1)
	var xf := get_viewport().get_canvas_transform()
	var best := Vector2i(-1, -1)
	var bt := -1.0
	var first := Vector2i(-1, -1)
	if strikes == 0 and suggest.is_valid():   # before the first bite: the shaft's floor, wherever the ants are chewing
		first = suggest.call()
	for c: Vector2i in (_recent if first.x < 0 else {}):
		var tm: float = _recent[c]
		if _time - tm > 1.5 or tm <= bt or not _face_ok(c) or Tiles.tier(world.get_tile(c)) > Game.dig_tier:
			continue
		var sp := xf * WorldData.cell_to_pos(c)
		if sp.y < hint_top or sp.y > hint_bottom or sp.x < 60 or sp.x > get_viewport_rect().size.x - 120.0:
			continue
		best = c
		bt = tm
	if first.x >= 0:
		best = first
		if not _face_ok(best):
			return Vector2i(-1, -1)
		var sp2 := xf * WorldData.cell_to_pos(best)
		if sp2.y < hint_top or sp2.y > hint_bottom:
			return Vector2i(-1, -1)
	if best.x >= 0 and _reachable_face(best) == Vector2i(-99, -99):
		return Vector2i(-1, -1)
	return best

# ------------------------------------------------------------------ drawing (world)

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c: Vector2i in _cracks:
		if not world.is_solid(c):
			continue
		var e: Dictionary = _cracks[c]
		var a := clampf((6.0 - (_time - float(e.t))) / 1.0, 0.0, 1.0)
		for pts: PackedVector2Array in e.lines:
			draw_polyline(pts, Color(UiColors.EDGE, 0.95 * a), 1.3)
			var lit := PackedVector2Array()
			for p in pts:
				lit.append(p + Vector2(0.5, 0.5))
			draw_polyline(lit, Color(UiColors.SHINE, 0.35 * a), 0.5)
	# the beat ring: shrinks onto the last struck tile and meets it at the PERFECT moment
	var bt := _time - _beat_t
	if _beat_cell.x >= 0 and bt < BEAT + SWEET and world.is_solid(_beat_cell):
		var k := clampf(bt / BEAT, 0.0, 1.0)
		var r := lerpf(ts * 2.2, ts * 0.62, k)
		var in_win := absf(bt - BEAT) <= SWEET
		var col := Color(UiColors.HONEY, 0.95) if in_win else Color(UiColors.TEXT, 0.25 + 0.45 * k)
		draw_arc(WorldData.cell_to_pos(_beat_cell), r, 0, TAU, 28, col, 1.6 if in_win else 1.0)
	for s in _snaps:
		_draw_snap(s)

## Two curved jaws sweep in from the open side and snap shut on the tile (or bounce off it).
func _draw_snap(s: Dictionary) -> void:
	var t: float = s.t
	var ts := float(Tiles.TILE_SIZE)
	var face: Vector2 = s.face
	var side := face.orthogonal()
	var p: Vector2 = s.p + face * ts * 0.55
	var close := minf(t / 0.06, 1.0)
	close = 1.0 - pow(1.0 - close, 3.0)
	var bounce: bool = s.bounce
	var a := clampf((0.3 - t) / 0.18, 0.0, 1.0)
	var back := face * (ts * 0.9 + (sin(minf(t / 0.12, 1.0) * PI) * 4.0 if bounce else 0.0))
	var root := p + back
	var col := Color(UiColors.INK, 0.95 * a)
	var rim := Color(UiColors.HONEY, 0.8 * a) if not bounce else Color(UiColors.ALARM, 0.9 * a)
	for sg: float in [-1.0, 1.0]:
		var spread := lerpf(1.25, 0.22, close) * sg
		var base: Vector2 = root + side * sg * ts * 0.45
		var tip: Vector2 = p - face * ts * (0.1 + 0.25 * close) + side * spread * ts * 0.55
		var mid: Vector2 = (base + tip) * 0.5 + side * sg * ts * 0.35
		var pts := PackedVector2Array()
		for i in 7:
			var u := float(i) / 6.0
			pts.append(base.lerp(mid, u).lerp(mid.lerp(tip, u), u))
		draw_polyline(pts, col, 4.6, true)
		draw_polyline(pts, rim, 1.4, true)
	if close >= 1.0 and t < 0.12:
		var f := 1.0 - (t - 0.06) / 0.06
		draw_circle(p - face * 2.0, 5.0 + 9.0 * (1.0 - f), Color(UiColors.TEXT, 0.75 * f))
		for k in 6:   # impact star
			var dir := Vector2.from_angle(TAU * k / 6.0 + 0.3)
			draw_line(p - face * 2.0 + dir * 4.0, p - face * 2.0 + dir * (10.0 + 8.0 * (1.0 - f)), Color(UiColors.SHINE, 0.9 * f), 1.4)

# ------------------------------------------------------------------ drawing (screen)

func _draw_ui() -> void:
	if fx != null and fx.quiet > 0.0:
		return   # a bigger moment (breakthrough caption) owns the screen
	var c := _ctl
	var xf := get_viewport().get_canvas_transform()
	var zoom := xf.get_scale().x
	# hit points left on a hard tile that was just struck
	for cell: Vector2i in _bars:
		var age := _time - float(_bars[cell])
		if age > 1.4 or not world.is_solid(cell):
			continue
		var t := world.get_tile(cell)
		var hp := Tiles.hp(t)
		if hp < 2.4:
			continue
		var frac := clampf(1.0 - world.damage[world.idx(cell)] / hp, 0.0, 1.0)
		var a := clampf((1.4 - age) / 0.3, 0.0, 1.0)
		var sp := xf * (WorldData.cell_to_pos(cell) - Vector2(0, Tiles.TILE_SIZE * 0.5)) - Vector2(0, 14)
		var segs := int(ceil(hp / (STRIKE_DMG * (0.7 + 0.3 * Game.dig_power))))
		var w := minf(18.0 * segs, 120.0)
		var r := Rect2(sp.x - w * 0.5, sp.y - 6, w, 10)
		c.draw_rect(r.grow(2), Color(UiColors.EDGE, 0.85 * a))
		c.draw_rect(Rect2(r.position, Vector2(w * frac, r.size.y)), Color(UiColors.AMBER, a))
		for k in range(1, segs):
			var x := r.position.x + w * k / segs
			c.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(UiColors.EDGE, a), 2.0)
	# energy pips over the last strike (or while refilling)
	var show := _time - _pips_t < 1.8 or (energy < MAX_ENERGY - 0.01 and _time - _pips_t < 6.0)
	var words := not _texts.is_empty()   # ("TOO HARD", "PERFECT!" ... has the spot to itself)
	if show and not words and strikes + int(_time - _pips_flash < 1.0) > 0:
		var a2 := clampf((6.0 - (_time - _pips_t)) / 0.5, 0.0, 1.0)
		var sp := xf * _pips_world + Vector2(0, -Tiles.TILE_SIZE * zoom * 0.5 - 44)
		var va := WorldLabels.area()
		sp.x = clampf(sp.x, va.position.x + 104.0, va.end.x - 104.0)
		sp.y = clampf(sp.y, va.position.y + 48.0, va.end.y - 20.0)
		WorldLabels.reserve(Rect2(sp.x - 90.0, sp.y - 46.0, 180.0, 62.0))
		var red := _time - _pips_flash < 0.8 and GameSettings.beat(_time * 8.0) <= 0.5
		var gap := 26.0
		var x0 := sp.x - gap * (MAX_ENERGY - 1) * 0.5
		c.draw_rect(Rect2(x0 - 20, sp.y - 15, gap * (MAX_ENERGY - 1) + 40, 30), Color(UiColors.EDGE, 0.6 * a2))
		if strikes < 25:   # (what the dots are, while they are new)
			EconDraw.text_c(c, Vector2(sp.x, sp.y - 30), "Bite strength", UiType.BODY, Color(UiColors.TEXT, a2), 4)
		for k in MAX_ENERGY:
			var p := Vector2(x0 + gap * k, sp.y)
			var fill := clampf(energy - k, 0.0, 1.0)
			c.draw_circle(p, 9.0, Color(UiColors.RAISED, 0.9 * a2))
			if fill >= 1.0:
				c.draw_circle(p, 7.5, Color(UiColors.GOLD, a2))
				c.draw_circle(p + Vector2(-2, -2), 2.5, Color(UiColors.TEXT, a2))
			elif fill > 0.0:
				c.draw_arc(p, 5.0, -PI * 0.5, -PI * 0.5 + TAU * fill, 16, Color(UiColors.GOLD, 0.7 * a2), 3.0)
			c.draw_arc(p, 9.0, 0, TAU, 18, Color(UiColors.ALARM, a2) if red else Color(UiColors.HONEY, 0.5 * a2), 2.0)
	# pop texts
	for x in _texts:
		if WorldLabels.modal():
			break
		var t2: float = x.t
		var a3 := 1.0 - maxf(t2 - 0.6, 0.0) / 0.4
		var sp2: Vector2 = xf * (x.w as Vector2) + Vector2(0, -Tiles.TILE_SIZE * zoom - 30.0 - 30.0 * minf(t2 * 3.0, 1.0))
		var sc := 1.0 + 0.5 * exp(-t2 * 12.0)
		var fs := int(UiType.LABEL * sc)
		var tw := _font.get_string_size(x.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		sp2.x = clampf(sp2.x, tw * 0.5 + 12, get_viewport_rect().size.x - 80.0 - tw * 0.5)
		var col: Color = x.col
		WorldLabels.reserve(Rect2(sp2.x - tw * 0.5 - 6.0, sp2.y - 32.0, tw + 12.0, 44.0))
		c.draw_string_outline(_font, sp2 - Vector2(tw * 0.5, 0), x.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(UiColors.EDGE, a3))
		c.draw_string(_font, sp2 - Vector2(tw * 0.5, 0), x.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, a3))
	# first-time hint: a pulsing finger ring on the live dig face
	if _hint_cell.x >= 0 and strikes < 4 and not show and (allow.is_null() or allow.call()):
		var hp2 := xf * WorldData.cell_to_pos(_hint_cell)
		var k2 := GameSettings.beat(_time * 1.4)
		c.draw_arc(hp2, 22.0 + 26.0 * k2, 0, TAU, 32, Color(UiColors.HONEY, 0.9 * (1.0 - k2)), 4.0)
		c.draw_arc(hp2, 22.0, 0, TAU, 32, Color(UiColors.HONEY, 0.9), 3.0)
		var lbl := "TAP TO BITE!"
		var fs2 := UiType.LABEL
		var tw2 := _font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		var lp := Vector2(clampf(hp2.x - tw2 * 0.5, 12.0, get_viewport_rect().size.x - 80.0 - tw2), hp2.y - 44.0 + GameSettings.wave(_time * 6.0) * 4.0)
		var box := WorldLabels.fit(Rect2(lp.x - 12, lp.y - 28, tw2 + 24, 38))   # (the one alert lane)
		if WorldLabels.ask("bite", WorldLabels.TUTOR, box):
			lp = box.position + Vector2(12, 28)
			c.draw_rect(box, Color(UiColors.SHEET, 0.85))
			c.draw_rect(box, Color(UiColors.HONEY, 0.9), false, 2.0)
			c.draw_string(_font, lp, lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, UiColors.TEXT)
