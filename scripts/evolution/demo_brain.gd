class_name EvoDemoBrain
extends Node
## Tiny brain for the evolution demo's ants (the jobs piece owns real job AI):
## wanderers stroll between points of interest, gardeners tend fungus beds, a nurse walks the brood,
## soldiers patrol the nest entrance.

var garden: FungusGarden
var brood: BroodChamber
var wander_points: Array[Vector2i] = []
var guard_points: Array[Vector2i] = []
var _st := {}   ## Ant -> {"role", "wait", "bed", "work"}

func add(ant: Ant, role: String) -> void:
	_st[ant] = {"role": role, "wait": randf_range(0.0, 0.8), "bed": Vector2i(-1, -1), "work": 0.0, "i": 0}
	ant.arrived.connect(func(): _arrived(ant))
	ant.path_failed.connect(func(): _st[ant]["wait"] = 0.5)

func set_role(ant: Ant, role: String) -> void:
	if _st.has(ant):
		_st[ant]["role"] = role

func _arrived(ant: Ant) -> void:
	var s: Dictionary = _st[ant]
	match s["role"]:
		"garden":
			s["work"] = 1.8
		"guard":
			s["wait"] = randf_range(0.6, 1.4)
		_:
			s["wait"] = randf_range(0.3, 1.2)

func _process(dt: float) -> void:
	for ant in _st:
		var s: Dictionary = _st[ant]
		if ant.moving:
			continue
		if s["work"] > 0.0:
			s["work"] -= dt
			garden.tend(s["bed"], dt)
			# little tending bob so the work reads
			ant.heading = Vector2.from_angle(sin(Time.get_ticks_msec() * 0.02) * 0.6 + (PI if int(ant.cell.x) % 2 == 0 else 0.0))
			ant.queue_redraw()
			if s["work"] <= 0.0:
				s["wait"] = 0.1
			continue
		s["wait"] -= dt
		if s["wait"] > 0.0:
			continue
		s["wait"] = 1.0
		match s["role"]:
			"garden":
				var claimed := []
				for other in _st:
					if other != ant and _st[other]["role"] == "garden":
						claimed.append(_st[other]["bed"])
				var bed := garden.bed_needing_care(ant.cell, claimed)
				if bed.x >= 0:
					s["bed"] = bed
					ant.go_to(FungusGarden.stand_cell(bed), Game.nav)
			"nurse":
				if brood.slots.size() > 0:
					s["i"] = (s["i"] + 1 + randi() % 3) % brood.slots.size()
					ant.go_to(WorldData.pos_to_cell(brood.slots[s["i"]] + Vector2(0, -6)), Game.nav)
			"guard":
				if guard_points.size() > 0:
					s["i"] = (s["i"] + 1) % guard_points.size()
					ant.go_to(guard_points[s["i"]], Game.nav)
			_:
				if wander_points.size() > 0:
					ant.go_to(wander_points[randi() % wander_points.size()], Game.nav)
