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
##      stands     Callable(entry: Dictionary) -> bool: optional, for a build that needs the ground round it
##                 (on_floor() for one on a floor). Asked when a tile near it is dug; false takes it away.
##                 A method, not a lambda: BUILDS outlives the threat, and a lambda in it crashes the exit
##    The player picks it in Menu > Build, taps a spot (ghost preview), taps it again (built, paid).
##    ThreatDirector.placed(id) lists what stands: [{id, cell, data}]; remove_placed(entry) takes one away.
## 5. Shop upgrades: scripts/economy/upgrade_defs.gd (IDS + DEFS + NEEDS_MANDIBLES), icon in
##    CThreatIcons.register(), a static func(ci, c, s, lvl, a). Read Game.level(id) in your threat.
## 6. Slowing / weakening ants: ThreatDirector.slow(ant, "my_key", speed_k, dig_k) (1, 1 clears).
##    It goes into the ant's slow_speed / slow_dig, never into its stats. What a threat laid on ants in
##    its tick() is also cleared when the threat falls asleep (TRAIL). The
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
static var BUILDS := {}     ## id -> {id, label, icon, cost, can_place, place, draw, desc, tier, stands}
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
var _slow := {}             ## Ant -> {key: [speed_k, dig_k, tier of the threat that laid it]}
var _ticking := 0           ## tier of the threat whose tick() is running (0 = none)
var _t := 0.0
# card
var _card_q: Array = []     ## BandThreat waiting for their card
var _card: BandThreat = null
var _card_t := 0.0
var _card_a := 0.0
var _card_press := {}        ## touch index -> it began on the settled card (only those answer it)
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
# valid-spot highlights while a build is armed (scanned a few hundred cells a frame)
var _valid: Array[Vector2i] = []      ## cells the armed build accepts (last finished scan)
var _scan_acc: Array[Vector2i] = []
var _scan_cells: Array[Vector2i] = []
var _scan_i := 0
var _scan_wide := false               ## the scan in progress is the wide search (nothing valid in view)
var _scan_found_wide := false         ## the wide search already moved the camera for this arming
var _focus_hold := 0.0                ## s the camera stays on a threat the player asked to see
var _arrow_r := Rect2()               ## the off-screen threat arrow (tap = fly there)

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
		place: Callable, draw: Callable, desc := "", tier := 0, stands := Callable()) -> void:
	if not BUILDS.has(id):
		_build_order.append(id)
	BUILDS[id] = {"id": id, "label": label, "icon": icon, "cost": cost, "can_place": can_place, "place": place,
		"draw": draw, "desc": desc, "tier": tier, "stands": stands}

static func placed(id: String) -> Array:
	if inst == null:
		return []
	return inst.placed_list.filter(func(p: Dictionary) -> bool: return p.id == id)

static func remove_placed(entry: Dictionary) -> void:
	if inst != null:
		inst.placed_list.erase(entry)

## An ant is in cell c or stepping into it, of the jobs roster or of the crew at the dig front: nothing may set or fall solid there.
static func ant_in(c: Vector2i) -> bool:
	var all: Array = inst.m.js.ants + (inst.m.crew.ants if inst.m.crew != null else [])
	return all.any(func(a: Ant) -> bool: return is_instance_valid(a) and (a.cell == c or (not a.path.is_empty() and a.path[0] == c)))

## The `stands` of a build that needs the floor under it.
static func on_floor(entry: Dictionary) -> bool:
	return inst.world.is_solid(entry.cell + Vector2i.DOWN)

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
	inst._slow[a][key] = [speed_k, dig_k, inst._ticking]

## A live threat says biting now is unsafe (thick gas at the face, a quake about to hit): the
## "TAP TO BITE" prompt stands down.
static func drill_unsafe() -> bool:
	if inst == null:
		return false
	for tier: int in inst.threats:
		var t: BandThreat = inst.threats[tier]
		if t != null and t.active and t.has_method("hold_drill") and bool(t.call("hold_drill")):
			return true
	return false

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
	world.tile_changed.connect(_on_tile)
	m.menu.chosen.connect(func(id: String) -> void:
		if id == "build":
			open_sheet())
	MsgLine.add_hold(func() -> bool: return _card != null or _sheet)
	CThreatIcons.register()
	ThreatSmelter.register()   # the iron sink: spare iron -> stone / clay (Menu > Build, from Mandibles II)

## Tile c changed. A build that needed the ground dug away there has nothing to hold it, and is gone.
func _on_tile(c: Vector2i) -> void:
	if world.is_solid(c):
		return
	for e in _fallen(c):
		remove_placed(e)
		m.fx.sfx.play("crunch", 1.3, -8.0)
		MsgLine.say("%s lost: the rock that held it was dug away" % BUILDS[e.id].label, MsgLine.HIGH, 3.0, Color("ffb08a"), "info")

## The builds near tile c that the ground, as it is now, does not hold.
func _fallen(c: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in placed_list:
		if absi(e.cell.y - c.y) <= 4 and absi(e.cell.x - c.x) <= 4:
			var stands: Callable = BUILDS[e.id].stands
			if stands.is_valid() and not stands.call(e):
				out.append(e)
	return out

## Would a build fall if tile c were dug away?
static func holds_build(c: Vector2i) -> bool:
	if inst == null or inst.placed_list.is_empty() or not inst.world.is_solid(c) or not inst.world.in_bounds(c):
		return false
	var w := inst.world
	var i := w.idx(c)
	var t := w.tiles[i]
	w.tiles[i] = Tiles.AIR   # (asked of the ground as it would be; nobody is told, and it is put back at once)
	var falls := not inst._fallen(c).is_empty()
	w.tiles[i] = t
	return falls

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
		var was: bool = t.active
		_ticking = tier
		t.active = _deepest >= r.x - LEAD and _deepest <= r.y + TRAIL
		# fair clocks: threats wait while the player reads their card or picks a build, and run at
		# half pace while a build is being placed (the answer can be put in place before the event)
		if t.active and _card == null and not _sheet:
			t.tick(dt * speed * (0.5 if _arm != "" else 1.0))
		_ticking = 0
		if was and not t.active:
			_lift(tier)
		if not t.active:
			t.rest(dt)
	_apply_slow()
	ThreatSmelter.tick(dt)
	_tick_card(dt)
	_tick_valid()
	if _focus_hold > 0.0:   # the player asked to see the threat: no drift / glide back for a while
		_focus_hold -= dt
		m._hands_off = 0.0
		m._return_t = -1.0
	_sheet_a = move_toward(_sheet_a, 1.0 if _sheet else 0.0, dt * 6.0)
	if _arm != "" and (m.menu.is_open() or m.econ.shop.is_open()):
		disarm()
	if _arm != "" or _sheet:   # picking / placing: the camera stays where the player put it (no glide back)
		m._hands_off = 0.0
		m._return_t = -1.0
		if _focus_hold <= 0.0:   # (a glide this director started - to the spots a build can go - runs on)
			m._cam_goal = Vector2(-1, -1)
	# the Build button in the Menu says what it holds (main rebuilds menu.info every 0.4 s, before us)
	var info: Dictionary = m.menu.info
	if not info.has("build"):
		var n := _open_builds().size()
		info["build"] = {"sub": ("%d to build: threat answers" % n) if n > 0 else "Answers to threats", "badge": false}
	layer.queue_redraw()
	ui.queue_redraw()

## A threat that falls asleep never ticks again, so it can't clear its own slows: let its ants go.
func _lift(tier: int) -> void:
	for f: Dictionary in _slow.values():
		for k: String in f.keys():
			if int(f[k][2]) == tier:
				f.erase(k)

func _apply_slow() -> void:
	for key in _slow.keys():
		if not is_instance_valid(key):
			_slow.erase(key)
			continue
		var a: Ant = key
		var f: Dictionary = _slow[a]
		var sk := 1.0
		var dk := 1.0
		for k: String in f:
			sk *= float(f[k][0])
			dk *= float(f[k][1])
		a.slow_speed = sk
		a.slow_dig = dk
		if f.is_empty():
			_slow.erase(a)

# ------------------------------------------------------------------ card

func _tick_card(dt: float) -> void:
	if _card == null and not _card_q.is_empty() and not Economy.is_staging() and not m.econ.shop.is_open() and not m.menu.is_open() \
			and not (m.late != null and m.late.card_showing()) and not m.tree.is_shown() and not m.sheet.visible and not m.settings.is_open():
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
	h += 104.0   # the SHOW ME / GOT IT buttons
	return {"blurb": blurb, "rows": rows, "h": h}

## The card's rect on screen (k: 0..1 slide-in).
func _card_rect(t: BandThreat, k := 1.0) -> Rect2:
	var vs := ui.size
	var w := vs.x - 48.0
	var h: float = _card_layout(t, w).h
	return Rect2(24, maxf(m.TOP_H + 16.0, (vs.y - JobsBar.PANEL_H - h) * 0.5 + 20.0) + (1.0 - k) * 40.0, w, h)

## The card's two buttons: SHOW ME (fly to the threat) and GOT IT.
func _card_show_rect(r: Rect2) -> Rect2:
	return Rect2(r.position.x + 28, r.end.y - 94, r.size.x * 0.5 - 40, 72)

func _card_ok_rect(r: Rect2) -> Rect2:
	return Rect2(r.get_center().x + 12, r.end.y - 94, r.size.x * 0.5 - 40, 72)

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
	var sr := _card_show_rect(r)
	var pulse := 0.6 + 0.4 * sin(_t * 4.0)
	EconDraw.panel(c, sr, Color(acc, 0.28 * k), 18, Color(acc, (0.7 + 0.3 * pulse) * k), 3)
	EconDraw.text_c(c, sr.get_center() + Vector2(0, 1), "SHOW ME", 26, Color(1, 0.97, 0.9, k), 4)
	var orr := _card_ok_rect(r)
	EconDraw.panel(c, orr, Color(0.2, 0.2, 0.2, 0.5 * k), 18, Color(1, 1, 1, 0.45 * k), 2)
	EconDraw.text_c(c, orr.get_center() + Vector2(0, 1), "GOT IT", 26, Color(1, 0.97, 0.9, k), 4)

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
	if t == null or _card != null or _sheet or WorldLabels.modal():
		return
	var r := _chip_rect()
	WorldLabels.reserve(_chip_hit())   # (no world label sits on the chip)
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
		var when: Variant = BUILDS[id].get("when")
		if when is Callable and (when as Callable).is_valid() and not bool((when as Callable).call()):
			continue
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
	_valid.clear()
	_scan_acc.clear()
	_scan_cells.clear()
	_scan_i = 0
	_scan_wide = false
	_scan_found_wide = false
	MsgLine.say("%s: tap a green spot, then tap it again to build" % BUILDS[id].label, MsgLine.HIGH, 3.0, KIND_COL.build, "info")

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
	EconDraw.text(c, r.position + Vector2(118, 42), "threat answers and colony works", 21, Color(0.75, 0.9, 0.65, k), 3)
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
	var line := ("Tap a green spot to preview it" if not _valid.is_empty() else ("No good spot yet: it goes where the trouble is" if _scan_found_wide and not _scan_wide else "Looking for a spot...")) if _ghost.x < 0 else ("Tap the ghost again to build" if _ghost_why == "" else _ghost_why)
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

var _bot_place := false   ## place_now (scripted players): the BUILD_NEAR limit is for taps and highlights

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
	_ghost = _snap(cell)
	var why: Variant = d.can_place.call(_ghost)
	_ghost_why = ("" if why else "Can't build there") if why is bool else str(why)
	if _ghost_why == "" and not _bot_place and not _near_ok(_ghost):
		_ghost_why = "Too far from the trouble: pick a green spot"
	if world.is_open(_ghost) and m._not_found(_ghost):
		_ghost_why = _why_not(_ghost)

## Place a build without the tool (scripted players): preview + confirm in one call. "" = built.
func place_now(id: String, cell: Vector2i) -> String:
	if not BUILDS.has(id):
		return "no such build"
	_arm = id
	_ghost = Vector2i(-1, -1)
	_bot_place = true
	_try_place(cell)
	var why := _ghost_why
	_try_place(cell)
	_bot_place = false
	var ok := _arm == ""
	disarm()
	return "" if ok else (why if why != "" else "not built")

func _draw_world() -> void:
	var c := layer
	_draw_valid(c)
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
		WorldLabels.reserve(_bar_rect().grow(6))
	_draw_marker(c)
	_draw_chip(c)
	if _card != null:
		_draw_card(c)


# ------------------------------------------------------------------ show the threat (chip, card, arrow)

## Where a threat is: its focus cell, else the live dig front.
func _where(t: BandThreat) -> Vector2i:
	var f := t.focus_cell()
	if f.x < 0 and m._front.x >= 0:
		f = m._front
	return f

## Fly the camera to the live threat and keep it there a while (no drift, no glide back).
func focus_threat(t: BandThreat) -> void:
	if t == null:
		return
	var f := _where(t)
	if f.x < 0:
		return
	var z := clampf(m.cam.zoom.x, m.PLAY_ZOOM, 3.0)
	var p := WorldData.cell_to_pos(f) + Vector2(0, 60.0 / z)   # a little above centre: the chip / bar stay clear
	var far := 1100.0 / z
	if m.cam.position.distance_to(p) > far:   # a long way off (a band away): cut close, then glide in
		m.cam.position = p + (m.cam.position - p).limit_length(far * 0.4)
		m.cam.clamp_to_bounds()
	m._glide_to(p, z, 1.3)
	m._hands_off = 0.0
	m._return_t = -1.0
	_focus_hold = 8.0
	m.fx.sfx.play("clink", 1.2, -8.0)

## The chip's whole tap area: the round icon and the pill beside it.
func _chip_hit() -> Rect2:
	var r := _chip_rect()
	var t := _chip_threat()
	if t == null:
		return r
	var tw := EconDraw.text_width(t.status(), 22)
	return r.merge(Rect2(r.position.x + 30, r.position.y + 4, 60 + tw, 56)).grow(8)

## Big screen-space marker on the threat that owns the chip (constant size at any zoom): a pulsing
## ring with a dark halo and a countdown pill; off screen, an arrow on the edge that flies there.
func _draw_marker(c: Control) -> void:
	_arrow_r = Rect2()
	var t := _chip_threat()
	if t == null or _card != null or _sheet or t.urgency() < 0.35 or WorldLabels.modal():
		return
	var f := t.focus_cell()
	if f.x < 0:
		return
	var acc := t.accent()
	var u := clampf(t.urgency(), 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_t * (4.0 + 6.0 * u))
	var sp := to_screen(WorldData.cell_to_pos(f))
	# (the world area minus a margin for the ring; the NEST / DIG FRONT buttons are reserved rects)
	var la := WorldLabels.area()
	var vr := Rect2(la.position.x + 10.0, la.position.y + 20.0, la.size.x - 30.0, la.size.y - 140.0)
	# ONE short callout per threat in the world (the chip carries the detail): "BEETLE RAID", "GAS 8s"
	var lbl := t.callout()
	var fs := 24
	if vr.has_point(sp):
		var rad := 40.0 + 10.0 * pulse
		c.draw_arc(sp, rad + 3.0, 0, TAU, 40, Color(0, 0, 0, 0.55), 9.0)
		c.draw_arc(sp, rad, 0, TAU, 40, Color(acc, 0.75 + 0.25 * pulse), 5.0)
		c.draw_arc(sp, rad + 14.0 + 10.0 * pulse, 0, TAU, 40, Color(acc, 0.35 * (1.0 - pulse)), 3.0)
		if lbl != "":
			var tw := EconDraw.text_width(lbl, fs)
			var pr := Rect2()
			for y: float in [sp.y - rad - 34.0, sp.y + rad + 34.0]:   # above the ring, else under it
				pr = WorldLabels.fit(Rect2(sp.x - tw * 0.5 - 16.0, y - 22.0, tw + 32.0, 44.0))
				if not WorldLabels.reserved_hit(pr) and pr.position.y > la.position.y + 1.0:
					break
			if WorldLabels.ask("threat:%d" % t.band_tier, WorldLabels.THREAT, pr, "threat:%d" % t.band_tier):
				EconDraw.panel(c, pr, Color(0.04, 0.04, 0.06, 0.9), 16, Color(acc, 0.9), 3)
				EconDraw.text_c(c, pr.get_center() + Vector2(0, 1), lbl, fs, Color(1, 0.97, 0.9), 4)
		return
	# off screen: an arrow on the edge of the view, pointing at it, with the countdown
	var cpos := vr.get_center()
	var d := (sp - cpos)
	if d.length() < 1.0:
		return
	var dn := d.normalized()
	var sx: float = (vr.size.x * 0.5 - 40.0) / maxf(absf(dn.x), 0.001)
	var sy: float = (vr.size.y * 0.5 - 40.0) / maxf(absf(dn.y), 0.001)
	var at := cpos + dn * minf(sx, sy)
	var side := Vector2(-dn.y, dn.x)
	var tip := at + dn * 34.0
	c.draw_colored_polygon(PackedVector2Array([tip + dn * 6.0, at - side * 30.0 - dn * 4.0, at + side * 30.0 - dn * 4.0]), Color(0, 0, 0, 0.6))
	c.draw_colored_polygon(PackedVector2Array([tip, at - side * 24.0, at + side * 24.0]), Color(acc, 0.8 + 0.2 * pulse))
	var txt := lbl if lbl != "" else t.title.to_upper()
	var tw2 := EconDraw.text_width(txt, 24)
	var pc := at - dn * 46.0
	_arrow_r = Rect2(at - Vector2(40, 40), Vector2(80, 80)).grow(8)
	# the label beside the arrow: behind it, else above / below it (clear of the chip and the buttons)
	var pr2 := Rect2()
	for off: Vector2 in [Vector2.ZERO, Vector2(0, -70), Vector2(0, 70), Vector2(0, -130)]:
		pr2 = WorldLabels.fit(Rect2(pc.x - tw2 * 0.5 - 16.0 + off.x, pc.y - 22.0 + off.y, tw2 + 32.0, 44.0))
		if not WorldLabels.reserved_hit(pr2):
			break
	if WorldLabels.ask("threat:%d" % t.band_tier, WorldLabels.THREAT, pr2, "threat:%d" % t.band_tier):
		EconDraw.panel(c, pr2, Color(0.04, 0.04, 0.06, 0.88), 16, Color(acc, 0.9), 3)
		EconDraw.text_c(c, pr2.get_center() + Vector2(0, 1), txt, 24, Color(1, 0.97, 0.9), 4)
		_arrow_r = pr2.merge(_arrow_r).grow(8)

# ------------------------------------------------------------------ valid spots for the armed build

func _view_cells(wide: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var xf := get_viewport().get_canvas_transform()
	var inv := xf.affine_inverse()
	var a := WorldData.pos_to_cell(inv * Vector2(0, m.TOP_H))
	var b := WorldData.pos_to_cell(inv * Vector2(ui.size.x, ui.size.y - JobsBar.PANEL_H))
	if wide:   # nothing in view: look around the threat (or the dig front), nearest first
		var t := _arm_threat()
		var f: Vector2i = _where(t) if t != null else m._front
		if f.x < 0:
			return out
		for r in range(0, 46):
			for dy in range(-r, r + 1):
				for dx in ([-r, r] if absi(dy) != r else range(-r, r + 1)):
					var cc := f + Vector2i(dx, dy)
					if absi(dx) <= 22 and world.in_bounds(cc):
						out.append(cc)
		return out
	for y in range(maxi(a.y, 0), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			out.append(Vector2i(x, y))
	return out

func _arm_threat() -> BandThreat:
	if _arm == "":
		return null
	return threats.get(int(BUILDS[_arm].tier))

## Builds go where they help: within BUILD_NEAR tiles of the threat's build_focus() (its marker, the
## dig front), not on every open tile of the band.
const BUILD_NEAR := 12
var _near_pts: Array = []
var _near_frame := -1

func _near_ok(cell: Vector2i) -> bool:
	if Engine.get_process_frames() != _near_frame:
		_near_frame = Engine.get_process_frames()
		var t := _arm_threat()
		_near_pts = t.build_focus(_arm) if t != null else []
	if _near_pts.is_empty():
		return true
	for p: Vector2i in _near_pts:
		if absi(p.x - cell.x) <= BUILD_NEAR and absi(p.y - cell.y) <= BUILD_NEAR:
			return true
	return false

func _ok_at(cell: Vector2i) -> bool:
	return _near_ok(cell) and _why_not(cell) == ""

## Why the armed build can't go there ("" = it can). A cave nobody has found is answered as the solid earth it
## looks like: with what the build says of the rock beside it.
func _why_not(cell: Vector2i) -> String:
	var hidden: bool = world.is_open(cell) and m._not_found(cell)
	while hidden and world.is_open(cell):
		cell += Vector2i.LEFT
	var why: Variant = BUILDS[_arm].can_place.call(cell)
	if why is bool:
		why = "" if why else "Can't build there"
	return "Can't build there" if hidden and why == "" else str(why)

func _tick_valid() -> void:
	if _arm == "":
		_valid.clear()
		_scan_cells.clear()
		_scan_i = 0
		return
	if _scan_i >= _scan_cells.size():
		var next_wide := false
		if _scan_wide:   # the wide search finished: fly to the nearest spot the build can go (once)
			_scan_found_wide = true
			if not _scan_acc.is_empty():
				_valid = _scan_acc.duplicate()   # (all of them: panning back and forth keeps them marked)
				var p := WorldData.cell_to_pos(_scan_acc[0])
				m._glide_to(p, clampf(m.cam.zoom.x, m.PLAY_ZOOM, 3.0), 1.0)
				_focus_hold = maxf(_focus_hold, 3.0)
				MsgLine.say("Green marks show where it can go", MsgLine.HIGH, 2.4, KIND_COL.build, "info")
		elif not _scan_cells.is_empty():
			if not _scan_acc.is_empty() or not _scan_found_wide:
				_valid = _scan_acc.duplicate()
			else:   # nothing in view, but the wide search found spots: keep those still good
				_valid = _valid.filter(func(v: Vector2i) -> bool: return _ok_at(v))
			next_wide = _scan_acc.is_empty() and not _scan_found_wide
		_scan_acc.clear()
		_scan_wide = next_wide
		_scan_cells = _view_cells(_scan_wide)
		_scan_i = 0
	var budget := 400
	while _scan_i < _scan_cells.size() and budget > 0:
		var cc: Vector2i = _scan_cells[_scan_i]
		_scan_i += 1
		budget -= 1
		if world.in_bounds(cc) and _ok_at(cc):
			_scan_acc.append(cc)
			if _scan_wide and _scan_acc.size() >= 120:
				_scan_i = _scan_cells.size()   # (enough: nearest first)

## A tap a cell or so off a valid spot snaps to it (fingers are wide).
func _snap(cell: Vector2i) -> Vector2i:
	if _arm == "" or _ok_at(cell):
		return cell
	var best := cell
	var bd := 99.0
	for v: Vector2i in _valid:
		var d := Vector2(v - cell).length()
		if d <= 1.5 and d < bd:
			bd = d
			best = v
	return best

func _draw_valid(c: Node2D) -> void:
	if _arm == "" or _valid.is_empty():
		return
	var ts := float(Tiles.TILE_SIZE)
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	var fill := Color(0.45, 1.0, 0.4, 0.16 + 0.1 * pulse)
	var line := Color(0.6, 1.0, 0.5, 0.55 + 0.3 * pulse)
	if _valid.size() > 160:   # a whole open cave is valid: soft dots, not a wall of squares
		for v: Vector2i in _valid:
			c.draw_circle(WorldData.cell_to_pos(v), 2.6, line)
		return
	for v: Vector2i in _valid:
		var r := Rect2(Vector2(v) * ts, Vector2(ts, ts)).grow(-2.0)
		c.draw_rect(r, fill)
		c.draw_rect(r, line, false, 1.2)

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
	if e.pressed and not is_busy() and (WorldLabels.modal() or Engine.get_process_frames() - m.menu._closed_frame <= 1):
		return   # a page or a card is over the sign and the arrow (or this very tap closed the Menu over them)
	if e.pressed:
		if _card != null:
			_own(e)
			# only a touch that STARTS on the settled card answers it: a finger already drilling when
			# the card popped up (its release) or a tap in its first moment does not wipe it unread
			_card_press[e.index] = _card_t > 0.6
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
				_touch_moved = _swallow.size() > 1   # (a second finger is down: a pinch, not a tap)
				return
			return
		if _chip_threat() != null and _chip_hit().has_point(p):
			_own(e)
			return
		if _arrow_r.has_area() and _arrow_r.has_point(p):
			_own(e)
			return
	else:
		if not _swallow.has(e.index):
			return
		_swallow.erase(e.index)
		get_viewport().set_input_as_handled()
		if e.canceled:
			_card_press.erase(e.index)
			if e.index == _touch:
				_touch = -1
			return
		if _card != null:
			var fresh: bool = _card_press.get(e.index, false)
			_card_press.erase(e.index)
			if fresh and _card_t > 0.6:
				var ct := _card
				var show := _card_show_rect(_card_rect(ct)).grow(6).has_point(p)
				_card = null
				if show:
					focus_threat(ct)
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
		if t != null and (_chip_hit().has_point(p) or (_arrow_r.has_area() and _arrow_r.has_point(p))):
			# the chip (icon or pill) and the edge arrow fly to the live threat; tapped again while the
			# camera is already on it, the chip brings the threat's card back (its answers)
			var fp := to_screen(WorldData.cell_to_pos(_where(t)))
			var vc := Vector2(ui.size.x * 0.5, (m.TOP_H + ui.size.y - JobsBar.PANEL_H) * 0.5)
			if _focus_hold > 0.0 and fp.distance_to(vc) < 220.0 and _chip_hit().has_point(p):
				show_card(t)
			else:
				focus_threat(t)

func _own(e: InputEventScreenTouch) -> void:
	_swallow[e.index] = true
	get_viewport().set_input_as_handled()
