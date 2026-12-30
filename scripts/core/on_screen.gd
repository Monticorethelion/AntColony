class_name OnScreen
extends RefCounted
## Lets animated drawings of the world rest while the camera is somewhere else.

static var always := false   ## (tests) treat everything as on screen

## World rect on screen now, with a little to spare.
static func view(ci: CanvasItem) -> Rect2:
	if always:
		return Rect2(-1e7, -1e7, 2e7, 2e7)
	var vr := ci.get_viewport_rect()
	var xf := ci.get_canvas_transform().affine_inverse()
	return Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end).grow(60.0)

## Redraw `ci`, which draws inside world rect `r`, if any of that can be seen. Decided at the end of the
## frame, once the camera has moved.
static func redraw(ci: CanvasItem, r: Rect2) -> void:
	(func() -> void:
		if view(ci).intersects(r):
			ci.queue_redraw()).call_deferred()
