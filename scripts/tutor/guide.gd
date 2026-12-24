class_name SliceGuide
extends Control
## The Queen: short tips, in her voice, that show up the first time a mechanic matters
## (scripts/tutor/guide_tips.gd lists them and when they fire). One card at a time, just above the job
## panel; the world holds almost still while it is up, and one tap anywhere puts it away. Each tip shows
## once (remembered across runs in GameSettings); "Tips off" on the card, or Menu > Settings, turns them
## off for returning players.

const PERSONA := "The Queen"
const ROLE := "mother of the colony"
const ACCENT := UiColors.GOLD
const COOLDOWN := 12.0      ## game seconds between two calm tips (urgent ones skip the wait)
const MIN_SHOW := 0.6       ## real seconds before a tap can put the card away (a tap already in flight can't)
const FS := UiType.LABEL
const PAD := 22.0

var bottom := 290.0         ## height of the job panel the card sits on
var can_show: Callable      ## () -> bool: nothing bigger owns the screen right now
var on_hide: Callable       ## () -> void: called when a card is put away

var _tips: Array = []       ## {id, text, cond: Callable, urgent: bool, target: Callable}
var _cur := {}
var _lines: Array[String] = []
var _a := 0.0               ## card fade-in (0..1)
var _shown_t := 0.0         ## real seconds the current card has been up
var _t := 0.0               ## real clock (animations)
var _cool := 0.0            ## game seconds until a calm tip may show
var _scan := 0.0
var _swallow := {}          ## touch index -> true: that finger's gesture belongs to the card
var _touch_seen := false    ## a real touchscreen: its emulated mouse twins are ignored
var _mouse_down := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_break_lines)   # (a phone folded or turned while a tip is up)

func _break_lines() -> void:
	if showing():
		_lines = GameSettings.wrap(_cur.text, _fs(), size.x - 32 - 150 - PAD)
		queue_redraw()

## Register a tip. cond is polled a few times a second; target (optional) returns a screen point the
## card points at, or Vector2(-1, -1).
func add_tip(id: String, text: String, cond: Callable, urgent := false, target: Callable = Callable()) -> void:
	_tips.append({"id": id, "text": text, "cond": cond, "urgent": urgent, "target": target})

## This tip is still to come (tips on, not seen yet).
func pending(id: String) -> bool:
	return GameSettings.tutorials and not GameSettings.seen.has(id)

func _fs() -> int:
	return int(FS * GameSettings.text_k())

## What a tip says (the Help page shows them again).
func tip_text(id: String) -> String:
	for t: Dictionary in _tips:
		if t.id == id:
			return t.text
	return ""

func showing() -> bool:
	return not _cur.is_empty()

func card_rect() -> Rect2:
	var h := PAD * 2.0 + 40.0 + _lines.size() * (_fs() + 8.0) + 86.0
	var y := size.y - bottom - h - 14.0
	var p := _target()
	if p.y > y - 20.0 and p.y < size.y - bottom:   # what it talks about is down here too: stand above it
		y = maxf(p.y - h - 60.0, 60.0)
	return Rect2(16, y, size.x - 32, h)

## The screen point the tip is about, or (-1, -1).
func _target() -> Vector2:
	var tgt: Callable = _cur.get("target", Callable())
	return tgt.call() if tgt.is_valid() else Vector2(-1, -1)

func _got_rect() -> Rect2:
	var r := card_rect()
	return Rect2(r.end.x - PAD - 190, r.end.y - PAD - 72, 190, 72)

func _off_rect() -> Rect2:
	var r := card_rect()
	return Rect2(r.end.x - PAD - 190 - 14 - 170, r.end.y - PAD - 72, 170, 72)

func show_tip(tip: Dictionary) -> void:
	_cur = tip
	_break_lines()
	_a = 0.0
	_shown_t = 0.0
	_mouse_down = false
	GameSettings.mark_seen(tip.id)
	GameSettings.frozen = true
	GameSettings.apply_speed()
	queue_redraw()

func dismiss() -> void:
	if _cur.is_empty():
		return
	_cur = {}
	_cool = COOLDOWN
	GameSettings.frozen = false
	GameSettings.apply_speed()
	if on_hide.is_valid():
		on_hide.call()
	queue_redraw()

func _process(delta: float) -> void:
	var rdt := delta / maxf(Engine.time_scale, 0.001)   # the card runs on real time (the world is held)
	_t += rdt
	if showing():
		_shown_t += rdt
		_a = minf(_a + rdt * 5.0, 1.0)
		if not GameSettings.tutorials:
			dismiss()
		queue_redraw()
		return
	_cool -= delta
	_scan -= rdt
	if _scan > 0.0 or not GameSettings.tutorials:
		return
	_scan = 0.25
	if can_show.is_valid() and not can_show.call():
		return
	for tip: Dictionary in _tips:
		if GameSettings.seen.has(tip.id):
			continue
		if not tip.urgent and _cool > 0.0:
			continue
		if tip.cond.call():
			show_tip(tip)
			return

# ------------------------------------------------------------------ input (modal while a card is up)

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		_touch_seen = true
		if e.pressed and showing():
			_swallow[e.index] = true
			get_viewport().set_input_as_handled()
		elif not e.pressed and _swallow.has(e.index):
			_swallow.erase(e.index)
			get_viewport().set_input_as_handled()
			_release(e.position)
	elif e is InputEventScreenDrag and _swallow.has(e.index):
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		# desktop / emulated mouse: the same rules (a touch's emulated twin finds the card already gone)
		if showing():
			get_viewport().set_input_as_handled()
			if _touch_seen:
				return
			if e.pressed:
				_mouse_down = true
			elif _mouse_down:
				_mouse_down = false
				_release(e.position)

func _release(p: Vector2) -> void:
	if not showing() or _shown_t < MIN_SHOW:
		return
	if _off_rect().grow(6).has_point(p):
		GameSettings.set_tutorials(false)
		MsgLine.say("Tips off. Turn them back on in Menu > Settings", MsgLine.HIGH, 3.0, ACCENT, "info")
	dismiss()

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not showing():
		return
	var k := _a * _a * (3.0 - 2.0 * _a)
	# the world dims a little: it is holding still while the Queen speaks
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, size.y - bottom)), Color(0, 0, 0, 0.28 * k))
	var r := card_rect()
	draw_set_transform(Vector2(0, (1.0 - k) * 40.0 if GameSettings.motion else 0.0))
	EconDraw.panel(self, r, Color(UiColors.SHEET, 0.97 * k), UiShape.SHEET, Color(ACCENT, 0.75 * k), 3, 10)
	var pc := r.position + Vector2(PAD + 56, PAD + 62)
	_portrait(pc, 52.0, k)
	var tx := r.position.x + PAD + 130
	EconDraw.text(self, Vector2(tx, r.position.y + PAD + 18), PERSONA.to_upper(), UiType.LABEL, Color(ACCENT, k), 4)
	var rx := tx + EconDraw.text_width(PERSONA.to_upper(), UiType.LABEL) + 14.0
	if rx + EconDraw.text_width(ROLE, UiType.BODY) < r.end.x - 12.0:
		EconDraw.text(self, Vector2(rx, r.position.y + PAD + 20), ROLE, UiType.BODY, Color(UiColors.SHINE, 0.75 * k), 3)
	var y := r.position.y + PAD + 40.0 + _fs() * 0.5 + 10.0
	for l in _lines:
		EconDraw.text(self, Vector2(tx, y), l, _fs(), Color(UiColors.TEXT, k), 4)
		y += _fs() + 8.0
	var ready := _shown_t >= MIN_SHOW
	var g := _got_rect()
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 4.0)
	EconDraw.panel(self, g, Color(ACCENT, (0.85 + 0.15 * pulse) * k if ready else 0.4 * k), UiShape.CARD)
	EconDraw.text_c(self, g.get_center(), "Got it", UiType.LABEL, Color(UiColors.INK, k), 0)
	var o := _off_rect()
	EconDraw.panel(self, o, Color(1, 1, 1, 0.06 * k), UiShape.CARD, Color(1, 1, 1, 0.35 * k), 2)
	EconDraw.text_c(self, o.get_center(), "Tips off", UiType.LEAD, Color(UiColors.TEXT, 0.85 * k), 2)
	draw_set_transform(Vector2.ZERO)
	_pointer(k)

## A bobbing arrow at the thing the tip talks about (a job card's +, the Menu button, ...).
func _pointer(k: float) -> void:
	var p := _target()
	if p.x <= 0.0:   # (-1, -1) or a button that isn't drawn
		return
	var col := Color(ACCENT, 0.95 * k)
	var bob := GameSettings.wave(_t * 6.0) * 7.0
	var r := card_rect()
	if p.y > r.end.y:   # below the card (the job panel, a sign): a pulsing ring on it (no room for an arrow)
		var ph := GameSettings.beat(_t * 1.2)
		draw_arc(p, 34.0 + bob * 0.4, 0, TAU, 32, col, 5.0)
		draw_arc(p, 34.0 + ph * 26.0, 0, TAU, 32, Color(col, col.a * (1.0 - ph)), 3.0)
	elif p.y < r.position.y:
		draw_arc(p, 30.0 + bob * 0.5, 0, TAU, 32, col, 4.0)
		var tip2 := p + Vector2(0, 38 - bob)
		draw_colored_polygon(PackedVector2Array([tip2, tip2 + Vector2(-16, 22), tip2 + Vector2(16, 22)]), col)

## The Queen: a broad, glossy head with a three-point crest, long swept antennae, amber eyes and the
## stubs of her shed wings behind her; she breathes slowly and her crest glints.
func _portrait(c: Vector2, s: float, k: float) -> void:
	draw_circle(c, s + 6.0, Color(ACCENT, 0.25 * k))
	draw_circle(c, s, Color(0.16, 0.08, 0.12, k))
	var body := Color(0.5, 0.2, 0.18, k)
	var dark := Color(0.2, 0.06, 0.1, k)
	var gold := Color(UiColors.HONEY, k)
	var breathe := 1.0 + GameSettings.wave(_t * 1.3) * 0.02
	var hc := c + Vector2(0, 10)
	# shed-wing stubs behind the head
	for sd in [-1.0, 1.0]:
		var w := PackedVector2Array([hc + Vector2(sd * 18, 4), hc + Vector2(sd * 46, -10), hc + Vector2(sd * 44, 8), hc + Vector2(sd * 22, 16)])
		draw_colored_polygon(w, Color(0.85, 0.8, 0.95, 0.28 * k))
	# antennae, long and swept back
	var sway := GameSettings.wave(_t * 1.1) * 0.06
	for sd in [-1.0, 1.0]:
		var base := hc + Vector2(sd * 13.0, -24.0)
		var mid := base + Vector2(sd * 6.0, -20.0).rotated(sway * sd)
		var end := mid + Vector2(sd * 20.0, -6.0).rotated(sway * sd * 2.0)
		var ant_col := Color(0.66, 0.34, 0.36, k)
		draw_line(base, mid, ant_col, 4.0)
		draw_line(mid, end, ant_col, 3.0)
		draw_circle(end, 3.5, gold)
	# head
	var pts := PackedVector2Array()
	for i in 28:
		var ang := TAU * i / 28.0
		pts.append(hc + Vector2(cos(ang) * 31.0, sin(ang) * 26.0) * breathe)
	draw_colored_polygon(pts, body)
	draw_arc(hc, 28.0, PI * 1.1, PI * 1.6, 10, Color(1, 0.75, 0.85, 0.4 * k), 4.0)
	# small elegant mandibles
	draw_line(hc + Vector2(-9, 22), hc + Vector2(-4, 31), dark, 5.0)
	draw_line(hc + Vector2(9, 22), hc + Vector2(4, 31), dark, 5.0)
	# calm amber eyes (a slow blink)
	var blink := 1.0 if fmod(_t, 5.0) > 0.14 else 0.15
	for sd in [-1.0, 1.0]:
		var ec := hc + Vector2(sd * 17.0, -1.0)
		draw_set_transform(ec, sd * 0.35, Vector2(0.75, 1.25 * blink))
		draw_circle(Vector2.ZERO, 7.0, Color(UiColors.EDGE, k))
		draw_circle(Vector2.ZERO, 4.0, Color(UiColors.LAVA, k))
		draw_circle(Vector2(-1.5, -2.0), 1.8, Color(1, 1, 1, 0.85 * k))
		draw_set_transform(Vector2.ZERO)
	# the crest: three gold points on the brow, one gem that glints
	var cy := hc.y - 22.0
	var crest := PackedVector2Array([Vector2(hc.x - 16, cy + 6), Vector2(hc.x - 12, cy - 8), Vector2(hc.x - 5, cy + 1),
		Vector2(hc.x, cy - 13), Vector2(hc.x + 5, cy + 1), Vector2(hc.x + 12, cy - 8), Vector2(hc.x + 16, cy + 6)])
	draw_colored_polygon(crest, gold)
	draw_circle(Vector2(hc.x, cy + 1), 3.5, Color(0.65, 0.3, 1.0, k))
	draw_circle(Vector2(hc.x - 1, cy), 1.4, Color(1, 1, 1, (0.4 + 0.6 * maxf(sin(_t * 2.2), 0.0)) * k))
