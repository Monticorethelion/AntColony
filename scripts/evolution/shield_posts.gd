class_name ShieldPosts
extends Node2D
## Shield Head in play: the player POSTS a Shield Head soldier as a living door.
##   1. Tap a Shield Head soldier (a "Tap to post" chip floats over it) -> placing mode.
##   2. Tap a narrow tunnel (up to MAX_GAP cells across) -> the soldier walks there, turns its face to
##      the outside and its armoured head plate locks across the passage: a door you can see.
##   3. Raider beetles that reach the door are HELD there: the front one rams the plate (thud, dent,
##      sparks, BLOCKED!) and the soldier bashes back until it is routed; the ones behind pile up in a
##      queue. Held beetles are no threat to the colony behind the door, so workers keep working.
## The first time a plug is set, beetles answer with a raid party, so the choice is tested at once.
## Tap a posted soldier again to move it or stand it down (it rejoins the jobs roster as idle).
##
## Works on a jobs JobsSystem (main game): soldiers come off the roster while posted (no brain drives
## them) and go back on with JobsSystem.adopt(). Raiders are jobs JobsRaider beetles; a held one is
## paused (its own physics off, animated from here) and taken out of js.raiders so workers do not flee
## it and guards do not mob it; it is put back when it is routed or gives up.
## Created on demand by CasteTraits (ensure()), or explicitly by a demo.

signal post_set(ant: Ant)
signal first_hold
signal raider_routed

const MAX_GAP := 4               ## widest passage a soldier can plug (cells across)
const BASH_EVERY := 0.95         ## s between rams of the front beetle (each answered by a shield bash)
const BASH_DAMAGE := 1.7         ## hp knocked off the front beetle per bash (JobsRaider.MAX_HP = 9)
const GIVE_UP := 16.0            ## s a queued beetle waits before it gives up and goes home
const TEST_RAID_DELAY := 1.5     ## s after the first plug is set before the raid party sets out
const PARTY := 3
const PICK_PX := 46.0            ## screen px: tap radius around a soldier
const DOOR_TH := 9.0             ## door plate thickness (world px)

var js: Node                     ## JobsSystem
var cam: Camera2D
var jinput: Node                 ## JobsInput (optional): blocked while placing
var ui: ShieldPostUI
var posts: Array[Dictionary] = []
var held := {}                   ## JobsRaider -> {post, base, bash_t, t, front}
var placing: Ant = null
var party: Array = []            ## raiders this node spawned
var burrow := Vector2i(-1, -1)
var raid_parent: Node            ## where spawned raiders live (default: the jobs system's parent)
var test_raid := true            ## the first plug brings a raid party
var raid_delay := TEST_RAID_DELAY
var party_size := PARTY
var bottom_px := 290.0           ## screen px at the bottom that belong to the tool bar (never world taps)
var top_px := 190.0              ## screen px at the top that belong to the resource bar / goal
var extra_ants: Array = []       ## demo: postable soldiers that are not on the jobs roster
var take_ant: Callable           ## optional override: func(ant) take it off its usual brain
var give_back: Callable          ## optional override: func(ant) hand it back
var blocked_fn: Callable         ## optional: func() -> bool, true while a sheet/menu owns the screen
var toast_fn: Callable           ## optional: func(text, kind) (default js.toast)
var shake_fn: Callable           ## optional: func(px)
var ever_posted := false
var hurry := 1.7                 ## speed factor while the soldier walks to its post
var time := 0.0
var _pace := RedrawPace.new()

var _raid_t := -1.0
var _raid_left := 0
var _escort_t := -1.0
var _told := {}
var _track := {}                 ## the finger this node owns: {start, ant, moved}
var _others_block := false
var _fx: Array[Dictionary] = []  ## world-space crumbs
var _check_t := 0.0

static func ensure(jobs: Node) -> ShieldPosts:
	var host := jobs.get_parent()
	if host == null:
		return null
	var n := host.get_node_or_null("ShieldPosts") as ShieldPosts
	if n == null:
		n = ShieldPosts.new()
		n.name = "ShieldPosts"
		host.add_child(n)
		n.setup(jobs)
	return n

func setup(jobs: Node) -> void:
	js = jobs
	z_index = 30   # over terrain trim, grass and ants: the door must read at a glance
	raid_parent = js.get_parent()
	for ch in js.get_parent().get_children():
		if ch is JobsInput:
			jinput = ch
	if burrow.x < 0:
		# the slice world knows where its beetles live; otherwise learn it from the first raid
		var sw = js.get_parent().get("sw")
		if sw is Object and (sw as Object).get_script() != null:
			var b = (sw as Object).get_script().get_script_constant_map().get("BURROW")
			if b is Vector2i:
				burrow = b
	Game.event.connect(_on_event)
	var layer := CanvasLayer.new()
	layer.layer = 14
	add_child(layer)
	ui = ShieldPostUI.new()
	ui.posts = self
	ui.banner_gap = bottom_px + 10.0
	layer.add_child(ui)

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "raider_spotted":
		var c = data.get("cell")
		if c is Vector2i:
			burrow = c
		# a raid on a plugged colony brings company: one more beetle follows the scout
		if _any_set() and _escort_t < 0.0 and _raid_left == 0:
			var mine := false
			for r in party:
				if is_instance_valid(r) and r.cell == c and r.state == JobsRaider.S.EMERGE:
					mine = true
			if not mine:
				_escort_t = 2.2

# ------------------------------------------------------------------ queries

## Shield Head soldiers that can be tapped (on the roster, demo extras, posted ones).
func soldiers() -> Array[Ant]:
	var out: Array[Ant] = []
	if not Castes.is_unlocked("shield_head"):
		return out
	for a in js.ants:
		if a.caste == "soldier" and is_instance_valid(a):
			out.append(a)
	for a in extra_ants:
		if is_instance_valid(a) and not out.has(a):
			out.append(a)
	for p in posts:
		if is_instance_valid(p.ant) and not out.has(p.ant):
			out.append(p.ant)
	return out

func post_of(a: Ant) -> Dictionary:
	for p in posts:
		if p.ant == a:
			return p
	return {}

func is_posted(a: Ant) -> bool:
	return not post_of(a).is_empty()

func held_count(p: Dictionary) -> int:
	var n := 0
	for r in held:
		if held[r].post == p:
			n += 1
	return n

func _any_set() -> bool:
	for p in posts:
		if p.state == "set":
			return true
	return false

func screen_of(world_p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world_p

func world_of(screen_p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_p

# ------------------------------------------------------------------ cuts (where a door can go)

func _open(c: Vector2i) -> bool:
	var w := Game.world
	if c.y < w.surface_y and c.x > 0 and c.x < w.width - 1:
		return true   # sky
	return w.in_bounds(c) and not w.is_solid(c)

## The door across the passage at (or next to) cell c:
## {cells, axis (passage direction), out (unit, toward the outside), stand, a, b (door ends, world)}
## or {why: reason} when there is no narrow tunnel there.
func cut_near(c: Vector2i) -> Dictionary:
	var best := {}
	var why := ""
	var tries: Array[Vector2i] = [c, c + Vector2i(0, 1), c + Vector2i(0, -1), c + Vector2i(1, 0), c + Vector2i(-1, 0)]
	for t in tries:
		var cut := _cut_at(t)
		if cut.has("cells"):
			return cut
		if why == "" and cut.has("why"):
			why = cut.why
	return {"why": why if why != "" else "Tap inside a tunnel"}

func _cut_at(c: Vector2i, own: Dictionary = {}) -> Dictionary:
	var w := Game.world
	if not w.in_bounds(c) or c.y < w.surface_y or w.is_solid(c):
		return {}
	var run := func(d: Vector2i, lim: int) -> int:
		var n := 0
		while n < lim and _open(c + d * (n + 1)):
			n += 1
		return n
	var l: int = run.call(Vector2i.LEFT, 8)
	var r: int = run.call(Vector2i.RIGHT, 8)
	var u: int = run.call(Vector2i.UP, 8)
	var d: int = run.call(Vector2i.DOWN, 8)
	var hw := l + r + 1
	var vh := u + d + 1
	var cells: Array[Vector2i] = []
	var axis := Vector2i.ZERO
	if hw <= vh and hw <= MAX_GAP:
		axis = Vector2i(0, 1)
		for x in range(c.x - l, c.x + r + 1):
			cells.append(Vector2i(x, c.y))
	elif vh < hw and vh <= MAX_GAP:
		axis = Vector2i(1, 0)
		for y in range(c.y - u, c.y + d + 1):
			cells.append(Vector2i(c.x, y))
	else:
		return {"why": "Too wide to plug: pick a tunnel up to %d wide" % MAX_GAP}
	for p in posts:
		for k in cells:
			if p.cells.has(k) and p.ant != placing and p != own:
				return {"why": "Another soldier already holds that tunnel"}
	var mid := Vector2(cells[0] + cells[cells.size() - 1]) * 0.5
	var depot: Vector2i = js.get("depot")
	if cells.has(depot):
		return {"why": "That is the store itself: plug the way in"}
	var reach := Vector2i(-1, -1)
	for k in cells:
		if Game.nav.is_walkable(k):
			reach = k
	if reach.x < 0:
		return {"why": "No footing there: pick a tunnel with a floor"}
	var path: Array[Vector2i] = Game.nav.find_path(depot, reach)
	if path.is_empty():
		return {"why": "The soldier can't reach that tunnel"}
	var prev: Vector2i = path[path.size() - 2] if path.size() >= 2 else depot
	var s := signf(float((reach - prev).x * axis.x + (reach - prev).y * axis.y))
	if s == 0.0:
		s = signf(float((reach - depot).x * axis.x + (reach - depot).y * axis.y))
	if s == 0.0:
		s = -1.0
	var out := Vector2(axis) * s
	# the soldier braces just inside the door (one cell in), nearest the middle; else in the cut itself
	var stand := Vector2i(-1, -1)
	var sd := INF
	for k in cells:
		for kk in [k - Vector2i(out), k]:
			var dd := Vector2(kk).distance_to(mid - (out if kk != k else Vector2.ZERO)) + (0.0 if kk != k else 3.0)
			if Game.nav.is_walkable(kk) and not Game.world.is_solid(kk) and dd < sd:
				sd = dd
				stand = kk
	var ts := float(Tiles.TILE_SIZE)
	var c0 := WorldData.cell_to_pos(cells[0])
	var c1 := WorldData.cell_to_pos(cells[cells.size() - 1])
	var across := Vector2(1, 0) if axis.y != 0 else Vector2(0, 1)
	var face := out * 1.0   # the plate fills the cut row, a little toward the outside
	# it bites into the walls at both ends; a one-cell neck still gets a plate wide enough to read
	var over := maxf(1.5, (30.0 - cells.size() * ts) * 0.5)
	return {"cells": cells, "axis": axis, "out": out, "stand": stand, "key": c,
		"a": c0 - across * (ts * 0.5 + over) + face, "b": c1 + across * (ts * 0.5 + over) + face}

## A cut on the route raiders take from their burrow to the store (the nest mouth in the slice),
## suggested with a ghost door while placing. {} when unknown.
func suggested_cut() -> Dictionary:
	if burrow.x < 0:
		return {}
	var path: Array[Vector2i] = Game.nav.find_path(burrow, js.get("depot"))
	for c in path:
		if c.y < Game.world.surface_y:
			continue
		var cut := _cut_at(c)
		if cut.has("cells"):
			return cut
	return {}

# ------------------------------------------------------------------ posting

func begin_placing(a: Ant) -> void:
	placing = a
	ui.placing_changed()

func cancel_placing() -> void:
	placing = null
	ui.placing_changed()

func post(a: Ant, cut: Dictionary) -> void:
	var old := post_of(a)
	if not old.is_empty():
		_drop_post(old, false)
	else:
		_take(a)
	a.stop()
	var p := {"ant": a, "key": cut.key, "cells": cut.cells, "axis": cut.axis, "out": cut.out, "stand": cut.stand, "a": cut.a, "b": cut.b,
		"state": "walk", "deploy": 0.0, "dent": 0.0, "flash": 0.0, "hits": 0, "routs": 0, "t": 0.0, "retry": 0}
	posts.append(p)
	if not p.has("speed0"):
		p["speed0"] = a.speed
	a.speed = p.speed0 * hurry   # it hurries to its post
	placing = null
	ui.placing_changed()
	if not a.go_to(cut.stand, Game.nav):
		_drop_post(p, true)
		_say("", "The soldier can't reach that tunnel", 1)
		return
	_say("", "The shield soldier heads for its post", 0)

func stand_down(a: Ant) -> void:
	var p := post_of(a)
	if not p.is_empty():
		_drop_post(p, true)
		_say("", "The soldier stands down and rejoins the colony", 0)
	placing = null
	ui.placing_changed()

func _drop_post(p: Dictionary, hand_back: bool) -> void:
	for r in held.keys():
		if held[r].post == p:
			_release(r, "advance")
	posts.erase(p)
	var a: Ant = p.ant
	var mk := _marker(a) if is_instance_valid(a) else null
	if mk != null:
		mk.plug = 0.0
	if is_instance_valid(a) and p.has("speed0"):
		a.speed = p.speed0
	if hand_back and is_instance_valid(a):
		var ca := a as ColonyAnt
		if ca != null:
			ca.look = Vector2.ZERO
		_give(a)

func _marker(a: Ant) -> CasteMarker:
	for ch in a.get_children():
		if ch is CasteMarker:
			return ch
	return null

func _take(a: Ant) -> void:
	if take_ant.is_valid():
		take_ant.call(a)
		return
	var ants: Array = js.get("ants")
	if not ants.has(a):
		return
	var brains: Dictionary = js.get("brains")
	var b = brains.get(a)
	if b != null:
		b.drop_everything()
		b.reset()
	ants.erase(a)
	brains.erase(a)
	(js.get("posts") as Dictionary).erase(a)
	if js.get("selected") == a:
		js.select(null)
	a.job = JobsDef.IDLE
	js.emit_signal("jobs_changed")

func _give(a: Ant) -> void:
	if give_back.is_valid():
		give_back.call(a)
		return
	a.job = JobsDef.IDLE
	js.adopt(a)

func _say(key: String, text: String, kind: int) -> void:
	if key != "":
		if _told.has(key):
			return
		_told[key] = true
	if toast_fn.is_valid():
		toast_fn.call(text, kind)
	else:
		js.emit_signal("toast", text, kind)

# ------------------------------------------------------------------ input

func _input_ok() -> bool:
	if Economy.is_staging() or _others_block:
		return false
	if blocked_fn.is_valid() and blocked_fn.call():
		return false
	return true

## The soldier under a screen point (nearest within PICK_PX), or null.
func soldier_at(sp: Vector2) -> Ant:
	var best: Ant = null
	var bd := PICK_PX
	for a in soldiers():
		var d := screen_of(a.position).distance_to(sp)
		if d < bd:
			bd = d
			best = a
	return best

func _input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag):
		return
	if not _input_ok():
		_track = {}
		return
	var vh := get_viewport().get_visible_rect().size.y
	if e is InputEventScreenTouch:
		var st := e as InputEventScreenTouch
		if st.index != 0:
			if not _track.is_empty():
				_track["moved"] = true   # a second finger: a pinch, not a tap
			return
		if st.pressed:
			if st.position.y > vh - bottom_px or st.position.y < top_px and not ui.hit_button(st.position):
				return
			if placing != null or ui.hit_button(st.position):
				_track = {"start": st.position, "moved": false, "ant": null}
				get_viewport().set_input_as_handled()
				return
			if jinput != null and jinput.get("bar") != null and str(jinput.get("bar").get("armed_job")) != "":
				return   # the player is handing out a job: let the jobs input take the tap
			var a := soldier_at(st.position)
			if a != null:
				_track = {"start": st.position, "moved": false, "ant": a}
				get_viewport().set_input_as_handled()
		elif not _track.is_empty():
			var tr := _track
			_track = {}
			get_viewport().set_input_as_handled()
			if not tr.moved:
				_tap(st.position, tr.ant)
	elif e is InputEventScreenDrag and not _track.is_empty():
		var sd := e as InputEventScreenDrag
		if sd.index != 0:
			return
		if sd.position.distance_to(_track.start) > 16.0:
			_track["moved"] = true
		if _track.moved and cam != null:
			cam.position -= sd.relative / cam.zoom
			if cam.has_method("clamp_to_bounds"):
				cam.clamp_to_bounds()
		get_viewport().set_input_as_handled()

func _tap(sp: Vector2, on_ant: Ant) -> void:
	var btn := ui.hit_button(sp)
	if btn == "cancel":
		cancel_placing()
		return
	if btn == "stand_down" and placing != null:
		stand_down(placing)
		return
	if placing == null:
		if on_ant != null:
			begin_placing(on_ant)
		return
	var other := soldier_at(sp)
	if other == placing:
		cancel_placing()
		return
	if other != null and not is_posted(other):
		begin_placing(other)
		return
	var cut := cut_near(WorldData.pos_to_cell(world_of(sp)))
	if cut.has("cells"):
		ui.tap_ok(sp)
		post(placing, cut)
	else:
		ui.tap_bad(sp, str(cut.get("why", "")))

# ------------------------------------------------------------------ per frame

func _process(dt: float) -> void:
	time += dt
	if cam == null or not is_instance_valid(cam):
		cam = get_viewport().get_camera_2d()
	# the jobs input stands aside while a soldier is being placed (main sets `blocked` for its own
	# sheets each frame before this runs: remember that so our own taps respect it too)
	if jinput != null and is_instance_valid(jinput):
		_others_block = bool(jinput.get("blocked"))
		if placing != null:
			jinput.set("blocked", true)
	if placing != null and not is_instance_valid(placing):
		cancel_placing()
	_greet_new_soldiers()
	for p in posts.duplicate():
		_tick_post(p, dt)
	for i in range(_fx.size() - 1, -1, -1):
		var f := _fx[i]
		f.t += dt
		f.v += Vector2(0, 240) * dt
		f.p += f.v * dt
		if f.t >= f.life:
			_fx.remove_at(i)
	if _pace.live(placing != null or not (posts.is_empty() and _fx.is_empty())):
		queue_redraw()

var _seen := {}

## A Shield Head soldier just hatched (or the trait just came in): say what it is for, replacing the
## generic "give it a job" hatch toast.
func _greet_new_soldiers() -> void:
	for a in soldiers():
		if _seen.has(a):
			continue
		_seen[a] = true
		if is_posted(a):
			continue
		var econ = js.get_parent().get("econ")
		if econ is Object and (econ as Object).get("toast") is Object and (econ as Object).get("toast").has_method("dismiss_prefix"):
			(econ as Object).get("toast").dismiss_prefix("A soldier")
		_say("", "Shield soldier ready: tap it, then a tunnel to plug", 2)

func _tick_post(p: Dictionary, dt: float) -> void:
	var a: Ant = p.ant
	if not is_instance_valid(a):
		_drop_post(p, false)
		return
	p.t += dt
	p.dent = move_toward(p.dent, 0.0, dt * 5.0)
	p.flash = move_toward(p.flash, 0.0, dt * 4.0)
	var ca := a as ColonyAnt
	if p.state == "walk":
		if not a.moving:
			if a.cell == p.stand:
				a.speed = p.speed0
				p.state = "set"
				p.t = 0.0
				_crumbs((p.a + p.b) * 0.5, 14, 1.0)
				if shake_fn.is_valid():
					shake_fn.call(3.0)
				var tw := create_tween()
				tw.tween_method(func(v: float): p.deploy = v, 0.0, 1.0, 0.45)
				var mk := _marker(a)
				if mk != null and (p.out as Vector2).y < -0.5:
					create_tween().tween_property(mk, "plug", 1.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				post_set.emit(a)
				if not ever_posted:
					ever_posted = true
				_say("", "Tunnel plugged! The shield holds it shut", 2)
				if test_raid and not _told.has("test_raid") and not _raiders_out():
					_told["test_raid"] = true
					_raid_t = raid_delay
					_raid_left = party_size
			elif p.retry < 3:
				p.retry += 1
				a.go_to(p.stand, Game.nav)
			else:
				_drop_post(p, true)
				_say("", "The soldier can't reach that tunnel", 1)
				return
	else:
		if ca != null:
			ca.look = p.out
		elif a.get_child_count() > 0:
			a.heading = p.out
		_check_t -= dt
		if _check_t <= 0.0:
			_check_t = 0.5
			if not _still_valid(p):
				_drop_post(p, true)
				_say("", "The tunnel changed: the soldier left its post", 1)
				return

func _still_valid(p: Dictionary) -> bool:
	var cut := _cut_at(p.key, p)
	return cut.has("cells") and cut.cells == p.cells

func _raiders_out() -> bool:
	for r in js.get("raiders"):
		if is_instance_valid(r) and r.is_threat():
			return true
	return not held.is_empty()

func _physics_process(dt: float) -> void:
	# the raid party the first plug provokes, and the escort that follows later scouts
	if _raid_t >= 0.0:
		_raid_t -= dt
		if _raid_t <= 0.0:
			if _raid_left == party_size:
				_say("", "Beetles smell the colony: a raid party of %d is coming!" % party_size, 1)
			_spawn_raider()
			_raid_left -= 1
			_raid_t = _party_gap if _raid_left > 0 else -1.0
	if _escort_t >= 0.0:
		_escort_t -= dt
		if _escort_t <= 0.0:
			_escort_t = -1.0
			_spawn_raider()
	for r in party.duplicate():
		if not is_instance_valid(r):
			party.erase(r)
		elif r.state == JobsRaider.S.GONE:
			party.erase(r)
			r.queue_free()
	_catch_raiders()
	_tick_held(dt)

## Send a raid party now (n beetles, the first after `delay` s, then one every `gap` s).
func start_raid(n: int, delay: float, gap: float) -> void:
	_raid_left = n
	party_size = n
	_raid_t = delay
	_party_gap = gap

var _party_gap := 1.7

func _spawn_raider() -> void:
	if burrow.x < 0:
		return
	var r := JobsRaider.new()
	r.name = "PartyRaider"
	raid_parent.add_child(r)
	var col = js.get("colony")
	if col is Node and (col as Node).get_parent() == raid_parent:
		raid_parent.move_child(r, (col as Node).get_index() + 1)
	r.setup(js, burrow, js.get("depot"))
	r.emerge()
	party.append(r)

## Beetles whose next step crosses a set door (from outside) are held there; the ones behind them queue.
func _catch_raiders() -> void:
	if posts.is_empty():
		return
	for r in (js.get("raiders") as Array).duplicate():
		if not is_instance_valid(r) or held.has(r):
			continue
		var st: int = r.state
		if st != JobsRaider.S.ADVANCE and st != JobsRaider.S.FIGHT and st != JobsRaider.S.STEAL:
			continue
		var path: Array = r.get("_path")
		var nxt: Vector2i = path[0] if not path.is_empty() else r.cell
		for p in posts:
			if p.state != "set" or p.deploy < 0.5:
				continue
			var outside: bool = Vector2(r.cell - (p.cells[0] as Vector2i)).dot(p.out) > 0.0
			if not outside:
				continue
			if p.cells.has(nxt) or p.cells.has(r.cell):
				_hold(r, p)
				break
			var queued := false
			for h in held:
				if held[h].post != p or not is_instance_valid(h):
					continue
				if _door_dist(p, held[h].base) >= _door_dist(p, r.position):
					continue   # only beetles nearer the door than this one block it
				if h.cell == nxt or h.cell == r.cell or (h as Node2D).position.distance_to(r.position) < 15.0:
					queued = true
			if queued:
				_hold(r, p)
				break

func _hold(r: JobsRaider, p: Dictionary) -> void:
	r.set_physics_process(false)
	(js.get("raiders") as Array).erase(r)
	r.state = JobsRaider.S.FIGHT
	r.set("_moving", false)
	held[r] = {"post": p, "base": r.position, "bash_t": 0.35, "t": 0.0, "front": false}
	if held.size() == 1 and not _told.has("hold"):
		first_hold.emit()
	_say("hold", "The plug holds! Beetles pile up outside the shield", 2)

## Put a held beetle back under its own control: "rout" (beaten, flees with nothing), "leave" (gives
## up), "advance" (the door went away).
func _release(r: JobsRaider, how: String) -> void:
	var h: Dictionary = held[r]
	held.erase(r)
	if not is_instance_valid(r):
		return
	r.position = h.base
	r.set_physics_process(true)
	var rl: Array = js.get("raiders")
	if not rl.has(r):
		rl.append(r)
	match how:
		"rout":
			r.hp = 0.0
			r.call("_rout")
		"leave":
			r.state = JobsRaider.S.LEAVE
			r.call("_set_course", r.burrow)
		_:
			r.state = JobsRaider.S.ADVANCE
			r.call("_set_course", r.goal)

func _tick_held(dt: float) -> void:
	if held.is_empty():
		return
	# the beetle nearest each door is at the front and rams it; the rest wait their turn
	var front := {}
	for r in held.keys():
		if not is_instance_valid(r):
			held.erase(r)
			continue
		var p: Dictionary = held[r].post
		var dd := _door_dist(p, held[r].base)
		if not front.has(p) or dd < _door_dist(p, held[front[p]].base):
			front[p] = r
	for r in held.keys():
		var h: Dictionary = held[r]
		var p: Dictionary = h.post
		h.t += dt
		var is_front: bool = front.get(p) == r
		h.front = is_front
		# keep the beetle alive on screen: its own physics is off, so age its animation here
		r.set("_t", float(r.get("_t")) + dt)
		r.set("_flash", maxf(0.0, float(r.get("_flash")) - dt * 4.0))
		r.set("_knock", (r.get("_knock") as Vector2).move_toward(Vector2.ZERO, dt * 40.0))
		var sp: Array = r.get("_sparks")
		for s in sp:
			s.t += dt
		r.set("_sparks", sp.filter(func(s): return s.t < 0.3))
		var door := _door_point(p, h.base)
		var to: Vector2 = (door - h.base)
		if absf(to.x) > 0.5:
			r.facing = signf(to.x)
		if not is_front:
			r.position = h.base
			r.state = JobsRaider.S.ADVANCE   # pushing at the back of the queue (legs going)
			r.set("_moving", true)
			r.set("_gait", float(r.get("_gait")) + dt * 9.0)
			if h.t > GIVE_UP:
				_release(r, "leave")
				_say("give_up", "A raider gave up at the plug and went home", 2)
			r.queue_redraw()
			continue
		if _door_dist(p, h.base) > 13.0:
			_release(r, "advance")   # the beetle ahead was routed: step up to the door (caught there)
			continue
		r.state = JobsRaider.S.FIGHT
		r.set("_moving", false)
		# a short run-up and a lunge into the plate, then the bash throws it back
		h.bash_t -= dt
		var ph := 1.0 - clampf(h.bash_t / BASH_EVERY, 0.0, 1.0)
		var lunge := smoothstep(0.62, 1.0, ph) * 5.0 - smoothstep(0.0, 0.5, ph) * (1.0 - smoothstep(0.5, 0.62, ph)) * 2.0
		r.position = h.base + to.normalized() * lunge if to.length() > 0.1 else h.base
		if h.bash_t <= 0.0:
			h.bash_t = BASH_EVERY
			_bash(r, h, p, door)
		r.queue_redraw()

func _bash(r: JobsRaider, h: Dictionary, p: Dictionary, door: Vector2) -> void:
	p.hits += 1
	p.dent = 1.0
	p.flash = 1.0
	var away: Vector2 = (h.base - door).normalized() if h.base.distance_to(door) > 0.1 else p.out
	r.set("_knock", away * 7.0)
	r.set("_flash", 1.0)
	var sp: Array = r.get("_sparks")
	sp.append({"p": door + p.out * 2.0, "t": 0.0})
	sp.append({"p": door + p.out * 3.0 + Vector2(randf_range(-3, 3), randf_range(-3, 3)), "t": 0.05})
	r.set("_sparks", sp)
	var fight := 3.6
	if is_instance_valid(p.ant):
		fight = float(p.ant.stats.get("fight", 3.6))
	r.hp = maxf(0.0, r.hp - BASH_DAMAGE * fight / 3.6)
	var ca := p.ant as ColonyAnt
	if ca != null:
		ca.work_t = 0.35   # the soldier heaves its head into the blow
	var mk := _marker(p.ant) if is_instance_valid(p.ant) else null
	if mk != null:
		var tw := create_tween()
		tw.tween_property(mk, "brace", 3.0, 0.05)
		tw.tween_property(mk, "brace", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_crumbs(door + p.out * 2.0, 7, 0.8)
	ui.word("BLOCKED!" if p.hits % 3 != 0 else "BASH!", door + p.out * 10.0)
	if shake_fn.is_valid():
		shake_fn.call(2.5)
	if r.hp <= 0.0:
		_release(r, "rout")
		p.routs += 1
		raider_routed.emit()
		ui.word("ROUTED!", door + p.out * 16.0)

func _door_point(p: Dictionary, from: Vector2) -> Vector2:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var ab := b - a
	var u := clampf((from - a).dot(ab) / maxf(ab.length_squared(), 0.01), 0.15, 0.85)
	return a + ab * u + p.out * DOOR_TH * 0.5

func _door_dist(p: Dictionary, from: Vector2) -> float:
	return from.distance_to(_door_point(p, from))

func _crumbs(at: Vector2, n: int, power: float) -> void:
	for i in n:
		var side := -1.0 if i % 2 == 0 else 1.0
		_fx.append({"p": at + Vector2(side * randf_range(1, 6), 0), "t": 0.0, "life": randf_range(0.4, 0.8),
			"v": Vector2(side * randf_range(15, 50), randf_range(-70, -25)) * power, "r": randf_range(0.6, 1.3),
			"c": Color(0.5, 0.36, 0.22).lerp(Color(0.78, 0.62, 0.42), randf())})

# ------------------------------------------------------------------ drawing (world space)

func _draw() -> void:
	for p in posts:
		if p.state == "set" or p.deploy > 0.0:
			draw_door(self, p.a, p.b, p.out, p.deploy, p.dent, p.flash, time, 1.0)
		elif is_instance_valid(p.ant):
			# on its way: a dashed outline shows where the door will lock
			draw_door(self, p.a, p.b, p.out, 1.0, 0.0, 0.0, time, 0.3 + 0.15 * GameSettings.wave(time * 6.0))
	if placing != null:
		var sg := suggested_cut()
		if sg.has("cells") and post_of(placing).get("cells", []) != sg.cells:
			draw_door(self, sg.a, sg.b, sg.out, 1.0, 0.0, 0.0, time, 0.35 + 0.25 * GameSettings.wave(time * 5.0))
		if is_instance_valid(placing):
			var pr := 13.0 + sin(time * 6.0) * 1.5
			draw_arc(placing.position, pr, 0, TAU, 32, Color(1, 0.85, 0.4, 0.9), 2.0, true)
	for f in _fx:
		draw_circle(f.p, f.r, Color(f.c, 1.0 - pow(f.t / f.life, 2)))

## The shield door: a thick, slightly bowed chitin plate from a to b, its polished face toward `out`.
## deploy 0..1 grows it from the middle; dent pushes it in; flash whitens it on a hit; ghost < 1 is a
## see-through preview.
static func draw_door(ci: CanvasItem, a: Vector2, b: Vector2, out: Vector2, deploy: float, dent: float, flash: float, t: float, ghost: float) -> void:
	if deploy <= 0.01:
		return
	var e := UiKit.ease_out_back(clampf(deploy, 0.0, 1.0))
	var mid := (a + b) * 0.5
	var a2 := mid + (a - mid) * e
	var b2 := mid + (b - mid) * e
	var acc: Color = Castes.info("soldier")["accent"]
	var base: Color = Castes.info("soldier")["color"]
	var th := DOOR_TH
	var n := 14
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var line := PackedVector2Array()
	for i in n + 1:
		var u := float(i) / n
		var bow := sin(u * PI) * (1.6 - dent * 2.6)
		var p := a2.lerp(b2, u) + out * bow
		var taper := 0.75 + 0.25 * sin(u * PI)
		outer.append(p + out * th * 0.5 * taper)
		inner.append(p - out * th * 0.5 * taper)
		line.append(p)
	var poly := outer.duplicate()
	var rev := inner.duplicate()
	rev.reverse()
	poly.append_array(rev)
	var g := ghost
	# soft glow so the plate pops against a dark tunnel
	ci.draw_polyline(line, Color(acc, 0.22 * g), th + 7.0, true)
	var fill := base.darkened(0.2).lerp(Color(1, 0.95, 0.85), flash * 0.7)
	ci.draw_colored_polygon(poly, Color(fill, g))
	# chitin scutes: seams across the plate, a lighter top band and a polished outer rim
	for k in range(1, 5):
		var u := k / 5.0
		var i := int(u * n)
		ci.draw_line(outer[i].lerp(inner[i], 0.1), outer[i].lerp(inner[i], 0.9), Color(0.1, 0.02, 0.01, 0.55 * g), 0.9, true)
	var band := PackedVector2Array()
	for i in n + 1:
		band.append(outer[i].lerp(inner[i], 0.3))
	ci.draw_polyline(band, Color(acc.lightened(0.15), 0.55 * g), 1.4, true)
	ci.draw_polyline(outer, Color(1.0, 0.86, 0.62, 0.95 * g), 1.5, true)
	ci.draw_polyline(inner, Color(0.12, 0.03, 0.02, 0.9 * g), 1.2, true)
	# boss in the middle (the soldier's brow) with a moving glint
	var bm := line[n / 2]
	ci.draw_circle(bm, th * 0.45, Color(base.darkened(0.45), g))
	ci.draw_arc(bm, th * 0.45, 0, TAU, 20, Color(acc.lightened(0.3), 0.95 * g), 1.0, true)
	var gl := fmod(t * 0.35, 1.0)
	var gi := clampi(int(gl * n), 0, n)
	ci.draw_circle(outer[gi].lerp(inner[gi], 0.25), 1.1, Color(1, 1, 1, 0.7 * g * sin(gl * PI)))
	# hinge pegs driven into the walls at both ends
	var along := (b2 - a2).normalized()
	for k in 2:
		var p: Vector2 = a2 if k == 0 else b2
		var d := -along if k == 0 else along
		var peg := PackedVector2Array([p + out * th * 0.32, p + out * th * 0.32 + d * 3.0, p - out * th * 0.32 + d * 3.0, p - out * th * 0.32])
		ci.draw_colored_polygon(peg, Color(0.16, 0.05, 0.03, g))
