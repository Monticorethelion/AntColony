class_name EconDemoWorld
## DEMO ONLY: hand-shaped world for the economy showcase, built on top of WorldGen.
##  - nest hall + stockpile galleries just under the surface (carved by EconStorage)
##  - a shaft the colony already dug down to a work chamber
##  - a continuous rock band (tier 1) right across the world under the chamber, with iron in it
##  - beyond it, sealed off until Mandibles I: a new layer of ochre clay laced with iron seams, stone
##    lenses and root snarls (all tier 1 - what Mandibles II costs), a sugar pocket, a small hollow right
##    under the work chamber, and amber nodules that need Mandibles II
##  - a granite shelf (tier 3) under that layer, so the ground further down stays sealed
## Everything above the band is tier-0 earth so the only obstacle on screen is the band itself.

const NEST := Vector2i(30, 13)
const SHAFT_X := 30
const CHAMBER := Rect2i(25, 29, 12, 3)   ## rows 29..31, floor = band top
const BAND_TOP := 32
const BAND_ROWS := 3                      ## rows 32..34 under the chamber
const HOLLOW_C := Vector2(30.5, 36.0)
const SHELF_TOP := 57

static func build() -> WorldData:
	var wd := WorldGen.generate()
	var s := wd.surface_y
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.09
	for y in range(s, SHELF_TOP + 4):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			var n := noise.get_noise_2d(x, y)
			# gently wavy band: straight under the chamber, undulating further out
			var far := clampf((absf(x - 30.5) - 7.0) / 6.0, 0.0, 1.0)
			var top := BAND_TOP + roundi(sin(x * 0.42) * 1.2 * far)
			var bot := top + BAND_ROWS - 1 + roundi((0.5 + 0.5 * sin(x * 0.27 + 1.3)) * far)
			var shelf := SHELF_TOP + roundi(sin(x * 0.31 + 0.6) * 1.2)
			if y >= top and y <= bot:
				t = Tiles.ROCK
			elif y > bot and y >= shelf and y <= shelf + 2:
				t = Tiles.GRANITE
			elif y > bot and y < shelf:
				# the new layer: ochre loam with a few clay streaks
				t = Tiles.CLAY if n > 0.38 else Tiles.SOIL
			elif y < top:
				# keep the earth above the band soft: only the band is locked
				t = Tiles.CLAY if n > 0.2 else Tiles.SOIL
			else:
				continue
			wd.tiles[wd.idx(c)] = t
	# iron in the band, two in the chamber's columns so the first breakthrough also yields iron
	for c in [Vector2i(29, 33), Vector2i(32, 34), Vector2i(26, 33), Vector2i(34, 32), Vector2i(35, 33), Vector2i(14, 33), Vector2i(15, 33), Vector2i(46, 34), Vector2i(21, 34)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_IRON
	# clay lenses along the tunnelers' first galleries, so the steady income is dirt AND clay
	# (small lenses every few tiles: a tunneler alternates between the two)
	for row in [21.5, 25.5, 30.5]:
		for k in range(0, 5):
			_blob(wd, Vector2(26.5 - k * 6.0, row + (k % 2) * 0.5), 1.2, 1.0, Tiles.CLAY)
	for row in [20.5, 24.5, 30.5]:
		for k in range(0, 5):
			_blob(wd, Vector2(35.5 + k * 6.0, row + (k % 2) * 0.5), 1.2, 1.0, Tiles.CLAY)
	# a little sugar above the band
	for c in [Vector2i(22, 22), Vector2i(23, 22), Vector2i(38, 25), Vector2i(39, 25), Vector2i(39, 26)]:
		wd.tiles[wd.idx(c)] = Tiles.ORE_SUGAR
	_dress_new_layer(wd)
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

static func _put(wd: WorldData, c: Vector2i, t: int) -> void:
	if c.x > 0 and c.x < wd.width - 1 and wd.get_tile(c) in [Tiles.CLAY, Tiles.SOIL]:
		wd.tiles[wd.idx(c)] = t

static func _blob(wd: WorldData, ctr: Vector2, rx: float, ry: float, t: int) -> void:
	for y in range(floori(ctr.y - ry - 1), ceili(ctr.y + ry + 1)):
		for x in range(floori(ctr.x - rx - 1), ceili(ctr.x + rx + 1)):
			if Vector2((x - ctr.x) / rx, (y - ctr.y) / ry).length() <= 1.0:
				_put(wd, Vector2i(x, y), t)

static func _seam(wd: WorldData, a: Vector2, b: Vector2, t: int) -> void:
	var n := ceili(a.distance_to(b) * 2.0)
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		_put(wd, Vector2i(roundi(p.x), roundi(p.y)), t)
		_put(wd, Vector2i(roundi(p.x) + 1, roundi(p.y)), t)

static func _root(wd: WorldData, x: int, y0: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		var wx := x + roundi(sin(y * 0.9 + x) * 0.9)
		_put(wd, Vector2i(wx, y), Tiles.ROOT)
		if y == y1 - 2:
			_put(wd, Vector2i(wx + 1, y + 1), Tiles.ROOT)
			_put(wd, Vector2i(wx - 1, y + 1), Tiles.ROOT)

static func _dress_new_layer(wd: WorldData) -> void:
	# iron seams running down through the clay
	_seam(wd, Vector2(19, 38), Vector2(12, 47), Tiles.ORE_IRON)
	_seam(wd, Vector2(41, 39), Vector2(48, 47), Tiles.ORE_IRON)
	_blob(wd, Vector2(31, 44.5), 2.2, 1.3, Tiles.ORE_IRON)
	# stone lenses
	_blob(wd, Vector2(24, 42), 3.2, 1.2, Tiles.ROCK)
	_blob(wd, Vector2(37.5, 47.5), 3.4, 1.2, Tiles.ROCK)
	_blob(wd, Vector2(7, 50), 3.0, 1.1, Tiles.ROCK)
	_blob(wd, Vector2(53, 49), 3.0, 1.1, Tiles.ROCK)
	# roots that pushed through the band from the surface plants
	_root(wd, 22, 35, 40)
	_root(wd, 38, 35, 41)
	_root(wd, 11, 36, 41)
	_root(wd, 50, 35, 40)
	# sugar pocket
	_blob(wd, Vector2(26, 50), 1.6, 1.1, Tiles.ORE_SUGAR)
	# amber nodules - visible once the layer opens, but they need Mandibles II
	_blob(wd, Vector2(33.5, 51.5), 1.3, 1.0, Tiles.ORE_AMBER)
	_blob(wd, Vector2(16, 52), 1.3, 1.0, Tiles.ORE_AMBER)
	_blob(wd, Vector2(47.5, 52.5), 1.3, 1.0, Tiles.ORE_AMBER)
	# a small natural hollow right under the work chamber: the diggers drop into it
	for y in range(34, 39):
		for x in range(25, 37):
			var d := Vector2((x - HOLLOW_C.x) / 5.0, (y - HOLLOW_C.y) / 1.9).length()
			if d < 1.0 and y > BAND_TOP + BAND_ROWS - 1:
				wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
