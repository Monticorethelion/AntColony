class_name EconRevealStage
extends Node
## Breakthrough staging, run by Economy whenever a Mandibles upgrade takes effect (by hand or scripted):
##   0.00  camera pushes in on the spot where the colony was blocked
##   0.55  CRACK: the lock wave shatters the layer (EconLockFx), shake, Game.event "breakthrough"
##   0.80  the veil over the ground beyond starts burning away from the break (EconFrontier.play)
##   1.05  camera pulls back to frame the newly opened ground; the reveal card names it and lists
##         what is down there (EconRevealCard)
##   4.40  camera settles on the newly opened ground (break at the top, the next barrier in view at the
##         bottom when it fits at a readable zoom, clear of the HUD and the bottom buttons); control is
##         handed back
## Input is locked from the purchase (hold()) to the hand-back: every touch/click is swallowed before the
## GUI sees it, so no button (UPGRADES, Menu...) can open anything over the cinematic. Any tap skips
## straight to the settle (the crack still lands), and a finger that touched during the tour stays
## swallowed until it lifts, plus a short guard after the hand-back, so no tap meant for the cinematic
## ever reaches the world (a stray dig mark) or a button.

signal cracked(origin: Vector2)
signal finished

const PUSH_T := 0.4
const VEIL_T := 0.55
const PULL_T := 0.75
const HOLD_END := 2.6
const BACK_T := 0.6
const SKIP_AFTER := 0.12      ## a tap this long after the start skips the rest
const GUARD_T := 0.35         ## new touches swallowed this long after the hand-back

## true (default): the camera settles on the newly opened ground with the next barrier in view.
## false: it eases back to where the player had it.
var end_on_new_ground := true
## Screen space the settle framing must stay clear of (top HUD + goal banner, bottom buttons/job bar).
var safe_top := 230.0
var safe_bottom := 300.0
## Never settle further out than this (ants must stay readable).
var settle_min_zoom := 2.0
## Optional () -> Vector2 (world px; x < 0 = none): where to hand control back (e.g. the player's dig
## front), instead of the new ground or the old view. Zoom stays the player's own.
var home_at := Callable()
var _eat := {}                 ## touch indices pressed during the tour: swallowed until they lift
var _eat_mouse := false
var _guard := 0.0
var _held := false
var frontier: EconFrontier
var card: EconRevealCard
var _cam: Camera2D
var _t := -1.0
var _origin := Vector2.ZERO
var _veil_origin := Vector2.ZERO
var _summary := {}
var _tier := 0
var _home_pos := Vector2.ZERO
var _home_zoom := 1.0
var _push_pos := Vector2.ZERO
var _push_zoom := 3.0
var _wide_pos := Vector2.ZERO
var _wide_zoom := 1.8
var _from_pos := Vector2.ZERO
var _from_zoom := 1.0
var _cracked := false
var _veiled := false
var _carded := false
var _back_t0 := -1.0

func is_playing() -> bool:
	return _t >= 0.0

## Lock input from the moment a breakthrough is bought until play() starts (the shop slides away first).
func hold(on: bool) -> void:
	_held = on

func is_busy() -> bool:
	return _held or _t >= 0.0 or _guard > 0.0

func play(origin: Vector2, summary: Dictionary, tier: int) -> void:
	_cam = get_viewport().get_camera_2d()
	_origin = origin
	_summary = summary
	_tier = tier
	_t = 0.0
	_held = false
	_cracked = false
	_veiled = false
	_carded = false
	_back_t0 = -1.0
	_veil_origin = frontier.nearest_opened(origin) if frontier != null and int(summary.get("cells", 0)) > 0 else origin
	if _cam == null:
		return
	_home_pos = _cam.position
	_home_zoom = _cam.zoom.x
	_from_pos = _home_pos
	_from_zoom = _home_zoom
	_push_pos = origin + Vector2(0, 10)
	_push_zoom = clampf(maxf(_home_zoom * 1.35, 3.0), 1.0, 4.0)
	_wide_pos = _push_pos
	_wide_zoom = _home_zoom
	if _framed(summary):
		# frame the band and the first ~30 rows of the new ground under it
		var r: Rect2i = summary.rect
		var ts := float(Tiles.TILE_SIZE)
		var top := origin.y - 5.0 * ts
		var bot := minf(float(r.end.y) * ts, top + 34.0 * ts) + 2.0 * ts
		var vs := get_viewport().get_visible_rect().size
		var z := vs.y / (bot - top) * 0.82
		var zmin: float = _cam.call("min_zoom") if _cam.has_method("min_zoom") else 0.6
		_wide_zoom = clampf(z, zmin, 3.0)
		# leave room for the HUD + reveal card at the top of the screen
		_wide_pos = Vector2(origin.x, (top + bot) * 0.5 - 150.0 / _wide_zoom)
	if end_on_new_ground and _framed(summary):
		_settle(origin, summary.rect)
	if home_at.is_valid():
		var h: Vector2 = home_at.call()
		if h.x >= 0.0:
			_home_pos = h
			_home_zoom = _from_zoom
	_set_drag(false)

## Something to frame and name: newly opened ground, or (a tier that opens nothing sealed) the tiles
## it lets the colony bite.
static func _framed(summary: Dictionary) -> bool:
	return int(summary.get("cells", 0)) > 0 or (summary.get("unlocked", false) and (summary.get("rect", Rect2i()) as Rect2i).size.x > 0)

## Where control is handed back: the break near the top of the usable screen, the opened ground below
## it and the next locked layer (the next goal) just above the bottom buttons.
func _settle(origin: Vector2, r: Rect2i) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var vs := get_viewport().get_visible_rect().size
	var top := origin.y - 2.0 * ts
	var bar_row := _barrier_row(origin, r)
	var bot := (float(bar_row) + 2.5) * ts
	var usable := maxf(vs.y - safe_top - safe_bottom, 200.0)
	var zmin: float = _cam.call("min_zoom") if _cam.has_method("min_zoom") else 0.6
	var z := clampf(usable / maxf(bot - top, 1.0), maxf(settle_min_zoom, zmin), 3.0)
	# if it doesn't all fit at a readable zoom, keep the break (where the colony digs next) just under
	# the HUD and show as much of the new ground under it as fits
	var span := usable / z
	var mid := (top + bot) * 0.5
	if bot - top > span:
		mid = top + span * 0.5
	# screen centre sits (safe_top - safe_bottom)/2 below the usable band's centre
	var cy := mid - (safe_top - safe_bottom) * 0.5 / z
	_home_pos = Vector2(origin.x, cy)
	_home_zoom = z

## First row under the break where a continuous harder layer starts (tier above the new one), within the
## opened area's reach; falls back to the bottom of what was opened.
func _barrier_row(origin: Vector2, r: Rect2i) -> int:
	var w := Game.world
	var oc := WorldData.pos_to_cell(origin)
	var fallback := mini(r.end.y, oc.y + 32)
	if w == null:
		return fallback
	for y in range(oc.y + 3, mini(r.end.y + 6, oc.y + 40)):
		var n := 0
		for x in range(oc.x - 10, oc.x + 11):
			var c := Vector2i(x, y)
			if w.in_bounds(c) and EconLockOverlay.is_locked(w, c, _tier):
				n += 1
		if n >= 9:
			return y
	return fallback

func _set_drag(on: bool) -> void:
	if _cam != null and "drag_enabled" in _cam:
		_cam.set("drag_enabled", on)

static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

func _input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton or e is InputEventMouseMotion):
		return
	if not is_busy():
		# after the hand-back: the rest of a finger that touched during the tour, and (briefly) new ones
		if e is InputEventScreenTouch or e is InputEventScreenDrag:
			if _eat.has(e.index):
				if e is InputEventScreenTouch and not e.pressed:
					_eat.erase(e.index)
				get_viewport().set_input_as_handled()
		elif e is InputEventMouseButton and _eat_mouse:
			if not e.pressed:
				_eat_mouse = false
			get_viewport().set_input_as_handled()
		return
	# the cinematic owns the screen: nothing underneath (buttons, menus, world taps) gets this touch
	get_viewport().set_input_as_handled()
	if e is InputEventScreenTouch:
		if e.pressed:
			_eat[e.index] = true
		else:
			_eat.erase(e.index)
	elif e is InputEventMouseButton:
		_eat_mouse = e.pressed
	if _t < 0.0 or _t < SKIP_AFTER or _back_t0 >= 0.0:
		return
	if e is InputEventScreenTouch and e.pressed:
		_skip()

## A tap during the tour: the crack and the veil land at once, the card goes, the camera heads home.
func _skip() -> void:
	if not _cracked:
		_cracked = true
		cracked.emit(_origin)
	if not _veiled:
		_veiled = true
		if frontier != null:
			frontier.play(_veil_origin)
	_carded = true
	if card != null:
		card.dismiss()
	_begin_back()

func _begin_back() -> void:
	_back_t0 = _t
	if _cam != null:
		_from_pos = _cam.position
		_from_zoom = _cam.zoom.x

func _process(delta: float) -> void:
	_guard = maxf(_guard - delta, 0.0)
	if _t < 0.0:
		return
	_t += delta
	if not _cracked and _t >= PUSH_T:
		_cracked = true
		cracked.emit(_origin)
	if not _veiled and _t >= VEIL_T:
		_veiled = true
		if frontier != null:
			frontier.play(_veil_origin)
	if not _carded and _t >= PULL_T + 0.35:
		_carded = true
		if card != null and _framed(_summary):
			card.present(_summary, _tier)
	if _back_t0 < 0.0 and _t >= HOLD_END:
		_begin_back()
	if _cam == null:
		_finish_if_done()
		return
	var pos: Vector2
	var z: float
	if _back_t0 >= 0.0:
		var k := _smooth((_t - _back_t0) / BACK_T)
		pos = _from_pos.lerp(_home_pos, k)
		z = lerpf(_from_zoom, _home_zoom, k)
	elif _t < PULL_T:
		var k := _smooth(_t / PUSH_T)
		pos = _home_pos.lerp(_push_pos, k)
		z = lerpf(_home_zoom, _push_zoom, k)
	else:
		var k := _smooth((_t - PULL_T) / 0.9)
		pos = _push_pos.lerp(_wide_pos, k)
		z = lerpf(_push_zoom, _wide_zoom, k)
	_cam.zoom = Vector2(z, z)
	_cam.position = pos
	if _cam.has_method("clamp_to_bounds"):
		_cam.call("clamp_to_bounds")
	_finish_if_done()

func _finish_if_done() -> void:
	if _back_t0 >= 0.0 and _t - _back_t0 >= BACK_T:
		_t = -1.0
		_guard = GUARD_T
		_set_drag(true)
		finished.emit()
