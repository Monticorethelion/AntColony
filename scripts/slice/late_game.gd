class_name SliceLateGame
extends Node2D
## The main game's deep game: what there is to want once the first gates are open.
##   Glow Lanterns  tier N lights the biome Mandibles N+1 opened: lamps spring up along every tunnel there
##                  (and keep appearing as the colony digs), its fog thins, its sealed vaults show as
##                  beacons (world + minimap), its own light grows brighter, and digging there is 25% faster
##   Bore Pumps     pump water away from the dig front (wider and faster per tier; III dries the bore)
##   Royal Nursery  eggs hatch faster, and each tier lays a few extra workers
##   Chitin Armour  guards beat raiders faster; III shuts the raiders out for good
## Goals (EconGoal.late_goal): "Light the X" when a lantern tier is affordable for a biome the colony has
## reached (beats the Mandibles haul goal), and once Mandibles V is owned: light the rest, reach the Heart
## of the Earth (metres to go, pointer), then open every hidden vault.
## Also owns the slim layer-arrival card (top of the screen, never over the dig face) and the ending.

const LAMP_GRID := 10         ## at most one lamp per 10x10 cells of tunnel (sparse: a few warm pools, not a fence)
const MAX_LAMPS := 420
const CARD_T := 4.2           ## seconds an arrival card stays up
const LIGHT_BONUS := 1.25     ## dig speed at a lit dig front
## Short goal-row names of the biomes the lantern tiers light.
const SHORT := ["Rustvein", "Amberdeep", "Sporelight", "the Mantle"]

var m: Node                   ## main.gd
var top_h := 112.0            ## the main game's top bar height (cards sit under it)
var world: WorldData
var glow: SliceDeepGlow
var clock := 0.0
var lamps: Array[Dictionary] = []   ## {p, t, col, cell}
var _lamp_keys := {}
var _lit := 0                 ## lantern tiers applied
var _tick_t := 0.0
var _lamp_t := 0.0
var _pump_t := 0.0
var _pump_flow := 0.0         ## water taken away in the last pump tick (visual)
var _pump_said := false
var _drops: Array[Dictionary] = []
var _raider_seen: Object = null
var _raider_t := 0.0
var _beacons: Array[Vector2i] = []
var heart_open := false
var _heart_t := -1.0
var _ui: Control
var _card := {}               ## {title, line, accent, t}
var _end_shown := false
var _end_a := 0.0
var _pace := RedrawPace.new()
var _world_pace := RedrawPace.new()
var _end_closing := false
var _stats := {}

func setup(main: Node) -> void:
	m = main
	world = main.world
	EconUpgrades.dig_bonus = 1.0
	m.econ.treasure.deep_row = int(SliceWorld.GATES[2][0])   # no fleck speckle on buried deep iron
	EconGoal.late_goal = goal
	z_index = 1
	var layer := CanvasLayer.new()
	layer.layer = 16
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	_ui.gui_input.connect(_ui_input)
	layer.add_child(_ui)
	Game.upgrade_bought.connect(_on_bought)
	_dev.call_deferred()
	# one thing at a time: the message line waits while a full-screen sheet is up (its own header and
	# cards speak there), instead of stacking toasts over it
	MsgLine.add_hold(func() -> bool: return m.econ.shop.visible or m.tree.is_shown() or m.sheet.visible)

## Dev aids for looking at the deep game (never used in normal play):
##   --dev-bore=N   a 2-wide shaft from the starter shaft down to row N (no spoil, no events)
##   --dev-rich     500 of every resource
##   --dev-lit=K    buy K lantern tiers (needs --dev-tier / Mandibles)
func _dev() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-bore="):
			var to := int(arg.trim_prefix("--dev-bore="))
			for y in range(SliceWorld.SHAFT_END, mini(to, world.height - 2) + 1):
				for x in [SliceWorld.SHAFT_X, SliceWorld.SHAFT_X + 1]:
					var c := Vector2i(x, y)
					if world.get_tile(c) != Tiles.BEDROCK:
						world.set_tile(c, Tiles.AIR)
			m._front = Vector2i(SliceWorld.SHAFT_X, to)
			m._set_front(m._front, true)   # the bore's bottom is the dig front ...
			m.cam.position = WorldData.cell_to_pos(m._front) + Vector2(0, 40)   # ... and the camera opens on it
			m.cam.clamp_to_bounds()
		elif arg.begins_with("--dev-tier="):   # main sets the dig tier; own the Mandibles too (shop, goals)
			Game.upgrades["mandibles"] = int(arg.trim_prefix("--dev-tier="))
		elif arg == "--dev-rich":
			for k in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]:
				Game.add_res(k, 500)
		elif arg.begins_with("--dev-lit="):
			for i in int(arg.trim_prefix("--dev-lit=")):
				Game.upgrades["mandibles"] = maxi(Game.level("mandibles"), i + 2)
				for k in ["iron", "amber", "stone", "fungus", "fiber", "sugar", "clay"]:
					Game.add_res(k, 150)
				EconUpgrades.buy("lanterns")

func _exit_tree() -> void:
	if EconGoal.late_goal == goal:
		EconGoal.late_goal = Callable()

# ------------------------------------------------------------------ biomes

## Rows [first, last] of the biome lantern tier k lights: 1..4 the main world's Rustvein .. Cinder
## Mantle, 5.. the deep world's bands (SliceDeepBands, lantern k lights the band behind Mandibles k+1).
static func band_rows(k: int) -> Vector2i:
	if k >= 5:
		var i := k - 5
		return Vector2i(int(SliceDeepBands.BANDS[i]["gate"]) + 2, SliceDeepBands.last_row(i))
	var g: Array = SliceWorld.GATES
	var y0 := int(g[k][0]) + 2
	var y1 := int(g[k + 1][0]) - 1 if k + 1 < g.size() else int(SliceDeepBands.BANDS[0]["gate"]) - 1
	return Vector2i(y0, y1)

static func lit_count() -> int:
	return 4 + SliceDeepBands.BANDS.size()

## Name of the biome lantern tier k (1-based) lights.
static func lit_name(k: int) -> String:
	if k <= 4:
		return EconUpgrades.LIT_NAMES[k - 1]
	return str(SliceDeepBands.BANDS[k - 5]["name"])

static func lit_short(k: int) -> String:
	if k <= 4:
		return SHORT[k - 1]
	return str(SliceDeepBands.BANDS[k - 5]["short"])

## Lantern tier lighting this row, or 0.
static func tier_of_row(row: int) -> int:
	for k in range(1, lit_count() + 1):
		var r := band_rows(k)
		if row >= r.x - 2 and row <= r.y:
			return k
	return 0

func is_lit_row(row: int) -> bool:
	var k := tier_of_row(row)
	return k > 0 and k <= _lit

# ------------------------------------------------------------------ purchases

func _on_bought(id: String) -> void:
	match id:
		"lanterns":
			_light_up()
		"pumps":
			MsgLine.say("Bore Pumps %s: water at the dig front is pumped away" % EconDraw.roman(Game.level("pumps")), MsgLine.HIGH, 3.0, UiColors.WATER, "check")
		"nursery":
			var n := 3 if Game.level("nursery") >= 3 else 2
			Game.emit_event("spawn_ants", {"count": n})
			MsgLine.say("Royal Nursery: eggs hatch x%s faster, %d more workers" % [EconShopCard._num(EconUpgrades.nursery_boost(Game.level("nursery"))), n], MsgLine.HIGH, 3.0, UiColors.CREAM, "up")
		"armour":
			var lv := Game.level("armour")
			MsgLine.say("Iron gate on the nest: raiders give up" if lv >= 3 else "Chitin Armour %s: guards beat raiders faster" % EconDraw.roman(lv), MsgLine.HIGH, 3.0, UiColors.PEACH, "check")

## A lantern tier bought: light every tier owned that is not lit yet.
func _light_up() -> void:
	var want := Game.level("lanterns")
	while _lit < want:
		_lit += 1
		var rows := band_rows(_lit)
		var col := EconUpgradeIcons.lantern_col(_lit)
		# lamps cascade on down the tunnels already dug there
		_place_lamps(rows, col, true)
		m.terrain.fog.thin_rows(rows.x - 2, rows.y, 0.45)
		var lk := SliceDeepGlow.look_of(rows.x + 4)
		if lk != "":
			glow.lit_boost[lk] = 0.6
		glow.refresh()
		var nm: String = lit_name(_lit)
		MsgLine.say("%s lit! Its hidden vaults glow on the map" % nm, MsgLine.HIGH, 3.4, col, "check")
	_update_beacons()

func _place_lamps(rows: Vector2i, col: Color, cascade: bool) -> void:
	var reach: Dictionary = m.js.reach()
	var fresh: Array[Vector2i] = []
	for c: Vector2i in reach:
		if c.y < rows.x - 2 or c.y > rows.y:
			continue
		if not world.is_open(c) or _mount(c) == 9:
			continue
		var key := Vector2i(c.x / LAMP_GRID, c.y / LAMP_GRID)
		if _lamp_keys.has(key):
			continue
		_lamp_keys[key] = true
		fresh.append(c)
	fresh.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y)
	for c in fresh:
		if lamps.size() >= MAX_LAMPS:
			break
		var delay := clampf(float(c.y - rows.x) * 0.03, 0.0, 3.0) if cascade else 0.0
		var side := _mount(c)
		var p := WorldData.cell_to_pos(c) + (Vector2(0, float(Tiles.TILE_SIZE) * 0.5 - 7.0) if side == 0 else Vector2(side * 2.5, -1.0))
		lamps.append({"p": p, "t": clock + delay, "col": col, "cell": c, "side": side})

## How a lamp hangs in an open cell: 0 on the floor, -1 / +1 on the wall to that side, 9 nowhere.
func _mount(c: Vector2i) -> int:
	if world.is_solid(c + Vector2i(0, 1)):
		return 0
	if world.is_solid(c + Vector2i(-1, 0)):
		return -1
	if world.is_solid(c + Vector2i(1, 0)):
		return 1
	return 9

## Lamps whose floor / wall was dug away (or whose cell filled in) go.
func _prune_lamps() -> void:
	var keep: Array[Dictionary] = []
	for l in lamps:
		var c: Vector2i = l.cell
		if world.is_open(c) and _mount(c) == int(l.side):
			keep.append(l)
		else:
			_lamp_keys.erase(Vector2i(c.x / LAMP_GRID, c.y / LAMP_GRID))
	lamps = keep

func _update_beacons() -> void:
	_beacons.clear()
	var pk: SlicePockets = m.pockets
	for i in pk.breaches.size():
		var b := pk.breaches[i]
		if b.is_open:
			continue
		var c := Vector2i(b.bounds.get_center())
		if bool(pk.infos[i].get("heart", false)) and Game.level("mandibles") >= SliceDeepBands.max_tier():
			_beacons.append(c)
		elif is_lit_row(c.y):
			_beacons.append(c)
	if m.minimap != null:
		m.minimap.beacons = _beacons

# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	clock += delta
	_tick_armour(delta)
	_pump_t -= delta
	if _pump_t <= 0.0:
		_pump_t = 0.25
		_tick_pumps()
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = 0.5
		_tick_slow()
	if _heart_t >= 0.0:
		_heart_t += delta
		if _heart_t > 3.0 and not _end_shown:
			_end_shown = true
			_ui.mouse_filter = Control.MOUSE_FILTER_STOP
	if _end_shown and not _end_closing:
		_end_a = minf(1.0, _end_a + delta * 3.0)
		if _heart_t > 22.0:
			_close_end()
	elif _end_closing:
		_end_a = maxf(0.0, _end_a - delta * 3.0)
	for d in _drops:
		d.v = d.v + Vector2(0, 160.0 * delta)
		d.p = d.p + d.v * delta
		d.t = d.t + delta
	_drops = _drops.filter(func(d: Dictionary) -> bool: return d.t < 0.6)
	if _world_pace.live(heart_open or Game.level("pumps") > 0 or not (lamps.is_empty() and _beacons.is_empty())):
		queue_redraw()
	if _pace.live((not _card.is_empty() and clock - float(_card.t) < CARD_T) or _end_a > 0.0):
		_ui.queue_redraw()

func _tick_slow() -> void:
	# lit dig front: faster digging
	var f: Vector2i = m._front
	EconUpgrades.set_dig_bonus(LIGHT_BONUS if (f.x >= 0 and is_lit_row(f.y)) else 1.0)
	m.brood.boost = EconUpgrades.nursery_boost(Game.level("nursery"))
	_lamp_t -= 0.5
	if _lamp_t <= 0.0 and _lit > 0:
		_lamp_t = 2.0
		_prune_lamps()
		for k in range(1, _lit + 1):
			_place_lamps(band_rows(k), EconUpgradeIcons.lantern_col(k), false)
	if Game.level("mandibles") >= 5 or _lit > 0:
		_update_beacons()

func _tick_pumps() -> void:
	var lv := Game.level("pumps")
	_pump_flow = 0.0
	var f: Vector2i = m._front
	if lv <= 0 or f.x < 0:
		return
	var sim: FluidSim = m.sim
	var up: int = [0, 4, 8, 40, 60, 90, 140][clampi(lv, 0, 6)]
	var side: int = [0, 3, 5, 9, 12, 16, 22][clampi(lv, 0, 6)]
	var budget := EconUpgrades.pump_rate(lv) * 0.25
	var cells: Array = []
	for y in range(f.y - up, f.y + 4):
		for x in range(f.x - side, f.x + side + 1):
			var c := Vector2i(x, y)
			if not world.in_bounds(c) or not world.is_open(c):
				continue
			var w := sim.water_at(c)
			if w > 0.02:
				cells.append([w, c])
	if cells.is_empty():
		return
	cells.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	for e: Array in cells:
		if budget <= 0.0:
			break
		var take := minf(float(e[0]), budget)
		sim.add_water(e[1], -take)
		budget -= take
		_pump_flow += take
	if _pump_flow > 0.05:
		if not _pump_said:
			_pump_said = true
			MsgLine.say("The pump drains the dig front", MsgLine.LOW, 2.4, UiColors.WATER, "check")
		var at := _pump_pos()
		for i in 3:
			_drops.append({"p": at + Vector2(6, -6), "v": Vector2(randf_range(20, 60), randf_range(-70, -30)), "t": 0.0})

## Where the pump sits: on the bore wall beside the front, a couple of tiles up.
func _pump_pos() -> Vector2:
	var f: Vector2i = m._front
	for dy in [2, 1, 3]:
		for dx in [-1, 1, -2, 2]:
			var c := f + Vector2i(dx, -dy)
			if world.is_solid(c) and world.is_open(c - Vector2i(signi(dx), 0)):
				return WorldData.cell_to_pos(c) - Vector2(float(signi(dx)) * Tiles.TILE_SIZE * 0.5, 0)
	return WorldData.cell_to_pos(f) + Vector2(-8, -18)

func _tick_armour(delta: float) -> void:
	var lv := Game.level("armour")
	var r: Variant = m.raider
	if lv <= 0 or r == null or not is_instance_valid(r):
		return
	var rd: JobsRaider = r
	if rd != _raider_seen:
		_raider_seen = rd
		_raider_t = 0.0
	_raider_t += delta
	if lv >= 3:
		# the iron gate: the beetle sniffs at it and turns back
		if _raider_t > 2.5 and (rd.state == JobsRaider.S.ADVANCE or rd.state == JobsRaider.S.EMERGE or rd.state == JobsRaider.S.FIGHT):
			rd.state = JobsRaider.S.LEAVE
			rd.call("_set_course", rd.burrow)
			MsgLine.say("The iron gate turns the raider back", MsgLine.NORMAL, 2.4, UiColors.PEACH, "check")
		return
	if rd.state == JobsRaider.S.FIGHT:
		var n := 0
		for a in m.js.ants:
			if a.job == JobsDef.GUARD and a.position.distance_to(rd.position) <= JobsRaider.REACH + 2.0:
				n += 1
		rd.hp -= JobsRaider.GUARD_DPS * n * (0.4 if lv == 1 else 1.0) * delta

# ------------------------------------------------------------------ goals

## EconGoal.late_goal: see the class comment.
func goal(ready_only: bool) -> Dictionary:
	var L := Game.level("lanterns")
	var reached: int = m._layer_i + (m.deep.reached() if m.deep != null else 0)
	if L < lit_count() and L < reached and EconUpgrades.is_open("lanterns"):
		var cost := EconUpgrades.next_cost("lanterns")
		var nm: String = lit_name(L + 1)
		var sh: String = lit_short(L + 1)
		if Game.can_afford(cost):
			return {"key": "light_ready%d" % L, "kind": "ready", "text": "Light the %s - %s!" % [nm, EconGoal.shop_hint],
				"short": "Lanterns ready: light %s" % sh, "prog": 1.0, "cost": cost, "upg": "lanterns", "lvl": L,
				"done": "%s lit!" % nm}
		if not ready_only:
			return {"key": "light%d" % L, "kind": "need", "text": "Light the %s" % nm, "short": "Light %s" % sh,
				"prog": _prog(cost), "cost": cost, "upg": "lanterns", "lvl": L, "done": "Enough to light %s!" % sh}
	if ready_only:
		return {}
	if not heart_open:
		var hc := Vector2i(SliceDeepBands.HEART_C)
		var top := int(SliceDeepBands.HEART_C.y - SliceDeepBands.HEART_R.y)
		var deep := maxi(m._front.y, SliceWorld.CAVE_FLOOR)
		var togo := maxf(0.0, Strata.meters(float(top - deep)))
		var g0 := int(SliceDeepBands.BANDS[SliceDeepBands.BANDS.size() - 1]["gate"])
		return {"key": "heart", "kind": "late", "text": "Reach the Heart of the Earth",
			"short": "The Heart: %.1f m to go" % togo if togo > 0.05 else "Break into the Heart!",
			"prog": clampf(float(deep - g0) / float(top - g0), 0.0, 1.0),
			"cell": hc, "done": "The Heart is open!", "done_if": func() -> bool: return heart_open}
	var pk: SlicePockets = m.pockets
	var total := 0
	var open := 0
	var near := Vector2i(-1, -1)
	var bd := INF
	for i in pk.breaches.size():
		if bool(pk.infos[i].get("heart", false)):
			continue
		total += 1
		var b := pk.breaches[i]
		if b.is_open:
			open += 1
			continue
		var c := Vector2i(b.bounds.get_center())
		var d := Vector2(c - m._front).length()
		if d < bd:
			bd = d
			near = c
	if open < total:
		return {"key": "vaults%d" % open, "kind": "late", "text": "Open every hidden vault: %d / %d" % [open, total],
			"short": "Vaults opened: %d / %d" % [open, total], "prog": float(open) / float(total), "cell": near,
			"done": "Vault opened!"}
	return {"key": "complete", "kind": "core", "text": "Colony complete! Dig where you like", "prog": 1.0, "done": "Done!"}

func _prog(cost: Dictionary) -> float:
	var have := 0.0
	var need := 0.0
	for k: String in cost:
		have += mini(Game.get_res(k), cost[k])
		need += cost[k]
	return have / maxf(need, 1.0)

# ------------------------------------------------------------------ arrival card + ending

## A new layer reached: a slim card under the top bar (left of the minimap), never over the dig face.
func arrive(title: String, line: String, accent: Color) -> void:
	_card = {"title": title, "line": line, "accent": accent, "t": clock}

func card_showing() -> bool:
	return (not _card.is_empty() and clock - float(_card.t) < CARD_T) or (_end_shown and _end_a > 0.0)

## The Heart of the Earth broken open: the ending.
func heart_reached() -> void:
	if heart_open:
		return
	heart_open = true
	_heart_t = 0.0
	var ups := 0
	for id in EconUpgrades.IDS:
		ups += Game.level(id)
	var pk: SlicePockets = m.pockets
	var vaults := 0
	for b in pk.breaches:
		vaults += 1 if b.is_open else 0
	_stats = {"time": m.time, "depth": Strata.meters(float(SliceDeepBands.HEART_C.y - SliceWorld.SURFACE)),
		"ants": m.js.ants.size(), "ups": ups, "vaults": vaults - 1, "vault_n": pk.breaches.size() - 1}
	m._caption = ["THE HEART!", "Your colony has reached the centre of the earth"]
	m._caption_t = 0.0
	MsgLine.clear()
	var hc := WorldData.cell_to_pos(Vector2i(SliceDeepBands.HEART_C))
	m._glide_to(hc, 1.7, 2.5)
	m.fx.sfx.play("fanfare", 0.8, 0.0)
	_update_beacons()

func _close_end() -> void:
	_end_closing = true
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MsgLine.say("Keep digging: open every hidden vault", MsgLine.NORMAL, 3.0, UiColors.HONEY, "check")

func _ui_input(e: InputEvent) -> void:
	if not _end_shown or _end_closing:
		return
	if (e is InputEventMouseButton and not e.pressed) or (e is InputEventScreenTouch and not e.pressed):
		if _heart_t > 4.2:
			_close_end()
	_ui.accept_event()

## The arrival card at rest. A line too long for it at the smallest print goes on below, and the card grows with it.
func arrival_box() -> Dictionary:
	var right: float = m.minimap.position.x - 10.0 if m.minimap != null else _ui.size.x - 12.0
	var room := right - 12.0 - 44.0
	var fs := EconDraw.fit(str(_card.line), UiType.BODY, room)
	var lines := GameSettings.wrap(str(_card.line), fs, room)
	var step := GameSettings.fs(fs) * 1.3
	return {"r": Rect2(12, top_h + 6.0, right - 12.0, 84 + (lines.size() - 1) * step), "lines": lines, "fs": fs, "step": step,
		"title_fs": EconDraw.fit(str(_card.title), UiType.LABEL, room)}

const END_TITLE := "THE HEART OF THE EARTH"
const END_LINE := "Your colony dug to the centre of the world"

## The ending's panel: in the middle of a low screen, and taller when its line takes two.
func ending_box() -> Dictionary:
	var w := _ui.size.x - 80.0
	var lines := GameSettings.wrap(END_LINE, UiType.LEAD, w - 40.0)
	var more := (lines.size() - 1) * 34.0
	return {"r": Rect2(40, clampf((_ui.size.y - 520.0 - more) * 0.5, 0.0, 330.0), w, 520.0 + more), "lines": lines, "more": more,
		"title_fs": EconDraw.fit(END_TITLE, UiType.TITLE, w - 40.0)}

func _draw_ui() -> void:
	var c := _ui
	var w := c.size.x
	if not _card.is_empty():
		var t := clock - float(_card.t)
		if t < CARD_T:
			var a := clampf(t / 0.25, 0.0, 1.0) * clampf((CARD_T - t) / 0.4, 0.0, 1.0)
			var box := arrival_box()
			var r: Rect2 = box.r
			r.position.y -= (1.0 - clampf(t / 0.25, 0.0, 1.0)) * 18.0
			var acc: Color = _card.accent
			EconDraw.panel(c, r, Color(UiColors.SHEET, 0.93 * a), UiShape.CARD, Color(acc, 0.9 * a), 3, 6)
			c.draw_rect(Rect2(r.position + Vector2(10, 12), Vector2(6, r.size.y - 24)), Color(acc, a))
			EconDraw.text(c, r.position + Vector2(28, 28), str(_card.title), box.title_fs, Color(acc.lightened(0.35), a), 5, Color(0, 0, 0, a))
			for i in box.lines.size():
				EconDraw.text(c, r.position + Vector2(28, 62 + i * box.step), box.lines[i], box.fs, Color(UiColors.TEXT, a), 3, Color(0, 0, 0, a))
	if _end_a > 0.0:
		var a2 := _end_a
		c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(UiColors.EDGE, 0.45 * a2))
		var end := ending_box()
		var r2: Rect2 = end.r
		var gold := UiColors.AMBER
		EconDraw.panel(c, r2, Color(UiColors.SHEET, 0.96 * a2), UiShape.SHEET, Color(gold, a2), 4, 12)
		var cx := w * 0.5
		var pulse := 0.5 + 0.5 * GameSettings.wave(clock * 3.0)
		c.draw_circle(Vector2(cx, r2.position.y + 92), 44.0 + 6.0 * pulse, Color(UiColors.AMBER, 0.25 * a2))
		c.draw_circle(Vector2(cx, r2.position.y + 92), 30.0, Color(UiColors.GOLD, a2))
		c.draw_circle(Vector2(cx, r2.position.y + 92), 18.0, Color(UiColors.TEXT, a2))
		EconDraw.text_c(c, Vector2(cx, r2.position.y + 178), END_TITLE, end.title_fs, Color(UiColors.HONEY, a2), 6, Color(0, 0, 0, a2))
		for i in end.lines.size():
			EconDraw.text_c(c, Vector2(cx, r2.position.y + 222 + i * 34), end.lines[i], UiType.LEAD, Color(UiColors.TEXT, a2), 4, Color(0, 0, 0, a2))
		var tm := float(_stats.get("time", 0.0))
		var lines := ["Depth  %.1f m" % float(_stats.get("depth", 0.0)),
			"Time  %d:%02d" % [int(tm) / 60, int(tm) % 60],
			"Ants  %d      Upgrades  %d" % [int(_stats.get("ants", 0)), int(_stats.get("ups", 0))],
			"Vaults opened  %d / %d" % [int(_stats.get("vaults", 0)), int(_stats.get("vault_n", 0))]]
		for i in lines.size():
			EconDraw.text_c(c, Vector2(cx, r2.position.y + 282 + end.more + i * 40), lines[i], UiType.LABEL, Color(UiColors.MINT, a2), 4, Color(0, 0, 0, a2))
		if _heart_t > 4.2:
			EconDraw.text_c(c, Vector2(cx, r2.end.y - 34), "Tap to keep digging", UiType.LEAD, Color(UiColors.HONEY, a2 * (0.6 + 0.4 * pulse)), 4, Color(0, 0, 0, a2))

# ------------------------------------------------------------------ world drawing (lamps, pump, beacons, heart)

func _view() -> Rect2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end)

func _draw() -> void:
	var v := _view().grow(40.0)
	# lamps: a little iron post with a glowing bulb (the light itself is SliceDeepGlow's)
	for l in lamps:
		var p: Vector2 = l.p
		if not v.has_point(p):
			continue
		var age: float = clock - float(l.t)
		if age < 0.0:
			continue
		var s := clampf(age / 0.3, 0.0, 1.0)
		var col: Color = l.col
		var side := int(l.side)
		if side != 0:
			# a wall lamp: an iron bracket out of the rock, the bulb hanging from it
			var wall := p + Vector2(side * 3.5, -4.0)
			var tip := p + Vector2(-side * 1.0, -4.0)
			draw_line(wall, tip, UiColors.RAISED, 1.6)
			draw_line(tip, tip + Vector2(0, 2.0 * s), UiColors.RAISED, 1.0)
			draw_circle(p, 2.9 * s, UiColors.INK)
			draw_circle(p, 2.1 * s, col.lightened(0.45))
			continue
		var foot := p + Vector2(0, 7)
		var hv := TerrainTex._hash(l.cell)
		if hv % 3 == 0:
			# a squat lantern set straight on the floor
			var lb := foot + Vector2(0, -3.0 * s)
			draw_rect(Rect2(lb - Vector2(2.6, 2.8) * s, Vector2(5.2, 5.6) * s), UiColors.INK)
			draw_rect(Rect2(lb - Vector2(1.6, 1.8) * s, Vector2(3.2, 3.6) * s), col.lightened(0.45))
			draw_line(lb + Vector2(-1.4, -3.4) * s, lb + Vector2(1.4, -3.4) * s, UiColors.RAISED, 1.2)
			continue
		var tall := 5.0 + float(hv % 5)   # posts of different heights
		draw_line(foot, foot + Vector2(0, -(tall - 2.0) * s), UiColors.RAISED, 1.6)
		draw_line(foot + Vector2(-2.2, 0), foot + Vector2(2.2, 0), UiColors.RAISED, 1.4)
		var b := foot + Vector2(0, -tall * s)
		draw_circle(b, 2.9 * s, UiColors.INK)
		draw_circle(b, 2.1 * s, col.lightened(0.45))
		draw_line(b + Vector2(0, -2.9 * s), b + Vector2(0, -4.0 * s), UiColors.RAISED, 1.2)
	# the pump on the bore wall: an iron box, a hose to the front, spray while it works
	if Game.level("pumps") > 0 and m._front.x >= 0:
		var pp := _pump_pos()
		if v.has_point(pp):
			var fp := WorldData.cell_to_pos(m._front) + Vector2(0, 4)
			draw_line(pp + Vector2(0, 4), fp, Color(0.2, 0.15, 0.12), 1.8)
			draw_rect(Rect2(pp + Vector2(-4, -5), Vector2(8, 10)), Color(0.12, 0.08, 0.06))
			draw_rect(Rect2(pp + Vector2(-3, -4), Vector2(6, 8)), UiColors.BRASS)
			var k := sin(clock * (14.0 if _pump_flow > 0.05 else 2.0))
			draw_line(pp + Vector2(0, -5), pp + Vector2(5, -8 + 2.0 * k), Color(0.2, 0.15, 0.12), 1.6)
			draw_circle(pp + Vector2(0, 0), 1.4, UiColors.WATER if _pump_flow > 0.05 else Color(0.4, 0.3, 0.25))
			for d in _drops:
				draw_circle(d.p, 1.3, Color(UiColors.WATER, 1.0 - d.t / 0.6))
	# vault beacons: a pulsing ring through the rock round each sealed vault in a lit layer
	var pa := 0.5 + 0.5 * GameSettings.wave(clock * 3.0)
	for c in _beacons:
		var wp := WorldData.cell_to_pos(c)
		if not v.grow(60.0).has_point(wp):
			continue
		var heart := c == Vector2i(SliceDeepBands.HEART_C)
		var rad := (90.0 if heart else 52.0) + 6.0 * pa
		var col := UiColors.AMBER if heart else UiColors.SHINE
		draw_arc(wp, rad, 0, TAU, 48, Color(col, 0.25 + 0.3 * pa), 2.5)
		draw_arc(wp, rad * 0.75, 0, TAU, 40, Color(col, 0.12 + 0.15 * pa), 1.5)
	# the opened Heart keeps glowing: golden motes rise out of it
	if heart_open:
		var hc := WorldData.cell_to_pos(Vector2i(SliceDeepBands.HEART_C))
		if v.grow(200.0).has_point(hc):
			for i in 40:
				var h1 := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
				var h2 := fposmod(sin(i * 78.233) * 12345.678, 1.0)
				var k2 := fposmod(h2 + clock * (0.08 + 0.05 * h1), 1.0)
				var p2 := hc + Vector2((h1 - 0.5) * SliceDeepBands.HEART_R.x * 2.0 * Tiles.TILE_SIZE, (0.6 - k2 * 1.6) * SliceDeepBands.HEART_R.y * Tiles.TILE_SIZE)
				draw_circle(p2, 1.6 + h1 * 1.4, Color(UiColors.HONEY, 0.8 * (1.0 - k2)))
