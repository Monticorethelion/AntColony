class_name AntCastes
extends RefCounted
## Visual + locomotion profile per caste string. The evolution piece owns what a caste *does*;
## this table only decides how it looks and moves. Unknown castes fall back to FALLBACK.

const WORKER := 0
const SOLDIER := 1
const DIGGER := 2
const NURSE := 3
const CARRIER := 4
const DIVER := 5
const QUEEN := 6
const FALLBACK := 7
const COUNT := 8

const INDEX := {
	"worker": WORKER, "soldier": SOLDIER, "digger": DIGGER, "nurse": NURSE,
	"carrier": CARRIER, "diver": DIVER, "queen": QUEEN,
}

## Per caste: [head, mandible, gaster, leg length] — shape multipliers used by the body shader.
const SHAPE := [
	Vector4(1.0, 1.0, 1.0, 1.0),     # worker
	Vector4(1.6, 2.0, 0.95, 1.05),   # soldier: huge head + jaws
	Vector4(1.25, 1.7, 1.15, 0.9),   # digger: heavy, short legs, big jaws
	Vector4(0.9, 0.75, 0.95, 1.0),   # nurse: small, delicate
	Vector4(1.0, 1.15, 1.25, 1.3),   # carrier: long legs, big crop
	Vector4(0.95, 0.9, 1.05, 1.2),   # diver: sleek, long legs
	Vector4(1.1, 1.1, 1.9, 1.1),     # queen: enormous gaster
	Vector4(1.0, 1.0, 1.0, 1.0),     # fallback
]
## Per caste: [thorax, antenna length, leg thickness, gaster banding]
const SHAPE2 := [
	Vector4(1.0, 1.0, 1.0, 0.25),
	Vector4(1.15, 0.9, 1.35, 0.2),
	Vector4(1.3, 0.85, 1.6, 0.15),
	Vector4(0.9, 1.15, 0.85, 0.45),
	Vector4(1.05, 1.0, 1.1, 0.3),
	Vector4(0.95, 1.25, 0.9, 0.6),
	Vector4(1.45, 1.0, 1.25, 0.55),
	Vector4(1.0, 1.0, 1.0, 0.0),
]
## Body colour (rgb) + sheen (a).
const COLOR := [
	Color(0.62, 0.25, 0.11, 0.55),   # worker: rust red
	Color(0.36, 0.09, 0.06, 0.7),    # soldier: dark blood red
	Color(0.48, 0.37, 0.24, 0.25),   # digger: dusty earth brown
	Color(0.93, 0.72, 0.46, 0.6),    # nurse: pale amber
	Color(0.80, 0.45, 0.12, 0.55),   # carrier: orange
	Color(0.20, 0.33, 0.48, 0.95),   # diver: blue-black, glossy
	Color(0.45, 0.17, 0.08, 0.85),   # queen
	Color(0.42, 0.38, 0.35, 0.3),    # fallback: neutral grey-brown
]
## Visual scale and speed multiplier.
const SIZE := [1.0, 1.32, 1.2, 0.8, 1.08, 0.95, 1.85, 1.0]
const SPEED := [1.0, 0.85, 0.75, 1.0, 1.1, 1.08, 0.35, 1.0]

## Carried-item palette: resource id -> (colour, palette slot). Slot 0 = nothing.
const CARRY_IDS := ["", "sugar", "dirt", "clay", "stone", "fiber", "iron", "amber", "fungus", "seed", "leaf", "food", "egg"]
const CARRY_COLORS := [
	Color(0, 0, 0, 0), Color("f4efd8"), Color("8a6440"), Color("b0704a"), Color("8c8884"), Color("c9a25a"),
	Color("b0573c"), Color("ffae2e"), Color("a8c070"), Color("d8b070"), Color("6fb84a"), Color("f0d890"), Color("fffaf0"),
]

static func index_of(caste: String) -> int:
	return INDEX.get(caste, FALLBACK)

static func carry_slot(id: String) -> int:
	if id == "":
		return 0
	var i := CARRY_IDS.find(id)
	return i if i > 0 else CARRY_IDS.find("food")

static func carry_color(id: String) -> Color:
	return CARRY_COLORS[carry_slot(id)]
