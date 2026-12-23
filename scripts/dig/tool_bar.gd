class_name DigToolBar
extends Control
## Segmented touch tool picker: MARK (drag to designate digging), ERASE (drag to clear marks),
## PAN (drag moves the camera). One explicit mode at a time, so a drag never silently changes meaning.

signal mode_changed(mode: int)

enum { MARK, ERASE, PAN }
const LABELS := ["MARK", "ERASE", "PAN"]
const COLORS := [UiColors.GOLD, UiColors.ALARM, UiColors.WATER]

var mode := MARK
var _down := -1
var _time := 0.0
var _flash := -10.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func seg_rect(i: int) -> Rect2:
	var w := size.x / 3.0
	return Rect2(i * w, 0, w, size.y)

func seg_center_global(i: int) -> Vector2:
	return global_position + seg_rect(i).get_center()

func set_mode(m: int) -> void:
	if m == mode:
		return
	mode = m
	_flash = _time
	mode_changed.emit(m)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		var i := clampi(int(e.position.x / (size.x / 3.0)), 0, 2)
		if e.pressed:
			_down = i
		elif _down >= 0:
			if _down == i and Rect2(Vector2.ZERO, size).has_point(e.position):
				set_mode(i)
			_down = -1
		accept_event()

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	EconDraw.panel(self, Rect2(Vector2.ZERO, size), Color(UiColors.SHEET, 0.94), UiShape.SHEET, Color(UiColors.STONE, 0.7), 3, 8)
	for i in 3:
		var r := seg_rect(i).grow(-7)
		var on := i == mode
		var col: Color = COLORS[i]
		if on:
			var ft := _time - _flash
			var pop := 1.0 + 0.1 * exp(-ft * 8.0)
			r = Rect2(r.get_center() - r.size * 0.5 * pop, r.size * pop)
			EconDraw.panel(self, r, col.darkened(0.55), UiShape.CARD, col, 3)
		elif i == _down:
			EconDraw.panel(self, r, Color(1, 1, 1, 0.08), UiShape.CARD)
		var ic := r.get_center() + Vector2(0, -16)
		var a := 1.0 if on else 0.55
		_icon(i, ic, Color(col, a))
		EconDraw.text_c(self, r.get_center() + Vector2(0, 26), LABELS[i], UiType.BODY, Color(UiColors.TEXT, a), 3)

func _icon(i: int, c: Vector2, col: Color) -> void:
	match i:
		MARK: # dashed selection box with a pick
			for k in 4:
				var a := Vector2(-14, -10)
				var corners := [Vector2(-14, -10), Vector2(14, -10), Vector2(14, 12), Vector2(-14, 12)]
				a = corners[k]
				var b: Vector2 = corners[(k + 1) % 4]
				draw_line(c + a, c + a.lerp(b, 0.4), col, 3.0)
				draw_line(c + a.lerp(b, 0.6), c + b, col, 3.0)
			draw_rect(Rect2(c + Vector2(-7, -4), Vector2(14, 10)), Color(col, col.a * 0.4))
		ERASE: # box with a cross
			draw_rect(Rect2(c + Vector2(-14, -10), Vector2(28, 22)), col, false, 3.0)
			draw_line(c + Vector2(-8, -5), c + Vector2(8, 7), col, 3.5)
			draw_line(c + Vector2(8, -5), c + Vector2(-8, 7), col, 3.5)
		PAN: # four-way arrows
			for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var tip: Vector2 = c + d * 15.0
				draw_line(c, tip, col, 3.0)
				var o: Vector2 = d.orthogonal() * 5.0
				draw_colored_polygon(PackedVector2Array([tip + d * 2.0, tip - d * 6.0 + o, tip - d * 6.0 - o]), col)
