extends SceneTree
## Pause card check: what the card says about quitting is true, with and without a saved colony.
##   godot --headless --path . -s res://scripts/slice/tests/pause_check.gd
## Uses the game's own "SaveRun" node when there is one, else a stand-in with the same variables.
## Writes only user://pausecheck*. Ends with "PAUSE PASS" (exit 0) or "PAUSE FAIL" (exit 1).

const SLOT := "pausecheck"

class StandIn extends Node:
	var slot := ""
	var _ok := true

var main: Node
var failed := 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	await process_frame
	var save := main.get_node_or_null("SaveRun")
	print("PAUSE with %s" % ("the game's own save" if save != null else "a stand-in save"))
	_says("nothing saves this run", 60.0, false)
	if save == null:
		save = StandIn.new()
		save.name = "SaveRun"
		main.add_child(save)
		_says("the save is switched off", 60.0, false)
	save.slot = SLOT
	_says("a colony too young to be kept", 9.0, false)
	_says("a saved colony", 60.0, true)
	if not save is StandIn:
		_check("and its file is there", FileAccess.file_exists("user://%s.save" % SLOT))
	save._ok = false
	_says("the last save could not be written", 60.0, false, false)
	save.slot = ""
	for f in [".save", ".prev.save", ".tmp"]:
		if FileAccess.file_exists("user://" + SLOT + f):
			DirAccess.remove_absolute("user://" + SLOT + f)
	print("PAUSE %s" % ("PASS" if failed == 0 else "FAIL (%d)" % failed))
	quit(0 if failed == 0 else 1)

## Leave the app at this age of the colony (or only open the card), and read the card.
func _says(when: String, age: float, kept: bool, leave := true) -> void:
	main.time = age
	if leave:
		main.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	else:
		main.pause.open()
	_check(when + ": the card is open", main.pause.is_open())
	var said: Array = main.pause.quit_words()
	_check("%s: \"%s\" \"%s\"" % [when, said[0], said[1]], said == (["Your colony is kept when you quit.", "Quit for now?"] if kept
		else ["Quitting ends this run: runs are not saved.", "End this run?"]))
	main.pause.resume()

func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1
