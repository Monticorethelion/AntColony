class_name EconUpgrades
## Upgrade catalogue: costs, effects, texts. Stateless; levels live in Game.upgrades.
##
## Cost tuning: Mandibles I needs only topsoil spoil (dirt + clay) so a starting colony affords it in
## ~1 minute; Bigger Loads I is a little cheaper and Strong Jaws I a little dearer, so the first purchase
## is a real choice. Every later price is paid mostly in what the layer just above its gate yields (see
## the Mandibles table), so biting downward never stalls on a resource only found far up the shaft.

const IDS: Array[String] = ["mandibles", "jaws", "loads", "lanterns", "pumps", "nursery", "armour", "brood", "heatshield", "relief", "ironhide", "compass", "quakesense", "shoring", "repellent", "cuticle", "gaspump", "filters", "carapace"]
## Deep-game colony upgrades (late-game sinks): each needs a Mandibles level before it is sold, so the
## shop grows as the colony descends. Lanterns tier N lights the biome Mandibles N+1 opened.
const NEEDS_MANDIBLES := {
	# threats, bands 4-5 (scripts/threats/t04_spores.gd, t05_lava.gd, THREATS A)
	"filters": [4], "carapace": [5],
	# deep threats, bands 6-10 (scripts/threats/t06..t10, THREATS B): on sale with the band's Mandibles
	"shoring": [6, 6], "repellent": [7, 7], "cuticle": [9, 9], "gaspump": [10, 10],
	# deep threats, bands 11-15 (scripts/threats/t11..t15, THREATS C): on sale with the band's Mandibles
	"heatshield": [11, 11], "relief": [12, 12], "ironhide": [13, 13], "compass": [14, 14], "quakesense": [15, 15],
	"lanterns": [2, 3, 4, 5], "pumps": [2, 3, 4], "nursery": [2, 3, 4], "armour": [2, 3, 4],
	"jaws": [0, 0, 0, 0, 4, 5], "loads": [0, 0, 0, 0, 4, 5]}
## Biome each Lanterns tier lights (SliceWorld bands, in order below the Rootweave).
const LIT_NAMES := ["Rustvein Caverns", "Amberdeep Hollows", "Sporelight Grottoes", "Cinder Mantle"]

const DEFS := {
	# --- threat answers, bands 4-5 (THREATS A) ---------------------------------------------------
	"filters": {
		"name": "Spore Filters", "max": 1,
		"desc": ["Ants sicken 4x slower in spore clouds"],
		"cost": [{"fungus": 16, "fiber": 10}],
	},
	"carapace": {
		"name": "Ember Carapace", "max": 1,
		"desc": ["Ants caught by lava scramble out unhurt"],
		"cost": [{"iron": 30, "stone": 36}],
	},
	# --- deep threat answers, bands 6-10 (scripts/threats/t06..t10, THREATS B) --------------------
	"shoring": {
		"name": "Shoring", "max": 2,
		"desc": ["Ants shore wide roofs: safe span 10", "Crystal halls hold: safe span 16"],
		"cost": [{"stone": 30, "iron": 16}, {"amber": 24, "stone": 30}],
	},
	"repellent": {
		"name": "Mite Repellent", "max": 2,
		"desc": ["Bitter scent: mites shun the stash", "Mites flee any ant they meet"],
		"cost": [{"amber": 18, "stone": 24}, {"sugar": 30, "stone": 30, "iron": 12}],
	},
	"cuticle": {
		"name": "Salt-hard Cuticle", "max": 2,
		"desc": ["Ants dry out half as fast", "Ants never faint from thirst"],
		"cost": [{"clay": 30, "fungus": 16}, {"fiber": 30, "sugar": 24}],
	},
	"gaspump": {
		"name": "Gas Pump", "max": 2,
		"desc": ["Pumps gas off the dig front", "Twice as fast, the whole bore"],
		"cost": [{"fiber": 26, "sugar": 20, "stone": 12}, {"iron": 36, "amber": 20}],
	},
	# --- deep threat answers, bands 11-15 (scripts/threats/t11..t15, THREATS C) ------------------
	"heatshield": {
		"name": "Heat Shield", "max": 2,
		"desc": ["Furnace heat builds half as fast", "Ants never faint from heat"],
		"cost": [{"iron": 24, "amber": 16, "stone": 12}, {"stone": 36, "iron": 24, "amber": 10}],
	},
	"relief": {
		"name": "Relief Bores", "max": 2,
		"desc": ["Rock pressure bleeds off twice as fast", "Digging builds half the pressure"],
		"cost": [{"stone": 30, "amber": 14}, {"amber": 30, "sugar": 24}],
	},
	"ironhide": {
		"name": "Ironhide", "max": 2,
		"desc": ["Iron drops only stun, never kill", "Molten iron rolls off: no burns"],
		"cost": [{"amber": 26, "sugar": 20, "stone": 14}, {"iron": 40, "amber": 16}],
	},
	"compass": {
		"name": "Lodestone Compass", "max": 2,
		"desc": ["Half the ants lose their way", "No ant loses its way"],
		"cost": [{"iron": 36, "amber": 14}, {"iron": 44, "amber": 20}],
	},
	"quakesense": {
		"name": "Quake Sense", "max": 2,
		"desc": ["Ants brace before each quake", "Quakes shake loose half the rock"],
		"cost": [{"iron": 40, "amber": 20}, {"amber": 30, "iron": 30, "stone": 20}],
	},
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
		"name": "Strong Jaws", "max": 6,
		"desc": ["Dig 50% faster", "Dig twice as fast", "Dig 2.5x as fast", "Dig 3x as fast", "Dig 3.5x as fast", "Dig 4x as fast"],
		# II is Rustvein's (iron + stone: a drill boring straight down meets little clay past the loam), III Rustvein/Amberdeep's, IV Amberdeep's: never the same
		# scarce resource the next Mandibles waits on
		# V, VI: the deep gates are basalt and obsidian (14 / 16 hp): paid in Sporelight / Mantle yields
		"cost": [{"dirt": 20, "clay": 8}, {"iron": 14, "stone": 12}, {"iron": 20, "amber": 6}, {"amber": 20, "stone": 40},
			{"fungus": 20, "iron": 36, "amber": 16}, {"iron": 70, "stone": 70, "amber": 30}],
	},
	"loads": {
		"name": "Bigger Loads", "max": 6,
		"desc": ["Haulers carry 2 loads", "Haulers carry 3 loads", "Haulers carry 4 loads", "Haulers carry 5 loads",
			"Haulers carry 6 loads", "Haulers carry 7 loads"],
		"cost": [{"dirt": 10, "clay": 3}, {"dirt": 26, "clay": 9}, {"iron": 12, "clay": 16}, {"amber": 12, "stone": 30},
			{"fiber": 18, "fungus": 16, "iron": 30}, {"iron": 60, "stone": 60, "amber": 20}],
	},
	# --- deep colony works (iron and amber sinks once the shaft is past Rustvein) ---------------
	"lanterns": {
		"name": "Glow Lanterns", "max": 4,
		"desc": ["Light the Rustvein Caverns", "Light the Amberdeep Hollows", "Light the Sporelight Grottoes",
			"Light the Cinder Mantle"],
		# each tier is paid in what the biome it lights yields
		"cost": [{"iron": 28, "fiber": 6}, {"amber": 18, "iron": 24, "stone": 16}, {"fungus": 22, "amber": 16, "fiber": 10},
			{"iron": 44, "stone": 40, "amber": 20}],
	},
	"pumps": {
		"name": "Bore Pumps", "max": 3,
		"desc": ["Pumps water off the dig front", "Twice as fast, wider reach", "Pumps the whole bore dry"],
		"cost": [{"iron": 36, "sugar": 6}, {"iron": 40, "amber": 12, "fiber": 10}, {"iron": 64, "stone": 40, "amber": 16}],
	},
	"nursery": {
		"name": "Royal Nursery", "max": 3,
		"desc": ["Hatch 50% faster, +2 workers", "Hatch twice as fast, +2 workers", "Hatch 3x as fast, +3 workers"],
		"cost": [{"sugar": 16, "iron": 20}, {"sugar": 26, "amber": 14, "fiber": 10}, {"sugar": 34, "fungus": 24, "iron": 30}],
	},
	"armour": {
		"name": "Chitin Armour", "max": 3,
		"desc": ["Guards bite 40% harder", "Guards bite twice as hard", "Iron gate: raiders give up"],
		"cost": [{"iron": 24, "fiber": 8}, {"iron": 38, "amber": 12, "stone": 20}, {"iron": 60, "stone": 50, "amber": 20}],
	},
	"brood": {
		"name": "Brood Chamber", "max": 8,
		"desc": ["Hatch 3 new workers"],
		"cost": [],
	},
}

const BROOD_COUNT := 3
## Extra tiers past a card's own table, added by a game with more layers (the main game's deep world:
## Mandibles VI .. XV and matching Jaws / Loads / Lanterns / Pumps tiers):
## id -> {"cost": Array[Dictionary], "desc": Array[String], "needs": Array[int] (Mandibles level each
## extra tier waits for)}. Extra tier i is level DEFS[id].max + 1 + i.
static var EXTRA := {}
## Optional extra gate on the next tier of an upgrade: (id: String) -> String, a reason it is not on sale
## yet ("" = no objection). The deep world sets it so deep Mandibles wait until the band above is reached.
static var gate_why: Callable

## Optional price override: (id: String, lvl: int) -> Dictionary ({} = the table's price). The deep world
## sets it so a deep Jaws / Loads tier left unbought is priced in the band the colony has reached.
static var price_hook: Callable

## The extra gate's reason the next tier of `id` is held back ("" when nothing holds it).
static func held_why(id: String) -> String:
	return str(gate_why.call(id)) if gate_why.is_valid() else ""
## Extra dig-speed factor on top of Strong Jaws (e.g. lantern light at the dig front); set_dig_bonus.
static var dig_bonus := 1.0

## Water mass per second Bore Pumps tier `lvl` takes out at the dig front.
static func pump_rate(lvl: int) -> float:
	return [0.0, 2.0, 4.0, 7.0, 10.0, 14.0, 20.0][clampi(lvl, 0, 6)]

## Brood growth multiplier of Royal Nursery tier `lvl`.
static func nursery_boost(lvl: int) -> float:
	return [1.0, 1.5, 2.0, 3.0][clampi(lvl, 0, 3)]

## Dig power of Strong Jaws level `jaws` with Mandibles level `mand` (before lantern light):
##   Jaws I..VI      +0.5 each (x1.5 .. x4), as before
##   Jaws VII..XVI   x1.1 each on top (the deep tiers, one sold with each deep Mandibles)
##   Mandibles VI+   x1.09 each: harder jaws bite harder too, and never less than 60% of the planned
##                   power for that depth (2.9 x 1.2 per tier past VI)
## so with each deep band's Jaws bought the colony digs ~1.2x harder per band (x4 at the Mantle, ~x25 at
## the Heart) while the deep rock only gets ~1.1x harder: every band digs a little faster than the last.
static func dig_power_for(jaws: int, mand: int) -> float:
	var p := 1.0 + 0.5 * mini(jaws, 6)
	if jaws > 6:
		p *= pow(1.1, jaws - 6)
	if mand > 5:
		p *= pow(1.09, mand - 5)
		# a colony that skipped Strong Jaws still bites deep rock at 60% of the planned pace, so the deep
		# never becomes a wall (the Jaws are a speed-up, not a key); each Jaws level still adds a little there
		p = maxf(p, 2.9 * pow(1.2, mand - 6) * pow(1.03, jaws))
	return p

## Dig speed multiplier the jaws card shows for Strong Jaws level `lvl` (at the current Mandibles).
static func jaws_power(lvl: int) -> float:
	return dig_power_for(lvl, Game.level("mandibles"))

static func set_dig_bonus(k: float) -> void:
	if is_equal_approx(k, dig_bonus):
		return
	Game.dig_power = Game.dig_power / dig_bonus * k
	dig_bonus = k

## Tile tier -> "Mandibles II" etc.
static func tier_name(tier: int) -> String:
	return "Mandibles " + EconDraw.roman(tier)

static func title(id: String) -> String:
	return DEFS[id].name

static func max_level(id: String) -> int:
	return DEFS[id].max + (EXTRA[id]["cost"] as Array).size() if EXTRA.has(id) else DEFS[id].max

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
	if price_hook.is_valid():
		var p: Dictionary = price_hook.call(id, lvl)
		if not p.is_empty():
			return p
	var arr: Array = DEFS[id].cost
	if lvl > int(DEFS[id].max) and EXTRA.has(id):
		var ex: Array = EXTRA[id]["cost"]
		return ex[clampi(lvl - int(DEFS[id].max) - 1, 0, ex.size() - 1)]
	return arr[clampi(lvl - 1, 0, arr.size() - 1)]

static func next_cost(id: String) -> Dictionary:
	return cost(id, Game.level(id) + 1)

static func desc(id: String, lvl: int) -> String:
	if id == "jaws":
		return "Dig %d%% faster" % roundi((jaws_power(lvl) / jaws_power(lvl - 1) - 1.0) * 100.0)
	var arr: Array = DEFS[id].desc
	if lvl > int(DEFS[id].max) and EXTRA.has(id):
		var ex: Array = EXTRA[id]["desc"]
		return ex[clampi(lvl - int(DEFS[id].max) - 1, 0, ex.size() - 1)]
	return arr[clampi(lvl - 1, 0, arr.size() - 1)]

static func can_buy(id: String) -> bool:
	return not is_maxed(id) and is_open(id) and Game.can_afford(next_cost(id))

## Mandibles level the next tier of `id` waits for (0 = none).
static func needs_mandibles(id: String) -> int:
	var arr: Array = NEEDS_MANDIBLES.get(id, [])
	var lvl := Game.level(id) + 1
	if lvl > int(DEFS[id].max) and EXTRA.has(id):
		var ex: Array = EXTRA[id].get("needs", [])
		var j := lvl - int(DEFS[id].max) - 1
		return int(ex[j]) if j < ex.size() else 0
	return int(arr[lvl - 1]) if lvl - 1 < arr.size() else 0

## The next tier of `id` is on sale (its Mandibles requirement is met).
static func is_open(id: String) -> bool:
	return Game.level("mandibles") >= needs_mandibles(id) and held_why(id) == ""

## The shop lists this card at all: its first tier is on sale, or it was bought before.
static func is_listed(id: String) -> bool:
	if Game.level(id) > 0 or not NEEDS_MANDIBLES.has(id):
		return true
	var arr: Array = NEEDS_MANDIBLES[id]
	return Game.level("mandibles") >= int(arr[0])

static func affordable_count() -> int:
	var n := 0
	for id in IDS:
		if can_buy(id):
			n += 1
	return n

## Pay and apply. Effects are applied BEFORE Game.set_upgrade so upgrade_bought listeners see new stats.
static func buy(id: String) -> bool:
	if is_maxed(id) or not is_open(id):
		return false
	var lvl := Game.level(id) + 1
	if not Game.spend(cost(id, lvl)):
		return false
	match id:
		"mandibles":
			Game.dig_tier = maxi(Game.dig_tier, lvl)
			if lvl > 5:   # deep Mandibles bite harder too (a demo's own dig power is left alone above)
				Game.dig_power = dig_power_for(Game.level("jaws"), lvl) * dig_bonus
		"jaws":
			Game.dig_power = dig_power_for(lvl, Game.level("mandibles")) * dig_bonus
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
