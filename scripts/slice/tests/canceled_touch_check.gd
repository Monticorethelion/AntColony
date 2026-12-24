extends SceneTree
## A touch that Android takes away (it became the Back swipe from the edge, a call came) does nothing, and
## the next tap on the same spot works: no finger is left behind.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/canceled_touch_check.gd -- x
## Real touches in scenes/main.tscn. Ends with "CANCELED PASS" (exit 0) or "CANCELED FAIL (n)" (exit 1).

const SHAFT := Rect2i(30, 20, 2, 16)
const GALLERY := Rect2i(20, 34, 25, 2)
const FRONT := Vector2i(30, 129)

var main: Node
var game: Node
var settings: GDScript
var failed := 0

func _initialize() -> void:
	settings = load("res://scripts/core/game_settings.gd")
	settings._loaded = true       # no tips: their cards would take the touches
	settings.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _frames(40)
	game = root.get_node("Game")
	main.js.self_running = false
	main.js.set_physics_process(false)
	main.storm_clock = 1.0e9
	await _marks()
	for r: Rect2i in [SHAFT, GALLERY]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				main.world.set_tile(Vector2i(x, y), Tiles.AIR)
	await _pages()
	await _water()
	await _buttons()
	await _cards()
	print("CANCELED %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _marks() -> void:
	var js: Node = main.js
	var marks := func() -> Variant:
		var all: Array = js.dig_marks.keys()
		all.sort()
		return all
	var face: Vector2i = main._shaft_face()
	_look(face)
	main.bar.set_tool("dig")
	var c := face
	while c.x > face.x - 8 and (not main.world.is_solid(c) or main.tap_would_strand(_at(c)) or main.strike.pick(_at(c)).x >= 0):
		c.x -= 1
	await _twice("Mark: a tile", _at(c), marks)
	main.bar.set_tool("cancel")
	await _twice("Clear: that mark", _at(c), marks)
	main.bar.set_tool("dig")
	var p := _at(c)
	await _touch(p, true)
	for i in 6:
		var e := InputEventScreenDrag.new()
		e.position = root.get_final_transform() * (p + Vector2(-16.0 * (i + 1), 0))
		await _send(e)
	var drawn: int = js.dig_marks.size()
	await _touch(p + Vector2(-96, 0), false, true)
	_check("Mark: what a long stroke has drawn stays (%d marks)" % drawn, drawn > 2 and js.dig_marks.size() == drawn)
	main.bar.set_tool("flag")
	await _twice("Rally: the flag", _at(face + Vector2i(0, -4)), func() -> Variant: return js.guard_flag)
	main.bar.set_tool("dig")

func _pages() -> void:
	main._on_menu("settings")
	await _frames(20)
	var was: int = settings.speed_i
	await _away(main.settings._rects()["speed%d" % (0 if was != 0 else 1)].get_center())
	_check("Settings: a speed: a touch taken away does nothing", settings.speed_i == was)   # (a tap would write the player's settings)
	var x: Rect2 = main.settings._x_rect() if main.settings.has_method("_x_rect") else main.settings._rects().close   # (an X or a button)
	await _twice("Settings: Close", x.get_center(), func() -> Variant: return main.settings.is_open())
	game.add_res("sugar", 60)
	game.add_res("fungus", 60)
	main.brood.items.clear()
	main._on_menu("brood")
	await _frames(40)
	await _twice("Brood: an egg", main.sheet.card_center("worker"), func() -> Variant: return main.brood.items.size())
	main.sheet.close()
	await _frames(40)
	main._on_menu("brood")
	await _frames(40)
	await _twice("Brood: X", main.sheet.close_button.get_global_rect().get_center(), func() -> Variant: return main.sheet._opening)
	await _frames(40)
	main._on_menu("shop")
	await _frames(40)
	var card: Control = main.econ.shop.cards.values()[1]
	await _twice("Shop: a card", card.get_global_transform() * Vector2(60, 60), func() -> Variant: return [card._nudge_t, card._deny_t0])
	main.econ.shop.close()
	await _frames(40)

func _water() -> void:
	var tools: Node = main.water_tools
	var spot := _floor()
	game.add_res("dirt", 60)
	main.bar.set_water_mode(true)
	main.bar.set_tool("w_drain")
	tools._clear_pending()   # (Cistern comes with a ghost)
	for what: String in ["ghost", "cistern"]:
		_look(spot)
		await _twice("Cistern: its %s" % what, _at(spot), func() -> Variant: return [tools.ghost_cell(), main.sim.drains.size()])
	_look(spot)
	await _away(_at(spot))
	await _frames(90)
	_check("Cistern: no hold is left behind that marks it for removal", tools._remove_prev.is_empty())
	main.bar.set_water_mode(false)
	main.bar.set_tool("dig")

## A floor tile of the gallery that takes a cistern (and any other water tool).
func _floor() -> Vector2i:
	var tools: Node = main.water_tools
	for x in range(GALLERY.position.x + 3, GALLERY.end.x - 3):
		tools._clear_pending()
		tools.tool = "drain"
		tools.apply_tool(Vector2i(x, GALLERY.end.y - 1))
		if absi(x - SHAFT.position.x) > 3 and tools.ghost_cell().x >= 0:
			tools._clear_pending()
			tools.tool = ""
			return Vector2i(x, GALLERY.end.y - 1)
	return Vector2i(-1, -1)

func _buttons() -> void:
	main.hud._front_hits[FRONT] = main.hud._t   # (rock was bitten there)
	_look(Vector2i(30, 78))
	await _frames(10)
	_check("NEST and DIG FRONT are up", main.nest_btn.visible and main.hud._jump_shown)
	await _twice("NEST", main.nest_btn.rect.get_center(), func() -> Variant: return main.cam.is_following())
	main.hud._front_hits[FRONT] = main.hud._t
	_look(Vector2i(30, 78))
	await _frames(10)
	await _twice("DIG FRONT", main.hud.jump_rect.get_center(), func() -> Variant: return main.hud._glide_t > 0.0)
	await _frames(60)

func _cards() -> void:
	main.guide._cur = {"id": "test", "text": "Dig."}   # (show_tip() would write the player's settings)
	settings.tutorials = true
	await _frames(90)
	await _twice("a tip", main.guide._got_rect().get_center(), func() -> Variant: return main.guide.showing())
	settings.tutorials = false
	_look(GALLERY.position)
	main.storm_clock = 40.0
	await _until(func() -> bool: return main.storm_prompt._a >= 1.0)
	await _twice("the storm card's seal", main.storm_prompt._btn().get_center(), func() -> Variant: return main._neck_sealed())
	main.storm_clock = 1.0e9
	var td: Node = load("res://scripts/threats/threat_director.gd").inst
	td._deepest = 90   # (deep enough for the beetles)
	td._scan()
	td._card_q.clear()
	td._card = null
	td.show_card(td.threats[2])
	await _frames(90)
	await _twice("a threat's card", td._card_rect(td.threats[2]).get_center(), func() -> Variant: return td._card != null)
	td.close_sheet()   # (that tap may have opened the Build list, or picked an answer from it)
	td.disarm()
	main.late.heart_reached()
	await _until(func() -> bool: return main.late._heart_t > 5.0)
	await _twice("the ending's card", Vector2(360, 600), func() -> Variant: return main.late._end_closing)

## A touch here that is taken away changes nothing; then a tap does.
func _twice(what: String, p: Vector2, state: Callable) -> void:
	var was: Variant = state.call()
	await _away(p)
	_check("%s: a touch taken away does nothing" % what, state.call() == was)
	was = state.call()
	await _touch(p, true)
	await _touch(p, false)
	_check("%s: a tap does (%s -> %s)" % [what, was, state.call()], state.call() != was)

func _until(there: Callable) -> void:
	for i in 900:
		if there.call():
			return
		await process_frame

func _away(p: Vector2) -> void:
	await _touch(p, true)
	await _touch(p, false, true)

func _look(c: Vector2i) -> void:
	main.cam.stop_follow()
	main._cam_goal = Vector2(-1, -1)
	main._return_t = -1.0
	main.cam.set_zoom_level(2.2)
	main.cam.position = Vector2(c) * 16.0
	main.cam.clamp_to_bounds()
	main.cam.force_update_scroll()

func _at(c: Vector2i) -> Vector2:
	return main._cell_screen(c)

func _touch(p: Vector2, down: bool, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.position = root.get_final_transform() * p
	e.pressed = down
	e.canceled = canceled
	await _send(e)

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames(3)

func _check(what: String, good: bool) -> void:
	print("  %s  %s" % ["ok  " if good else "FAIL", what])
	if not good:
		failed += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame
