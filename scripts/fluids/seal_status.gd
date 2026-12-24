class_name FluidSealStatus
extends Control
## Is the nest mouth sealed? Answered at a glance, twice:
##  - a badge on the mouth itself (world-anchored, readable at normal zoom): a green padlock
##    "SEALED" or an open "OPEN" tag that turns red and pulses when a storm is coming;
##  - during a storm warning or a storm, the top bar's goal row becomes a storm strip:
##    "Storm in 0:18 · nest mouth OPEN - tap to seal" (red) or "... SEALED" (green).
##    Tapping the strip while the mouth is open calls on_seal (the owner takes the player there).
## Full-rect, input-transparent except for the strip while it shows.

var mouth := Vector2i(-1, -1)     ## the cell just above the nest mouth's middle (badge anchor)
var strip_rect := Rect2()         ## screen rect the storm strip covers (the goal row)
## Slim strip (fixes round): a thin second line (e.g. right under the top bar) instead of covering the
## goal row, so the goal and its blocker stay readable through a storm warning. One line, smaller text.
var slim := false
var view_top := 0.0               ## badge only between these screen ys
var view_bottom := 1280.0
var sealed := Callable()          ## () -> bool
var leak := Callable()            ## () -> Vector2i: another hole open to the sky ((-1,-1) none)
var storm_in := Callable()        ## () -> float: seconds to the announced storm, 0 while raining, < 0 none
var on_seal := Callable()         ## () -> void
var catching := Callable()        ## () -> String: "34/80" while an open mouth's rain runs into a cistern with room, else ""
var suppress := Callable()
var badge_off := Callable()       ## () -> bool: e.g. a water tool is in use (its own bubbles speak there)          ## () -> bool: big moments own the screen

var _t := 0.0
var _pace := RedrawPace.new()
var _strip_on := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	_t += delta
	var on := _is_sealed() or (storm_in.is_valid() and float(storm_in.call()) >= 0.0)
	if _pace.live(on) and (not on or _pace.due(_pace.view_moved(self) or _strip_on)):
		queue_redraw()

## Taps on the strip (it is the only part that takes input).
func _input(e: InputEvent) -> void:
	if not _strip_on or not is_visible_in_tree():
		return
	var tap: bool = (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT)
	if tap and strip_rect.has_point(e.position):
		get_viewport().set_input_as_handled()
		if not (_is_sealed() and not _leaking()) and on_seal.is_valid():
			on_seal.call()

func _catch() -> String:
	return str(catching.call()) if catching.is_valid() else ""

func _is_sealed() -> bool:
	return sealed.is_valid() and sealed.call()

func _leaking() -> bool:
	return leak.is_valid() and (leak.call() as Vector2i).x >= 0

func _draw() -> void:
	if suppress.is_valid() and suppress.call():
		_strip_on = false
		return
	var s := _is_sealed()
	var eta: float = storm_in.call() if storm_in.is_valid() else -1.0
	var threat := eta >= 0.0
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 6.0)
	_draw_badge(s, threat, pulse)
	_strip_on = threat and strip_rect.size.x > 0.0
	if _strip_on:
		_draw_strip(s, eta, pulse)

## The tag over the nest mouth.
func _draw_badge(s: bool, threat: bool, pulse: float) -> void:
	if mouth.x < 0 or not (s or threat):   # an open mouth in fair weather is normal: no tag
		return
	if badge_off.is_valid() and badge_off.call():
		return
	var p: Vector2 = get_viewport().get_canvas_transform() * (WorldData.cell_to_pos(mouth) + Vector2(0, -Tiles.TILE_SIZE * 0.6))
	if p.y < view_top + 30.0 or p.y > view_bottom or p.x < -60.0 or p.x > size.x + 60.0:
		return
	var ct := "" if s else _catch()
	var text := "SEALED" if s else ("CATCHING RAIN" if ct != "" else "OPEN!")
	var fs := UiType.BODY
	var tw := EconDraw.text_width(text, fs)
	var r := Rect2(p.x - (tw + 44.0) * 0.5, p.y - 46.0, tw + 44.0, 36.0)
	r.position.x = clampf(r.position.x, 6.0, size.x - r.size.x - 24.0)
	var bg := Color(UiColors.YES_BG, 0.9) if s else (Color(UiColors.NO_BG, 0.82 + 0.15 * pulse) if threat else Color(UiColors.SHEET, 0.72))
	var edge := UiColors.LEAF if s else (UiColors.BAD if threat else Color(UiColors.TRIM, 0.6))
	if ct != "":   # the open mouth is feeding a cistern: blue, not an alarm
		bg = Color(UiColors.WATER_BG, 0.9)
		edge = UiColors.WATER
	EconDraw.panel(self, r, bg, UiShape.CARD, edge, 2, 4)
	EconDraw.lock(self, Vector2(r.position.x + 20.0, r.get_center().y), 20.0, edge, 0.0 if s else 1.0)
	EconDraw.text(self, Vector2(r.position.x + 34.0, r.get_center().y), text, fs, Color(1, 1, 1, 0.95) if (s or threat) else Color(UiColors.TEXT, 0.8), 3)
	# a pointer down into the mouth
	var tip := Vector2(p.x, p.y - 4.0)
	draw_colored_polygon(PackedVector2Array([tip, Vector2(p.x - 7.0, r.end.y), Vector2(p.x + 7.0, r.end.y)]), edge)

## Is the storm strip up right now (the owner moves its message line down under it).
func strip_on() -> bool:
	return _strip_on

## The storm strip over the goal row (or, slim, as its own thin line).
func _draw_strip(s: bool, eta: float, pulse: float) -> void:
	if slim:
		_draw_slim(s, eta, pulse)
		return
	var r := strip_rect.grow_individual(-6, -4, -6, -4)
	var ct := "" if s else _catch()
	if ct != "":   # rain into a cistern with room: good news, in blue
		EconDraw.panel(self, r, Color(UiColors.WATER_BG, 0.97), UiShape.CHIP, UiColors.WATER, 2)
		var head2 := "Rain!" if eta <= 0.0 else "Storm in %d:%02d" % [int(ceil(eta)) / 60, int(ceil(eta)) % 60]
		EconDraw.text(self, Vector2(r.position.x + 16.0, r.get_center().y), head2, UiType.BODY, UiColors.ICE, 3)
		EconDraw.text(self, Vector2(r.position.x + 28.0 + EconDraw.text_width(head2, UiType.BODY), r.get_center().y), "cistern catching %s" % ct, UiType.BODY, UiColors.ICE, 3)
		return
	var ok := s and not _leaking()
	var bg := Color(UiColors.YES_BG, 0.97) if ok else Color(0.36 + 0.12 * pulse, 0.07, 0.05, 0.97)
	var edge := UiColors.LEAF if ok else UiColors.BAD
	EconDraw.panel(self, r, bg, UiShape.CHIP, edge, 2)
	var head := "Rain!" if eta <= 0.0 else "Storm in %d:%02d" % [int(ceil(eta)) / 60, int(ceil(eta)) % 60]
	var lk := s and _leaking()
	var tail := ("another hole lets rain in: tap" if lk else "nest mouth SEALED") if s else "nest mouth OPEN: tap to seal"
	EconDraw.lock(self, Vector2(r.position.x + 22.0, r.get_center().y), 22.0, edge, 0.0 if s else 1.0, false)
	var x := r.position.x + 42.0
	EconDraw.text(self, Vector2(x, r.get_center().y), head, UiType.BODY, UiColors.ICE, 3)
	x += EconDraw.text_width(head, UiType.BODY) + 12.0
	EconDraw.text(self, Vector2(x, r.get_center().y), tail, UiType.BODY, UiColors.MINT if ok else UiColors.TEXT, 3)

## The print in which these two texts fit the thin line, beside its lock, the gap between them and its edge.
func slim_fs(texts: String) -> int:
	return EconDraw.fit(texts, UiType.SMALL, strip_rect.size.x - 12.0 - 36.0 - 10.0 - 10.0)

## One thin line: [lock] Storm in 0:42  nest mouth OPEN: tap to seal
func _draw_slim(s: bool, eta: float, pulse: float) -> void:
	var r := strip_rect.grow_individual(-6, -2, -6, -2)
	var ct := "" if s else _catch()
	var ok := s and not _leaking()
	var bg := Color(UiColors.WATER_BG, 0.95) if ct != "" else (Color(UiColors.YES_BG, 0.95) if ok else Color(0.36 + 0.12 * pulse, 0.07, 0.05, 0.95))
	var edge := UiColors.WATER if ct != "" else (UiColors.LEAF if ok else UiColors.BAD)
	EconDraw.panel(self, r, bg, UiShape.CHIP, edge, 2)
	var head := "Rain!" if eta <= 0.0 else "Storm in %d:%02d" % [int(ceil(eta)) / 60, int(ceil(eta)) % 60]
	var tail := ""
	if ct != "":
		tail = "cistern catching %s" % ct
	elif s:
		tail = "another hole lets rain in: tap" if _leaking() else "nest mouth SEALED"
	else:
		tail = "nest mouth OPEN: tap to seal"
	var fs := slim_fs(head + tail)
	EconDraw.lock(self, Vector2(r.position.x + 18.0, r.get_center().y), 18.0, edge, 0.0 if (s or ct != "") else 1.0, false)
	var x := r.position.x + 36.0
	EconDraw.text(self, Vector2(x, r.get_center().y), head, fs, UiColors.ICE, 3)
	x += EconDraw.text_width(head, fs) + 10.0
	EconDraw.text(self, Vector2(x, r.get_center().y), tail, fs, UiColors.MINT if ok else UiColors.TEXT, 3)
