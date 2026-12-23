class_name SliceContinueCard
extends CanvasLayer
## The one question at the start when there is a saved colony: go on with it, or start a new one.
## The colony is already there behind the card, and waits. Starting over asks a second time, because
## it throws the colony away; that button is never where the first tap was.

signal go_on
signal start_over

const GOLD := Color("f2c544")
const CREAM := Color(1, 0.94, 0.86)
const DRAW_FRAMES := 30    ## the world runs at least this long before it holds still, so the ground is painted
const DRAW_MAX := 90       ## ... and at most this long (nobody is looking after the colony yet)
const QUIET := 0.6         ## s before a tap counts, after each question appears

var facts := ""            ## "24 ants, 31 m deep"
var painting := Callable()   ## () -> bool: parts of the ground are still to be painted
var _view: Control
var _sure := false         ## the second question
var _t := 0.0
var _frames := 0
var _touch_seen := false   ## a real touchscreen: its emulated mouse twins are ignored
var _down := ""            ## the button under the press

func _ready() -> void:
	layer = 22
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view = Control.new()
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.draw.connect(_draw_card)
	add_child(_view)

func _process(delta: float) -> void:
	_t += delta / maxf(Engine.time_scale, 0.001)
	_frames += 1
	var wait := _frames < DRAW_FRAMES or (_frames < DRAW_MAX and painting.is_valid() and bool(painting.call()))
	if not wait and not get_tree().paused:
		get_tree().paused = true
	_view.queue_redraw()

func _panel() -> Rect2:
	var s := Vector2(600, 330)
	return Rect2(((_view.size - s) * 0.5).round(), s)

## The big safe button and the small one. The second question swaps their places.
func _rects() -> Dictionary:
	var p := _panel()
	var x := p.position.x + 28
	var w := p.size.x - 56
	if _sure:
		return {"over": Rect2(x, p.position.y + 118, w, 72), "keep": Rect2(x, p.position.y + 206, w, 96)}
	return {"keep": Rect2(x, p.position.y + 118, w, 96), "new": Rect2(x, p.position.y + 230, w, 72)}

func _input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouse):
		return
	get_viewport().set_input_as_handled()
	if e is InputEventScreenTouch:
		_touch_seen = true
	elif not (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or _touch_seen:
		return
	var hit := ""
	for id: String in _rects():
		if (_rects()[id] as Rect2).has_point(e.position):
			hit = id
	if e.pressed:
		_down = hit if _t >= QUIET else ""
	else:
		var tapped := _down if _down == hit else ""
		_down = ""
		_tap(tapped)

func _tap(id: String) -> void:
	match id:
		"keep":
			set_process(false)   # (it would hold the world still once more)
			get_tree().paused = false
			go_on.emit()
			queue_free()
		"new":
			_sure = true
			_t = 0.0
		"over":
			start_over.emit()

func _draw_card() -> void:
	_view.draw_rect(Rect2(Vector2.ZERO, _view.size), Color(0, 0, 0, 0.55))
	var p := _panel()
	var c := p.get_center().x
	EconDraw.panel(_view, p, Color(0.08, 0.06, 0.05, 0.97), 24, Color(GOLD, 0.7), 3, 10)
	EconDraw.text_c(_view, Vector2(c, p.position.y + 42), "Start over?" if _sure else "Welcome back", 36, CREAM, 5)
	EconDraw.text_c(_view, Vector2(c, p.position.y + 86), "%s will be gone for good" % facts if _sure else facts, 24, Color(1, 0.86, 0.7, 0.85), 3)
	var rs := _rects()
	var keep: Rect2 = rs.keep
	EconDraw.panel(_view, keep, _fl("keep", GOLD), 20)
	EconDraw.text_c(_view, keep.get_center(), "Keep my colony" if _sure else "Continue", 34, Color(0.16, 0.09, 0.02), 0)
	var id := "over" if _sure else "new"
	var small: Rect2 = rs[id]
	var edge := Color("ff8a6b") if _sure else Color(1, 1, 1)
	EconDraw.panel(_view, small, _fl(id, Color(edge, 0.07)), 18, Color(edge, 0.45), 2)
	EconDraw.text_c(_view, small.get_center(), "Yes, start over" if _sure else "Start a new colony", 26, Color("ffb49e") if _sure else CREAM, 3)

func _fl(id: String, col: Color) -> Color:
	return col.lerp(Color(1, 1, 1, 0.6), 0.5) if _down == id else col
