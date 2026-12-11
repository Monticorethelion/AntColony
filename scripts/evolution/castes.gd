class_name Castes
## Caste catalogue + unlock state. A caste is a set of stats written onto a core `Ant`
## (`ant.caste`, `ant.stats`) plus art proportions used by AntArt.
## Unlocks are stored in Game.upgrades as "caste_<id>" = 1 so they save/load with the rest.

const ORDER: Array[String] = ["worker", "soldier", "digger", "carrier", "diver"]

## Stat ranges used to normalise bars (value / MAX).
const STAT_MAX := {"dig": 2.5, "speed": 1.5, "carry": 3.0, "swim": 1.0, "fight": 3.0}
const STAT_KEYS: Array[String] = ["dig", "speed", "carry", "swim", "fight"]
const STAT_LABEL := {"dig": "Dig", "speed": "Speed", "carry": "Carry", "swim": "Swim", "fight": "Fight"}

## art: proportions for the side-view portrait (AntArt). All lengths in "ant units" (~body = 2.0).
##   head: head radius, jaw: mandible length, jaw_curve: inward hook, thorax: mesosoma length,
##   gaster: abdomen radius, legs: leg length, bulk: overall thickness, stance: height off ground.
const DATA := {
	"worker": {
		"name": "Worker", "role": "Digs, hauls and tends. The backbone of the colony.",
		"parent": "", "color": Color("8a4b2a"), "accent": Color("d9a066"),
		"stats": {"dig": 1.0, "speed": 1.0, "carry": 1, "swim": 0.0, "fight": 1.0},
		"cost": {}, "brood_cost": {"sugar": 3}, "brood_time": 18.0,
		"art": {"head": 0.30, "jaw": 0.18, "jaw_curve": 0.5, "thorax": 0.62, "gaster": 0.42, "legs": 0.62, "bulk": 1.0, "stance": 0.55},
	},
	"soldier": {
		"name": "Soldier", "role": "Huge armoured head and shear jaws. Guards tunnels and wins fights.",
		"parent": "worker", "color": Color("7a2318"), "accent": Color("e0573c"),
		"stats": {"dig": 0.6, "speed": 1.05, "carry": 1, "swim": 0.0, "fight": 3.0},
		"cost": {"amber": 3, "sugar": 20, "fungus": 6}, "brood_cost": {"sugar": 6, "fungus": 2}, "brood_time": 26.0,
		"art": {"head": 0.58, "jaw": 0.62, "jaw_curve": 0.7, "thorax": 0.66, "gaster": 0.40, "legs": 0.72, "bulk": 1.15, "stance": 0.62},
	},
	"digger": {
		"name": "Digger", "role": "Scoop mandibles dig twice as fast, but it trundles slowly.",
		"parent": "worker", "color": Color("5a4636"), "accent": Color("c9a26b"),
		"stats": {"dig": 2.0, "speed": 0.6, "carry": 1, "swim": 0.0, "fight": 1.5},
		"cost": {"amber": 4, "iron": 12, "sugar": 10}, "brood_cost": {"sugar": 5, "iron": 1}, "brood_time": 26.0,
		"art": {"head": 0.40, "jaw": 0.72, "jaw_curve": 0.25, "thorax": 0.56, "gaster": 0.44, "legs": 0.50, "bulk": 1.35, "stance": 0.42},
	},
	"carrier": {
		"name": "Carrier", "role": "Swollen crop and long legs: hauls three loads at once.",
		"parent": "worker", "color": Color("9a6a1e"), "accent": Color("f2c14e"),
		"stats": {"dig": 0.7, "speed": 0.95, "carry": 3, "swim": 0.0, "fight": 0.6},
		"cost": {"amber": 3, "sugar": 25, "fiber": 8}, "brood_cost": {"sugar": 5}, "brood_time": 22.0,
		"art": {"head": 0.27, "jaw": 0.15, "jaw_curve": 0.5, "thorax": 0.60, "gaster": 0.66, "legs": 0.82, "bulk": 0.95, "stance": 0.75},
	},
	"diver": {
		"name": "Diver", "role": "Water-shedding hairs trap air. Swims floods others drown in.",
		"parent": "carrier", "color": Color("2d4f66"), "accent": Color("6fc3e8"),
		"stats": {"dig": 0.8, "speed": 1.0, "carry": 1, "swim": 1.0, "fight": 0.8},
		"cost": {"amber": 6, "fungus": 15, "clay": 12}, "brood_cost": {"sugar": 5, "fungus": 2}, "brood_time": 24.0,
		"art": {"head": 0.30, "jaw": 0.16, "jaw_curve": 0.5, "thorax": 0.58, "gaster": 0.48, "legs": 0.70, "bulk": 0.9, "stance": 0.5},
	},
}

static func info(id: String) -> Dictionary:
	return DATA.get(id, DATA["worker"])

static func display_name(id: String) -> String:
	return info(id)["name"]

static func parent_of(id: String) -> String:
	return info(id)["parent"]

static func children_of(id: String) -> Array[String]:
	var out: Array[String] = []
	for c in ORDER:
		if DATA[c]["parent"] == id:
			out.append(c)
	return out

static func is_unlocked(id: String) -> bool:
	return id == "worker" or Game.level("caste_" + id) > 0

## Locked castes whose parent is unlocked can be evolved now (if affordable).
static func is_available(id: String) -> bool:
	return not is_unlocked(id) and is_unlocked(parent_of(id))

static func state(id: String) -> String:
	if is_unlocked(id):
		return "unlocked"
	return "available" if is_available(id) else "locked"

static func cost(id: String) -> Dictionary:
	return info(id)["cost"]

static func brood_cost(id: String) -> Dictionary:
	return info(id)["brood_cost"]

## Spend the evolution cost and record the unlock. Returns false if not possible.
static func try_unlock(id: String) -> bool:
	if not is_available(id) or not Game.spend(cost(id)):
		return false
	Game.set_upgrade("caste_" + id, 1)
	Game.emit_event("caste_unlocked", {"caste": id})
	return true

## Write a caste onto a core Ant: caste id, stats (copied), and carry capacity.
static func apply(ant: Ant, id: String) -> void:
	ant.caste = id
	ant.stats = (info(id)["stats"] as Dictionary).duplicate()

static func stat_frac(id: String, key: String) -> float:
	return clampf(float(info(id)["stats"][key]) / STAT_MAX[key], 0.0, 1.0)
