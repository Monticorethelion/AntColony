class_name SlicePause
extends Control
## The pause card: everything stops, one card says so. Opened by Android's Back gesture when nothing else
## is open to close, by Menu > Pause, and when the app goes to the background.
## It pauses the whole scene tree, so it is the only thing that still runs and takes touches.

signal opened
signal page_asked(id: String)   ## "help" or "settings": it opens over the pause, and the pause comes back after it

const W := 560.0
const H := 472.0
const ACCENT := UiColors.GOLD
const YOUNG := 10.0      ## s: a colony younger than this is not saved (SaveRun.FIRST)

var m: Node              ## main.gd
var _down := ""          ## the button the finger went down on
var _finger := -1
var _open_frame := -100   ## frame the card opened: the Menu tap that opened it is still in flight
var _sure := false       ## Quit was tapped once: the next tap quits
var _t := 0.0
var aside := false       ## Help or Settings is open over the pause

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
	_open_frame = Engine.get_process_frames()
	_finger = -1
	_down = ""
	_sure = false
	_t = 0.0
	opened.emit()
	get_tree().paused = true
	_rest(true)
	queue_redraw()

## Nothing moves under the card: the phone draws a few frames a second until the game goes on.
func _rest(on: bool) -> void:
	Engine.max_fps = 20 if on else int(ProjectSettings.get_setting("application/run/max_fps", 60))

## Another page takes the screen; the game stays paused under it until come_back() or resume().
func step_aside() -> void:
	aside = true
	visible = false
	_rest(false)

func come_back() -> void:
	if aside:
		aside = false
		open()

func resume() -> void:
	aside = false
	visible = false
	_rest(false)
	get_tree().paused = false

## Is this colony still there after quitting? Only when the game has a save node ("SaveRun"), this run
## is saved, the colony is old enough and the last write worked. No class name: the node may not exist.
func _kept() -> bool:
	var save := m.get_node_or_null("SaveRun")
	return save != null and save.get("slot") and save.get("_ok") != false and m.time >= YOUNG

## What the card says about quitting, and what Quit asks after the first tap.
func quit_words() -> Array[String]:
	if _kept():
		return ["Your colony is kept when you quit.", "Quit for now?"]
	return ["Quitting ends this run: runs are not saved.", "End this run?"]

func _card() -> Rect2:
	var w := minf(W, size.x - 56.0)
	return Rect2((size.x - w) * 0.5, (size.y - H) * 0.5, w, H)

func _rects() -> Dictionary:
	var c := _card()
	var bw := (c.size.x - 28.0 * 2.0 - 20.0) * 0.5
	var y := c.end.y - 28.0 - 92.0
	return {"help": Rect2(c.position.x + 28.0, y - 104.0, bw, 88), "settings": Rect2(c.position.x + 48.0 + bw, y - 104.0, bw, 88),
		"quit": Rect2(c.position.x + 28.0, y, bw, 92), "resume": Rect2(c.position.x + 48.0 + bw, y, bw, 92)}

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
		if e.pressed and _finger < 0 and Engine.get_process_frames() - _open_frame > 1:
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
					if _sure:
						get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)   # (as if the app was closed)
						get_tree().quit()
					_sure = true   # the first tap only asks: a run that is not saved cannot be brought back
				elif id == "resume":
					resume()
				else:
					page_asked.emit(id)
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
	EconDraw.panel(self, c, Color(UiColors.SHEET, 0.98 * k), UiShape.SHEET, Color(ACCENT, 0.7 * k), 3, 12)
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 62), "Paused", UiType.TITLE, Color(UiColors.TEXT, k), 6)
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 128), "Your colony is holding still.", UiType.LEAD, Color(UiColors.TEXT, 0.95 * k), 3)
	var words := quit_words()
	EconDraw.text_c(self, Vector2(c.get_center().x, c.position.y + 166), words[0], EconDraw.fit(words[0], UiType.BODY, c.size.x - 48.0), Color(UiColors.MUTED if _kept() else UiColors.PEACH, k), 3)
	var rs := _rects()
	for id: String in ["help", "settings"]:
		var hr: Rect2 = rs[id]
		EconDraw.panel(self, hr, Color(1, 1, 1, (0.2 if _down == id else 0.07) * k), UiShape.CARD, Color(ACCENT if id == "help" else UiColors.LILAC, 0.75 * k), 2)
		EconDraw.text_c(self, hr.get_center(), id.capitalize(), UiType.LABEL, Color(UiColors.TEXT, k), 3)
	var q: Rect2 = rs.quit
	if _sure:
		EconDraw.panel(self, q, Color(UiColors.HOT, (1.0 if _down == "quit" else 0.85) * k), UiShape.CARD, Color(UiColors.BAD, k), 3)
		EconDraw.text_c(self, q.get_center() + Vector2(0, -15), words[1], UiType.LEAD, Color(UiColors.TEXT, k), 3)
		EconDraw.text_c(self, q.get_center() + Vector2(0, 17), "Tap again to quit", UiType.BODY, Color(UiColors.TEXT, k), 3)
	else:
		EconDraw.panel(self, q, Color(1, 1, 1, (0.2 if _down == "quit" else 0.07) * k), UiShape.CARD, Color(1, 1, 1, 0.45 * k), 2)
		EconDraw.text_c(self, q.get_center(), "Quit game", UiType.LABEL, Color(UiColors.TEXT, k), 3)
	var r: Rect2 = rs.resume
	EconDraw.panel(self, r, Color(ACCENT.lightened(0.3 if _down == "resume" else 0.0), k), UiShape.CARD)
	EconDraw.text_c(self, r.get_center(), "Resume", UiType.HEAD, Color(UiColors.INK, k), 0)
