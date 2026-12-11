class_name BiomeYield
## "Biomes are each good for specific resources", as a rule the economy feels: ore of a deep biome's own
## specialty (weight 3 in Biome.weights) dug INSIDE that biome yields double. Rustvein iron and clay,
## Amberdeep amber. Rootweave is the home biome, its riches (roots, nectar, gardens) are simply only
## found there, so it pays no bonus. Biomes.generate() installs this on every world it builds, so the
## real game (SliceWorld) and the demo get it for free.
##
## Implementation: a deferred tile_dug handler tops up the pickup Game.setup_world's own handler has
## just created for that tile (same cell + resource), then emits Game event "biome_bonus"
## {cell, res, amount, biome} for floaters.

static var enabled := true

static func install(wd: WorldData) -> void:
	if wd.has_meta("biome_yield"):
		return
	wd.set_meta("biome_yield", true)
	wd.tile_dug.connect(func(c: Vector2i, old: int) -> void: _on_dug(c, old), CONNECT_DEFERRED)

## Extra pieces a tile of `tile` dug at `c` yields because of the biome it lies in (0 if none).
static func bonus(c: Vector2i, tile: int) -> int:
	if not enabled or not Tiles.DROP.has(tile):
		return 0
	var b := Biomes.at_cell(c)
	if b == null or b.index == 0:
		return 0
	var res: String = Tiles.DROP[tile][0]
	if int(b.weights.get(res, 0)) < 3:
		return 0
	return int(Tiles.DROP[tile][1])

## The biome that pays a bonus for a resource ("" if none): for UI hints ("iron x2 in Rustvein").
static func best_biome_for(res: String) -> Biome:
	for b in Biomes.all():
		if b.index > 0 and int(b.weights.get(res, 0)) >= 3:
			return b
	return null

static func _on_dug(c: Vector2i, old: int) -> void:
	var extra := bonus(c, old)
	if extra <= 0 or Game.pickups == null:
		return
	var res: String = Tiles.DROP[old][0]
	for i in range(Game.pickups.items.size() - 1, -1, -1):
		var it: Dictionary = Game.pickups.items[i]
		if it.cell == c and it.res == res:
			it.amount = int(it.amount) + extra
			Game.emit_event("biome_bonus", {"cell": c, "res": res, "amount": extra, "biome": Biomes.at_cell(c).id})
			return
