class_name ThreatDirector
extends Node
## Runs every band's threat (BandThreat, scripts/threats/band_threat.gd) in the main game.
## Created by scripts/main.gd with one line: ThreatDirector.attach(self)
##
## ==================================== HOW TO ADD A THREAT (builders B, C) ===================================
## 1. Create scripts/threats/tNN_<name>.gd with `extends BandThreat` (no class_name needed). Its file name
##    must be the one listed for its tier in FILES below (change only YOUR tier's line if you want another
##    name). The director loads it when the colony's deepest tunnel comes within LEAD rows of the band, so
##    there is nothing else to register. (Or, from any code: ThreatDirector.register(tier, script).)
## 2. In _init(): set id, band_tier, title, blurb, answers ([{kind, name, how, where?}]). kind is one of
##    "upgrade" / "build" / "caste" / "tactic"; `where` defaults to Menu > Shop / Menu > Build / ...
## 3. setup(main) once (call super.setup(main)), then tick(dt) every frame while the colony is near or in
##    the band (`active`). Draw in the world with _draw() (the threat IS a Node2D in the world; call
##    queue_redraw()). Call ThreatDirector.announce(self) at the telegraph: the first time, the player gets
##    the THREAT CARD (title, what it does, the answers and where to get them). status() feeds the chip.
## 4. Buildable answers: ThreatDirector.add_build(id, label, icon, cost, can_place, place, draw, desc, tier)
##      icon       Callable(ci: CanvasItem, centre: Vector2, size: float) or a short String glyph
##      cost       {"stone": 12, ...} paid from Game resources on the confirming tap
##      can_place  Callable(cell: Vector2i) -> String ("" = ok, else the reason shown) or bool
##      place      Callable(cell: Vector2i) -> Dictionary: the build's data (or null / false = refused)
##      draw       Callable(ci: CanvasItem, cell: Vector2i, data: Dictionary): draws in world coords; the
##                 preview ghost is drawn with data {"ghost": true, "ok": bool}
##      tier       the band whose threat unlocks it in the Build sheet (0 = always listed)
##    The player picks it in Menu > Build, taps a spot (ghost preview), taps it again (built, paid).
##    ThreatDirector.placed(id) lists what stands: [{id, cell, data}]; remove_placed(entry) takes one away.
## 5. Shop upgrades: scripts/economy/upgrade_defs.gd (IDS + DEFS + NEEDS_MANDIBLES), icon via
##    EconUpgradeIcons.custom[id] = Callable(ci, c, s, lvl, a). Read Game.level(id) in your threat.
## 6. Slowing / weakening ants: ThreatDirector.slow(ant, "my_key", speed_k, dig_k) (1, 1 clears). The
##    director multiplies every threat's factors and restores the ant's own stats when all are cleared.
## Nothing is saved (the game has no save).
## ===========================================================================================================

const FILES := {
	1: "res://scripts/threats/t01_storms.gd",
	2: "res://scripts/threats/t02_beetles.gd",
	3: "res://scripts/threats/t03_resin.gd",
	4: "res://scripts/threats/t04_spores.gd",
	5: "res://scripts/threats/t05_lava.gd",
	6: "res://scripts/threats/t06_caveins.gd",
	7: "res://scripts/threats/t07_mites.gd",
	8: "res://scripts/threats/t08_breaches.gd",
	9: "res://scripts/threats/t09_brine.gd",
	10: "res://scripts/threats/t10_gas.gd",
	11: "res://scripts/threats/t11_heat.gd",
	12: "res://scripts/threats/t12_rockbursts.gd",
	13: "res://scripts/threats/t13_ironrain.gd",
	14: "res://scripts/threats/t14_drift.gd",
	15: "res://scripts/threats/t15_quakes.gd",
}
const LEAD := 30            ## rows above a band at which its threat is created (its telegraph can start)
const TRAIL := 80           ## rows below a band's floor where its threat still ticks (then it sleeps)
const KIND_COL := {"upgrade": Color("f2c544"), "build": Color("86d46b"), "caste": Color("ff9a6a"), "tactic": Color("8fd0ff")}
const KIND_TAG := {"upgrade": "SHOP", "build": "BUILD", "caste": "JOB", "tactic": "TACTIC"}
const KIND_WHERE := {"upgrade": "Menu > Shop", "build": "Menu > Build", "caste": "Job cards / Menu > Evolve", "tactic": ""}

static var inst: ThreatDirector
static var speed := 1.0     ## dev aid (--threat-speed=4): threats tick this much faster, for screenshots
static var only := 0        ## dev aid (--threat-only=3): run just that band's threat (clean screenshots)
static var _registry := {}  ## tier -> Script (register())
static var BUILDS := {}     ## id -> {id, label, icon, cost, can_place, place, draw, desc, tier}
static var _build_order: Array[String] = []

var m: Node                 ## main.gd
var world: WorldData
var layer: Node2D           ## world-space layer (under the ants): threats + builds draw here
var ui: Control             ## screen-space: card, chip, build sheet, placing bar
var threats := {}           ## tier -> BandThreat
var known := {}             ## tier -> true once its card was shown
var placed_list: Array = [] ## [{id, cell, data}]
var _deepest := 0
var _scan_t := 0.0
var _slow := {}             ## Ant -> {key: [speed_k, dig_k]}
var _base := {}             ## Ant -> [speed, dig] before any threat touched it
var _t := 0.0
# card
var _card_q: Array = []     ## BandThreat waiting for their card
var _card: BandThreat = null
var _card_t := 0.0
var _card_a := 0.0
# build sheet / placing
var _sheet := false
var _sheet_a := 0.0
var _arm := ""              ## build id being placed
var _ghost := Vector2i(-1, -1)
var _ghost_why := ""
var _touch := -1
var _touch_start := Vector2.ZERO
var _touch_moved := false
var _swallow := {}          ## touch index -> true (that finger's gesture belongs to the threat UI)
var _flash := {}            ## placed entry -> time built (pop-in)
var _sheet_scroll := 0.0    ## px the build list is scrolled (a finger drag scrolls it)
var _sheet_frame := -100    ## frame the sheet opened (the Menu tap that opened it is still in flight)
const ROW_H := 112.0

# ------------------------------------------------------------------ static API

static func attach(main: Node) -> ThreatDirector:
	var d := ThreatDirector.new()
	d.name = "Threats"
	main.add_child(d)   # last child: its _input sees touches before the strike / jobs input
	d.setup(main)
	return d

static func register(tier: int, script: Script) -> void:
	_registry[tier] = script

static func add_build(id: String, label: String, icon: Variant, cost: Dictionary, can_place: Callable,
		place: Callable, draw: Callable, desc := "", tier := 0) -> void:
	if not BUILDS.has(id):
		_build_order.append(id)
	BUILDS[id] = {"id": id, "label": label, "icon": icon, "cost": cost, "can_place": can_place, "place": place,
		"draw": draw, "desc": desc, "tier": tier}

static func placed(id: String) -> Array:
	if inst == null:
		return []
	return inst.placed_list.filter(func(p: Dictionary) -> bool: return p.id == id)

static func remove_placed(entry: Dictionary) -> void:
	if inst != null:
		inst.placed_list.erase(entry)

static func announce(t: BandThreat) -> void:
	if inst == null or inst.known.has(t.band_tier):
		return
	inst.known[t.band_tier] = true
	inst._card_q.append(t)

static func say(text: String, pri := MsgLine.HIGH, col := Color("ffb08a"), icon := "info", secs := 3.0) -> void:
	MsgLine.say(text, pri, secs, col, icon)

static func slow(a: Ant, key: String, speed_k := 1.0, dig_k := 1.0) -> void:
	if inst == null or a == null or not is_instance_valid(a):
		return
	if is_equal_approx(speed_k, 1.0) and is_equal_approx(dig_k, 1.0):
		if inst._slow.has(a):
			(inst._slow[a] as Dictionary).erase(key)
		return
	if not inst._slow.has(a):
		inst._slow[a] = {}
		inst._base[a] = [float(a.stats.speed), float(a.stats.dig)]
	inst._slow[a][key] = [speed_k, dig_k]

## The ant's own speed (before any threat slowed it).
static func base_speed(a: Ant) -> float:
	if inst != null and inst._base.has(a):
		return float(inst._base[a][0])
	return float(a.stats.speed)

static func deepest() -> int:
	return inst._deepest if inst != null else 0

## Rows [top, bottom] of band `tier` (1 Rootweave .. 15 Heart).
static func band_rows(tier: int) -> Vector2i:
	if tier <= 1:
		return Vector2i(SliceWorld.SURFACE, SliceWorld.DEEP_BAND - 1)
	return SliceLateGame.band_rows(tier - 1)

## Screen point of a world position (for threats' own screen-space hints).
static func to_screen(p: Vector2) -> Vector2:
	if inst == null:
		return p
	return inst.get_viewport().get_canvas_transform() * p

## Is the world point on screen (inside the play view)?
static func on_screen(p: Vector2, margin := 0.0) -> bool:
	var s := to_screen(p)
	var vs := inst.get_viewport().get_visible_rect().size
	return s.x > -margin and s.x < vs.x + margin and s.y > -margin and s.y < vs.y + margin

# ------------------------------------------------------------------ setup / tick

func setup(main: Node) -> void:
	inst = self
	m = main
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--threat-speed="):
			speed = float(a.trim_prefix("--threat-speed="))
		elif a.begins_with("--threat-only="):
			only = int(a.trim_prefix("--threat-only="))
	world = main.world
	layer = Node2D.new()
	layer.name = "ThreatLayer"
	main.add_child(layer)
	main.move_child(layer, main.colony.get_index())   # over the terrain, under the ants
	layer.draw.connect(_draw_world)
	var cl := CanvasLayer.new()
	cl.layer = 18
	add_child(cl)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.draw.connect(_draw_ui)
	cl.add_child(ui)
	world.tile_dug.connect(func(c: Vector2i, _o: int) -> void: _deepest = maxi(_deepest, c.y))
	m.menu.chosen.connect(func(id: String) -> void:
		if id == "build":
			open_sheet())
	MsgLine.add_hold(func() -> bool: return _card != null or _sheet)

func _exit_tree() -> void:
	if inst == self:
		inst = null

func _script_for(tier: int) -> Script:
	if _registry.has(tier):
		return _registry[tier]
	var p: String = FILES.get(tier, "")
	if p != "" and ResourceLoader.exists(p):
		return load(p)
	return null

func _scan() -> void:
	if m._front.x >= 0:
		_deepest = maxi(_deepest, m._front.y)
	for tier in range(1, 16):
		if threats.has(tier):
			continue
		var r := band_rows(tier)
		if _deepest < r.x - LEAD:
			break
		var s := _script_for(tier) if (only == 0 or only == tier) else null
		threats[tier] = null   # tried (a missing file is not retried)
		if s == null or not s.can_instantiate():
			continue   # (a threat file that does not parse is skipped, not fatal)
		var t: BandThreat = s.new()
		if t == null:
			continue
		if t.band_tier == 0:
			t.band_tier = tier
		t.name = "Threat%d" % tier
		layer.add_child(t)
		t.setup(m)
		threats[tier] = t

func _process(dt: float) -> void:
	_t += dt
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 0.5
		_scan()
	for tier: int in threats:
		var t: BandThreat = threats[tier]
		if t == null:
			continue
		var r := t.rows()
		if r == Vector2i.ZERO:
			r = band_rows(tier)
		t.active = _deepest >= r.x - LEAD and _deepest <= r.y + TRAIL
		if t.active:
			t.tick(dt * speed)
	_apply_slow()
	_tick_card(dt)
	_sheet_a = move_toward(_sheet_a, 1.0 if _sheet else 0.0, dt * 6.0)
	if _arm != "" and (m.menu.is_open() or m.econ.shop.is_open()):
		disarm()
	if _arm != "" or _sheet:   # picking / placing: the camera stays where the player put it (no glide back)
		m._hands_off = 0.0
		m._return_t = -1.0
		m._cam_goal = Vector2(-1, -1)
	# the Build button in the Menu says what it holds (main rebuilds menu.info every 0.4 s, before us)
	var info: Dictionary = m.menu.info
	if not info.has("build"):
		var n := _open_builds().size()
		info["build"] = {"sub": ("%d threat answer%s to place" % [n, "" if n == 1 else "s"]) if n > 0 else "Answers to threats", "badge": false}
	layer.queue_redraw()
	ui.queue_redraw()

func _apply_slow() -> void:
	for key in _slow.keys():
		if not is_instance_valid(key):
			_slow.erase(key)
			_base.erase(key)
			continue
		var a: Ant = key
		var f: Dictionary = _slow[a]
		var b: Array = _base[a]
		var sk := 1.0
		var dk := 1.0
		for k: String in f:
			sk *= float(f[k][0])
			dk *= float(f[k][1])
		a.stats.speed = float(b[0]) * sk
		a.stats.dig = float(b[1]) * dk
		if f.is_empty():
			_slow.erase(a)
			_base.erase(a)

# ------------------------------------------------------------------ card

func _tick_card(dt: float) -> void:
	if _card == null and not _card_q.is_empty() and not Economy.is_staging() and not m.econ.shop.is_open() and not m.menu.is_open():
		_card = _card_q.pop_front()
		_card_t = 0.0
		m.fx.sfx.play("clink", 0.7, -4.0)
	if _card != null:
		_card_t += dt
		_card_a = move_toward(_card_a, 1.0, dt * 5.0)
		# the scripted players read it for a few seconds; a person taps it away (or it goes after 30 s)
		var limit := 5.0 if (Game.autoplay or OS.get_cmdline_user_args().has("--pacing-bot")) else 30.0
		if _card_t > limit:
			_card = null
	else:
		_card_a = 0.0

func card_showing() -> bool:
	return _card != null

func show_card(t: BandThreat) -> void:
	if t != null and _card != t and not _card_q.has(t):
		_card_q.push_front(t)

func _wrap(s: String, fs: int, w: float) -> Array[String]:
	var out: Array[String] = []
	var line := ""
	for word in s.split(" "):
		var tt := word if line == "" else line + " " + word
		if line != "" and EconDraw.text_width(tt, fs) > w:
			out.append(line)
			line = word
		else:
			line = tt
	if line != "":
		out.append(line)
	return out

func _card_layout(t: BandThreat, w: float) -> Dictionary:
	var blurb := _wrap(t.blurb, 25, w - 72)
	var rows: Array = []
	var h := 118.0 + blurb.size() * 32.0 + 22.0
	for a: Dictionary in t.answers:
		var how := str(a.get("how", ""))
		var where := str(a.get("where", KIND_WHERE.get(str(a.get("kind", "")), "")))
		var lines := _wrap(how + ((" (" + where + ")") if where != "" else ""), 21, w - 72 - 112)
		rows.append({"a": a, "lines": lines})
		h += 40.0 + lines.size() * 26.0 + 8.0
	h += 64.0
	return {"blurb": blurb, "rows": rows, "h": h}

func _draw_card(c: Control) -> void:
	var t := _card
	var vs := c.size
	var k := _card_a * _card_a * (3.0 - 2.0 * _card_a)
	c.draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.45 * k))
	var w := vs.x - 48.0
	var lay := _card_layout(t, w)
	var h: float = lay.h
	var r := Rect2(24, maxf(m.TOP_H + 16.0, (vs.y - JobsBar.PANEL_H - h) * 0.5 + 20.0) + (1.0 - k) * 40.0, w, h)
	var acc := t.accent()
	EconDraw.panel(c, r, Color(0.08, 0.05, 0.04, 0.97 * k), 24, Color(acc, k), 4, 12)
	c.draw_circle(r.position + Vector2(56, 58), 36, Color(acc, 0.22 * k))
	t.draw_icon(c, r.position + Vector2(56, 58), 50)
	EconDraw.text(c, r.position + Vector2(104, 40), "NEW THREAT", 21, Color(acc.lightened(0.3), k), 3)
	EconDraw.text(c, r.position + Vector2(104, 76), t.title, 36, Color(1, 0.95, 0.86, k), 5)
	var y := r.position.y + 128.0
	for l: String in lay.blurb:
		EconDraw.text(c, Vector2(r.position.x + 36, y), l, 25, Color(1, 0.9, 0.78, k), 4)
		y += 32.0
	y += 8.0
	EconDraw.text(c, Vector2(r.position.x + 36, y), "Ways to answer it:", 23, Color(0.8, 1, 0.7, k), 3)
	y += 30.0
	for row: Dictionary in lay.rows:
		var a: Dictionary = row.a
		var kind := str(a.get("kind", "tactic"))
		var kc: Color = KIND_COL.get(kind, Color.WHITE)
		var tag: String = KIND_TAG.get(kind, kind.to_upper())
		var tr := Rect2(r.position.x + 36, y, 100, 32)
		EconDraw.panel(c, tr, Color(kc, 0.25 * k), 10, Color(kc, k), 2)
		EconDraw.text_c(c, tr.get_center() + Vector2(0, 1), tag, 18, Color(kc.lightened(0.4), k), 3)
		EconDraw.text(c, Vector2(tr.end.x + 12, y + 16), str(a.get("name", "")), 25, Color(1, 0.96, 0.88, k), 4)
		y += 40.0
		for l: String in row.lines:
			EconDraw.text(c, Vector2(tr.end.x + 12, y + 8), l, 21, Color(0.9, 0.86, 0.8, k), 3)
			y += 26.0
		y += 8.0
	EconDraw.text_c(c, Vector2(r.get_center().x, r.end.y - 28), "Tap to continue", 22, Color(acc.lightened(0.35), (0.6 + 0.4 * sin(_t * 4.0)) * k), 3)

# ------------------------------------------------------------------ the threat chip (bottom-left)

func _chip_threat() -> BandThreat:
	var best: BandThreat = null
	var bu := -1.0
	for tier: int in threats:
		var t: BandThreat = threats[tier]
		if t == null or not t.active or t.status() == "":
			continue
		if t.urgency() > bu:
			bu = t.urgency()
			best = t
	return best

func _chip_rect() -> Rect2:
	var vs := ui.size
	return Rect2(12, vs.y - JobsBar.PANEL_H - 158.0 - 76.0, 64, 64)

func _draw_chip(c: Control) -> void:
	var t := _chip_threat()
	if t == null or _card != null or _sheet:
		return
	var r := _chip_rect()
	var acc := t.accent()
	var u := clampf(t.urgency(), 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_t * (3.0 + 5.0 * u))
	var txt := t.status()
	var tw := EconDraw.text_width(txt, 22)
	var pill := Rect2(r.position.x + 30, r.position.y + 10, 54 + tw, 44)
	EconDraw.panel(c, pill, Color(0.07, 0.05, 0.04, 0.85), 22, Color(acc, 0.55 + 0.45 * u * pulse), 2)
	EconDraw.text(c, Vector2(pill.position.x + 42, pill.get_center().y), txt, 22, Color(1, 0.94, 0.86), 3)
	EconDraw.panel(c, r, Color(0.1, 0.06, 0.05, 0.95), 32, Color(acc, 0.7 + 0.3 * pulse * u), 3, 4)
	t.draw_icon(c, r.get_center(), 40)

# ------------------------------------------------------------------ build sheet / placing

func _open_builds() -> Array[String]:
	var out: Array[String] = []
	for id in _build_order:
		var tier := int(BUILDS[id].tier)
		if tier == 0 or known.has(tier) or threats.get(tier) != null:
			out.append(id)
	return out

## What the Build sheet lists: the builds of the threats the colony is in now first (deepest band
## first), then the older ones. Only builds whose threat has appeared are listed.
func _sheet_ids() -> Array[String]:
	var open := _open_builds()
	var now: Array[String] = []
	var old: Array[String] = []
	for id in open:
		var t: BandThreat = threats.get(int(BUILDS[id].tier))
		if int(BUILDS[id].tier) == 0 or (t != null and t.active):
			now.append(id)
		else:
			old.append(id)
	var by_tier := func(a: String, b: String) -> bool:
		var ta := int(BUILDS[a].tier)
		var tb := int(BUILDS[b].tier)
		return ta > tb if ta != tb else _build_order.find(a) < _build_order.find(b)
	now.sort_custom(by_tier)
	old.sort_custom(by_tier)
	return now + old

func open_sheet() -> void:
	_sheet = true
	_sheet_scroll = 0.0
	_touch = -1
	_sheet_frame = Engine.get_process_frames()
	disarm()

func close_sheet() -> void:
	_sheet = false

func is_busy() -> bool:
	return _sheet or _card != null or _arm != ""

func arm(id: String) -> void:
	_arm = id
	_ghost = Vector2i(-1, -1)
	_ghost_why = ""
	_sheet = false
	MsgLine.say("%s: tap a spot, then tap it again to build" % BUILDS[id].label, MsgLine.HIGH, 3.0, KIND_COL.build, "info")

func disarm() -> void:
	_arm = ""
	_ghost = Vector2i(-1, -1)

func _sheet_rect() -> Rect2:
	var vs := ui.size
	var n := maxi(1, _sheet_ids().size())
	var room: float = vs.y - JobsBar.PANEL_H - float(m.TOP_H) - 40.0
	var h := minf(96.0 + n * ROW_H + 20.0, room)
	return Rect2(14, vs.y - JobsBar.PANEL_H - h - 8.0, vs.x - 28, h)

## The list area inside the sheet (rows scroll inside it).
func _list_rect() -> Rect2:
	var r := _sheet_rect()
	return Rect2(r.position.x, r.position.y + 78, r.size.x, r.size.y - 78 - 12)

func _scroll_max() -> float:
	return maxf(0.0, _sheet_ids().size() * ROW_H + 6.0 - _list_rect().size.y)

func _row_rect(i: int) -> Rect2:
	var r := _sheet_rect()
	return Rect2(r.position.x + 14, r.position.y + 84 + i * ROW_H - _sheet_scroll, r.size.x - 28, 102)

func _bar_rect() -> Rect2:
	var vs := ui.size
	return Rect2(14, vs.y - JobsBar.PANEL_H - 102.0, vs.x - 28, 88)

func _x_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.end.x - 88, b.position.y + 4, 80, 80)

func _draw_sheet(c: Control) -> void:
	var k := _sheet_a * _sheet_a * (3.0 - 2.0 * _sheet_a)
	c.draw_rect(Rect2(0, 0, c.size.x, c.size.y - JobsBar.PANEL_H), Color(0, 0, 0, 0.35 * k))
	var r := _sheet_rect()
	c.draw_set_transform(Vector2(0, (1.0 - k) * 60.0))
	EconDraw.panel(c, r, Color(0.08, 0.06, 0.05, 0.96 * k), 22, Color(0.55, 0.85, 0.45, 0.6 * k), 3, 8)
	EconDraw.text(c, r.position + Vector2(22, 40), "Build", 30, Color(1, 0.94, 0.82, k), 4)
	EconDraw.text(c, r.position + Vector2(118, 42), "answers to the threats down here", 21, Color(0.75, 0.9, 0.65, k), 3)
	var ids := _sheet_ids()
	if ids.is_empty():
		EconDraw.text(c, r.position + Vector2(30, 130), "Nothing to build yet: answers appear with each threat", 22, Color(1, 1, 1, 0.6 * k), 3)
	var lr := _list_rect()
	for i in ids.size():
		var id: String = ids[i]
		var d: Dictionary = BUILDS[id]
		var rr := _row_rect(i)
		if rr.end.y < lr.position.y - 2 or rr.position.y > lr.end.y + 2:
			continue
		if rr.position.y < lr.position.y - 2 or rr.end.y > lr.end.y + 2:
			continue   # (only whole rows are drawn: the list scrolls by a finger drag)
		var ok := true
		var afford := Game.can_afford(d.cost)
		var bc: Color = KIND_COL.build if ok and afford else Color(0.6, 0.55, 0.5)
		EconDraw.panel(c, rr, Color(bc, (0.14 if ok else 0.06) * k), 18, Color(bc, (0.8 if ok and afford else 0.35) * k), 2)
		var ic := rr.position + Vector2(50, rr.size.y * 0.5)
		c.draw_circle(ic, 34, Color(0, 0, 0, 0.35 * k))
		_draw_icon(c, d.icon, ic, 48, k if ok else 0.4 * k)
		EconDraw.text(c, rr.position + Vector2(100, 32), str(d.label), 27, Color(1, 0.96, 0.88, k if ok else 0.5 * k), 4)
		var sub := str(d.desc) if ok else "Unlocks when its threat appears"
		EconDraw.text(c, rr.position + Vector2(100, 70), sub, 20, Color(0.85, 0.85, 0.78, (0.9 if ok else 0.5) * k), 3)
		# cost chips, right-aligned
		var x := rr.end.x - 14
		var keys: Array = d.cost.keys()
		keys.reverse()
		for res: String in keys:
			var n := int(d.cost[res])
			var s := str(n)
			var cw := 44.0 + EconDraw.text_width(s, 22)
			x -= cw
			var have := Game.get_res(res) >= n
			EconIcons.draw(c, res, Vector2(x + 16, rr.position.y + 32), 26, 0.0, k)
			EconDraw.text(c, Vector2(x + 32, rr.position.y + 32), s, 22, Color(1, 1, 1, k) if have else Color(1, 0.5, 0.4, k), 3)
			x -= 6
	if _scroll_max() > 0.0:   # a scroll hint: a slim bar on the right edge
		var f := _sheet_scroll / _scroll_max()
		var bh := lr.size.y * lr.size.y / (lr.size.y + _scroll_max())
		c.draw_rect(Rect2(r.end.x - 8, lr.position.y + (lr.size.y - bh) * f, 4, bh), Color(0.6, 0.9, 0.5, 0.6 * k))
	c.draw_set_transform(Vector2.ZERO)

func _draw_icon(c: CanvasItem, icon: Variant, at: Vector2, s: float, a := 1.0) -> void:
	if icon is Callable and (icon as Callable).is_valid():
		(icon as Callable).call(c, at, s)
	else:
		EconDraw.text_c(c, at, str(icon), int(s * 0.6), Color(1, 1, 1, a), 3)

func _draw_bar(c: Control) -> void:
	var d: Dictionary = BUILDS[_arm]
	var b := _bar_rect()
	EconDraw.panel(c, b, Color(0.07, 0.06, 0.04, 0.93), 20, Color(KIND_COL.build, 0.85), 3, 6)
	_draw_icon(c, d.icon, b.position + Vector2(46, 44), 46)
	EconDraw.text(c, b.position + Vector2(86, 28), str(d.label), 25, Color(1, 0.96, 0.88), 4)
	var line := "Tap a spot to preview it" if _ghost.x < 0 else ("Tap the ghost again to build" if _ghost_why == "" else _ghost_why)
	EconDraw.text(c, b.position + Vector2(86, 62), line, 21, Color(0.85, 1, 0.7) if _ghost_why == "" else Color(1, 0.6, 0.5), 3)
	var x := _x_rect()
	EconDraw.panel(c, x.grow(-8), Color(0.3, 0.12, 0.1, 0.9), 16, Color(1, 0.6, 0.5, 0.8), 2)
	c.draw_line(x.get_center() + Vector2(-14, -14), x.get_center() + Vector2(14, 14), Color.WHITE, 5)
	c.draw_line(x.get_center() + Vector2(14, -14), x.get_center() + Vector2(-14, 14), Color.WHITE, 5)
	# cost, left of the X
	var cx := x.position.x - 8
	for res: String in d.cost:
		var s := str(int(d.cost[res]))
		var cw := 40.0 + EconDraw.text_width(s, 21)
		cx -= cw
		EconIcons.draw(c, res, Vector2(cx + 14, b.position.y + 28), 22)
		EconDraw.text(c, Vector2(cx + 28, b.position.y + 28), s, 21, Color.WHITE if Game.get_res(res) >= int(d.cost[res]) else Color(1, 0.5, 0.4), 3)

func _try_place(cell: Vector2i) -> void:
	var d: Dictionary = BUILDS[_arm]
	if _ghost.x >= 0 and absi(cell.x - _ghost.x) <= 1 and absi(cell.y - _ghost.y) <= 1:
		# second tap on the ghost: build it
		if _ghost_why != "":
			MsgLine.say(_ghost_why, MsgLine.HIGH, 2.0, Color("ff8a70"), "lock")
			return
		if not Game.can_afford(d.cost):
			var miss := EconUpgrades.missing(d.cost)
			MsgLine.say("Need " + ", ".join(miss.keys().map(func(k): return "%d %s" % [miss[k], k])), MsgLine.HIGH, 2.4, Color("ff8a70"), "lock")
			return
		var data: Variant = d.place.call(_ghost)
		if data == null or (data is bool and not data):
			MsgLine.say("Can't build there", MsgLine.HIGH, 2.0, Color("ff8a70"), "lock")
			return
		Game.spend(d.cost)
		var e := {"id": _arm, "cell": _ghost, "data": data if data is Dictionary else {}}
		placed_list.append(e)
		_flash[e] = _t
		m.fx.sfx.play("clink", 1.0, -2.0)
		m.fx.punch(0.25, Vector2(0, 2))
		MsgLine.say("%s built" % d.label, MsgLine.HIGH, 2.2, KIND_COL.build, "check")
		Game.emit_event("threat_build", {"id": _arm, "cell": _ghost})
		disarm()
		return
	_ghost = cell
	var why: Variant = d.can_place.call(cell)
	_ghost_why = ("" if why else "Can't build there") if why is bool else str(why)

## Place a build without the tool (scripted players): preview + confirm in one call. "" = built.
func place_now(id: String, cell: Vector2i) -> String:
	if not BUILDS.has(id):
		return "no such build"
	_arm = id
	_ghost = Vector2i(-1, -1)
	_try_place(cell)
	var why := _ghost_why
	_try_place(cell)
	var ok := _arm == ""
	disarm()
	return "" if ok else (why if why != "" else "not built")

func _draw_world() -> void:
	var c := layer
	for e: Dictionary in placed_list:
		var d: Dictionary = BUILDS.get(e.id, {})
		if d.is_empty():
			continue
		var age := _t - float(_flash.get(e, -9.0))
		if age < 0.4:
			var s := 1.0 + 0.25 * sin(age / 0.4 * PI)
			var p := WorldData.cell_to_pos(e.cell)
			c.draw_set_transform(p - p * s, 0.0, Vector2(s, s))
		d.draw.call(c, e.cell, e.data)
		c.draw_set_transform(Vector2.ZERO)
	if _arm != "" and _ghost.x >= 0:
		var ok := _ghost_why == ""
		BUILDS[_arm].draw.call(c, _ghost, {"ghost": true, "ok": ok})
		var p := WorldData.cell_to_pos(_ghost)
		var col := Color(0.55, 1, 0.45, 0.6 + 0.3 * sin(_t * 6.0)) if ok else Color(1, 0.4, 0.3, 0.8)
		c.draw_arc(p, 16.0, 0, TAU, 24, col, 1.6)

func _draw_ui() -> void:
	var c := ui
	if _sheet_a > 0.0:
		_draw_sheet(c)
	if _arm != "":
		_draw_bar(c)
	_draw_chip(c)
	if _card != null:
		_draw_card(c)

# ------------------------------------------------------------------ input

func _world_at(p: Vector2) -> Vector2i:
	return WorldData.pos_to_cell(get_viewport().get_canvas_transform().affine_inverse() * p)

func _in_view(p: Vector2) -> bool:
	return p.y > m.TOP_H and p.y < ui.size.y - JobsBar.PANEL_H

func _input(e: InputEvent) -> void:
	# emulated mouse events of a touch we own never reach the GUI underneath
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and (_card != null or _sheet or not _swallow.is_empty()):
		get_viewport().set_input_as_handled()
		return
	if e is InputEventScreenDrag:
		if _swallow.has(e.index):
			get_viewport().set_input_as_handled()
			if _sheet and e.index == _touch:
				if e.position.distance_to(_touch_start) > 16.0:
					_touch_moved = true
				if _touch_moved:
					_sheet_scroll = clampf(_sheet_scroll - e.relative.y, 0.0, _scroll_max())
			if e.index == _touch and _arm != "":
				if e.position.distance_to(_touch_start) > 16.0:
					_touch_moved = true
				if _touch_moved:   # one finger pans the view while placing
					m.cam.position -= e.relative / m.cam.zoom
					m.cam.clamp_to_bounds()
		return
	if not (e is InputEventScreenTouch):
		return
	var p: Vector2 = e.position
	if e.pressed:
		if _card != null:
			_own(e)
			return
		if _sheet:
			_own(e)
			# (the touch of the Menu tap that opened the sheet arrives after it opened: not a pick)
			_touch = e.index if Engine.get_process_frames() - _sheet_frame > 2 else -1
			_touch_start = p
			_touch_moved = false
			return
		if _arm != "":
			if _x_rect().has_point(p) or _bar_rect().has_point(p):
				_own(e)
				return
			if _in_view(p):
				_own(e)
				_touch = e.index
				_touch_start = p
				_touch_moved = false
				return
			return
		if _chip_threat() != null and _chip_rect().grow(6).has_point(p):
			_own(e)
			return
	else:
		if not _swallow.has(e.index):
			return
		_swallow.erase(e.index)
		get_viewport().set_input_as_handled()
		if _card != null:
			if _card_t > 0.25:
				_card = null
			return
		if _sheet:
			var mine: bool = e.index == _touch   # (the release of the Menu tap that opened the sheet is not a pick)
			var moved: bool = _touch_moved and mine
			_touch = -1
			if moved or not mine:
				return
			if not _sheet_rect().has_point(p):
				close_sheet()
				return
			var ids := _sheet_ids()
			for i in ids.size():
				if _row_rect(i).has_point(p) and _list_rect().has_point(p):
					var id: String = ids[i]
					if not Game.can_afford(BUILDS[id].cost):
						var miss := EconUpgrades.missing(BUILDS[id].cost)
						MsgLine.say("%s needs %s more" % [BUILDS[id].label, ", ".join(miss.keys().map(func(k): return "%d %s" % [miss[k], k]))], MsgLine.HIGH, 2.4, Color("ff8a70"), "lock")
					else:
						arm(id)
					return
			return
		if _arm != "":
			if _x_rect().has_point(p):
				disarm()
				return
			if e.index == _touch:
				_touch = -1
				if not _touch_moved and _in_view(p):
					_try_place(_world_at(p))
			return
		var t := _chip_threat()
		if t != null and _chip_rect().grow(6).has_point(p):
			show_card(t)
			var f := t.focus_cell()
			if f.x >= 0:
				m._glide_to(WorldData.cell_to_pos(f), maxf(m.cam.zoom.x, m.PLAY_ZOOM), 1.2)

func _own(e: InputEventScreenTouch) -> void:
	_swallow[e.index] = true
	get_viewport().set_input_as_handled()
