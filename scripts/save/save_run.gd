class_name SaveRun
extends Node
## Keeps the colony when the game closes. main.gd attaches it at the end of its _ready():
##   start    a usable save is put into the fresh scene, and a small card asks: continue, or start over
##   playing  a save every minute, and shortly after an upgrade, a new layer or an opened hollow
##   leaving  a save at once when the app goes to the background, is closed or left with Back
## The run is gathered on the main thread; packing and writing happen on a worker thread.
##
## Scripted runs keep their hands off the player's save: with any command line option after "--", or
## under a test script, nothing is read or written. --save-as=NAME opts in, with a file of its own.

const EVERY := 60.0        ## s between saves (real time, whatever the game speed)
const SOON := 2.0          ## s after a big moment
const GAP := 10.0          ## s at least between two saves
const FIRST := 10.0        ## a colony younger than this is not worth keeping

static var _bad := SaveFile.OK_   ## state of a save set aside, still to be told (outlives a scene reload)

var m: Node                       ## main.gd
var slot := ""                    ## file name; "" = this run is not saved
var card: SliceContinueCard       ## the choice at the start, while it is up
var _since := 0.0
var _soon := -1.0
var _look := 0.0
var _seen := 0
var _task := -1
var _ok := true
var _complained := false

static func attach(main: Node) -> SaveRun:
	var s := SaveRun.new()
	s.name = "SaveRun"
	s.m = main
	s.slot = slot_name(OS.get_cmdline_user_args(), Engine.get_main_loop().get_script() != null)
	s.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child(s)
	return s

static func slot_name(args: PackedStringArray, under_test: bool) -> String:
	for a in args:
		if a.begins_with("--save-as="):
			return a.trim_prefix("--save-as=").validate_filename()
	return "" if under_test or not args.is_empty() else "colony"

func _ready() -> void:
	if slot == "":
		set_process(false)
		return
	Game.upgrade_bought.connect(func(_id: String) -> void: _moment())
	_begin.call_deferred()   # once main's _ready() is through

func _begin() -> void:
	var r := SaveFile.read(slot, RunState.usable)
	if r.bad != SaveFile.OK_:
		_bad = r.bad
	if not r.data.is_empty():
		if not RunState.unpack(m, r.data):
			_bad = SaveFile.DAMAGED
			SaveFile.reject(slot)
			_fresh_scene()
			return
		MsgLine.clear("Rootweave Loam")   # the greeting of a new colony
		card = SliceContinueCard.new()
		card.facts = "%d ants, %d m deep" % [m.js.ants.size(), roundi(Strata.meters(m.hud.dig_depth()))]
		card.painting = func() -> bool:
			var map: Control = m.minimap
			return not m.terrain.fog._queue.is_empty() or (map != null and map.is_visible_in_tree() and (map._full or map._row >= 0 or map._grow_row >= 0))
		card.go_on.connect(func() -> void: card = null)
		card.start_over.connect(_start_over)
		add_child(card)
	if _bad != SaveFile.OK_:
		var what := "The last save is from a newer game" if _bad == SaveFile.NEWER else "The last save was damaged"
		MsgLine.say(what + (": an older one was loaded" if not r.data.is_empty() else ": it was put aside"), MsgLine.HIGH, 5.0)
		_bad = SaveFile.OK_
	_seen = _landmarks()

func _start_over() -> void:
	SaveFile.erase(slot)
	_fresh_scene()

func _fresh_scene() -> void:
	slot = ""
	Game.rng.seed = 1337   # as a fresh start of the game (scripts/core/game.gd)
	get_tree().paused = false
	get_tree().reload_current_scene()

func _process(delta: float) -> void:
	if card != null:
		return
	var dt := delta / maxf(Engine.time_scale, 0.001)
	_since += dt
	_look -= dt
	if _look <= 0.0:
		_look = 0.5
		var now := _landmarks()
		if now != _seen:
			_seen = now
			_moment()
	if _soon > 0.0:
		_soon -= dt
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			_finish()
	elif _since >= EVERY or (_soon != -1.0 and _soon <= 0.0 and _since >= GAP):
		_save()

func _moment() -> void:
	if _soon == -1.0:
		_soon = SOON

## Layers reached and hollows opened, as one number that changes when either does.
func _landmarks() -> int:
	var n: int = m._layer_i * 1000 + m.deep._layer_k * 100000 + int(m.cave.is_open)
	for b: DigCaveBreach in m.pockets.breaches:
		n += int(b.is_open)
	return n

func _save() -> void:
	_since = 0.0
	_soon = -1.0
	if m.time < FIRST:
		return
	var data := RunState.pack(m)
	_task = WorkerThreadPool.add_task(func() -> void: _ok = SaveFile.write(slot, data), false, "save the colony")

func _finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if not _ok and not _complained:
		_complained = true
		MsgLine.say("The colony could not be saved: is the storage full?", MsgLine.ALARM, 5.0, Color("ff9d6b"))

## Save before the app is gone. (While the start card is up, the file already holds this run.)
func save_now() -> void:
	if slot == "" or card != null:
		return
	_finish()
	_save()
	_finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		save_now()

func _exit_tree() -> void:
	_finish()
