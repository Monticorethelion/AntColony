class_name WorldGen
extends RefCounted
## Baseline terrain generator: sky, topsoil, clay band, rock, granite, with ore veins and roots.
## Deterministic for a given seed.

static func generate(w: int = 60, h: int = 220, surface: int = 12, seed_val: int = 1337) -> WorldData:
	var wd := WorldData.new(w, h, surface)
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.frequency = 0.08
	var ore := FastNoiseLite.new()
	ore.seed = seed_val + 7
	ore.frequency = 0.18
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for y in h:
		for x in w:
			var c := Vector2i(x, y)
			var t := Tiles.AIR
			var n := noise.get_noise_2d(x, y)
			var depth := y - surface
			if x == 0 or x == w - 1 or y == h - 1:
				t = Tiles.BEDROCK
			elif depth < 0:
				t = Tiles.AIR
			elif depth < 25:
				t = Tiles.CLAY if n > 0.35 else Tiles.SOIL
				if depth < 8 and rng.randf() < 0.03:
					t = Tiles.ROOT
			elif depth < 70:
				t = Tiles.ROCK if n > 0.25 else (Tiles.CLAY if n > -0.1 else Tiles.SOIL)
			elif depth < 140:
				t = Tiles.ROCK if n > -0.2 else Tiles.CLAY
			else:
				t = Tiles.GRANITE if n > -0.3 else Tiles.ROCK
			if t != Tiles.AIR and t != Tiles.BEDROCK:
				var o := ore.get_noise_2d(x, y)
				if o > 0.55:
					if depth < 40:
						t = Tiles.ORE_SUGAR
					elif depth < 110:
						t = Tiles.ORE_IRON
					else:
						t = Tiles.ORE_AMBER
			wd.tiles[wd.idx(c)] = t
	# starter nest chamber just under the surface, centre
	var cx := w / 2
	for y in range(surface, surface + 3):
		for x in range(cx - 3, cx + 4):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	return wd
