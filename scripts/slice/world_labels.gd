class_name WorldLabels
extends RefCounted
## ONE alert lane for text in the world view (the label arbiter). Every drawer of a text label that
## sits over the world (threat callouts, TAP TO BITE / EXTEND SHAFT, "+stone this way", RAIDER tags,
## threat pin labels, floaters, band names ...) asks here before it draws:
##   if WorldLabels.ask("ghost", WorldLabels.TUTOR, rect): draw it
## Rules, enforced here and nowhere else:
##   - at most BUDGET text labels in the world view at once, by priority
##     (THREAT callout > TUTOR prompt (bite / extend shaft) > HINT > LOW chatter);
##   - a label never overlaps a higher-ranked one, nor a reserved rect (threat chip, NEST / DIG FRONT
##     buttons, minimap) - reserve() them each frame;
##   - only inside area(): between the top bar + message line and the bottom panel (fit() clamps);
##   - nothing at all while a modal sheet is up (Shop, Build, Evolve, Brood, Menu, threat / layer /
##     storm cards, the upgrade tour): modal().
## Drawers run in different nodes in no fixed order, so the decision uses the previous frame's requests
## (one frame of latency; a label that keeps asking keeps its slot - no flicker).

enum { LOW, HINT, TUTOR, THREAT }
const BUDGET := 3

static var m: Node = null            ## main.gd (set by setup); without it every ask() is granted
static var modal_checks: Array[Callable] = []   ## extra "a sheet is up" checks (pieces add their own)
static var _frame := -1
static var _cur: Array = []          ## this frame's asks: {key, prio, rect, ok}
static var _prev: Array = []
static var _res_cur: Array[Rect2] = []
static var _res_prev: Array[Rect2] = []
static var _modal_frame := -1
static var _modal := false

static func setup(main: Node) -> void:
	m = main
	modal_checks.clear()
	_cur.clear()
	_prev.clear()
	_res_cur.clear()
	_res_prev.clear()

static func _roll() -> void:
	var f := Engine.get_process_frames()
	if f != _frame:
		_frame = f
		_prev = _cur
		_cur = []
		_res_prev = _res_cur
		_res_cur = []

## The screen rect world labels may use: under the top bar AND the message line, over the bottom
## panel, left of the depth gauge.
static func area() -> Rect2:
	if m == null or not is_instance_valid(m):
		return Rect2(0, 0, 720, 1280)
	var top: float = float(m.TOP_H) + 34.0 + MsgLine.H + 6.0
	var bottom: float = float(m.view_size.y) - JobsBar.PANEL_H - 6.0
	return Rect2(6.0, top, float(m.view_size.x) - 6.0 - 26.0, bottom - top)

## The world view's rect for non-text overlays (ghost tiles, rings): between top bar and bottom panel.
static func view_area() -> Rect2:
	if m == null or not is_instance_valid(m):
		return Rect2(0, 0, 720, 1280)
	return Rect2(0, float(m.TOP_H), float(m.view_size.x), float(m.view_size.y) - JobsBar.PANEL_H - float(m.TOP_H))

## A rect moved (not resized) to sit inside area().
static func fit(r: Rect2) -> Rect2:
	var a := area()
	r.position.x = clampf(r.position.x, a.position.x, maxf(a.position.x, a.end.x - r.size.x))
	r.position.y = clampf(r.position.y, a.position.y, maxf(a.position.y, a.end.y - r.size.y))
	return r

## Some sheet / card owns the screen: world labels, chips and markers stand down.
static func modal() -> bool:
	if m == null or not is_instance_valid(m):
		return false
	var f := Engine.get_process_frames()
	if f == _modal_frame:
		return _modal
	_modal_frame = f
	_modal = _check_modal()
	return _modal

static func _check_modal() -> bool:
	if m.menu != null and m.menu.is_open():
		return true
	if m.econ != null and (m.econ.shop.is_open() or m.econ.shop.visible):
		return true
	if (m.tree != null and m.tree.is_shown()) or (m.sheet != null and m.sheet.visible):
		return true
	if Economy.is_staging():
		return true
	if m.econ != null and m.econ.reveal_card.showing():
		return true
	if m.late != null and m.late.card_showing():
		return true
	if m.storm_prompt != null and m.storm_prompt.showing():
		return true
	var td := ThreatDirector.inst
	if td != null and (td.card_showing() or td._sheet):
		return true
	for c in modal_checks:
		if c.is_valid() and bool(c.call()):
			return true
	return false

## A rect no label may cover this frame (a chip, a button). Call every frame it is shown.
static func reserve(r: Rect2) -> void:
	_roll()
	_res_cur.append(r)

## Does r cover a reserved rect (last frame's chip / buttons)? (lets a drawer pick another spot first)
static func reserved_hit(r: Rect2) -> bool:
	_roll()
	for q in _res_prev:
		if q.intersects(r):
			return true
	return false

## May this label draw now? key: stable per label ("threat:2", "ghost"); prio: LOW..THREAT; rect: its
## screen rect (after fit()); group: labels of one threat share one ("threat:10") - only the best-ranked
## of a group shows. Ask every frame the label wants to show.
static func ask(key: String, prio: int, rect: Rect2, group := "") -> bool:
	_roll()
	var e := {"key": key, "prio": prio, "rect": rect, "ok": false, "group": group}
	_cur.append(e)
	if not is_instance_valid(m):
		return true
	if modal():
		return false
	if not area().grow(1.0).encloses(rect):
		return false
	for r in _res_prev:
		if r.intersects(rect):
			return false
	var above := 0
	for p: Dictionary in _prev:
		if p.key == key or not p.ok:
			continue
		if int(p.prio) > prio or (int(p.prio) == prio and str(p.key) < key):
			if group != "" and str(p.get("group", "")) == group:
				return false   # one world callout per threat (group): the better-ranked one speaks
			above += 1
			if (p.rect as Rect2).intersects(rect):
				return false
	var now := 0   # hard cap within this frame too (two new labels in one frame can't both slip in)
	for c: Dictionary in _cur:
		if c.ok:
			now += 1
	e.ok = above < BUDGET and now < BUDGET
	return e.ok

## Screen rect of world-space text (centred at world point p, font px fs in world units).
static func world_rect(ci: CanvasItem, p: Vector2, w: float, h: float) -> Rect2:
	var xf := ci.get_viewport().get_canvas_transform()
	var s := xf.get_scale().x
	var sp := xf * p
	return Rect2(sp - Vector2(w * s * 0.5, h * s * 0.5), Vector2(w * s, h * s))

## Labels granted last frame (for logs / checks).
static func shown() -> Array:
	return _prev.filter(func(e: Dictionary) -> bool: return e.ok).map(func(e: Dictionary) -> String: return str(e.key))
