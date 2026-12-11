class_name AntsNestCarver
extends RefCounted
## Carves a pre-dug nest (tunnels + chambers) straight into WorldData tiles before nav is built.
## Used by the ants demo; returns the cells of each named area so the colony can register sites.

var wd: WorldData
var rng := RandomNumberGenerator.new()

func _init(world: WorldData, seed_val := 7) -> void:
	wd = world
	rng.seed = seed_val

func _clear(c: Vector2i, out: Array) -> void:
	if c.x <= 0 or c.x >= wd.width - 1 or c.y >= wd.height - 1 or c.y < wd.surface_y:
		return
	wd.tiles[wd.idx(c)] = Tiles.AIR
	out.append(c)

## Tunnel along a polyline, radius r cells, with a little wobble so it looks dug, not drawn.
func tunnel(points: Array, r: float) -> Array:
	var out := []
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var steps := int(a.distance_to(b) * 3.0) + 1
		for s in steps + 1:
			var p := a.lerp(b, float(s) / steps)
			var rr := r + sin(p.x * 0.9 + p.y * 0.7) * 0.18
			for y in range(floori(p.y - rr - 1), ceili(p.y + rr + 1)):
				for x in range(floori(p.x - rr - 1), ceili(p.x + rr + 1)):
					if Vector2(x + 0.5, y + 0.5).distance_to(p) <= rr:
						_clear(Vector2i(x, y), out)
	return out

## Dome-shaped chamber with a flat floor (ants and brood rest on it).
func chamber(center: Vector2, rx: float, ry: float) -> Array:
	var out := []
	var floor_y := int(center.y + ry * 0.55)
	for y in range(floori(center.y - ry - 1), floor_y + 1):
		for x in range(floori(center.x - rx - 1), ceili(center.x + rx + 1)):
			var q := Vector2((x + 0.5 - center.x) / rx, (y + 0.5 - center.y) / ry)
			var wob := 1.0 + sin(x * 1.3 + y * 0.7) * 0.06
			if q.length() <= wob:
				_clear(Vector2i(x, y), out)
	return out

## Knock out lone solid nubs (3+ open sides) left between overlapping tunnels: they read as debris.
func smooth(out: Array) -> void:
	for pass_i in 2:
		for y in range(wd.surface_y, wd.height - 1):
			for x in range(1, wd.width - 1):
				var c := Vector2i(x, y)
				if wd.tiles[wd.idx(c)] == Tiles.AIR:
					continue
				var open := 0
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if wd.tiles[wd.idx(c + d)] == Tiles.AIR:
						open += 1
				if open >= 3:
					_clear(c, out)
