class_name AntSurface
extends RefCounted
## Where an ant's feet are in a cell: ants never float in open air, they cling to the floor, wall or
## ceiling. grip(c) is the unit vector from a cell's centre toward the solid it clings to (ZERO if
## the cell is enclosed evenly, e.g. a 1-wide crawlway). Also biases the shared A* so routes prefer
## cells with a real orthogonal surface (floors first) over "corner-only" cells in open air.

const ORTHO := [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
const DIAG := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

## The point of solid rock nearest to p, among the cells up to two away (Vector2.INF: none).
static func nearest(w: WorldData, p: Vector2) -> Vector2:
	var tiles := w.tiles
	var wide := w.width
	var high := w.height
	var c := WorldData.pos_to_cell(p)
	var ts := float(Tiles.TILE_SIZE)
	var out := Vector2.INF
	for ring in [1, 2]:
		var best := INF
		for y in range(c.y - ring, c.y + ring + 1):
			for x in range(c.x - ring, c.x + ring + 1):
				if x < 0 or y < 0 or x >= wide or y >= high or tiles[y * wide + x] != Tiles.AIR:
					var r0 := Vector2(x, y) * ts
					var q := p.clamp(r0, r0 + Vector2(ts, ts))
					var d := q.distance_squared_to(p)
					if d < best:
						best = d
						out = q
		if best < 140.0:
			break   # the cells further out are at least 12 px away
	return out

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
