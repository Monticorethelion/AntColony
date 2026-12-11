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

## Per caste: [head, mandible, gaster, leg length] — top-down shape multipliers for the body shader.
const SHAPE := [
	Vector4(1.0, 1.0, 1.0, 1.0),     # worker
	Vector4(1.65, 1.75, 0.95, 1.0),  # soldier: huge square head + jaws
	Vector4(1.25, 1.5, 1.1, 0.85),   # digger: heavy, short legs, big jaws
	Vector4(0.85, 0.75, 0.9, 1.05),  # nurse: small, delicate
	Vector4(1.0, 1.15, 1.25, 1.12),  # carrier: longer legs, big crop
	Vector4(0.95, 0.9, 1.0, 1.1),    # diver: sleek, longer legs
	Vector4(1.15, 1.1, 1.55, 1.05),  # queen: enormous gaster
	Vector4(1.0, 1.0, 1.0, 1.0),     # fallback
]
## Per caste: [thorax, antenna length, leg thickness, gaster banding]
const SHAPE2 := [
	Vector4(1.0, 1.0, 1.0, 0.3),
	Vector4(1.1, 0.85, 1.3, 0.2),
	Vector4(1.25, 0.85, 1.45, 0.15),
	Vector4(0.9, 1.15, 0.85, 0.5),
	Vector4(1.05, 1.0, 1.05, 0.35),
	Vector4(0.95, 1.3, 0.9, 0.6),
	Vector4(1.45, 1.0, 1.2, 0.6),
	Vector4(1.0, 1.0, 1.0, 0.0),
]
## One colony, castes told apart at a glance: each caste has its own head + mesosoma colour (rgb,
## a = sheen) and gaster colour (rgb, a = strength of the light silhouette rim). Most castes are
## DARK ants (near-black glossy gaster) with a light rim, so they read on both the dark tunnels and
## the lit soil at play zoom. Nurses are pale amber callows, divers blue-black, diggers dusty.
const SPECIES := Color(1.0, 1.0, 1.0)
const COLOR := [
	Color(0.50, 0.19, 0.08, 0.55),   # worker: red-brown head + chest
	Color(0.46, 0.08, 0.05, 0.75),   # soldier: dark crimson armour, huge head
	Color(0.42, 0.33, 0.24, 0.3),    # digger: dusty grey-brown, matt
	Color(0.92, 0.60, 0.28, 0.5),    # nurse: pale amber callow
	Color(0.70, 0.45, 0.12, 0.55),   # carrier: ochre
	Color(0.17, 0.21, 0.30, 0.9),    # diver: blue-black, waxy
	Color(0.55, 0.20, 0.08, 0.8),    # queen
	Color(0.50, 0.19, 0.08, 0.5),    # fallback (any caste string another piece invents)
]
const GASTER := [
	Color(0.11, 0.065, 0.05, 1.0),
	Color(0.07, 0.045, 0.04, 1.0),
	Color(0.2, 0.15, 0.11, 1.0),
	Color(0.6, 0.36, 0.17, 0.35),
	Color(0.2, 0.11, 0.06, 1.0),
	Color(0.07, 0.09, 0.14, 1.0),
	Color(0.1, 0.06, 0.045, 0.7),
	Color(0.11, 0.065, 0.05, 1.0),
]
## Visual scale and speed multiplier.
const SIZE := [1.22, 1.52, 1.36, 1.12, 1.3, 1.16, 2.45, 1.22]
const SPEED := [1.0, 0.85, 0.8, 0.9, 1.1, 1.1, 0.3, 1.0]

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
