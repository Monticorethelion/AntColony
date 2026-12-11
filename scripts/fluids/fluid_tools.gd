class_name FluidTools
extends Node2D
## Touch tools for water engineering + the fluids HUD.
##  Seal   - tap a tunnel: built wall across its width (tap a seal again to remove it)
##  Drain  - tap a floor: drain grate that swallows water (tap again to remove)
##  Gutter - tap open space: sloped channel pushing water sideways; tap the button
##           again to flip its direction (tap a gutter to remove it)
##  Storm  - start / stop a rainstorm
## Lives in world space (draws placement feedback); the UI sits on its own CanvasLayer.

signal placed(tool: String, cell: Vector2i)

var world: WorldData
var sim: FluidSim
var weather: FluidWeather
var tool := ""
var gutter_dir := 1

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

const TOOL_TEXT := {"seal": "Seal", "drain": "Drain", "gutter": "Gutter"}
const HINTS := {
	"": "Pick a tool, then tap the tunnels",
	"seal": "Tap a tunnel to wall it off",
	"drain": "Tap a low floor to put a drain",
	"gutter": "Tap to place a gutter (tap button to flip)",
}

func setup(wd: WorldData, s: FluidSim, wx: FluidWeather) -> void:
	world = wd
	sim = s
	weather = wx
	_build_ui()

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
	for id in ["seal", "drain", "gutter", "storm"]:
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
	elif id == "gutter" and tool == "gutter":
		gutter_dir = -gutter_dir
	else:
		tool = "" if tool == id else id
	_refresh_buttons()

func _refresh_buttons() -> void:
	for id in _buttons:
		var b: Button = _buttons[id]
		var on: bool = id == tool
		if id == "gutter":
			b.text = "Gutter " + ("→" if gutter_dir > 0 else "←")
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

func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch):
		return
	var vp := get_viewport_rect().size
	if e.position.y > vp.y - _bar_h or e.position.y < _hud_h:
		return
	if e.pressed:
		_press_pos = e.position
		_press_index = e.index
	elif e.index == _press_index:
		_press_index = -1
		if tool != "" and e.position.distance_to(_press_pos) < 24.0:
			var wp: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * (e.position as Vector2)
			apply_tool(WorldData.pos_to_cell(wp))
			get_viewport().set_input_as_handled()

## Apply the current tool at a cell. Returns true if something was built/removed.
func apply_tool(c: Vector2i) -> bool:
	var ok := false
	match tool:
		"seal":
			ok = _seal(c)
		"drain":
			ok = _drain(c)
		"gutter":
			ok = _gutter(c)
	_fx.append({"cell": c, "t": 0.0, "ok": ok})
	if ok:
		placed.emit(tool, c)
		Game.emit_event("fluid_build", {"tool": tool, "cell": c})
	return ok

func _nearest_open(c: Vector2i) -> Vector2i:
	if world.is_open(c):
		return c
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if world.is_open(c + d):
			return c + d
	return Vector2i(-1, -1)

func _seal(c: Vector2i) -> bool:
	if world.get_tile(c) == Tiles.BUILT_WALL:
		# remove the whole seal row
		var x := c.x
		while world.get_tile(Vector2i(x - 1, c.y)) == Tiles.BUILT_WALL:
			x -= 1
		while world.get_tile(Vector2i(x, c.y)) == Tiles.BUILT_WALL:
			world.set_tile(Vector2i(x, c.y), Tiles.AIR)
			x += 1
		return true
	c = _nearest_open(c)
	if c.x < 0:
		return false
	# span the tunnel's width in this row (up to 3 cells either side)
	var x0 := c.x
	var x1 := c.x
	while x0 > c.x - 4 and world.is_open(Vector2i(x0 - 1, c.y)):
		x0 -= 1
	while x1 < c.x + 4 and world.is_open(Vector2i(x1 + 1, c.y)):
		x1 += 1
	var cells: Array[Vector2i] = [c]
	if x1 - x0 + 1 <= 5:  # wider than 5 is not a tunnel mouth: seal just the tapped cell
		cells.clear()
		for x in range(x0, x1 + 1):
			cells.append(Vector2i(x, c.y))
	for p in cells:
		sim.remove_structure(p)
		world.set_tile(p, Tiles.BUILT_WALL)
	return true

func _drain(c: Vector2i) -> bool:
	if sim.is_drain(c):
		return sim.remove_structure(c)
	c = _nearest_open(c)
	if c.x < 0:
		return false
	# settle onto the floor below the tap
	for _k in 8:
		if world.is_open(c + Vector2i(0, 1)):
			c.y += 1
		else:
			break
	return sim.add_drain(c)

func _gutter(c: Vector2i) -> bool:
	if sim.gutter_dir(c) != 0:
		return sim.remove_structure(c)
	c = _nearest_open(c)
	if c.x < 0:
		return false
	return sim.add_gutter(c, gutter_dir)

func _process(delta: float) -> void:
	for f in _fx:
		f.t += delta
	_fx = _fx.filter(func(f): return f.t < 0.6)
	queue_redraw()
	if _status and weather:
		_status.text = "%s   rain %d%%" % [weather.state_name(), roundi(weather.intensity * 100.0)]
		if Engine.get_process_frames() % 10 == 0:
			var under := sim.mass_underground()
			_stats.text = "Tunnel water %d   flooded cells %d   drained %d" % [roundi(under), sim.flooded_count, roundi(sim.total_drained)]
	if _buttons.has("storm"):
		var raining := weather.state == FluidWeather.State.STORM or weather.state == FluidWeather.State.BUILDUP
		var want := "Stop rain" if raining else "Storm"
		if _buttons["storm"].text != want:
			_buttons["storm"].text = want

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for f in _fx:
		var k: float = f.t / 0.6
		var p := WorldData.cell_to_pos(f.cell)
		var col := Color(0.6, 0.95, 1.0, 1.0 - k) if f.ok else Color(1.0, 0.35, 0.3, 1.0 - k)
		draw_arc(p, ts * (0.6 + k * 1.6), 0, TAU, 24, col, 2.0)
		if not f.ok:
			draw_line(p - Vector2(4, 4), p + Vector2(4, 4), col, 2.0)
			draw_line(p - Vector2(4, -4), p + Vector2(4, -4), col, 2.0)
