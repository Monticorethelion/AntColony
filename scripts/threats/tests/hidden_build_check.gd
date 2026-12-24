extends SceneTree
## Answers from Menu > Build don't go into a cave nobody has found, and don't give it away.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/threats/tests/hidden_build_check.gd -- --dev-tier=8 --dev-bore=1500
## Runs scenes/main.tscn. In three layers the player's gallery ends beside a sealed cave: no cell in it may take
## an answer or be marked green, and a tap is answered as one on the rock. Then the gallery breaks in.
## Ends with "HIDDEN BUILD PASS" or "HIDDEN BUILD FAIL".

const TIERS := [4, 7, 8]
const RES := ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber", "fungus"]

var main: Node
var td: GDScript
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	main.visible = false   # (nothing to look at: runs faster)
	_run()

func _run() -> void:
	await process_frame
	td = load("res://scripts/threats/threat_director.gd")
	await _until(func() -> bool: return td.inst.threats.get(8) != null, 3.0)
	main.storm_clock = 1.0e9
	for r: String in RES:
		root.get_node("Game").add_res(r, 400)
	for tier: int in TIERS:
		await _layer(tier)
	print("HIDDEN BUILD %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _layer(tier: int) -> void:
	var w: Object = main.world
	var cave := _sealed_cave(td.band_rows(tier))
	_check("layer %d has a sealed cave" % tier, cave != null)
	if cave == null:
		return
	var b: Rect2i = cave.bounds
	var inside: Array[Vector2i] = []
	var rim := {}
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			var c := Vector2i(x, y)
			if cave.contains(c) and w.is_open(c):
				inside.append(c)
				for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					if w.is_solid(c + d):
						rim[c + d] = true
	# a gallery from the bore to a few tiles short of it
	var row: int = inside[inside.size() / 2].y
	var side := 1 if b.position.x > 36 else -1
	var stop: int = b.position.x - 5 if side > 0 else b.end.x + 4
	for x in range(36, stop + side, side):
		w.apply_dig(Vector2i(x, row), 1.0e6, 99)
	main._front = Vector2i(stop, row)
	await _wait(0.5)
	var ids: Array = td.BUILDS.keys().filter(func(id: String) -> bool: return int(td.BUILDS[id].tier) == tier)
	var marks := _marks(ids, inside + rim.keys())
	_check("layer %d: no green mark in the cave or on its walls: %s" % [tier, marks], marks.is_empty())
	var built := []
	var told := {}
	for id: String in ids:
		var rock := _tap(id, Vector2i(stop, row) + Vector2i(side * 2, 0))
		for c in inside:
			var said := _tap(id, c)
			if said == "":
				built.append(id)
				break
			if said != rock:
				told[id] = said
	_check("layer %d: nothing is built there: %s" % [tier, built], built.is_empty())
	_check("layer %d: a tap is answered as on rock, but for %s" % [tier, told], told.is_empty())
	for x in range(stop, stop + side * 12, side):
		w.apply_dig(Vector2i(x, row), 1.0e6, 99)
	await _wait(0.5)
	_check("layer %d: once broken into, it takes answers" % tier, cave.is_open and not _marks(ids, inside + rim.keys()).is_empty())

func _sealed_cave(rows: Vector2i) -> Object:
	for p: Object in main.pockets.breaches:
		var r: Rect2i = p.bounds
		if not p.is_open and r.position.y > rows.x + 4 and r.end.y < rows.y - 4 and absi(r.get_center().x - 36) < 30:
			return p
	return null

## id -> how many of these cells it would mark green.
func _marks(ids: Array, cells: Array) -> Dictionary:
	var out := {}
	for id: String in ids:
		td.inst.arm(id)
		var n := cells.filter(td.inst._ok_at).size()
		td.inst.disarm()
		if n > 0:
			out[id] = n
	return out

## A tap on c with this build in hand, and one more to confirm: "" = built, else what the player is told.
func _tap(id: String, c: Vector2i) -> String:
	td.inst.arm(id)
	td.inst._try_place(c)
	var why: String = td.inst._ghost_why
	if why == "":
		td.inst._try_place(c)
		if td.inst._arm != "":
			why = "not built"
	td.inst.disarm()
	return why

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _wait(secs: float) -> void:
	await _until(func() -> bool: return false, secs)

## Lets the game run until `done` or for `secs`; true once done.
func _until(done: Callable, secs: float) -> bool:
	var end: float = main.time + secs
	while main.time < end:
		td.inst._card = null   # (threats wait while a card is up, and nobody is here to put it away)
		td.inst._card_q.clear()
		if done.call():
			return true
		await process_frame
	return done.call()
