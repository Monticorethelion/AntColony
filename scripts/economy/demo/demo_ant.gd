class_name EconDemoAnt
extends Ant
## DEMO ONLY: readable worker for the economy showcase (the ants piece owns the real visuals). Keeps
## the core Ant API. Walking legs, mandibles that snap on each bite, and the actual resource it is
## carrying held up in its jaws.

const SCALE := 1.25

var bite := 0.0       ## 0..1, set by the brain on each bite (decays here)
var recoil := 0.0     ## 0..1, thrown back off the rock (decays)
var strain := false   ## pushing against rock it can't bite: legs scrabble, body shoves and shudders
var tint := Color("c2602e")
var _walk := 0.0

## Same path following as Ant, but leftover step distance carries over to the next path cell, so the
## speed doesn't drop when the frame rate does (the base version stops at every cell centre).
func _process(delta: float) -> void:
	if moving:
		var step: float = speed * stats.speed * delta
		while step > 0.0 and not path.is_empty():
			var target := WorldData.cell_to_pos(path[0])
			var to := target - position
			if to.length() <= step:
				step -= to.length()
				position = target
				cell = path[0]
				path.remove_at(0)
			else:
				heading = heading.lerp(to.normalized(), 0.6).normalized()
				position += to.normalized() * step
				step = 0.0
		if path.is_empty():
			moving = false
			arrived.emit()
	if moving:
		_walk += delta * 22.0
	elif strain:
		_walk += delta * 34.0
	bite = maxf(bite - delta * 6.0, 0.0)
	recoil = maxf(recoil - delta * 3.0, 0.0)
	queue_redraw()

func _draw() -> void:
	var lunge := heading * bite * 1.6
	if strain:
		# shove forward on each bite, shudder while pushing
		lunge = heading * (bite * 3.6 - recoil * 6.0) + Vector2(sin(_walk * 1.7), cos(_walk * 2.3)) * 0.6
	draw_set_transform(lunge, heading.angle(), Vector2.ONE * SCALE)
	var body := tint
	var dark := tint.darkened(0.6)
	var hi := tint.lightened(0.45)
	for i in 3:
		var bx := -1.5 + i * 2.0
		for side in [-1.0, 1.0]:
			var ph := _walk + i * 2.1 + (PI if side > 0 else 0.0)
			var sw := sin(ph) * (1.6 if moving else 1.1) if (moving or strain) else 0.0
			draw_line(Vector2(bx, 0), Vector2(bx + sw - 0.5 + i * 0.4, side * 4.2), dark, 0.8)
	var ant_sw := sin(_walk * 0.5) * 0.6
	draw_line(Vector2(5.2, -0.6), Vector2(7.8, -2.6 + ant_sw), dark, 0.6)
	draw_line(Vector2(5.2, 0.6), Vector2(7.8, 2.6 - ant_sw), dark, 0.6)
	var open := 0.35 + bite * 0.8
	draw_line(Vector2(6.0, -0.8), Vector2(7.6, -0.8 - open * 1.6), dark, 0.9)
	draw_line(Vector2(6.0, 0.8), Vector2(7.6, 0.8 + open * 1.6), dark, 0.9)
	for part in [[Vector2(-3.6, 0), 2.8], [Vector2(0.4, 0), 1.6], [Vector2(4.4, 0), 1.9]]:
		draw_circle(part[0], part[1] + 0.6, Color(0.05, 0.02, 0.01, 0.9))
	draw_circle(Vector2(-3.6, 0), 2.8, body.darkened(0.15))
	draw_circle(Vector2(-1.2, 0), 0.9, dark)
	draw_circle(Vector2(0.4, 0), 1.6, body)
	draw_circle(Vector2(4.4, 0), 1.9, body)
	draw_circle(Vector2(-4.4, -1.0), 1.0, hi)
	draw_circle(Vector2(4.0, -0.8), 0.7, hi)
	draw_circle(Vector2(5.4, -0.7), 0.35, Color.BLACK)
	draw_set_transform(Vector2.ZERO)
	if carrying != "":
		# held load: drawn upright (not rotated with the body) so the icon stays readable
		EconIcons.draw(self, carrying, lunge + heading * 9.0 + Vector2(0, -2.5), 8.5, 0.0, 1.0, true)
