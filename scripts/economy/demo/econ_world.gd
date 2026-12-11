class_name EconDemoWorld
## DEMO ONLY: hand-shaped world for the economy showcase, built on top of WorldGen.
##  - nest hall + stockpile galleries just under the surface (carved by EconStorage)
##  - a shaft the colony already dug down to a work chamber
##  - a continuous rock band (tier 1) right across the world under the chamber, with iron in it
##  - a hidden cavity with sugar and iron under the band: the place Mandibles I opens up
## Everything above the band is tier-0 earth so the only obstacle on screen is the band itself.

const NEST := Vector2i(30, 13)
const SHAFT_X := 30
const CHAMBER := Rect2i(25, 29, 12, 3)   ## rows 29..31, floor = band top
const BAND_TOP := 32
const BAND_ROWS := 3                      ## rows 32..34 under the chamber
const CAVITY_C := Vector2(30.5, 37.0)

static func build() -> WorldData:
	var wd := WorldGen.generate()
	var s := wd.surface_y
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.09
	for y in range(s, 56):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			var n := noise.get_noise_2d(x, y)
			# gently wavy band: straight under the chamber, undulating further out
			var far := clampf((absf(x - 30.5) - 7.0) / 6.0, 0.0, 1.0)
			var top := BAND_TOP + roundi(sin(x * 0.42) * 1.2 * far)
			var bot := top + BAND_ROWS - 1 + roundi((0.5 + 0.5 * sin(x * 0.27 + 1.3)) * far)
			if y >= top and y <= bot:
				t = Tiles.ROCK
			elif Tiles.tier(t) > 0 or t == Tiles.ORE_SUGAR:
				# keep the earth around the band soft: only the band (and a few iron pockets) is locked
				t = Tiles.CLAY if n > 0.2 else Tiles.SOIL
			wd.tiles[wd.idx(c)] = t
	# iron in the band, two in the chamber's columns so the first breakthrough also yields iron
	for c in [Vector2i(29, 33), Vector2i(32, 34), Vector2i(14, 33), Vector2i(15, 33), Vector2i(46, 34), Vector2i(21, 34)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	# a few iron pockets deeper down (also locked) and some sugar above the band
	for c in [Vector2i(12, 44), Vector2i(13, 44), Vector2i(13, 45), Vector2i(47, 43), Vector2i(48, 43), Vector2i(48, 44)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	for c in [Vector2i(22, 22), Vector2i(23, 22), Vector2i(38, 25), Vector2i(39, 25), Vector2i(39, 26)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR
	# hidden cavity under the band with sugar crystals and iron in its walls
	for y in range(BAND_TOP + BAND_ROWS, BAND_TOP + BAND_ROWS + 5):
		for x in range(22, 40):
			var d := Vector2((x - CAVITY_C.x) / 6.5, (y - CAVITY_C.y) / 2.4).length()
			var c := Vector2i(x, y)
			if d < 1.0:
				wd.tiles[wd.idx(c)] = Tiles.AIR
			elif d < 1.35 and (x + y) % 3 == 0:
				wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR if x < 31 else Tiles.ORE_IRON
	# WorldGen's starter chamber is open to the sky: close it to a two-tile entrance
	for x in range(NEST.x - 3, NEST.x + 4):
		wd.tiles[wd.idx(Vector2i(x, s))] = Tiles.SOIL
	# entrance, shaft, work chamber
	for x in [SHAFT_X, SHAFT_X + 1]:
		wd.tiles[wd.idx(Vector2i(x, s))] = Tiles.AIR
		for y in range(NEST.y + 3, CHAMBER.position.y):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	for y in range(CHAMBER.position.y, CHAMBER.end.y):
		for x in range(CHAMBER.position.x, CHAMBER.end.x):
			# rounded chamber corners
			if (y == CHAMBER.position.y) and (x == CHAMBER.position.x or x == CHAMBER.end.x - 1):
				continue
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	return wd
