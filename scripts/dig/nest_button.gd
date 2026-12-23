class_name DigNestButton
extends Control
## "NEST" button: shown whenever the nest is off screen (you drilled away from home); a tap glides the
## camera back to the nest hall. Put it on a CanvasLayer; the scene sets `rect` (screen px) and calls
## setup(). It is a real Control, so the GUI takes its tap - but DigStrike reads touches in _input
## (before the GUI), so the scene's strike.screen_ok should also skip hit(p).

const HIT := 6.0
var rect := Rect2(474, 400, 190, 66)
var nest := Vector2i.ZERO
var cam: CameraRig
var offset := Vector2(0, 2.0 * Tiles.TILE_SIZE)   ## world px added to the nest cell centre when framing
var enabled := true

var _shown := false
var _down := false
var _font: Font

func setup(camera: CameraRig, nest_cell: Vector2i) -> void:
	cam = camera
	nest = nest_cell
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	gui_input.connect(_on_input)

func _process(_d: float) -> void:
	var show := enabled and cam != null and not cam.is_following()
	if show:
		var sp := get_viewport().get_canvas_transform() * WorldData.cell_to_pos(nest)
		var vr := get_viewport_rect().size
		show = sp.y < -40.0 or sp.y > vr.y - 200.0 or sp.x < -40.0 or sp.x > vr.x + 40.0   # well out of view
	if show != _shown:
		_shown = show
		visible = show
	position = rect.position - Vector2(HIT, HIT)   # the tap area reaches a little past the drawn button
	size = rect.size + Vector2(HIT, HIT) * 2.0
	if show:
		queue_redraw()

## True if a screen point is on the (visible) button.
func hit(p: Vector2) -> bool:
	return _shown and rect.grow(HIT).has_point(p)

func go_home() -> void:
	if cam != null:
		cam.follow_to(WorldData.cell_to_pos(nest) + offset, 5.0)

func _on_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT):
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			go_home()
		accept_event()

func _draw() -> void:
	var r := Rect2(Vector2(HIT, HIT), rect.size).grow(-2.0 if _down else 0.0)
	draw_rect(r, Color(0.08, 0.05, 0.03, 0.88))
	draw_rect(r, Color(0.95, 0.8, 0.45, 0.9), false, 3.0)
	# a little mound-with-a-door icon, then the label; an up arrow when home is above
	var above := (get_viewport().get_canvas_transform() * WorldData.cell_to_pos(nest)).y < get_viewport_rect().size.y * 0.5
	var ic := r.position + Vector2(34, r.size.y * 0.5 + 6)
	var col := Color(1, 0.86, 0.5)
	draw_colored_polygon(PackedVector2Array([ic + Vector2(-20, 10), ic + Vector2(-12, -8), ic + Vector2(0, -14), ic + Vector2(12, -8), ic + Vector2(20, 10)]), col)
	draw_circle(ic + Vector2(0, 6), 6.0, Color(0.12, 0.07, 0.04))
	draw_rect(Rect2(ic + Vector2(-6, 6), Vector2(12, 4)), Color(0.12, 0.07, 0.04))
	var lbl := "NEST"
	draw_string(_font, r.position + Vector2(64, r.size.y * 0.5 + 9), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 0.95, 0.82))
	var ax := r.end.x - 26
	var ay := r.position.y + r.size.y * 0.5
	var d := -1.0 if above else 1.0
	draw_colored_polygon(PackedVector2Array([Vector2(ax - 10, ay - 4 * d), Vector2(ax + 10, ay - 4 * d), Vector2(ax, ay + 8 * d)]), col)
