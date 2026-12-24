extends SceneTree
## A foldable opened or closed: the view shows the world from edge to edge, never the nothing beside it.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/fold_view_check.gd -- x
## Runs scenes/main.tscn. Ends with "FOLD VIEW PASS" (exit 0) or "FOLD VIEW FAIL" (exit 1).

const CLOSED := Vector2i(540, 1260)
const OPENED := Vector2i(920, 1104)

var main: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	root.size = Vector2i(720, 1280)
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _frames(40)
	main.js.self_running = false
	for held: bool in [false, true]:
		for zoom: float in [0.1, 2.2]:   # (as far out as it goes, and close up at the world's left edge)
			root.size = CLOSED
			await _frames(5)
			main.cam.set_zoom_level(zoom)
			main.cam.position = Vector2(0, 640)
			main.cam.clamp_to_bounds()
			main.strike._own = 0 if held else -1   # a held bite pins the view
			await _frames(3)
			for size: Vector2i in [OPENED, CLOSED]:
				root.size = size
				await _frames(5)
				var gap := _gap()
				_check("%s, zoom %.2f%s: %d px beside the world" % ["opened" if size == OPENED else "closed again", main.cam.zoom.x,
					", a finger held" if held else "", gap], gap < 1.0)
	print("FOLD VIEW %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## Screen px on both sides that show no world.
func _gap() -> float:
	var xf := root.get_canvas_transform()
	var bounds: Rect2 = main.cam.bounds
	return maxf((xf * bounds.position).x, 0.0) + maxf(root.get_visible_rect().size.x - (xf * bounds.end).x, 0.0)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
