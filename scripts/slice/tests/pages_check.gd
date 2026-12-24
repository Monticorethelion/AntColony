extends SceneTree
## Pages check: a tap on an open page never answers a sign or a card hidden behind it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/pages_check.gd -- x
## Real touches in scenes/main.tscn, on the threat sign, the first storm's card and a waiting threat card
## (one of them: -- --case=storm).
## Ends with "PAGES PASS" (exit 0) or "PAGES FAIL" (exit 1).

const CASES := ["storm", "sign", "card"]
const PAGES := ["menu", "shop", "evolve", "brood", "settings", "help"]
const MOUTH := Vector2i(36, 12)      ## the middle of the 3-wide nest mouth
const DEEP := 90              ## rows: near the first beetle nest

var main: Node
var td: Node
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var settings: GDScript = load("res://scripts/core/game_settings.gd")
	settings._loaded = true   # no tips: their cards would take the touches
	settings.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # the world needs no drawing: much faster
	root.add_child(main)
	current_scene = main
	await _frames(40)
	for c: String in CASES:
		if OS.get_cmdline_user_args().has("--case=" + c) or not "--case=" in " ".join(OS.get_cmdline_user_args()):
			await call("_" + c)
	print("PAGES %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

## The first storm's card: "Seal the nest mouth" and "Later".
func _storm() -> void:
	main.storm_clock = 40.0
	await _frames(30)
	_check("the storm card is up", main.storm_prompt.showing())
	var mouth := {}   # as it was: open
	for x in range(MOUTH.x - 2, MOUTH.x + 3):
		mouth[x] = main.world.get_tile(Vector2i(x, MOUTH.y))
	var seal: Vector2 = main.storm_prompt._btn().get_center()
	for page: String in _pages():
		await _open(page)
		await _tap(seal)
		_check("%s, a tap over the storm card's button: the nest mouth stays open" % page, not main._neck_sealed())
		for x in range(MOUTH.x - 2, MOUTH.x + 3):
			main.world.set_tile(Vector2i(x, MOUTH.y), mouth[x])
		await _close()
	await _open("brood")
	await _tap(main.sheet.close_button.get_global_rect().get_center())
	await _frames(30)   # (it slides away)
	_check("Brood's X closes Brood and leaves the storm card alone", not main.sheet.visible and not main.storm_prompt._dismissed)
	main.storm_prompt._dismissed = false
	await _close()
	main.storm_clock = 40.0
	await _frames(30)
	await _tap(seal)
	_check("no page open: the same tap seals the nest mouth", main._neck_sealed())

## A colony with a beetle nest raiding it, and no card up.
func _raided() -> void:
	td = load("res://scripts/threats/threat_director.gd").inst
	var shaft: Vector2i = main._shaft_face()
	for y in range(shaft.y, DEEP + 1):
		main.world.set_tile(Vector2i(shaft.x, y), 0)
	main._set_front(Vector2i(shaft.x, DEEP), true)
	await _frames(60)
	var beetles: Node = td.threats[2]
	beetles.nests[0].state = "open"
	_calm()
	await _frames(5)
	_check("the threat's sign is up", td._chip_threat() != null)

func _calm() -> void:
	td._card_q.clear()
	td._card = null
	td._focus_hold = 0.0

## The threat's sign over the bottom panel.
func _sign() -> void:
	await _raided()
	var spots := {"sign": td._chip_hit().get_center()}
	if td.has_method("_answers_hit"):
		spots["Answers button"] = td._answers_hit().get_center()
	for page: String in _pages():
		for spot: String in spots:
			await _open(page)
			await _tap(spots[spot])
			_check("%s, a tap over the %s: no flight, no card" % [page, spot], td._focus_hold <= 0.0 and td._card == null and td._card_q.is_empty())
			_calm()
			await _close()
	await _tap(td._chip_hit().get_center())
	_check("no page open: a tap on the sign flies to the threat", td._focus_hold > 0.0)

## A threat's card that waits its turn.
func _card() -> void:
	await _raided()
	var beetles: Node = td.threats[2]
	for page: String in _pages():
		await _open(page)
		td.show_card(beetles)
		await _frames(30)
		var waited: bool = td._card == null
		await _close()
		_check("%s: a threat's card waits until it is closed" % page, waited and td._card == beetles)
		_calm()

func _pages() -> Array:
	return PAGES.filter(func(page: String) -> bool: return page != "help" or "help" in main.settings)

func _open(page: String) -> void:
	if page == "menu":
		main.menu.open()
	else:
		main._on_menu(page)
	await _frames(20)

func _close() -> void:
	if "help" in main.settings and main.settings.help.visible:
		main.settings.help.leave()
	if main.settings.is_open():
		main.settings.close()
	if main.sheet.visible:
		main.sheet.close()
	if main.tree.is_shown():
		main.tree.close()
	if main.econ.shop.is_open():
		main.econ.shop.close()
	if main.menu.is_open():
		main.menu.close()
	main.bar.set_water_mode(false)
	await _frames(40)

func _tap(p: Vector2) -> void:
	for down: bool in [true, false]:
		var e := InputEventScreenTouch.new()
		e.position = root.get_final_transform() * p
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _frames(4)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
