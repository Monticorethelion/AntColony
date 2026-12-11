class_name EvoDemoBrain
extends Node
## Tiny brain for the evolution demo's ants (the jobs piece owns real job AI):
## wanderers stroll between points of interest, gardeners tend fungus beds, a nurse walks the brood,
## soldiers patrol the nest entrance, a posted soldier holds one cell facing outward (a living door).

var garden: FungusGarden
var brood: BroodChamber
var wander_points: Array[Vector2i] = []
var guard_points: Array[Vector2i] = []
var post_cell := Vector2i(-1, -1)
var post_facing := Vector2.RIGHT
var _st := {}   ## Ant -> {"role", "wait", "bed", "work"}

func add(ant: Ant, role: String) -> void:
	_st[ant] = {"role": role, "wait": randf_range(0.0, 0.8), "bed": Vector2i(-1, -1), "work": 0.0, "i": 0}
	ant.arrived.connect(func(): _arrived(ant))
	ant.path_failed.connect(func(): _st[ant]["wait"] = 0.5)

## Give an ant its own patrol points (role "local": a small crew working one deep cavern).
func set_points(ant: Ant, pts: Array[Vector2i]) -> void:
	if _st.has(ant):
		_st[ant]["pts"] = pts

func set_res(ant: Ant, res: String) -> void:
	if _st.has(ant):
		_st[ant]["res"] = res

func role_of(ant: Ant) -> String:
	return _st[ant]["role"] if _st.has(ant) else ""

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
		"post":
			s["wait"] = 0.4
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
		if s["role"] == "idle" or s["role"] == "crew":
			continue   # "crew": on an expedition, driven by BiomeCrews
		if s["role"] == "post" and ant.cell == post_cell:
			# hold the line: face out of the nest, jaws working
			ant.heading = post_facing.rotated(sin(Time.get_ticks_msec() * 0.003) * 0.05)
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
				# tend the niches, but keep clear of brood that is hatching or being raised by the player
				var ok: Array[int] = []
				for i in brood.slots.size():
					var busy := false
					for it in brood.items:
						if it["slot"] == i and (it["player"] or it["t"] >= BroodChamber.HATCH_AT):
							busy = true
					if not busy:
						ok.append(i)
				if not ok.is_empty():
					var i: int = ok[randi() % ok.size()]
					ant.go_to(WorldData.pos_to_cell(brood.slots[i] + Vector2(-16, -6)), Game.nav)
			"post":
				ant.go_to(post_cell, Game.nav)
			"local":
				var pts: Array = s.get("pts", [])
				if not pts.is_empty():
					# work stop: pick up / put down the load at each end, like a crew hauling ore
					ant.carrying = "" if ant.carrying != "" else str(s.get("res", ""))
					ant.go_to(pts[randi() % pts.size()], Game.nav)
				s["wait"] = randf_range(0.6, 1.6)
			"guard":
				if guard_points.size() > 0:
					s["i"] = (s["i"] + 1) % guard_points.size()
					ant.go_to(guard_points[s["i"]], Game.nav)
			_:
				if wander_points.size() > 0:
					ant.go_to(wander_points[randi() % wander_points.size()], Game.nav)
