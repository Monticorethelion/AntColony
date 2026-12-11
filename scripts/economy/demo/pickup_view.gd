class_name EconPickupView
extends Node2D
## DEMO ONLY: draws loose spoil (Game.pickups) lying in the tunnels as small resource icons, so the
## player can see what is waiting to be hauled. Redrawn only when the pickup list changes.

var _hooked: Pickups

func _process(_d: float) -> void:
	if Game.pickups != _hooked:
		_hooked = Game.pickups
		_hooked.changed.connect(queue_redraw)
		queue_redraw()

func _draw() -> void:
	if _hooked == null:
		return
	for it in _hooked.items:
		var c: Vector2i = it.cell
		var h := TerrainTex._hash(c)
		var p := WorldData.cell_to_pos(c) + Vector2(float(h % 5) - 2.0, 3.0)
		# rest on the floor if the cell below is solid
		if Game.world.is_open(c + Vector2i.DOWN):
			p.y -= 3.0
		draw_circle(p + Vector2(0, 2.5), 4.0, Color(0, 0, 0, 0.3))
		EconIcons.draw(self, it.res, p, 8.0, float(h % 7) * 0.3, 1.0, true)
