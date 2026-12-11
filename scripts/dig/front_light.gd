class_name DigFrontLight
extends Node2D
## Warm additive glow around every ant working the dig face, so the front reads as the busy, lit heart
## of the dig even deep underground. Flickers a little with each bite. Draw it under the ants.

var crew: DigCrew
var _tex: Texture2D
var _time := 0.0

func setup(c: DigCrew) -> void:
	crew = c
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.78, 0.45, 1))
	g.set_color(1, Color(1, 0.6, 0.3, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_tex = gt
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	if crew == null:
		return
	for a in crew.ants:
		var s: Dictionary = crew.st[a]
		if s.state != "dig":
			continue
		var lunge: Vector2 = s.lunge
		var k := 0.16 + 0.05 * sin(_time * 9.0 + a.get_instance_id()) + lunge.length() * 0.04
		var r := 30.0
		draw_texture_rect(_tex, Rect2(a.position - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(1, 1, 1, k))
