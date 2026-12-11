class_name DigSpoil
extends Node2D
## Loose spoil and carried loads, drawn as real chunks (EconIcons art): a broken tile's drop pops out,
## tumbles down the shaft and settles on the floor into a loose, irregular pile (each piece lands at its
## own spot and tilt, later pieces roll onto earlier ones), until a hauler picks it up. Ore lies there
## glinting with a soft halo so it reads as treasure from across the screen. A load rides in the
## hauler's mandibles all the way to the nest heap (bigger scoops show as a small bundle).
## Draw this above the ant colony. Must be created before DigCrew so it sees each new pickup at the
## tile it broke from.

const G := 520.0
const ORE_GLOW := {"sugar": Color(1, 0.95, 0.75), "iron": Color(1, 0.6, 0.4), "amber": Color(1, 0.7, 0.25)}

var crew: DigCrew
var _time := 0.0
var _glow: Node2D
var _glow_tex: Texture2D

func setup(c: DigCrew) -> void:
	crew = c

func _ready() -> void:
	Game.world.tile_dug.connect(_on_dug)
	_glow = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = m
	_glow.show_behind_parent = true
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 32
	gt.height = 32
	_glow_tex = gt

func _on_dug(c: Vector2i, _old: int) -> void:
	for it in Game.pickups.items:
		if not it.has("vis"):
			var h := absi(hash(it)) % 1000 / 1000.0
			var h2 := absi(hash(str(it.cell) + str(h))) % 1000 / 1000.0
			it["vis"] = WorldData.cell_to_pos(c) + Vector2(h * 6.0 - 3.0, 0)
			it["vy"] = -70.0 - h * 50.0   # pops up out of the broken tile first
			it["vx"] = (h2 - 0.5) * 50.0
			it["rot"] = h * TAU
			it["spin"] = (h - 0.5) * 16.0
			it["size"] = 0.85 + h2 * 0.35

## Where a piece comes to rest: its own spot on the floor of its cell; pieces already lying there
## lift it (a loose heap, not a column), and it keeps whatever tilt it landed with.
func _rest_pos(it: Dictionary, slot: int) -> Vector2:
	var p := WorldData.cell_to_pos(it.cell)
	var x := clampf((it.vis as Vector2).x, p.x - 5.0, p.x + 5.0)
	var lift := 0.0
	if slot > 0:
		lift = 2.0 + (slot - 1) * 1.6
		x = lerpf(x, p.x, 0.5)   # later pieces roll toward the middle of the heap
	return Vector2(x, p.y + Tiles.TILE_SIZE * 0.5 - 2.4 - lift)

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
			v.x += float(it.get("vx", 0.0)) * delta
			it.rot += it.spin * delta
			if v.y >= rest.y:
				v.y = rest.y
				if it.vy > 90.0:
					it.vy *= -0.3 # one little bounce
					it.spin *= 0.4
					it.vx = float(it.get("vx", 0.0)) * 0.5
				else:
					it.vy = 0.0
					it.spin = 0.0
					it.vx = 0.0
			it.vis = v
		else:
			it.vis = (it.vis as Vector2).lerp(rest, minf(delta * 10.0, 1.0))
	queue_redraw()
	_glow.queue_redraw()

func _draw() -> void:
	for it in Game.pickups.items:
		if not it.has("vis"):
			continue
		var p: Vector2 = it.vis
		var ore := ORE_GLOW.has(it.res)
		var sz: float = (6.0 + minf(it.amount, 3) * 0.6) * float(it.get("size", 1.0)) * (1.35 if ore else 1.0)
		draw_circle(p + Vector2(0, 2.4), sz * 0.42, Color(0, 0, 0, 0.25))
		EconIcons.draw(self, it.res, p, sz, it.rot)
		if ore:
			# a slow glint sweeping over each lying nugget
			var ph := fmod(_time * 0.9 + float(absi(hash(it.cell)) % 100) / 37.0, 2.2)
			if ph < 0.35:
				var k := sin(ph / 0.35 * PI)
				var c: Color = ORE_GLOW[it.res]
				var gp := p + Vector2(-sz * 0.2, -sz * 0.25)
				draw_line(gp + Vector2(-3.2 * k, 0), gp + Vector2(3.2 * k, 0), Color(c, k), 0.8)
				draw_line(gp + Vector2(0, -3.2 * k), gp + Vector2(0, 3.2 * k), Color(c, k), 0.8)
	if crew == null:
		return
	for a in crew.ants:
		if a.carrying == "":
			continue
		var tangent := Vector2(cos(a.body_rot), sin(a.body_rot)) * signf(a.x_scale())
		var p := a.position + tangent * 6.5 * a.size - a.up * 1.5
		var bob := sin(_time * 14.0 + a.get_instance_id()) * 0.4
		var n := clampi(int(ceil(a.carry_amount / 2.0)), 1, 3) if ORE_GLOW.has(a.carrying) else clampi(a.carry_amount, 1, 3)
		for k in range(n - 1, -1, -1):
			var o := tangent * (k * 2.2) - a.up * (k * 1.6)
			EconIcons.draw(self, a.carrying, p + o + Vector2(0, bob), 7.0 + (0.8 if k == 0 else 0.0), a.body_rot * 0.5 + k * 0.9)

func _draw_glow() -> void:
	var t := _time
	for it in Game.pickups.items:
		if not it.has("vis") or not ORE_GLOW.has(it.res):
			continue
		var p: Vector2 = it.vis
		var k := 0.55 + 0.25 * sin(t * 3.0 + p.x * 0.3)
		var r := 11.0
		_glow.draw_texture_rect(_glow_tex, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(ORE_GLOW[it.res], 0.35 * k))
	if crew == null:
		return
	for a in crew.ants:
		if ORE_GLOW.has(a.carrying):
			var r2 := 10.0
			_glow.draw_texture_rect(_glow_tex, Rect2(a.position - Vector2(r2, r2), Vector2(r2, r2) * 2.0), false, Color(ORE_GLOW[a.carrying], 0.28))
