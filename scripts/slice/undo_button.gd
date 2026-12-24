class_name SliceUndo
extends Control
## "Undo 26 marks": for a few seconds after a Mark, Wall or Clear stroke or a planted flag, one tap takes
## it back.
## Sits over the bottom panel's left end, across from NEST and DIG FRONT.

const SHOW := 7.0
const H := 84.0

var _what := ""            ## "26 marks"
var _back := Callable()    ## takes it back
var _left := 0.0
var _down := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

## Something just done that `back` can take back.
func offer(what: String, back: Callable) -> void:
	_what = what
	_back = back
	_left = SHOW
	size = Vector2(EconDraw.text_width(_label(), UiType.LEAD) + 84.0, H)
	visible = true
	queue_redraw()

func put_away() -> void:
	visible = false
	_back = Callable()

func hit(p: Vector2) -> bool:
	return visible and get_global_rect().grow(6).has_point(p)

func _label() -> String:
	return "Undo " + _what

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
			if not e.canceled:   # (Android took the touch away: no tap)
				if _back.is_valid():
					_back.call()
				put_away()
		queue_redraw()
		accept_event()

func _draw() -> void:
	EconDraw.panel(self, Rect2(Vector2.ZERO, size), Color(UiColors.RAISED, 0.95) if not _down else Color(UiColors.RAISED, 0.95), UiShape.CARD, UiColors.TRIM, 3)
	# an arrow turning back
	var c := Vector2(38, H * 0.5 + 2)
	draw_arc(c, 12.0, -PI * 0.75, PI * 0.6, 20, UiColors.TRIM, 4.0, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-19, -8), c + Vector2(-3, -17), c + Vector2(-4, -1)]), UiColors.TRIM)
	EconDraw.text(self, Vector2(64, H * 0.5), _label(), UiType.LEAD, UiColors.TEXT, 3)
