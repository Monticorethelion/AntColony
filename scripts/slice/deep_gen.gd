class_name SliceDeepGen
extends RefCounted
## Writes the deep world's rows (SliceDeepBands) into a WorldData that has just grown by a chunk.
## Everything is decided per cell from noise + the band table, so any chunk can be generated on its own,
## in any order; features (flooded caves, sealed vaults, the Heart) are planned per chunk and stamped
## entirely inside it, so a chunk never reaches back into ground that is already on screen.
##   body rock with knots of the band's harder stone, ore veins by the band's weights, open caverns
##   (never in the main shaft corridor or right under a gate), beds of the band's specialty across the
##   shaft line every ~70 rows (a player biting straight down always meets the next Mandibles' price),
##   two full-width gate rows per band, two sealed vaults per band, lakes (the Aquifer is an inland sea).

const CHUNK := 128
const CORRIDOR := Vector2i(SliceWorld.SHAFT_X - 4, SliceWorld.SHAFT_X + 5)   ## no caves: the shaft line

var sw: SliceWorld
var world: WorldData
var _cave := FastNoiseLite.new()
var _cave2 := FastNoiseLite.new()
var _knot := FastNoiseLite.new()
var _ore := FastNoiseLite.new()
## Lake / vault cells stamped by the last generate() call (the caller fills water, adds pockets).
var new_lakes: Array = []   ## one Array[Vector2i] per flooded cave
var new_pockets: Array[Dictionary] = []

func setup(slice: SliceWorld, wd: WorldData) -> void:
	sw = slice
	world = wd
	_cave.seed = 8101
	_cave.frequency = 0.045
	_cave.fractal_octaves = 3
	_cave2.seed = 8102
	_cave2.frequency = 0.11
	_knot.seed = 8103
	_knot.frequency = 0.09
	_ore.seed = 8104
	_ore.frequency = 0.16
	_ore.fractal_octaves = 2

## The next chunk's rows are worked out ahead of time, a few rows per frame, into a staging buffer
## (begin / step / staged), and only written into the world when it grows (commit).
var stage := PackedByteArray()
var stage_y0 := -1
var stage_y1 := -1
var _stage_y := -1

func begin(y0: int, y1: int) -> void:
	stage = PackedByteArray()
	stage_y0 = y0
	stage_y1 = y1
	_stage_y = y0

## Work out up to `rows` more staged rows. True when the whole chunk is staged.
func step(rows: int) -> bool:
	var W := world.width
	var row := PackedByteArray()
	row.resize(W)
	while _stage_y < stage_y1 and rows > 0:
		var y := _stage_y
		var bi := SliceDeepBands.index_at(y)
		var gate := _gate_at(y)
		for x in W:
			if x == 0 or x == W - 1 or y >= SliceDeepBands.CORE_BOTTOM - 1:
				row[x] = Tiles.BEDROCK
			elif gate >= 0:
				row[x] = int(SliceDeepBands.BANDS[gate]["gate_tile"])
			else:
				row[x] = _cell(x, y, bi)
		stage.append_array(row)
		_stage_y += 1
		rows -= 1
	return staged()

func staged() -> bool:
	return stage_y0 >= 0 and _stage_y >= stage_y1

## Write the staged rows into the world (already grown to stage_y1 rows) and stamp the chunk's
## features (lakes, vaults, the Heart): see new_lakes / new_pockets.
func commit() -> void:
	new_lakes.clear()
	new_pockets.clear()
	var t := world.tiles
	t.resize(stage_y0 * world.width)
	t.append_array(stage)
	world.tiles = t
	_features(stage_y0, stage_y1)
	stage = PackedByteArray()
	stage_y0 = -1

## Fill rows [y0, y1) at once (already allocated in the world).
func generate(y0: int, y1: int) -> void:
	begin(y0, y1)
	step(y1 - y0)
	commit()

## Index of the band whose gate covers row y (2 rows), or -1.
func _gate_at(y: int) -> int:
	for i in SliceDeepBands.BANDS.size():
		var g := int(SliceDeepBands.BANDS[i]["gate"])
		if y == g or y == g + 1:
			return i
	return -1

## Rows right above / under a gate stay solid (a gate seals cleanly), and the first stretch of a band
## under its gate has no open caverns.
func _near_gate(y: int) -> bool:
	for b: Dictionary in SliceDeepBands.BANDS:
		var g := int(b["gate"])
		if y >= g - 2 and y <= g + 13:
			return true
	return false

func _cell(x: int, y: int, bi: int) -> int:
	if bi < 0:
		# the Cinder Mantle's last rows above gate VI: its basalt and rock
		return Tiles.BASALT if _knot.get_noise_2d(x, y) > 0.0 else Tiles.ROCK
	var b: Dictionary = SliceDeepBands.BANDS[bi]
	var top := int(b["gate"]) + 2
	# beds of the band's specialty across the shaft line (every ~70 rows): what the next gate costs
	var bed_k := (y - top) % 70
	if bed_k >= 30 and bed_k <= 32 and absi(x - SliceWorld.SHAFT_X) <= 4 + (y % 3):
		var ores: Array = b["ores"]
		return int(ores[(x + y) % mini(2, ores.size())][0])
	var cave_ok := not _near_gate(y) and (x < CORRIDOR.x or x > CORRIDOR.y) and x > 2 and x < world.width - 3
	if cave_ok:
		var cv := _cave.get_noise_2d(x * 0.8, y * 1.6) + _cave2.get_noise_2d(x, y) * 0.18
		if cv > float(b["caves"]) - 0.25:
			return Tiles.AIR
	var tile := int(b["body"])
	var inner := x >= CORRIDOR.x + 2 and x <= CORRIDOR.y - 2
	# knots of the band's harder stone (old upper-world rock, several times the body's hp): lumps to bore
	# round, but never on the shaft line itself, where they turned the drill's descent into a crawl
	if _knot.get_noise_2d(x, y) > 0.42 and not inner:
		tile = int(b["knot"])
	var ov := _ore.get_noise_2d(x, y)
	if ov > 0.48 and not inner:
		tile = _pick_ore(b["ores"], x, y)
	return tile

func _pick_ore(ores: Array, x: int, y: int) -> int:
	var total := 0
	for o: Array in ores:
		total += int(o[1])
	var h := _hash(x / 3, y / 3) % maxi(total, 1)   # 3x3 blocks share an ore: veins, not confetti
	for o: Array in ores:
		h -= int(o[1])
		if h < 0:
			return int(o[0])
	return int(ores[0][0])

static func _hash(x: int, y: int) -> int:
	var v := (x * 73856093) ^ (y * 19349663)
	v = (v ^ (v >> 13)) * 1274126177
	return absi(v ^ (v >> 16))

# ------------------------------------------------------------------ features

## Lakes and vaults planned for the chunk starting at y0 (each fits inside it with a margin).
func _features(y0: int, y1: int) -> void:
	var ck := (y0 - SliceDeepBands.FIRST_ROW) / CHUNK
	var rng := RandomNumberGenerator.new()
	rng.seed = 90001 + ck * 7919
	var lo := y0 + 14
	var hi := y1 - 14
	if hi <= lo:
		return
	var mid := (lo + hi) / 2
	var bi := SliceDeepBands.index_at(mid)
	if bi < 0 or _near_gate(mid) and _near_gate(lo) and _near_gate(hi):
		return
	var b: Dictionary = SliceDeepBands.BANDS[bi]
	var tier := int(b["tier"])
	# the Heart of the Earth: the last band's great sealed chamber
	var hc := SliceDeepBands.HEART_C
	if hc.y >= lo and hc.y <= hi:
		var before := sw.pockets.size()
		sw._pocket(world, hc, SliceDeepBands.HEART_R.x, SliceDeepBands.HEART_R.y,
			[Tiles.ORE_AMBER, Tiles.ORE_IRON, Tiles.ORE_AMBER, Tiles.ORE_SUGAR], Tiles.CORESTONE,
			"THE HEART OF THE EARTH", 23, true)
		_took(before)
		return
	# two sealed vaults per band: in the chunks holding ~30% and ~70% of its depth
	var top := int(b["gate"]) + 2
	var last := SliceDeepBands.last_row(bi)
	for f in [0.3, 0.7]:
		var r := int(lerpf(top, last, f))
		if r < y0 or r >= y1:
			continue
		var vy := clampi(r, lo + 4, hi - 4)
		if _near_gate(vy):
			continue
		var left := (bi + int(f * 10.0)) % 2 == 0
		var vx := rng.randf_range(10.0, 16.0) if left else rng.randf_range(world.width - 16.0, world.width - 10.0)
		var ores: Array = b["ores"]
		var lining := [ores[0][0], ores[mini(1, ores.size() - 1)][0], ores[0][0]]
		var before2 := sw.pockets.size()
		sw._pocket(world, Vector2(vx, vy), rng.randf_range(4.5, 6.0), rng.randf_range(2.4, 3.2), lining, int(b["body"]),
			_vault_label(b), 200 + tier * 10 + int(f * 10.0))
		_took(before2)
	# lakes: flooded caves with a rind of the band's body (the Aquifer: an inland sea of them)
	var n := int(b["lakes"])
	if n <= 0:
		return
	var per_chunk := clampf(float(n) * CHUNK / float(last - top), 0.0, 3.0)
	var k := int(per_chunk) + (1 if rng.randf() < per_chunk - int(per_chunk) else 0)
	for i in k:
		var ly := rng.randf_range(lo + 4, hi - 4)
		if _near_gate(int(ly)):
			continue
		var big := tier == 8
		var rx := rng.randf_range(7.0, 11.0) if big else rng.randf_range(4.5, 6.0)
		var ry := rng.randf_range(2.6, 3.8) if big else rng.randf_range(2.4, 3.0)
		var side := rng.randf() < 0.5
		var lx := rng.randf_range(rx + 3.0, CORRIDOR.x - rx - 3.0) if side else rng.randf_range(CORRIDOR.y + rx + 3.0, world.width - rx - 3.0)
		if lx < rx + 2.0 or lx > world.width - rx - 2.0:
			continue
		var before3 := sw.lakes.size()
		sw._lake(world, Vector2(lx, ly), rx, ry, Tiles.SHALE if big else int(b["body"]))
		var cells: Array[Vector2i] = []
		for j in range(before3, sw.lakes.size()):
			cells.append(sw.lakes[j])
		if not cells.is_empty():
			new_lakes.append(cells)

func _took(before: int) -> void:
	for j in range(before, sw.pockets.size()):
		new_pockets.append(sw.pockets[j])

static func _vault_label(b: Dictionary) -> String:
	match str(b["glow"]):
		"crystal": return "A sealed crystal geode"
		"fossil": return "A fossil honey vault"
		"aquifer": return "A drowned moss grotto"
		"salt": return "A salt-sealed root vault"
		"olivine": return "A peridot vault"
		"lava": return "A fire-iron vault"
		"star": return "A starstone vault"
		"iron": return "A molten iron vault"
		"lode": return "A lodestone vault"
	return "A sealed vault"
