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
var storm_at := 30.0          ## seconds until the storm starts building
var storm_len := 12.0
var storm_buildup := 3.0
var raider_at := 45.0
var brood: Array[Dictionary] = []   ## {pos, cell, kind, health, lost}
var result := {}
var sealed := false
var drained := false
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
const GIVE_UP_AFTER := 25.0   ## hard stop: seconds after the storm ends, whatever the raider does

func setup(sys: JobsSystem, s: FluidSim, wx: FluidWeather, r: JobsRaider) -> void:
	js = sys
	sim = s
	weather = wx
	raider = r
	_ants_total = js.ants.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for c in JobsStormLevel.BROOD_CELLS:
		for k in 2:
			var p := WorldData.cell_to_pos(c) + Vector2(-2.5 + k * 5.0 + rng.randf_range(-0.8, 0.8), Tiles.TILE_SIZE * 0.5 - 2.4)
			brood.append({"pos": p, "cell": c, "kind": (k + c.x) % 3, "health": 1.0, "lost": false, "ph": rng.randf() * TAU,
				"carrier": null, "claim": null, "moved": false})
	js.brood = brood
	_sugar_start = Game.get_res("sugar")
	weather.storm_ended.connect(func():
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
	if kind == "built" and not sealed and is_sealed():
		sealed = true
		js.toast.emit("Shaft sealed! Rain can't get in now.", 2)

func _on_dug(c: Vector2i, _old: int) -> void:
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
	for y in range(JobsStormLevel.SHAFT_TOP, JobsStormLevel.CHAMBER.position.y):
		var row_ok := true
		for x in range(JobsStormLevel.SHAFT_X0, JobsStormLevel.SHAFT_X1 + 1):
			if js.world.is_open(Vector2i(x, y)):
				row_ok = false
				break
		if row_ok:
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
		for x in range(ch.position.x, JobsStormLevel.EAST_TUNNEL.end.x):
			m += js.water_at(Vector2i(x, y))
	return m

func brood_alive() -> int:
	var n := 0
	for b in brood:
		if not b.lost:
			n += 1
	return n

func brood_wet() -> int:
	var n := 0
	for b in brood:
		if not b.lost and js.water_at(b.cell) > 0.25:
			n += 1
	return n

func _physics_process(dt: float) -> void:
	t += dt
	if not _storm_started and t >= storm_at:
		_storm_started = true
		_sealed_before_storm = sealed
		weather.start_storm(storm_len, storm_buildup)
		js.toast.emit("The storm breaks!" if sealed else "The storm breaks, and the shaft is open!", 1)
	if not _raider_out and t >= raider_at:
		_raider_out = true
		raider.emerge()
		js.toast.emit("A raider beetle is in the east tunnel!", 1)
	_peak_water = maxf(_peak_water, nest_water())
	_peak_rows = maxi(_peak_rows, flood_rows())
	for b in brood:
		if b.lost:
			continue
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
		2, 3: return "half the hall"
		4: return "chest-deep"
	return "to the roof"

## The verdict comes only from what actually happened in the simulation: who is alive, what is
## dry, what is left in the store. Any plan that gets there counts (wall, drain, haul the brood up,
## flood the raider out, more guards or fewer).
func _finish() -> void:
	var ants_now := js.ants.size()
	var brood_now := brood_alive()
	var sugar_now := Game.get_res("sugar")
	var sugar_kept := mini(sugar_now, _sugar_start)
	var stars := 0
	if ants_now == _ants_total:
		stars += 1
	if brood_now == brood.size():
		stars += 1
	if sugar_kept >= _sugar_start:
		stars += 1
	var title := "COLONY SAFE" if stars == 3 else "COLONY HURT"
	if brood_now == 0 or ants_now * 2 < _ants_total:
		title = "COLONY LOST"
	var raider_how := "still lurking"
	if _raider_outcome == "routed":
		raider_how = "driven off"
	elif _raider_outcome == "escaped":
		raider_how = "flooded out" if raider.flooded_out else "escaped"
	# a few plain sentences about cause and effect
	var story: Array[String] = []
	if _peak_rows == 0:
		if _sealed_before_storm:
			story.append("The wall kept the rain out: the hall stayed dry.")
		elif drained:
			story.append("Rain got in, but ran off down the sinkhole.")
		else:
			story.append("The wall went up in time: the hall stayed dry.")
	elif drained:
		story.append("Water rose %s, then drained to the cave." % flood_words(_peak_rows))
	else:
		story.append("The hall flooded %s." % flood_words(_peak_rows))
	if js.brood_saved > 0:
		story.append("Haulers carried %d brood to dry ground." % js.brood_saved)
	if js.lost > 0:
		story.append("%d ant%s drowned." % [js.lost, "" if js.lost == 1 else "s"])
	match raider_how:
		"driven off":
			story.append("Guards drove the raider back down its hole.")
		"flooded out":
			story.append("The flood turned the raider back.")
		"escaped":
			story.append("The raider got away with %d sugar." % maxi(0, _sugar_start - sugar_now))
		_:
			story.append("The raider is still out there.")
	result = {
		"title": title,
		"good": stars == 3,
		"stars": stars,
		"rows": [
			["Ants", "%d / %d" % [ants_now, _ants_total], ants_now == _ants_total],
			["Brood", "%d / %d" % [brood_now, brood.size()], brood_now == brood.size()],
			["Sugar", "%d / %d" % [sugar_kept, _sugar_start], sugar_kept >= _sugar_start],
			["Flood", flood_words(_peak_rows), _peak_rows <= 1],
		],
		"story": story,
		"raider": raider_how,
	}
	finished.emit(result)
