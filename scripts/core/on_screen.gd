class_name OnScreen
extends RefCounted
## Small helpers for what is drawn: resting animations that are off screen, full-screen canvases, glows.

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

## A full-screen Control under `parent` that only draws (touches pass through it); with `layer`, on a
## CanvasLayer of its own.
static func canvas(parent: Node, draw: Callable, layer := -1) -> Control:
	if layer >= 0:
		var cl := CanvasLayer.new()
		cl.layer = layer
		parent.add_child(cl)
		parent = cl
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(draw)
	parent.add_child(c)
	return c

## A soft round glow n x n px, white fading out to the rim (`mid`: how bright it still is a third of the way).
static func glow(n: int, mid := -1.0) -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	if mid >= 0.0:
		g.add_point(0.35, Color(1, 1, 1, mid))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = n
	gt.height = n
	return gt
