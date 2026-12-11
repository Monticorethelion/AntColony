class_name JobsScenario
extends Node
## Runs the jobs demo's two threats on a clock and scores the outcome, Lemmings-style:
##  - a storm (FluidWeather + FluidSim) that pours into the open nest shaft;
##  - a raider beetle (JobsRaider) that comes up the east burrow for the sugar store.
## Brood lies on the chamber floor; brood that sits in water too long is lost. Ants that stay
## under water too long are swept away (JobsBrain handles that). When both threats are over a
## result card sums it up. The scenario never touches ants: only orders and reflexes do.

signal finished(result: Dictionary)

var js: JobsSystem
var sim: FluidSim
var weather: FluidWeather
var raider: JobsRaider
var t := 0.0
var storm_at := 25.0          ## seconds until the storm starts building
var storm_len := 14.0
var storm_buildup := 3.0
var raider_at := 40.0
var brood: Array[Dictionary] = []   ## {pos, cell, kind, health, lost}
var result := {}
var started := true           ## false while the briefing card is showing (hand play)
var sealed := false           ## every inlet (shaft and crack) walled
var sealed_inlets := {}       ## inlet name -> true once a full row of it is walled
var drained := false          ## the west spillway into the sinkhole is open
var moat := false             ## the sill is cut: the hall drains into the raider's hollow
var _storm_started := false
var _storm_over := false
var _raider_out := false
var _raider_done := false
var _raider_outcome := ""
var _ants_total := 0
var _peak_water := 0.0
var _peak_rows := 0            ## deepest the hall flooded, in tile rows from the floor
var _sugar_start := 0
var _storm_end_t := -1.0
var _sealed_before_storm := false
var peak_crew := 0            ## most ants on jobs at once during the night (the "par" measure)
var _wet_alarm_t := -99.0
var _was_wet := false
const PAR_CREW := 4           ## the lean plan's crew: beat the night with this many ants on jobs or fewer
const GIVE_UP_AFTER := 25.0   ## hard stop: seconds after the storm ends, whatever the raider does

func setup(sys: JobsSystem, s: FluidSim, wx: FluidWeather, r: JobsRaider) -> void:
	js = sys
	sim = s
	weather = wx
	raider = r
	# Seeping flood water doesn't stop the beetle (it wades through a flooded hall, slowly): only a
	# torrent let into its own tunnel by cutting the sill turns it back. So failing the water half of
	# the night never solves the raider half for free.
	raider.swims = true
	raider.fear_zone = JobsStormLevel.EAST_TUNNEL
	_ants_total = js.ants.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for c in JobsStormLevel.BROOD_CELLS:
		for k in 2:
			var p := WorldData.cell_to_pos(c) + Vector2(-3.0 + k * 6.0 + rng.randf_range(-0.6, 0.6), Tiles.TILE_SIZE * 0.5 - 3.6)
			brood.append({"pos": p, "cell": c, "kind": (k + c.x) % 3, "health": 1.0, "lost": false, "ph": rng.randf() * TAU,
				"carrier": null, "claim": null, "moved": false})
	js.brood = brood
	_sugar_start = Game.get_res("sugar")
	weather.storm_ended.connect(func():
		if not _storm_over:
			_storm_over = true
			_storm_end_t = t)
	raider.routed.connect(func():
		_raider_done = true
		_raider_outcome = "routed")
	raider.escaped.connect(func():
		_raider_done = true
		_raider_outcome = "escaped")
	js.world.tile_dug.connect(_on_dug)
	Game.event.connect(_on_event)

func _on_event(kind: String, _data: Dictionary) -> void:
	# the raider is beaten the moment it turns tail (the card needn't wait for it to reach its hole)
	if kind == "raider_routed" or kind == "raider_flooded_out":
		_raider_done = true
		_raider_outcome = "routed" if kind == "raider_routed" else "escaped"
	if kind != "built" or sealed:
		return
	for inl in JobsStormLevel.inlets():
		if not sealed_inlets.has(inl.name) and _inlet_sealed(inl):
			sealed_inlets[inl.name] = true
			sealed = sealed_inlets.size() == JobsStormLevel.inlets().size()
			if inl.name == "shaft":
				js.toast.emit("Shaft walled!" if not sealed else "Shaft walled: both ways in are shut.", 2)
			else:
				js.toast.emit("Root crack walled!" if not sealed else "Crack walled: both ways in are shut.", 2)

func _on_dug(c: Vector2i, _old: int) -> void:
	if not moat and JobsStormLevel.SILL.has(c):
		var cut := true
		for s in JobsStormLevel.SILL:
			if js.world.is_solid(s):
				cut = false
		if cut:
			moat = true
			raider.swims = false
			js.toast.emit("Sill cut! Hall water will spill into the beetle's hollow.", 2)
			Game.emit_event("drain_open", {"cell": c})
	if drained:
		return
	# the spillway is open once the chamber connects through to the sinkhole
	if c.x == JobsStormLevel.SPILL_X0 and c.y >= JobsStormLevel.SPILL_Y0 and c.y <= JobsStormLevel.SPILL_Y1 \
			and js.world.is_open(c + Vector2i.RIGHT):
		_drain_opened(c)
		return
	for x in range(JobsStormLevel.SPILL_X0, JobsStormLevel.SPILL_X1 + 1):
		if js.world.is_solid(Vector2i(x, JobsStormLevel.SPILL_Y1)) and js.world.is_solid(Vector2i(x, JobsStormLevel.SPILL_Y0)):
			return
	_drain_opened(c)

func _drain_opened(c: Vector2i) -> void:
	drained = true
	js.toast.emit("Breakthrough! Water spills down the sinkhole.", 2)
	Game.emit_event("drain_open", {"cell": c})

func is_sealed() -> bool:
	for inl in JobsStormLevel.inlets():
		if not _inlet_sealed(inl):
			return false
	return true

func _inlet_sealed(inl: Dictionary) -> bool:
	for cut in inl.cuts:
		var ok := true
		for c in cut:
			if js.world.is_open(c):
				ok = false
				break
		if ok:
			return true
	return false

func storm_in() -> float:
	return storm_at - t

func raider_in() -> float:
	return raider_at - t

func storm_active() -> bool:
	return _storm_started and not _storm_over

func raider_active() -> bool:
	return _raider_out and not _raider_done

## Water mass standing in the nest (shaft + chamber + east tunnel).
func nest_water() -> float:
	var m := 0.0
	var ch := JobsStormLevel.CHAMBER
	for y in range(JobsStormLevel.SHAFT_TOP, ch.end.y):
		for x in range(ch.position.x, ch.end.x):
			m += js.water_at(Vector2i(x, y))
	return m

func brood_alive() -> int:
	var n := 0
	for b in brood:
		if not b.lost:
			n += 1
	return n

## Rain is running down the old root crack into the hall (it is open all the way and wet).
func crack_flowing() -> bool:
	var m := 0.0
	for c in JobsStormLevel.crack_cells():
		if js.world.is_solid(c):
			return false
		m = maxf(m, js.water_at(c))
	return m > 0.02

## Ants the player has put on jobs right now (idle ants don't count).
func crew() -> int:
	return js.ants.size() - js.count(JobsDef.IDLE)

## Brood actually losing health right now (deep enough water to hurt it).
func brood_drowning() -> int:
	var n := 0
	for b in brood:
		if not b.lost and b.carrier == null and js.water_at(b.cell) > 0.45:
			n += 1
	return n

func brood_wet() -> int:
	var n := 0
	for b in brood:
		if not b.lost and js.water_at(b.cell) > 0.25:
			n += 1
	return n

func _physics_process(dt: float) -> void:
	if not started:
		return   # the briefing card is up: the night hasn't begun
	t += dt
	if not _storm_started and t >= storm_at:
		_storm_started = true
		_sealed_before_storm = sealed
		weather.start_storm(storm_len, storm_buildup)
		js.toast.emit("The storm breaks!", 1)
	if not _raider_out and t >= raider_at:
		_raider_out = true
		raider.emerge()
		js.toast.emit("A raider beetle is in the east tunnel!", 1)
	# the night is over once the rain has eased off (the clouds can clear behind the result card)
	if _storm_started and not _storm_over and weather.state == FluidWeather.State.EASING and weather.intensity < 0.08:
		_storm_over = true
		_storm_end_t = t
	peak_crew = maxi(peak_crew, crew())
	var wet_now := brood_wet() > 0
	if wet_now and not _was_wet and t - _wet_alarm_t > 6.0:
		_wet_alarm_t = t
		js.toast.emit("Brood in the water!", 1)
	_was_wet = wet_now
	_peak_water = maxf(_peak_water, nest_water())
	_peak_rows = maxi(_peak_rows, flood_rows())
	for b in brood:
		if b.lost or not result.is_empty():
			continue    # once the card is up the night is scored: nothing changes behind it
		var w := js.water_at(b.cell)
		if w > 0.45:
			b.health -= dt / 6.0
			if b.health <= 0.0:
				b.lost = true
				js.floater.emit("brood lost!", b.pos + Vector2(0, -6), Color("ff8a6b"), null)
		else:
			b.health = minf(1.0, b.health + dt * 0.05)
	if result.is_empty():
		var timed_out := _storm_over and _raider_out and t - _storm_end_t > GIVE_UP_AFTER
		if (_storm_over and _raider_done) or js.ants.is_empty() or timed_out:
			_finish()

## How many rows of the hall (counted up from the floor) are at least half full of water.
func flood_rows() -> int:
	var ch := JobsStormLevel.CHAMBER
	var n := 0
	for y in range(ch.end.y - 1, ch.position.y - 1, -1):
		var m := 0.0
		var cells := 0
		for x in range(ch.position.x, ch.end.x):
			var c := Vector2i(x, y)
			if js.world.is_open(c):
				m += js.water_at(c)
				cells += 1
		if cells == 0 or m / cells < 0.5:
			break
		n += 1
	return n

static func flood_words(rows: int) -> String:
	match rows:
		0: return "stayed dry"
		1: return "ankle-deep"
		2, 3: return "knee-deep"
		4: return "chest-deep"
	return "to the roof"

## The verdict comes only from what actually happened in the simulation: who is alive, what is
## dry, what is left in the store. Any plan that gets there counts (wall, drain, haul the brood up,
## flood the raider out, more guards or fewer).
func _finish() -> void:
	js.alerts_off = true   # the cards and banners stop alarming behind the result card
	var ants_now := js.ants.size()
	var brood_now := brood_alive()
	var sugar_now := Game.get_res("sugar")
	var sugar_kept := mini(sugar_now, _sugar_start)
	# Stars: 1) every brood alive; 2) no ant and no sugar lost; 3) both of those as a master plan:
	# a lean crew (PAR_CREW or fewer ants on jobs at once) and not one bite traded with the raider.
	# Brute force (walls + guards) can save the colony; only a plan that turns the night's own
	# threats on each other saves it with half the colony resting.
	var brood_ok := brood_now == brood.size()
	var rest_ok := ants_now == _ants_total and sugar_kept >= _sugar_start
	var lean := peak_crew <= PAR_CREW
	var fought := _raider_outcome == "routed" or raider.hp < JobsRaider.MAX_HP
	var stars := 0
	if brood_ok:
		stars += 1
	if rest_ok:
		stars += 1
	if brood_ok and rest_ok and lean and not fought:
		stars += 1
	var title := "PERFECT NIGHT" if stars == 3 else ("COLONY SAFE" if brood_ok and rest_ok else "COLONY HURT")
	if brood_now == 0 or ants_now * 2 < _ants_total:
		title = "COLONY LOST"   # no brood, no future: whatever else was kept, the night is lost
		stars = 0
	var raider_how := "still lurking"
	if _raider_outcome == "routed":
		raider_how = "driven off"
	elif _raider_outcome == "escaped":
		raider_how = "flooded out" if raider.flooded_out else "escaped"
	# a few plain sentences about cause and effect
	var story: Array[String] = []
	if _peak_rows == 0:
		if sealed:
			story.append("Both ways in were walled: the hall stayed dry.")
		elif moat:
			story.append("Rain got in, but ran off into the beetle's hollow.")
		elif drained:
			story.append("Rain got in, but ran off down the sinkhole.")
		else:
			story.append("The hall stayed dry.")
	elif (drained or moat) and brood_now < brood.size():
		story.append("The %s filled up, and the hall flooded %s." % ["beetle's hollow" if moat else "sinkhole", flood_words(_peak_rows)])
	elif drained or moat:
		story.append("Water rose %s before it ran off." % flood_words(_peak_rows))
	elif sealed_inlets.has("shaft") and not sealed_inlets.has("crack"):
		story.append("The shaft was walled, but the root crack flooded the hall %s." % flood_words(_peak_rows))
	else:
		story.append("The hall flooded %s." % flood_words(_peak_rows))
	if moat and sealed_inlets.has("shaft"):
		story.append("The sill's spoil walled the shaft.")
	if js.brood_saved > 0:
		story.append("Haulers carried %d brood to dry ground." % js.brood_saved)
	if js.lost > 0:
		story.append("%d ant%s drowned." % [js.lost, "" if js.lost == 1 else "s"])
	match raider_how:
		"driven off":
			story.append("Guards drove the raider back down its hole.")
		"flooded out":
			if brood_now < brood.size() and not moat and not drained:
				story.append("The flood that drowned the brood also sent the raider home.")
			else:
				story.append("Its own tunnel flooded: the raider turned back.")
		"escaped":
			story.append("The raider got away with %d sugar." % maxi(0, _sugar_start - sugar_now))
		_:
			story.append("The raider is still out there.")
	if brood_ok and rest_ok:
		if lean and not fought:
			story.append("Only %d ant%s worked, and nobody fought: a master plan." % [peak_crew, "" if peak_crew == 1 else "s"])
		else:
			var why: Array[String] = []
			if not lean:
				why.append("%d ants were on jobs (par %d)" % [peak_crew, PAR_CREW])
			if fought:
				why.append("guards had to fight")
			story.append("Safe, but %s. Is there a cleverer plan?" % " and ".join(why))
	result = {
		"title": title,
		"good": stars == 3,
		"stars": stars,
		"rows": [
			["Ants", "%d / %d" % [ants_now, _ants_total], ants_now == _ants_total],
			["Brood", "%d / %d" % [brood_now, brood.size()], brood_now == brood.size()],
			["Sugar", "%d / %d" % [sugar_kept, _sugar_start], sugar_kept >= _sugar_start],
			["Crew", "%d ants (par %d)" % [peak_crew, PAR_CREW], lean],
			["Fights", "guards fought" if fought else "none", not fought],
		],
		"story": story,
		"raider": raider_how,
		"lean": lean and not fought,
		"crew": peak_crew,
		"par": PAR_CREW,
	}
	finished.emit(result)
