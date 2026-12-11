extends Node
## Global colony state (autoload "Game"). Systems talk through these signals,
## never by reaching into each other's nodes.

signal resources_changed(id: String, amount: int)
signal upgrade_bought(id: String)
signal event(kind: String, data: Dictionary) ## free-form gameplay events for juice/UI (e.g. "dig_hit", "deposit")

var world: WorldData            ## set by whoever builds the world (WorldGen / main scene)
var resources := {}             ## id -> int
var upgrades := {}              ## id -> level (int)
var dig_tier := 0               ## highest Tiles.TIER the colony can dig
var dig_power := 1.0            ## dig damage multiplier
var carry_capacity := 1         ## items one ant carries
var nest_cell := Vector2i(30, 12) ## where haulers deposit
var autoplay := false           ## true when launched with --autoplay (demo/critic runs)
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.seed = 1337
	var args := OS.get_cmdline_user_args()
	autoplay = args.has("--autoplay")

func reset() -> void:
	resources.clear()
	upgrades.clear()
	dig_tier = 0
	dig_power = 1.0
	carry_capacity = 1

func get_res(id: String) -> int:
	return resources.get(id, 0)

func add_res(id: String, amount: int) -> void:
	resources[id] = get_res(id) + amount
	resources_changed.emit(id, resources[id])

func can_afford(cost: Dictionary) -> bool:
	for k in cost:
		if get_res(k) < cost[k]:
			return false
	return true

func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for k in cost:
		add_res(k, -cost[k])
	return true

func level(id: String) -> int:
	return upgrades.get(id, 0)

func set_upgrade(id: String, lvl: int) -> void:
	upgrades[id] = lvl
	upgrade_bought.emit(id)

func emit_event(kind: String, data := {}) -> void:
	event.emit(kind, data)
