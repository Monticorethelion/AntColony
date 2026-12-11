class_name AntSurface
extends RefCounted
## Where an ant's feet are in a cell: ants never float in open air, they cling to the floor, wall or
## ceiling. grip(c) is the unit vector from a cell's centre toward the solid it clings to (ZERO if
## the cell is enclosed evenly, e.g. a 1-wide crawlway). Also biases the shared A* so routes prefer
## cells with a real orthogonal surface (floors first) over "corner-only" cells in open air.

const ORTHO := [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
const DIAG := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

## Unit direction toward the surface the ant in cell c grips. Orthogonal solids dominate; diagonal
## solids only matter on outside corners (tunnel lips) where no orthogonal surface exists.
static func grip(c: Vector2i) -> Vector2:
	var w := Game.world
	if w == null:
		return Vector2.DOWN
	var n := Vector2.ZERO
	var ortho := 0
	for d: Vector2i in ORTHO:
		if w.is_solid(c + d):
			n += Vector2(d) * (1.15 if d.y == 1 else 1.0)   # floors win ties
			ortho += 1
	if ortho == 0:
		for d: Vector2i in DIAG:
			if w.is_solid(c + d):
				n += Vector2(d)
	elif ortho < 4:
		for d: Vector2i in DIAG:
			if w.is_solid(c + d):
				n += Vector2(d) * 0.25
	if n.length_squared() < 0.04:
		return Vector2.ZERO
	return n.normalized()

## Bias the nav so paths run along floors (then walls, then ceilings) and avoid corner-only cells
## that would make an ant cut through open air. Keeps itself updated as tiles change.
static func bias_nav(nav: ColonyNav, wd: WorldData) -> void:
	for y in wd.height:
		for x in wd.width:
			_weight(nav, wd, Vector2i(x, y))
	wd.tile_changed.connect(func(c: Vector2i):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				_weight(nav, wd, c + Vector2i(dx, dy)))

static func _weight(nav: ColonyNav, wd: WorldData, c: Vector2i) -> void:
	if not wd.in_bounds(c) or not wd.is_open(c):
		return
	var wgt := 3.0
	if wd.is_solid(c + Vector2i(0, 1)):
		wgt = 1.0
	elif wd.is_solid(c + Vector2i(1, 0)) or wd.is_solid(c + Vector2i(-1, 0)):
		wgt = 1.15
	elif wd.is_solid(c + Vector2i(0, -1)):
		wgt = 1.6
	nav.astar.set_point_weight_scale(c, wgt)
