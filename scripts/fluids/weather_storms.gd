class_name FluidStorms
extends Node2D
## Storms with teeth (main game). FluidWeather makes the rain; this node decides how hard each storm
## hits and what it does besides filling an open nest mouth:
##  - ESCALATION. Storm 1 is a short shower that teaches the seal; every later one is longer, heavier and
##    windier (plan()).
##  - ROOF SEEP. Heavy rain soaks through THIN ROOFS: an open gallery with only 1-3 tiles of earth over
##    it drips from the ceiling (the thinner, the faster), sealed mouth or not. The shallow galleries are
##    the hall and the food stores, so the seal alone no longer keeps the colony dry: a cistern in the
##    gallery (it catches the drip and pays sugar), slopes to lead the water to one, or digging new halls
##    deeper. Built walls in the roof keep it out.
##  - CAUGHT OUTSIDE. Ants above ground in heavy rain get soaked; one that stays out too long (or finds
##    the mouth sealed against it) is swept away (a few per storm at most: the queen replaces them).
##  - THE REPORT. What the storm cost (food spoiled, ants swept away) or, if nothing, "COLONY STAYED DRY"
##    with what the cisterns caught. main.gd shows it (report()).
## Drawn in the world: drips falling from seeping ceilings and a dark damp stain on them.

const ROOF_MAX := 5          ## roofs this thin (solid tiles between the sky and a gallery) let rain through
const SEEP_K := 0.28         ## mass per sim-second per ceiling cell through a 1-tile roof at full strength
const EXPOSE_AFTER := 9.0    ## seconds in heavy rain above ground before an ant can be swept away
const SCAN_EVERY := 1.0

var world: WorldData
var sim: FluidSim
var weather: FluidWeather
var js: JobsSystem
var floater := Callable()    ## (text, world pos, colour) -> void
var heaps := Callable()      ## () -> {res: cell}: where the food heaps stand (drips on them spoil food)
var count := 0               ## storms so far (the one raining now included)
var seep_k := 0.0            ## this storm's seep strength (plan())
var max_losses := 0          ## ants this storm may sweep away at most
var seeping: Array[Vector2i] = []   ## ceiling cells dripping now (the open cell under a thin roof)
var _thick := {}             ## seeping cell -> roof thickness
var _scan_t := 0.0
var _drip_t := 0.0
var _expose := {}            ## Ant -> seconds soaked above ground
var _t := 0.0
# the report
var food_lost := 0
var ants_lost := 0
var seeped := 0.0
var peak_wet := 0.0
var lakes := {}              ## idx -> true: the beds of the lakes behind the rock; their own water is no flood
var caught := 0.0            ## seep the cisterns' grates caught this storm (into their tanks: garden sugar)
var drip_on := {}            ## res -> ceiling cells dripping onto that food heap right now (uncaught; storm 2+)
var exposed := {}            ## res -> thin-roof cells over that heap no cistern would catch (rain or not)
var _catch := {}             ## seeping cell -> drain idx that catches its drip (-1: none)
var _rng := RandomNumberGenerator.new()

func setup(wd: WorldData, s: FluidSim, w: FluidWeather, jobs: JobsSystem) -> void:
	world = wd
	sim = s
	weather = w
	js = jobs
	_rng.seed = 314
	z_index = 2

## Storm n (1-based): {rate, dur, wind, seep, losses}. The first is a short shower; then each is heavier.
static func plan(n: int) -> Dictionary:
	var k := clampi(n - 1, 0, 6)
	return {
		"rate": [0.22, 0.38, 0.44, 0.5, 0.54, 0.58, 0.6][k],
		"dur": [14.0, 26.0, 32.0, 38.0, 44.0, 48.0, 52.0][k],
		"wind": [0.25, 0.4, 0.5, 0.6, 0.7, 0.75, 0.8][k],
		"seep": [0.35, 1.0, 1.3, 1.6, 1.8, 2.0, 2.2][k],
		"losses": [0, 1, 2, 2, 3, 3, 3][k],
	}

## A storm begins: arm this storm's strength and clear the report.
func begin(n: int) -> void:
	count = n
	var p := plan(n)
	seep_k = p.seep
	max_losses = p.losses
	weather.wind_base = p.wind
	food_lost = 0
	ants_lost = 0
	seeped = 0.0
	caught = 0.0
	peak_wet = 0.0
	_expose.clear()
	_scan_t = 0.0

func raining() -> bool:
	return weather.state == FluidWeather.State.STORM or (weather.state == FluidWeather.State.EASING and weather.intensity > 0.2)

## Food the flood spoiled during this storm (main's soak tick reports it here).
func lost_food(n: int) -> void:
	if weather.state != FluidWeather.State.CLEAR:
		food_lost += n

## Galleries with a roof thin enough to drip right now (for the warning line).
func thin_roofs() -> int:
	_scan()
	drip_on.clear()
	return seeping.size()

## Food heaps under a thin roof with no cistern to catch the drip ([] = the stores are safe).
func exposed_heaps() -> Array:
	if not raining():
		_scan()
		drip_on.clear()
	return exposed.keys()

## {dry: bool, food: int, ants: int, seeped: float} for the storm that just ended.
func report() -> Dictionary:
	return {"dry": food_lost == 0 and ants_lost == 0 and peak_wet < 6.0, "food": food_lost, "ants": ants_lost, "seeped": seeped, "caught": caught, "n": count}

func _process(delta: float) -> void:
	_t += delta
	if weather == null:
		return
	var on := raining() and weather.intensity > 0.25
	if not on:
		if not seeping.is_empty() and weather.state == FluidWeather.State.CLEAR:
			seeping.clear()
			queue_redraw()
		drip_on.clear()
		return
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = SCAN_EVERY
		_scan()
		peak_wet = maxf(peak_wet, sim.mass_underground(lakes))
	_drip_t -= delta
	if _drip_t <= 0.0:
		_drip_t = 0.25
		_seep(0.25)
	_tick_outside(delta)
	queue_redraw()

## Every open cell (below the ground line) whose ceiling is a thin roof of earth straight up to the sky.
func _scan() -> void:
	seeping.clear()
	_thick.clear()
	if world == null:
		return
	for x in range(1, world.width - 1):
		var y := world.surface_y - 3
		while y < world.surface_y + 4 and (y < 0 or world.is_open(Vector2i(x, y))):
			y += 1   # down through the sky to the first ground
		if y >= world.surface_y + 4:
			continue
		var t := 0
		var built := false
		while t <= ROOF_MAX and world.in_bounds(Vector2i(x, y + t)) and world.is_solid(Vector2i(x, y + t)):
			if world.get_tile(Vector2i(x, y + t)) == Tiles.BUILT_WALL:
				built = true
			t += 1
		var c := Vector2i(x, y + t)
		if t == 0 or t > ROOF_MAX or built or not world.in_bounds(c) or not world.is_open(c):
			continue
		seeping.append(c)
		_thick[c] = t
	# a cistern grate in the same gallery (on its floor, a few tiles under the drip) catches that drip
	_catch.clear()
	for c in seeping:
		_catch[c] = _catcher(c)
	# drips landing on a food heap (not caught first) spoil it (main's soak tick reads drip_on); the first
	# storm (a short shower that teaches the seal) is too light to soak through
	drip_on.clear()
	exposed.clear()
	if heaps.is_valid():
		var hs: Dictionary = heaps.call()
		for res: String in hs:
			var h: Vector2i = hs[res]
			var n := 0
			for c in seeping:
				if int(_catch[c]) < 0 and absi(c.x - h.x) <= 3 and h.y - c.y >= 0 and h.y - c.y <= 7:
					n += 1
			if n > 0:
				exposed[res] = n
				if count >= 2:
					drip_on[res] = n

## The cistern (drain idx) whose grate sits under ceiling cell c in the same gallery, or -1.
func _catcher(c: Vector2i) -> int:
	for i: int in sim.drains:
		var d := Vector2i(i % world.width, i / world.width)
		if absi(d.x - c.x) <= 6 and d.y >= c.y and d.y - c.y <= 6:
			return i
	return -1

func _seep(dt: float) -> void:
	if seeping.is_empty() or seep_k <= 0.0:
		return
	var m := world.water
	var touched: Array[int] = []
	var sdt := dt * sim.time_scale
	for c in seeping:
		var t: int = _thick.get(c, ROOF_MAX)
		var amt := SEEP_K * seep_k * weather.intensity * sdt * float(ROOF_MAX + 1 - t) / float(ROOF_MAX)
		seeped += amt
		var di: int = _catch.get(c, -1)
		if di >= 0 and sim.drains.has(di) and float(sim.drain_store.get(di, 0.0)) < sim.tank_cap - amt:
			sim.drain_store[di] = float(sim.drain_store.get(di, 0.0)) + amt   # into the tank: the garden drinks it
			sim.total_drained += amt
			caught += amt
			continue
		var i := world.idx(c)
		if m[i] > 0.9:
			continue
		m[i] += amt
		touched.append(i)
	world.water = m
	for i in touched:
		sim._wake_around(i)

## Ants above ground in heavy rain: soaked, and after a while (or with the mouth shut on them) swept away.
func _tick_outside(delta: float) -> void:
	if js == null or weather.intensity < 0.5:
		return
	for a in js.ants:
		if not is_instance_valid(a) or a.caste == "queen":
			continue
		if a.cell.y >= world.surface_y:
			_expose.erase(a)
			continue
		var e: float = _expose.get(a, 0.0) + delta
		_expose[a] = e
		if e > EXPOSE_AFTER and ants_lost < max_losses and _rng.randf() < delta * 0.25:
			_expose.erase(a)
			ants_lost += 1
			if floater.is_valid():
				floater.call("Swept away!", a.position + Vector2(0, -14), Color("9fd4ff"))
			js.lose_ant(a, "swept away by the storm")
			return

func _draw() -> void:
	if seeping.is_empty() or weather == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	var k := clampf(weather.intensity, 0.0, 1.0)
	for c in seeping:
		var t: int = _thick.get(c, ROOF_MAX)
		var top := Vector2(c) * ts
		var s := float(ROOF_MAX + 1 - t) / float(ROOF_MAX)
		# the damp stain on the ceiling
		draw_rect(Rect2(top + Vector2(0, -3), Vector2(ts, 4)), Color(0.35, 0.6, 0.9, (0.35 + 0.35 * s) * k))
		# drips: one or two per cell, falling a couple of tiles and fading
		var h := float(hash(c) % 997) / 997.0
		for j in (2 if t == 1 else 1):
			var ph := fmod(_t * (0.9 + 0.5 * h) + h + j * 0.5, 1.0)
			var p := top + Vector2(ts * (0.25 + 0.5 * fmod(h * 7.0 + j * 0.37, 1.0)), ph * ts * 2.2)
			var col := Color(0.62, 0.82, 1.0) if int(_catch.get(c, -1)) < 0 else Color(0.6, 1.0, 0.8)
			draw_line(p, p + Vector2(0, 6.0), Color(col, minf((1.0 - ph) * 1.4, 1.0) * k), 2.4)
			draw_circle(p + Vector2(0, 6.0), 1.4, Color(col.lightened(0.3), (1.0 - ph) * k))
