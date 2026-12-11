extends Node
## Headless-friendly screenshot harness (autoload "Capture").
## User args (after `--`):
##   --shots=DIR           directory to write PNGs
##   --frames=30,120,300   physics frames at which to save shot_<frame>.png
##   --every=N             also save a shot every N frames (for motion strips)
##   --quit=N              quit after N frames (default: last requested frame + 1)
##   --autoplay            sets Game.autoplay so scenes run a scripted scenario
## Example:
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://scenes/demos/dig.tscn -- --autoplay --shots=/tmp/s --frames=60,300

var _dir := ""
var _frames: Array[int] = []
var _every := 0
var _quit := -1
var _frame := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_dir = a.substr(8)
		elif a.begins_with("--frames="):
			for f in a.substr(9).split(","):
				_frames.append(int(f))
		elif a.begins_with("--every="):
			_every = int(a.substr(8))
		elif a.begins_with("--quit="):
			_quit = int(a.substr(7))
	if _dir != "":
		DirAccess.make_dir_recursive_absolute(_dir)
		if _quit < 0:
			_quit = (_frames.max() if not _frames.is_empty() else 600) + 2

func _physics_process(_d: float) -> void:
	if _dir == "" and _quit < 0:
		return
	_frame += 1
	if _dir != "" and (_frames.has(_frame) or (_every > 0 and _frame % _every == 0)):
		var n := "shot_%05d" % _frame
		await RenderingServer.frame_post_draw
		shot(n)
	if _quit > 0 and _frame >= _quit:
		get_tree().quit()

## Save the current viewport to DIR/name.png. Callable from scenario scripts too.
func shot(name: String) -> void:
	if _dir == "":
		return
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join(name + ".png"))
