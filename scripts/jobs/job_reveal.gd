class_name JobReveal
extends Control
## Show when needed: a new player's bar starts with Look, Mark, Menu and the Dig, Haul and Idle cards.
## Every other tool and card joins the first time it matters (_due), keeps a gold frame for a few
## seconds, and stays. GameSettings.seen remembers it the way it remembers tips, so a returning player
## has the whole bar at once and "Replay all tips" starts over with the next run.

## What joins together: slot id -> [tool, job card or ""].
const SLOTS := {
	"wall": [JobsDef.TOOL_BUILD, JobsDef.BUILD],
	"guard": [JobsDef.TOOL_FLAG, JobsDef.GUARD],
	"clear": [JobsDef.TOOL_CANCEL, ""],
}
const ALL_AFTER := 300.0     ## seconds of play after which nothing is held back any more
const FRAME_TIME := 5.0      ## real seconds the gold frame stays; it only fades, it doesn't move
const GOLD := Color("f2c544")

var m: Node                  ## main.gd
var _shown := {}             ## slot id -> true
var _new := {}               ## slot id -> real seconds its frame has left

static func attach(main: Node) -> void:
	var r := JobReveal.new()
	r.m = main
	main.bar.add_child(r)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# scripted runs (autoplay, pacing bot, any dev flag) work with the whole bar
	var scripted := Game.autoplay or not OS.get_cmdline_user_args().is_empty()
	for id: String in SLOTS:
		if scripted or GameSettings.seen.has("slot_" + id):
			_shown[id] = true
	_lay_out()

## The first moment a slot matters. A tip, message or threat card that names a control is covered here.
func _due(id: String) -> bool:
	if m.time > ALL_AFTER or m._layer_i > 0 or not GameSettings.tutorials:
		return true
	match id:
		"wall":    # the first storm or flood warning, or walls already ordered
			return m.seal_status.storm_in.call() >= 0.0 or not m._harm.is_empty() or not m.js.build_marks.is_empty() or m.js.count(JobsDef.BUILD) > 0
		"guard":   # a raider, any threat's card, or a guard (a hatched Soldier is one)
			return is_instance_valid(m.raider) or not ThreatDirector.inst.known.is_empty() or m.js.count(JobsDef.GUARD) > 0
		"clear":   # the first stroke painted over more than one tile
			return m.input._stroke_moved and not m.input._stroke_cells.is_empty()
	return true

func _process(delta: float) -> void:
	for id: String in _new.keys():
		_new[id] -= delta / maxf(Engine.time_scale, 0.001)
		if _new[id] <= 0.0:
			_new.erase(id)
		queue_redraw()
	if _shown.size() == SLOTS.size() or _tapping():
		return
	for id: String in SLOTS:
		if not _shown.has(id) and _due(id):
			_shown[id] = true
			_new[id] = FRAME_TIME
			GameSettings.mark_seen("slot_" + id)
			_lay_out()

## Taps on the bar in the last second: its buttons don't move under a busy thumb. (A tip card takes
## every tap, so nothing waits while one is up.)
func _tapping() -> bool:
	return not GameSettings.frozen and m.bar._flash.values().any(func(t: float) -> bool: return m.bar._t - t < 0.8)

func _lay_out() -> void:
	var held := []
	for id: String in SLOTS:
		if not _shown.has(id):
			held.append_array(SLOTS[id])
	JobsDef.TOOLS = JobsDef.ALL_TOOLS.filter(func(t: String) -> bool: return not held.has(t))
	JobsDef.ORDER = JobsDef.ALL_JOBS.filter(func(j: String) -> bool: return not held.has(j))
	m.bar.queue_redraw()

func _draw() -> void:
	for id: String in _new:
		var a := clampf(_new[id], 0.0, 1.0)
		var tool := Rect2()
		var card := Rect2()
		for h: Dictionary in m.bar._hits:
			if h.kind == "tool" and h.id == SLOTS[id][0]:
				tool = h.rect
			elif h.kind != "tool" and h.id == SLOTS[id][1]:
				card = h.rect if card.size == Vector2.ZERO else card.merge(h.rect)
		for r: Rect2 in [tool, card]:
			if r.size != Vector2.ZERO:
				JobsDef.draw_round_frame(self, r.grow(2.0), 16, Color(GOLD, 0.14 * a), Color(GOLD, a), 4)
