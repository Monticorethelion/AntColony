class_name DigSpoil
extends Node2D
## Loose spoil and carried loads, drawn as real chunks (EconIcons art): a broken tile's drop pops out,
## tumbles down the shaft and rests on the floor until a hauler picks it up; the load then rides in
## that ant's mandibles all the way to the nest heap. Draw this above the ant colony.
## Must be created before DigCrew so it sees each new pickup at the tile it broke from.

const G := 520.0

var crew: DigCrew
var _time := 0.0

func setup(c: DigCrew) -> void:
	crew = c

func _ready() -> void:
	Game.world.tile_dug.connect(_on_dug)

func _on_dug(c: Vector2i, _old: int) -> void:
	for it in Game.pickups.items:
		if not it.has("vis"):
			var h := absi(hash(it)) % 1000 / 1000.0
			it["vis"] = WorldData.cell_to_pos(c) + Vector2(h * 6.0 - 3.0, 0)
			it["vy"] = -70.0 - h * 50.0   # pops up out of the broken tile first
			it["rot"] = h * TAU
			it["spin"] = (h - 0.5) * 16.0

func _rest_pos(it: Dictionary, slot: int) -> Vector2:
	var p := WorldData.cell_to_pos(it.cell)
	return Vector2((it.vis as Vector2).x, p.y + Tiles.TILE_SIZE * 0.5 - 2.6 - slot * 2.2)

func _process(delta: float) -> void:
	_time += delta
	var stack := {}
	for it in Game.pickups.items:
		if not it.has("vis"):
			continue
		var slot: int = stack.get(it.cell, 0)
		stack[it.cell] = slot + 1
		var rest := _rest_pos(it, slot)
		var v: Vector2 = it.vis
		if v.y < rest.y or it.vy < 0.0:
			it.vy += G * delta
			v.y += it.vy * delta
			it.rot += it.spin * delta
			if v.y >= rest.y:
				v.y = rest.y
				if it.vy > 90.0:
					it.vy *= -0.3 # one little bounce
					it.spin *= 0.4
				else:
					it.vy = 0.0
					it.spin = 0.0
			it.vis = v
		elif v.y > rest.y + 0.5:
			it.vis = Vector2(v.x, rest.y)
	queue_redraw()

func _draw() -> void:
	for it in Game.pickups.items:
		if not it.has("vis"):
			continue
		var p: Vector2 = it.vis
		draw_circle(p + Vector2(0, 2.4), 2.6, Color(0, 0, 0, 0.25))
		EconIcons.draw(self, it.res, p, 6.0 + minf(it.amount, 3) * 0.6, it.rot)
	if crew == null:
		return
	for a in crew.ants:
		if a.carrying == "":
			continue
		var tangent := Vector2(cos(a.body_rot), sin(a.body_rot)) * signf(a.x_scale())
		var p := a.position + tangent * 6.5 * a.size - a.up * 1.5
		var bob := sin(_time * 14.0 + a.get_instance_id()) * 0.4
		EconIcons.draw(self, a.carrying, p + Vector2(0, bob), 7.0 + minf(a.carry_amount, 3) * 0.5, a.body_rot * 0.5)
