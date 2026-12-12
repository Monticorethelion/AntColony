class_name SlicePacingBot
extends Node
## Headless pacing probe for main.tscn: `-- --pacing-bot` (off by default, never with --autoplay).
## Plays like a reasonable human with NO cheats: it only does what the player can do with the UI
## (mark tiles, move ants between jobs with -/+, buy upgrades / evolve when the shop or tree says
## "ready", seal the nest mouth for storms, put ants on Guard for a raider), reacting every ~1.5 s.
## Prints "PACING <milestone> <m:ss>" for: Mandibles I, breakthrough, Mandibles II, first caste evolved,
## deep layer reached; plus a status line every 30 s. Run it with:
##   godot --headless --fixed-fps 60 --path . -- --pacing-bot --quit=60000

const THINK := 2.5   ## seconds between "player" actions
const NOTICE := 6.0  ## a player notices "ready!" in the Menu badge this long after it lights up
const STROKE := 12   ## rows of shaft a player marks per drag (about what one screen shows ahead)

var m: Node   ## main.gd
var _t := 0.0
var _next := 2.0
var _status_t := 0.0
var _marks: Dictionary = {}      ## milestone -> time
var _phase := 0
var _sealed := false
var _guarding := 0
## `--pacing-lazy`: a casual player like the hand critic - keeps the opening job split, only buys
## Mandibles, only taps veins already beside a tunnel (never digs over to one).
var lazy := OS.get_cmdline_user_args().has("--pacing-lazy")

func start(main: Node) -> void:
	m = main
	print("PACING bot on%s" % (" (lazy)" if lazy else ""))
	for arg in OS.get_cmdline_user_args():   # a deep start (--dev-tier / --dev-bore): carry on from the bore
		if arg.begins_with("--dev-bore="):
			_shaft_y = int(arg.trim_prefix("--dev-bore=")) + 1
			_phase = 4
	Game.event.connect(func(kind: String, data: Dictionary) -> void:
		if kind in ["ant_lost", "storm_start", "storm_end", "breakthrough"]:
			print("PACING event %s %s ants=%d" % [kind, _fmt(m.time), m.js.ants.size()]))

var _perf_last := 0
var _perf_sum := 0.0
var _perf_n := 0
var _perf_max := 0.0
var _perf_slow := 0

## Frame-time probe: wall-clock usec between frames (headless --fixed-fps runs flat out, so this is
## the real CPU cost of one game frame). Reported with each status line, then reset.
func _perf_tick() -> void:
	var now := Time.get_ticks_usec()
	if _perf_last > 0:
		var ms := (now - _perf_last) / 1000.0
		_perf_sum += ms
		_perf_n += 1
		_perf_max = maxf(_perf_max, ms)
		if ms > 16.7:
			_perf_slow += 1
	_perf_last = now

func _perf_report() -> void:
	if _perf_n == 0:
		return
	print("PACING perf %s frame avg %.2f ms max %.1f ms slow(>16.7ms) %d/%d  sim %.2f ms  dug-depth row %d  chunks %d" % [
		_fmt(_t), _perf_sum / _perf_n, _perf_max, _perf_slow, _perf_n, m.sim.frame_usec / 1000.0, _deepest(), m.terrain._chunks.size()])
	_perf_sum = 0.0
	_perf_n = 0
	_perf_max = 0.0
	_perf_slow = 0

## Deepest cell the colony's tunnels reach (how far down it has dug).
func _deepest() -> int:
	var best := 0
	for c: Vector2i in m.js.reach():
		best = maxi(best, c.y)
	return best

func _process(delta: float) -> void:
	_perf_tick()
	_t = m.time
	_milestones()
	if _t >= _status_t:
		_status_t += 30.0
		_status()
		_perf_report()
	if _t < _next or Economy.is_staging() or m.menu.is_open():
		return
	_next = _t + THINK
	_act()

func _fmt(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]

func _hit(id: String, ok: bool) -> void:
	if ok and not _marks.has(id):
		_marks[id] = _t
		print("PACING %s %s" % [id, _fmt(_t)])

func _milestones() -> void:
	_hit("mandibles1", Game.level("mandibles") >= 1)
	_hit("breakthrough", m.cave.is_open)
	_hit("mandibles2", Game.level("mandibles") >= 2)
	var caste := false
	for c in Castes.ORDER:
		if c != "worker" and Castes.is_unlocked(c):
			caste = true
	_hit("first_caste", caste)
	_hit("deep_layer", m._goal_done)
	for k in range(3, EconUpgrades.max_level("mandibles") + 1):
		_hit("mandibles%d" % k, Game.level("mandibles") >= k)
	for i in SliceWorld.LAYERS.size():
		_hit("layer_%s" % Biomes.all()[int(SliceWorld.LAYERS[i][1])].id, m._layer_i > i)
	if m.deep != null:   # the deep world's bands (arrival cards), and every 50 m of depth
		for i in SliceDeepBands.BANDS.size():
			_hit("layer_%s" % str(SliceDeepBands.BANDS[i]["name"]).to_snake_case(), m.deep.reached() > i)
		var dm := Strata.meters(float(_deepest() - m.world.surface_y))
		for k in range(1, 13):
			_hit("depth_%dm" % (k * 50), dm >= k * 50.0)
	if m.late != null:
		_hit("heart", m.late.heart_open)

func _status() -> void:
	var js: JobsSystem = m.js
	var r := []
	for k in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]:
		r.append("%s=%d" % [k, Game.get_res(k)])
	var s := js.dig_summary()
	print("PACING status %s ants=%d dig=%d haul=%d idle=%d guard=%d loose=%d marks=%d face=%d working=%d hard=%d nopath=%d up=%s | %s" % [
		_fmt(_t), js.ants.size(), js.count(JobsDef.DIG), js.count(JobsDef.HAUL), js.count(JobsDef.IDLE),
		js.count(JobsDef.GUARD), js.unclaimed_pickups(), js.dig_marks.size(), s.face, s.working, s.hard, s.no_path,
		str(Game.upgrades), " ".join(r)])
	if OS.get_cmdline_user_args().has("--pacing-debug"):
		var cells := []
		for c in js.dig_marks:
			cells.append("%s%s%s" % [c, "R" if js.rejected.has(c) else "", "F" if js.is_frontier(c) else ""])
		print("   marks: ", " ".join(cells))
		var col := ""
		for y in range(SliceWorld.CAVE_FLOOR - 2, SliceWorld.GOAL_ROW + 1):
			col += "%d:%s%s " % [y, "o" if m.world.is_open(Vector2i(30, y)) else "#", "o" if m.world.is_open(Vector2i(31, y)) else "#"]
		print("   shaft: ", col)

# ------------------------------------------------------------------ one "player" action per think

func _act() -> void:
	var js: JobsSystem = m.js
	if _storm():
		return
	if _raid():
		return
	if _shop():
		return
	if _evolve():
		return
	if _plan_marks():
		return
	_balance(js)

## Mark a vertical run of tiles as one drag (what the Mark tool does along a stroke).
func _drag(x: int, y0: int, y1: int) -> int:
	var n := 0
	for y in range(y0, y1 + 1):
		if m.js.designate_dig(Vector2i(x, y)) != "":
			n += 1
	return n

## Tap a clump of ore / roots / pebbles with the Mark tool (the real JobsInput tap: whole vein).
func _tap_vein(c: Vector2i) -> int:
	return m.input.mark_vein(c)

func _plan_marks() -> bool:
	var js: JobsSystem = m.js
	match _phase:
		0:   # the coach's ghost stroke: down the shaft into the slate shelf, then widen it
			_drag(SliceWorld.SHAFT_X, SliceWorld.SHAFT_END + 1, SliceWorld.BAND + 1)
			_phase = 1
			return true
		1:
			if _t > 12.0:
				_drag(SliceWorld.SHAFT_X + 1, SliceWorld.SHAFT_END + 1, SliceWorld.BAND + 1)
				_phase = 2
				return true
		2:
			if m.cave.is_open:
				_phase = 3
			elif _earth_marks():
				return true
		3:   # into the cave: tap every visible vein, then start a 2-wide shaft down from the cave floor
			var n := 0
			for c in _cave_deposits():
				if not m.js.dig_marks.has(c):
					n += _tap_vein(c)
			_phase = 4
			return true
		4:
			if _shaft_marks():
				return true
			if _goal_marks():
				return true
	return false

var _shaft_y := SliceWorld.CAVE_FLOOR + 1
## Row just past the gate the colony cannot dig yet (the shaft stops there until the next Mandibles).
func _shaft_limit() -> int:
	for g: Array in SliceWorld.GATES:
		if int(g[2]) > Game.dig_tier:
			return int(g[0]) + 1
	for b: Dictionary in SliceDeepBands.BANDS:   # the deep world's gates VI .. XV
		if int(b["tier"]) > Game.dig_tier:
			return int(b["gate"]) + 1
	return int(SliceDeepBands.HEART_C.y)

## Keep the shaft going down a screen at a time: a new 2-wide stroke once the last one is nearly dug.
func _shaft_marks() -> bool:
	if _shaft_y > _shaft_limit():
		return false
	var left := 0
	for y in range(maxi(_shaft_y - STROKE, SliceWorld.CAVE_FLOOR + 1), _shaft_y):
		for x in [SliceWorld.SHAFT_X, SliceWorld.SHAFT_X + 1]:
			if m.js.dig_marks.has(Vector2i(x, y)) and not m.js.rejected.has(Vector2i(x, y)):
				left += 1
	if left > 4:
		return false
	var y1 := mini(_shaft_y + STROKE - 1, _shaft_limit())
	var n := _drag(SliceWorld.SHAFT_X, _shaft_y, y1) + _drag(SliceWorld.SHAFT_X + 1, _shaft_y, y1)
	print("PACING shaft rows %d..%d (+%d marks) at %s" % [_shaft_y, y1, n, _fmt(_t)])
	_shaft_y = y1 + 1
	return true

var _gallery := 0
## Out of earth to dig but the shop still wants dirt/clay: drag a side gallery off the shaft.
func _earth_marks() -> bool:
	var js: JobsSystem = m.js
	if js.dig_marks.size() - js.rejected.size() >= 4 or Game.level("mandibles") >= 1:
		return false
	var need := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
	if not (need.has("dirt") or need.has("clay")):
		return false
	var rows := [33, 29, 31, 27]
	var y: int = rows[(_gallery / 2) % rows.size()]
	var side := -1 if _gallery % 2 == 0 else 1
	var x0: int = SliceWorld.SHAFT_X - 1 if side < 0 else SliceWorld.SHAFT_X + 2
	_gallery += 1
	var n := 0
	for k in 8:
		if js.designate_dig(Vector2i(x0 + side * k, y)) != "":
			n += 1
	print("PACING gallery row %d side %d (+%d marks) at %s" % [y, side, n, _fmt(_t)])
	return true

## Visible deposits on the cave walls (what a player sees glittering after the breakthrough).
func _cave_deposits() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var w: WorldData = m.world
	for y in range(SliceWorld.BAND + 2, SliceWorld.CAVE_FLOOR + 3):
		for x in range(15, 47):
			var c := Vector2i(x, y)
			var t := w.get_tile(c)
			if t in [Tiles.ORE_IRON, Tiles.ROOT, Tiles.ORE_AMBER, Tiles.ORE_SUGAR] and m.js.is_frontier(c):
				out.append(c)
	return out

## Mark what the next goal needs: tap a visible vein beside the tunnels, or drag a short tunnel
## toward the nearest one (a human sees the glints and digs over to them).
func _goal_marks() -> bool:
	var js: JobsSystem = m.js
	var live := js.dig_marks.size() - js.rejected.size() - js.stranded().size()
	if live > 8:
		return false
	var need := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
	var want := []
	if need.has("stone"):
		want.append_array([Tiles.ROCK, Tiles.GRANITE, Tiles.BASALT])
	if need.has("iron"):
		want.append(Tiles.ORE_IRON)
	if need.has("fiber"):
		want.append(Tiles.ROOT)
	if need.has("amber"):
		want.append(Tiles.ORE_AMBER)
	if need.has("fungus"):
		want.append(Tiles.FUNGUS)
	if need.has("clay"):
		want.append(Tiles.CLAY)
	for t: int in Tiles.DROP:   # the deep world's rocks pay too (stone, clay, iron, amber)
		if t >= Tiles.GEODE_ROCK and need.has(str(Tiles.DROP[t][0])) and not want.has(t):
			want.append(t)
	if want.is_empty():
		return false
	return _tunnel_to(want, 1 if lazy else 24)

## Breadth-first from the colony's tunnels through diggable ground to the nearest tile of a wanted
## type; marks that tunnel (a drag) and taps the vein at its end. False if nothing is within reach.
func _tunnel_to(want: Array, max_len: int) -> bool:
	var js: JobsSystem = m.js
	var w: WorldData = m.world
	var reach := js.reach(true)
	var par := {}
	var dist := {}
	var q: Array[Vector2i] = []
	for c: Vector2i in reach:
		if c.y <= SliceWorld.BAND + 1:
			continue
		for d in JobsSystem.N4:
			var n: Vector2i = c + d
			if not par.has(n) and _diggable(n) and n.y > SliceWorld.BAND + 1:
				par[n] = n
				dist[n] = 1
				q.append(n)
	var i := 0
	while i < q.size():
		var c := q[i]
		i += 1
		if w.get_tile(c) in want and not js.dig_marks.has(c):
			var path: Array[Vector2i] = []
			var p := c
			while true:
				path.append(p)
				if par[p] == p:
					break
				p = par[p]
			var k := 0
			for pc in path:
				if js.designate_dig(pc) != "":
					k += 1
			k += _tap_vein(c)
			print("PACING tunnel %d tiles to %s at %s (+%d marks) %s" % [path.size(), c, Tiles.DROP.get(w.get_tile(c), ["?"])[0], k, _fmt(_t)])
			return k > 0
		if int(dist[c]) >= max_len:
			continue
		for d in JobsSystem.N4:
			var n: Vector2i = c + d
			if not par.has(n) and _diggable(n) and n.y < _shaft_limit() - 1:
				par[n] = c
				dist[n] = int(dist[c]) + 1
				q.append(n)
	return false

func _diggable(c: Vector2i) -> bool:
	var w: WorldData = m.world
	return w.in_bounds(c) and w.is_solid(c) and w.can_dig(c, Game.dig_tier) and not Economy.is_hidden(c)

func _balance(js: JobsSystem) -> void:
	var idle := js.count(JobsDef.IDLE)
	var dig := js.count(JobsDef.DIG)
	var haul := js.count(JobsDef.HAUL)
	var loose := js.unclaimed_pickups()
	var s := js.dig_summary()
	var live: int = s.live
	# A typical player (like the hand critic): roughly half diggers, half haulers. Idle ants go to
	# whichever card is shorter; a glowing "N loose" card earns one more hauler, but players keep at
	# least as many diggers as haulers minus one (they came to dig).
	if idle > 0:
		js.assign_nearest(JobsDef.DIG if dig <= haul else JobsDef.HAUL)
		return
	if lazy:
		return
	if loose > haul * 3 and haul < dig + 1 and dig > 2:
		js.unassign_one(JobsDef.DIG)
		js.assign_nearest(JobsDef.HAUL)
	elif loose == 0 and live > 0 and haul > dig + 1:
		js.unassign_one(JobsDef.HAUL)
		js.assign_nearest(JobsDef.DIG)

func _shop() -> bool:
	for id in EconUpgrades.IDS:
		if not EconUpgrades.can_buy(id):
			_seen.erase(id)
	if EconUpgrades.can_buy("mandibles") and _noticed("mandibles"):
		_buy("mandibles")
		return true
	if lazy:
		return false
	var need := EconUpgrades.next_cost("mandibles") if not EconUpgrades.is_maxed("mandibles") else {}
	# the deep-game works (lanterns, pumps, nursery, armour) too, once on sale: a player buys what the
	# goal row / Menu badge says is ready, as long as it does not eat the next Mandibles
	for id in ["loads", "jaws", "lanterns", "pumps", "nursery", "armour"]:
		if EconUpgrades.can_buy(id) and not _competes(EconUpgrades.next_cost(id), need) and _noticed(id):
			_buy(id)
			return true
	var roster: int = m.js.ants.size()
	if roster < 22 and EconUpgrades.can_buy("brood") and Game.get_res("sugar") >= EconUpgrades.next_cost("brood").get("sugar", 0) + 6:
		_buy("brood")
		return true
	return false

var _seen := {}
## True once `id` has been affordable for NOTICE seconds (a player doesn't buy the same frame).
func _noticed(id: String) -> bool:
	if not _seen.has(id):
		_seen[id] = _t
	return _t - float(_seen[id]) >= NOTICE

## Would paying `c` eat into what the next Mandibles still needs? (a player reads the goal chips)
func _competes(c: Dictionary, need: Dictionary) -> bool:
	for k in c:
		if need.has(k):
			return true
	return false

func _buy(id: String) -> void:
	_seen.erase(id)
	if EconUpgrades.buy(id):
		m.econ._on_purchased(id)
		print("PACING bought %s %d at %s" % [id, Game.level(id), _fmt(_t)])

func _evolve() -> bool:
	for c in ["carrier", "soldier", "digger", "diver"]:
		if Castes.ui_state(c) == "ready":
			Castes.try_unlock(c)
			print("PACING evolved %s at %s" % [c, _fmt(_t)])
			return true
	return false

func _storm() -> bool:
	var neck := Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE)
	var stormy: bool = m.weather.state != FluidWeather.State.CLEAR or (m.storm_clock > 0.0 and m.storm_clock < m.STORM_WARN)
	if stormy and not m._neck_sealed():
		m.water_tools.set_tool("seal")
		m.water_tools.apply_tool(neck)
		m.water_tools.apply_tool(neck)
		m.water_tools.set_tool("")
		_sealed = m._neck_sealed()
		return true
	if not stormy and _sealed and m.sim.mass_underground() < 2.0:
		m.water_tools.set_tool("seal")
		for y in range(SliceWorld.SURFACE, SliceWorld.NEST.y + 1):
			if m.world.get_tile(Vector2i(SliceWorld.NEST.x, y)) == Tiles.BUILT_WALL:
				m.water_tools.apply_tool(Vector2i(SliceWorld.NEST.x, y))
				break
		m.water_tools.set_tool("")
		_sealed = false
		return true
	return false

func _raid() -> bool:
	var js: JobsSystem = m.js
	var threat: bool = m.raider != null and is_instance_valid(m.raider) and m.raider.is_threat()
	if threat and js.count(JobsDef.GUARD) < 3:
		if js.count(JobsDef.IDLE) == 0:
			js.unassign_one(JobsDef.DIG)
		js.assign_nearest(JobsDef.GUARD)
		return true
	if not threat and js.count(JobsDef.GUARD) > 0:
		js.unassign_one(JobsDef.GUARD)
		return true
	return false
