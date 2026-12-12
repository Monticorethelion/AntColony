class_name TerrainTex
extends RefCounted
## Procedural texture factory for the terrain renderer. Everything is generated once at startup:
## - one 96x96 atlas per tile type (4x4 tiles of TEX px). Bulk materials tile seamlessly in world
##   space; per-tile materials (ores, roots) hold 16 independent variants.
## - edge pieces (solid/air coverage mask + rim-light/inner-shadow overlay) per 3x3 neighbourhood,
##   built lazily and cached.
## - crack stages, grass, lock icon.

const TEX := 24          ## texels per tile (2x the 12 px world tile, for detail)
const ATLAS := TEX * 4
const EDGE_R := 6.0      ## smoothing radius (texels) that rounds corners and sizes the bevel

## Types whose atlas holds 16 independent variants (chosen by cell hash) instead of seamless tiling.
const PER_TILE := [Tiles.ROOT, Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]

var atlas := {}            ## tile type -> Image (ATLAS x ATLAS)
var air_img: Image         ## tunnel back wall atlas
var clear_tile: Image      ## TEX x TEX fully transparent
var cracks: Array[Image] = []
var crack_tex: Array[ImageTexture] = []
var grass_blades: Array[Image] = []
var grass_fringe: Array[Image] = []
var border_masks: Array = []  ## [dir 0..3 (up, down, left, right)][variant 0..3] -> Image
var _edge_cache := {}      ## key -> [mask Image, overlay Image]
var rng := RandomNumberGenerator.new()

func _init() -> void:
	rng.seed = 4242
	clear_tile = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	air_img = _gen_air()
	atlas[Tiles.SOIL] = _gen_soil(Color("6e4a2a"), 1.0)
	atlas[Tiles.CLAY] = _gen_clay()
	atlas[Tiles.ROCK] = _gen_rock(Color("5b5855"), Color("7e7a74"), 0.25)
	atlas[Tiles.GRANITE] = _gen_granite()
	atlas[Tiles.BEDROCK] = _gen_rock(Color("1f1c21"), Color("38333b"), 0.4)
	atlas[Tiles.BUILT_WALL] = _gen_wall()
	atlas[Tiles.FUNGUS] = _gen_fungus()
	atlas[Tiles.BASALT] = _gen_rock(Color("2c2726"), Color("4c4441"), 0.55)      # main world's deep gates
	atlas[Tiles.OBSIDIAN] = _gen_rock(Color("130e19"), Color("40305a"), 0.12)
	atlas[Tiles.ROOT] = _gen_per_tile(Tiles.ROOT)
	atlas[Tiles.ORE_SUGAR] = _gen_per_tile(Tiles.ORE_SUGAR)
	atlas[Tiles.ORE_IRON] = _gen_per_tile(Tiles.ORE_IRON)
	atlas[Tiles.ORE_AMBER] = _gen_per_tile(Tiles.ORE_AMBER)
	_gen_cracks()
	_gen_grass()
	_gen_borders()

## Source rect inside the type's atlas for a given world cell.
func src_rect(t: int, c: Vector2i) -> Rect2i:
	if PER_TILE.has(t):
		var hsh := _hash(c)
		return Rect2i((hsh & 3) * TEX, ((hsh >> 2) & 3) * TEX, TEX, TEX)
	return Rect2i((c.x & 3) * TEX, (c.y & 3) * TEX, TEX, TEX)

func image_for(t: int) -> Image:
	return atlas.get(t, atlas[Tiles.SOIL])

static func _hash(c: Vector2i) -> int:
	var hsh := (c.x * 73856093) ^ (c.y * 19349663)
	hsh = (hsh ^ (hsh >> 13)) * 1274126177
	return absi(hsh ^ (hsh >> 16))

# ---------------------------------------------------------------- noise helpers

func _noise(freq: float, seed_off: int, kind := FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> Image:
	var n := FastNoiseLite.new()
	n.seed = 100 + seed_off
	n.noise_type = kind
	n.frequency = freq
	n.fractal_octaves = 3
	return n.get_seamless_image(ATLAS, ATLAS, false, false, 0.1, true)

func _cell_noise(freq: float, seed_off: int, ret: int) -> Image:
	var n := FastNoiseLite.new()
	n.seed = 200 + seed_off
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	n.cellular_return_type = ret
	n.cellular_jitter = 0.9
	return n.get_seamless_image(ATLAS, ATLAS, false, false, 0.1, true)

static func _ramp(a: Color, b: Color, c: Color, t: float) -> Color:
	t = clampf(t, 0.0, 1.0)
	return a.lerp(b, t * 2.0) if t < 0.5 else b.lerp(c, (t - 0.5) * 2.0)

func _pebble(pc: PixCanvas, cx: float, cy: float, r: float, base: Color) -> void:
	var ry := r * rng.randf_range(0.6, 0.95)
	for y in range(floori(cy - ry - 1), ceili(cy + ry + 1)):
		for x in range(floori(cx - r - 1), ceili(cx + r + 1)):
			var dx := (x + 0.5 - cx) / r
			var dy := (y + 0.5 - cy) / ry
			var d := dx * dx + dy * dy
			if d <= 1.0:
				# lit from upper-left: brighter on that side, dark crescent bottom-right
				var lit := clampf(0.6 - (dx + dy) * 0.45, 0.0, 1.0)
				var col := base.darkened(0.35).lerp(base.lightened(0.35), lit)
				pc.blend_px(x, y, col, 1.0 if d < 0.8 else 0.7)
			elif d <= 1.6 and dx + dy > 0.2:
				pc.blend_px(x, y, Color(0, 0, 0), 0.35)

# ---------------------------------------------------------------- bulk materials

func _gen_air() -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var n := _noise(0.05, 1)
	var f := _noise(0.3, 2)
	for y in ATLAS:
		for x in ATLAS:
			var v := n.get_pixel(x, y).r * 0.7 + f.get_pixel(x, y).r * 0.3
			pc.set_px(x, y, _ramp(Color("33221a"), Color("47301f"), Color("5c3f29"), v))
	# faint scratch marks left by mandibles
	for i in 40:
		var p := Vector2(rng.randf() * ATLAS, rng.randf() * ATLAS)
		var d := Vector2.from_angle(rng.randf_range(-0.6, 0.6) + PI * 0.5) * rng.randf_range(3, 7)
		pc.line(p, p + d, 1.0, Color("1a0e06"), 0.6)
	for i in 160:
		pc.blend_px(rng.randi() % ATLAS, rng.randi() % ATLAS, Color("5e4229"), 0.5)
	return pc.to_image()

func _gen_soil(mid: Color, pebble_amt: float) -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var n := _noise(0.045, 3)
	var f := _noise(0.25, 4)
	for y in ATLAS:
		for x in ATLAS:
			var v := n.get_pixel(x, y).r * 0.65 + f.get_pixel(x, y).r * 0.35
			pc.set_px(x, y, _ramp(mid.darkened(0.35), mid, mid.lightened(0.2), v))
	for i in 420:
		var x := rng.randi() % ATLAS
		var y := rng.randi() % ATLAS
		if rng.randf() < 0.6:
			pc.blend_px(x, y, mid.darkened(0.55), 0.7)
		else:
			pc.blend_px(x, y, mid.lightened(0.35), 0.6)
	# fine root hairs
	for i in 14:
		var p := Vector2(rng.randf() * ATLAS, rng.randf() * ATLAS)
		var ang := rng.randf() * TAU
		for s in rng.randi_range(6, 14):
			var q := p + Vector2.from_angle(ang) * 1.5
			pc.line(p, q, 1.0, Color("a07a48"), 0.45)
			p = q
			ang += rng.randf_range(-0.6, 0.6)
	for i in int(26 * pebble_amt):
		var base := Color("8d8068").lerp(Color("b59a74"), rng.randf())
		_pebble(pc, rng.randf() * ATLAS, rng.randf() * ATLAS, rng.randf_range(1.4, 3.2), base)
	return pc.to_image()

func _gen_clay() -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var n := _noise(0.04, 5)
	var f := _noise(0.2, 6)
	for y in ATLAS:
		for x in ATLAS:
			var nv := n.get_pixel(x, y).r
			# wavy sediment layers: integer frequency keeps it seamless over the atlas
			var layer := 0.5 + 0.5 * sin(TAU * (float(y) * 5.0 / ATLAS + nv * 0.9))
			var v := layer * 0.55 + f.get_pixel(x, y).r * 0.25 + nv * 0.2
			pc.set_px(x, y, _ramp(Color("6c3a26"), Color("94573a"), Color("b97a52"), v))
	for i in 140:
		pc.blend_px(rng.randi() % ATLAS, rng.randi() % ATLAS, Color("4a2416"), 0.6)
	for i in 30:
		pc.disc(rng.randf() * ATLAS, rng.randf() * ATLAS, rng.randf_range(0.8, 1.6), Color("c98d5e"), 0.5)
	for i in 8:
		_pebble(pc, rng.randf() * ATLAS, rng.randf() * ATLAS, rng.randf_range(1.2, 2.2), Color("a98a6e"))
	return pc.to_image()

func _gen_rock(dark: Color, light: Color, crack_amt: float) -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var facet := _cell_noise(0.07, 7, FastNoiseLite.RETURN_CELL_VALUE)
	var edge := _cell_noise(0.07, 7, FastNoiseLite.RETURN_DISTANCE2_SUB)
	var f := _noise(0.3, 8)
	for y in ATLAS:
		for x in ATLAS:
			var fv := facet.get_pixel(x, y).r
			var ev := edge.get_pixel(x, y).r
			var v := fv * 0.55 + f.get_pixel(x, y).r * 0.3 + 0.15
			var col := dark.lerp(light, v)
			if ev < 0.06 + crack_amt * 0.1:
				col = dark.darkened(0.55)
			elif ev < 0.14 + crack_amt * 0.1:
				col = col.lightened(0.12) # lit lip next to the crack
			pc.set_px(x, y, col)
	for i in 200:
		pc.blend_px(rng.randi() % ATLAS, rng.randi() % ATLAS, light.lightened(0.3), 0.4)
	return pc.to_image()

func _gen_granite() -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var f := _noise(0.12, 9)
	var edge := _cell_noise(0.05, 10, FastNoiseLite.RETURN_DISTANCE2_SUB)
	for y in ATLAS:
		for x in ATLAS:
			var col := Color("3d3844").lerp(Color("57505e"), f.get_pixel(x, y).r)
			if edge.get_pixel(x, y).r < 0.05:
				col = Color("1c1820")
			pc.set_px(x, y, col)
	for i in 900:
		var x := rng.randi() % ATLAS
		var y := rng.randi() % ATLAS
		var r := rng.randf()
		var col := Color("b07c86") if r < 0.35 else (Color("14121a") if r < 0.7 else Color("d6d2dc"))
		pc.set_px(x, y, col)
		if rng.randf() < 0.4:
			pc.set_px(x + 1, y, col.darkened(0.15))
	return pc.to_image()

func _gen_wall() -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS, Color("4a3020"))
	# packed soil pellets in offset rows
	for row in 16:
		for col in 12:
			var cx := col * 8.0 + (4.0 if row % 2 == 1 else 0.0) + 4.0
			var cy := row * 6.0 + 3.0
			_pebble(pc, cx, cy, 3.6, Color("a07850").lerp(Color("8a6040"), rng.randf()))
	return pc.to_image()

func _gen_fungus() -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	var n := _noise(0.08, 11)
	for y in ATLAS:
		for x in ATLAS:
			pc.set_px(x, y, _ramp(Color("3b4426"), Color("5d6a3a"), Color("7f8c50"), n.get_pixel(x, y).r))
	for i in 30:
		var p := Vector2(rng.randf() * ATLAS, rng.randf() * ATLAS)
		var ang := rng.randf() * TAU
		for s in 10:
			var q := p + Vector2.from_angle(ang) * 1.8
			pc.line(p, q, 1.0, Color("e6e2c8"), 0.5)
			p = q
			ang += rng.randf_range(-0.9, 0.9)
	for i in 40:
		pc.disc(rng.randf() * ATLAS, rng.randf() * ATLAS, rng.randf_range(0.8, 1.8), Color("efe7c9"), 0.9)
	return pc.to_image()

# ---------------------------------------------------------------- per-tile materials

## Per-tile materials are transparent overlays (crystals, nuggets, roots + their halo/stain); the
## renderer draws them over the surrounding bulk material so ore sits naturally in any stratum.
func _gen_per_tile(t: int) -> Image:
	var pc := PixCanvas.new(ATLAS, ATLAS)
	pc.wrap = false
	for v in 16:
		var ox := (v & 3) * TEX
		var oy := (v >> 2) * TEX
		match t:
			Tiles.ROOT: _draw_root(pc, ox, oy)
			Tiles.ORE_SUGAR: _draw_sugar(pc, ox, oy)
			Tiles.ORE_IRON: _draw_iron(pc, ox, oy)
			Tiles.ORE_AMBER: _draw_amber(pc, ox, oy)
	return pc.to_image()

## Default bulk material behind a per-tile overlay.
static func default_host(t: int) -> int:
	match t:
		Tiles.ORE_IRON: return Tiles.ROCK
		Tiles.ORE_AMBER: return Tiles.CLAY
	return Tiles.SOIL

func _draw_root(pc: PixCanvas, ox: int, oy: int) -> void:
	# one thick root crossing the tile edge-to-edge (so neighbours roughly connect) + fibres
	var y0 := oy + rng.randf_range(6, 18)
	var y1 := oy + rng.randf_range(6, 18)
	var pts: Array[Vector2] = []
	for i in 7:
		var t := i / 6.0
		pts.append(Vector2(ox + t * TEX, lerpf(y0, y1, t) + sin(t * PI * 2.0 + rng.randf()) * 2.0))
	for pass_i in 3:
		var width := [6.0, 4.6, 1.6][pass_i] as float
		var col := [Color("2e1c0c"), Color("7a5426"), Color("b98a4c")][pass_i] as Color
		for i in pts.size() - 1:
			var off := Vector2(0, -1.0) if pass_i == 2 else Vector2.ZERO
			pc.line(pts[i] + off, pts[i + 1] + off, width, col, 1.0)
	for i in 5:
		var p: Vector2 = pts[rng.randi_range(1, 5)]
		var ang := rng.randf_range(0.6, 2.5) * (1 if rng.randf() < 0.5 else -1)
		for s in 4:
			var q := p + Vector2.from_angle(ang) * 1.6
			if q.x > ox and q.x < ox + TEX and q.y > oy and q.y < oy + TEX:
				pc.line(p, q, 1.0, Color("9c7442"), 0.8)
			p = q
			ang += rng.randf_range(-0.4, 0.4)

func _draw_sugar(pc: PixCanvas, ox: int, oy: int) -> void:
	# a fan of glassy sugar crystals growing from one root point, with a pale halo in the soil
	var base := Vector2(ox + rng.randf_range(10, 14), oy + rng.randf_range(17, 20))
	for y in range(oy, oy + TEX):
		for x in range(ox, ox + TEX):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(base + Vector2(0, -5))
			if d < 11.0:
				pc.blend_px(x, y, Color("e6d3a6"), 0.3 * (1.0 - d / 11.0))
	var n := rng.randi_range(3, 4)
	for i in n:
		var ang := -PI * 0.5 + (float(i) / maxf(n - 1, 1) - 0.5) * 1.7 + rng.randf_range(-0.2, 0.2)
		var length := rng.randf_range(9.0, 14.0) * (1.0 if absf(ang + PI * 0.5) < 0.5 else 0.8)
		var wdt := rng.randf_range(2.0, 2.8)
		var dir := Vector2.from_angle(ang)
		var sd := dir.orthogonal()
		var b0 := base + dir * 1.0
		var sh := b0 + dir * (length - wdt * 1.4)
		var tip := b0 + dir * length
		var left := PackedVector2Array([b0 - sd * wdt, sh - sd * wdt, tip, b0])
		var right := PackedVector2Array([b0, tip, sh + sd * wdt, b0 + sd * wdt])
		var outline := PackedVector2Array([b0 - sd * (wdt + 0.9), sh - sd * (wdt + 0.9), tip + dir * 1.0, sh + sd * (wdt + 0.9), b0 + sd * (wdt + 0.9)])
		pc.poly(outline, Color("5a4428"), 0.9)
		pc.poly(left, Color("fffdf4"))
		pc.poly(right, Color("cdbb93"))
		pc.line(b0 + dir * 1.5 - sd * wdt * 0.45, sh - sd * wdt * 0.45, 1.0, Color.WHITE, 0.9)
	# loose sugar grains
	for i in 4:
		pc.blend_px(ox + rng.randi_range(2, TEX - 3), oy + rng.randi_range(14, TEX - 2), Color("fff6dc"), 0.9)

func _draw_iron(pc: PixCanvas, ox: int, oy: int) -> void:
	# rust-stained seam with angular metallic shards
	var c0 := Vector2(ox + 12, oy + 12)
	for y in range(oy, oy + TEX):
		for x in range(ox, ox + TEX):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c0)
			if d < 12.0:
				pc.blend_px(x, y, Color("a04a22"), 0.55 * (1.0 - d / 12.0))
	for i in rng.randi_range(3, 4):
		var r := rng.randf_range(3.2, 5.2)
		var cx := ox + rng.randf_range(r + 1, TEX - r - 1)
		var cy := oy + rng.randf_range(r + 1, TEX - r - 1)
		var pts := PackedVector2Array()
		var k := rng.randi_range(4, 6)
		var a0 := rng.randf() * TAU
		for v in k:
			pts.append(Vector2(cx, cy) + Vector2.from_angle(a0 + TAU * v / k) * r * rng.randf_range(0.6, 1.1))
		var shadow := PackedVector2Array()
		for p in pts:
			shadow.append(p + Vector2(0.8, 0.9))
		pc.poly(shadow, Color("140c0a"), 0.85)
		# shaded metallic facet: silver toward the upper-left light, rust on the lower-right rim
		var bb := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			bb = bb.expand(p)
		for y in range(floori(bb.position.y), ceili(bb.end.y)):
			for x in range(floori(bb.position.x), ceili(bb.end.x)):
				var q := Vector2(x + 0.5, y + 0.5)
				if not Geometry2D.is_point_in_polygon(q, pts):
					continue
				var rel := (q - Vector2(cx, cy)) / r
				var lit := clampf(-rel.dot(Vector2(0.7, 0.7)) * 0.9 + 0.35, 0.0, 1.0)
				var col := Color("4a4248").lerp(Color("f4f2ff"), lit * lit)
				if rel.dot(Vector2(0.7, 0.7)) > 0.5:
					col = col.lerp(Color("c8602e"), 0.7)
				pc.set_px(x, y, col)
		pc.blend_px(int(cx - r * 0.35), int(cy - r * 0.35), Color.WHITE, 1.0)

func _draw_amber(pc: PixCanvas, ox: int, oy: int) -> void:
	for i in rng.randi_range(1, 2):
		var r := rng.randf_range(4.0, 6.0)
		var cx := ox + rng.randf_range(r + 1, TEX - r - 1)
		var cy := oy + rng.randf_range(r + 1, TEX - r - 1)
		for y in range(floori(cy - r - 1), ceili(cy + r + 1)):
			for x in range(floori(cx - r - 1), ceili(cx + r + 1)):
				var d := Vector2(x + 0.5 - cx, (y + 0.5 - cy) * 1.15).length() / r
				if d <= 1.0:
					var col := Color("ffd76a").lerp(Color("e08a1a"), d).lerp(Color("7a3a08"), maxf(d - 0.75, 0.0) * 4.0)
					pc.set_px(x, y, col)
				elif d <= 1.25:
					pc.blend_px(x, y, Color("2a1404"), 0.5)
				elif d <= 1.9:
					pc.blend_px(x, y, Color("e08a1a"), 0.18 * (1.9 - d) / 0.65)
		if rng.randf() < 0.5:
			pc.disc(cx + 1, cy + 1, 0.9, Color("3a1a04"), 0.9) # a tiny trapped seed
		pc.disc(cx - r * 0.4, cy - r * 0.45, 1.1, Color("fffbe0"), 0.95)

# ---------------------------------------------------------------- cracks + grass

func _gen_cracks() -> void:
	var pc := PixCanvas.new(TEX, TEX)
	pc.wrap = false
	var tips: Array[Vector2] = [Vector2(TEX * 0.5, TEX * 0.5)]
	for stage in 4:
		var n_lines := [2, 3, 4, 6][stage] as int
		for i in n_lines:
			var p: Vector2 = tips[rng.randi() % tips.size()]
			var ang := rng.randf() * TAU
			var steps := rng.randi_range(3, 6)
			for s in steps:
				var q := p + Vector2.from_angle(ang) * rng.randf_range(1.5, 2.6)
				q = q.clamp(Vector2(1, 1), Vector2(TEX - 2, TEX - 2))
				var wdt := 1.0 + stage * 0.3   # cracks widen as the tile weakens
				pc.line(p + Vector2(0, 1), q + Vector2(0, 1), wdt, Color("f0d4ac"), 0.5)
				pc.line(p, q, wdt, Color("0c0603"), 1.0)
				p = q
				ang += rng.randf_range(-0.7, 0.7)
			tips.append(p)
		cracks.append(pc.to_image())
		crack_tex.append(ImageTexture.create_from_image(cracks[stage]))

func _gen_grass() -> void:
	for v in 4:
		var blades := PixCanvas.new(TEX, TEX)
		blades.wrap = false
		var fringe := PixCanvas.new(TEX, TEX)
		fringe.wrap = false
		for x in TEX:
			var hgt := rng.randi_range(2, 8)
			if rng.randf() < 0.15:
				hgt = rng.randi_range(9, 13)
			var lean := rng.randf_range(-0.25, 0.25)
			for k in hgt:
				var y := TEX - 1 - k
				var t := float(k) / hgt
				var col := Color("3c6e22").lerp(Color("8ccf4e"), t)
				blades.set_px(clampi(x + int(lean * k), 0, TEX - 1), y, col)
			if hgt > 9 and rng.randf() < 0.35:
				var fx := clampi(x + int(lean * hgt), 1, TEX - 2)
				var fy := TEX - 1 - hgt
				var petal := [Color("fff6c8"), Color("f7d24a"), Color("e98aa8")][rng.randi() % 3] as Color
				blades.set_px(fx - 1, fy, petal)
				blades.set_px(fx + 1, fy, petal)
				blades.set_px(fx, fy - 1, petal)
				blades.set_px(fx, fy, Color("f0a020"))
			var depth := rng.randi_range(2, 5)
			for k in depth:
				fringe.set_px(x, k, Color("4c8a2a").lerp(Color("2c5418"), float(k) / depth))
			fringe.blend_px(x, depth, Color("000000"), 0.35)
			fringe.blend_px(x, 0, Color("a6e060"), 0.7)
		grass_blades.append(blades.to_image())
		grass_fringe.append(fringe.to_image())

## Ragged masks used to let a softer neighbouring material bleed a few texels into a tile, so
## material boundaries look organic instead of following the tile grid.
func _gen_borders() -> void:
	for dir in 4:
		var vars: Array[Image] = []
		for v in 4:
			var pc := PixCanvas.new(TEX, TEX)
			pc.wrap = false
			var depth := rng.randf_range(1.5, 5.0)
			for i in TEX:
				depth = clampf(depth + rng.randf_range(-1.5, 1.5), 0.5, 7.5)
				# taper to zero at the corners so neighbouring borders meet cleanly
				var taper := minf(minf(i, TEX - 1 - i) / 4.0, 1.0)
				for k in int(depth * taper + 0.5):
					match dir:
						0: pc.set_px(i, k, Color.WHITE)
						1: pc.set_px(i, TEX - 1 - k, Color.WHITE)
						2: pc.set_px(k, i, Color.WHITE)
						3: pc.set_px(TEX - 1 - k, i, Color.WHITE)
			vars.append(pc.to_image())
		border_masks.append(vars)

# ---------------------------------------------------------------- edge pieces

## key: bits 0..8 = solidity of the 3x3 neighbourhood (row-major, bit 4 = centre), bit 9 = sky cell.
## Returns [mask, overlay]: mask alpha marks texels that show the solid material.
func edge_piece(key: int) -> Array:
	if _edge_cache.has(key):
		return _edge_cache[key]
	var sky := (key & 512) != 0
	var solid: Array[bool] = []
	for i in 9:
		solid.append((key & (1 << i)) != 0)
	# smoothed occupancy on a (TEX+2)^2 grid so we can take gradients
	var g := PackedFloat32Array()
	var n := TEX + 2
	g.resize(n * n)
	# the box filter is separable: overlap = overlap_x(column) * overlap_y(row)
	var ov1 := PackedFloat32Array()
	ov1.resize(n * 3)
	for gx in n:
		var px := gx - 1 + 0.5
		for col in 3:
			var c0 := (col - 1) * TEX
			ov1[gx * 3 + col] = maxf(minf(px + EDGE_R, c0 + TEX) - maxf(px - EDGE_R, c0), 0.0)
	var norm := 1.0 / (4.0 * EDGE_R * EDGE_R)
	for gy in n:
		for gx in n:
			var acc := 0.0
			for i in 9:
				if solid[i]:
					acc += ov1[gx * 3 + i % 3] * ov1[gy * 3 + i / 3]
			g[gy * n + gx] = acc * norm
	var mask := PixCanvas.new(TEX, TEX)
	mask.wrap = false
	var ov := PixCanvas.new(TEX, TEX)
	ov.wrap = false
	var r2 := EDGE_R * 2.0
	for y in TEX:
		for x in TEX:
			var v := g[(y + 1) * n + x + 1]
			var grad := Vector2(g[(y + 1) * n + x + 2] - g[(y + 1) * n + x], g[(y + 2) * n + x + 1] - g[y * n + x + 1])
			var nrm := -grad.normalized() if grad.length() > 0.0001 else Vector2.ZERO
			var up := -nrm.y # +1 = surface faces up (lit floor), -1 = faces down (ceiling)
			if v >= 0.5:
				mask.set_px(x, y, Color.WHITE)
				if nrm == Vector2.ZERO:
					continue
				var d_in := (v - 0.5) * r2
				if d_in < 1.0:
					ov.blend_px(x, y, Color("120904"), 0.7 * (1.0 - d_in))
				elif d_in < 5.0:
					var k := 1.0 - (d_in - 1.0) / 4.0
					k = k * k
					if up > 0.0:
						ov.blend_px(x, y, Color("ffe6b8"), 0.6 * up * k)
					else:
						ov.blend_px(x, y, Color("000000"), 0.45 * -up * k)
					ov.blend_px(x, y, Color("fff0d8"), 0.22 * (1.0 - absf(up)) * k)
			else:
				var d_out := (0.5 - v) * r2
				if nrm == Vector2.ZERO:
					continue
				if d_out < 1.0:
					ov.blend_px(x, y, Color("0a0502"), 0.45 * (1.0 - d_out))
				if not sky:
					var k2 := clampf(1.0 - d_out / (EDGE_R * 1.1), 0.0, 1.0)
					ov.blend_px(x, y, Color("000000"), 0.55 * k2 * k2)
	var res := [mask.to_image(), ov.to_image()]
	_edge_cache[key] = res
	return res
