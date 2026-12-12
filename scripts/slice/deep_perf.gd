class_name SliceDeepPerf
extends Node
## Headless perf probe for the deep world: `-- --perf-probe[=every_s]`. Prints one line every few
## seconds of game time: wall-clock frame time (avg / max / frames over 16.7 ms), static memory,
## object / node counts, the world's generated height, the nav grid size and the deepest tunnel.
## (Headless runs have a dummy renderer: frame time here is the game's CPU cost, not GPU.)

var m: Node   ## main.gd
var every := 5.0
var _t := 0.0
var _last := 0
var _sum := 0.0
var _n := 0
var _max := 0.0
var _slow := 0
var tag := ""

func start(main: Node, secs := 5.0) -> void:
	m = main
	every = secs
	print("PERF probe on: every %.0f s, startup %d ms" % [every, Time.get_ticks_msec()])

func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last > 0:
		var ms := (now - _last) / 1000.0
		_sum += ms
		_n += 1
		_max = maxf(_max, ms)
		if ms > 16.7:
			_slow += 1
	_last = now
	_t += delta
	if _t >= every:
		_t = 0.0
		report()
		if OS.get_cmdline_user_args().has("--deep-prof"):
			profile()

func report() -> void:
	if _n == 0:
		return
	var nav: ColonyNav = Game.nav
	var nav_rows := nav.astar.region.size.y if nav != null else 0
	var deep := 0
	if m.js != null:
		for c: Vector2i in m.js.reach():
			deep = maxi(deep, c.y)
	print("PERF %s t=%.0f frame avg %.2f ms max %.1f ms slow %d/%d | mem %.1f MB | objs %d nodes %d | world %dx%d nav_rows %d | deepest row %d | chunks %d cam row %d" % [
		tag, m.time, _sum / _n, _max, _slow, _n, OS.get_static_memory_usage() / 1048576.0,
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		m.world.width, m.world.height, nav_rows, deep, m.terrain._chunks.size(), int(m.cam.position.y / Tiles.TILE_SIZE)])
	_sum = 0.0
	_n = 0
	_max = 0.0
	_slow = 0

## `--deep-prof`: time the per-world-size suspects once (dev aid).
func profile() -> void:
	var t0 := Time.get_ticks_usec()
	m.js._recompute_reach()
	var t1 := Time.get_ticks_usec()
	m.econ.frontier._colony_air()
	var t2 := Time.get_ticks_usec()
	m.hud._scan()
	var t3 := Time.get_ticks_usec()
	m.econ.frontier._compute(Game.dig_tier)
	var t4 := Time.get_ticks_usec()
	var g: Dictionary = m.econ.goal.compute()
	var t5 := Time.get_ticks_usec()
	print("PROF active %d | " % m.sim._next.size(), "reach %.1f ms (%d cells) | colony_air %.1f ms | hud scan %.1f ms | frontier compute %.1f ms | goal %.1f ms %s | sim %.2f ms" % [
		(t1 - t0) / 1000.0, m.js._reach.size(), (t2 - t1) / 1000.0, (t3 - t2) / 1000.0, (t4 - t3) / 1000.0, (t5 - t4) / 1000.0, g.get("key", ""), m.sim.frame_usec / 1000.0])
