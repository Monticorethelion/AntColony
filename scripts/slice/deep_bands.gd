class_name SliceDeepBands
## The deep world's band table: ten more biomes below the Cinder Mantle, each behind its own Mandibles
## gate (VI .. XV), down to the Heart of the Earth at the very bottom (~600 m). Pure data + lookups;
## SliceDeepGen writes the rows, SliceDeep wires them into the game.
##
## Per band:  gate row (two full-width rows of the gate tile, tier = the band's tier), body / knot
## tiles, ores [tile, weight], specialty resources (pay double inside the band), strata look (tint,
## gauge colour, shader style 0..3, shader look), glow look (SliceDeepGlow), caverns, lakes, vaults.
## Every Mandibles tier is paid mostly in what the band right above its gate yields.

const CORE_BOTTOM := 6000            ## the world's final height (rows): the bottom row is bedrock
const FIRST_ROW := 478               ## the deep generator owns rows from here (the old bottom rim)
const HEART_C := Vector2(36.0, 5905.0)
const HEART_R := Vector2(17.0, 8.0)

const BANDS := [
	{"tier": 6, "gate": 480, "name": "Glasswing Geodes", "short": "the Geodes", "gate_name": "pumice shelf",
		"gate_tile": Tiles.PUMICE, "body": Tiles.GEODE_ROCK, "knot": Tiles.GRANITE,
		"ores": [[Tiles.ORE_AMBER, 5], [Tiles.ORE_IRON, 2], [Tiles.ORE_SUGAR, 1]], "spec": ["amber", "stone"],
		"tint": Color(0.5, 0.48, 0.66), "gauge": Color("8a7ad0"), "style": 2, "look": "", "glow": "crystal",
		"caves": 0.62, "lakes": 1, "line": "Crystal geodes the size of halls: amber and stone pay double"},
	{"tier": 7, "gate": 1000, "name": "Bonebed Strata", "short": "the Bonebeds", "gate_name": "quartz lattice",
		"gate_tile": Tiles.QUARTZ, "body": Tiles.BONESTONE, "knot": Tiles.ROCK,
		"ores": [[Tiles.ORE_SUGAR, 4], [Tiles.ORE_IRON, 2], [Tiles.ROOT, 1]], "spec": ["stone", "sugar"],
		"tint": Color(0.64, 0.58, 0.46), "gauge": Color("cdb98a"), "style": 1, "look": "", "glow": "fossil",
		"caves": 0.66, "lakes": 1, "line": "Giant fossils in the rock: stone and fossil honey pay double"},
	{"tier": 8, "gate": 1540, "name": "Abyssal Aquifer", "short": "the Aquifer", "gate_name": "shale lid",
		"gate_tile": Tiles.SHALE, "body": Tiles.SEABED, "knot": Tiles.CLAY,
		"ores": [[Tiles.FUNGUS, 4], [Tiles.ORE_SUGAR, 1], [Tiles.ORE_IRON, 1]], "spec": ["clay", "fungus"],
		"tint": Color(0.34, 0.48, 0.56), "gauge": Color("2f7f9a"), "style": 1, "look": "", "glow": "aquifer",
		"caves": 0.6, "lakes": 6, "line": "An underground sea: clay and brine moss pay double"},
	{"tier": 9, "gate": 2100, "name": "Halite Cathedrals", "short": "the Cathedrals", "gate_name": "gypsum floor",
		"gate_tile": Tiles.GYPSUM, "body": Tiles.HALITE, "knot": Tiles.ROCK,
		"ores": [[Tiles.ROOT, 3], [Tiles.ORE_SUGAR, 3], [Tiles.ORE_AMBER, 1]], "spec": ["fiber", "sugar"],
		"tint": Color(0.66, 0.56, 0.58), "gauge": Color("d8a8b0"), "style": 2, "look": "", "glow": "salt",
		"caves": 0.58, "lakes": 1, "line": "Salt halls and petrified roots: fiber and sugar pay double"},
	{"tier": 10, "gate": 2680, "name": "Olivine Mantle", "short": "the Olivine", "gate_name": "serpentine seal",
		"gate_tile": Tiles.SERPENTINE, "body": Tiles.OLIVINE, "knot": Tiles.BASALT,
		"ores": [[Tiles.ORE_IRON, 4], [Tiles.ORE_AMBER, 3]], "spec": ["iron", "amber"],
		"tint": Color(0.44, 0.54, 0.36), "gauge": Color("6f9a3a"), "style": 0, "look": "spore", "glow": "olivine",
		"caves": 0.66, "lakes": 0, "line": "Green mantle rock: iron and peridot amber pay double"},
	{"tier": 11, "gate": 3280, "name": "Furnace Seas", "short": "the Furnace", "gate_name": "peridot crust",
		"gate_tile": Tiles.PERIDOT, "body": Tiles.FURNACE, "knot": Tiles.OBSIDIAN,
		"ores": [[Tiles.ORE_IRON, 3], [Tiles.ORE_AMBER, 2]], "spec": ["stone", "iron"],
		"tint": Color(0.6, 0.34, 0.3), "gauge": Color("e0602a"), "style": 3, "look": "lava", "glow": "lava",
		"caves": 0.6, "lakes": 0, "line": "Magma seas light the rock: stone and iron pay double"},
	{"tier": 12, "gate": 3900, "name": "Starstone Deeps", "short": "the Starstone", "gate_name": "eclogite wall",
		"gate_tile": Tiles.ECLOGITE, "body": Tiles.STARSTONE, "knot": Tiles.GRANITE,
		"ores": [[Tiles.ORE_AMBER, 4], [Tiles.ORE_SUGAR, 3]], "spec": ["amber", "sugar"],
		"tint": Color(0.36, 0.4, 0.6), "gauge": Color("4a5ab8"), "style": 2, "look": "", "glow": "star",
		"caves": 0.62, "lakes": 0, "line": "Pressure diamonds glitter like stars: amber and sugar pay double"},
	{"tier": 13, "gate": 4540, "name": "Ironfall Reaches", "short": "the Ironfall", "gate_name": "hematite band",
		"gate_tile": Tiles.HEMATITE, "body": Tiles.IRONFALL, "knot": Tiles.BASALT,
		"ores": [[Tiles.ORE_IRON, 6], [Tiles.ORE_AMBER, 1]], "spec": ["iron", "stone"],
		"tint": Color(0.6, 0.4, 0.34), "gauge": Color("b0583a"), "style": 3, "look": "lava", "glow": "iron",
		"caves": 0.64, "lakes": 0, "line": "Molten iron drips through the rock: iron and stone pay double"},
	{"tier": 14, "gate": 5200, "name": "Lodestone Shell", "short": "the Lodestone", "gate_name": "kamacite plate",
		"gate_tile": Tiles.KAMACITE, "body": Tiles.LODESTONE, "knot": Tiles.OBSIDIAN,
		"ores": [[Tiles.ORE_IRON, 4], [Tiles.ORE_AMBER, 3], [Tiles.FUNGUS, 1]], "spec": ["iron", "amber"],
		"tint": Color(0.46, 0.48, 0.54), "gauge": Color("8a94a8"), "style": 2, "look": "", "glow": "lode",
		"caves": 0.66, "lakes": 0, "line": "The core's iron shell hums: iron and amber pay double"},
	{"tier": 15, "gate": 5800, "name": "Heart of the Earth", "short": "the Heart", "gate_name": "core shell",
		"gate_tile": Tiles.CORE_SHELL, "body": Tiles.CORESTONE, "knot": Tiles.KAMACITE,
		"ores": [[Tiles.ORE_AMBER, 3], [Tiles.ORE_IRON, 3], [Tiles.ORE_SUGAR, 2]], "spec": ["amber", "iron"],
		"tint": Color(0.7, 0.56, 0.34), "gauge": Color("ffb040"), "style": 3, "look": "amber", "glow": "core",
		"caves": 0.7, "lakes": 0, "line": "The centre of the world: everything glows gold"},
]

## Index of the deep band containing a row (its gate rows count as the band above: -1 for rows above
## the first deep gate).
static func index_at(row: int) -> int:
	var k := -1
	for i in BANDS.size():
		if row >= int(BANDS[i]["gate"]) + 2:
			k = i
	return k

static func band(i: int) -> Dictionary:
	return BANDS[clampi(i, 0, BANDS.size() - 1)]

## Last row of band i (the row above the next gate, or the world's last open row).
static func last_row(i: int) -> int:
	return int(BANDS[i + 1]["gate"]) - 1 if i + 1 < BANDS.size() else CORE_BOTTOM - 2

static func by_tier(tier: int) -> Dictionary:
	for b: Dictionary in BANDS:
		if int(b["tier"]) == tier:
			return b
	return {}

static func max_tier() -> int:
	return int(BANDS[BANDS.size() - 1]["tier"])

## Strata rows for the depth HUD / terrain shader, appended after SliceWorld.BANDS.
static func strata_rows(surface: int) -> Array:
	var out := []
	for b: Dictionary in BANDS:
		out.append([int(b["gate"]) - surface, b["name"], b["tint"], b["gauge"], b["style"], b["look"]])
	return out

## Resources a band pays double for (its specialty).
static func spec_of_row(row: int) -> Array:
	var i := index_at(row)
	return [] if i < 0 else BANDS[i]["spec"]

## Mandibles `tier` (6..15): paid ENTIRELY in what the band right above its gate yields, so a player
## biting straight down never has to climb back for a resource (an earlier table carried one band's
## riches two bands down, and a colony that had spent them stalled at the gate):
##   VI    the Cinder Mantle (iron, stone double) + amber carried down
##   VII+  the band above's two specialties + one more thing it yields (yield_extra)
static func mandibles_cost(tier: int) -> Dictionary:
	var j := tier - 6
	if tier == 6:
		return {"iron": 40, "stone": 50, "amber": 16}
	var r := pay_res(by_tier(tier - 1))
	var c := {}
	c[r[0]] = 36 + 6 * j
	c[r[1]] = int(c.get(r[1], 0)) + 30 + 4 * j
	c[r[2]] = int(c.get(r[2], 0)) + 12 + 3 * j
	return c

## The three resources a band's prices are paid in: its specialties that it yields along the shaft
## line first, then the other things it yields there, then (only if the band yields too few) a
## specialty found off the line; a band yielding just two things pays its first one twice over.
static func pay_res(b: Dictionary) -> Array:
	var y := yields(b)
	var out := []
	for r: String in b["spec"]:
		if y.has(r) and not out.has(r):
			out.append(r)
	for r: String in y:
		if out.size() < 3 and not out.has(r):
			out.append(r)
	for r: String in b["spec"]:
		if out.size() < 2 and not out.has(r):
			out.append(r)
	while out.size() < 3:
		out.append(out[0])
	return out

## Resources a band yields ALONG THE SHAFT LINE (SliceDeepGen keeps knots and stray ores off it): its
## body rock's drop, then the two ores of its specialty beds that cross the shaft every ~70 rows.
static func yields(b: Dictionary) -> Array:
	var out := []
	var tiles := [int(b["body"])]
	var ores: Array = b["ores"]
	for k in mini(2, ores.size()):
		tiles.append(int(ores[k][0]))
	for t: int in tiles:
		if Tiles.DROP.has(t) and not out.has(str(Tiles.DROP[t][0])):
			out.append(str(Tiles.DROP[t][0]))
	return out

## A third thing band b yields on the shaft line that is not one of its specialties, or (nothing else
## there) its first specialty again: a player biting straight down can always pay.
static func yield_extra(b: Dictionary) -> String:
	for r: String in yields(b):
		if not (b["spec"] as Array).has(r):
			return r
	return str(b["spec"][0])

## Lanterns tier for a deep band (lights it): paid in that band's own specialties.
static func lantern_cost(tier: int) -> Dictionary:
	var s := pay_res(by_tier(tier))   # (what the band yields on the shaft line)
	var j := tier - 6
	var c := {}
	c[s[0]] = 30 + 5 * j
	c[s[1]] = int(c.get(s[1], 0)) + 24 + 4 * j
	return c

## Strong Jaws / Bigger Loads tier sold once Mandibles `tier` is owned: paid in that band's specialties
## (or, pay_tier, a deeper band's: see catch_up_cost).
static func jaws_cost(tier: int, loads := false, pay_tier := -1) -> Dictionary:
	# ~60% of the next Mandibles' price: bought early in a band, they must not starve the gate
	var r := pay_res(by_tier(pay_tier if pay_tier >= tier else tier))
	var j := tier - 6
	var c := {}
	c[r[0]] = (18 if loads else 20) + 4 * j
	c[r[1]] = int(c.get(r[1], 0)) + (14 if loads else 16) + 3 * j
	c[r[2]] = int(c.get(r[2], 0)) + 8 + 2 * j
	return c

## Deep Jaws / Loads tier for band `tier`, priced for a colony now in band `now_tier`: a tier left
## unbought in its own band is paid in the riches of the band the colony is in (no climbing back).
static func catch_up_cost(tier: int, loads: bool, now_tier: int) -> Dictionary:
	return jaws_cost(tier, loads, now_tier)
