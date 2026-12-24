class_name MsgLine
extends Control
## The game's ONE message line: a single pill just under the top bar. Every piece talks through it
## (EconToast forwards here while a MsgLine is in the tree), so only one thing speaks at a time.
##   MsgLine.say("Storm! Rain pours into the nest", MsgLine.ALARM, 2.6, UiColors.WATER, "info")
##   MsgLine.hint("Drag down from the shaft's end")   # standing coach line, shown only when idle
##   MsgLine.hold(2.5)  /  MsgLine.add_hold(callable)  # big moments own the screen: the line waits
## Rules: a higher priority cuts the current message short (it still gets ~0.7 s); the same text is
## never queued twice and a repeat within a few seconds is dropped; chatter (LOW) that waited too long
## is stale and dropped; a message cut off by a big moment goes back to the front of the queue.

enum { LOW, NORMAL, HIGH, ALARM }

const FS := UiType.LEAD
const MIN_FS := UiType.SMALL
const H := 50.0
const MAX_QUEUE := 4
const STALE := 5.0        ## LOW messages older than this when their turn comes are dropped
const REPEAT_GAP := 6.0   ## the same text again within this many seconds is dropped (below HIGH)
const FADE := 0.25

static var _inst: MsgLine

var y := 140.0            ## centre line of the pill (screen px)
var right_reserve := 0.0  ## px kept free at the right edge (e.g. a corner minimap): the pill centres left of it
var _queue: Array = []    ## {text, pri, secs, col, icon, at}
var _cur := {}
var _t := 0.0
var _pace := RedrawPace.new()
var _clock := 0.0
var _hint := ""
var _hint_col := UiColors.HONEY
var _hint_a := 0.0
var _hint_urgent := false
var _hint_front := false  ## the hint answers something the player just did: older messages wait behind it
var _front_at := 0.0      ## clock time it stepped in front
var _hold_until := -1.0
var _danger := Callable()
var _holds: Array[Callable] = []
var _recent := {}         ## text -> clock time it last left the screen
var _held_prev := false
var _low := 0.0           ## lower edge of the pill as last drawn

# ------------------------------------------------------------------ static API

static func active() -> bool:
	return _inst != null and is_instance_valid(_inst) and _inst.is_inside_tree()

## Queue a message. pri: MsgLine.LOW / NORMAL / HIGH / ALARM. icon: "info", "lock", "check", "up",
## "storm" or a resource id (draws its icon).
static func say(text: String, pri := NORMAL, secs := 2.4, col := UiColors.GOLD, icon := "info") -> void:
	if active() and text != "":
		_inst._push(text, pri, secs, col, icon)

## The answer to something the player just tapped (what a resource is, what opens a padlock): shown at
## once. What was up waits and comes back after it, an alarm included (the threat chip still shows that).
static func answer(text: String, secs := 4.0, col := UiColors.GOLD, icon := "info") -> void:
	if active() and text != "":
		_inst._answer(text, secs, col, icon)

## The standing hint (coach / what a tap does now). Shown only while nothing else is queued; "" clears.
## urgent (e.g. "Rain! Seal the nest mouth"): LOW chatter is dropped instead of covering it.
## front (a job was just armed: what to tap now): it takes the line at once. What was already showing or
## queued waits and carries on afterwards; an ALARM, and anything said after it, still comes first.
static func hint(text: String, col := UiColors.HONEY, urgent := false, front := false) -> void:
	if active():
		front = front and text != ""
		if front and not _inst._hint_front:
			_inst._front_at = _inst._clock
		_inst._hint_front = front
		_inst._hint = text
		_inst._hint_col = col
		_inst._hint_urgent = urgent and text != ""

## The player picked another tool or job: the next front hint steps ahead of what is showing now, too.
static func new_front() -> void:
	if active():
		_inst._hint_front = false

## A big moment owns the screen for `secs`: the line clears and the queue waits.
static func hold(secs: float) -> void:
	if active():
		_inst._hold_until = maxf(_inst._hold_until, _inst._clock + secs)

## Hold the line for as long as `c` returns true (reveal cards, cinematics, banners).
static func add_hold(c: Callable) -> void:
	if active():
		_inst._holds.append(c)

## While `c` returns true a danger needs the line: small talk waits (NORMAL) or is dropped (LOW).
static func hush_while(c: Callable) -> void:
	if active():
		_inst._danger = c

static func is_held() -> bool:
	return active() and _inst._held()

## Drop queued / visible messages that start with `prefix` ("" drops all of them).
static func clear(prefix := "") -> void:
	if not active():
		return
	_inst._queue = _inst._queue.filter(func(q: Dictionary) -> bool: return not (q.text as String).begins_with(prefix))
	if not _inst._cur.is_empty() and (_inst._cur.text as String).begins_with(prefix):
		_inst._cur.secs = minf(_inst._cur.secs, _inst._t)

## Where the message on screen ends (0 while there is none), so what points at the world stays below it.
static func bottom() -> float:
	return _inst._low if showing() != "" else 0.0

## Text on screen now ("" if none; the standing hint counts when it is the one showing).
static func showing() -> String:
	if not active():
		return ""
	if not _inst._cur.is_empty() and not _inst._waits(_inst._cur):
		return _inst._cur.text
	return _inst._hint if _inst._hint_a > 0.5 else ""

# ------------------------------------------------------------------ queue

func _enter_tree() -> void:
	_inst = self

func _exit_tree() -> void:
	if _inst == self:
		_inst = null

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _push(text: String, pri: int, secs: float, col: Color, icon: String) -> void:
	if icon == "lock" and pri >= ALARM:
		icon = "alert"
	if not _cur.is_empty() and _cur.text == text:
		_cur.secs = maxf(_cur.secs, _t + minf(secs, 1.5))   # still news: keep it up a bit longer
		return
	for q: Dictionary in _queue:
		if q.text == text:
			q.pri = maxi(q.pri, pri)
			return
	if pri < HIGH and _clock - float(_recent.get(text, -100.0)) < REPEAT_GAP:
		return
	var item := {"text": text, "pri": pri, "secs": secs, "col": col, "icon": icon, "at": _clock}
	var i := 0
	while i < _queue.size() and int(_queue[i].pri) >= pri:
		i += 1
	_queue.insert(i, item)
	if _queue.size() > MAX_QUEUE:
		_queue.pop_back()
	if not _cur.is_empty() and pri > int(_cur.pri):
		_cur.secs = minf(_cur.secs, maxf(_t, 0.7))   # let the current one finish quickly

func _answer(text: String, secs: float, col: Color, icon: String) -> void:
	_queue = _queue.filter(func(q: Dictionary) -> bool: return not q.get("answer", false))
	if not _cur.is_empty() and not _cur.get("answer", false) and float(_cur.secs) - _t > 0.6:
		var back: Dictionary = _cur.duplicate()
		back.secs = maxf(float(_cur.secs) - _t, 1.6)
		_queue.push_front(back)
	var item := {"text": text, "pri": HIGH, "secs": secs, "col": col, "icon": icon, "at": _clock + 0.001, "answer": true}
	if _held():
		_queue.push_front(item)
		_cur = {}
	else:
		_cur = item
	_t = 0.0

func _held() -> bool:
	if _clock < _hold_until:
		return true
	for c: Callable in _holds:
		if c.is_valid() and bool(c.call()):
			return true
	return false

## Does this message wait behind the hint?
func _waits(q: Dictionary) -> bool:
	return _hint_front and int(q.pri) < ALARM and float(q.at) <= _front_at

func _process(delta: float) -> void:
	_clock += delta
	var held := _held()
	if held:   # (a tip holds the world almost still; what it interrupts still fades at its usual pace)
		delta /= maxf(Engine.time_scale, 0.001)
	if held and not _held_prev and not _cur.is_empty():
		# a big moment starts: an important message it interrupts comes back afterwards
		if int(_cur.pri) >= NORMAL and _t < float(_cur.secs) * 0.6:
			var back: Dictionary = _cur.duplicate()
			back.at = _clock
			_queue.push_front(back)
		_cur.secs = minf(_cur.secs, _t)
	_held_prev = held
	if not _cur.is_empty() and not _waits(_cur):
		_t += delta
		if _t > float(_cur.secs) + FADE:
			_recent[_cur.text] = _clock
			_cur = {}
	if (_cur.is_empty() or _waits(_cur)) and not held:
		var danger: bool = not _queue.is_empty() and _danger.is_valid() and bool(_danger.call())
		while not _queue.is_empty():
			if _waits(_queue[0]):
				break
			if int(_queue[0].pri) == NORMAL and danger:
				break
			var q: Dictionary = _queue.pop_front()
			if int(q.pri) == LOW and (danger or _clock - float(q.at) > STALE or _hint_urgent):
				continue
			if not _cur.is_empty():   # (it was waiting behind the hint: it comes back after this one)
				_queue.push_back(_cur)
			_cur = q
			_t = 0.0
			break
	var want_hint := (_cur.is_empty() or _waits(_cur)) and not held and _hint != ""
	_hint_a = move_toward(_hint_a, 1.0 if want_hint else 0.0, delta * (4.0 if want_hint else 8.0))
	if _pace.live(not _cur.is_empty() or _hint_a > 0.0):
		queue_redraw()

# ------------------------------------------------------------------ drawing

func _fit(text: String, max_w: float) -> Array:   ## [lines, font size]
	var fs := int(FS * GameSettings.text_k())
	var low := int(MIN_FS * GameSettings.text_k())
	while fs > low and EconDraw.text_width(text, fs) > max_w:
		fs -= 1
	if EconDraw.text_width(text, fs) <= max_w:
		return [[text], fs]
	# still too long: two lines, split at the word nearest the middle
	var words := text.split(" ")
	var best := 1
	var best_d := INF
	for i in range(1, words.size()):
		var a := " ".join(words.slice(0, i))
		var b := " ".join(words.slice(i))
		var d := maxf(EconDraw.text_width(a, fs), EconDraw.text_width(b, fs))
		if d < best_d:
			best_d = d
			best = i
	while fs > MIN_FS and maxf(EconDraw.text_width(" ".join(words.slice(0, best)), fs), EconDraw.text_width(" ".join(words.slice(best)), fs)) > max_w:
		fs -= 1
	var two := [" ".join(words.slice(0, best)), " ".join(words.slice(best))]
	if two.any(func(l: String) -> bool: return EconDraw.text_width(l, fs) > max_w):   # a long one with large text: three lines
		return [GameSettings.wrap(text, fs, max_w), fs]
	return [two, fs]

func _draw() -> void:
	if not _cur.is_empty() and not _waits(_cur):
		var a := clampf(minf(_t / 0.15, (float(_cur.secs) + FADE - _t) / FADE), 0.0, 1.0)
		var pop := 1.0 + 0.08 * exp(-_t * 12.0) * (2.0 if int(_cur.pri) >= HIGH else 1.0)
		_pill(_cur.text, _cur.col, _cur.icon, a, pop, true)
	elif _hint_a > 0.0 and _hint != "":
		_pill(_hint, _hint_col, "hint", _hint_a, 1.0, false)

func _pill(text: String, col: Color, icon: String, a: float, pop: float, loud: bool) -> void:
	var span := size.x - right_reserve
	var fit := _fit(text, span - 120.0)
	var lines: Array = fit[0]
	var fs: int = fit[1]
	var tw := 0.0
	for l: String in lines:
		tw = maxf(tw, EconDraw.text_width(l, fs))
	var h := (H + (lines.size() - 1) * (fs + 4.0)) * pop
	var w := minf((tw + 84.0) * pop, span - 16.0)
	var cy := y + (h - H) * 0.5 - (1.0 - a) * 12.0
	var r := Rect2(span * 0.5 - w * 0.5, cy - h * 0.5, w, h)
	_low = r.end.y
	var bc := Color(col, a * (1.0 if loud else 0.55))
	if a > 0.05:
		WorldLabels.reserve(r.grow(4))   # (no world label / hint ever covers the message line)
	EconDraw.panel(self, r, Color(UiColors.SHEET, (0.94 if loud else 0.82) * a), minf(h * 0.5, 25.0), bc, 3 if loud else 2, 8)
	var ic := Vector2(r.position.x + 32 * pop, cy)
	_icon(icon, ic, bc, a)
	var tc := Color(UiColors.TEXT, a) if loud else Color(col.lightened(0.35), a)
	var ty := cy - (lines.size() - 1) * (fs + 4) * 0.5
	for l: String in lines:
		EconDraw.text(self, Vector2(r.position.x + 58 * pop, ty), l, fs, tc, 4, Color(0, 0, 0, 0.8 * a))
		ty += fs + 4

func _icon(kind: String, ic: Vector2, bc: Color, a: float) -> void:
	var ink := Color(UiColors.SHEET, a)
	match kind:
		"lock":
			EconDraw.lock(self, ic, 26.0, bc)
		"alert":   # danger: a warning triangle, not a padlock
			draw_colored_polygon(PackedVector2Array([ic + Vector2(0, -15), ic + Vector2(16, 13), ic + Vector2(-16, 13)]), bc)
			EconDraw.text_c(self, ic + Vector2(0, 3), "!", UiType.BODY, ink, 0)
		"check":
			draw_circle(ic, 14, bc)
			draw_polyline(PackedVector2Array([ic + Vector2(-7, 0), ic + Vector2(-2, 6), ic + Vector2(8, -6)]), ink, 4.0)
		"up":
			draw_circle(ic, 14, bc)
			draw_colored_polygon(PackedVector2Array([ic + Vector2(0, -9), ic + Vector2(8, 2), ic + Vector2(3, 2), ic + Vector2(3, 8), ic + Vector2(-3, 8), ic + Vector2(-3, 2), ic + Vector2(-8, 2)]), ink)
		"info":
			draw_circle(ic, 14, bc)
			EconDraw.text_c(self, ic, "!", UiType.BODY, ink)
		"storm":
			draw_circle(ic + Vector2(-5, -3), 8, bc)
			draw_circle(ic + Vector2(4, -5), 9, bc)
			draw_rect(Rect2(ic + Vector2(-12, -4), Vector2(24, 7)), bc)
			for k in 3:
				draw_line(ic + Vector2(-8 + k * 7, 7), ic + Vector2(-11 + k * 7, 14), bc, 2.5)
		"hint":   # a small pointing chevron: "here is what to do"
			draw_colored_polygon(PackedVector2Array([ic + Vector2(-6, -10), ic + Vector2(8, 0), ic + Vector2(-6, 10), ic + Vector2(-2, 0)]), bc)
		_:
			draw_circle(ic, 16, Color(EconIcons.color(kind).darkened(0.55), a))
			EconIcons.draw(self, kind, ic, 26.0, 0.0, a)
