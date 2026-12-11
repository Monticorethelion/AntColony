class_name EconUpgrades
## Upgrade catalogue: costs, effects, texts. Stateless; levels live in Game.upgrades.
##
## Cost tuning: Mandibles I needs only topsoil spoil (dirt + clay) so a starting colony affords it in
## ~1 minute; Bigger Loads I is a little cheaper and Strong Jaws I a little dearer, so the first purchase
## is a real choice. Every later price is paid mostly in what the layer just above its gate yields (see
## the Mandibles table), so biting downward never stalls on a resource only found far up the shaft.

const IDS: Array[String] = ["mandibles", "jaws", "loads", "brood"]

const DEFS := {
	"mandibles": {
		"name": "Mandibles", "max": 5,
		"desc": ["Bite through roots, rock & iron", "Smash amber seams & nodules", "Grind through the gneiss wall",
			"Crack the basalt sill", "Shatter the obsidian crust"],
		# Every tier is paid MOSTLY in what the layer right above its gate yields, so a player biting
		# straight down always sees the goal chips climb (SliceWorld shaft corridor, per band):
		#   I   topsoil loam: dirt + clay (about 40 s of hand drilling)
		#   II  Rootweave Deeps: iron seams, pebble beds (stone), roots (fiber)
		#   III Rustvein Caverns: iron and clay (both pay double there), a few amber nodules
		#   IV  Amberdeep Hollows: amber (double) in pale slate (stone), a little iron
		#   V   Sporelight Grottoes: fungus and root fiber (both double), amber carried down from above
		"cost": [{"dirt": 10, "clay": 4}, {"iron": 14, "stone": 22, "fiber": 6}, {"iron": 30, "clay": 24, "amber": 4},
			{"amber": 40, "stone": 40, "iron": 12}, {"fungus": 24, "fiber": 12, "amber": 24}],
	},
	"jaws": {
		"name": "Strong Jaws", "max": 4,
		"desc": ["Dig 50% faster", "Dig twice as fast", "Dig 2.5x as fast", "Dig 3x as fast"],
		# II is Rustvein's (iron + clay), III Rustvein/Amberdeep's, IV Amberdeep's: never the same
		# scarce resource the next Mandibles waits on
		"cost": [{"dirt": 20, "clay": 8}, {"iron": 12, "clay": 12}, {"iron": 20, "amber": 6}, {"amber": 20, "stone": 40}],
	},
	"loads": {
		"name": "Bigger Loads", "max": 4,
		"desc": ["Haulers carry 2 loads", "Haulers carry 3 loads", "Haulers carry 4 loads", "Haulers carry 5 loads"],
		"cost": [{"dirt": 10, "clay": 3}, {"dirt": 26, "clay": 9}, {"iron": 12, "clay": 16}, {"amber": 12, "stone": 30}],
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
