extends SceneTree
## With all eight resources in the top bar, no count from 0 to 999999 runs into the icon next to it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/count_room_check.gd -- x
## Measures the texts of the top bar in scenes/main.tscn. Ends with "ROOM PASS" or "ROOM FAIL".

const COUNTS: Array[int] = [999, 1000, 9949, 9950, 9999, 10000, 99999, 100000, 999999]
const TEXT_X := 38.0       ## EconHud._draw: where a count starts in a slot of this width ...
const ICON_X := 3.0        ## ... and where the next slot's icon does

var main: Node

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	for i in 20:
		await process_frame
	var game: Node = root.get_node("Game")
	var icons: GDScript = load("res://scripts/economy/res_icons.gd")
	for res: String in icons.ORDER:
		game.add_res(res, 100)
	var hud: Control = main.econ.hud
	var draw: GDScript = load("res://scripts/economy/econ_draw.gd")
	var slots: int = hud.visible_res().size()
	var room: float = hud._slot_w(slots) - TEXT_X + ICON_X
	var ok: bool = slots == icons.ORDER.size() and hud._slot_w(slots) < 100.0
	for n in COUNTS:
		var text: String = hud.fmt(n)
		var w: float = draw.text_width(text, load("res://scripts/core/ui_type.gd").BODY)
		print("  %s %d is '%s', %.0f wide in %.0f" % ["ok  " if w <= room else "FAIL", n, text, w, room])
		ok = ok and w <= room
	print("ROOM ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
