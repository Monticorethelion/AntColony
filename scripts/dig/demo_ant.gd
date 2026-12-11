class_name DigDemoAnt
extends Ant
## Demo-only ant look for the dig showcase (the ants piece owns the real visuals): readable amber
## worker with walking legs and mandibles that snap on each bite. Keeps the core Ant API.

var bite := 0.0       ## 0..1, set by the demo brain on each bite (decays here)
var lunge := Vector2.ZERO
var _walk := 0.0

func _process(delta: float) -> void:
	super._process(delta)
	if moving:
		_walk += delta * 22.0
	bite = maxf(bite - delta * 6.0, 0.0)
	lunge = lunge.lerp(Vector2.ZERO, minf(delta * 14.0, 1.0))
	queue_redraw()

func _draw() -> void:
	draw_set_transform(lunge, heading.angle())
	var body := Color("c2602e")
	var dark := Color("5a230e")
	var hi := Color("ffb27a")
	# legs (alternating tripod gait)
	for i in 3:
		var bx := -1.5 + i * 2.0
		for side in [-1.0, 1.0]:
			var ph := _walk + i * 2.1 + (PI if side > 0 else 0.0)
			var sw := sin(ph) * 1.6 if moving else 0.0
			draw_line(Vector2(bx, 0), Vector2(bx + sw - 0.5 + i * 0.4, side * 4.2), dark, 0.8)
	# antennae
	var ant_sw := sin(_walk * 0.5) * 0.6
	draw_line(Vector2(5.2, -0.6), Vector2(7.8, -2.6 + ant_sw), dark, 0.6)
	draw_line(Vector2(5.2, 0.6), Vector2(7.8, 2.6 - ant_sw), dark, 0.6)
	# mandibles: open wide then snap on bite
	var open := 0.35 + bite * 0.7
	draw_line(Vector2(6.0, -0.8), Vector2(7.6, -0.8 - open * 1.6), dark, 0.9)
	draw_line(Vector2(6.0, 0.8), Vector2(7.6, 0.8 + open * 1.6), dark, 0.9)
	# body: gaster, petiole, thorax, head (outline first for contrast against dark tunnels)
	for part in [[Vector2(-3.6, 0), 2.8], [Vector2(0.4, 0), 1.6], [Vector2(4.4, 0), 1.9]]:
		draw_circle(part[0], part[1] + 0.6, Color(0.05, 0.02, 0.01, 0.9))
	draw_circle(Vector2(-3.6, 0), 2.8, body.darkened(0.15))
	draw_circle(Vector2(-1.2, 0), 0.9, dark)
	draw_circle(Vector2(0.4, 0), 1.6, body)
	draw_circle(Vector2(4.4, 0), 1.9, body)
	draw_circle(Vector2(-4.4, -1.0), 1.0, hi)
	draw_circle(Vector2(4.0, -0.8), 0.7, hi)
	draw_circle(Vector2(5.4, -0.7), 0.35, Color.BLACK)
	if carrying != "":
		draw_circle(Vector2(8.0, 0), 1.8, Color("e8e2c8"))
