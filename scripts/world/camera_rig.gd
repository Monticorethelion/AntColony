class_name CameraRig
extends Camera2D
## Touch/mouse camera: one-finger drag pans (when not consumed by a tool), pinch / wheel zooms.

var bounds := Rect2(0, -400, 720, 3000)
var _touches := {}
var _pinch_start := 0.0
var _zoom_start := 1.0
var drag_enabled := true
## Glide (follow_to): eases toward a goal; any other code moving the camera (a pan) cancels it.
var glide_rate := 4.0
var _glide_on := false
var _glide_goal := Vector2.ZERO
var _glide_set := Vector2.ZERO
## Pinned (additive, fixes round): while a finger is held on the world (a held bite) the view must not
## move under it, or later bites land on other rock. Glides are refused, and anything that still moved
## the camera is put back at the end of the frame (this node processes last). Only the player's own
## drag (pan_by) moves a pinned camera.
var pinned := false:
	set(v):
		if v and not pinned:
			_pin_pos = position
			_pin_zoom = zoom
			_glide_on = false
		pinned = v
var _pin_pos := Vector2.ZERO
var _pin_zoom := Vector2.ONE

func _ready() -> void:
	make_current()
	process_priority = 1000   # after every other mover, so a pin restore lands this frame
	get_viewport().size_changed.connect(_refit)

## A foldable was opened, a window resized: the view stays inside the world.
func _refit() -> void:
	set_zoom_level(zoom.x)
	_pin_pos = position
	_pin_zoom = zoom

## The player's own pan: moves even a pinned camera (and moves the pin with it).
func pan_by(world_delta: Vector2) -> void:
	position += world_delta
	clamp_to_bounds()
	_pin_pos = position

## Ease the camera centre toward a world point (e.g. the dig front). Stops by itself when there, or as
## soon as anything else moves the camera (the player panning), so it never fights a finger.
func follow_to(p: Vector2, rate := 4.0) -> void:
	if pinned:
		return
	_glide_goal = p
	glide_rate = rate
	if not _glide_on:
		_glide_set = position
	_glide_on = true

func stop_follow() -> void:
	_glide_on = false

func is_following() -> bool:
	return _glide_on

func _process(delta: float) -> void:
	if pinned:
		_glide_on = false
		if position != _pin_pos or zoom != _pin_zoom:
			position = _pin_pos
			zoom = _pin_zoom
		return
	if not _glide_on:
		return
	if position.distance_to(_glide_set) > 0.75:
		_glide_on = false   # someone else moved the camera: let them have it
		return
	var was := position
	position = position.lerp(_glide_goal, 1.0 - exp(-delta * glide_rate))
	clamp_to_bounds()
	_glide_set = position
	# there, or held short by the bounds (no more progress to make)
	if position.distance_to(_glide_goal) < 1.0 or position.distance_to(was) < 0.02:
		_glide_on = false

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
