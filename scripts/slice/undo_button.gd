class_name SliceUndo
extends Control
## "Undo 26 marks": for a few seconds after a stroke of dig marks, one tap takes that stroke back.
## Sits over the bottom panel's left end, across from NEST and DIG FRONT.

const SHOW := 7.0
const H := 72.0

var js: JobsSystem
var _cells: Array[Vector2i] = []
var _left := 0.0
var _down := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

## A stroke just ended: these cells got a mark from it.
func offer(cells: Array[Vector2i]) -> void:
	if cells.is_empty():
		return
	_cells = cells.duplicate()
	_left = SHOW
	size = Vector2(EconDraw.text_width(_label(), 24) + 84.0, H)
	visible = true
	queue_redraw()

func put_away() -> void:
	visible = false
	_cells.clear()

func hit(p: Vector2) -> bool:
	return visible and get_global_rect().grow(6).has_point(p)

func _label() -> String:
	return "Undo %d mark%s" % [_cells.size(), "" if _cells.size() == 1 else "s"]

func _process(dt: float) -> void:
	if not visible:
		return
	WorldLabels.reserve(get_global_rect())
	_left -= dt
	if _left <= 0.0:
		put_away()

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			for c in _cells:
				if js.dig_marks.has(c):   # (a tile dug or cleared meanwhile stays as it is)
					js.clear_marks(c)
			put_away()
		queue_redraw()
		accept_event()

func _draw() -> void:
	EconDraw.panel(self, Rect2(Vector2.ZERO, size), Color(0.14, 0.1, 0.07, 0.95) if not _down else Color(0.28, 0.2, 0.12, 0.95), 18, Color("f2a33a"), 3)
	# an arrow turning back
	var c := Vector2(38, H * 0.5 + 2)
	draw_arc(c, 12.0, -PI * 0.75, PI * 0.6, 20, Color("f2a33a"), 4.0, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-19, -8), c + Vector2(-3, -17), c + Vector2(-4, -1)]), Color("f2a33a"))
	EconDraw.text(self, Vector2(64, H * 0.5), _label(), 24, UiColors.TEXT, 3)
