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
	OBSIDIAN,   # volcanic glass crust over the mantle (main world's last gate), needs Mandibles V
}

const TILE_SIZE := 12

## Hit points to dig through. INF = undiggable.
const HP := {
	AIR: 0.0, SOIL: 1.0, CLAY: 2.5, ROCK: 6.0, BEDROCK: INF, ROOT: 4.0,
	ORE_SUGAR: 2.0, ORE_IRON: 4.0, ORE_AMBER: 5.0, GRANITE: 12.0, BUILT_WALL: 3.0, FUNGUS: 1.5,
	BASALT: 14.0, OBSIDIAN: 16.0,
}

## Minimum dig tier (Game.dig_tier) required.
const TIER := {
	SOIL: 0, CLAY: 0, ORE_SUGAR: 0, FUNGUS: 0, BUILT_WALL: 0,
	ROOT: 1, ORE_IRON: 1, ROCK: 1, ORE_AMBER: 2, GRANITE: 3, BEDROCK: 99,
	BASALT: 4, OBSIDIAN: 5,
}

## Resource dropped when dug: [resource_id, amount]
const DROP := {
	SOIL: ["dirt", 1], CLAY: ["clay", 1], ROCK: ["stone", 1], ROOT: ["fiber", 1],
	ORE_SUGAR: ["sugar", 3], ORE_IRON: ["iron", 2], ORE_AMBER: ["amber", 1],
	GRANITE: ["stone", 2], FUNGUS: ["fungus", 2],
	BASALT: ["stone", 2], OBSIDIAN: ["stone", 3],
}

const BASE_COLOR := {
	AIR: Color(0, 0, 0, 0), SOIL: Color("6b4a2b"), CLAY: Color("8a5a3c"), ROCK: Color("5d5a57"),
	BEDROCK: Color("222022"), ROOT: Color("7a5b2e"), ORE_SUGAR: Color("e8e2c8"), ORE_IRON: Color("8d4a35"),
	ORE_AMBER: Color("d98c1e"), GRANITE: Color("4a4552"), BUILT_WALL: Color("a07850"), FUNGUS: Color("6f7d4a"),
	BASALT: Color("34302f"), OBSIDIAN: Color("1c1624"),
}

static func is_solid(t: int) -> bool:
	return t != AIR

static func hp(t: int) -> float:
	return HP.get(t, 1.0)

static func tier(t: int) -> int:
	return TIER.get(t, 0)
