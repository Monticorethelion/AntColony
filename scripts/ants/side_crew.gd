class_name SideCrew
extends RefCounted
## Ants that are not on the player's roster and run errands of their own (NestLife, FrontCrew). An ant
## walks to its errand, arrives, dwells a while, then picks the next one: subclasses give _arrive / _next.

var colony: AntColony
var ants: Array[ColonyAnt] = []

func _init(c: AntColony) -> void:
	colony = c

func update(a: ColonyAnt, dt: float) -> void:
	if a.moving:
		return
	if a.dwell > 0.0:
		a.dwell -= dt
	elif a.errand != "":
		_arrive(a)
	else:
		_next(a)

func _arrive(_a: ColonyAnt) -> void:
	pass

func _next(_a: ColonyAnt) -> void:
	pass

func _send(a: ColonyAnt, errand: String, c: Vector2i, wait: float) -> void:
	if c.x < 0 or not a.go_to(c, Game.nav):
		a.dwell = randf_range(0.4, wait)
		return
	a.errand = errand
	colony.claim(a, c)

func _wet(c: Vector2i) -> bool:
	var w := Game.world
	return w.in_bounds(c) and w.water.size() > 0 and w.water[w.idx(c)] > 0.25
