class_name FluidTools
extends Node2D
## Touch tools for water engineering + the fluids HUD.
## One rule for every tool: the FIRST tap only previews, a SECOND tap on the preview does it.
##  Seal   - tap a tunnel: a ghost wall previews the cut straight across the passage
##           (floor to ceiling in a corridor, wall to wall in a shaft); tap it again to build.
##  Drain  - tap a tunnel floor: a ghost grate previews where it snaps (a grate piped down to
##           a buried soak tank: it swallows water until the tank fills, then only as fast as
##           the tank seeps away); tap it again to build. Not on open ground.
##  Slope  - tap a tunnel or shaft: the trough snaps down onto the floor (or, in a shaft,
##           to the floor of the side tunnel it can tip water into); a ghost shows the
##           tilt and where the water will run; tap it again to build. Tap the button
##           to flip its direction.
##  Removing is its own deliberate gesture, never part of building: a plain tap on an existing
##           seal / drain / slope only says what it is ("Sealed"). HOLD a finger on it (a ring fills)
##           to mark it red, then tap the red mark to remove it. A tap anywhere else cancels.
## Taps that can't build say why, next to the finger.
##  Storm  - start / stop a rainstorm
## Lives in world space (draws placement feedback); the UI sits on its own CanvasLayer.

signal placed(tool: String, cell: Vector2i)

var world: WorldData
var sim: FluidSim
var weather: FluidWeather
var tool := ""
var slope_dir := 1

var _layer: CanvasLayer
var _buttons := {}
var _status: Label
var _stats: Label
var _hint: Label
var _press_pos := Vector2.ZERO
var _press_index := -1
var _fx: Array[Dictionary] = []   ## {cell, t, ok}
var _bar_h := 132.0
var _hud_h := 112.0

const TOOL_TEXT := {"seal": "Seal", "drain": "Drain", "slope": "Slope"}
const MAX_SEAL := 6      ## widest passage one seal can close
const MAX_SLOPE := 6
const HINTS := {
	"": "Pick a tool, then tap the tunnels",
	"seal": "Tap a tunnel: the seal closes it wall to wall",
	"drain": "Tap a low tunnel floor to put a drain",
	"slope": "Tap a tunnel or shaft to place a slope",
}

var _preview: Array[Vector2i] = []   ## seal cells awaiting a confirming tap
var _slope_prev: Array[Vector2i] = []  ## slope cells awaiting a confirming tap
var _slope_path := PackedVector2Array()  ## world points: where water on that slope will go
var _slope_tap := Vector2i(-99, -99)     ## where the pending slope was first tapped
var _preview_t := 0.0
var _drain_prev := Vector2i(-1, -1)      ## drain cell awaiting a confirming tap
var _drain_tap := Vector2i(-99, -99)
var _remove_prev: Array[Vector2i] = []   ## structure cells marked for removal, awaiting a confirming tap
## Compatibility for scripted drivers written for the old rule (one tap on a structure removed
## it): the main game's autoplay / pacing bot set this. Players always confirm removals.
var single_tap_remove := false
## Optional (cell) -> cell: where a world tap really lands (a game snaps a seal tap on open ground to the
## nearest tunnel mouth). Unset: the tapped cell.
var tap_snap := Callable()
## Optional (cell) -> bool: open ground nobody has found yet. The tools answer a tap on it as on solid earth.
var not_found := Callable()
## Optional (cell) -> bool: a lake with rock all round, which no ant can get into yet. No drain goes there.
var shut_lake := Callable()
const HOLD_REMOVE := 0.7   ## seconds a finger rests on a structure to mark it for removal
var _hold_t := -1.0        ## seconds the current press has rested on a removable structure (-1: none)
var _hold_cell := Vector2i(-1, -1)
var _hold_done := false    ## the current press already marked something: its release is not a tap
## Optional () -> bool: the touch going on has used a second finger. A pinch is neither a tap nor a hold.
var pinching := Callable()
var _info_t := 0.0         ## "Sealed" note over a tapped structure
var _info_text := ""
var _info_cell := Vector2i(-1, -1)
var _builds: Array[Dictionary] = []  ## {cells, t} recent builds, for the build flash
var _toast: PanelContainer
var _toast_label: Label
var _toast_t := 0.0
var _tip: PanelContainer
var _tip_label: Label
var _stats_t := 0.0   ## seconds until the HUD numbers refresh

var show_ui := true   ## false: no own HUD / toolbar (a game drives `tool` from its own tool row)
## Screen rect of the nest-water status chip ("Nest water 112 · falling 2.1/s · dry in ~0:50"):
## shown while tunnels hold water, so the player can see whether a fix is working. Zero size: off.
var status_rect := Rect2()
var _chip: PanelContainer
var _chip_label: Label
var _chip_t := 0.0
var _under_prev := -1.0
var _net := 0.0                      ## smoothed net loss of tunnel water (mass / real second)
var _drain_tags: Array[Label] = []   ## per-drain "3.2/s · tank 40%" tags, screen space
## Quiet floods (the main game): when set, the big chip is replaced by a small round flood icon that
## shows ONLY while the water is hurting something. harm() -> {} (harmless) or
## {"tag": "Brood wet", "cell": Vector2i}; tapping the icon emits flood_focus(cell).
var harm := Callable()
## Cistern mode (the main game): the Drain tool builds cisterns. Their tanks keep the water
## (FluidSim.keep_tanks) for the colony's gardens, and one can hang in a shaft with its tank cut into
## the side wall, catching rain as it falls. build_cost is paid per cistern ({} = free).
var cistern_mode := false
var build_cost := {}
const CISTERN_RATE := 12.0               ## a cistern's grate swallows this much per sim-second (catches a storm's stream)
var _drain_side := Vector2i(0, 1)        ## where the pending ghost's tank goes (down, or into a side wall)
signal flood_focus(cell: Vector2i)
var _harm := {}
var _icon: Control
var _icon_t := 0.0

func setup(wd: WorldData, s: FluidSim, wx: FluidWeather) -> void:
	world = wd
	sim = s
	weather = wx
	if show_ui:
		_build_ui()
	else:
		_layer = CanvasLayer.new()
		_layer.layer = 10
		add_child(_layer)
		_toast = _bubble(Color(0.45, 0.08, 0.08, 0.92), Color(1.0, 0.55, 0.5))
		_toast_label = _toast.get_child(0)
		_tip = _bubble(Color(0.07, 0.22, 0.32, 0.92), Color(0.6, 0.9, 1.0))
		_tip_label = _tip.get_child(0)

## Screen bands (px) the world taps ignore (top HUD, bottom toolbar). For games with their own UI.
func set_screen_margins(top: float, bottom: float) -> void:
	_hud_h = top
	_bar_h = bottom

## Pick a tool from outside ("" / "seal" / "drain" / "slope").
func set_tool(id: String, dir := 0) -> void:
	if dir != 0:
		slope_dir = dir
	if id != tool or dir != 0:
		_clear_pending()
	tool = id
	if show_ui:
		_refresh_buttons()

func _style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(16)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	return sb

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 10
	add_child(_layer)
	var vp := get_viewport_rect().size
	# top HUD
	var hud := Panel.new()
	hud.position = Vector2(12, 12)
	hud.size = Vector2(vp.x - 24, _hud_h - 12)
	hud.add_theme_stylebox_override("panel", _style(Color(0.06, 0.08, 0.11, 0.78), Color(0.3, 0.5, 0.7, 0.6)))
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(hud)
	_status = _label(Vector2(28, 18), 30)
	_stats = _label(Vector2(28, 58), 24)
	_hint = _label(Vector2(24, vp.y - _bar_h - 46), 24)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_hint.add_theme_constant_override("outline_size", 6)
	# bottom toolbar
	var bar := HBoxContainer.new()
	bar.position = Vector2(12, vp.y - _bar_h + 10)
	bar.size = Vector2(vp.x - 24, _bar_h - 22)
	bar.add_theme_constant_override("separation", 10)
	_layer.add_child(bar)
	for id in ["seal", "drain", "slope", "storm"]:
		var b := Button.new()
		b.name = "Tool_" + id
		b.custom_minimum_size = Vector2(160, 100)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 28)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", _style(Color(0.13, 0.17, 0.22, 0.92), Color(0.35, 0.45, 0.55)))
		b.add_theme_stylebox_override("hover", _style(Color(0.13, 0.17, 0.22, 0.92), Color(0.35, 0.45, 0.55)))
		b.add_theme_stylebox_override("pressed", _style(Color(0.15, 0.35, 0.55, 0.95), Color(0.6, 0.85, 1.0)))
		b.pressed.connect(_on_button.bind(id))
		bar.add_child(b)
		_buttons[id] = b
	_refresh_buttons()
	_toast = _bubble(Color(0.45, 0.08, 0.08, 0.92), Color(1.0, 0.55, 0.5))
	_toast_label = _toast.get_child(0)
	_tip = _bubble(Color(0.07, 0.22, 0.32, 0.92), Color(0.6, 0.9, 1.0))
	_tip_label = _tip.get_child(0)

## A rounded speech bubble on the UI layer (hidden until used).
func _bubble(bg: Color, border: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _style(bg, border)
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.visible = false
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 24)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	_layer.add_child(p)
	return p

## Show a bubble just above a world cell, kept on screen.
func _place_bubble(p: PanelContainer, l: Label, text: String, c: Vector2i) -> void:
	l.text = text
	p.visible = true
	p.reset_size()
	var vp := get_viewport_rect().size
	var sp: Vector2 = get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)
	var sz := p.get_combined_minimum_size()
	var pos := sp - Vector2(sz.x * 0.5, sz.y + 40)
	pos.x = clampf(pos.x, 10, vp.x - sz.x - 10)
	pos.y = clampf(pos.y, _hud_h + 6, vp.y - _bar_h - sz.y - 50)
	p.position = pos

func _fail(c: Vector2i, why: String) -> bool:
	_place_bubble(_toast, _toast_label, why, c)
	_toast_t = 2.2
	return false

func _label(pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(l)
	return l

## Screen-space centre of a tool button (used by the autoplay script to tap it).
func button_center(id: String) -> Vector2:
	var b: Button = _buttons[id]
	return b.get_global_rect().get_center()

func _on_button(id: String) -> void:
	if id == "storm":
		if weather.state == FluidWeather.State.STORM or weather.state == FluidWeather.State.BUILDUP:
			weather.stop_storm()
		else:
			weather.start_storm(10.0, 2.5)
	elif id == "slope" and tool == "slope":
		slope_dir = -slope_dir
		# flipping re-aims a pending preview instead of dropping it
		if not _slope_prev.is_empty():
			var r := slope_span(_slope_prev[_slope_prev.size() / 2])
			_set_slope_preview(r[0])
	else:
		tool = "" if tool == id else id
	_preview.clear()
	_drain_prev = Vector2i(-1, -1)
	_remove_prev.clear()
	if tool != "slope":
		_slope_prev.clear()
	_refresh_buttons()

func _clear_pending() -> void:
	_preview.clear()
	_slope_prev.clear()
	_drain_prev = Vector2i(-1, -1)
	_remove_prev.clear()

func _refresh_buttons() -> void:
	for id in _buttons:
		var b: Button = _buttons[id]
		var on: bool = id == tool
		if id == "slope":
			b.text = "Slope " + ("→" if slope_dir > 0 else "←")
		elif id == "storm":
			var raining := weather != null and (weather.state == FluidWeather.State.STORM or weather.state == FluidWeather.State.BUILDUP)
			b.text = "Stop rain" if raining else "Storm"
		else:
			b.text = TOOL_TEXT[id]
		var sb := _style(Color(0.15, 0.38, 0.6, 0.95), Color(0.65, 0.9, 1.0)) if on else _style(Color(0.13, 0.17, 0.22, 0.92), Color(0.35, 0.45, 0.55))
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
	if _hint:
		_hint.text = HINTS.get(tool, "")

var _press_tool := ""

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenDrag:
		if e.index == _press_index and e.position.distance_to(_press_pos) >= 24.0:
			_hold_t = -1.0   # a drag (camera pan) is not a hold
		return
	if not (e is InputEventScreenTouch):
		return
	if e.canceled and e.index == _press_index:   # (taken away: neither a tap nor a hold)
		_press_index = -1
		_hold_t = -1.0
		return
	var vp := get_viewport_rect().size
	if e.position.y > vp.y - _bar_h or e.position.y < _hud_h:
		return
	if e.pressed:
		_press_pos = e.position
		_press_index = e.index
		_press_tool = tool
		_hold_done = false
		_hold_t = -1.0
		if tool != "" and _remove_prev.is_empty():
			var c := _screen_cell(e.position)
			if not _removal_cells(c).is_empty():
				_hold_t = 0.0
				_hold_cell = c
	elif e.index == _press_index:
		_press_index = -1
		_hold_t = -1.0
		if _hold_done:
			_hold_done = false
			get_viewport().set_input_as_handled()
			return
		# only a tap that began with this tool active builds (not the tap that picked the tool)
		if tool != "" and tool == _press_tool and e.position.distance_to(_press_pos) < 24.0 and not _pinch():
			var wp: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * (e.position as Vector2)
			var tc := WorldData.pos_to_cell(wp)
			apply_tool(tap_snap.call(tc) if tap_snap.is_valid() else tc)
			get_viewport().set_input_as_handled()

func _pinch() -> bool:
	return pinching.is_valid() and pinching.call()

func _screen_cell(p: Vector2) -> Vector2i:
	return WorldData.pos_to_cell(get_viewport().get_canvas_transform().affine_inverse() * p)

## Mark the structure at c for removal (the long-press gesture; a tap on the mark removes it).
func mark_remove(c: Vector2i) -> bool:
	var rem := _removal_cells(c)
	if rem.is_empty():
		return false
	_clear_pending()
	_remove_prev = rem
	_preview_t = 0.0
	_info_t = 0.0
	return true

## Apply the current tool at a cell. Returns true if something was built/removed.
func apply_tool(c: Vector2i) -> bool:
	var ok := false
	_toast.visible = false
	_toast_t = 0.0
	if tool == "":
		return false
	# a structure marked for removal: a second tap on it removes it, any other tap cancels
	if not _remove_prev.is_empty():
		var hit := false
		for p in _remove_prev:
			if absi(p.x - c.x) <= 1 and absi(p.y - c.y) <= 1:
				hit = true
		var cells := _remove_prev.duplicate()
		_remove_prev.clear()
		if hit:
			for q in cells:
				_remove_at(q)
			_fx.append({"cell": c, "t": 0.0, "ok": true})
			Game.emit_event("fluid_removed", {"tool": tool, "cell": c})
			return true
	# tapping an existing structure of this tool only says what it is: removing it is a separate,
	# deliberate gesture (hold on it), so a second tap on a seal can never open the nest by mistake
	var rem := _removal_cells(c)
	if not rem.is_empty():
		if single_tap_remove:   # scripted drivers: the old one-tap removal
			_clear_pending()
			_remove_prev = rem
			return apply_tool(c)
		_clear_pending()
		var what: String = {"seal": "Sealed: water stays out", "drain": "A cistern is here" if cistern_mode else "A drain is here", "slope": "A slope is here"}.get(tool, "Built")
		_info_text = what + "  (hold to remove)"
		_info_cell = rem[0]
		_info_t = 2.4
		return false
	var pending := false
	match tool:
		"seal":
			ok = _seal(c)
			pending = not _preview.is_empty()
		"drain":
			ok = _drain(c)
			pending = _drain_prev.x >= 0
		"slope":
			ok = _slope(c)
			pending = not _slope_prev.is_empty()
	if not pending:
		_fx.append({"cell": c, "t": 0.0, "ok": ok})
	if ok:
		placed.emit(tool, c)
		Game.emit_event("fluid_build", {"tool": tool, "cell": c})
	return ok

## Cells of the existing structure of the current tool's kind at (or right by) c, or [].
func _removal_cells(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	match tool:
		"seal":
			if world.get_tile(c) != Tiles.BUILT_WALL:
				return out
			# the whole connected seal
			var todo: Array[Vector2i] = [c]
			while not todo.is_empty() and out.size() < 32:
				var p: Vector2i = todo.pop_back()
				if out.has(p) or world.get_tile(p) != Tiles.BUILT_WALL:
					continue
				out.append(p)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					todo.append(p + d)
		"drain":
			for d in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)]:
				if sim.is_drain(c + d):
					out.append(c + d)
					break
		"slope":
			var o := _nearest_open(c)
			var dir := sim.gutter_dir(o) if o.x >= 0 else 0
			if dir == 0:
				return out
			var x := o.x
			while sim.gutter_dir(Vector2i(x - 1, o.y)) == dir:
				x -= 1
			while sim.gutter_dir(Vector2i(x, o.y)) == dir:
				out.append(Vector2i(x, o.y))
				x += 1
	return out

func _remove_at(q: Vector2i) -> void:
	if world.get_tile(q) == Tiles.BUILT_WALL:
		world.set_tile(q, Tiles.AIR)
	else:
		sim.remove_structure(q)

func _nearest_open(c: Vector2i) -> Vector2i:
	for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if world.is_open(c + d) and not (not_found.is_valid() and not_found.call(c + d)):
			return c + d
	return Vector2i(-1, -1)

## Open cells in a straight line through c along d (both ways), up to `lim` each way.
func _line(c: Vector2i, d: Vector2i, lim: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = [c]
	for s in [-1, 1]:
		var p: Vector2i = c + d * s
		var k := 0
		while k < lim and world.is_open(p):
			if s < 0:
				out.push_front(p)
			else:
				out.append(p)
			p += d * s
			k += 1
	return out

## The cells a seal tapped at c would fill: the shorter straight cut across the
## passage (floor-to-ceiling in a corridor, wall-to-wall in a shaft). Empty + reason if none.
func seal_span(c: Vector2i) -> Array:
	var o := _nearest_open(c)
	if o.x < 0:
		return [[], "Solid ground: tap inside a tunnel"]
	var lim := MAX_SEAL + 2
	var hz := _line(o, Vector2i(1, 0), lim)
	var vt := _line(o, Vector2i(0, 1), lim)
	var cut := vt if vt.size() <= hz.size() else hz
	if cut.size() > MAX_SEAL:
		if not sim.is_underground(o.x, o.y):
			return [[], "Open ground: seal a tunnel mouth instead"]
		return [[], "Too wide to seal here (max %d tiles)" % MAX_SEAL]
	for p in cut:
		if sim.is_drain(p) or sim.gutter_dir(p) != 0:
			return [[], "A drain or slope is in the way"]
	return [cut, ""]

func _seal(c: Vector2i) -> bool:
	# second tap on the previewed seal builds it
	if not _preview.is_empty():
		for p in _preview:
			if absi(p.x - c.x) <= 1 and absi(p.y - c.y) <= 1:
				var cells := _preview.duplicate()
				_preview.clear()
				for q in cells:
					world.set_tile(q, Tiles.BUILT_WALL)
				_builds.append({"cells": cells, "t": 0.0})
				return true
	var r := seal_span(c)
	var cut: Array = r[0]
	if cut.is_empty():
		_preview.clear()
		return _fail(c, r[1])
	_preview.clear()
	for p in cut:
		_preview.append(p)
	_preview_t = 0.0
	return false

func _drain(c: Vector2i) -> bool:
	# second tap on the ghost grate (or on the spot first tapped) builds it
	if _drain_prev.x >= 0:
		var g := _drain_prev
		var near_ghost := absi(g.x - c.x) <= 1 and c.y >= g.y - 2 and c.y <= g.y + 1
		var near_tap := absi(_drain_tap.x - c.x) <= 1 and absi(_drain_tap.y - c.y) <= 1
		_drain_prev = Vector2i(-1, -1)
		if _drain_side.y == 0:   # a shaft cistern: the ghost sits in the open shaft, any tap near it builds
			near_ghost = absi(g.x - c.x) <= 1 and absi(g.y - c.y) <= 1
		if near_ghost or near_tap:
			if not build_cost.is_empty() and not Game.can_afford(build_cost):
				return _fail(c, "Needs " + ", ".join(build_cost.keys().map(func(k): return "%d %s" % [build_cost[k], k])))
			if sim.add_drain(g, CISTERN_RATE if cistern_mode else FluidSim.DEFAULT_DRAIN_RATE):
				if not build_cost.is_empty():
					Game.spend(build_cost)
				sim.tank_dir[world.idx(g)] = _drain_side
				_builds.append({"cells": [g], "t": 0.0})
				return true
			return _fail(c, "Can't build a %s here" % ("cistern" if cistern_mode else "drain"))
	var o := _nearest_open(c)
	if o.x < 0:
		return _fail(c, "Solid ground: tap a tunnel floor")
	if shut_lake.is_valid() and shut_lake.call(o):
		return _fail(c, "No way into this lake yet: dig to it first")
	if cistern_mode:
		var side := shaft_side(o)
		if side.x != 0:
			# a shaft cistern: a catch grate across the shaft, its tank cut into the side wall
			if not sim.is_underground(o.x, o.y):
				return _fail(c, "Open ground: cisterns go in tunnels")
			for i in sim.drains:
				var d := Vector2i(i % world.width, i / world.width)
				if absi(d.x - o.x) <= 2 and absi(d.y - o.y) <= 3:
					return _fail(c, "Too close to another cistern")
			_drain_prev = o
			_drain_side = side
			_drain_tap = c
			_preview_t = 0.0
			return false
	_drain_side = Vector2i(0, 1)
	# settle onto the floor below the tap
	for _k in 8:
		if world.is_open(o + Vector2i(0, 1)):
			o.y += 1
		else:
			break
	if world.is_open(o + Vector2i(0, 1)):
		return _fail(c, "No floor here: tap just above a floor")
	if sim.is_drain(o):
		return _fail(c, "A drain is already here")
	if sim.gutter_dir(o) != 0:
		return _fail(c, "A slope is already here")
	if not sim.is_underground(o.x, o.y):
		return _fail(c, "Open ground: drains go on tunnel floors")
	# each drain needs its own patch of rock for its pipe and soak tank
	for i in sim.drains:
		var d := Vector2i(i % world.width, i / world.width)
		if absi(d.x - o.x) <= 2 and absi(d.y - o.y) <= 3:
			return _fail(c, "Too close to another drain")
	# the pipe runs down to a soak tank buried in the rock under the grate
	for d in range(1, 4):
		if world.is_open(o + Vector2i(0, d)):
			return _fail(c, "No solid rock under it for the soak tank")
	_drain_prev = o
	_drain_tap = c
	_preview_t = 0.0
	return false

## Cistern mode: an open cell in a vertical shaft (no floor right under it, open run at most 3 wide)
## whose side wall has solid rock for a tank: the direction of that wall (Vector2i(+-1, 0)), else zero.
func shaft_side(o: Vector2i) -> Vector2i:
	if not world.is_open(o) or not world.is_open(o + Vector2i.DOWN):
		return Vector2i.ZERO
	var l := o.x
	var r := o.x
	while world.is_open(Vector2i(l - 1, o.y)) and o.x - l < 4:
		l -= 1
	while world.is_open(Vector2i(r + 1, o.y)) and r - o.x < 4:
		r += 1
	if r - l + 1 > 3:
		return Vector2i.ZERO
	for d in [Vector2i(1, 0), Vector2i(-1, 0)]:
		var edge := Vector2i(r, o.y) if d.x > 0 else Vector2i(l, o.y)
		var ok := true
		for k in range(1, 4):
			for dy in [-1, 0, 1]:
				if not world.is_solid(edge + Vector2i(d.x * k, dy)):
					ok = false
		if ok:
			return d
	return Vector2i.ZERO

## Cistern mode: the cell a cistern tapped at c would sit on (snapped like the tool does), or (-1, -1).
func ghost_cell() -> Vector2i:
	return _drain_prev

## The cells a slope tapped at c would occupy, snapped down onto a floor: in a tunnel the
## trough lies on the floor; in a shaft it drops to the first row where a side tunnel's
## floor meets the shaft, so the water it catches has somewhere to go. [cells, reason].
func slope_span(c: Vector2i) -> Array:
	var o := _nearest_open(c)
	if o.x < 0:
		return [[], "Solid ground: tap inside a tunnel"]
	var found := false
	for _k in 14:
		var below_open := world.is_open(o + Vector2i(0, 1))
		if not below_open:
			found = true
			break
		# a side passage (the way the slope tips) whose floor is level with this row:
		# catch the water here and tip it in there
		var side_floor := false
		var sc := o + Vector2i(slope_dir, 0)
		for _j in MAX_SLOPE:
			if not world.is_open(sc):
				break
			if not world.is_open(sc + Vector2i(0, 1)):
				side_floor = true
				break
			sc.x += slope_dir
		if side_floor:
			found = true
			break
		o.y += 1
	if not found:
		return [[], "No floor below to set a slope on"]
	if sim.gutter_dir(o) != 0 or sim.is_drain(o):
		return [[], "A drain or slope is already here"]
	# the trough reaches back uphill to the wall, and forward downhill while it is
	# bridging a drop (it ends where the floor resumes)
	var cells: Array[Vector2i] = [o]
	var p := o - Vector2i(slope_dir, 0)
	while cells.size() < MAX_SLOPE and world.is_open(p) and sim.gutter_dir(p) == 0 and not sim.is_drain(p):
		cells.push_front(p)
		p.x -= slope_dir
	p = o + Vector2i(slope_dir, 0)
	while cells.size() < MAX_SLOPE and world.is_open(p) and world.is_open(p + Vector2i(0, 1)) and sim.gutter_dir(p) == 0 and not sim.is_drain(p):
		cells.append(p)
		p.x += slope_dir
	# a trough bridging a shaft reaches one tile onto the side tunnel's floor, so it visibly
	# hands its water into that tunnel (and is big enough to see)
	var bridged := false
	for q in cells:
		if world.is_open(q + Vector2i(0, 1)):
			bridged = true
	if bridged and cells.size() < MAX_SLOPE and world.is_open(p) and sim.gutter_dir(p) == 0 and not sim.is_drain(p) \
			and world.is_open(p + Vector2i(slope_dir, 0)):
		if slope_dir > 0:
			cells.append(p)
		else:
			cells.push_front(p)
	var low_end: Vector2i = cells[cells.size() - 1] if slope_dir > 0 else cells[0]
	if not world.is_open(low_end + Vector2i(slope_dir, 0)) and not world.is_open(low_end + Vector2i(0, 1)):
		return [[], "Water would have nowhere to go: flip it or move it"]
	if not world.is_open(o + Vector2i(0, 1)) and cells.size() == 1 and not world.is_open(o + Vector2i(slope_dir, 0)):
		return [[], "No room for a slope here"]
	return [cells, ""]

func _set_slope_preview(cells: Array) -> void:
	_slope_prev.clear()
	for q in cells:
		_slope_prev.append(q)
	_preview_t = 0.0
	_slope_path = _water_path(_slope_prev)

## Where water caught by these slope cells runs: down the trough, off its low end, then
## along the floor (or down a drop) for a few tiles. World-space points for the preview.
func _water_path(cells: Array[Vector2i]) -> PackedVector2Array:
	var ts := float(Tiles.TILE_SIZE)
	var pts := PackedVector2Array()
	if cells.is_empty():
		return pts
	var hi: Vector2i = cells[0] if slope_dir > 0 else cells[cells.size() - 1]
	var lo: Vector2i = cells[cells.size() - 1] if slope_dir > 0 else cells[0]
	# in a shaft, the path starts up in the falling water the trough will catch
	var mid := (cells[0] + cells[cells.size() - 1]) / 2
	var up := 0
	while up < 4 and world.is_open(Vector2i(hi.x, hi.y - up - 1)) and world.is_open(Vector2i(mid.x, hi.y - up - 1)):
		up += 1
	if up >= 2:
		pts.append(Vector2((hi.x + 0.5 + slope_dir * 0.4) * ts, (hi.y - up + 0.5) * ts))
	pts.append(Vector2((hi.x + 0.5) * ts, (hi.y + 0.15) * ts))
	pts.append(Vector2((lo.x + 0.5 + slope_dir * 0.5) * ts, (lo.y + 0.7) * ts))
	var p := lo + Vector2i(slope_dir, 0)
	var steps := 0
	while steps < 10 and world.is_open(p):
		if world.is_open(p + Vector2i(0, 1)):
			# a drop: it falls until it lands
			var q := p
			while world.is_open(q + Vector2i(0, 1)) and q.y - p.y < 8:
				q.y += 1
			pts.append(Vector2((p.x + 0.5) * ts, (p.y + 0.6) * ts))
			pts.append(Vector2((q.x + 0.5) * ts, (q.y + 0.85) * ts))
			break
		pts.append(Vector2((p.x + 0.5) * ts, (p.y + 0.85) * ts))
		p.x += slope_dir
		steps += 1
	return pts

func _slope(c: Vector2i) -> bool:
	# second tap on (or near) the ghost, or on the spot first tapped (the ghost may have
	# snapped down from there), or anywhere between the two, builds it
	if not _slope_prev.is_empty():
		var a: Vector2i = _slope_prev[0]
		var b: Vector2i = _slope_prev[_slope_prev.size() - 1]
		var zone := Rect2i(mini(a.x, _slope_tap.x) - 1, mini(a.y, _slope_tap.y) - 2, 0, 0)
		zone.end = Vector2i(maxi(b.x, _slope_tap.x) + 2, maxi(b.y, _slope_tap.y) + 2)
		if zone.has_point(c):
			var cells := _slope_prev.duplicate()
			_slope_prev.clear()
			for q in cells:
				sim.add_gutter(q, slope_dir)
			_builds.append({"cells": cells, "t": 0.0})
			return true
	var r := slope_span(c)
	if (r[0] as Array).is_empty():
		_slope_prev.clear()
		return _fail(c, r[1])
	_slope_tap = c
	_set_slope_preview(r[0])
	return false

## The nest-water chip and the drain tags: live numbers saying whether water is leaving.
func _update_status(delta: float) -> void:
	if status_rect.size.x <= 0.0 or _layer == null:
		return
	if _chip == null:
		_chip = _bubble(Color(0.05, 0.14, 0.22, 0.9), Color(0.45, 0.75, 1.0))
		_chip_label = _chip.get_child(0)
		_chip_label.add_theme_font_size_override("font_size", 22)
	if harm.is_valid():
		_update_icon(delta)
	elif _chip_t - delta <= 0.0:
		_chip_t = 0.5
		_update_chip()
	else:
		_chip_t -= delta
	_update_drain_tags()

## The flood icon (quiet mode): visible only while harm() reports damage; pulses; tap = focus.
func _update_icon(delta: float) -> void:
	if _icon == null:
		_icon = Control.new()
		_icon.mouse_filter = Control.MOUSE_FILTER_STOP
		_icon.draw.connect(_draw_icon)
		_icon.gui_input.connect(func(e: InputEvent) -> void:
			if ((e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed)) and not _harm.is_empty():
				flood_focus.emit(_harm.get("cell", Vector2i(-1, -1)))
				_icon.accept_event())
		_layer.add_child(_icon)
	_chip.visible = false
	_chip_t -= delta
	if _chip_t <= 0.0:
		_chip_t = 0.5
		_harm = harm.call() if sim.mass_underground() >= 3.0 else {}
	_icon_t += delta
	_icon.visible = not _harm.is_empty()
	if _icon.visible:
		var tag: String = _harm.get("tag", "")
		_icon.position = status_rect.position
		_icon.size = Vector2(72.0 + (EconDraw.text_width(tag, 22) + 16.0 if tag != "" else 0.0), 64.0)
		_icon.queue_redraw()

## Screen rect of the flood icon while it shows (callers keep their own taps off it).
func icon_rect() -> Rect2:
	return _icon.get_rect() if _icon != null and _icon.visible else Rect2()

func _draw_icon() -> void:
	var c := Vector2(32, 32)
	var pulse := 0.5 + 0.5 * sin(_icon_t * 5.0)
	var tag: String = _harm.get("tag", "")
	if tag != "":
		EconDraw.panel(_icon, Rect2(24, 12, _icon.size.x - 24, 40), Color(0.05, 0.12, 0.2, 0.88), 20, Color(0.45, 0.75, 1.0, 0.7), 2)
		EconDraw.text(_icon, Vector2(66, 32), tag, 22, Color(0.82, 0.93, 1.0), 4)
	_icon.draw_circle(c, 29, Color(0.04, 0.12, 0.2, 0.95))
	_icon.draw_arc(c, 29, 0, TAU, 32, Color(0.45, 0.78, 1.0).lerp(Color(1, 0.6, 0.4), pulse * 0.6), 3.0)
	# a water drop
	var pts := PackedVector2Array()
	for k in 17:
		var a := PI * k / 16.0
		pts.append(c + Vector2(0, 5) + Vector2(cos(a), sin(a)) * 11.0)
	pts.append(c + Vector2(0, -17))
	_icon.draw_colored_polygon(pts, Color(0.5, 0.8, 1.0))
	_icon.draw_circle(c + Vector2(-4, 6), 3.0, Color(0.9, 0.97, 1.0, 0.9))
	# alarm badge
	_icon.draw_circle(c + Vector2(19, -19), 10, Color(1.0, 0.45, 0.3, 0.75 + 0.25 * pulse))
	EconDraw.text_c(_icon, c + Vector2(19, -19), "!", 18, Color(0.15, 0.05, 0.02))

func _update_chip() -> void:
	var under := sim.mass_underground()
	if _under_prev >= 0.0:
		_net = lerpf(_net, (_under_prev - under) / 0.5, 0.35)
	_under_prev = under
	var drains := sim.drain_flow_total() * sim.time_scale
	var seep := sim.sump_flow() * sim.time_scale
	if under < 3.0:
		_chip.visible = false
	else:
		var l1 := "Flooded nest: %d water" % roundi(under)
		var l2 := ""
		if weather != null and weather.is_raining() and _net < 0.05:
			l2 = "Rising: rain is getting in"
		elif drains > 0.2 and sim.drain_room() > 1.0:
			# honest estimate: fast until the soak tanks are full, then only their seep
			var room := sim.drain_room(true)
			var fast := drains + seep
			var slow := (sim.drains.size() * FluidSim.DRAIN_SOAK + sim.sump_flow()) * sim.time_scale
			var eta := under / fast if under <= room else room / fast + (under - room) / maxf(slow, 0.05)
			l2 = "Drains %.1f/s · dry in ~%d:%02d" % [drains, int(eta) / 60, int(eta) % 60]
			if under > room + 5.0:
				l2 += "\nTanks will fill: more drains = faster"
		elif not sim.drains.is_empty() and sim.drain_room() < 1.0:
			var slow2 := (sim.drains.size() * FluidSim.DRAIN_SOAK + sim.sump_flow()) * sim.time_scale
			var eta3 := int(under / maxf(slow2, 0.05))
			l2 = "Drain tanks full: ~%d:%02d\nBuild another Drain" % [eta3 / 60, eta3 % 60]
		elif not sim.drains.is_empty() and seep > 0.01:
			var eta4 := int(under / seep)
			l2 = "Pools no drain reaches: ~%d:%02d\nPut a Drain in each pool" % [eta4 / 60, eta4 % 60]
		elif seep > 0.01:
			var eta2 := int(under / seep)
			l2 = "Soaking away slowly: ~%d:%02d\nFaster: Menu > Water > Drain" % [eta2 / 60, eta2 % 60]
		else:
			l2 = "Not draining!\nMenu > Water > Drain, at the lowest floor"
		_chip_label.text = l1 + "\n" + l2
		_chip.visible = true
		_chip.reset_size()
		_chip.position = status_rect.position

## Per-drain tags over each visible working drain.
func _update_drain_tags() -> void:
	var xf := get_viewport().get_canvas_transform()
	var vp := get_viewport_rect().size
	var n := 0
	for i in sim.drains:
		var c := Vector2i(i % world.width, i / world.width)
		var flow: float = sim.drain_flow.get(i, 0.0) * sim.time_scale
		var fill := sim.drain_fill(c)
		if flow < 0.1 and fill < 0.01:
			continue
		var sp: Vector2 = xf * (WorldData.cell_to_pos(c) + Vector2(0, -Tiles.TILE_SIZE * 1.6))
		if sp.x < 0 or sp.x > vp.x or sp.y < _hud_h or sp.y > vp.y - _bar_h:
			continue
		if n >= _drain_tags.size():
			var l := Label.new()
			l.add_theme_font_size_override("font_size", 22)
			l.add_theme_color_override("font_outline_color", Color(0, 0.05, 0.1, 0.95))
			l.add_theme_constant_override("outline_size", 6)
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_layer.add_child(l)
			_drain_tags.append(l)
		var tag := _drain_tags[n]
		n += 1
		if cistern_mode:
			tag.text = ("+%.1f/s · " % flow if flow >= 0.1 else "") + ("%d/%d" % [roundi(fill * sim.tank_cap), roundi(sim.tank_cap)] if fill < 0.98 else "FULL")
		else:
			tag.text = ("%.1f/s" % flow if flow >= 0.1 else "idle") + (" · tank %d%%" % roundi(fill * 100.0) if fill < 0.98 else " · tank full")
		tag.add_theme_color_override("font_color", Color(0.75, 0.93, 1.0) if fill < 0.98 else Color(1.0, 0.75, 0.5))
		tag.reset_size()
		tag.position = sp - Vector2(tag.size.x * 0.5, tag.size.y)
		tag.position.x = clampf(tag.position.x, 6.0, vp.x - tag.size.x - 6.0)
		tag.visible = true
	for k in range(n, _drain_tags.size()):
		_drain_tags[k].visible = false

func _process(delta: float) -> void:
	_update_status(delta)
	for f in _fx:
		f.t += delta
	_fx = _fx.filter(func(f): return f.t < 0.6)
	for f in _builds:
		f.t += delta
	_builds = _builds.filter(func(f): return f.t < 0.7)
	_preview_t += delta
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast.modulate.a = clampf(_toast_t / 0.4, 0.0, 1.0)
		if _toast_t <= 0.0:
			_toast.visible = false
	# a finger resting on a structure: the hold ring fills, then the structure is marked red
	if _pinch():
		_hold_t = -1.0
	if _hold_t >= 0.0 and _press_index >= 0:
		_hold_t += delta
		if _hold_t >= HOLD_REMOVE:
			_hold_t = -1.0
			if mark_remove(_hold_cell):
				_hold_done = true
	if _info_t > 0.0:
		_info_t -= delta
	if not _remove_prev.is_empty():
		var what: String = {"seal": "seal", "drain": "cistern" if cistern_mode else "drain", "slope": "slope"}.get(tool, "it")
		_place_bubble(_tip, _tip_label, "Tap the red mark to REMOVE this %s" % what, _remove_prev[0])
	elif _info_t > 0.0:
		_place_bubble(_tip, _tip_label, _info_text, _info_cell)
	elif _drain_prev.x >= 0 and tool == "drain":
		var cost_s := "" if build_cost.is_empty() else "  (" + ", ".join(build_cost.keys().map(func(k): return "%d %s" % [build_cost[k], k])) + ")"
		_place_bubble(_tip, _tip_label, ("Tap again: cistern holds %d water%s" % [roundi(sim.tank_cap), cost_s]) if cistern_mode else "Tap again to build a drain here", _drain_prev)
	elif not _preview.is_empty() and tool == "seal":
		_place_bubble(_tip, _tip_label, "Tap again to seal (%d tile%s)" % [_preview.size(), "" if _preview.size() == 1 else "s"], _preview[0])
	elif not _slope_prev.is_empty() and tool == "slope":
		_place_bubble(_tip, _tip_label, "Tap again to build: water turns %s" % ("right →" if slope_dir > 0 else "← left"), _slope_tap)
	else:
		_tip.visible = false
	queue_redraw()
	if _status and weather:
		_status.text = "%s   rain %d%%" % [weather.state_name(), roundi(weather.intensity * 100.0)]
		_stats_t -= delta
		if _stats_t <= 0.0:
			_stats_t = 0.1
			var under := sim.mass_underground()
			_stats.text = "Tunnel water %d   flooded cells %d   drained %d" % [roundi(under), sim.flooded_count, roundi(sim.total_drained)]
	if _buttons.has("storm"):
		var raining := weather.state == FluidWeather.State.STORM or weather.state == FluidWeather.State.BUILDUP
		var want := "Stop rain" if raining else "Storm"
		if _buttons["storm"].text != want:
			_buttons["storm"].text = want

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	# seal preview: ghost planks across the passage, pulsing, with wall anchors
	if not _preview.is_empty() and tool == "seal":
		var pulse := 0.5 + 0.5 * sin(_preview_t * 7.0)
		var r0 := Rect2(Vector2(_preview[0]) * ts, Vector2(ts, ts))
		for p in _preview:
			var r := Rect2(Vector2(p) * ts, Vector2(ts, ts))
			r0 = r0.merge(r)
			draw_rect(r, Color(0.95, 0.75, 0.45, 0.35 + 0.2 * pulse))
			draw_line(r.position + Vector2(0, ts * 0.5), r.position + Vector2(ts, ts * 0.5), Color(0.4, 0.25, 0.1, 0.6), 1.0)
		draw_rect(r0.grow(1.0), Color(1.0, 0.9, 0.6, 0.7 + 0.3 * pulse), false, 1.5)
		# anchors into the rock at both ends of the cut
		var vert := _preview.size() > 1 and _preview[0].x == _preview[1].x
		var a := r0.position
		var b := r0.end
		var col := Color(1.0, 0.9, 0.6, 0.9)
		if vert or _preview.size() == 1:
			draw_line(Vector2(a.x - 2, a.y), Vector2(b.x + 2, a.y), col, 2.5)
			draw_line(Vector2(a.x - 2, b.y), Vector2(b.x + 2, b.y), col, 2.5)
		else:
			draw_line(Vector2(a.x, a.y - 2), Vector2(a.x, b.y + 2), col, 2.5)
			draw_line(Vector2(b.x, a.y - 2), Vector2(b.x, b.y + 2), col, 2.5)
	if not _slope_prev.is_empty() and tool == "slope":
		_draw_slope_preview()
	if _drain_prev.x >= 0 and tool == "drain":
		if _drain_side.y == 0:
			_draw_shaft_preview()
		else:
			_draw_drain_preview()
	if not _remove_prev.is_empty():
		var pulse2 := 0.5 + 0.5 * sin(_preview_t * 8.0)
		var red := Color(1.0, 0.3, 0.25)
		for p in _remove_prev:
			var r := Rect2(Vector2(p) * ts, Vector2(ts, ts))
			draw_rect(r, Color(red, 0.25 + 0.2 * pulse2))
			draw_rect(r.grow(0.5), Color(red, 0.7 + 0.3 * pulse2), false, 1.5)
			draw_line(r.position + Vector2(3, 3), r.end - Vector2(3, 3), Color(1, 0.85, 0.8, 0.9), 1.6)
			draw_line(Vector2(r.end.x - 3, r.position.y + 3), Vector2(r.position.x + 3, r.end.y - 3), Color(1, 0.85, 0.8, 0.9), 1.6)
	if _hold_t > 0.08 and _press_index >= 0:
		var hp := WorldData.cell_to_pos(_hold_cell)
		var k0 := clampf(_hold_t / HOLD_REMOVE, 0.0, 1.0)
		draw_arc(hp, ts * 1.3, 0, TAU, 28, Color(0, 0, 0, 0.45), 3.0)
		draw_arc(hp, ts * 1.3, -PI * 0.5, -PI * 0.5 + TAU * k0, 28, Color(1.0, 0.4, 0.3, 0.95), 2.5)
	for f in _builds:
		var k: float = f.t / 0.7
		for p in f.cells:
			var r := Rect2(Vector2(p) * ts, Vector2(ts, ts)).grow(1.0 + k * 2.0)
			draw_rect(r, Color(1, 0.95, 0.8, (1.0 - k) * 0.8), false, 1.5)
			draw_rect(Rect2(Vector2(p) * ts, Vector2(ts, ts)), Color(1, 1, 0.9, (1.0 - k) * 0.45))
	for f in _fx:
		var k: float = f.t / 0.6
		var p := WorldData.cell_to_pos(f.cell)
		var col := Color(0.6, 0.95, 1.0, 1.0 - k) if f.ok else Color(1.0, 0.35, 0.3, 1.0 - k)
		draw_arc(p, ts * (0.6 + k * 1.6), 0, TAU, 24, col, 2.0)
		if not f.ok:
			draw_line(p - Vector2(4, 4), p + Vector2(4, 4), col, 2.0)
			draw_line(p - Vector2(4, -4), p + Vector2(4, -4), col, 2.0)

## Ghost drain at its snapped spot: grate on the floor, the pipe and the buried soak tank
## outlined in the rock below, and a ring at the tap spot when the ghost snapped down.
func _draw_drain_preview() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var pulse := 0.5 + 0.5 * sin(_preview_t * 7.0)
	var gold := Color(1.0, 0.92, 0.65, 0.95)
	var c := _drain_prev
	var x0 := c.x * ts
	var fy := (c.y + 1) * ts
	var grate := Rect2(x0 - 3.0, fy - 3.5, ts + 6.0, 4.5)
	draw_rect(grate, Color(0.75, 0.8, 0.85, 0.45 + 0.3 * pulse))
	for k in 4:
		var gx := grate.position.x + 2.0 + k * (grate.size.x - 4.0) / 3.0
		draw_line(Vector2(gx, grate.position.y), Vector2(gx, grate.end.y), Color(0.2, 0.22, 0.25, 0.8), 1.0)
	draw_rect(grate.grow(1.0), gold, false, 1.5)
	var pipe := Rect2(x0 + 3, fy, ts - 6, ts * 1.2)
	draw_rect(pipe, Color(gold, 0.18 + 0.15 * pulse))
	draw_rect(pipe, Color(gold, 0.7), false, 1.0)
	var tank := Rect2(x0 - ts * 0.3, pipe.end.y, ts * 1.6, ts * 1.4)
	draw_rect(tank, Color(gold, 0.12 + 0.12 * pulse))
	draw_rect(tank, Color(gold, 0.7), false, 1.2)
	var tapc := WorldData.cell_to_pos(_drain_tap)
	if _drain_tap.y < c.y - 1:
		draw_arc(tapc, ts * (0.9 + 0.15 * pulse), 0, TAU, 24, gold, 2.0)
		draw_line(tapc + Vector2(0, ts), Vector2(tapc.x, grate.position.y - 3.0), Color(gold, 0.7), 1.5)

## Ghost shaft cistern: a catch grate across the shaft, a pipe into the side wall and the tank in the rock.
func _draw_shaft_preview() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var pulse := 0.5 + 0.5 * sin(_preview_t * 7.0)
	var gold := Color(1.0, 0.92, 0.65, 0.95)
	var r := FluidWaterPlay.shaft_rects(world, _drain_prev, _drain_side)
	var grate: Rect2 = r[0]
	var tank: Rect2 = r[1]
	draw_rect(grate, Color(0.75, 0.8, 0.85, 0.45 + 0.3 * pulse))
	draw_rect(grate.grow(1.0), gold, false, 1.5)
	draw_rect(tank, Color(0.4, 0.7, 1.0, 0.14 + 0.12 * pulse))
	draw_rect(tank, Color(gold, 0.8), false, 1.4)
	# falling drops caught by the grate and run into the tank
	for k in 3:
		var ph := fposmod(_preview_t * 0.9 + k * 0.33, 1.0)
		var x := lerpf(grate.position.x + 3.0, grate.end.x - 3.0, (k + 0.5) / 3.0)
		draw_circle(Vector2(x, grate.position.y - ts * 1.5 * (1.0 - ph)), 1.6, Color(0.7, 0.9, 1.0, 0.9 * ph))

## Ghost trough at its snapped spot, tilted the way it will be built, with water drops
## running along the path the caught water will take. If the ghost snapped away from the
## tap, a pulsing ring marks the tap spot (tapping there builds too) and an arrow leads
## from it down to the ghost.
func _draw_slope_preview() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var pulse := 0.5 + 0.5 * sin(_preview_t * 7.0)
	var a: Vector2i = _slope_prev[0]
	var b: Vector2i = _slope_prev[_slope_prev.size() - 1]
	var hi := a.y * ts + ts * 0.2
	var lo := a.y * ts + ts * 0.85
	var xl := a.x * ts
	var xr := (b.x + 1) * ts
	var yl := hi if slope_dir > 0 else lo
	var yr := lo if slope_dir > 0 else hi
	var gold := Color(1.0, 0.92, 0.65, 0.95)
	# the build zone: the ghost and the tap spot, one big target
	var tapc := WorldData.cell_to_pos(_slope_tap)
	if _slope_tap.y < a.y - 1:
		var top := tapc.y
		var zone := Rect2(Vector2(minf(xl, tapc.x - ts) - 3.0, top - ts * 1.2), Vector2.ZERO)
		zone.end = Vector2(maxf(xr, tapc.x + ts) + 3.0, lo + ts * 0.9)
		draw_rect(zone, Color(1.0, 0.9, 0.6, 0.07 + 0.05 * pulse))
		draw_rect(zone, Color(1.0, 0.9, 0.6, 0.35 + 0.25 * pulse), false, 1.2)
		draw_arc(tapc, ts * (0.9 + 0.15 * pulse), 0, TAU, 28, gold, 2.0)
		draw_circle(tapc, 2.5, gold)
		# arrow: the slope drops from the finger down to the floor it snaps to
		var y0 := tapc.y + ts * 1.1
		var y1 := hi - 5.0
		var n := maxi(1, int((y1 - y0) / 5.0))
		for j in n:
			if j % 2 == 0:
				draw_line(Vector2(tapc.x, lerpf(y0, y1, float(j) / n)), Vector2(tapc.x, lerpf(y0, y1, float(j + 1) / n)), Color(gold, 0.8), 1.6)
		draw_colored_polygon(PackedVector2Array([Vector2(tapc.x, y1 + 3.0), Vector2(tapc.x - 4.0, y1 - 3.0), Vector2(tapc.x + 4.0, y1 - 3.0)]), gold)
	# the ghost plank, full size and thickness
	var th := 7.0
	var wood := Color(0.95, 0.75, 0.45, 0.55 + 0.3 * pulse)
	draw_colored_polygon(PackedVector2Array([Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, yr + th), Vector2(xl, yl + th)]), wood)
	draw_polyline(PackedVector2Array([Vector2(xl, yl), Vector2(xr, yr), Vector2(xr, yr + th), Vector2(xl, yl + th), Vector2(xl, yl)]), gold, 1.5)
	# the high end's back lip
	var hx := xl if slope_dir > 0 else xr
	draw_line(Vector2(hx, hi - 7), Vector2(hx, hi + th), gold, 2.5)
	# the water's path: a dashed line with drops travelling along it and an arrowhead
	if _slope_path.size() < 2:
		return
	var col := Color(0.55, 0.85, 1.0, 0.85)
	var total := 0.0
	for k in range(1, _slope_path.size()):
		total += _slope_path[k].distance_to(_slope_path[k - 1])
	for k in range(1, _slope_path.size()):
		var p0 := _slope_path[k - 1]
		var p1 := _slope_path[k]
		var n := maxi(1, int(p0.distance_to(p1) / 5.0))
		for j in n:
			if j % 2 == 0:
				draw_line(p0.lerp(p1, float(j) / n), p0.lerp(p1, float(j + 1) / n), Color(col, 0.7), 2.2)
	for d in 4:
		var f := fposmod(_preview_t * 0.5 + d * 0.25, 1.0) * total
		var acc := 0.0
		for k in range(1, _slope_path.size()):
			var seg := _slope_path[k].distance_to(_slope_path[k - 1])
			if acc + seg >= f:
				var p := _slope_path[k - 1].lerp(_slope_path[k], (f - acc) / maxf(seg, 0.01))
				draw_circle(p, 2.8, Color(0.75, 0.93, 1.0, 0.95))
				break
			acc += seg
	var e := _slope_path[_slope_path.size() - 1]
	var dv := (e - _slope_path[_slope_path.size() - 2]).normalized()
	var nv := Vector2(-dv.y, dv.x)
	draw_colored_polygon(PackedVector2Array([e + dv * 5.0, e - dv * 4.0 + nv * 4.5, e - dv * 4.0 - nv * 4.5]), col)
