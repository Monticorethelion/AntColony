class_name CameraRig
extends Camera2D
## Touch/mouse camera: one-finger drag pans (when not consumed by a tool), pinch / wheel zooms.

var bounds := Rect2(0, -400, 720, 3000)
var _touches := {}
var _pinch_start := 0.0
var _zoom_start := 1.0
var drag_enabled := true

func _ready() -> void:
	make_current()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
		else:
			_touches.erase(e.index)
			_pinch_start = 0.0
		if _touches.size() == 2:
			var p: Array = _touches.values()
			_pinch_start = (p[0] as Vector2).distance_to(p[1])
			_zoom_start = zoom.x
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() == 2:
			var p: Array = _touches.values()
			var d := (p[0] as Vector2).distance_to(p[1])
			if _pinch_start > 0:
				set_zoom_level(_zoom_start * d / _pinch_start)
		elif drag_enabled:
			position -= e.relative / zoom
			clamp_to_bounds()
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_level(zoom.x * 1.1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_level(zoom.x / 1.1)

## Smallest zoom at which the world still fills the screen width (no void at the sides).
func min_zoom() -> float:
	var vw := get_viewport_rect().size.x
	return maxf(0.6, vw / maxf(bounds.size.x, 1.0))

func set_zoom_level(z: float) -> void:
	z = clampf(z, min_zoom(), 8.0)
	zoom = Vector2(z, z)
	clamp_to_bounds()

func clamp_to_bounds() -> void:
	var half := get_viewport_rect().size / zoom * 0.5
	if half.x * 2.0 >= bounds.size.x:
		position.x = bounds.get_center().x
	else:
		position.x = clampf(position.x, bounds.position.x + half.x, maxf(bounds.end.x - half.x, bounds.position.x + half.x))
	position.y = clampf(position.y, bounds.position.y + half.y, maxf(bounds.end.y - half.y, bounds.position.y + half.y))
