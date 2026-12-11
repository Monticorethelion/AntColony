class_name Castes
## Caste + trait catalogue and unlock state.
## A caste is a set of stats written onto a core `Ant` (`ant.caste`, `ant.stats`) plus art proportions
## used by AntArt. Each caste then has a chain of two traits (tier II and tier III) that improve every
## ant of that caste. Every caste is paid for with a different biome's resources, so the tree is a plan:
## Rootweave sugar/fungus/fiber -> Soldier, Carrier; Rustvein iron/clay -> Digger, Diver; Amberdeep amber
## gates every evolution and most traits.
## Unlocks are stored in Game.upgrades as "caste_<id>" / "trait_<id>" = 1 so they save with the rest.

const ORDER: Array[String] = ["worker", "soldier", "digger", "carrier", "diver"]

## Stat ranges used to normalise bars (value / MAX).
const STAT_MAX := {"dig": 3.0, "speed": 1.6, "carry": 4.0, "swim": 1.0, "fight": 4.0}
const STAT_KEYS: Array[String] = ["dig", "speed", "carry", "swim", "fight"]
const STAT_LABEL := {"dig": "Dig", "speed": "Speed", "carry": "Carry", "swim": "Swim", "fight": "Fight"}

## art: proportions for the side-view portrait (AntArt). All lengths in "ant units" (~body = 2.0).
##   head: head radius, jaw: mandible length, jaw_curve: inward hook, thorax: mesosoma length,
##   gaster: abdomen radius, legs: leg length, bulk: overall thickness, stance: height off ground.
## size: in-world scale relative to a worker.
const DATA := {
	"worker": {
		"name": "Worker", "role": "Digs, hauls and tends. The backbone of the colony.",
		"parent": "", "color": Color("a3562c"), "accent": Color("f0a868"), "size": 1.0,
		"stats": {"dig": 1.0, "speed": 1.0, "carry": 1, "swim": 0.0, "fight": 1.0},
		"cost": {}, "brood_cost": {"sugar": 3}, "brood_time": 10.0,
		"art": {"head": 0.30, "jaw": 0.18, "jaw_curve": 0.5, "thorax": 0.62, "gaster": 0.42, "legs": 0.62, "bulk": 1.0, "stance": 0.55},
	},
	"soldier": {
		"name": "Soldier", "role": "Huge armoured head and crushing jaws. Guards tunnels and wins fights.",
		"parent": "worker", "color": Color("b8241a"), "accent": Color("ff6248"), "size": 1.4,
		"stats": {"dig": 0.6, "speed": 1.05, "carry": 1, "swim": 0.0, "fight": 3.0},
		"cost": {"sugar": 18, "fungus": 3}, "brood_cost": {"sugar": 6, "fungus": 1}, "brood_time": 14.0,
		"art": {"head": 0.58, "jaw": 0.62, "jaw_curve": 0.7, "thorax": 0.66, "gaster": 0.40, "legs": 0.72, "bulk": 1.15, "stance": 0.62},
	},
	"digger": {
		"name": "Digger", "role": "Shovel mandibles dig twice as fast, but it trundles slowly.",
		"parent": "worker", "color": Color("56606f"), "accent": Color("f2b33d"), "size": 1.25,
		"stats": {"dig": 2.0, "speed": 0.6, "carry": 1, "swim": 0.0, "fight": 1.5},
		"cost": {"amber": 4, "iron": 12, "sugar": 10}, "brood_cost": {"sugar": 5, "iron": 1}, "brood_time": 14.0,
		"art": {"head": 0.40, "jaw": 0.72, "jaw_curve": 0.25, "thorax": 0.56, "gaster": 0.44, "legs": 0.50, "bulk": 1.35, "stance": 0.42},
	},
	"carrier": {
		"name": "Carrier", "role": "Swollen crop and long legs: hauls three loads at once.",
		"parent": "worker", "color": Color("c98a12"), "accent": Color("ffd84a"), "size": 1.15,
		"stats": {"dig": 0.7, "speed": 0.95, "carry": 3, "swim": 0.0, "fight": 0.6},
		"cost": {"amber": 3, "sugar": 25, "fiber": 8}, "brood_cost": {"sugar": 5}, "brood_time": 12.0,
		"art": {"head": 0.27, "jaw": 0.15, "jaw_curve": 0.5, "thorax": 0.60, "gaster": 0.66, "legs": 0.82, "bulk": 0.95, "stance": 0.75},
	},
	"diver": {
		"name": "Diver", "role": "Water-shedding hairs trap a silver air bubble. Swims floods others drown in.",
		"parent": "worker", "color": Color("1d6c92"), "accent": Color("72e2ff"), "size": 1.0,
		"stats": {"dig": 0.8, "speed": 1.0, "carry": 1, "swim": 0.6, "fight": 0.8},
		"cost": {"amber": 5, "fungus": 10, "clay": 12}, "brood_cost": {"sugar": 5, "fungus": 2}, "brood_time": 13.0,
		"art": {"head": 0.26, "jaw": 0.14, "jaw_curve": 0.5, "thorax": 0.70, "gaster": 0.50, "legs": 0.86, "bulk": 0.8, "stance": 0.5},
	},
}

## Traits: per caste one tier II trait, then a FORK of two tier III traits that exclude each other
## (pick a path: gaining one closes the other for good). add: stat bonuses for every ant of the caste.
## glyph: icon drawn on the tree node. side: -1 left / +1 right branch of the fork.
const TRAITS := {
	"shield_head": {"name": "Shield Head", "caste": "soldier", "parent": "soldier", "tier": 2, "glyph": "shield",
		"role": "Tap the soldier, then a tunnel: its armoured face plugs it like a door. Raiders pile up outside.",
		"add": {"fight": 0.6}, "cost": {"iron": 8, "clay": 4}},
	"shear_jaws": {"name": "Shear Jaws", "caste": "soldier", "parent": "shield_head", "tier": 3, "glyph": "jaws", "side": -1,
		"role": "Serrated jaws shear through root and rival alike. Soldiers also cut tunnels.",
		"add": {"fight": 0.4, "dig": 0.5}, "cost": {"amber": 6, "iron": 10}},
	"war_scent": {"name": "War Scent", "caste": "soldier", "parent": "shield_head", "tier": 3, "glyph": "scent", "side": 1,
		"role": "An alarm musk that sends soldiers sprinting to any breach. Pure defence.",
		"add": {"fight": 0.8, "speed": 0.3}, "cost": {"amber": 6, "fungus": 10}},
	"iron_mandibles": {"name": "Iron Mandibles", "caste": "digger", "parent": "digger", "tier": 2, "glyph": "pick",
		"role": "Iron laid into the mandible edge. Bites rock like loam.",
		"add": {"dig": 0.6}, "cost": {"amber": 3, "iron": 15}},
	"tunnel_sense": {"name": "Tunnel Sense", "caste": "digger", "parent": "iron_mandibles", "tier": 3, "glyph": "sense", "side": -1,
		"role": "Feels voids through the stone and digs straight to them.",
		"add": {"speed": 0.25, "dig": 0.2}, "cost": {"amber": 6, "clay": 10}},
	"rock_breaker": {"name": "Rock Breaker", "caste": "digger", "parent": "iron_mandibles", "tier": 3, "glyph": "rock", "side": 1,
		"role": "Massive jaw muscles crack granite, at the cost of an even slower trundle.",
		"add": {"dig": 0.9, "speed": -0.1}, "cost": {"amber": 6, "iron": 14}},
	"replete_crop": {"name": "Replete Crop", "caste": "carrier", "parent": "carrier", "tier": 2, "glyph": "crop",
		"role": "The crop swells like a barrel: one more load per trip.",
		"add": {"carry": 1}, "cost": {"amber": 3, "sugar": 30}},
	"long_stride": {"name": "Long Stride", "caste": "carrier", "parent": "replete_crop", "tier": 3, "glyph": "stride", "side": -1,
		"role": "Stilt legs eat up the long haul from the deep.",
		"add": {"speed": 0.35}, "cost": {"amber": 6, "fiber": 12}},
	"honeypot": {"name": "Honeypot", "caste": "carrier", "parent": "replete_crop", "tier": 3, "glyph": "honeypot", "side": 1,
		"role": "A living barrel: two more loads per trip, but it waddles.",
		"add": {"carry": 2, "speed": -0.15}, "cost": {"amber": 6, "sugar": 40}},
	"plastron": {"name": "Plastron", "caste": "diver", "parent": "diver", "tier": 2, "glyph": "bubble",
		"role": "A bigger air film: breathes underwater indefinitely.",
		"add": {"swim": 0.4}, "cost": {"amber": 3, "clay": 15}},
	"paddle_legs": {"name": "Paddle Legs", "caste": "diver", "parent": "plastron", "tier": 3, "glyph": "paddle", "side": -1,
		"role": "Fringed hind legs row through flooded tunnels.",
		"add": {"speed": 0.3, "carry": 1}, "cost": {"amber": 6, "fungus": 12}},
	"deep_lung": {"name": "Deep Lung", "caste": "diver", "parent": "plastron", "tier": 3, "glyph": "lung", "side": 1,
		"role": "Holds a huge air store: dives to the flooded deep and digs there.",
		"add": {"swim": 0.3, "dig": 0.4}, "cost": {"amber": 6, "clay": 14}},
}

## Tree order for each caste's traits: tier II, then the fork (left, right).
static func traits_of(caste: String) -> Array[String]:
	var out: Array[String] = []
	for t in TRAITS:
		if TRAITS[t]["caste"] == caste:
			out.append(t)
	out.sort_custom(func(a, b): return TRAITS[a]["tier"] * 10 + int(TRAITS[a].get("side", 0)) < TRAITS[b]["tier"] * 10 + int(TRAITS[b].get("side", 0)))
	return out

## The other branch of a tier III fork ("" if none).
static func rival_of(id: String) -> String:
	if not is_trait(id) or int(TRAITS[id]["tier"]) < 3:
		return ""
	for t in TRAITS:
		if t != id and TRAITS[t]["parent"] == TRAITS[id]["parent"]:
			return t
	return ""

## True once the other branch of this fork has been taken.
static func is_excluded(id: String) -> bool:
	var r := rival_of(id)
	return r != "" and is_unlocked(r)

static func is_trait(id: String) -> bool:
	return TRAITS.has(id)

static func info(id: String) -> Dictionary:
	return DATA.get(id, DATA["worker"])

## Caste of any node (a caste is its own caste).
static func caste_of(id: String) -> String:
	return TRAITS[id]["caste"] if is_trait(id) else id

static func display_name(id: String) -> String:
	return TRAITS[id]["name"] if is_trait(id) else info(id)["name"]

static func role(id: String) -> String:
	return TRAITS[id]["role"] if is_trait(id) else info(id)["role"]

static func parent_of(id: String) -> String:
	return TRAITS[id]["parent"] if is_trait(id) else info(id)["parent"]

static func children_of(id: String) -> Array[String]:
	var out: Array[String] = []
	for c in ORDER:
		if DATA[c]["parent"] == id:
			out.append(c)
	return out

static func is_unlocked(id: String) -> bool:
	if is_trait(id):
		return Game.level("trait_" + id) > 0
	return id == "worker" or Game.level("caste_" + id) > 0

## Locked nodes whose parent is unlocked can be evolved now (if affordable).
static func is_available(id: String) -> bool:
	return not is_unlocked(id) and is_unlocked(parent_of(id)) and not is_excluded(id)

static func state(id: String) -> String:
	if is_unlocked(id):
		return "unlocked"
	if is_excluded(id):
		return "excluded"
	return "available" if is_available(id) else "locked"

## One consistent state for UI: unlocked / ready (available + affordable) / short (available, can't
## afford yet) / locked (parent not unlocked) / excluded (the other branch of its fork was taken).
static func ui_state(id: String) -> String:
	var st := state(id)
	if st == "available":
		return "ready" if Game.can_afford(cost(id)) else "short"
	return st

static func cost(id: String) -> Dictionary:
	return TRAITS[id]["cost"] if is_trait(id) else info(id)["cost"]

static func brood_cost(id: String) -> Dictionary:
	return info(id)["brood_cost"]

## Missing resources for a cost, e.g. {"iron": 4}.
static func shortfall(c: Dictionary) -> Dictionary:
	var out := {}
	for k in c:
		var miss: int = int(c[k]) - Game.get_res(k)
		if miss > 0:
			out[k] = miss
	return out

## Spend the cost and record the unlock. Returns false if not possible.
static func try_unlock(id: String) -> bool:
	if not is_available(id) or not Game.spend(cost(id)):
		return false
	Game.set_upgrade(("trait_" if is_trait(id) else "caste_") + id, 1)
	Game.emit_event("trait_unlocked" if is_trait(id) else "caste_unlocked", {"caste": caste_of(id), "id": id})
	return true

## Stats of a caste including its unlocked traits (plus `extra` trait if given, for previews).
static func stats_of(caste: String, extra := "") -> Dictionary:
	var s: Dictionary = (info(caste)["stats"] as Dictionary).duplicate()
	for t in traits_of(caste):
		if is_unlocked(t) or t == extra:
			var add: Dictionary = TRAITS[t]["add"]
			for k in add:
				s[k] = s[k] + add[k]
	return s

## Write a caste onto a core Ant: caste id and stats (with traits).
static func apply(ant: Ant, id: String) -> void:
	ant.caste = id
	ant.stats = stats_of(id)
	# castes with behaviour beyond stats (Shield Head plug, Diver air film) carry a CasteTraits node
	if id != "worker" and not ant.has_node("CasteTraits"):
		var ct := CasteTraits.new()
		ct.name = "CasteTraits"
		ant.add_child(ct)

static func stat_frac(id: String, key: String) -> float:
	return clampf(float(stats_of(id)[key]) / STAT_MAX[key], 0.0, 1.0)
