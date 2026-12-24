class_name RedrawPace
extends RefCounted
## Saves battery and frame time on hand-drawn parts: full rate while something in them is moving,
## CALM_MS apart otherwise (counts and slow glows still keep up). A direct queue_redraw() is never held back.
##   if _pace.due(is_moving): queue_redraw()

const CALM_MS := 66

var _next := 0
var _view := Transform2D()
var _live := false

func due(lively: bool, calm_ms := CALM_MS) -> bool:
	var now := Time.get_ticks_msec()
	if not lively and now < _next:
		return false
	_next = now + calm_ms
	return true

## For a part that is empty most of the time: true while it shows something, and once more to clear it.
##   if _pace.live(not marks.is_empty()): queue_redraw()
func live(on: bool) -> bool:
	var was := _live
	_live = on
	return on or was

## True when the world camera moved since the last call (screen drawings pinned to the world must follow).
func view_moved(node: CanvasItem) -> bool:
	var v := node.get_viewport().get_canvas_transform()
	if v.x.is_equal_approx(_view.x) and v.origin.distance_squared_to(_view.origin) < 0.25:
		return false   # (under half a pixel: a settling camera)
	_view = v
	return true

## True while any part of a world rect (in `node`'s coordinates) is on screen.
static func on_screen(node: CanvasItem, r: Rect2) -> bool:
	return (node.get_global_transform_with_canvas() * r).intersects(node.get_viewport_rect())
