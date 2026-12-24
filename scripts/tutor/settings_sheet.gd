class_name SliceSettings
extends Control
## Menu > Settings: switches for the Queen's tips, sound, vibration, motion, the text
## size, the game speed, Help, and replay every tip. In a short window the list scrolls. Everything is saved
## at once (GameSettings, user://settings.cfg), so a returning player's choice sticks.

const ACCENT := UiColors.LILAC
const ROW_H := 84.0
const HEAD_H := 92.0
const H := 840.0
const MAX_W := 700.0
## id, name, what it does
const TOGGLES := [
	["tips", "The Queen's guidance", "Short tutorials, first time only"],
	["sound", "Sound", "Bites, chimes and rumbles"],
	["vibration", "Vibration", "A buzz on a PERFECT bite"],
	["motion", "Motion", "Shake, flashes, pulses, slides"],
]

signal text_resized   ## the whole interface is drawn at another size from now on
signal closed

var help: SliceHelp        ## the Help page, over this sheet while it shows

var top := 112.0           ## the top bar's lower edge: the sheet never starts above it

var _open := false
var _list: Control         ## everything under the title; it scrolls when the window is short
var _scroll := 0.0
var _drag := 0.0           ## how far the finger on the sheet has moved
var _pace := RedrawPace.new()
var _swallow := {}
var _touch_seen := false   ## a real touchscreen: its emulated mouse twins are ignored
var _open_frame := -100   ## frame the sheet opened: the Menu tap that opened it is still in flight
var _mouse_down := false   ## the mouse press began while the sheet was open (the opening click's release isn't a tap)
var _flash := {}        ## button id -> real time pressed
var _t := 0.0
var _replayed := -9.0   ## when "Replay all tips" was tapped (the button answers itself)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list = Control.new()
	_list.clip_contents = true
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.draw.connect(_draw_list)
	add_child(_list)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func open() -> void:
	_open = true
	_open_frame = Engine.get_process_frames()
	_mouse_down = false
	_swallow.clear()
	_scroll = 0.0
	visible = true
	queue_redraw()

func close() -> void:
	if help != null and help.visible:   # Back leaves Help first
		help.leave()
		return
	if _open:
		_open = false
		visible = false
		closed.emit()

func is_open() -> bool:
	return _open

## In the middle of the screen, whatever its shape; it stops growing on a wide one and at a short one's edges.
func _panel() -> Rect2:
	var w := minf(size.x - 32.0, MAX_W)
	var h := minf(H, size.y - top - 24.0)
	return Rect2((size.x - w) * 0.5, maxf((size.y - h) * 0.5, top + 12.0), w, h)

func _scroll_max() -> float:
	return H - _panel().size.y

## The part of the sheet the list shows through.
func _window() -> Rect2:
	var p := _panel()
	return Rect2(p.position + Vector2(3.0, HEAD_H), p.size - Vector2(6.0, HEAD_H + 6.0))

## Where every control is on the screen, scrolled.
func _rects() -> Dictionary:
	var p := _panel()
	var x := p.position.x + 28
	var w := p.size.x - 56
	var out := {}
	var y := p.position.y + HEAD_H - _scroll
	for t: Array in TOGGLES:   # the whole row flips its switch, not only the pill
		out[t[0]] = Rect2(x - 12, y, w + 24, ROW_H)
		y += ROW_H
	y += 50
	for q: Array in [["text", GameSettings.TEXT_NAMES.size()], ["speed", GameSettings.SPEEDS.size()]]:
		var n: int = q[1]
		var sw := (w - 12.0 * (n - 1)) / n
		for i in n:
			out["%s%d" % [q[0], i]] = Rect2(x + i * (sw + 12.0), y, sw, 84)
		y += 84 + 52
	y -= 26
	out["help"] = Rect2(x, y, (w - 16.0) * 0.5, 84)
	out["replay"] = Rect2(x + (w + 16.0) * 0.5, y, (w - 16.0) * 0.5, 84)
	return out

func _x_rect() -> Rect2:
	var p := _panel()
	return Rect2(p.end.x - 28.0 - 68.0, p.position.y + 12.0, 72, 72)

func _is_on(id: String) -> bool:
	match id:
		"tips": return GameSettings.tutorials
		"sound": return GameSettings.sound
		"vibration": return GameSettings.vibration
	return GameSettings.motion

func _input(e: InputEvent) -> void:
	if not _open or help.visible:
		return
	e = make_input_local(e)
	if e is InputEventScreenTouch:
		_touch_seen = true
		get_viewport().set_input_as_handled()
		if e.pressed and Engine.get_process_frames() - _open_frame > 1:
			_swallow[e.index] = true
			_drag = 0.0
		elif _swallow.has(e.index):
			_swallow.erase(e.index)
			_tap(e.position)
	elif e is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		if _swallow.has(e.index):
			_scroll_by(-e.relative.y)
	elif e is InputEventMouseMotion and _mouse_down and not _touch_seen:
		_scroll_by(-e.relative.y)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		if _touch_seen:
			return
		if e.pressed and Engine.get_process_frames() - _open_frame > 1:
			_mouse_down = true
			_drag = 0.0
		elif _mouse_down:
			_mouse_down = false
			_tap(e.position)

func _scroll_by(d: float) -> void:
	_drag += absf(d)
	_scroll = clampf(_scroll + d, 0.0, _scroll_max())

func _tap(p: Vector2) -> void:
	if _drag > 14.0 and _scroll_max() > 0.0:   # that was a scroll
		return
	if _x_rect().grow(6).has_point(p):
		close()
		return
	var rs := _rects()
	for id: String in rs:
		if (rs[id] as Rect2).grow(6).has_point(p) and _window().has_point(p):
			_flash[id] = _t
			match id:
				"tips":
					GameSettings.set_tutorials(not GameSettings.tutorials)
				"sound", "vibration", "motion":
					GameSettings.toggle(id)
				"replay":
					GameSettings.replay_tips()
					_replayed = _t
				"help":
					help.top = top
					help.open()
				_:
					if id.begins_with("text"):
						GameSettings.set_text(int(id.trim_prefix("text")))
						text_resized.emit()
						_scroll = clampf(_scroll, 0.0, _scroll_max())
					else:
						GameSettings.set_speed(int(id.trim_prefix("speed")))
			queue_redraw()
			return
	if not _panel().has_point(p):
		close()

func _process(delta: float) -> void:
	if _open:
		_t += delta / maxf(Engine.time_scale, 0.001)
		var w := _window()
		_list.position = w.position
		_list.size = w.size
		if _pace.due(_t < 0.3 or not _swallow.is_empty() or _flash.values().any(func(at: float) -> bool: return _t - at < 0.3)):
			queue_redraw()
			_list.queue_redraw()

func _draw() -> void:
	if not _open:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var p := _panel()
	EconDraw.panel(self, p, Color(UiColors.SHEET, 0.97), UiShape.SHEET, Color(ACCENT, 0.7), 3, 10)
	EconDraw.text(self, p.position + Vector2(28, 50), "Settings", UiType.TITLE, UiColors.TEXT, 5)
	EconDraw.close_x(self, _x_rect())
	if _scroll_max() > 0.0:
		draw_line(Vector2(p.position.x + 20.0, p.position.y + HEAD_H - 2.0), Vector2(p.end.x - 20.0, p.position.y + HEAD_H - 2.0), Color(ACCENT, 0.35), 2.0)

func _draw_list() -> void:
	if not _open:
		return
	_list.draw_set_transform(-_list.position)
	var p := _panel()
	var rs := _rects()
	for t: Array in TOGGLES:
		_draw_toggle(rs[t[0]], t[0], t[1], t[2])
	_draw_choice(rs, "text", "Text size", GameSettings.TEXT_NAMES, GameSettings.text_size)
	_draw_choice(rs, "speed", "Game speed", GameSettings.SPEED_NAMES, GameSettings.speed_i)
	var hr: Rect2 = rs.help
	EconDraw.panel(_list, hr, _fl("help", Color(1, 1, 1, 0.07)), UiShape.CARD, Color(UiColors.GOLD, 0.8), 2)
	EconDraw.text_c(_list, hr.get_center(), "Help", UiType.LABEL, UiColors.TEXT, 3)
	var rr: Rect2 = rs.replay
	EconDraw.panel(_list, rr, _fl("replay", Color(1, 1, 1, 0.07)), UiShape.CARD, Color(1, 1, 1, 0.3), 2)
	var done := _t - _replayed < 2.5
	var rt := "Tips start over" if done else "Replay all tips"
	EconDraw.text_c(_list, rr.get_center(), rt, EconDraw.fit(rt, UiType.LABEL, rr.size.x - 24.0), UiColors.GOLD if done else UiColors.TEXT, 3)
	if _scroll < _scroll_max() - 4.0:   # more below
		var c := Vector2(p.get_center().x, p.end.y - 22.0)
		_list.draw_rect(Rect2(p.position.x, p.end.y - 40.0, p.size.x, 40.0), Color(UiColors.SHEET, 0.8))
		_list.draw_colored_polygon(PackedVector2Array([c + Vector2(-18, -8), c + Vector2(18, -8), c + Vector2(0, 8)]), UiColors.HONEY)

func _draw_choice(rs: Dictionary, key: String, title: String, names: Array[String], chosen: int) -> void:
	var r0: Rect2 = rs[key + "0"]
	EconDraw.text(_list, Vector2(r0.position.x, r0.position.y - 26), title, UiType.LABEL, UiColors.TEXT, 4)
	for i in names.size():
		var r: Rect2 = rs["%s%d" % [key, i]]
		var sel := i == chosen
		EconDraw.panel(_list, r, _fl("%s%d" % [key, i], Color(ACCENT, 0.9) if sel else Color(1, 1, 1, 0.07)), UiShape.CARD, Color(ACCENT, 0.6), 0 if sel else 2)
		EconDraw.text_c(_list, r.get_center(), names[i], UiType.LABEL, UiColors.INK if sel else UiColors.TEXT, 0 if sel else 3)

func _draw_toggle(row: Rect2, id: String, title: String, sub: String) -> void:
	var x := row.position.x + 12.0
	var cy := row.get_center().y
	var on := _is_on(id)
	EconDraw.text(_list, Vector2(x, cy - 15), title, UiType.LABEL, UiColors.TEXT, 4)
	EconDraw.text(_list, Vector2(x, cy + 18), sub, EconDraw.fit(sub, UiType.BODY, row.size.x - 190.0), UiColors.MUTED, 3)
	var tr := Rect2(row.end.x - 12.0 - 150.0, cy - 32.0, 150.0, 64.0)
	EconDraw.panel(_list, tr, _fl(id, UiColors.LEAF if on else UiColors.STONE), UiShape.PILL)
	_list.draw_circle(Vector2(tr.end.x - 32 if on else tr.position.x + 32, cy), 24, UiColors.TEXT)
	EconDraw.text_c(_list, Vector2(tr.position.x + 56 if on else tr.end.x - 56, cy), "ON" if on else "OFF", UiType.LEAD, UiColors.SHEET if on else Color(1, 1, 1, 0.9), 0)

func _fl(id: String, c: Color) -> Color:
	var k := clampf(1.0 - (_t - float(_flash.get(id, -9.0))) / 0.2, 0.0, 1.0)
	return c.lerp(Color(1, 1, 1, 0.5), k)
