class_name EvoShieldPlug
extends Node2D
## The Shield Head payoff, staged at close zoom (demo director). A Shield Head soldier stands on end in
## the one-tile neck of the nest mouth with its flat armoured face flush with the surface - a living
## door. A raider walks up, rears and rams the plug twice (thud, screen-shake, crumbs, the soldier is
## driven down a few px and springs back), then the soldier's jaws snap up out of the hole and flip
## the raider over onto its back; it rights itself and flees. A "SHIELD HEAD" callout ties the payoff
## to the trait bought in the evolution tree.

signal blocked(n: int)
signal flipped
signal finished

var soldier: Ant
var marker: CasteMarker
var mouth := Vector2i.ZERO      ## the neck's top cell (opens onto the surface)
var shake: Callable             ## func(px: float)
var raider: EvoIntruder
var callout: PlugCallout
var hits := 0
var plugged := false
var _attacking := false
var _fx: Array[Dictionary] = []  ## crumbs / rings / words in world space
var _t := 0.0

func setup(ant: Ant, neck_top: Vector2i, ui_parent: Node, shake_fn: Callable) -> void:
	soldier = ant
	mouth = neck_top
	shake = shake_fn
	z_index = 6
	for ch in ant.get_children():
		if ch is CasteMarker:
			marker = ch
	callout = PlugCallout.new()
	callout.plug = self
	ui_parent.add_child(callout)

## World point at the middle of the shield face (top of the neck, at the surface line).
func face_pos() -> Vector2:
	return WorldData.cell_to_pos(mouth) + Vector2(0, -3.0)

## Rotate the soldier up into the neck, face flush with the mouth.
func plug_in(dur := 0.35) -> void:
	soldier.heading = Vector2.UP
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(marker, "plug", 1.0, dur)
	tw.tween_callback(func():
		plugged = true
		_maybe_attack())
	_crumbs(face_pos() + Vector2(0, 4), 6, 0.6)

## A raider walks in from the right along the surface and stops at the lip, then attacks.
func send_raider(parent: Node, from_cells := 9.0, spd := 95.0) -> void:
	raider = EvoIntruder.new()
	var ts := float(Tiles.TILE_SIZE)
	var surf := Game.world.surface_y * ts
	var lip := face_pos().x + 17.0
	raider.path = [Vector2(face_pos().x + from_cells * ts, surf), Vector2(lip, surf)]
	raider.speed = spd
	parent.add_child(raider)
	raider.arrived.connect(_maybe_attack)
	_attacking = false

## The raider attacks once it is at the lip and the plug is in place (it waits, rearing, until then).
func _maybe_attack() -> void:
	if _attacking or not plugged or raider == null or not is_instance_valid(raider) or raider.state != "wait":
		return
	_attacking = true
	var tw := create_tween()
	tw.tween_interval(0.15)
	_ram(tw, 0.0)
	tw.tween_interval(0.12)
	_ram(tw, 1.0)
	tw.tween_interval(0.22)
	tw.tween_callback(_snap)

## One charge: rear back, lunge nose-first into the shield, recoil.
func _ram(tw: Tween, k: float) -> void:
	var lip := raider.position
	var hit := face_pos() + Vector2(11.0, 1.0)
	tw.tween_callback(func(): raider.state = "puppet")
	tw.set_parallel()
	tw.tween_property(raider, "tilt", -0.45, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_property(raider, "position", lip + Vector2(7.0, -1.0), 0.18).set_trans(Tween.TRANS_SINE)
	tw.set_parallel(false)
	tw.set_parallel()
	tw.tween_property(raider, "tilt", 0.62, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(raider, "position", hit, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.set_parallel(false)
	tw.tween_callback(func(): _thud(k))
	tw.set_parallel()
	tw.tween_property(raider, "position", lip + Vector2(6.0 + 4.0 * k, 0.0), 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(raider, "tilt", -0.3, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.set_parallel(false)

func _thud(k: float) -> void:
	hits += 1
	var p := face_pos() + Vector2(4.0, -1.0)
	raider.spark(p, 10 + int(6 * k), 0.8 + 0.4 * k)
	raider.stun = 0.4 + 0.4 * k
	_crumbs(p + Vector2(0, 3), 10 + int(8 * k), 1.0 + 0.5 * k)
	_fx.append({"kind": "ring", "p": p, "t": 0.0, "life": 0.35})
	_fx.append({"kind": "word", "p": p + Vector2(14.0, -15.0), "t": 0.0, "life": 0.6, "s": "THUD!" if hits == 1 else "BLOCKED!"})
	if shake.is_valid():
		shake.call(4.0 + 3.0 * k)
	# the plug takes the blow: driven down the neck, then springs back flush
	var tw := create_tween()
	tw.tween_property(marker, "brace", 2.5 + 1.5 * k, 0.05)
	tw.tween_property(marker, "brace", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	callout.pop(hits)
	blocked.emit(hits)

## The counter: jaws gape, the soldier pops half out of the neck, snaps shut and flips the raider.
func _snap() -> void:
	var tw := create_tween()
	tw.tween_property(marker, "jaw_open", 0.28, 0.08)
	tw.set_parallel()
	tw.tween_property(marker, "plug_lift", 15.0, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(marker, "jaw_open", -0.06, 0.07)
	tw.set_parallel(false)
	tw.tween_callback(func():
		var p := face_pos() + Vector2(8.0, -6.0)
		raider.spark(p, 18, 1.3)
		raider.flip_out(Vector2(1, 0), 1.0)
		_fx.append({"kind": "ring", "p": p, "t": 0.0, "life": 0.45})
		_fx.append({"kind": "word", "p": p + Vector2(10.0, -14.0), "t": 0.0, "life": 1.0, "s": "SNAP!"})
		if shake.is_valid():
			shake.call(5.0)
		callout.snap()
		flipped.emit())
	tw.tween_interval(0.12)
	tw.tween_property(marker, "plug_lift", 8.0, 0.35).set_trans(Tween.TRANS_SINE)
	tw.tween_property(marker, "jaw_open", -1.0, 0.0)
	tw.tween_interval(1.0)
	tw.tween_callback(func(): finished.emit())

func _crumbs(p: Vector2, n: int, power: float) -> void:
	for i in n:
		var side := -1.0 if i % 2 == 0 else 1.0
		_fx.append({"kind": "crumb", "p": p + Vector2(side * randf_range(3, 7), 0), "t": 0.0, "life": randf_range(0.4, 0.8),
			"v": Vector2(side * randf_range(15, 55), randf_range(-70, -25)) * power, "r": randf_range(0.6, 1.3),
			"c": Color(0.5, 0.36, 0.22).lerp(Color(0.75, 0.6, 0.4), randf())})

func _process(dt: float) -> void:
	_t += dt
	for i in range(_fx.size() - 1, -1, -1):
		var f := _fx[i]
		f["t"] += dt
		if f["kind"] == "crumb":
			f["v"] += Vector2(0, 260) * dt
			f["p"] += f["v"] * dt
		if f["t"] >= f["life"]:
			_fx.remove_at(i)
	queue_redraw()

func _draw() -> void:
	for f in _fx:
		var k: float = f["t"] / f["life"]
		var p: Vector2 = f["p"]
		match f["kind"]:
			"crumb":
				draw_circle(p, f["r"], Color(f["c"], 1.0 - k * k))
			"ring":
				draw_arc(p, 3.0 + k * 14.0, 0, TAU, 28, Color(1, 0.95, 0.8, 1.0 - k), 1.6 * (1.0 - k) + 0.4, true)
				draw_arc(p, 2.0 + k * 9.0, 0, TAU, 20, Color(1, 0.7, 0.35, 0.8 * (1.0 - k)), 1.0, true)

## Screen-space callout that names the trait doing the work, with a leader line to the shield face.
class PlugCallout extends Control:
	var plug: EvoShieldPlug
	var _show := 0.0
	var _pop := 0.0
	var _hits := 0
	var _snapped := false
	var _t := 0.0

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func pop(n: int) -> void:
		_hits = n
		_pop = 1.0

	func snap() -> void:
		_snapped = true
		_pop = 1.0

	func _process(dt: float) -> void:
		_t += dt
		if _hits > 0:
			_show = minf(1.0, _show + dt * 5.0)
		_pop = maxf(0.0, _pop - dt * 3.0)
		queue_redraw()

	func _draw() -> void:
		if plug == null or not is_instance_valid(plug):
			return
		if _show <= 0.0:
			return
		var acc: Color = Castes.info("soldier")["accent"]
		var head := get_viewport().get_canvas_transform() * plug.face_pos()
		var e := UiKit.ease_out_back(_show)
		var w := 330.0
		var h := 108.0
		var r := Rect2(Vector2(clampf(head.x + 70.0, 16.0, 720.0 - w - 16.0), head.y + 120.0), Vector2(w, h))
		var s := 1.0 + 0.06 * _pop
		draw_set_transform(r.get_center() * (1.0 - s * e), 0.0, Vector2(s * e, s * e))
		# leader: from the callout's upper left corner to the shield face
		var from := Vector2(r.position.x + 30.0, r.position.y)
		var tip := head + Vector2(10, 14)
		draw_line(from, tip, Color(0, 0, 0, 0.5), 6.0, true)
		draw_line(from, tip, acc, 3.0, true)
		draw_circle(tip, 6.0, acc)
		UiKit.panel(self, r, Color(0.09, 0.05, 0.04, 0.94), 22, acc, 3, 8)
		var ic := r.position + Vector2(52, h * 0.5)
		draw_circle(ic, 36, Color(acc, 0.22))
		EvoGlyphs.draw(self, "shield", ic, 52, acc)
		UiKit.text(self, r.position + Vector2(98, 44), "SHIELD HEAD", 30, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		var sub := "Jaws flip the raider!" if _snapped else ("Blocked %d hit%s" % [_hits, "" if _hits == 1 else "s"])
		UiKit.text(self, r.position + Vector2(98, 82), sub, 24, acc.lightened(0.25), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		draw_set_transform(Vector2.ZERO)
		# impact words, drawn here in screen space so they stay crisp at any zoom
		var xf := get_viewport().get_canvas_transform()
		for f in plug._fx:
			if f["kind"] != "word":
				continue
			var k: float = f["t"] / f["life"]
			var a := clampf((1.0 - k) * 3.0, 0.0, 1.0)
			var sc := 1.0 + 0.5 * maxf(0.0, 1.0 - k * 6.0)
			var sp: Vector2 = xf * (f["p"] as Vector2) + Vector2(0, -k * 50.0)
			var tw := UiKit.text_width(f["s"], 44, true)
			draw_set_transform(sp, -0.1, Vector2(sc, sc))
			UiKit.text(self, Vector2(-tw * 0.5, 0), f["s"], 44, Color(1, 0.93, 0.6, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 8)
			draw_set_transform(Vector2.ZERO)
