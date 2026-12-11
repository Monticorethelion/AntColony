class_name BiomeLife
extends Node2D
## Ambient life per biome, simulated only around the camera so it costs nothing elsewhere:
##  Rootweave - drifting spores in tunnels, sap drops falling from root tips into nectar pools.
##  Rustvein  - rusty drips falling from stalactite tips and splashing on the floor.
##  Amberdeep - warm motes rising from amber, glow-worm threads twinkling under geode ceilings.

const MAX_PARTS := 90

var world: WorldData
var _rows := {}          ## row -> Array of [kind, pos, extra]
var _parts: Array[Dictionary] = []
var _glow: Array = []    ## [pos, len, phase]
var _t := 0.0
var _rng := RandomNumberGenerator.new()

func setup(wd: WorldData) -> void:
	world = wd
	z_index = 1
	_rng.seed = 4242
	var ts := float(Tiles.TILE_SIZE)
	for b in Biomes.all():
		for d in b.decor:
			var c: Vector2i = d["cell"]
			match d["kind"]:
				"pool":
					var tip: Vector2i = d["tip"]
					_add(tip.y, ["sap", WorldData.cell_to_pos(tip) + Vector2(1, 4), d])
				"stalactite":
					_add(c.y, ["drip", Vector2((c.x + 0.5) * ts, c.y * ts + d["len"] * ts), d])
				"geode":
					for k in 5:
						var gx := c.x + _rng.randi_range(-int(d["rx"]) + 1, int(d["rx"]) - 1)
						var gy := c.y
						while gy > c.y - 6 and world.is_open(Vector2i(gx, gy - 1)):
							gy -= 1
						_glow.append([Vector2((gx + _rng.randf()) * ts, gy * ts), _rng.randf_range(6, 16), _rng.randf() * TAU])
	for y in range(wd.surface_y, wd.height):
		for x in wd.width:
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			var bi := Biomes.index_at(c)
			if t == Tiles.AIR and bi == 0 and BiomeView.hash01(x, y, 21) < 0.25:
				_add(y, ["spore", WorldData.cell_to_pos(c), null])
			elif t == Tiles.ORE_AMBER and (wd.is_open(c + Vector2i(0, -1)) or wd.is_open(c + Vector2i(0, 1))):
				_add(y, ["mote", WorldData.cell_to_pos(c), null])

func _add(row: int, s: Array) -> void:
	if not _rows.has(row):
		_rows[row] = []
	_rows[row].append(s)

func _view_rect() -> Rect2:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(inv * vr.position, vr.size / get_viewport().get_canvas_transform().get_scale()).grow(24)

func _process(dt: float) -> void:
	_t += dt
	var vr := _view_rect()
	var r0 := maxi(0, int(vr.position.y / Tiles.TILE_SIZE))
	var r1 := mini(world.height, int(vr.end.y / Tiles.TILE_SIZE) + 1)
	for row in range(r0, r1):
		if not _rows.has(row):
			continue
		for s in _rows[row]:
			if _parts.size() >= MAX_PARTS:
				break
			var p: Vector2 = s[1]
			if p.x < vr.position.x or p.x > vr.end.x:
				continue
			match s[0]:
				"spore":
					if _rng.randf() < dt * 0.05 and world.is_open(WorldData.pos_to_cell(p)):
						_parts.append({"k": "spore", "p": p + Vector2(_rng.randf_range(-5, 5), _rng.randf_range(-5, 5)), "v": Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-4, 1)), "life": _rng.randf_range(3, 6), "max": 6.0})
				"sap":
					if _rng.randf() < dt * 0.6 and world.get_tile(s[2]["tip"]) == Tiles.ROOT and world.is_open(s[2]["cell"]):
						_parts.append({"k": "drop", "p": p, "v": Vector2.ZERO, "life": 1.2, "max": 1.2, "c": Color(1, 0.82, 0.35)})
				"drip":
					var cc := WorldData.pos_to_cell(p - Vector2(0, 2))
					if _rng.randf() < dt * 0.35 and world.is_open(cc):
						_parts.append({"k": "drop", "p": p + Vector2(0, 1), "v": Vector2.ZERO, "life": 2.0, "max": 2.0, "c": Color(1.0, 0.6, 0.35)})
				"mote":
					if _rng.randf() < dt * 0.25:
						_parts.append({"k": "mote", "p": p + Vector2(_rng.randf_range(-6, 6), -6), "v": Vector2(_rng.randf_range(-2, 2), _rng.randf_range(-9, -4)), "life": _rng.randf_range(2, 4), "max": 4.0})
	for i in range(_parts.size() - 1, -1, -1):
		var q := _parts[i]
		q["life"] -= dt
		match q["k"]:
			"drop":
				q["v"] += Vector2(0, 260) * dt
				var np: Vector2 = q["p"] + q["v"] * dt
				if world.is_solid(WorldData.pos_to_cell(np + Vector2(0, 1))) or _in_pool(np):
					_parts.append({"k": "splash", "p": np, "life": 0.35, "max": 0.35, "c": q["c"]})
					q["life"] = 0.0
				q["p"] = np
			"spore":
				q["v"] += Vector2(sin(_t * 1.3 + q["p"].y) * 3.0, -1.0) * dt
				q["p"] += q["v"] * dt
			"mote":
				q["v"].x += sin(_t * 2.0 + q["p"].y * 0.2) * 4.0 * dt
				q["p"] += q["v"] * dt
			_:
				pass
		if q["life"] <= 0.0:
			_parts.remove_at(i)
	queue_redraw()

func _in_pool(p: Vector2) -> bool:
	# nectar pools: the liquid surface sits ~9 px above the pocket floor
	var c := WorldData.pos_to_cell(p)
	return world.is_open(c) and world.is_solid(c + Vector2i(0, 1)) and fmod(p.y, Tiles.TILE_SIZE) > Tiles.TILE_SIZE - 9.0 and Biomes.index_at(c) == 0

func _draw() -> void:
	var vr := _view_rect()
	for g in _glow:
		var p: Vector2 = g[0]
		if not vr.has_point(p):
			continue
		var L: float = g[1]
		draw_line(p, p + Vector2(0, L), Color(0.6, 1.0, 0.9, 0.22), 1.0)
		for k in 3:
			var tw := 0.5 + 0.5 * sin(_t * 2.3 + g[2] + k * 1.7)
			draw_circle(p + Vector2(0, L * (0.4 + k * 0.3)), 1.3, Color(0.55, 1.0, 0.85, 0.4 + 0.6 * tw))
			draw_circle(p + Vector2(0, L * (0.4 + k * 0.3)), 3.5, Color(0.55, 1.0, 0.85, 0.1 * tw))
	for q in _parts:
		var a: float = clampf(q["life"] / q["max"] * 2.0, 0.0, 1.0)
		match q["k"]:
			"spore":
				draw_circle(q["p"], 1.1, Color(0.95, 1.0, 0.7, 0.55 * a))
			"mote":
				draw_circle(q["p"], 3.0, Color(1.0, 0.65, 0.2, 0.15 * a))
				draw_circle(q["p"], 1.2, Color(1.0, 0.85, 0.4, 0.9 * a))
			"drop":
				draw_line(q["p"] - Vector2(0, 2.5), q["p"], Color(q["c"], 0.9), 1.6)
			"splash":
				var u: float = 1.0 - q["life"] / q["max"]
				draw_arc(q["p"], 1.0 + u * 5.0, PI, TAU, 8, Color(q["c"], 1.0 - u), 1.0)
