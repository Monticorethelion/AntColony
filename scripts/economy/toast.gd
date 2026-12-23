class_name EconToast
extends Control
## One-at-a-time pill messages under the goal banner ("Needs Mandibles II", "Mandibles I unlocked!").
## When a MsgLine (scripts/slice/msg_line.gd) is in the tree, every toast is forwarded to it instead.
## Repeating the visible message just refreshes it instead of stacking.

const HOLD := 2.0
const Y := 226.0

var _queue: Array = []   ## [text, kind, color]
var _cur: Array = []
var _t := 0.0
var _hold := HOLD
## While this returns true (e.g. the NEW GROUND card is up in the same spot) queued toasts wait and
## a visible one is cut short, so two cards never draw over each other.
var hold_while := Callable()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## kind: "lock", "check", "up", "info", or a resource id (draws its icon).
func show_toast(text: String, kind := "info", col := UiColors.GOLD, hold := HOLD, urgent := false) -> void:
	if MsgLine.active():   # the game has one message line: everything speaks through it
		MsgLine.say(text, MsgLine.HIGH if urgent else MsgLine.NORMAL, hold, col, kind)
		return
	if not _cur.is_empty() and _cur[0] == text:
		_t = minf(_t, 0.25)
		return
	for q: Array in _queue:
		if q[0] == text:
			return
	if urgent:
		_queue.push_front([text, kind, col, hold])
		if not _cur.is_empty():
			_t = maxf(_t, minf(_hold, 0.6)) # let the current one finish quickly
	else:
		_queue.append([text, kind, col, hold])
	if _queue.size() > 3:
		_queue.pop_back()

## Drop queued/visible messages that start with `prefix` (e.g. stale "Needs Mandibles I").
func dismiss_prefix(prefix: String) -> void:
	if MsgLine.active():
		MsgLine.clear(prefix)
	_queue = _queue.filter(func(q: Array) -> bool: return not (q[0] as String).begins_with(prefix))
	if not _cur.is_empty() and (_cur[0] as String).begins_with(prefix):
		_t = maxf(_t, _hold)

func _process(delta: float) -> void:
	var held := hold_while.is_valid() and bool(hold_while.call())
	if held and not _cur.is_empty():
		_t = maxf(_t, _hold)   # fade out now (0.3 s)
	if _cur.is_empty():
		if _queue.is_empty() or held:
			return
		_cur = _queue.pop_front()
		_hold = _cur[3]
		_t = 0.0
	_t += delta
	if _t > _hold + 0.3:
		_cur = []
	queue_redraw()

func _draw() -> void:
	if _cur.is_empty():
		return
	var text: String = _cur[0]
	var kind: String = _cur[1]
	var col: Color = _cur[2]
	var a := clampf(minf(_t / 0.15, (_hold + 0.3 - _t) / 0.3), 0.0, 1.0)
	var pop := 1.0 + 0.12 * exp(-_t * 10.0)
	var fs := UiType.LEAD
	var tw := EconDraw.text_width(text, fs)
	var w := (tw + 92.0) * pop
	var h := 58.0 * pop
	var cy := Y - (1.0 - a) * 16.0
	var r := Rect2(size.x * 0.5 - w * 0.5, cy - h * 0.5, w, h)
	var bg := Color(UiColors.SHEET, 0.94 * a)
	var bc := col
	bc.a = a
	EconDraw.panel(self, r, bg, h * 0.5, bc, 3, 10)
	var ic := Vector2(r.position.x + 34 * pop, cy)
	match kind:
		"lock":
			EconDraw.lock(self, ic, 28.0, bc)
		"check":
			draw_circle(ic, 15, bc)
			draw_polyline(PackedVector2Array([ic + Vector2(-8, 0), ic + Vector2(-2, 7), ic + Vector2(9, -7)]), Color(UiColors.SHEET, a), 4.0)
		"up":
			draw_circle(ic, 15, bc)
			draw_colored_polygon(PackedVector2Array([ic + Vector2(0, -10), ic + Vector2(9, 2), ic + Vector2(3, 2), ic + Vector2(3, 9), ic + Vector2(-3, 9), ic + Vector2(-3, 2), ic + Vector2(-9, 2)]), Color(UiColors.SHEET, a))
		"info":
			draw_circle(ic, 15, bc)
			EconDraw.text_c(self, ic, "!", UiType.LEAD, Color(UiColors.SHEET, a))
		_:
			EconIcons.draw(self, kind, ic, 30.0, 0.0, a)
	var tc := Color(UiColors.TEXT, a)
	EconDraw.text(self, Vector2(r.position.x + 62 * pop, cy), text, fs, tc, 4, Color(0, 0, 0, 0.8 * a))
