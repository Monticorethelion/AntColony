class_name SliceDeepTiles
## Procedural atlases for the deep world's rocks (SliceDeepBands body + gate tiles), added to the shared
## TerrainTex the moment a band is first generated (so start-up pays nothing for bands far below).
## Each starts from TerrainTex's faceted rock in the band's colours, then gets its own detail: crystal
## shards, fossil shells, sea-mud layers, salt cubes, mineral grains, magma cracks, star specks, metal
## cross-hatching, gold veins. Atlases tile seamlessly (all detail wraps at the atlas edge). Detail is
## kept sparse on purpose: at play zoom fine speckle turns into noise that hides tunnels and ants.

const LOOK := {
	Tiles.GEODE_ROCK: [Color("4a4266"), Color("7a6ea8"), 0.3, "shards"],
	Tiles.PUMICE: [Color("6e6a64"), Color("a8a298"), 0.15, "pores"],
	Tiles.BONESTONE: [Color("8a7a5e"), Color("c8b896"), 0.2, "fossils"],
	Tiles.QUARTZ: [Color("9a96aa"), Color("e6e2f2"), 0.12, "shards"],
	Tiles.SEABED: [Color("1e343a"), Color("3a5e66"), 0.25, "layers"],
	Tiles.SHALE: [Color("1c1e26"), Color("3a3e4a"), 0.35, "layers"],
	Tiles.HALITE: [Color("a88e90"), Color("ead8d6"), 0.15, "cubes"],
	Tiles.GYPSUM: [Color("b8ae96"), Color("f2ead6"), 0.1, "needles"],
	Tiles.OLIVINE: [Color("3e4c22"), Color("7a8e44"), 0.3, "grains"],
	Tiles.SERPENTINE: [Color("22382a"), Color("4a6e50"), 0.25, "veins"],
	Tiles.FURNACE: [Color("2e1a16"), Color("5a3428"), 0.5, "magma"],
	Tiles.PERIDOT: [Color("5a7a1e"), Color("b8d84a"), 0.12, "shards"],
	Tiles.STARSTONE: [Color("14162c"), Color("343c6a"), 0.3, "stars"],
	Tiles.ECLOGITE: [Color("3a3a36"), Color("6a6a5e"), 0.3, "garnets"],
	Tiles.IRONFALL: [Color("4a2216"), Color("8a4a2e"), 0.35, "drips"],
	Tiles.HEMATITE: [Color("2a0e0c"), Color("6a2a22"), 0.3, "metal"],
	Tiles.LODESTONE: [Color("2e323a"), Color("5e6472"), 0.25, "hatch"],
	Tiles.KAMACITE: [Color("5a5e66"), Color("b0b6c0"), 0.15, "hatch"],
	Tiles.CORESTONE: [Color("6a4618"), Color("d8a040"), 0.2, "gold"],
	Tiles.CORE_SHELL: [Color("1e1814"), Color("4a3a2c"), 0.3, "gold"],
}

## Make sure the atlases of a band's body and gate tiles exist.
static func register_band(tex: TerrainTex, b: Dictionary) -> void:
	for t: int in [int(b["body"]), int(b["gate_tile"])]:
		register(tex, t)

static func register(tex: TerrainTex, t: int) -> void:
	if tex == null or tex.atlas.has(t) or not LOOK.has(t):
		return
	var l: Array = LOOK[t]
	var img: Image = tex._gen_rock(l[0], l[1], l[2])
	_detail(img, str(l[3]), l[0], l[1], t)
	tex.atlas[t] = img

static func _detail(img: Image, kind: String, dark: Color, light: Color, seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + seed_val
	var n := img.get_width()
	match kind:
		"shards":   # bright crystal blades
			for i in 14:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var dir := Vector2.from_angle(rng.randf_range(-1.9, -1.2))
				var ln := rng.randf_range(4.0, 9.0)
				for s in int(ln * 2.0):
					var q := p + dir * s * 0.5
					_px(img, q.x, q.y, light.lightened(0.5), 0.9)
					_px(img, q.x + 1, q.y, light.lightened(0.2), 0.6)
				_px(img, p.x + dir.x * ln, p.y + dir.y * ln, Color(1, 1, 1), 1.0)
		"pores":
			for i in 80:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				_px(img, p.x, p.y, dark.darkened(0.6), 0.9)
				if rng.randf() < 0.5:
					_px(img, p.x + 1, p.y, dark.darkened(0.4), 0.7)
		"fossils":  # little ammonite spirals and bone flecks
			for i in 7:
				var c := Vector2(rng.randf() * n, rng.randf() * n)
				var r := rng.randf_range(2.5, 5.0)
				for s in 40:
					var a := s * 0.45
					var rr := r * (1.0 - s / 48.0)
					_px(img, c.x + cos(a) * rr, c.y + sin(a) * rr, Color("efe4c6"), 0.85)
			for i in 14:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var d := Vector2.from_angle(rng.randf() * TAU)
				for s in 6:
					_px(img, p.x + d.x * s, p.y + d.y * s, Color("e8dcc0"), 0.8)
				_px(img, p.x - d.y, p.y + d.x, Color("e8dcc0"), 0.8)
				_px(img, p.x + d.x * 5 + d.y, p.y + d.y * 5 - d.x, Color("e8dcc0"), 0.8)
		"layers":   # thin sedimentary bands with a few shells
			for y in n:
				if (y % 6) == 0 or (y % 11) == 0:
					for x in n:
						_px(img, x, y + int(sin(x * 0.13) * 1.5), light.lightened(0.15), 0.35)
			for i in 10:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				_px(img, p.x, p.y, Color("d8e8e0"), 0.8)
				_px(img, p.x + 1, p.y, Color("b8d0c8"), 0.7)
		"cubes":    # salt cubes
			for i in 30:
				var p := Vector2i(rng.randi() % n, rng.randi() % n)
				var s := rng.randi_range(2, 4)
				for yy in s:
					for xx in s:
						_px(img, p.x + xx, p.y + yy, Color("fff4f2") if xx == 0 or yy == 0 else light, 0.85)
		"needles":
			for i in 40:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var d := Vector2.from_angle(rng.randf_range(-0.6, 0.6) - PI * 0.5)
				for s in 7:
					_px(img, p.x + d.x * s, p.y + d.y * s, Color("fffaf0"), 0.7)
		"grains":
			for i in 160:
				_px(img, rng.randf() * n, rng.randf() * n, Color("a8c048") if rng.randf() < 0.6 else Color("2a3010"), 0.5)
		"veins":
			for i in 5:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var a := rng.randf() * TAU
				for s in 60:
					p += Vector2.from_angle(a)
					a += rng.randf_range(-0.4, 0.4)
					_px(img, p.x, p.y, Color("a8d0a0"), 0.6)
		"magma":
			for i in 2:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var a := rng.randf() * TAU
				for s in 50:
					p += Vector2.from_angle(a)
					a += rng.randf_range(-0.6, 0.6)
					_px(img, p.x, p.y, Color("ff7a20"), 0.6)
					_px(img, p.x, p.y + 1, Color("a02a08"), 0.35)
		"stars":
			for i in 70:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var b := rng.randf()
				_px(img, p.x, p.y, Color(0.85, 0.9, 1.0), 0.5 + b * 0.5)
				if b > 0.8:
					for d: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
						_px(img, p.x + d.x, p.y + d.y, Color(0.7, 0.8, 1.0), 0.6)
		"garnets":
			for i in 40:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				_px(img, p.x, p.y, Color("b02a3a"), 0.9)
				_px(img, p.x + 1, p.y, Color("e05060"), 0.7)
		"drips":
			for i in 16:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				for s in rng.randi_range(4, 10):
					_px(img, p.x, p.y + s, Color("2a1a14"), 0.8)
				_px(img, p.x, p.y, Color("e8a060"), 0.7)
		"metal":
			for i in 50:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				_px(img, p.x, p.y, Color("b0a0a8"), 0.5)
		"hatch":    # crossing lamellae of meteoric iron
			for y in n:
				for x in n:
					if (x + y) % 9 == 0 or (x - y + n * 4) % 13 == 0:
						_px(img, x, y, light.lightened(0.25), 0.3)
		"gold":
			for i in 7:
				var p := Vector2(rng.randf() * n, rng.randf() * n)
				var a := rng.randf() * TAU
				for s in 40:
					p += Vector2.from_angle(a)
					a += rng.randf_range(-0.5, 0.5)
					_px(img, p.x, p.y, Color("ffd060"), 0.85)
			for i in 60:
				_px(img, rng.randf() * n, rng.randf() * n, Color("fff0b0"), 0.8)

## Blend one texel (wrapping, so the atlas stays seamless).
static func _px(img: Image, x: float, y: float, col: Color, a: float) -> void:
	var n := img.get_width()
	var xi := posmod(int(x), n)
	var yi := posmod(int(y), n)
	var o := img.get_pixel(xi, yi)
	var c := o.lerp(col, a)
	c.a = o.a
	img.set_pixel(xi, yi, c)
