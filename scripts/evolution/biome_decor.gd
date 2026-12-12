class_name BiomeDecor
extends Node2D
## Signature formations drawn over the terrain shader, so each biome says what it is good for at a
## glance: Rootweave's living root strands (from the surface plants down to nectar pools at their
## tips), Rustvein's rust-stained stalactites, stalagmites and rusty floor pools, Amberdeep's amber
## geode crystals and fossil ancestors. Chunk-cached: a chunk re-records only when a nearby tile changes.

const ROWS := 16

var world: WorldData
var _chunks: Array[Chunk] = []

func setup(wd: WorldData) -> void:
	world = wd
	for y0 in range(0, wd.height, ROWS):
		var ch := Chunk.new()
		ch.world = wd
		ch.y0 = y0
		ch.y1 = mini(y0 + ROWS, wd.height)
		_chunks.append(ch)
	for b in Biomes.all():
		for d in b.decor:
			var i: int = clampi(d["cell"].y / ROWS, 0, _chunks.size() - 1)
			_chunks[i].items.append(d)
	var rw := Biomes.by_id("rootweave") as RootweaveBiome
	if rw != null:
		_chunks[0].plants = rw.plants
		_chunks[0].root_w = rw.root_w
		for ch in _chunks:
			ch.root_w = rw.root_w
		for e in rw.root_edges:
			_chunks[clampi(e[1].y / ROWS, 0, _chunks.size() - 1)].edges.append(e)
	for ch in _chunks:
		add_child(ch)
	wd.tile_changed.connect(_on_tile_changed)

func _on_tile_changed(c: Vector2i) -> void:
	var seen := {}
	for dy in [-2, 0, 2]:
		var i: int = (c.y + int(dy)) / ROWS
		if i >= 0 and i < _chunks.size() and not seen.has(i):
			seen[i] = true
			_chunks[i].queue_redraw()

class Chunk extends Node2D:
	var world: WorldData
	var y0 := 0
	var y1 := 0
	var items: Array = []
	var plants: Array = []
	var root_w := {}
	var edges: Array = []
	## Solid shapes are gathered into one triangle list and sent as a single draw call (instead of
	## one call per polygon / circle), which keeps the decor cheap on phones.
	var _tp := PackedVector2Array()
	var _tc := PackedColorArray()

	func _draw() -> void:
		if not plants.is_empty():
			_surface()
		_roots()
		for d in items:
			match d["kind"]:
				"pool": _pool(d)
				"stalactite": _stalactite(d)
				"stalagmite": _stalagmite(d)
				"rustpool": _rustpool(d)
				"fossil": _fossil(d)
				"geode": _geode(d)
				"mushroom": _mushroom(d)
				"ember": _ember(d)

	# --- Rootweave ------------------------------------------------------------------------
	## Strands follow the recorded root graph; each node is nudged off the cell centre (stable hash)
	## so roots meander organically instead of tracing the grid.
	func _node(c: Vector2i) -> Vector2:
		if c.y <= world.surface_y:
			return WorldData.cell_to_pos(c) + Vector2(0, -2)
		return WorldData.cell_to_pos(c) + Vector2(BiomeView.hash01(c.x, c.y, 31) - 0.5, BiomeView.hash01(c.x, c.y, 32) - 0.5) * 6.0

	func _roots() -> void:
		var bark := Color("a07a48")
		var dark := Color("3e2818")
		for pass_i in 3:
			if pass_i == 2:
				_flush()
			for e in edges:
				var a: Vector2i = e[0]
				var b: Vector2i = e[1]
				if world.get_tile(a) != Tiles.ROOT or world.get_tile(b) != Tiles.ROOT:
					continue
				var wa: float = root_w.get(a, 3.0)
				var wb: float = root_w.get(b, 3.0)
				var pa := _node(a)
				var pb := _node(b)
				if pass_i == 0:
					_seg(pa, pb, wa + 2.5, wb + 2.5, dark)
					_disc(pb, (wb + 2.5) * 0.5, dark)
					if a.y == world.surface_y:
						_seg(pa + Vector2(0, -6), pa, wa + 2.5, wa + 2.5, dark)
				elif pass_i == 1:
					_seg(pa, pb, wa, wb, bark)
					_disc(pb, wb * 0.5, bark)
					_disc(pa, wa * 0.5, bark)
					if a.y == world.surface_y:
						_seg(pa + Vector2(0, -6), pa, wa, wa, bark)
				else:
					# bark highlight down the lit side, and fine root hairs
					var d := (pb - pa).normalized()
					var n := Vector2(-d.y, d.x)
					if wa > 3.0:
						draw_line(pa + n * wa * 0.22, pb + n * wb * 0.22, Color(1, 0.92, 0.7, 0.3), maxf(1.0, wa * 0.18))
					var h := BiomeView.hash01(b.x, b.y, 7)
					if h > 0.55:
						var s := 1.0 if h > 0.77 else -1.0
						var m := pa.lerp(pb, 0.5) + n * s * wb * 0.5
						draw_line(m, m + n * s * (3.0 + h * 5.0) + d * 3.0, Color(bark, 0.6), 1.0)

	func _seg(a: Vector2, b: Vector2, wa: float, wb: float, col: Color) -> void:
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x)
		_fan(PackedVector2Array([a + n * wa * 0.5, b + n * wb * 0.5, b - n * wb * 0.5, a - n * wa * 0.5]), col)

	## Queue a convex polygon (as a triangle fan) into the batch.
	func _fan(pts: PackedVector2Array, col: Color) -> void:
		for i in range(1, pts.size() - 1):
			_tp.append(pts[0]); _tp.append(pts[i]); _tp.append(pts[i + 1])
			for k in 3:
				_tc.append(col)

	## Queue a filled circle into the batch.
	func _disc(c: Vector2, r: float, col: Color) -> void:
		var segs := clampi(int(r * 1.2) + 6, 8, 24)
		var prev := c + Vector2(r, 0)
		for i in range(1, segs + 1):
			var a := TAU * i / segs
			var p := c + Vector2(cos(a), sin(a)) * r
			_tp.append(c); _tp.append(prev); _tp.append(p)
			for k in 3:
				_tc.append(col)
			prev = p

	## Draw everything queued so far in one call (keeps draw order relative to later draws).
	func _flush() -> void:
		if _tp.is_empty():
			return
		var idx := PackedInt32Array()
		idx.resize(_tp.size())
		for i in _tp.size():
			idx[i] = i
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, _tp, _tc)
		_tp = PackedVector2Array()
		_tc = PackedColorArray()

	func _pool(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if not world.is_open(c):
			return
		# find the pocket floor under the centre
		var fy := c.y
		while fy < c.y + 3 and world.is_open(Vector2i(c.x, fy + 1)):
			fy += 1
		var ts := float(Tiles.TILE_SIZE)
		var bottom := (fy + 1) * ts
		var rx: float = d["rx"] * ts * 0.82
		var depth := 9.0
		var cx := (c.x + 0.5) * ts
		var surf := bottom - depth
		var pts := PackedVector2Array()
		for i in 13:
			var a := PI * i / 12.0
			pts.append(Vector2(cx + cos(a) * rx, surf + sin(a) * depth))
		draw_colored_polygon(pts, Color(0.95, 0.62, 0.12, 0.92))
		var inner := PackedVector2Array()
		for i in 13:
			var a := PI * i / 12.0
			inner.append(Vector2(cx + cos(a) * rx * 0.8, surf + 1.5 + sin(a) * depth * 0.6))
		draw_colored_polygon(inner, Color(1.0, 0.8, 0.3, 0.7))
		draw_line(Vector2(cx - rx, surf), Vector2(cx + rx, surf), Color(1, 0.95, 0.7), 1.5)
		draw_circle(Vector2(cx - rx * 0.4, surf + 3), 1.2, Color(1, 1, 0.9))
		# the root tip dangling into the pool
		var tip: Vector2i = d["tip"]
		if world.get_tile(tip) == Tiles.ROOT:
			var tp := WorldData.cell_to_pos(tip)
			draw_line(tp, Vector2(tp.x + 1, surf - 1), Color("8a6a40"), 2.0)
			draw_circle(Vector2(tp.x + 1, surf - 2), 1.6, Color(1, 0.85, 0.4))

	func _surface() -> void:
		var ts := float(Tiles.TILE_SIZE)
		var sy := world.surface_y
		# grass fringe along every exposed surface tile
		for x in world.width:
			var c := Vector2i(x, sy)
			if world.is_open(c) or not world.is_open(c + Vector2i(0, -1)):
				continue
			var p := Vector2(x * ts, sy * ts)
			draw_rect(Rect2(p + Vector2(0, -2), Vector2(ts, 4)), Color("4f7f32"))
			for k in 4:
				var bx := 1.0 + k * 3.0 + BiomeView.hash01(x, k) * 2.0
				var hh := 3.0 + BiomeView.hash01(x, k, 3) * 6.0
				draw_line(p + Vector2(bx, 1), p + Vector2(bx + (BiomeView.hash01(k, x) - 0.5) * 3.0, -hh), Color("5d8f3a").lightened(0.08 * k), 1.0)
			if BiomeView.hash01(x, 9) > 0.82:
				draw_circle(p + Vector2(6, -7), 1.8, [Color("f2d24a"), Color("e86f8a"), Color("f4f0ea")][int(BiomeView.hash01(x, 10) * 2.99)])
		for pl in plants:
			var x: int = pl["x"]
			if world.is_open(Vector2i(x, sy)):
				continue
			var base := Vector2((x + 0.5) * ts, sy * ts)
			var s: float = pl["size"]
			if pl["kind"] == "tree":
				var h := 70.0 + 50.0 * s
				var tw := 7.0 + 3.0 * s
				_fan(PackedVector2Array([base + Vector2(-tw, 2), base + Vector2(-tw * 0.45, -h), base + Vector2(tw * 0.45, -h), base + Vector2(tw, 2)]), Color("5a3e26"))
				_seg(base + Vector2(-tw * 0.3, 0), base + Vector2(-tw * 0.15, -h), 1.5, 1.5, Color(1, 0.9, 0.7, 0.2))
				# root flare
				_fan(PackedVector2Array([base + Vector2(-tw - 6, 2), base + Vector2(-tw * 0.5, -10), base + Vector2(tw * 0.5, -10), base + Vector2(tw + 6, 2)]), Color("5a3e26"))
				_seg(base + Vector2(0, -h * 0.6), base + Vector2(18 * s + 8, -h * 0.85), 3.0, 3.0, Color("5a3e26"))
				var cc := base + Vector2(0, -h - 10)
				var blobs := [Vector2(0, 0), Vector2(-22, 8), Vector2(22, 6), Vector2(-12, -14), Vector2(14, -16), Vector2(0, -26)]
				for i in blobs.size():
					var r := (20.0 + 8.0 * s) * (1.0 - i * 0.06)
					_disc(cc + blobs[i] * (0.8 + 0.4 * s) + Vector2(0, 4), r, Color("2f5a2a"))
				for i in blobs.size():
					var r := (20.0 + 8.0 * s) * (1.0 - i * 0.06)
					_disc(cc + blobs[i] * (0.8 + 0.4 * s), r * 0.9, Color("3f7a34").lerp(Color("5c9a3e"), i / 6.0))
					_disc(cc + blobs[i] * (0.8 + 0.4 * s) + Vector2(-r * 0.3, -r * 0.35), r * 0.35, Color(0.75, 0.9, 0.5, 0.25))
			else:
				var r := 10.0 + 10.0 * s
				for i in 4:
					var o := Vector2((i - 1.5) * r * 0.6, -r * 0.6 - (6.0 if i % 2 else 0.0))
					_disc(base + o, r * 0.7, Color("41753a").lerp(Color("5f9644"), i / 4.0))
				for i in 4:
					var fp := base + Vector2((BiomeView.hash01(x, i, 2) - 0.5) * r * 2.0, -r * 0.4 - BiomeView.hash01(x, i, 3) * r)
					_disc(fp, 2.4, Color("f0b84a") if i % 2 else Color("f4ecf0"))
					_disc(fp, 0.9, Color("c0542a"))
		_flush()

	# --- Rustvein -------------------------------------------------------------------------
	## Rust-stained stalactites: each one its own shape (a lumpy, slightly bent drip-stone, sometimes with
	## a thin sister spike), only some still dripping. Thinned out by a stable hash so a ceiling reads as
	## a few formations, not a row of identical posts.
	func _stalactite(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if not world.is_open(c) or world.is_open(c + Vector2i(0, -1)):
			return
		var h := BiomeView.hash01(c.x, c.y, 71)
		if h < 0.45:
			return
		var ts := float(Tiles.TILE_SIZE)
		var top := Vector2((c.x + 0.2 + 0.6 * BiomeView.hash01(c.x, c.y, 72)) * ts, c.y * ts)
		var L: float = d["len"] * ts * (0.6 + 0.8 * BiomeView.hash01(c.x, c.y, 73))
		var hw: float = d["w"] * ts * (0.3 + 0.3 * BiomeView.hash01(c.x, c.y, 74))
		_drip_stone(top, L, hw, 1.0, h)
		if h > 0.8:   # a thin sister spike
			_drip_stone(top + Vector2(hw * 1.6 * (1.0 if h > 0.9 else -1.0), 0), L * 0.45, hw * 0.5, 1.0, h * 0.5)
		if h > 0.7:   # still dripping: a dark rust bead, not a light
			draw_circle(top + Vector2((h - 0.85) * 2.0, L + 2.0), 1.1, Color(0.62, 0.28, 0.12, 0.85))

	## A lumpy drip-stone from `base` along dir (1 down from a ceiling, -1 up from a floor).
	func _drip_stone(base: Vector2, L: float, hw: float, dir: float, h: float) -> void:
		var bend := (h - 0.6) * hw * 1.4
		var pts := PackedVector2Array()
		var n := 5
		for i in n + 1:   # left flank, root to tip
			var k := float(i) / n
			var wv := hw * (1.0 - k) * (1.0 + 0.18 * sin(k * 9.0 + h * 20.0))
			pts.append(base + Vector2(-wv + bend * k * k, dir * (L * k - 1.0)))
		for i in range(n - 1, -1, -1):   # right flank back up
			var k := float(i) / n
			var wv := hw * (1.0 - k) * (1.0 + 0.18 * cos(k * 7.0 + h * 13.0))
			pts.append(base + Vector2(wv + bend * k * k, dir * (L * k - 1.0)))
		draw_colored_polygon(pts, Color("4e2216").lerp(Color("7a3a24"), h))
		# the lit flank and a rust stain running down it
		var tip := base + Vector2(bend, dir * L)
		draw_line(base + Vector2(-hw * 0.45, dir * 1.0), base.lerp(tip, 0.7) + Vector2(-hw * 0.12, 0), Color(0.82, 0.45, 0.25, 0.55), 1.0)

	func _stalagmite(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if not world.is_open(c) or world.is_open(c + Vector2i(0, 1)):
			return
		var h := BiomeView.hash01(c.x, c.y, 75)
		if h < 0.4:
			return
		var ts := float(Tiles.TILE_SIZE)
		var bot := Vector2((c.x + 0.2 + 0.6 * BiomeView.hash01(c.x, c.y, 76)) * ts, (c.y + 1) * ts)
		var L: float = d["len"] * ts * (0.5 + 0.7 * BiomeView.hash01(c.x, c.y, 77))
		var hw: float = d["w"] * ts * (0.35 + 0.35 * h)
		_drip_stone(bot, L, hw, -1.0, h)

	func _rustpool(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		var n: int = d["len"]
		for i in n:
			var cc := c + Vector2i(i, 0)
			if not world.is_open(cc) or world.is_open(cc + Vector2i(0, 1)):
				return
		var ts := float(Tiles.TILE_SIZE)
		var y := (c.y + 1) * ts
		var x0 := c.x * ts + 4.0
		var x1 := (c.x + n) * ts - 4.0
		var pts := PackedVector2Array([Vector2(x0 - 4, y - 6), Vector2(x1 + 4, y - 6), Vector2(x1, y), Vector2(x0, y)])
		draw_colored_polygon(pts, Color(0.55, 0.22, 0.08, 0.92))
		draw_rect(Rect2(x0, y - 4, x1 - x0, 3), Color(0.7, 0.32, 0.12, 0.6))
		draw_line(Vector2(x0 - 3, y - 6), Vector2(x1 + 3, y - 6), Color(1.0, 0.62, 0.34, 0.85), 1.4)
		draw_line(Vector2(x0 + 6, y - 4), Vector2(x0 + 16, y - 4), Color(1, 0.8, 0.6, 0.4), 1.0)

	# --- Amberdeep ------------------------------------------------------------------------
	func _fossil(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if world.get_tile(c) != Tiles.ORE_AMBER:
			return
		var p := WorldData.cell_to_pos(c)
		# a clearer bubble of resin around the trapped ancestor
		draw_circle(p, 6.5, Color(1.0, 0.78, 0.35, 0.35))
		var g := p + Vector2(-1.5 if not d["flip"] else 1.5, 3.2)
		AntArt.draw_profile(self, g, 3.4, Castes.info("worker")["art"], Color.BLACK, Color.BLACK, "worker", 1.0, 0.0, Color(0.22, 0.07, 0.01, 0.95), -1.0, d["flip"])

	func _geode(d: Dictionary) -> void:
		var s: Vector2i = d["cell"]
		var rx := int(ceil(d["rx"])) + 1
		var ry := int(ceil(d["ry"])) + 1
		var ts := float(Tiles.TILE_SIZE)
		# warm resin light filling the hollow
		var ctr := WorldData.cell_to_pos(s)
		for k in 5:
			draw_set_transform(ctr, 0.0, Vector2(float(d["rx"]) / float(d["ry"]), 1.0))
			draw_circle(Vector2.ZERO, float(d["ry"]) * ts * (1.0 - k * 0.17), Color(1.0, 0.6, 0.18, 0.06))
		draw_set_transform(Vector2.ZERO)
		for y in range(s.y - ry, s.y + ry + 1):
			for x in range(s.x - rx, s.x + rx + 1):
				var c := Vector2i(x, y)
				if not world.is_open(c):
					continue
				var p := WorldData.cell_to_pos(c)
				for dd in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
					if world.get_tile(c + dd) != Tiles.ORE_AMBER:
						continue
					var h := BiomeView.hash01(x * 3 + dd.x, y * 5 + dd.y, 11)
					var dir := -Vector2(dd)
					var nrm := Vector2(-dir.y, dir.x)
					var edge := p - dir * ts * 0.5
					for k in 2:
						var off := nrm * ((k - 0.5) * 5.0 + (h - 0.5) * 3.0)
						var L := 4.0 + h * 5.0 - k * 1.5
						var b0 := edge + off
						draw_colored_polygon(PackedVector2Array([b0 + nrm * 2.2, b0 + dir * L, b0 - nrm * 2.2]), Color(1.0, 0.62, 0.15, 0.95))
						draw_colored_polygon(PackedVector2Array([b0 + nrm * 2.2, b0 + dir * L, b0]), Color(1.0, 0.86, 0.45, 0.9))

	# --- Sporelight Grottoes (main world) ---------------------------------------------------
	## A giant grotto mushroom on a fungus floor: pale stalk, domed glowing cap with spots, a soft halo.
	func _mushroom(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if not world.is_open(c) or world.is_open(c + Vector2i(0, 1)):
			return
		var ts := float(Tiles.TILE_SIZE)
		var h: float = d["h"] * ts
		var w: float = d["w"] * ts * 0.75
		var base := Vector2((c.x + 0.5) * ts, (c.y + 1) * ts)
		var top := base - Vector2(0, h)
		var hue: float = d["hue"]
		var cap := Color.from_hsv(lerpf(0.42, 0.55, hue), 0.45, 0.95)
		draw_circle(top, w * 1.9, Color(cap, 0.08))
		draw_circle(top, w * 1.25, Color(cap, 0.12))
		_seg(base, top, 3.2, 2.2, Color("d8d4c0"))
		_seg(base, top.lerp(base, 0.3), 1.2, 1.0, Color("a8a490"))
		_flush()
		draw_set_transform(top, 0.0, Vector2(1.0, 0.55))
		draw_circle(Vector2.ZERO, w, cap.darkened(0.25))
		draw_circle(Vector2(0, -w * 0.15), w * 0.85, cap)
		draw_set_transform(Vector2.ZERO)
		for k in 3:
			var sp := top + Vector2((BiomeView.hash01(c.x, k, 41) - 0.5) * w * 1.2, -w * 0.25 * BiomeView.hash01(c.x, k, 42))
			draw_circle(sp, 1.3, Color(1, 1, 0.9, 0.9))

	# --- Cinder Mantle (main world) ---------------------------------------------------------
	## Lava light glowing up out of a fissure / vault floor: a hot core and a wide red halo.
	func _ember(d: Dictionary) -> void:
		var c: Vector2i = d["cell"]
		if not world.is_open(c):
			return
		var ts := float(Tiles.TILE_SIZE)
		var r: float = d["r"] * ts
		var h := BiomeView.hash01(c.x, c.y, 61)
		if world.is_solid(c + Vector2i(0, 1)):
			# a lava pool on the floor: soft heat haze, a molten lens with dark crust plates, a hot rim
			var base := WorldData.cell_to_pos(c) + Vector2(0, ts * 0.5)
			for k in 4:
				draw_set_transform(base + Vector2(0, -ts * 0.4), 0.0, Vector2(1.0, 0.6))
				draw_circle(Vector2.ZERO, r * (2.4 - k * 0.45), Color(1.0, 0.3, 0.05, 0.05))
			draw_set_transform(base, 0.0, Vector2(1.0, 0.32))
			draw_circle(Vector2.ZERO, r * 1.05 + 1.5, Color(0.12, 0.04, 0.02, 0.95))
			draw_circle(Vector2.ZERO, r * 1.05, Color(1.0, 0.42, 0.08))
			draw_circle(Vector2(0, -r * 0.15), r * 0.7, Color(1.0, 0.7, 0.25))
			draw_set_transform(Vector2.ZERO)
			for k in 3:
				var px := (BiomeView.hash01(c.x, k, 62) - 0.5) * r * 1.3
				var pw := 1.5 + BiomeView.hash01(c.y, k, 63) * r * 0.35
				draw_line(base + Vector2(px - pw, -0.5), base + Vector2(px + pw, -0.5), Color(0.2, 0.06, 0.03, 0.85), 1.6)
			draw_line(base + Vector2(-r * 0.8, -r * 0.3), base + Vector2(r * 0.8, -r * 0.3), Color(1.0, 0.92, 0.6, 0.55), 1.0)
		else:
			# a fissure: heat glowing out of a crack, a molten drip at its lip
			var p := WorldData.cell_to_pos(c)
			for k in 4:
				draw_circle(p, r * (1.9 - k * 0.38), Color(1.0, 0.28, 0.05, 0.045))
			var a := p + Vector2((h - 0.5) * ts * 0.5, -ts * 0.5)
			var b := p + Vector2((0.5 - h) * ts * 0.4, ts * 0.5)
			draw_line(a, b, Color(0.25, 0.06, 0.02, 0.9), 3.0)
			draw_line(a, b, Color(1.0, 0.55, 0.15, 0.9), 1.4)
			draw_circle(a.lerp(b, 0.5) + Vector2(0.5, 0), 1.2, Color(1.0, 0.9, 0.55))
