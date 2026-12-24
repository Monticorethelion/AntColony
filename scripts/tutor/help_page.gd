class_name SliceHelp
extends Control
## Menu > Settings > Help: everything the Queen explains, to read again at any time, and a list of the
## threats met so far (a tap opens that threat's card with its answers). It lies over the Settings sheet.

const ACCENT := UiColors.GOLD
const MAX_W := 700.0
const TILE_H := 84.0
const GAP := 10.0
const TABS := ["Digging", "Colony", "Tools", "Threats"]
## tab -> [tip id, title]; the text is the Queen's own (guide_tips.gd)
const TOPICS := [
	[["bite", "Biting"], ["pips", "Bite strength"], ["hard", "Hard rock"], ["ore", "Ore veins"],
		["mark", "Marking"], ["look", "Looking around"], ["depth", "How deep we are"], ["shop", "Upgrades"]],
	[["crew", "The crew"], ["jobs", "Jobs"], ["evolve", "New castes"], ["storm", "Storms"],
		["flood", "Flooding"], ["raider", "Raiders"], ["threat", "Threats"], ["front", "Finding back"]],
	[["build", "Building"], ["seal", "Sealing"], ["cistern", "Cisterns"], ["slope", "Slopes"],
		["res", "Resources"], ["plus", "Moving ants"], ["back", "Back and pause"], ["wall", "Walls"]],
]
const MORE := {
	"pips": "The small dots beside your bite are your strength. A bite spends some, harder rock spends more, and they fill again while you rest.",
	"mark": "With Mark on, drag over earth and my diggers will take it, as long as it touches a tunnel. A wrong stroke? Tap Undo, or rub it out with Clear.",
	"build": "Menu > Build holds the answers to every threat you have met. Pick one and the good spots turn green: tap a spot to see it, tap it again to build it.",
	"seal": "Menu > Water tools > Seal closes a tunnel from wall to wall. Tap to see it, tap again to build. A seal keeps rain out, and ants still find another way round.",
	"cistern": "Menu > Water tools > Cistern digs a tank in a low tunnel floor for 6 dirt. The rain it catches feeds the gardens, and the gardens give sugar. When it is full, seal the mouth.",
	"slope": "Menu > Water tools > Slope turns running water left or right along a tunnel. Tap Slope again to change its side.",
	"res": "Tap a resource at the top to hear where it lies. Dirt, clay and stone pay for jaws. Sugar and fungus raise daughters. Iron and amber pay for the deep.",
	"plus": "+ sends the nearest spare ant to a job, - calls one back. Hold either to move many. Tap the card itself, then an ant, to choose that very ant.",
	"back": "Back closes what is open. With nothing open it pauses the game, and so does leaving the app.",
	"wall": "Pick Wall and drag over open tunnel, then put ants on the Wall job. Each tile costs 1 dirt. Water and beetles stop at a wall, and so do you.",
}

var guide: SliceGuide
var top := 112.0
var _tab := 0
var _pick := "bite"
var _down := Vector2(-1, -1)
var _mid: Control          ## the text and the tiles; they scroll when the window is short
var _scroll := 0.0
var _moved := 0.0

func _ready() -> void:
	_mid = Control.new()
	_mid.clip_contents = true
	_mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mid.draw.connect(_draw_mid)
	add_child(_mid)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

signal left            ## closed, when it was opened on its own (from the pause card) and not over Settings
var alone := false

func open() -> void:
	alone = false
	visible = true
	_tab = 0
	_pick = "bite"
	_scroll = 0.0
	queue_redraw()

func leave() -> void:
	visible = false
	if alone:
		alone = false
		left.emit()

func _met() -> Array:
	var out := []
	if ThreatDirector.inst != null:
		for tier: int in ThreatDirector.inst.known:
			if ThreatDirector.inst.threats.get(tier) != null:
				out.append(tier)
	out.sort()
	return out

func _text() -> String:
	return MORE[_pick] if MORE.has(_pick) else guide.tip_text(_pick)

const TOP := 92.0 + 84.0 + 18.0      ## title and tabs: they stay put, and so does Back at the bottom
const FOOT := 18.0 + 84.0 + 28.0

## How tall the text and the tiles are together.
func _mid_h(w: float) -> float:
	if _tab < 3:
		return _box_h(w) + 16.0 + 4.0 * (TILE_H + GAP)
	return maxf(ceilf(_met().size() * 0.5), 2.0) * (TILE_H + GAP)

func _panel() -> Rect2:
	var w := minf(size.x - 40.0, MAX_W)
	var h := minf(TOP + _mid_h(w) + FOOT, size.y - minf(top, 60.0) - 24.0)
	return Rect2((size.x - w) * 0.5, clampf((size.y - h) * 0.5, minf(top, size.y - h - 12.0), size.y), w, h)

## The part of the page the text and the tiles show through.
func _window() -> Rect2:
	var p := _panel()
	return Rect2(p.position + Vector2(4.0, TOP), p.size - Vector2(8.0, TOP + FOOT - 2.0))

func _scroll_max() -> float:
	var w := _window()
	return maxf(_mid_h(_panel().size.x) - w.size.y, 0.0)

func _box_h(w: float) -> float:
	return GameSettings.wrap(_text(), _fs(), w - 56.0 - 44.0).size() * (_fs() + 9.0) + 40.0

func _fs() -> int:
	return int(25 * GameSettings.text_k())

func _tab_rect(i: int) -> Rect2:
	var p := _panel()
	var w := (p.size.x - 56.0 - 30.0) / 4.0
	return Rect2(p.position.x + 28.0 + i * (w + 10.0), p.position.y + 92.0, w, 84.0)

func _tile_rect(i: int) -> Rect2:
	var p := _panel()
	var y := p.position.y + TOP - _scroll + (_box_h(p.size.x) + 16.0 if _tab < 3 else 0.0)
	var w := (p.size.x - 56.0 - GAP) * 0.5
	return Rect2(p.position.x + 28.0 + (i % 2) * (w + GAP), y + (i / 2) * (TILE_H + GAP), w, TILE_H)

func _x_rect() -> Rect2:
	var p := _panel()
	return Rect2(p.end.x - 28.0 - 68.0, p.position.y + 12.0, 72, 72)

func _done_rect() -> Rect2:
	var p := _panel()
	return Rect2(p.position.x + 28.0, p.end.y - 28.0 - 84.0, p.size.x - 56.0, 84.0)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = e.position
			_moved = 0.0
		elif _down.x >= 0.0:
			var a := _down
			_down = Vector2(-1, -1)
			if _moved < 14.0 or _scroll_max() <= 0.0:   # (else it was a scroll)
				_tap(a, e.position)
	elif e is InputEventMouseMotion and _down.x >= 0.0 and _scroll_max() > 0.0:
		_moved += absf(e.relative.y)
		_scroll = clampf(_scroll - e.relative.y, 0.0, _scroll_max())
		queue_redraw()
	accept_event()

func _tap(a: Vector2, p: Vector2) -> void:
	var on := func(r: Rect2) -> bool: return r.has_point(a) and r.has_point(p)
	if on.call(_done_rect()) or on.call(_x_rect().grow(6)) or (not _panel().has_point(a) and not _panel().has_point(p)):
		leave()
		return
	for i in TABS.size():
		if on.call(_tab_rect(i)):
			_tab = i
			_scroll = 0.0
			if i < 3:
				_pick = TOPICS[i][0][0]
	if not _window().has_point(a):
		pass
	elif _tab < 3:
		for i in TOPICS[_tab].size():
			if on.call(_tile_rect(i)):
				_pick = TOPICS[_tab][i][0]
				_scroll = 0.0   # (the text it opens stands at the top)
	else:
		var met := _met()
		for i in met.size():
			if on.call(_tile_rect(i)):
				visible = false
				threat_asked.emit(ThreatDirector.inst.threats[met[i]])
	queue_redraw()

signal threat_asked(t: BandThreat)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	var p := _panel()
	EconDraw.panel(self, p, Color(UiColors.SHEET, 1.0), UiShape.SHEET, Color(ACCENT, 0.7), 3, 10)
	EconDraw.text(self, p.position + Vector2(28, 50), "Help", UiType.TITLE, UiColors.TEXT, 5)
	EconDraw.close_x(self, _x_rect())
	for i in TABS.size():
		var r := _tab_rect(i)
		var sel := i == _tab
		EconDraw.panel(self, r, Color(ACCENT, 0.95) if sel else Color(1, 1, 1, 0.07), UiShape.CARD, Color(ACCENT, 0.5), 0 if sel else 2)
		EconDraw.text_c(self, r.get_center(), TABS[i], UiType.LEAD, UiColors.INK if sel else UiColors.TEXT, 0 if sel else 3)
	var d := _done_rect()
	EconDraw.panel(self, d, UiColors.GOLD, UiShape.CARD)
	EconDraw.text_c(self, d.get_center(), "Back", UiType.LABEL, UiColors.INK, 0)
	_scroll = clampf(_scroll, 0.0, _scroll_max())
	var w := _window()
	_mid.position = w.position
	_mid.size = w.size
	_mid.queue_redraw()
	if _scroll < _scroll_max() - 4.0:   # more below
		var c := Vector2(p.get_center().x, w.end.y + 1.0)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-16, -2), c + Vector2(16, -2), c + Vector2(0, 11)]), ACCENT)

func _draw_mid() -> void:
	var p := _panel()
	_mid.draw_set_transform(-_window().position)
	if _tab < 3:
		var b := Rect2(p.position.x + 28.0, p.position.y + TOP - _scroll, p.size.x - 56.0, _box_h(p.size.x))
		EconDraw.panel(_mid, b, Color(1, 1, 1, 0.05), UiShape.CARD)
		var y := b.position.y + 20.0 + _fs() * 0.5
		for l: String in GameSettings.wrap(_text(), _fs(), b.size.x - 44.0):
			EconDraw.text(_mid, Vector2(b.position.x + 22.0, y), l, _fs(), UiColors.TEXT, 3)
			y += _fs() + 9.0
		for i in TOPICS[_tab].size():
			_tile(_tile_rect(i), TOPICS[_tab][i][1], TOPICS[_tab][i][0] == _pick, null)
	else:
		var met := _met()
		if met.is_empty():
			EconDraw.text_c(_mid, Vector2(p.get_center().x, _tile_rect(0).end.y), "None met yet. Each layer has its own.", UiType.LEAD, UiColors.SHINE, 3)
		for i in met.size():
			var t: BandThreat = ThreatDirector.inst.threats[met[i]]
			_tile(_tile_rect(i), t.title, false, t)

func _tile(r: Rect2, title: String, sel: bool, t: BandThreat) -> void:
	EconDraw.panel(_mid, r, Color(1, 1, 1, 0.16 if sel else 0.06), UiShape.CARD, Color(ACCENT, 0.9) if sel else Color(1, 1, 1, 0.25), 3 if sel else 2)
	var x := r.position.x + 20.0
	if t != null:
		t.draw_icon(_mid, Vector2(r.position.x + 42.0, r.get_center().y), 36)
		x += 60.0
	EconDraw.text(_mid, Vector2(x, r.get_center().y), title, EconDraw.fit(title, UiType.LEAD, r.end.x - x - 8.0), UiColors.TEXT, 3)
