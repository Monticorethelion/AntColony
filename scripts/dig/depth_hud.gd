class_name DepthHud
extends CanvasLayer
## Depth meter: the colony's dig depth as the headline number (deepest cell an ant can reach; it rolls
## up with a pop each time the dig goes deeper), the stratum it is in and the next lock below it (top
## right, under the resource bar), and a strata gauge on the right edge with the camera window, the deepest tunnel and a padlock
## at the first depth of every material your mandibles can't bite yet (in its tier colour).
## When diggers actually bounce off a hard layer, its top edge is flagged across the screen.

const GAUGE_X := 668.0
const GAUGE_W := 28.0
const GAUGE_TOP := 252.0
const GAUGE_BOTTOM := 1040.0
const PANEL := Rect2(424, 78, 282, 160)
const TIER_COL := [UiColors.ALARM, UiColors.COPPER, UiColors.GOLD, UiColors.VIOLET]

## Layout (screen px). Defaults match the dig demo; a game scene may move them before setup().
var gauge_x := GAUGE_X
var gauge_top := GAUGE_TOP
var gauge_bottom := GAUGE_BOTTOM
var panel_rect := PANEL
var compact := false                  ## smaller headline + no "next lock" line (tight HUDs)
var marks_top := 250.0                ## stratum rules / warning lines are hidden above this screen y
var marks_bottom := 1100.0            ## ... and below this one
var gate_tags := true                 ## label each locked hard layer in the world ("NEEDS MANDIBLES II")
var haul_tally := false               ## every few seconds of hauling, a "HAULED IN" tally pops (cash-in beat)
var tally_rect := Rect2(16, 196, 440, 58)
var jump_button := false              ## show a DIG FRONT button whenever the dig front is off screen
var jump_rect := Rect2(474, 326, 190, 66)
## Slim HUD (a phone game's top bar): the readout is one line in panel_rect ("3.4 m" + gain), no
## card, no stratum / next-lock lines (the gauge and the in-world gate tags carry those).
var chip := false
var chip_layer := 11                  ## the chip sits in the top bar: its own layer above the bar's panel
var _chip_ctl: Control
var gauge_w := GAUGE_W
var view_top := 200.0                 ## the dig front counts as off screen above this ...
var view_bottom := 330.0              ## ... or this close to the bottom (DIG FRONT button shows)
## When set, a haul tally is handed to this (Dictionary res -> amount) instead of drawn as a chip.
var tally_to := Callable()
## A tall (streamed) world: the gauge spans this many rows below the surface (0 = the world's height),
## mapped with depth^gauge_pow (< 1 keeps the shallow layers readable while the bottom sits far below).
var gauge_rows := 0
var gauge_pow := 1.0
## > 0: the twice-a-second hard-layer scan only covers rows from this far above the deepest tunnel
## down (rows above keep their last scan); 0 = the whole world.
var scan_back := 0

var world: WorldData
var camera: Camera2D
var _ctl: Control
var _strip: Control        ## the depth strip (drawn apart: it need not follow every step of the camera)
var _strip_pace := RedrawPace.new()
var _font: Font
var _hard_rows := PackedByteArray()   ## 1 per row that is mostly too hard for the current tier
var _locks: Array = []                ## [row, tile, tier]: first row of each locked material / layer
var _scan_t := 0.0
var _deepest := 0
var _shown_depth := 0.0
var _t := 0.0
var _pace := RedrawPace.new()
var _reject_row := -1                 ## row of the last tile an ant bounced off
var _reject_t := -100.0
var _reject_tier := 0
var _pop_t := -10.0                   ## when the dig depth last grew (number pops)
var _gain := 0.0                      ## how much it grew by (shown as "+0.8 m")
var _open_row := -1                   ## top of the first wall below the dig: everything above is open ground
var _open_shown := -1.0               ## animated gauge position of _open_row
var _open_pop_t := -10.0              ## when an upgrade last pushed the open ground deeper
var _open_gain := 0.0                 ## ...and by how many metres
var _front_hits := {}                 ## cell -> time it was last bitten / broken (the live dig front)
var _jump: Control
var _haul := {}                       ## res -> amount banked in the current tally window
var _haul_t0 := -1.0                  ## when the window opened (-1 = closed)
var _tally := {}                      ## the tally being shown
var _tally_t := -10.0
var _jump_shown := false
var _jump_down := false
var _glide_to := Vector2.ZERO
var _glide_t := 0.0

func setup(wd: WorldData, cam: Camera2D) -> void:
	world = wd
	camera = cam
	layer = 5
	_font = ThemeDB.fallback_font
	_ctl = Control.new()
	_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctl.draw.connect(_draw_hud)
	add_child(_ctl)
	_strip = Control.new()
	_strip.set_anchors_preset(Control.PRESET_FULL_RECT)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.draw.connect(func() -> void:
		if camera != null:
			_draw_gauge(_strip, cam_depth() + world.surface_y))
	add_child(_strip)
	if chip:
		var cl := CanvasLayer.new()
		cl.layer = chip_layer
		add_child(cl)
		_chip_ctl = Control.new()
		_chip_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
		_chip_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chip_ctl.draw.connect(func() -> void: _draw_chip(_chip_ctl, panel_rect, exp(-(_t - _pop_t) * 4.0)))
		cl.add_child(_chip_ctl)
	_deepest = wd.surface_y
	_shown_depth = 0.0
	wd.tile_dug.connect(func(c: Vector2i, _o: int) -> void:
		_grow(c.y)
		_front_hits[c] = _t)
	wd.tile_damaged.connect(func(c: Vector2i, _f: float) -> void: _front_hits[c] = _t)
	_jump = Control.new()      # a real Control so the tap is taken by the GUI before world tools see it
	_jump.mouse_filter = Control.MOUSE_FILTER_STOP
	_jump.visible = false
	_jump.gui_input.connect(_on_jump_input)
	add_child(_jump)
	Game.upgrade_bought.connect(func(_id: String) -> void: _scan())   # locks change the moment you buy
	Game.event.connect(func(kind: String, data: Dictionary) -> void:
		if kind == "deposit" and haul_tally:
			var res := str(data.get("res", ""))
			_haul[res] = int(_haul.get(res, 0)) + int(data.get("amount", 0))
			if _haul_t0 < 0.0:
				_haul_t0 = _t
		if kind == "dig_rejected" and data.has("cell"):
			_reject_row = (data.cell as Vector2i).y
			_reject_tier = int(data.get("tier", 1))
			_reject_t = _t)
	_scan()

func deepest_row() -> int:
	return _deepest

## Report the deepest row the colony can walk to (e.g. a hollow just broken into counts as reached).
func reach(row: int) -> void:
	_grow(row)

func _grow(row: int) -> void:
	if row <= _deepest:
		return
	var before := _deepest
	_deepest = row
	if _t - _pop_t > 0.5:
		_gain = 0.0
	_gain += Strata.meters(row - before)
	_pop_t = _t

## Dig depth in tiles (the cell row reached counts as fully dug).
func dig_depth() -> float:
	return float(_deepest - world.surface_y + 1)

func _process(delta: float) -> void:
	if world == null:
		return
	_t += delta
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan()
	# the headline rolls up toward the real dig depth
	_shown_depth = move_toward(_shown_depth, dig_depth(), delta * maxf(8.0, (dig_depth() - _shown_depth) * 5.0))
	if _open_row >= 0:
		_open_shown = move_toward(_open_shown, float(_open_row), delta * maxf(6.0, absf(_open_row - _open_shown) * 1.6))
	_tick_jump(delta)
	_tick_tally()
	if _strip_pace.due(not is_equal_approx(_shown_depth, dig_depth()) or _t - maxf(_pop_t, _open_pop_t) < 3.3, 50):
		_strip.queue_redraw()
	var moved := _pace.view_moved(_ctl)
	if not _pace.due(moved or not is_equal_approx(_shown_depth, dig_depth()) or _t - _pop_t < 1.7 or _t - maxf(_tally_t, maxf(_open_pop_t, _reject_t)) < 3.3):
		return
	_ctl.queue_redraw()
	if _chip_ctl != null:
		_chip_ctl.queue_redraw()

## Close the haul window after a few seconds: if enough came in, pop the tally (with a chime).
func _tick_tally() -> void:
	if _haul_t0 < 0.0 or _t - _haul_t0 < 8.0:
		return
	var total := 0
	for k in _haul:
		total += int(_haul[k])
	if total >= 3 and _t - _tally_t > 3.0 and not (DigFx.instance != null and DigFx.instance.quiet > 0.0):
		_tally = _haul.duplicate()
		_tally_t = _t
		if tally_to.is_valid():
			tally_to.call(_tally)
			_tally = {}
		if DigFx.instance != null:
			DigFx.instance.sfx.play("chime", 1.3, -6.0)
	_haul.clear()
	_haul_t0 = -1.0

func _draw_tally(c: Control) -> void:
	var age := _t - _tally_t
	if age > 2.8 or _tally.is_empty() or (DigFx.instance != null and DigFx.instance.quiet > 0.0):
		return
	var a := minf(age * 6.0, 1.0) * clampf((2.8 - age) / 0.4, 0.0, 1.0)
	var pop := 1.0 + 0.25 * exp(-age * 8.0)
	var keys := _tally.keys()
	var w := 168.0 + 108.0 * keys.size()
	var r := Rect2(tally_rect.position, Vector2(minf(w, tally_rect.size.x) , tally_rect.size.y))
	EconDraw.panel(c, r, Color(UiColors.YES_BG, 0.9 * a), 14, Color(UiColors.GAIN, 0.8 * a), 2, 5)
	_txt(c, Vector2(r.position.x + 14, r.position.y + 38), "HAULED IN", int(UiType.LEAD * pop), Color(UiColors.MINT, a))
	var x := r.position.x + 166.0
	for k: String in keys:
		var n := int(round(float(_tally[k]) * minf(age / 0.7, 1.0)))   # counts up
		EconIcons.draw(c, k, Vector2(x + 16, r.get_center().y), 30.0 * pop, 0.0, a)
		_txt(c, Vector2(x + 36, r.position.y + 39), "+%d" % n, UiType.LABEL, Color(UiColors.TEXT, a))
		x += 108.0
		if x > r.end.x - 60:
			break

## The live dig front: the deepest tile bitten or broken in the last few seconds, or (-1, -1).
func front_cell() -> Vector2i:
	var best := Vector2i(-1, -1)
	for c: Vector2i in _front_hits.keys():
		if _t - float(_front_hits[c]) > 6.0:
			_front_hits.erase(c)
		elif c.y > best.y:
			best = c
	return best

func _tick_jump(delta: float) -> void:
	if _glide_t > 0.0 and camera != null:
		_glide_t -= delta
		camera.position = camera.position.lerp(_glide_to, minf(delta * 5.0, 1.0))
		if camera.has_method("clamp_to_bounds"):
			camera.call("clamp_to_bounds")
	var f := front_cell()
	var show := jump_button and f.x >= 0 and camera != null and _glide_t <= 0.0
	if show:
		var sp := camera.get_viewport().canvas_transform * WorldData.cell_to_pos(f)
		var vr := camera.get_viewport_rect().size
		show = sp.y < view_top or sp.y > vr.y - view_bottom or sp.x < 0.0 or sp.x > vr.x
	_jump_shown = show
	_jump.visible = show
	_jump.position = jump_rect.position - Vector2(6, 6)   # the tap area reaches a little past the drawn button
	_jump.size = jump_rect.size + Vector2(12, 12)

func _on_jump_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT):
		if e.pressed:
			_jump_down = true
		elif _jump_down:
			_jump_down = false
			jump_to_front()
		_jump.accept_event()

## True if a screen point is on the (visible) DIG FRONT button.
func jump_hit(p: Vector2) -> bool:
	return _jump_shown and jump_rect.grow(6).has_point(p)

## Glide the camera to the live dig front.
func jump_to_front() -> void:
	var f := front_cell()
	if f.x < 0 or camera == null:
		return
	_glide_to = WorldData.cell_to_pos(f) + Vector2(0, -2.0 * Tiles.TILE_SIZE)
	_glide_t = 0.9

## Depth (tiles below the surface) at the centre of the camera.
func cam_depth() -> float:
	if camera == null:
		return 0.0
	return camera.get_screen_center_position().y / Tiles.TILE_SIZE - world.surface_y

## Rescan (cheap: ~13k bytes, twice a second): hard layers, and where each locked material first appears.
## Bulk materials only count as a layer (>= 45 % of a row); ore and granite count from a single tile,
## so a lone amber nodule still shows up as "next lock". Roots are ignored (scattered, never a wall).
func _scan() -> void:
	_scan_t = 0.5
	_hard_rows.resize(world.height)
	_locks.clear()
	var first := {}   ## tile -> row
	var inner := float(world.width - 2)
	var y_start := world.surface_y if scan_back <= 0 else maxi(world.surface_y, _deepest - scan_back)
	# the tile types too hard for the current tier; each row is counted per type with native counts
	var hard: Array[int] = []
	for t: int in Tiles.HP:
		if t != Tiles.AIR and t != Tiles.BEDROCK and Tiles.tier(t) > Game.dig_tier:
			hard.append(t)
	var tiles := world.tiles
	var w := world.width
	for y in range(y_start, world.height - 1):
		var n := 0
		var row := tiles.slice(y * w + 1, y * w + w - 1)
		for t in hard:
			var k := row.count(t)
			if k > 0:
				n += k
				if t != Tiles.ROOT and t != Tiles.ROCK and not first.has(t):
					first[t] = y
		_hard_rows[y] = 1 if n / inner >= 0.45 else 0
		if _hard_rows[y] == 1 and not first.has(Tiles.ROCK) and _dominant_hard(y) == Tiles.ROCK:
			first[Tiles.ROCK] = y
	for t in first:
		_locks.append([first[t], t, Tiles.tier(t)])
	# every hard layer's top edge counts too (a deep band of a material already seen higher up, e.g. a
	# full amber seam below a lone amber nodule, is still the next wall)
	for y in range(y_start + 1, world.height - 1):
		if _hard_rows[y] == 1 and _hard_rows[y - 1] == 0:
			var dom := _dominant_hard(y)
			var dup := false
			for l: Array in _locks:
				if l[0] == y:
					dup = true
			if not dup:
				_locks.append([y, dom, Tiles.tier(dom)])
	_locks.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_update_open()

## Open ground = from the surface down to the top of the first full wall the mandibles can't bite.
## An upgrade that breaks a wall pushes this down by a whole stratum: say so on the gauge.
func _update_open() -> void:
	var g := next_gate(_deepest - 2)
	var row: int = world.height - 1 if g.is_empty() else int(g[0])
	if _open_row >= 0 and row > _open_row + 4:
		_open_pop_t = _t
		_open_gain = Strata.meters(row - _open_row)
	if _open_shown < 0.0:
		_open_shown = float(row)
	_open_row = row

## Next full wall (hard layer top edge) at/below a row: [row, tile, tier] or [] if none.
func next_gate(from_row: int) -> Array:
	for y in range(maxi(from_row, world.surface_y + 1), world.height - 1):
		if _hard_rows[y] == 1 and (_hard_rows[y - 1] == 0 or y == from_row):
			var t := _dominant_hard(y)
			return [_layer_top(y), t, Tiles.tier(t)]
	return []

## Next locked material at/below a row: [row, tile, tier] or [] if none.
func next_lock(from_row: int) -> Array:
	for l: Array in _locks:
		if l[0] >= from_row:
			return l
	return []

## Top row of the hard layer containing `row` (or row itself).
func _layer_top(row: int) -> int:
	while row > world.surface_y and _hard_rows[row - 1] == 1:
		row -= 1
	return row

func _dominant_hard(row: int) -> int:
	var counts := {}
	for x in range(1, world.width - 1):
		var t := world.tiles[row * world.width + x]
		if t != Tiles.AIR and Tiles.tier(t) > Game.dig_tier:
			counts[t] = counts.get(t, 0) + 1
	var best := Tiles.ROCK
	var bn := -1
	for k in counts:
		if counts[k] > bn:
			bn = counts[k]
			best = k
	return best

func _row_to_gauge(row: float) -> float:
	var depth := row - world.surface_y
	var total := float(gauge_rows if gauge_rows > 0 else world.height - 1 - world.surface_y)
	var k := clampf(depth / total, 0.0, 1.0)
	if gauge_pow != 1.0:
		k = pow(k, gauge_pow)
	return gauge_top + k * (gauge_bottom - gauge_top)

## The padlocks there is room for: each a finger's width from the one above it. The ones left out
## come up as those above them open.
const LOCK_GAP := 46.0

func _locks_shown() -> Array:
	var out: Array = []
	var last := -INF
	for l: Array in _locks:
		var y := _row_to_gauge(l[0])
		if y - last >= LOCK_GAP:
			out.append(l)
			last = y
	return out

## The padlock on the strip under a finger: [row, tile, tier], or [] when the tap is not on one.
func _lock_at(p: Vector2) -> Array:
	var best: Array = []
	var bd := 40.0
	if p.x > gauge_x - 46.0:
		for l: Array in _locks_shown():
			var d := absf(_row_to_gauge(l[0]) - p.y)
			if d < bd:
				bd = d
				best = l
	return best

func lock_hit(p: Vector2) -> bool:
	return chip and not _lock_at(p).is_empty()

## A tapped padlock names its rock and what opens it.
func tap_lock(p: Vector2) -> bool:
	var l := _lock_at(p) if chip else []
	if l.is_empty():
		return false
	MsgLine.answer("%s, %.1f m down: opens with %s" % [Strata.material_name(l[1]).capitalize(), Strata.meters(l[0] - world.surface_y), EconUpgrades.tier_name(l[2])], 4.0, TIER_COL[clampi(l[2], 0, 3)].lightened(0.3), "lock")
	return true

func _draw_hud() -> void:
	var c := _ctl
	_strata_marks(c)
	_draw_tally(c)
	if _jump_shown:
		var jr := jump_rect.grow(-2.0 if _jump_down else 0.0)
		var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 5.0)
		EconDraw.panel(c, jr, Color(UiColors.SHEET, 0.94), 18, Color(UiColors.HONEY, 0.6 + 0.4 * pulse), 3, 6)
		var below := (camera.get_viewport().canvas_transform * WorldData.cell_to_pos(front_cell())).y > camera.get_viewport_rect().size.y * 0.5
		var d := 1.0 if below else -1.0
		var ac := jr.position + Vector2(30, jr.size.y * 0.5)
		c.draw_colored_polygon(PackedVector2Array([ac + Vector2(-12, -8 * d), ac + Vector2(12, -8 * d), ac + Vector2(0, 11 * d)]), UiColors.HONEY)
		_txt(c, Vector2(jr.position.x + 52, jr.get_center().y + 8), "Dig front", UiType.LABEL, UiColors.TEXT)
	# ---- readout panel: DUG <depth> (headline), stratum of the dig front, next lock below it
	var panel := panel_rect
	var pk := exp(-(_t - _pop_t) * 4.0)
	if chip:
		_draw_reject(c)
		return
	EconDraw.panel(c, panel, Color(UiColors.SHEET, 0.88), 16, Color(UiColors.HONEY, 0.35 + 0.5 * pk), 2 + int(pk * 2.0), 6)
	var px := panel.position.x + 18
	_txt(c, Vector2(px, panel.position.y + 30), "DUG DEPTH", UiType.BODY, UiColors.MUTED)
	var meters := Strata.meters(_shown_depth)
	var big := "%.1f m" % meters
	var fs := int((38 if compact else 50) + 14 * pk)
	var hc := UiColors.TEXT.lerp(UiColors.HONEY, pk)
	_txt(c, Vector2(px, panel.position.y + (66 if compact else 80) + 4 * pk), big, fs, hc)
	if _t - _pop_t < 1.6 and _gain > 0.04:
		var ga := clampf((1.6 - (_t - _pop_t)) / 0.4, 0.0, 1.0)
		_txt_r(c, Vector2(panel.end.x - 16, panel.position.y + 78 - (1.0 - pk) * 6.0), "+%.1f" % _gain, 26, Color(UiColors.GAIN, ga))
	# the stratum name follows the rolling headline, so name and number change together
	var front_d := maxf(_shown_depth, 0.0)
	var band_col: Color = Strata.BANDS[Strata.band_at(maxf(front_d, 0.0))][3]
	_txt(c, Vector2(px, panel.position.y + (94 if compact else 112)), Strata.name_at(front_d), UiType.SMALL if compact else UiType.LEAD, band_col.lightened(0.6))
	# ---- next wall below the dig front (a full layer; lone nodules don't stop a plunge)
	var nl := next_gate(_deepest - 1)
	if nl.is_empty():
		nl = next_lock(_deepest - 4)
	var ly := panel.position.y + (120 if compact else 142)
	if nl.is_empty():
		_txt(c, Vector2(px, ly), "Nothing can stop you", UiType.BODY, UiColors.GOOD)
	else:
		var tier: int = nl[2]
		var tc2: Color = TIER_COL[clampi(tier, 0, 3)]
		var dist := Strata.meters(nl[0] - _deepest - 1)
		var sub := "%s %s · %s" % [Strata.material_name(nl[1]), _roman(tier), ("%.1f m" % dist) if dist > 0.05 else "here"]
		_lock(c, Vector2(px + 9, ly), tc2)
		_txt(c, Vector2(px + 26, ly + 8), sub, UiType.SMALL if compact else UiType.BODY, tc2.lightened(0.35))
	_draw_reject(c)

func _draw_gauge(c: Control, cam_row: float) -> void:
	# ---- strata gauge
	var gx := gauge_x
	c.draw_rect(Rect2(gx - 4, gauge_top - 4, gauge_w + 8, gauge_bottom - gauge_top + 8), Color(UiColors.EDGE, 0.8))
	for i in Strata.BANDS.size():
		var y0 := _row_to_gauge(world.surface_y + Strata.BANDS[i][0])
		var y1 := gauge_bottom if i + 1 >= Strata.BANDS.size() else _row_to_gauge(world.surface_y + Strata.BANDS[i + 1][0])
		var bc: Color = Strata.BANDS[i][3]
		c.draw_rect(Rect2(gx, y0, gauge_w, y1 - y0), bc)
		c.draw_line(Vector2(gx, y0), Vector2(gx + gauge_w, y0), Color(0, 0, 0, 0.6), 2.0)
	var hr := _hard_rows.find(1, world.surface_y)
	while hr >= 0 and hr < world.height - 1:
		var hy := _row_to_gauge(hr)
		c.draw_line(Vector2(gx + gauge_w - 8, hy), Vector2(gx + gauge_w, hy), Color(UiColors.ALARM, 0.8), 3.0)
		hr = _hard_rows.find(1, hr + 1)
	# ground out of reach (below the first wall) is dimmed; an upgrade visibly rolls the open stretch down
	if _open_row >= 0:
		var yo := _row_to_gauge(_open_shown)
		c.draw_rect(Rect2(gx, yo, gauge_w, gauge_bottom - yo), Color(UiColors.SHEET, 0.62))
		var ok := _t - _open_pop_t < 3.2
		var glow := 0.55 + 0.45 * GameSettings.wave(_t * 8.0) if ok else 0.0
		c.draw_rect(Rect2(gx - 1, gauge_top, gauge_w + 2, yo - gauge_top), Color(UiColors.HONEY, 0.18 + 0.3 * glow), false, 2.0)
	# dug portion (surface -> deepest) as a bright inner track
	var yd := _row_to_gauge(_deepest + 1)
	c.draw_rect(Rect2(gx + gauge_w * 0.5 - 3, gauge_top, 6, yd - gauge_top), Color(UiColors.SHEET, 0.95))
	c.draw_rect(Rect2(gx + gauge_w * 0.5 - 1, gauge_top, 2, yd - gauge_top), Color(UiColors.HONEY, 0.8))
	# every locked material: a padlock in its tier colour at the depth it first appears
	for l: Array in _locks_shown():
		var yl := _row_to_gauge(l[0])
		var tc: Color = TIER_COL[clampi(l[2], 0, 3)]
		c.draw_rect(Rect2(gx - 4, yl - 2, gauge_w + 8, 4), tc)
		_lock(c, Vector2(gx - 18, yl), tc)
		# (the Mandibles it takes, so the four colours are not the only sign)
		_txt_r(c, Vector2(gx - 32, yl + 8), EconDraw.roman(l[2]), UiType.SMALL, UiColors.TEXT)
	# camera view bracket + pointer
	var half_rows := 0.0
	if camera != null:
		half_rows = _ctl.get_viewport_rect().size.y / camera.zoom.y * 0.5 / Tiles.TILE_SIZE
	var yv0 := _row_to_gauge(cam_row - half_rows)
	var yv1 := _row_to_gauge(cam_row + half_rows)
	c.draw_rect(Rect2(gx - 6, yv0, gauge_w + 12, maxf(yv1 - yv0, 4)), Color(1, 1, 1, 0.9), false, 2.0)
	if _t - _open_pop_t < 3.2 and _open_gain > 0.0:
		var oa := clampf((3.2 - (_t - _open_pop_t)) / 0.5, 0.0, 1.0) * minf((_t - _open_pop_t) * 5.0, 1.0)
		# (slim HUD: kept below the reveal card that names the opened ground at the same moment)
		var oy := clampf(_row_to_gauge(_open_shown), gauge_top + (200.0 if chip else 40.0), gauge_bottom - 10.0)
		var tag := "+%.1f m OPEN" % _open_gain
		var tw := _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.LABEL)).x
		var r := Rect2(gx - 44 - tw - 24, oy - 22, tw + 24, 40)
		for k in 6:   # step up past DIG FRONT and anything else that owns its spot
			if not WorldLabels.reserved_hit(r):
				break
			r.position.y -= 48.0
		EconDraw.panel(c, r, Color(UiColors.SHEET, 0.9 * oa), 12, Color(UiColors.HONEY, oa), 2)
		_txt(c, Vector2(r.position.x + 12, r.position.y + 29), tag, UiType.LABEL, Color(UiColors.HONEY, oa))

func _draw_reject(c: Control) -> void:
	# ---- the wall the diggers are bouncing off right now
	if _t - _reject_t < 2.5 and _reject_row >= 0:
		var pulse := 0.7 + 0.3 * GameSettings.wave(_t * 6.0)
		var fade := clampf((2.5 - (_t - _reject_t)) / 0.5, 0.0, 1.0)
		var tier2 := _reject_tier
		if tier2 > Game.dig_tier:
			_world_line(c, _layer_top(_reject_row) if _hard_rows[_reject_row] == 1 else _reject_row, tier2, pulse * fade)


## One-line readout for a slim top bar: a down-arrow glyph, the dig depth, and the "+0.4" gain.
func _draw_chip(c: Control, r: Rect2, pk: float) -> void:
	var cy := r.get_center().y
	c.draw_line(Vector2(r.position.x - 4, r.position.y + 10), Vector2(r.position.x - 4, r.end.y - 10), Color(UiColors.HONEY, 0.15), 2.0)
	var ac := Vector2(r.position.x + 14, cy)
	var col := UiColors.HONEY.lerp(Color.WHITE, pk * 0.6)
	c.draw_line(ac + Vector2(0, -12), ac + Vector2(0, 6), col, 4.0)
	c.draw_colored_polygon(PackedVector2Array([ac + Vector2(-9, 3), ac + Vector2(9, 3), ac + Vector2(0, 14)]), col)
	var big := "%.1f m" % Strata.meters(_shown_depth)
	var gain := "+%.1f" % _gain if _t - _pop_t < 1.6 and _gain > 0.04 else ""
	# deep down the number is long: both step down together until the gain is on the screen too
	var base := UiType.LABEL
	var room := r.size.x - 40.0 - EconDraw.text_width("+0.0", UiType.SMALL)
	while GameSettings.fs(base) > EconDraw.least() and EconDraw.text_width(big, base, _font) > room:
		base -= 1
	var fs := int(base + 4 * pk)
	var hc := UiColors.TEXT.lerp(UiColors.HONEY, pk)
	_txt(c, Vector2(r.position.x + 30, cy + fs * 0.36), big, fs, hc)
	if gain != "":
		var ga := clampf((1.6 - (_t - _pop_t)) / 0.4, 0.0, 1.0)
		var gx := r.position.x + 36 + EconDraw.text_width(big, fs, _font)
		_txt(c, Vector2(gx, cy + 8 - (1.0 - pk) * 6.0), gain, EconDraw.fit(gain, UiType.BODY, r.end.x - gx, EconDraw.least(), _font), Color(UiColors.GAIN, ga))

## Optional (Rect2 screen) -> Rect2: what a band tag there would sit on, or an empty rect when it is clear.
var tag_avoid := Callable()

## Where a stratum boundary is on screen: a faint rule with the new layer's name and depth.
func _strata_marks(c: Control) -> void:
	if camera == null:
		return
	var xf := camera.get_viewport().canvas_transform
	for i in range(1, Strata.BANDS.size()):
		var row: int = world.surface_y + Strata.BANDS[i][0]
		var y := (xf * Vector2(0, row * Tiles.TILE_SIZE)).y
		if y < marks_top or y > marks_bottom:
			continue
		var col: Color = (Strata.BANDS[i][3] as Color).lightened(0.55)
		var x := 0.0
		while x < gauge_x - 20:
			c.draw_line(Vector2(x, y), Vector2(x + 10, y), Color(col, 0.35), 2.0)
			x += 20
		var tag := "%s  %.1f m" % [String(Strata.BANDS[i][1]).to_upper(), Strata.meters(Strata.BANDS[i][0])]
		var tx := 16.0
		var ty := y + 26.0
		var tw0 := _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.BODY)).x
		if tag_avoid.is_valid():
			# never under a button or through a padlock: just above the rule, else beside what is in the way
			var hit: Rect2 = tag_avoid.call(Rect2(tx - 4, ty - 24, tw0 + 8, 30))
			if hit.has_area():
				ty = y - 10.0
				if (tag_avoid.call(Rect2(tx - 4, ty - 24, tw0 + 8, 30)) as Rect2).has_area():
					ty = y + 26.0
					tx = hit.end.x + 10.0
					if (tag_avoid.call(Rect2(tx - 4, ty - 24, tw0 + 8, 30)) as Rect2).has_area():
						continue
		if not WorldLabels.ask("strata:%d" % i, WorldLabels.LOW, Rect2(tx - 4, ty - 24, tw0 + 8, 30)):
			continue   # (the one alert lane: band names give way to threats and prompts)
		_txt(c, Vector2(tx, ty), tag, UiType.BODY, Color(col, 0.85))
	# every gate (a full hard layer your mandibles can't bite yet) is labelled where it lies, so the
	# next wall - and which upgrade opens it - can be read from above
	if not gate_tags:
		return
	var tagged := {}
	for l: Array in _locks:
		var row: int = _layer_top(l[0]) if _hard_rows.size() > l[0] and _hard_rows[l[0]] == 1 else -1
		if row < 0 or tagged.has(row):
			continue   # only full hard layers, one tag at each layer's top edge
		tagged[row] = true
		var y2 := (xf * Vector2(0, row * Tiles.TILE_SIZE)).y
		if y2 < marks_top + 30.0 or y2 > marks_bottom - 10.0:
			continue
		var tier: int = Tiles.tier(_dominant_hard(row))
		if tier <= Game.dig_tier:
			continue
		if _t - _reject_t < 2.5 and _reject_row >= 0 and absi(_layer_top(_reject_row) - row) <= 1:
			continue   # the diggers are bouncing off it right now: the warning line speaks for it
		var tc: Color = TIER_COL[clampi(tier, 0, 3)]
		c.draw_line(Vector2(0, y2), Vector2(gauge_x - 20, y2), Color(tc, 0.55), 2.0)
		var gtag := "NEEDS MANDIBLES %s" % _roman(tier)
		# hugs the left edge, just above the layer: clear of the central shaft where the digging happens
		var tw := _font.get_string_size(gtag, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.BODY)).x
		var r := Rect2(8, y2 - 38, tw + 44, 34)
		if not WorldLabels.ask("gate:%d" % row, WorldLabels.HINT, r):
			continue
		c.draw_rect(r, Color(UiColors.EDGE, 0.78))
		c.draw_rect(r, Color(tc, 0.9), false, 2.0)
		_lock(c, Vector2(r.position.x + 18, r.position.y + 15), tc)
		_txt(c, Vector2(r.position.x + 34, r.position.y + 25), gtag, UiType.BODY, tc.lightened(0.4))

static func _roman(n: int) -> String:
	return EconDraw.roman(n)

## Dashed warning line across the screen at the top of the hard layer the diggers just bounced off.
func _world_line(c: Control, row: int, need: int, a: float) -> void:
	if camera == null or a <= 0.01:
		return
	var xf := camera.get_viewport().canvas_transform
	var y := (xf * Vector2(0, row * Tiles.TILE_SIZE)).y
	if y < marks_top + 10.0 or y > marks_bottom - 40.0:
		return
	var col: Color = TIER_COL[clampi(need, 0, 3)]
	var x := 0.0
	while x < gauge_x - 40:
		c.draw_line(Vector2(x, y), Vector2(x + 18, y), Color(col, 0.6 * a), 3.0)
		x += 30
	var tag := "NEEDS MANDIBLES %s" % _roman(need)
	# tag hugs the gauge on the right, under the line: clear of the nest heaps and their "+N" pops
	var tw := _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.BODY)).x + 60
	var r := Rect2(gauge_x - 30 - tw, y + 8, tw, 36)
	if not WorldLabels.ask("bounce", WorldLabels.TUTOR, r):
		return
	c.draw_rect(r, Color(UiColors.NO_BG.darkened(0.45), 0.85 * a))
	c.draw_rect(r, Color(col, a), false, 2.0)
	_lock(c, Vector2(r.position.x + 22, r.position.y + 18), Color(col, a))
	_txt(c, Vector2(r.position.x + 42, r.position.y + 26), tag, UiType.BODY, Color(UiColors.TEXT, a))

func _lock(c: Control, p: Vector2, col: Color) -> void:
	c.draw_rect(Rect2(p + Vector2(-9, -3), Vector2(18, 14)), col)
	c.draw_arc(p + Vector2(0, -3), 6.0, PI, TAU, 12, col, 3.0)
	c.draw_rect(Rect2(p + Vector2(-1.5, 1), Vector2(3, 6)), UiColors.INK)

func _txt(c: Control, p: Vector2, s: String, size: int, col: Color) -> void:
	size = GameSettings.fs(size)
	c.draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
	c.draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _txt_r(c: Control, p: Vector2, s: String, size: int, col: Color) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(size)).x
	_txt(c, p - Vector2(w, 0), s, size, col)
