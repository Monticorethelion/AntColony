class_name EconUpgrades
## Upgrade catalogue: costs, effects, texts. Stateless; levels live in Game.upgrades.
##
## Cost tuning (see report): Mandibles I needs only topsoil spoil (dirt + clay) so a starting colony
## affords it in ~1.5 minutes of hauling; Bigger Loads I is a little cheaper and Strong Jaws I a little
## dearer, so the first purchase is a real choice (faster hauling now vs. the rock band sooner). Later tiers need materials that only the previous tier can dig
## (stone/iron/fiber need tier 1, amber needs tier 2), which is what makes each upgrade "open" the next.

const IDS: Array[String] = ["mandibles", "jaws", "loads", "brood"]

const DEFS := {
	"mandibles": {
		"name": "Mandibles", "max": 5,
		"desc": ["Bite through roots, rock & iron", "Smash amber seams & nodules", "Grind through the gneiss wall",
			"Crack the basalt sill", "Shatter the obsidian crust"],
		# IV and V are paid in what the band above their gate is rich in (Amberdeep amber; grotto
		# fungus & fiber), so each new biome is mined for the key to the next
		# I: 10 dirt + 4 clay - about 40 s of hand drilling with the haulers bringing the spoil in
		"cost": [{"dirt": 10, "clay": 4}, {"iron": 14, "stone": 30, "fiber": 6}, {"amber": 10, "iron": 24, "stone": 40},
			{"amber": 45, "iron": 30, "stone": 20}, {"fungus": 36, "fiber": 20, "amber": 24}],
	},
	"jaws": {
		"name": "Strong Jaws", "max": 4,
		"desc": ["Dig 50% faster", "Dig twice as fast", "Dig 2.5x as fast", "Dig 3x as fast"],
		"cost": [{"dirt": 20, "clay": 8}, {"stone": 25, "iron": 8}, {"iron": 20, "amber": 6}, {"amber": 20, "stone": 40}],
	},
	"loads": {
		"name": "Bigger Loads", "max": 4,
		"desc": ["Haulers carry 2 loads", "Haulers carry 3 loads", "Haulers carry 4 loads", "Haulers carry 5 loads"],
		"cost": [{"dirt": 10, "clay": 3}, {"dirt": 26, "clay": 9}, {"fiber": 12, "iron": 10}, {"fungus": 14, "fiber": 16}],
	},
	"brood": {
		"name": "Brood Chamber", "max": 8,
		"desc": ["Hatch 3 new workers"],
		"cost": [],
	},
}

const BROOD_COUNT := 3

## Tile tier -> "Mandibles II" etc.
static func tier_name(tier: int) -> String:
	return "Mandibles " + EconDraw.roman(tier)

static func title(id: String) -> String:
	return DEFS[id].name

static func max_level(id: String) -> int:
	return DEFS[id].max

static func is_maxed(id: String) -> bool:
	return Game.level(id) >= max_level(id)

## Cost of buying level `lvl` (1-based).
static func cost(id: String, lvl: int) -> Dictionary:
	if id == "brood":
		var n := lvl - 1
		var c := {"sugar": 6 + 4 * n, "dirt": 10 + 6 * n}
		if n >= 2:
			c["fungus"] = 3 * n
		return c
	var arr: Array = DEFS[id].cost
	return arr[clampi(lvl - 1, 0, arr.size() - 1)]

static func next_cost(id: String) -> Dictionary:
	return cost(id, Game.level(id) + 1)

static func desc(id: String, lvl: int) -> String:
	var arr: Array = DEFS[id].desc
	return arr[clampi(lvl - 1, 0, arr.size() - 1)]

static func can_buy(id: String) -> bool:
	return not is_maxed(id) and Game.can_afford(next_cost(id))

static func affordable_count() -> int:
	var n := 0
	for id in IDS:
		if can_buy(id):
			n += 1
	return n

## Pay and apply. Effects are applied BEFORE Game.set_upgrade so upgrade_bought listeners see new stats.
static func buy(id: String) -> bool:
	if is_maxed(id):
		return false
	var lvl := Game.level(id) + 1
	if not Game.spend(cost(id, lvl)):
		return false
	match id:
		"mandibles":
			Game.dig_tier = maxi(Game.dig_tier, lvl)
		"jaws":
			Game.dig_power = 1.0 + 0.5 * lvl
		"loads":
			Game.carry_capacity = 1 + lvl
	Game.set_upgrade(id, lvl)
	if id == "brood":
		Game.emit_event("spawn_ants", {"count": BROOD_COUNT})
	return true

## Missing amounts for a cost: res -> how many more are needed.
static func missing(c: Dictionary) -> Dictionary:
	var out := {}
	for k in c:
		var m: int = c[k] - Game.get_res(k)
		if m > 0:
			out[k] = m
	return out
