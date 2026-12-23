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
const CARD_MAX_W := 800.0   ## a threat card's width on a wide screen (it stays readable, in the middle)
const LEAD := 30            ## rows above a band at which its threat is created (its telegraph can start)
const TRAIL := 80           ## rows below a band's floor where its threat still ticks (then it sleeps)
const KIND_COL := {"upgrade": UiColors.GOLD, "build": UiColors.LEAF, "caste": UiColors.BAD, "tactic": UiColors.WATER}
const KIND_WHERE := {"upgrade": "Menu > Shop", "build": "Menu > Build", "caste": "Menu > Evolve", "tactic": ""}

var _note := ""             ## the Build sheet's own line: why the last tap did nothing
var _note_t := -9.0
var _note_at := ""
const NOTE_T := 4.0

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
var _met := {}              ## threats whose card came up again by a tap: no longer "new"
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
# valid-spot highlights while a build is armed (scanned a few hundred cells a frame)
var _valid: Array[Vector2i] = []      ## cells the armed build accepts (last finished scan)
var _scan_acc: Array[Vector2i] = []
var _scan_cells: Array[Vector2i] = []
var _scan_i := 0
var _scan_wide := false               ## the scan in progress is the wide search (nothing valid in view)
var _scan_found_wide := false         ## the wide search already moved the camera for this arming
var _focus_hold := 0.0                ## s the camera stays on a threat the player asked to see
var _layer_pace := RedrawPace.new()
var _ui_pace := RedrawPace.new()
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

static func say(text: String, pri := MsgLine.HIGH, col := UiColors.PEACH, icon := "info", secs := 3.0) -> void:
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
	m.menu.chosen.connect(func(id: String) -> void:
		if id == "build":
			open_sheet())
	MsgLine.add_hold(func() -> bool: return _card != null or _sheet)
	ThreatSmelter.register()   # the iron sink: spare iron -> stone / clay (Menu > Build, from Mandibles II)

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
		# fair clocks: threats wait while the player reads their card or picks a build, and run at
		# half pace while a build is being placed (the answer can be put in place before the event)
		if t.active and _card == null and not _sheet:
			t.tick(dt * speed * (0.5 if _arm != "" else 1.0))
	_apply_slow()
	ThreatSmelter.tick(dt)
	_tick_card(dt)
	_tick_valid()
	if _focus_hold > 0.0:   # the player asked to see the threat: no drift / glide back for a while
		_focus_hold -= dt
		m._hands_off = 0.0
		m._return_t = -1.0
	_sheet_a = move_toward(_sheet_a, 1.0 if _sheet else 0.0, GameSettings.slide(dt * 6.0))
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
	if _layer_pace.live(_arm != "" or not placed_list.is_empty()):
		layer.queue_redraw()
	if _ui_pace.live(_sheet_a > 0.0 or _arm != "" or _card != null or _chip_threat() != null):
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
	if _card == null and not _card_q.is_empty() and not Economy.is_staging() and not m.econ.shop.is_open() and not m.menu.is_open() \
			and not (m.late != null and m.late.card_showing()) and not m.tree.is_shown() and not m.sheet.visible:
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
	_met[t] = true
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

## Laid out in the chosen text size, or the largest one that still fits the screen.
func _card_layout(t: BandThreat, w: float) -> Dictionary:
	for k: float in [GameSettings.text_k(), 1.12, 1.0]:
		var lay := _card_layout_at(t, w, k)
		if lay.h <= ui.size.y - m.TOP_H - 32.0:
			return lay
	# still too tall: over the top bar as well, then without the details that wait where each answer leads
	var full := _card_layout_at(t, w, 1.0)
	return full if full.h <= ui.size.y - 32.0 else _card_layout_at(t, w, 1.0, true)

func _card_layout_at(t: BandThreat, w: float, k: float, brief := false) -> Dictionary:
	var blurb := _wrap(t.blurb, int(UiType.LEAD * k), w - 72)
	var rows: Array = []
	var h := 166.0 + blurb.size() * 32.0 * k + 12.0   # the header, "Ways to answer it:" and a little air over the buttons
	for a: Dictionary in t.answers:
		var how := str(a.get("how", ""))
		# (a row that is a tap away need not say which menu it is in: its tag does)
		var leads := _row_leads(a)
		var where := "" if leads else str(a.get("where", KIND_WHERE.get(str(a.get("kind", "")), "")))
		var lines: Array[String] = []
		if not (brief and leads):
			lines = _wrap(how + ((" (" + where + ")") if where != "" else ""), int(UiType.SMALL * k), w - 72 - 112 - (24 if leads else 0))
		var rh := 40.0 + lines.size() * 26.0 * k + 8.0
		rows.append({"a": a, "lines": lines, "y": h - 18.0, "h": rh})   # (y: from the card's top, for a tap)
		h += rh
	h += 104.0   # the Show me / Close buttons
	return {"blurb": blurb, "rows": rows, "h": h, "k": k}

## The card's rect on screen (k: 0..1 slide-in).
func _card_rect(t: BandThreat, k := 1.0) -> Rect2:
	var vs := ui.size
	var w := minf(vs.x - 48.0, CARD_MAX_W)
	var h: float = _card_layout(t, w).h
	return Rect2((vs.x - w) * 0.5, minf(maxf(m.TOP_H + 16.0, (vs.y - JobsBar.PANEL_H - h) * 0.5 + 20.0), vs.y - h - 16.0) + (1.0 - k) * 40.0, w, h)

## The card's two buttons: Show me (fly to the threat) and Close.
func _card_show_rect(r: Rect2) -> Rect2:
	return Rect2(r.position.x + 28, r.end.y - 94, r.size.x * 0.5 - 40, 72)

func _card_ok_rect(r: Rect2) -> Rect2:
	return Rect2(r.get_center().x + 12, r.end.y - 94, r.size.x * 0.5 - 40, 72)

## Tapping an answer goes straight to where it is done. -1: not on such a row.
func _card_row_at(p: Vector2) -> int:
	var r := _card_rect(_card)
	var rows: Array = _card_layout(_card, r.size.x).rows
	for i in rows.size():
		if _row_leads(rows[i].a) and Rect2(r.position.x + 20, r.position.y + float(rows[i].y), r.size.x - 40, float(rows[i].h)).has_point(p):
			return i
	return -1

func _row_leads(a: Dictionary) -> bool:
	return _row_target(a) != ""

const CASTE_WORDS := {"diver": "diver", "divers": "diver", "digger": "digger", "diggers": "digger", "carrier": "carrier", "carriers": "carrier"}

## Where an answer is done: "build", "shop", "evolve:<caste>", "brood", "water", "guard" (the job card and
## the Rally flag), "mark" (the Mark tool), or "" (something to do in the world).
func _row_target(a: Dictionary) -> String:
	var where := str(a.get("where", ""))
	if where.contains("Water tools"):
		return "water"
	if where.contains("Rally"):
		return "guard"
	if where.contains("Mark"):
		return "mark"
	match str(a.get("kind", "")):
		"build": return "build"
		"upgrade": return "shop"
		"caste":
			var caste: String = CASTE_WORDS.get(str(a.get("name", "")).to_lower(), "soldier")
			return "brood" if caste != "soldier" and Castes.is_unlocked(caste) else "evolve:" + caste
	return ""

## What the little tag on an answer says: the menu or the control it is found under.
func _row_tag(a: Dictionary) -> String:
	var to := _row_target(a)
	if to.begins_with("evolve"):
		return "EVOLVE"
	return {"build": "BUILD", "shop": "SHOP", "brood": "BROOD", "water": "WATER", "guard": "GUARD", "mark": "MARK"}.get(to, "TACTIC")

func _follow_row(a: Dictionary) -> void:
	var t := _card
	_card = null
	var to := _row_target(a)
	match to:
		"build":
			open_sheet()
		"shop":
			m.econ.shop.open()
		"brood", "water":
			m.menu.chosen.emit(to)
		"guard":   # the two controls it takes light up, over the place they are for
			focus_threat(t)
			m.bar.point(["plusguard", "toolflag"], 9.0)
			MsgLine.answer("Tap + on Guard, then Rally, then the tunnel to hold", 7.0, KIND_COL.caste)
		"mark":
			focus_threat(t)
			m.bar.set_tool(JobsDef.TOOL_DIG)
			m.bar.point(["tooldig"], 6.0)
			MsgLine.answer("Tap or drag over the plug to mark it", 6.0, KIND_COL.caste)
		_:
			m.tree.open(to.trim_prefix("evolve:"))

func _draw_card(c: Control) -> void:
	var t := _card
	var vs := c.size
	var k := _card_a * _card_a * (3.0 - 2.0 * _card_a)
	c.draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.45 * k))
	var r := _card_rect(t, k)
	var lay := _card_layout(t, r.size.x)
	var tk: float = lay.k
	var acc := t.accent()
	EconDraw.panel(c, r, Color(UiColors.SHEET, 0.97 * k), UiShape.SHEET, Color(acc, k), 4, 12)
	c.draw_circle(r.position + Vector2(56, 58), 36, Color(acc, 0.22 * k))
	t.draw_icon(c, r.position + Vector2(56, 58), 50)
	EconDraw.text(c, r.position + Vector2(104, 40), "THREAT" if _met.has(t) else "NEW THREAT", UiType.BODY, Color(acc.lightened(0.3), k), 3)
	EconDraw.text(c, r.position + Vector2(104, 76), t.title, UiType.TITLE, Color(UiColors.TEXT, k), 5)
	var y := r.position.y + 128.0
	for l: String in lay.blurb:
		EconDraw.text(c, Vector2(r.position.x + 36, y), l, int(UiType.LEAD * tk), Color(UiColors.TEXT, k), 4)
		y += 32.0 * tk
	y += 8.0
	EconDraw.text(c, Vector2(r.position.x + 36, y), "Ways to answer it:", UiType.BODY, Color(UiColors.MINT, k), 3)
	y += 30.0
	for row: Dictionary in lay.rows:
		var a: Dictionary = row.a
		var kind := str(a.get("kind", "tactic"))
		var kc: Color = KIND_COL.get(kind, Color.WHITE)
		var tag := _row_tag(a)
		var tr := Rect2(r.position.x + 36, y, 100, 32)
		EconDraw.panel(c, tr, Color(kc, 0.25 * k), UiShape.CHIP, Color(kc, k), 2)
		EconDraw.text_c(c, tr.get_center() + Vector2(0, 1), tag, UiType.SMALL, Color(kc.lightened(0.4), k), 3)
		EconDraw.text(c, Vector2(tr.end.x + 12, y + 16), str(a.get("name", "")), UiType.LEAD, Color(UiColors.TEXT, k), 4)
		if _row_leads(a):   # this answer is a tap away
			EconDraw.panel(c, Rect2(r.position.x + 24, y - 8, r.size.x - 48, float(row.h) - 2), Color(kc, 0.07 * k), UiShape.CHIP, Color(kc, 0.4 * k), 1)
			var ch := Vector2(r.end.x - 46, y + float(row.h) * 0.5 - 8)
			c.draw_polyline(PackedVector2Array([ch + Vector2(-6, -11), ch + Vector2(5, 0), ch + Vector2(-6, 11)]), Color(kc.lightened(0.4), k), 4.0, true)
		y += 40.0
		for l: String in row.lines:
			EconDraw.text(c, Vector2(tr.end.x + 12, y + 8), l, int(UiType.SMALL * tk), Color(UiColors.CREAM, k), 3)
			y += 26.0 * tk
		y += 8.0
	var sr := _card_show_rect(r)
	var pulse := 0.6 + 0.4 * GameSettings.wave(_t * 4.0)
	EconDraw.panel(c, sr, Color(acc, 0.28 * k), UiShape.CARD, Color(acc, (0.7 + 0.3 * pulse) * k), 3)
	EconDraw.text_c(c, sr.get_center() + Vector2(0, 1), "Show me", UiType.LABEL, Color(UiColors.TEXT, k), 4)
	var orr := _card_ok_rect(r)
	EconDraw.panel(c, orr, Color(UiColors.RAISED, 0.5 * k), UiShape.CARD, Color(1, 1, 1, 0.45 * k), 2)
	EconDraw.text_c(c, orr.get_center() + Vector2(0, 1), "Close", UiType.LABEL, Color(UiColors.TEXT, k), 4)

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
	var told: bool = m.guide != null and m.guide._cur.get("id", "") == "threat"   # (the Queen points at this very sign)
	if t == null or _card != null or _sheet or (WorldLabels.modal() and not told):
		return
	var r := _chip_rect()
	WorldLabels.reserve(_chip_hit().merge(_answers_hit()))   # (no world label sits on the chip)
	var acc := t.accent()
	var u := clampf(t.urgency(), 0.0, 1.0)
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * (3.0 + 5.0 * u))
	var txt := t.status()
	var tfs := _status_fs(txt)
	var tw := EconDraw.text_width(txt, tfs)
	var pill := Rect2(r.position.x + 30, r.position.y + 10, 54 + tw, 44)
	EconDraw.panel(c, pill, Color(UiColors.SHEET, 0.85), UiShape.SHEET, Color(acc, 0.55 + 0.45 * u * pulse), 2)
	EconDraw.text(c, Vector2(pill.position.x + 42, pill.get_center().y), txt, tfs, UiColors.TEXT, 3)
	EconDraw.panel(c, r, Color(UiColors.SHEET, 0.95), UiShape.PILL, Color(acc, 0.7 + 0.3 * pulse * u), 3, 4)
	t.draw_icon(c, r.get_center(), 40)
	var more := threats.values().filter(func(o: BandThreat) -> bool: return o != null and o != t and o.active and o.status() != "").size()
	if more > 0:   # the chip names the worst one; this says it is not alone
		var mb := Rect2(r.position + Vector2(34, -14), Vector2(44, 30))
		EconDraw.panel(c, mb, UiColors.ALARM, UiShape.PILL, UiColors.SHEET, 2)
		EconDraw.text_c(c, mb.get_center(), "+%d" % more, UiType.BODY, UiColors.TEXT, 3)
	var ar := _answers_rect()
	EconDraw.panel(c, ar, Color(UiColors.SHEET, 0.9), UiShape.SHEET, Color(UiColors.GOLD, 0.85), 2)
	EconDraw.text_c(c, ar.get_center(), "Answers", UiType.BODY, UiColors.GOLD, 3)

## Beside the chip: opens the threat's card (what it is, and what stops it).
func _answers_rect() -> Rect2:
	var r := _chip_rect()
	var t := _chip_threat()
	var txt := t.status() if t != null else ""
	var w := _answers_w()
	var x := r.position.x + 30 + 54 + EconDraw.text_width(txt, _status_fs(txt)) + 12
	if x + w > ui.size.x - 12.0:   # no room beside it: over it
		return Rect2(r.position.x + 30, r.position.y - 62, w, 44)
	return Rect2(x, r.position.y + 10, w, 44)

func _answers_w() -> float:
	return EconDraw.text_width("Answers", UiType.BODY) + 36.0

## The chip's text: small enough to leave "Answers" its place beside it, or at least to end on the screen.
func _status_fs(txt: String) -> int:
	var room := ui.size.x - _chip_rect().position.x - 84.0
	var fs := EconDraw.fit(txt, UiType.BODY, room - _answers_w() - 24.0)
	return fs if EconDraw.text_width(txt, fs) <= room - _answers_w() - 24.0 else EconDraw.fit(txt, UiType.BODY, room - 12.0)

func _answers_hit() -> Rect2:
	return _answers_rect().grow_individual(4, 20, 20, 20)

## Where the chip stands, or (-1, -1) while there is none (the Queen's tip points at it).
func chip_center() -> Vector2:
	return _chip_rect().get_center() if _chip_threat() != null else Vector2(-1, -1)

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
	_note_t = -9.0
	disarm()

func close_sheet() -> void:
	_sheet = false

## Android's Back: put away the card, the Build sheet or the build being placed. False when none is up.
func go_back() -> bool:
	if _card != null:
		_card = null
	elif _sheet:
		close_sheet()
	elif _arm != "":
		disarm()
	else:
		return false
	return true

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
	if _arm != "":
		MsgLine.clear("%s: tap a green spot" % BUILDS[_arm].label)   # (built or put away: its instruction goes too)
	_arm = ""
	_ghost = Vector2i(-1, -1)

const NO_BUILDS := "Nothing to build yet: answers appear with each threat"

## Height of a row in the list: a little more in large print, where three lines and the price must fit.
func _row_h() -> float:
	return 126.0 if GameSettings.large else 112.0

func _sheet_rect() -> Rect2:
	var vs := ui.size
	var n := maxi(1, _sheet_ids().size())
	var room: float = vs.y - JobsBar.PANEL_H - float(m.TOP_H) - 40.0
	var h := minf(96.0 + n * _row_h() + 20.0, room)
	var x := 14.0 + UiShape.margin(vs.x)
	return Rect2(x, vs.y - JobsBar.PANEL_H - h - 8.0, vs.x - x * 2.0, h)

## The list area inside the sheet (rows scroll inside it).
func _list_rect() -> Rect2:
	var r := _sheet_rect()
	return Rect2(r.position.x, r.position.y + 78, r.size.x, r.size.y - 78 - 12)

func _scroll_max() -> float:
	return maxf(0.0, _sheet_ids().size() * _row_h() + 6.0 - _list_rect().size.y)

func _row_rect(i: int) -> Rect2:
	var r := _sheet_rect()
	return Rect2(r.position.x + 14, r.position.y + 84 + i * _row_h() - _sheet_scroll, r.size.x - 28, _row_h() - 10.0)

func _bar_rect() -> Rect2:
	var vs := ui.size
	var x := 14.0 + UiShape.margin(vs.x)
	return Rect2(x, vs.y - JobsBar.PANEL_H - 102.0, vs.x - x * 2.0, 88)

func _sheet_x() -> Rect2:
	var r := _sheet_rect()
	return Rect2(r.end.x - 82, r.position.y + 6, 70, 70)

func _x_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.end.x - 88, b.position.y + 4, 80, 80)

func _draw_sheet(c: Control) -> void:
	var k := _sheet_a * _sheet_a * (3.0 - 2.0 * _sheet_a)
	c.draw_rect(Rect2(0, 0, c.size.x, c.size.y - JobsBar.PANEL_H), Color(0, 0, 0, 0.35 * k))
	var r := _sheet_rect()
	c.draw_set_transform(Vector2(0, (1.0 - k) * 60.0))
	EconDraw.panel(c, r, Color(UiColors.SHEET, 0.96 * k), UiShape.SHEET, Color(UiColors.GOOD, 0.6 * k), 3, 8)
	EconDraw.close_x(c, _sheet_x(), k)
	if _t - _note_t < NOTE_T:   # why the last tap did nothing, and where to find it (the message line waits behind this sheet)
		var fs := UiType.LEAD
		fs = EconDraw.fit(_note, fs, r.size.x - 120.0)
		EconDraw.text(c, r.position + Vector2(22, 28), _note, fs, Color(UiColors.BAD, k), 4)
		var nw := _sheet_x().position.x - r.position.x - 34.0
		var at_text := EconDraw.fit_list(_note_at, UiType.BODY, nw)
		EconDraw.text(c, r.position + Vector2(22, 58), at_text, EconDraw.fit(at_text, UiType.BODY, nw), Color(UiColors.TEXT, k), 3)
	else:
		EconDraw.text(c, r.position + Vector2(22, 40), "Build", UiType.HEAD, Color(UiColors.TEXT, k), 4)
		var said := "answers to threats, and a smelter"
		var room := _sheet_x().position.x - r.position.x - 136.0
		if EconDraw.text_width(said, EconDraw.fit(said, UiType.BODY, room, UiType.SMALL)) > room:
			said = "answers to threats"
		EconDraw.text(c, r.position + Vector2(124, 42), said, EconDraw.fit(said, UiType.BODY, room), Color(UiColors.MINT, k), 3)
	var ids := _sheet_ids()
	if ids.is_empty():
		var ly := 126.0
		for line: String in GameSettings.wrap(NO_BUILDS, UiType.BODY, r.size.x - 60.0):
			EconDraw.text(c, r.position + Vector2(30, ly), line, UiType.BODY, Color(UiColors.MUTED, k), 3)
			ly += 34.0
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
		var bc: Color = KIND_COL.build if ok and afford else UiColors.DIM
		EconDraw.panel(c, rr, Color(bc, (0.14 if ok else 0.06) * k), UiShape.CARD, Color(bc, (0.8 if ok and afford else 0.35) * k), 2)
		var ic := rr.position + Vector2(50, rr.size.y * 0.5)
		c.draw_circle(ic, 34, Color(0, 0, 0, 0.35 * k))
		_draw_icon(c, d.icon, ic, 48, k if ok else 0.4 * k)
		var bt: BandThreat = threats.get(int(d.tier))
		var label_room := rr.size.x - 118.0
		for res: String in d.cost:
			label_room -= EconIcons.price_w(res, int(d.cost[res])) + 6.0
		var live := bt != null and bt.active   # the danger the colony is in now: say that this row answers it
		var big := GameSettings.large
		EconDraw.text(c, rr.position + Vector2(100, 26 if live else 32), str(d.label), EconDraw.fit(str(d.label), UiType.LABEL, label_room), Color(UiColors.TEXT, k if ok else 0.5 * k), 4)
		var sub := str(d.desc) if ok else "Unlocks when its threat appears"
		if live:
			EconDraw.text(c, rr.position + Vector2(100, 96 if big else 82), "Answers: %s" % bt.title, EconDraw.fit("Answers: %s" % bt.title, UiType.SMALL, rr.size.x - 112.0), Color(bt.accent().lightened(0.25), k), 3)
		EconDraw.text(c, rr.position + Vector2(100, (68 if big else 55) if live else (80 if big else 70)), sub, EconDraw.fit(sub, UiType.SMALL, rr.size.x - 112.0), Color(UiColors.CREAM, (0.9 if ok else 0.5) * k), 3)
		# cost chips, right-aligned
		var x := rr.end.x - 14
		var keys: Array = d.cost.keys()
		keys.reverse()
		for res: String in keys:
			x -= EconIcons.price_w(res, int(d.cost[res]))
			EconIcons.price(c, Vector2(x, rr.position.y + (24 if live else (28 if big else 32))), res, int(d.cost[res]), UiType.BODY, k)
			x -= 6
	if _scroll_max() > 0.0:   # a scroll hint: a slim bar on the right edge
		var f := _sheet_scroll / _scroll_max()
		var bh := lr.size.y * lr.size.y / (lr.size.y + _scroll_max())
		c.draw_rect(Rect2(r.end.x - 8, lr.position.y + (lr.size.y - bh) * f, 4, bh), Color(UiColors.GOOD, 0.6 * k))
	c.draw_set_transform(Vector2.ZERO)

func _draw_icon(c: CanvasItem, icon: Variant, at: Vector2, s: float, a := 1.0) -> void:
	if icon is Callable and (icon as Callable).is_valid():
		(icon as Callable).call(c, at, s)
	else:
		EconDraw.text_c(c, at, str(icon), int(s * 0.6), Color(1, 1, 1, a), 3)

func _draw_bar(c: Control) -> void:
	var d: Dictionary = BUILDS[_arm]
	var b := _bar_rect()
	EconDraw.panel(c, b, Color(UiColors.SHEET, 0.93), UiShape.CARD, Color(KIND_COL.build, 0.85), 3, 6)
	_draw_icon(c, d.icon, b.position + Vector2(46, 44), 46)
	EconDraw.text(c, b.position + Vector2(86, 28), str(d.label), UiType.LEAD, UiColors.TEXT, 4)
	var x := _x_rect()
	var line := ("Tap a green spot to preview it" if not _valid.is_empty() else ("No good spot yet: it goes where the trouble is" if _scan_found_wide and not _scan_wide else "Looking for a spot...")) if _ghost.x < 0 else ("Tap it again to build" if _ghost_why == "" else _ghost_why)
	EconDraw.text(c, b.position + Vector2(86, 62), line, EconDraw.fit(line, UiType.BODY, x.position.x - b.position.x - 94.0), UiColors.MINT if _ghost_why == "" else UiColors.BAD, 3)
	EconDraw.close_x(c, x.grow(-6))
	# cost, left of the X
	var cx := x.position.x - 8
	for res: String in d.cost:
		cx -= EconIcons.price_w(res, int(d.cost[res])) + 6.0
		EconIcons.price(c, Vector2(cx, b.position.y + 28), res, int(d.cost[res]))

var _bot_place := false   ## place_now (scripted players): the BUILD_NEAR limit is for taps and highlights

func _try_place(cell: Vector2i) -> void:
	var d: Dictionary = BUILDS[_arm]
	if _ghost.x >= 0 and absi(cell.x - _ghost.x) <= 1 and absi(cell.y - _ghost.y) <= 1:
		# second tap on the ghost: build it
		if _ghost_why != "":
			MsgLine.say(_ghost_why, MsgLine.HIGH, 2.0, UiColors.BAD, "lock")
			return
		if not Game.can_afford(d.cost):
			var miss := EconUpgrades.missing(d.cost)
			MsgLine.say("Need " + ", ".join(miss.keys().map(func(k: String) -> String: return "%d %s (%s)" % [miss[k], k, TopBarTaps.WHERE.get(k, "").get_slice(",", 0)])), MsgLine.HIGH, 3.6, UiColors.BAD, "lock")
			return
		var data: Variant = d.place.call(_ghost)
		if data == null or (data is bool and not data):
			MsgLine.say("Something is in the way now: pick another green spot", MsgLine.HIGH, 2.0, UiColors.BAD, "lock")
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
	_ghost_why = ("" if why else "It doesn't fit here: pick a green spot") if why is bool else str(why)
	if _ghost_why == "" and not _bot_place and not _near_ok(_ghost):
		_ghost_why = "Too far from the trouble: pick a green spot"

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
		var col := Color(UiColors.GAIN, 0.6 + 0.3 * GameSettings.wave(_t * 6.0)) if ok else Color(UiColors.ALARM, 0.8)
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
	var tw := EconDraw.text_width(t.status(), _status_fs(t.status()))
	return r.merge(Rect2(r.position.x + 30, r.position.y + 4, 60 + tw, 56)).grow(10)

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
	WorldLabels.reserve(_chip_hit().merge(_answers_hit()))   # (the arrow keeps off the chip)
	var acc := t.accent()
	var u := clampf(t.urgency(), 0.0, 1.0)
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * (4.0 + 6.0 * u))
	var sp := to_screen(WorldData.cell_to_pos(f))
	# (the world area minus a margin for the ring; the NEST / DIG FRONT buttons are reserved rects)
	var la := WorldLabels.area()
	var vr := Rect2(la.position.x + 10.0, la.position.y + 20.0, la.size.x - 30.0, la.size.y - 140.0)
	# ONE short callout per threat in the world (the chip carries the detail): "BEETLE RAID", "GAS 8s"
	# or, when that would only repeat the chip, the chip's own picture: the ring says where, the chip what
	var lbl := t.callout()
	if _repeats(t, lbl):
		lbl = ""
	var fs := UiType.LEAD
	if vr.has_point(sp):
		var rad := 40.0 + 10.0 * pulse
		WorldLabels.reserve(Rect2(sp - Vector2(46, 46), Vector2(92, 92)))   # (no hint is written over the ring)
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
				EconDraw.panel(c, pr, Color(UiColors.SHEET, 0.9), UiShape.CARD, Color(acc, 0.9), 3)
				EconDraw.text_c(c, pr.get_center() + Vector2(0, 1), lbl, fs, UiColors.TEXT, 4)
		elif not _raider_near(sp):   # (a raider there wears its own name tag)
			_badge(c, t, sp - Vector2(0, 54.0))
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
	# slide along the edge until the arrow is clear of the chip, the buttons and the minimap
	var along := Vector2(0, 1) if sx < sy else Vector2(1, 0)
	for off: float in [0.0, -60.0, 60.0, -120.0, 120.0, -180.0, 180.0, -240.0, 240.0]:
		var to := at + along * off
		if vr.grow(-30.0).has_point(to) and not WorldLabels.reserved_hit(Rect2(to - Vector2(44, 44), Vector2(88, 88)).merge(Rect2(to - dn * 34.0 - Vector2(28, 28), Vector2(56, 56)))):
			at = to
			break
	lbl = lbl.replace(" HERE", " THIS WAY")
	var side := Vector2(-dn.y, dn.x)
	var tip := at + dn * 34.0
	c.draw_colored_polygon(PackedVector2Array([tip + dn * 6.0, at - side * 30.0 - dn * 4.0, at + side * 30.0 - dn * 4.0]), Color(0, 0, 0, 0.6))
	c.draw_colored_polygon(PackedVector2Array([tip, at - side * 24.0, at + side * 24.0]), Color(acc, 0.8 + 0.2 * pulse))
	if lbl == "":
		_arrow_r = Rect2(at - Vector2(40, 40), Vector2(80, 80)).grow(8)
		_badge(c, t, at - dn * 34.0)
		return
	var txt := lbl
	var tw2 := EconDraw.text_width(txt, UiType.LEAD)
	var pc := at - dn * 46.0
	_arrow_r = Rect2(at - Vector2(40, 40), Vector2(80, 80)).grow(8)
	# the label beside the arrow: behind it, else above / below it (clear of the chip and the buttons)
	var pr2 := Rect2()
	for off: Vector2 in [Vector2.ZERO, Vector2(0, -70), Vector2(0, 70), Vector2(0, -130)]:
		pr2 = WorldLabels.fit(Rect2(pc.x - tw2 * 0.5 - 16.0 + off.x, pc.y - 22.0 + off.y, tw2 + 32.0, 44.0))
		if not WorldLabels.reserved_hit(pr2):
			break
	if WorldLabels.ask("threat:%d" % t.band_tier, WorldLabels.THREAT, pr2, "threat:%d" % t.band_tier):
		EconDraw.panel(c, pr2, Color(UiColors.SHEET, 0.88), UiShape.CARD, Color(acc, 0.9), 3)
		EconDraw.text_c(c, pr2.get_center() + Vector2(0, 1), txt, UiType.LEAD, UiColors.TEXT, 4)
		_arrow_r = pr2.merge(_arrow_r).grow(8)

func _raider_near(sp: Vector2) -> bool:
	for r in m.js.raiders:
		if is_instance_valid(r) and r.visible_in_world() and to_screen(r.position).distance_to(sp) < 130.0:
			return true
	return false

## An arrow at the edge of the view already points at a threat.
func points_off_screen() -> bool:
	return _arrow_r.has_area()

## Does this callout only say the threat's name (and its countdown) again?
func _repeats(t: BandThreat, lbl: String) -> bool:
	return lbl != "" and lbl.begins_with(t.title.to_upper().get_slice(" ", 0))

## The chip's round icon, small, on the marker in the world.
func _badge(c: Control, t: BandThreat, at: Vector2) -> void:
	c.draw_circle(at, 25.0, Color(UiColors.SHEET, 0.92))
	c.draw_arc(at, 25.0, 0, TAU, 32, Color(t.accent(), 0.95), 3.0, true)
	t.draw_icon(c, at, 32)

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
	if not _near_ok(cell):
		return false
	var why: Variant = BUILDS[_arm].can_place.call(cell)
	return why if why is bool else str(why) == ""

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
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 4.0)
	var fill := Color(UiColors.GAIN, 0.16 + 0.1 * pulse)
	var line := Color(UiColors.GAIN, 0.55 + 0.3 * pulse)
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
				_touch_moved = false
				return
			return
		if _chip_threat() != null and (_chip_hit().has_point(p) or _answers_hit().has_point(p)):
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
		if _card != null:
			var fresh: bool = _card_press.get(e.index, false)
			_card_press.erase(e.index)
			if fresh and _card_t > 0.6:
				var ct := _card
				var show := _card_show_rect(_card_rect(ct)).grow(6).has_point(p)
				var ri := _card_row_at(p)
				if ri >= 0:
					_follow_row(ct.answers[ri])
					return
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
			if not _sheet_rect().has_point(p) or _sheet_x().grow(8).has_point(p):
				close_sheet()
				return
			var ids := _sheet_ids()
			for i in ids.size():
				if _row_rect(i).has_point(p) and _list_rect().has_point(p):
					var id: String = ids[i]
					if not Game.can_afford(BUILDS[id].cost):
						var miss := EconUpgrades.missing(BUILDS[id].cost)
						_note = "%s needs %s more" % [BUILDS[id].label, ", ".join(miss.keys().map(func(k): return "%d %s" % [miss[k], k]))]
						_note_at = TopBarTaps.where_all(miss.keys())
						_note_t = _t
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
		if t != null and _answers_hit().has_point(p):
			show_card(t)
			return
		if t != null and (_chip_hit().has_point(p) or (_arrow_r.has_area() and _arrow_r.has_point(p))):
			# the chip (icon or pill) and the edge arrow fly to the live threat; "Answers" beside it opens
			# the threat's card, and so does the chip while the camera is already there
			var fp := to_screen(WorldData.cell_to_pos(_where(t)))
			var vc := Vector2(ui.size.x * 0.5, (m.TOP_H + ui.size.y - JobsBar.PANEL_H) * 0.5)
			if _focus_hold > 0.0 and fp.distance_to(vc) < 220.0 and _chip_hit().has_point(p):
				show_card(t)
			else:
				focus_threat(t)

func _own(e: InputEventScreenTouch) -> void:
	_swallow[e.index] = true
	get_viewport().set_input_as_handled()
