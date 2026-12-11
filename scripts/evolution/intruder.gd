class_name EvoIntruder
extends Node2D
## A raider ant from a rival colony (demo actor). It walks a ground path toward the nest mouth and
## stops at the last point (state "wait"). A director can then puppet it (state "puppet": position /
## tilt driven from outside, e.g. rams into a Shield Head plug) and finally flip_out() it: it is thrown
## up and over, lands on its back with legs flailing, rights itself and flees the way it came.

signal arrived
signal gone

const ART := {"head": 0.34, "jaw": 0.3, "jaw_curve": 0.6, "thorax": 0.62, "gaster": 0.5, "legs": 0.7, "bulk": 1.0, "stance": 0.6}
const BODY := Color("2a2126")
const ACCENT := Color("e3c24a")
const SCALE := 5.6
const PIVOT := Vector2(0, -4)   ## body centre the tilt / spin turns around

var path: Array[Vector2] = []   ## ground points (feet), first = spawn
var speed := 46.0
var state := "walk"             ## walk, wait, puppet, struck, upside, flee
var tilt := 0.0                 ## radians; + = nose down when facing left (puppet poses)
var jaw_open := -1.0            ## >= 0 overrides the idle jaw sway
var stun := 0.0                 ## little stars over its head after a hard knock
var _i := 0
var _t := 0.0
var _gait := 0.0
var _face := -1.0               ## -1 facing left
var _vel := Vector2.ZERO
var _spin := 0.0
var _rot := 0.0
var _ground_y := 0.0
var _upside_t := 0.0
var _fx: Array[Dictionary] = []
var _flash := 0.0
var _flash_p := Vector2.ZERO

func _ready() -> void:
	if not path.is_empty():
		position = path[0]
	z_index = 4

## A flash + spark burst at a world point (impact).
func spark(at: Vector2, n := 14, power := 1.0) -> void:
	_flash = 1.0
	_flash_p = at
	for k in n:
		var a := randf() * TAU
		_fx.append({"p": at, "v": Vector2.from_angle(a) * randf_range(30, 90) * power, "life": randf_range(0.25, 0.5),
			"c": Color(1, 0.85, 0.4) if k % 2 == 0 else Color(1, 1, 0.9)})

## Thrown out: tumbles through the air, lands on its back, flails, rights itself and runs.
func flip_out(dir: Vector2, power := 1.0) -> void:
	if state == "struck" or state == "upside" or state == "flee":
		return
	state = "struck"
	_vel = Vector2(dir.x * 45.0, -120.0) * power
	_spin = 11.0 * signf(dir.x if dir.x != 0.0 else 1.0)
	_ground_y = path[path.size() - 1].y if not path.is_empty() else position.y
	stun = 1.0

## Old single-hit knock (kept for callers): a flip with less height.
func knock(dir: Vector2) -> void:
	spark(global_position + Vector2(-11 * _face, -6))
	flip_out(dir, 0.75)

func _process(dt: float) -> void:
	_t += dt
	_flash = maxf(0.0, _flash - dt * 4.0)
	stun = maxf(0.0, stun - dt * 0.5)
	match state:
		"walk":
			if _i + 1 < path.size():
				var to := path[_i + 1] - position
				var step := speed * dt
				_face = -1.0 if to.x < 0.0 else 1.0
				if to.length() <= step:
					position = path[_i + 1]
					_i += 1
				else:
					position += to.normalized() * step
				_gait += step * 0.9
			else:
				state = "wait"
				arrived.emit()
		"wait":
			tilt = lerpf(tilt, -0.2, 1.0 - exp(-dt * 6.0))   # rears up, jaws working
		"struck":
			_vel.y += 380.0 * dt
			position += _vel * dt
			_rot += _spin * dt
			if position.y >= _ground_y and _vel.y > 0.0:
				# lands on its back: settle the spin to belly-up and bounce once
				position.y = _ground_y
				state = "upside"
				_upside_t = 0.0
				_rot = PI
				tilt = 0.0
				_fx_dust(global_position, 8)
		"upside":
			_upside_t += dt
			_gait += dt * 30.0   # legs flail in the air
			if _upside_t > 0.75:
				_rot = lerp_angle(_rot, 0.0, 1.0 - exp(-dt * 14.0))
				if absf(angle_difference(_rot, 0.0)) < 0.05:
					_rot = 0.0
					state = "flee"
					_face = 1.0
		"flee":
			position.x += speed * 1.5 * dt
			_gait += speed * 1.5 * dt * 0.9
			modulate.a = clampf(modulate.a - dt * 0.12, 0.0, 1.0)
			if position.x > path[0].x + 60.0:
				gone.emit()
				queue_free()
	for i in range(_fx.size() - 1, -1, -1):
		var f := _fx[i]
		f["p"] += f["v"] * dt
		f["v"] *= 1.0 - dt * 5.0
		f["life"] -= dt
		if f["life"] <= 0.0:
			_fx.remove_at(i)
	queue_redraw()

func _fx_dust(at: Vector2, n: int) -> void:
	for k in n:
		_fx.append({"p": at + Vector2(randf_range(-6, 6), 0), "v": Vector2(randf_range(-40, 40), randf_range(-35, -8)),
			"life": randf_range(0.3, 0.6), "c": Color(0.62, 0.48, 0.32)})

func _draw() -> void:
	var flip := _face < 0.0
	var span := AntArt.span_x(ART)
	var cx := -(span.x + span.y) * 0.5 * SCALE * (-1.0 if flip else 1.0)
	# tilt is "nose down" positive whatever way it faces; belly-up flips the body over its back
	var ang := (-tilt if flip else tilt) + _rot
	var lift := Vector2(0, -4.0 if state == "upside" else 0.0)
	AntArt.base_xf = Transform2D(ang, PIVOT + lift) * Transform2D(0.0, -PIVOT)
	var walk := _gait if state == "walk" or state == "flee" or state == "upside" else -1.0
	var t := _t * (4.0 if state == "wait" or state == "puppet" else 1.0)
	var art := ART
	if jaw_open >= 0.0:
		art = ART.duplicate()
		art["jaw_open"] = jaw_open
	AntArt.draw_profile(self, Vector2(cx, 4) + Vector2(0, 0.6), SCALE * 1.13, art, Color(0.9, 0.85, 0.5, 0.35), Color(0.9, 0.85, 0.5, 0.35), "soldier", t, 1.0, Color.BLACK, walk, flip)
	AntArt.draw_profile(self, Vector2(cx, 4), SCALE, art, BODY, ACCENT, "worker", t, 1.0, Color.BLACK, walk, flip)
	AntArt.base_xf = Transform2D.IDENTITY
	draw_set_transform(Vector2.ZERO)
	if stun > 0.0 and state != "struck":
		# dizzy stars circling over its head
		for k in 3:
			var a := _t * 6.0 + k * TAU / 3.0
			var p := Vector2(cos(a) * 6.0, -14.0 + sin(a) * 2.0)
			_star(p, 1.8, Color(1, 0.92, 0.5, stun))
	# impact star at the point of contact (stays where the hit happened)
	if _flash > 0.0:
		var c := to_local(_flash_p)
		var r := 4.0 + (1.0 - _flash) * 12.0
		for k in 8:
			var a := k * TAU / 8.0 + 0.3
			var len := r * (1.6 if k % 2 == 0 else 0.9)
			draw_line(c, c + Vector2.from_angle(a) * len, Color(1, 0.95, 0.6, _flash), 1.6, true)
		draw_circle(c, 3.5 * _flash + 1.0, Color(1, 1, 0.9, _flash))
		draw_arc(c, r * 1.3, 0, TAU, 24, Color(1, 0.6, 0.3, _flash), 1.2, true)
	for f in _fx:
		var a: float = clampf(f["life"] * 3.0, 0.0, 1.0)
		var p: Vector2 = to_local(f["p"])
		draw_line(p, p - (f["v"] as Vector2) * 0.04, Color(f["c"], a), 1.4, true)

func _star(p: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		pts.append(p + Vector2.from_angle(i * TAU / 10.0 - PI * 0.5) * (r if i % 2 == 0 else r * 0.45))
	draw_colored_polygon(pts, col)
