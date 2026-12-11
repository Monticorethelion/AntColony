class_name EconDemoCarry
extends Node2D
## DEMO ONLY: draws the actual resource an ant is carrying in its mandibles.

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	var a := get_parent() as Ant
	if a == null or a.carrying == "":
		return
	EconIcons.draw(self, a.carrying, a.heading * 6.5 + Vector2(0, -1), 7.0, a.heading.angle(), 1.0, true)
