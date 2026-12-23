class_name SliceSettings
extends Control
## Menu > Settings: switches for the Queen's tips, sound, vibration, screen shake and larger text, the
## game speed, Help, replay every tip, and Pause. Everything is saved
## at once (GameSettings, user://settings.cfg), so a returning player's choice sticks.

const ACCENT := UiColors.LILAC
const ROW_H := 84.0
const H := 924.0
const MAX_W := 700.0
## id, name, what it does
const TOGGLES := [
	["tips", "The Queen's guidance", "Short tutorials, first time only"],
	["sound", "Sound", "Bites, chimes and rumbles"],
	["vibration", "Vibration", "A buzz on a PERFECT bite"],
	["motion", "Motion", "Shake, flashes, pulses, slides"],
	["large", "Larger text", "Everywhere, small print most"],
]

signal pause_asked
signal closed

var help: SliceHelp        ## the Help page, over this sheet while it shows

var top := 112.0           ## the top bar's lower edge: the sheet never starts above it

var _open := false
var _swallow := {}
var _touch_seen := false   ## a real touchscreen: its emulated mouse twins are ignored
var _open_frame := -100   ## frame the sheet opened: the Menu tap that opened it is still in flight
var _mouse_down := false   ## the mouse press began while the sheet was open (the opening click's release isn't a tap)
var _flash := {}        ## button id -> real time pressed
var _t := 0.0
var _replayed := -9.0   ## when "Replay all tips" was tapped (the button answers itself)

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
	if help != null and help.visible:   # Back leaves Help first
		help.visible = false
		return
	if _open:
		_open = false
		visible = false
		closed.emit()

func is_open() -> bool:
	return _open

## In the middle of the screen, whatever its shape; it stops growing on a wide one.
func _panel() -> Rect2:
	var w := minf(size.x - 56.0, MAX_W)
	return Rect2((size.x - w) * 0.5, maxf((size.y - H) * 0.5, top), w, H)

func _rects() -> Dictionary:
	var p := _panel()
	var x := p.position.x + 28
	var w := p.size.x - 56
	var out := {}
	var y := p.position.y + 92
	for t: Array in TOGGLES:   # the whole row flips its switch, not only the pill
		out[t[0]] = Rect2(x - 12, y, w + 24, ROW_H)
		y += ROW_H
	y += 12
	out["help"] = Rect2(x, y, (w - 16.0) * 0.5, 80)
	out["replay"] = Rect2(x + (w + 16.0) * 0.5, y, (w - 16.0) * 0.5, 80)
	y += 80 + 58
	var n := GameSettings.SPEEDS.size()
	var sw := (w - 12.0 * (n - 1)) / n
	for i in n:
		out["speed%d" % i] = Rect2(x + i * (sw + 12.0), y, sw, 80)
	y = p.end.y - 28 - 84
	var bw := (w - 16.0) * 0.5
	out["pause"] = Rect2(x, y, bw, 84)
	out["close"] = Rect2(x + bw + 16.0, y, bw, 84)
	return out

func _x_rect() -> Rect2:
	var p := _panel()
	return Rect2(p.end.x - 28.0 - 68.0, p.position.y + 12.0, 72, 72)

func _is_on(id: String) -> bool:
	match id:
		"tips": return GameSettings.tutorials
		"sound": return GameSettings.sound
		"vibration": return GameSettings.vibration
		"large": return GameSettings.large
	return GameSettings.motion

func _input(e: InputEvent) -> void:
	if not _open or help.visible:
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
	if _x_rect().grow(6).has_point(p):
		close()
		return
	var rs := _rects()
	for id: String in rs:
		if (rs[id] as Rect2).grow(6).has_point(p):
			_flash[id] = _t
			match id:
				"tips":
					GameSettings.set_tutorials(not GameSettings.tutorials)
				"sound", "vibration", "motion", "large":
					GameSettings.toggle(id)
				"replay":
					GameSettings.replay_tips()
					_replayed = _t
				"help":
					help.top = top
					help.open()
				"pause":
					pause_asked.emit()
					close()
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
	EconDraw.panel(self, p, Color(UiColors.SHEET, 0.97), 24, Color(ACCENT, 0.7), 3, 10)
	EconDraw.text(self, p.position + Vector2(28, 50), "Settings", 36, UiColors.TEXT, 5)
	EconDraw.close_x(self, _x_rect())
	var rs := _rects()
	for t: Array in TOGGLES:
		_draw_toggle(rs[t[0]], t[0], t[1], t[2])
	var hr: Rect2 = rs.help
	EconDraw.panel(self, hr, _fl("help", Color(1, 1, 1, 0.07)), 18, Color(UiColors.GOLD, 0.8), 2)
	EconDraw.text_c(self, hr.get_center(), "Help", 26, UiColors.TEXT, 3)
	# replay
	var rr: Rect2 = rs.replay
	EconDraw.panel(self, rr, _fl("replay", Color(1, 1, 1, 0.07)), 18, Color(1, 1, 1, 0.3), 2)
	var done := _t - _replayed < 2.5
	EconDraw.text_c(self, rr.get_center(), "Tips start over" if done else "Replay all tips", 26, UiColors.GOLD if done else UiColors.TEXT, 3)
	# speed
	var s0: Rect2 = rs.speed0
	EconDraw.text(self, Vector2(p.position.x + 28, s0.position.y - 30), "Game speed", 28, UiColors.TEXT, 4)
	for i in GameSettings.SPEEDS.size():
		var r: Rect2 = rs["speed%d" % i]
		var sel := i == GameSettings.speed_i
		EconDraw.panel(self, r, _fl("speed%d" % i, Color(ACCENT, 0.9) if sel else Color(1, 1, 1, 0.07)), 18, Color(ACCENT, 0.6), 0 if sel else 2)
		EconDraw.text_c(self, r.get_center(), GameSettings.SPEED_NAMES[i], 26, Color(0.1, 0.07, 0.12) if sel else UiColors.TEXT, 0 if sel else 3)
	# pause / close
	var pr: Rect2 = rs.pause
	EconDraw.panel(self, pr, _fl("pause", Color(1, 1, 1, 0.07)), 18, Color(1, 1, 1, 0.45), 2)
	for k in 2:
		draw_rect(Rect2(pr.get_center() + Vector2(-EconDraw.text_width("Pause game", 26) * 0.5 - 18.0 + k * 13, -12), Vector2(8, 24)), UiColors.TEXT)
	EconDraw.text_c(self, pr.get_center() + Vector2(16, 0), "Pause game", 26, UiColors.TEXT, 3)
	var cr: Rect2 = rs.close
	EconDraw.panel(self, cr, _fl("close", UiColors.GOLD), 18)
	EconDraw.text_c(self, cr.get_center(), "Done", 28, UiColors.INK, 0)

func _draw_toggle(row: Rect2, id: String, title: String, sub: String) -> void:
	var x := row.position.x + 12.0
	var cy := row.get_center().y
	var on := _is_on(id)
	EconDraw.text(self, Vector2(x, cy - 15), title, 28, UiColors.TEXT, 4)
	EconDraw.text(self, Vector2(x, cy + 18), sub, 21, UiColors.MUTED, 3)
	var tr := Rect2(row.end.x - 12.0 - 150.0, cy - 32.0, 150.0, 64.0)
	EconDraw.panel(self, tr, _fl(id, Color("86d46b") if on else Color(0.3, 0.27, 0.25)), 32)
	draw_circle(Vector2(tr.end.x - 32 if on else tr.position.x + 32, cy), 24, UiColors.TEXT)
	EconDraw.text_c(self, Vector2(tr.position.x + 56 if on else tr.end.x - 56, cy), "ON" if on else "OFF", 24, UiColors.SHEET if on else Color(1, 1, 1, 0.9), 0)

func _fl(id: String, c: Color) -> Color:
	var k := clampf(1.0 - (_t - float(_flash.get(id, -9.0))) / 0.2, 0.0, 1.0)
	return c.lerp(Color(1, 1, 1, 0.5), k)
