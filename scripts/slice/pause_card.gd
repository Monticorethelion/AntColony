class_name SlicePause
extends Control
## The pause card: everything stops, one card says so. Opened by Android's Back gesture when nothing else
## is open to close, by Menu > Settings > Pause game, and when the app goes to the background.
## It pauses the whole scene tree, so it is the only thing that still runs and takes touches.

signal opened

const W := 560.0
const H := 372.0
const ACCENT := Color("f2c544")

var _down := ""          ## the button the finger went down on
var _finger := -1
var _t := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

func is_open() -> bool:
	return visible

func open() -> void:
	if visible:
		return
	visible = true
	_finger = -1
	_down = ""
	_t = 0.0
	opened.emit()
	get_tree().paused = true
	queue_redraw()

func resume() -> void:
	visible = false
	get_tree().paused = false

func _card() -> Rect2:
	var w := minf(W, size.x - 56.0)
	return Rect2((size.x - w) * 0.5, (size.y - H) * 0.5, w, H)

func _rects() -> Dictionary:
	var c := _card()
	var bw := (c.size.x - 28.0 * 2.0 - 20.0) * 0.5
	var y := c.end.y - 28.0 - 92.0
	return {"quit": Rect2(c.position.x + 28.0, y, bw, 92), "resume": Rect2(c.position.x + 48.0 + bw, y, bw, 92)}

func _hit(p: Vector2) -> String:
	var rs := _rects()
	for id: String in rs:
		if (rs[id] as Rect2).grow(4).has_point(p):
			return id
	return ""

func _input(e: InputEvent) -> void:
	if not visible:
		return
	if e is InputEventScreenTouch:   # (a desktop mouse arrives as touch too: project setting)
		if e.pressed and _finger < 0:
			_finger = e.index
			_down = _hit(e.position)
		elif not e.pressed and e.index == _finger:
			_finger = -1
			var id := _hit(e.position)
			var same := id != "" and id == _down
			_down = ""
			if same:
				get_viewport().set_input_as_handled()
				if id == "quit":
					get_tree().quit()
				else:
					resume()
				return
		queue_redraw()
	if e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouse:
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if visible and _t < 1.0:
		_t += dt / maxf(Engine.time_scale, 0.001)
		queue_redraw()

func _draw() -> void:
	var k := clampf(_t * 6.0, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.62 * k))
	var c := _card()
	EconDraw.panel(self, c, Color(0.08, 0.06, 0.05, 0.98 * k), 24, Color(ACCENT, 0.7 * k), 3, 12)
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 62), "Paused", 44, Color(1, 0.94, 0.86, k), 6)
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 128), "Your colony is holding still.", 25, Color(1, 0.94, 0.86, 0.95 * k), 3)
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 166), "Quitting ends this run: runs are not saved.", 23, Color(1, 0.78, 0.6, k), 3)
	var rs := _rects()
	var q: Rect2 = rs.quit
	EconDraw.panel(self, q, Color(1, 1, 1, (0.2 if _down == "quit" else 0.07) * k), 18, Color(1, 1, 1, 0.45 * k), 2)
	EconDraw.text_c(self, q.get_center(), "Quit game", 28, Color(1, 0.94, 0.86, k), 3)
	var r: Rect2 = rs.resume
	EconDraw.panel(self, r, Color(ACCENT.lightened(0.3 if _down == "resume" else 0.0), k), 18)
	EconDraw.text_c(self, r.get_center(), "Resume", 30, Color(0.16, 0.09, 0.02, k), 0)
