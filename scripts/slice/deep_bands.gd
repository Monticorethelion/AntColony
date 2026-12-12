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

## Mandibles `tier` (6..15): paid mostly in what the band right above its gate yields.
##   VI    the Cinder Mantle (iron, stone double) + amber carried down
##   VII+  the band above's two specialties + the band above that's first specialty
static func mandibles_cost(tier: int) -> Dictionary:
	var j := tier - 6
	if tier == 6:
		return {"iron": 40, "stone": 50, "amber": 16}
	var above: Dictionary = by_tier(tier - 1)
	var s: Array = above["spec"]
	var c := {}
	c[s[0]] = 36 + 6 * j
	c[s[1]] = int(c.get(s[1], 0)) + 30 + 6 * j
	var two: Array = by_tier(tier - 2)["spec"] if tier >= 8 else ["iron"]
	var carry: String = two[0] if not c.has(two[0]) else ("amber" if not c.has("amber") else "iron")
	c[carry] = int(c.get(carry, 0)) + 12 + 3 * j
	return c

## Lanterns tier for a deep band (lights it): paid in that band's own specialties.
static func lantern_cost(tier: int) -> Dictionary:
	var s: Array = by_tier(tier)["spec"]
	var j := tier - 6
	var c := {}
	c[s[0]] = 30 + 5 * j
	c[s[1]] = int(c.get(s[1], 0)) + 24 + 4 * j
	return c

## Strong Jaws / Bigger Loads tier sold once Mandibles `tier` is owned: paid in that band's specialties.
static func jaws_cost(tier: int, loads := false) -> Dictionary:
	var s: Array = by_tier(tier)["spec"]
	var j := tier - 6
	var c := {}
	c[s[0]] = (28 if loads else 34) + 6 * j
	c[s[1]] = int(c.get(s[1], 0)) + (22 if loads else 26) + 5 * j
	c["iron" if s[0] != "iron" and s[1] != "iron" else "stone"] = 10 + 3 * j
	return c
