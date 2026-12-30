class_name Pickups
extends RefCounted
## Loose resources lying in tunnels (dropped by digging), waiting to be hauled.
## Owned by Game.pickups. Haulers claim one, carry it to Game.nest_cell, then call Game.add_res.

signal changed

var items: Array[Dictionary] = [] ## {cell: Vector2i, res: String, amount: int, claimed: bool}

func add(cell: Vector2i, res: String, amount: int) -> void:
	items.append({"cell": cell, "res": res, "amount": amount, "claimed": false})
	changed.emit()

func take(it: Dictionary) -> void:
	items.erase(it)
	changed.emit()
