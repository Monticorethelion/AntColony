extends SceneTree
## The arrival cards, the ending's panel and the storm strip hold their texts, on a phone, in split screen and
## on an unfolded foldable, at every text size, and no print is smaller than the smallest there may be.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/late_fit_check.gd -- x
## Measures the texts in scenes/main.tscn, in the view such a screen gets (split screen draws everything bigger).
## Ends with "LATE FIT PASS" or "LATE FIT FAIL (n)".

const DPI := 210.0
const SCREENS := {"phone": Vector2i(540, 1170), "split screen": Vector2i(540, 620), "unfolded": Vector2i(920, 1104)}
const STRIPS := ["nest mouth OPEN: tap to seal", "nest mouth SEALED", "another hole lets rain in: tap", "cistern catching 120/120"]

var main: Node
var ed: GDScript
var settings: GDScript
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	settings = load("res://scripts/core/game_settings.gd")
	settings._loaded = true
	settings.tutorials = false
	ed = load("res://scripts/economy/econ_draw.gd")
	var type: GDScript = load("res://scripts/core/ui_type.gd")
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	await _frames(20)
	var cards := []
	for l: Array in load("res://scripts/slice/slice_world.gd").LAYERS:
		cards.append([l[2], l[3]])
	for b: Dictionary in load("res://scripts/slice/deep_bands.gd").BANDS:
		cards.append([str(b.name).to_upper(), str(b.line)])
	var late: Node = main.late
	if not late.has_method("arrival_box"):
		print("LATE FIT FAIL (the cards don't measure their texts)")
		quit(1)
		return
	for screen: String in SCREENS:
		for size in 3:
			settings.text_size = size
			# a headless window has no size of its own for main.gd to measure, so the view is set from here
			var win := Vector2(SCREENS[screen])
			var view: Vector2 = win / (minf(win.x / 720.0, win.y / 1280.0) * main.screen_scale(win, DPI))
			root.content_scale_size = Vector2i((view * settings.zoom()).round())
			root.size = SCREENS[screen]
			await _frames(3)
			main.settings.text_resized.emit()
			await _frames(5)
			var at := "%s, %s text" % [screen, settings.TEXT_NAMES[size]]
			_check("%s: the view is %s" % [at, view.round()], main.view_size.distance_to(view) < 4.0)
			var bad := []
			for card: Array in cards:
				late._card = {"title": card[0], "line": card[1]}
				var box: Dictionary = late.arrival_box()
				var widest: float = ed.text_width(card[0], box.title_fs)
				for line: String in box.lines:
					widest = maxf(widest, ed.text_width(line, box.fs))
				var low: float = 62.0 + (box.lines.size() - 1) * box.step + settings.fs(box.fs) * 0.5
				if widest > box.r.size.x - 28.0 or low > box.r.size.y or _tiny(box.fs) or _tiny(box.title_fs) or box.r.end.x > main.minimap.position.x:
					bad.append(card[0])
			late._card = {}
			_check("%s: every arrival card holds its text %s" % [at, bad], bad.is_empty())
			var end: Dictionary = late.ending_box()
			var wide: float = ed.text_width(late.END_TITLE, end.title_fs)
			for line: String in end.lines:
				wide = maxf(wide, ed.text_width(line, type.LEAD))
			_check("%s: the ending's text is %.0f wide in a panel of %.0f, which ends at %.0f of %.0f" % [at, wide, end.r.size.x, end.r.end.y, late._ui.size.y],
				wide <= end.r.size.x - 20.0 and end.r.position.y >= 0.0 and end.r.end.y <= late._ui.size.y and not _tiny(end.title_fs))
			for tail: String in STRIPS:
				var status: Control = main.seal_status
				var fs: int = status.slim_fs("Storm in 0:44" + tail)
				var over: float = 36.0 + ed.text_width("Storm in 0:44", fs) + 10.0 + ed.text_width(tail, fs) - (status.strip_rect.size.x - 12.0)
				_check("%s: the storm strip holds '%s' (%.0f to spare)" % [at, tail, -over], over <= 0.0 and not _tiny(fs))
	print("LATE FIT %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

func _tiny(fs: int) -> bool:
	return settings.fs(fs) < ed.least()

func _check(what: String, good: bool) -> void:
	print("  %s  %s" % ["ok  " if good else "FAIL", what])
	if not good:
		failed += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame
