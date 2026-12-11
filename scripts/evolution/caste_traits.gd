class_name CasteTraits
extends Node2D
## Gameplay effects of castes and traits that go beyond plain stat numbers, for ants that live under a
## jobs JobsSystem (the main game). Castes.apply() adds one to every non-worker ant; it finds the jobs
## system itself (duck-typed: a sibling of an ancestor with `brains` + `raiders`), so nothing else has
## to wire it, and it idles harmlessly where there is none (demo scenes).
##
## Stat traits already act through the jobs brains: stats.dig (Digger digs 2x, Iron Mandibles / Rock
## Breaker more), stats.carry (Carrier / Replete Crop / Honeypot haul extra loads), stats.fight (soldier
## guards wear raiders down faster). On top of that:
##   Shield Head - a soldier on Guard is a living door: a raider that reaches it bounces off (shoved one
##                 cell back toward its burrow every BLOCK_EVERY s, takes a hard knock) and cannot push
##                 past it, so a shield soldier posted in a tunnel neck seals that tunnel to raiders.
##   Diver       - swim > 0: never drowns (its air film), and trails air bubbles while submerged.
## Newly bought traits are written onto living ants of the caste at once (not only on new hatches).

const BLOCK_EVERY := 0.9
const BLOCK_REACH := 26.0        ## px, same as a guard's bite reach on the raider beetle
const BLOCK_DAMAGE := 1.2        ## extra hp knocked off the raider per bounce

var _ant: Ant
var _js: Node
var _seek_t := 0.0
var _block_t := 0.0
var _rings: Array[Dictionary] = []
var _bubbles: Array[Dictionary] = []
var _told := {}

func _ready() -> void:
	_ant = get_parent() as Ant
	z_index = 3
	Game.event.connect(_on_event)

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "trait_unlocked" and _ant != null and str(data.get("caste", "")) == _ant.caste:
		# speed is managed by the jobs brain (it scales a cached base), so leave it alone
		var s := Castes.stats_of(_ant.caste)
		for k in s:
			if k != "speed":
				_ant.stats[k] = s[k]

static func find_jobs(from: Node) -> Node:
	var n := from.get_parent()
	while n != null:
		for ch in n.get_children():
			if ch.get("raiders") is Array and ch.get("brains") is Dictionary:
				return ch
		n = n.get_parent()
	return null

func _physics_process(dt: float) -> void:
	if _ant == null:
		return
	if _js == null or not is_instance_valid(_js):
		_seek_t -= dt
		if _seek_t <= 0.0:
			_seek_t = 1.0
			_js = find_jobs(_ant)
			if _js != null and _ant.caste == "soldier":
				ShieldPosts.ensure(_js)   # tap a Shield Head soldier, then a tunnel, to post it as a plug
		return
	if _ant.caste == "soldier" and Castes.is_unlocked("shield_head") and _ant.job == "guard":
		_shield(dt)
	if float(_ant.stats.get("swim", 0.0)) > 0.0:
		_dive(dt)
	_tick_fx(dt)
	if _ant.caste == "soldier" and Castes.is_unlocked("shield_head") and _ant is ColonyAnt:
		queue_redraw()   # the head plate follows the body's turn every frame

## Shield Head: raiders that reach this guard bounce off it and are driven back.
func _shield(dt: float) -> void:
	_block_t -= dt
	if _block_t > 0.0:
		return
	for r in _js.get("raiders"):
		if not is_instance_valid(r) or not r.is_threat() or r.get("state") == 1:   # 1 = EMERGE
			continue
		if (r as Node2D).position.distance_to(_ant.position) > BLOCK_REACH:
			continue
		_block_t = BLOCK_EVERY
		var nav = _js.get("nav")
		var back: Array = nav.find_path(r.get("cell"), r.get("burrow")) if nav != null else []
		var old: Vector2 = r.position
		if back.size() >= 2:
			r.set("cell", back[1])
			r.position = r.call("_floor_pos", back[1])
			r.set("_knock", old - r.position)
			var p = r.get("_path")
			if p is Array:
				p.clear()
		r.set("hp", maxf(0.1, float(r.get("hp")) - BLOCK_DAMAGE))
		r.set("_flash", 1.0)
		var mid := _ant.position.lerp(old, 0.5)
		_rings.append({"p": to_local(_ant.get_parent().to_global(mid)), "t": 0.0})
		_js.emit_signal("floater", "bounced off the shield!", mid + Vector2(0, -16), Color("ffb08a"), null)
		Game.emit_event("shield_block", {"cell": _ant.cell})
		if not _told.has("shield"):
			_told["shield"] = true
			_js.emit_signal("toast", "Shield Head: the raider bounced off! Tap the soldier to post it as a plug", 2)
		return

## Diver: its air film means it never drowns; bubbles stream off it under water.
func _dive(dt: float) -> void:
	var brains: Dictionary = _js.get("brains")
	var b = brains.get(_ant)
	if b != null and float(b.get("submerged")) > 0.0:
		b.set("submerged", 0.0)
	if _js.has_method("water_at") and float(_js.call("water_at", _ant.cell)) >= 0.6:
		if randf() < dt * 6.0:
			_bubbles.append({"p": Vector2(randf_range(-3, 3), -3), "t": 0.0, "r": randf_range(0.8, 1.6)})
		if not _told.has("dive"):
			_told["dive"] = true
			_js.emit_signal("toast", "The diver swims the flood on its air film", 2)

func _tick_fx(dt: float) -> void:
	for r in _rings:
		r["t"] += dt
	_rings = _rings.filter(func(r): return r["t"] < 0.4)
	for b in _bubbles:
		b["t"] += dt
		b["p"] += Vector2(sin(b["t"] * 9.0) * 0.3, -14.0 * dt)
	_bubbles = _bubbles.filter(func(b): return b["t"] < 0.9)
	if not _rings.is_empty() or not _bubbles.is_empty() or _was_drawing:
		_was_drawing = not _rings.is_empty() or not _bubbles.is_empty()
		queue_redraw()

var _was_drawing := false

func _draw() -> void:
	if _ant is ColonyAnt and _ant.caste == "soldier" and Castes.is_unlocked("shield_head"):
		_draw_head_plate(_ant as ColonyAnt)
	for r in _rings:
		var k: float = r["t"] / 0.4
		var p: Vector2 = r["p"]
		draw_arc(p, 3.0 + k * 13.0, 0, TAU, 24, Color(1, 0.9, 0.7, 1.0 - k), 2.0 * (1.0 - k) + 0.5, true)
	for b in _bubbles:
		var a := 1.0 - float(b["t"]) / 0.9
		draw_arc(b["p"], b["r"], 0, TAU, 10, Color(0.85, 0.97, 1.0, a), 0.6, true)

## Shield Head on a living (top-down rendered) soldier: a broad, bowed armour plate across the front of
## its head, wider than the head itself, with a bright rim, so a shielded soldier reads at a glance.
func _draw_head_plate(ca: ColonyAnt) -> void:
	var f := Vector2.from_angle(ca.body_rot)
	var side := f.orthogonal()
	var s := ca.size
	var c := f * 6.6 * s
	var half := 4.4 * s
	var th := 1.9 * s
	var acc: Color = Castes.info("soldier")["accent"]
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in 9:
		var u := i / 8.0 * 2.0 - 1.0
		var bow := (1.0 - u * u) * 1.3 * s
		var p := c + side * u * half + f * bow
		outer.append(p + f * th * 0.5)
		inner.append(p - f * th * 0.5)
	var poly := outer.duplicate()
	var rev := inner.duplicate()
	rev.reverse()
	poly.append_array(rev)
	draw_polyline(outer, Color(acc, 0.3), th + 3.0, true)
	draw_colored_polygon(poly, Color("5a1410"))
	draw_polyline(outer, Color(1.0, 0.85, 0.6, 0.95), 1.0, true)
	draw_polyline(inner, Color(0.1, 0.02, 0.01, 0.9), 0.8, true)
	draw_circle(c + f * 0.9 * s, 0.9 * s, Color(acc.lightened(0.25), 0.95))
