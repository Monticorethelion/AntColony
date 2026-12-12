class_name FluidWeather
extends Node
## Weather controller: clear -> storm building (clouds roll in, drizzle) -> storm
## (heavy, gusty rain, lightning) -> easing -> clear. Feeds rain into the FluidSim.
## `cloud` leads `intensity`, so the sky darkens before the rain gets heavy.

signal storm_started
signal storm_ended
signal lightning(strength: float)

enum State { CLEAR, BUILDUP, STORM, EASING }

var sim: FluidSim
var state := State.CLEAR
var intensity := 0.0          ## rain strength 0..1 (smoothed)
var cloud := 0.0              ## cloud cover 0..1 (smoothed)
var wind := 0.25              ## horizontal drift of rain, -1..1
var wind_base := 0.25         ## mean wind (FluidStorms raises it for the later, rougher storms)
var flash := 0.0              ## lightning brightness 0..1, decays fast
var max_rain_rate := 0.75     ## mass per column per sim-second at full intensity
var auto_cycle := false       ## start storms on its own every so often
var clear_time := Vector2(40, 90)   ## random clear spell length (s) when auto cycling
var storm_time := Vector2(25, 45)

var _timer := 0.0
var _buildup := 3.0
var _storm_len := 30.0
var _t := 0.0
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()

func setup(s: FluidSim) -> void:
	sim = s
	_noise.seed = 4242
	_noise.frequency = 0.08
	_rng.seed = 99
	if auto_cycle:
		_timer = _rng.randf_range(clear_time.x, clear_time.y)

func is_raining() -> bool:
	return intensity > 0.05

func state_name() -> String:
	match state:
		State.BUILDUP:
			return "Storm brewing"
		State.STORM:
			return "Heavy rain" if intensity > 0.6 else "Rain"
		State.EASING:
			return "Rain easing"
	return "Clear skies" if cloud < 0.2 else "Clouds clearing"

## Start a storm: `buildup` seconds of gathering clouds/drizzle, then `duration` of rain.
func start_storm(duration: float = 30.0, buildup: float = 3.0) -> void:
	if state == State.STORM or state == State.BUILDUP:
		return
	state = State.BUILDUP
	_buildup = buildup
	_storm_len = duration
	_timer = buildup
	storm_started.emit()
	Game.emit_event("storm_start", {"duration": duration})

func stop_storm() -> void:
	if state == State.CLEAR or state == State.EASING:
		return
	state = State.EASING
	_timer = 3.0

func _process(delta: float) -> void:
	_t += delta
	_timer -= delta
	var target_rain := 0.0
	var target_cloud := 0.0
	match state:
		State.CLEAR:
			if auto_cycle and _timer <= 0.0:
				start_storm(_rng.randf_range(storm_time.x, storm_time.y), 4.0)
		State.BUILDUP:
			var k := 1.0 - clampf(_timer / _buildup, 0.0, 1.0)
			target_cloud = 0.4 + 0.6 * k
			target_rain = 0.15 * k * k
			if _timer <= 0.0:
				state = State.STORM
				_timer = _storm_len
		State.STORM:
			target_cloud = 1.0
			# gusts: rain swells and slackens
			target_rain = 0.8 + 0.2 * _noise.get_noise_1d(_t * 6.0)
			if _timer <= 0.0:
				stop_storm()
		State.EASING:
			target_cloud = 0.5
			target_rain = 0.0
			if _timer <= 0.0 and intensity < 0.03:
				state = State.CLEAR
				storm_ended.emit()
				Game.emit_event("storm_end", {})
				if auto_cycle:
					_timer = _rng.randf_range(clear_time.x, clear_time.y)
	intensity = move_toward(intensity, target_rain, delta * (0.5 if target_rain > intensity else 0.35))
	cloud = move_toward(cloud, target_cloud, delta * 0.45)
	wind = wind_base + 0.2 * _noise.get_noise_1d(_t * 2.0 + 100.0) * (1.0 + wind_base)
	# lightning only in the thick of it
	flash = maxf(0.0, flash - delta * 4.0)
	if intensity > 0.7 and _rng.randf() < delta * 0.25:
		flash = _rng.randf_range(0.6, 1.0)
		lightning.emit(flash)
	if sim:
		sim.rain_rate = max_rain_rate * intensity
		for x in sim.rain_profile.size():
			# rain bands drifting with the wind
			sim.rain_profile[x] = clampf(1.0 + 0.45 * _noise.get_noise_2d(x * 3.0 - _t * 20.0 * wind, _t * 3.0), 0.2, 1.8)
