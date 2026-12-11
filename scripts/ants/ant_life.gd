class_name AntLife
extends RefCounted
## Ambient behaviour for ants nobody else is driving (job == "idle"): foraging loops, nursing,
## spoil hauling, guarding and commuting between the colony's sites. It only uses the public Ant
## API, so a real brain (jobs piece) can take an ant over at any time by setting its job.

var colony: AntColony

func _init(c: AntColony) -> void:
	colony = c

static func default_role(caste: String) -> String:
	match caste:
		"carrier":
			return "forager"
		"nurse":
			return "nurse"
		"digger":
			return "digger"
		"soldier":
			return "guard"
		"queen":
			return "queen"
		"worker":
			return "forager" if randf() < 0.55 else "commuter"
	return "commuter"

func update(a: ColonyAnt, dt: float) -> void:
	if a.moving:
		return
	if a.dwell > 0.0:
		a.dwell -= dt
		return
	if a.errand != "":
		_arrive(a)
		return
	_next(a)

## Handle what happens on reaching the errand's destination.
func _arrive(a: ColonyAnt) -> void:
	var props := colony.props
	match a.errand:
		"food":
			var k := props.take_food(a.errand_cell)
			if k != "":
				a.carrying = k
				a.work_t = 0.45
				a.dwell = randf_range(0.35, 0.8)
				colony.emit_signal("ant_event", a, "pickup")
		"store":
			if a.carrying != "":
				props.add_store(a.cell, a.carrying)
				a.carrying = ""
				a.work_t = 0.4
				a.dwell = randf_range(0.4, 1.6)
		"dig":
			a.work_t = randf_range(1.2, 2.2)
			a.dwell = a.work_t
			a.carrying = "dirt" if randf() < 0.7 else "clay"
			if colony.ambient_digging:
				_dig_frontier(a)
		"midden":
			if a.carrying != "":
				props.add_spoil(colony.midden_cell)
				a.carrying = ""
				a.work_t = 0.35
				a.dwell = randf_range(0.3, 1.0)
		"feed":
			a.carrying = ""
			a.work_t = 0.8
			a.dwell = randf_range(0.8, 2.0)
		"pick_store":
			a.carrying = "food"
			a.work_t = 0.4
			a.dwell = 0.5
		_:
			a.dwell = randf_range(0.3, 2.5)
	a.errand = ""

func _next(a: ColonyAnt) -> void:
	match a.role:
		"forager":
			if a.carrying != "":
				_send(a, "store", colony.pick("food_store", true))
			else:
				var src := colony.nearest_food(a.cell)
				if src.x >= 0:
					# crowd around the pile rather than all onto one cell
					var t := src + Vector2i(randi_range(-1, 1), 0)
					_send(a, "food", t if Game.nav.is_walkable(t) else src, src)
				else:
					_send(a, "walk", colony.pick("surface"))
		"nurse":
			if a.carrying != "":
				_send(a, "feed", colony.pick("brood", true))
			else:
				var r := randf()
				if r < 0.35:
					_send(a, "pick_store", colony.pick("food_store", true))
				elif r < 0.7:
					_send(a, "walk", colony.pick("brood"))
				else:
					_send(a, "walk", colony.pick("queen"))
		"digger":
			if a.carrying != "":
				_send(a, "midden", colony.midden_cell)
			else:
				_send(a, "dig", colony.pick("dig", true))
		"guard":
			_send(a, "walk", colony.pick("entrance" if randf() < 0.6 else "surface"))
		"queen":
			_send(a, "walk", colony.pick("queen", true))
			a.dwell = randf_range(3.0, 7.0)
		_:
			var sites := ["surface", "food_store", "brood", "queen", "chamber", "chamber", "entrance"]
			_send(a, "walk", colony.pick(sites[randi() % sites.size()]))

func _send(a: ColonyAnt, errand: String, c: Vector2i, key := Vector2i(-1, -1)) -> void:
	a.errand = errand
	a.errand_cell = key if key.x >= 0 else c
	if c.x < 0 or not a.go_to(c, Game.nav):
		a.errand = ""
		a.dwell = randf_range(0.5, 1.5)

## Optional (AntColony.ambient_digging): idle diggers really extend the tunnel they work at.
func _dig_frontier(a: ColonyAnt) -> void:
	var w := Game.world
	for d in [Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0)]:
		var t: Vector2i = a.cell + d
		if t.y > w.surface_y + 2 and w.can_dig(t, Game.dig_tier):
			var old := w.get_tile(t)
			w.apply_dig(t, Tiles.hp(old) + 1.0, Game.dig_tier)
			if old == Tiles.SOIL or old == Tiles.CLAY:
				a.carrying = "dirt" if old == Tiles.SOIL else "clay"
			colony.extend_site("dig", t, 16)
			return
