class_name EconRevealStage
extends Node
## Breakthrough staging, run by Economy whenever a Mandibles upgrade takes effect (by hand or scripted):
##   0.00  camera pushes in on the spot where the colony was blocked
##   0.55  CRACK: the lock wave shatters the layer (EconLockFx), shake, Game.event "breakthrough"
##   0.80  the veil over the ground beyond starts burning away from the break (EconFrontier.play)
##   1.05  camera pulls back to frame the newly opened ground; the reveal card names it and lists
##         what is down there (EconRevealCard)
##   4.40  camera eases back to where the player had it; control is handed back
## Any tap after the crack skips straight to the hand-back. Drag is disabled while staging.

signal cracked(origin: Vector2)
signal finished

const PUSH_T := 0.55
const VEIL_T := 0.8
const PULL_T := 1.05
const HOLD_END := 4.4
const BACK_T := 0.8

## false (default): the camera eases back to where the player had it. true: it settles at play zoom on
## the newly opened ground (just under the break), so the player sees what was unlocked.
var end_on_new_ground := false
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

func play(origin: Vector2, summary: Dictionary, tier: int) -> void:
	_cam = get_viewport().get_camera_2d()
	_origin = origin
	_summary = summary
	_tier = tier
	_t = 0.0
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
	if int(summary.get("cells", 0)) > 0:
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
	if end_on_new_ground and int(summary.get("cells", 0)) > 0:
		_home_pos = Vector2(origin.x, origin.y + 6.0 * Tiles.TILE_SIZE)
	_set_drag(false)

func _set_drag(on: bool) -> void:
	if _cam != null and "drag_enabled" in _cam:
		_cam.set("drag_enabled", on)

static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

func _input(e: InputEvent) -> void:
	if _t < PULL_T + 0.3 or _back_t0 >= 0.0:
		return
	if e is InputEventScreenTouch and e.pressed:
		_begin_back()

func _begin_back() -> void:
	_back_t0 = _t
	if _cam != null:
		_from_pos = _cam.position
		_from_zoom = _cam.zoom.x
	if card != null:
		card.dismiss()

func _process(delta: float) -> void:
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
		if card != null and int(_summary.get("cells", 0)) > 0:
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
		_set_drag(true)
		finished.emit()
