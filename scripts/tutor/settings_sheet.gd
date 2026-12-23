class_name SliceSettings
extends Control
## Menu > Settings: the Queen's tips on/off, replay every tip, Read aloud, and the game speed. Everything is saved
## at once (GameSettings, user://settings.cfg), so a returning player's choice sticks.

const ACCENT := Color("c9b8ff")
const ROW_H := 96.0

var _open := false
var _swallow := {}
var _touch_seen := false   ## a real touchscreen: its emulated mouse twins are ignored
var _open_frame := -100   ## frame the sheet opened: the Menu tap that opened it is still in flight
var _mouse_down := false   ## the mouse press began while the sheet was open (the opening click's release isn't a tap)
var _flash := {}        ## button id -> real time pressed
var _t := 0.0
var _no_voice := -9.0   ## when Read aloud was tapped on a phone without an English voice

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func open() -> void:
	_open = true
	_open_frame = Engine.get_process_frames()
	_mouse_down = false
	_swallow.clear()
	visible = true
	queue_redraw()

func close() -> void:
	_open = false
	visible = false

func is_open() -> bool:
	return _open

func _panel() -> Rect2:
	return Rect2(28, 247, size.x - 56, 706)

func _rects() -> Dictionary:
	var p := _panel()
	var x := p.position.x + 28
	var w := p.size.x - 56
	var out := {}
	out["tips"] = Rect2(x + w - 200, p.position.y + 110, 200, 76)
	out["replay"] = Rect2(x, p.position.y + 110 + ROW_H + 10, w, 76)
	out["aloud"] = Rect2(x + w - 200, p.position.y + 110 + (ROW_H + 10) * 2, 200, 76)
	var sy := p.position.y + 110 + (ROW_H + 10) * 3 + 54
	var n := GameSettings.SPEEDS.size()
	var sw := (w - 12.0 * (n - 1)) / n
	for i in n:
		out["speed%d" % i] = Rect2(x + i * (sw + 12.0), sy, sw, 76)
	out["close"] = Rect2(p.get_center().x - 130, p.end.y - 28 - 76, 260, 76)
	return out

func _input(e: InputEvent) -> void:
	if not _open:
		return
	if e is InputEventScreenTouch:
		_touch_seen = true
		get_viewport().set_input_as_handled()
		if e.pressed and Engine.get_process_frames() - _open_frame > 1:
			_swallow[e.index] = true
		elif _swallow.has(e.index):
			_swallow.erase(e.index)
			_tap(e.position)
	elif e is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		if _touch_seen:
			return
		if e.pressed and Engine.get_process_frames() - _open_frame > 1:
			_mouse_down = true
		elif _mouse_down:
			_mouse_down = false
			_tap(e.position)

func _tap(p: Vector2) -> void:
	var rs := _rects()
	for id: String in rs:
		if (rs[id] as Rect2).grow(6).has_point(p):
			_flash[id] = _t
			match id:
				"tips":
					GameSettings.set_tutorials(not GameSettings.tutorials)
				"replay":
					GameSettings.replay_tips()
					MsgLine.say("Your Queen will guide you again", MsgLine.HIGH, 2.6, Color("f2c544"), "check")
				"aloud":
					if GameSettings.read_aloud or Speech.available():
						GameSettings.set_read_aloud(not GameSettings.read_aloud)
						Speech.hush()
						Speech.say("Read aloud is on. Tap once to hear what something is, tap it again to use it.")
					else:
						_no_voice = _t
				"close":
					close()
				_:
					GameSettings.set_speed(int(id.trim_prefix("speed")))
			queue_redraw()
			return
	if not _panel().has_point(p):
		close()

func _process(delta: float) -> void:
	if _open:
		_t += delta / maxf(Engine.time_scale, 0.001)
		queue_redraw()

func _draw() -> void:
	if not _open:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var p := _panel()
	EconDraw.panel(self, p, Color(0.08, 0.06, 0.05, 0.97), 24, Color(ACCENT, 0.7), 3, 10)
	EconDraw.text(self, p.position + Vector2(28, 50), "Settings", 36, Color(1, 0.94, 0.86), 5)
	var rs := _rects()
	_draw_toggle("tips", rs.tips, GameSettings.tutorials, "The Queen's guidance", "Short tutorials, first time only")
	_draw_toggle("aloud", rs.aloud, GameSettings.read_aloud, "Read aloud", "No English voice on this phone" if _t - _no_voice < 4.0 else "One tap names it, two taps use it")
	# replay
	var rr: Rect2 = rs.replay
	EconDraw.panel(self, rr, _fl("replay", Color(1, 1, 1, 0.07)), 18, Color(1, 1, 1, 0.3), 2)
	EconDraw.text_c(self, rr.get_center(), "Replay all tips", 26, Color(1, 0.94, 0.86), 3)
	# speed
	var s0: Rect2 = rs.speed0
	EconDraw.text(self, Vector2(p.position.x + 28, s0.position.y - 30), "Game speed", 28, Color(1, 0.94, 0.86), 4)
	for i in GameSettings.SPEEDS.size():
		var r: Rect2 = rs["speed%d" % i]
		var sel := i == GameSettings.speed_i
		EconDraw.panel(self, r, _fl("speed%d" % i, Color(ACCENT, 0.9) if sel else Color(1, 1, 1, 0.07)), 18, Color(ACCENT, 0.6), 0 if sel else 2)
		EconDraw.text_c(self, r.get_center(), GameSettings.SPEED_NAMES[i], 26, Color(0.1, 0.07, 0.12) if sel else Color(1, 0.94, 0.86), 0 if sel else 3)
	# close
	var cr: Rect2 = rs.close
	EconDraw.panel(self, cr, _fl("close", Color("f2c544")), 18)
	EconDraw.text_c(self, cr.get_center(), "Done", 28, Color(0.16, 0.09, 0.02), 0)

func _draw_toggle(id: String, tr: Rect2, on: bool, title: String, sub: String) -> void:
	var x := _panel().position.x + 28
	EconDraw.text(self, Vector2(x, tr.get_center().y - 14), title, 28, Color(1, 0.94, 0.86), 4)
	EconDraw.text(self, Vector2(x, tr.get_center().y + 20), sub, 21, Color(1, 0.86, 0.7, 0.7), 3)
	EconDraw.panel(self, tr, _fl(id, Color("86d46b") if on else Color(0.3, 0.27, 0.25)), 38)
	var knob := Vector2(tr.end.x - 38 if on else tr.position.x + 38, tr.get_center().y)
	draw_circle(knob, 28, Color(1, 0.98, 0.94))
	EconDraw.text_c(self, Vector2(tr.position.x + 72 if on else tr.end.x - 72, tr.get_center().y), "ON" if on else "OFF", 24, Color(0.1, 0.07, 0.04) if on else Color(1, 1, 1, 0.8), 0)

func _fl(id: String, c: Color) -> Color:
	var k := clampf(1.0 - (_t - float(_flash.get(id, -9.0))) / 0.2, 0.0, 1.0)
	return c.lerp(Color(1, 1, 1, 0.5), k)
