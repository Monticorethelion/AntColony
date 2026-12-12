class_name Tiles
## Tile catalogue shared by every system. Add new tiles at the END only.

enum {
	AIR,        # open tunnel / sky
	SOIL,       # loose topsoil, quick to dig
	CLAY,       # denser, holds water (seals)
	ROCK,       # needs mandible upgrade
	BEDROCK,    # world border, never diggable
	ROOT,       # tough plant root, needs upgrade
	ORE_SUGAR,  # sugar crystal deposit (food)
	ORE_IRON,   # iron flecks (tech)
	ORE_AMBER,  # amber nodule (evolution)
	GRANITE,    # deep hard layer, needs best upgrade
	BUILT_WALL, # player-built seal
	FUNGUS,     # fungus garden floor (biome resource)
	BASALT,     # deep volcanic sill (main world's gate into the grottoes), needs Mandibles IV
	OBSIDIAN,   # volcanic glass crust over the mantle (main world's fifth gate), needs Mandibles V
	# --- the deep world (SliceDeepBands): one body rock + one gate per band below the Cinder Mantle
	GEODE_ROCK, # Glasswing Geodes body (crystal-shot rock)
	PUMICE,     # gate VI
	BONESTONE,  # Bonebed Strata body (fossil limestone)
	QUARTZ,     # gate VII
	SEABED,     # Abyssal Aquifer body (wet sea mud-rock, drops clay)
	SHALE,      # gate VIII
	HALITE,     # Halite Cathedrals body (rock salt)
	GYPSUM,     # gate IX
	OLIVINE,    # Olivine Mantle body
	SERPENTINE, # gate X
	FURNACE,    # Furnace Seas body (magma-lit slag rock)
	PERIDOT,    # gate XI
	STARSTONE,  # Starstone Deeps body (pressure-diamond rock)
	ECLOGITE,   # gate XII
	IRONFALL,   # Ironfall Reaches body (iron-rich, drops iron)
	HEMATITE,   # gate XIII
	LODESTONE,  # Lodestone Shell body (iron-nickel, drops iron)
	KAMACITE,   # gate XIV
	CORESTONE,  # the Heart of the Earth's golden rock
	CORE_SHELL, # gate XV
}

const TILE_SIZE := 12

## Hit points to dig through. INF = undiggable.
const HP := {
	AIR: 0.0, SOIL: 1.0, CLAY: 2.5, ROCK: 6.0, BEDROCK: INF, ROOT: 4.0,
	ORE_SUGAR: 2.0, ORE_IRON: 4.0, ORE_AMBER: 5.0, GRANITE: 12.0, BUILT_WALL: 3.0, FUNGUS: 1.5,
	BASALT: 14.0, OBSIDIAN: 16.0,
	GEODE_ROCK: 8.0, PUMICE: 18.0, BONESTONE: 9.0, QUARTZ: 20.0, SEABED: 7.0, SHALE: 22.0, HALITE: 10.0,
	GYPSUM: 24.0, OLIVINE: 12.0, SERPENTINE: 26.0, FURNACE: 13.0, PERIDOT: 28.0, STARSTONE: 15.0,
	ECLOGITE: 30.0, IRONFALL: 16.0, HEMATITE: 32.0, LODESTONE: 18.0, KAMACITE: 34.0, CORESTONE: 20.0,
	CORE_SHELL: 36.0,
}

## Minimum dig tier (Game.dig_tier) required.
const TIER := {
	SOIL: 0, CLAY: 0, ORE_SUGAR: 0, FUNGUS: 0, BUILT_WALL: 0,
	ROOT: 1, ORE_IRON: 1, ROCK: 1, ORE_AMBER: 2, GRANITE: 3, BEDROCK: 99,
	BASALT: 4, OBSIDIAN: 5,
	GEODE_ROCK: 5, PUMICE: 6, BONESTONE: 6, QUARTZ: 7, SEABED: 7, SHALE: 8, HALITE: 8, GYPSUM: 9,
	OLIVINE: 9, SERPENTINE: 10, FURNACE: 10, PERIDOT: 11, STARSTONE: 11, ECLOGITE: 12, IRONFALL: 12,
	HEMATITE: 13, LODESTONE: 13, KAMACITE: 14, CORESTONE: 14, CORE_SHELL: 15,
}

## Resource dropped when dug: [resource_id, amount]
const DROP := {
	SOIL: ["dirt", 1], CLAY: ["clay", 1], ROCK: ["stone", 1], ROOT: ["fiber", 1],
	ORE_SUGAR: ["sugar", 3], ORE_IRON: ["iron", 2], ORE_AMBER: ["amber", 1],
	GRANITE: ["stone", 2], FUNGUS: ["fungus", 2],
	BASALT: ["stone", 2], OBSIDIAN: ["stone", 3],
	GEODE_ROCK: ["stone", 1], PUMICE: ["stone", 2], BONESTONE: ["stone", 1], QUARTZ: ["stone", 2],
	SEABED: ["clay", 1], SHALE: ["clay", 2], HALITE: ["stone", 1], GYPSUM: ["stone", 2], OLIVINE: ["stone", 1],
	SERPENTINE: ["stone", 2], FURNACE: ["stone", 1], PERIDOT: ["amber", 1], STARSTONE: ["stone", 1],
	ECLOGITE: ["stone", 3], IRONFALL: ["iron", 1], HEMATITE: ["iron", 2], LODESTONE: ["iron", 1],
	KAMACITE: ["iron", 2], CORESTONE: ["stone", 2], CORE_SHELL: ["iron", 3],
}

const BASE_COLOR := {
	AIR: Color(0, 0, 0, 0), SOIL: Color("6b4a2b"), CLAY: Color("8a5a3c"), ROCK: Color("5d5a57"),
	BEDROCK: Color("222022"), ROOT: Color("7a5b2e"), ORE_SUGAR: Color("e8e2c8"), ORE_IRON: Color("8d4a35"),
	ORE_AMBER: Color("d98c1e"), GRANITE: Color("4a4552"), BUILT_WALL: Color("a07850"), FUNGUS: Color("6f7d4a"),
	BASALT: Color("34302f"), OBSIDIAN: Color("1c1624"),
	GEODE_ROCK: Color("6a6288"), PUMICE: Color("9a948a"), BONESTONE: Color("b8a888"), QUARTZ: Color("d8d4e8"),
	SEABED: Color("2e4a52"), SHALE: Color("2a2c34"), HALITE: Color("d8c4c4"), GYPSUM: Color("e8e0cc"),
	OLIVINE: Color("5e7038"), SERPENTINE: Color("3a5a40"), FURNACE: Color("4a2a22"), PERIDOT: Color("98b838"),
	STARSTONE: Color("262a48"), ECLOGITE: Color("6a3a40"), IRONFALL: Color("6a3424"), HEMATITE: Color("5a1e1a"),
	LODESTONE: Color("4a4e58"), KAMACITE: Color("8a9098"), CORESTONE: Color("a87830"), CORE_SHELL: Color("3a3028"),
}

static func is_solid(t: int) -> bool:
	return t != AIR

static func hp(t: int) -> float:
	return HP.get(t, 1.0)

static func tier(t: int) -> int:
	return TIER.get(t, 0)
