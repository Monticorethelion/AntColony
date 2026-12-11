class_name EvoIntruder
extends Node2D
## A raider ant from a rival colony (demo actor). It walks a ground path toward the nest mouth and
## stops at the last point; if a soldier strikes it (knock()), it is flung back with sparks, rights
## itself and flees the way it came. Without a guard it would slip into the nest (entered signal).

signal arrived
signal gone

const ART := {"head": 0.34, "jaw": 0.3, "jaw_curve": 0.6, "thorax": 0.62, "gaster": 0.5, "legs": 0.7, "bulk": 1.0, "stance": 0.6}
const BODY := Color("2a2126")
const ACCENT := Color("e3c24a")
const SCALE := 5.6

var path: Array[Vector2] = []   ## ground points (feet), first = spawn
var speed := 46.0
var state := "walk"             ## walk, wait, struck, flee
var _i := 0
var _t := 0.0
var _gait := 0.0
var _face := -1.0               ## -1 facing left
var _tilt := 0.0
var _vel := Vector2.ZERO
var _spin := 0.0
var _rot := 0.0
var _ground_y := 0.0
var _fx: Array[Dictionary] = []
var _flash := 0.0
var _flash_p := Vector2.ZERO

func _ready() -> void:
	if not path.is_empty():
		position = path[0]
	z_index = 4

func knock(dir: Vector2) -> void:
	if state == "struck" or state == "flee":
		return
	state = "struck"
	_vel = dir * 80.0 + Vector2(0, -95)
	_flash = 1.0
	_spin = 9.0 * signf(dir.x)
	_ground_y = path[mini(1, path.size() - 1)].y if path.size() > 1 else position.y
	_flash_p = global_position + Vector2(-11 * _face, -6)
	for k in 16:
		var a := randf() * TAU
		_fx.append({"p": _flash_p, "v": Vector2.from_angle(a) * randf_range(30, 80), "life": randf_range(0.25, 0.5),
			"c": Color(1, 0.85, 0.4) if k % 2 == 0 else Color(1, 1, 0.9)})

func _process(dt: float) -> void:
	_t += dt
	_flash = maxf(0.0, _flash - dt * 4.0)
	match state:
		"walk":
			if _i + 1 < path.size():
				var to := path[_i + 1] - position
				var step := speed * dt
				_face = -1.0 if to.x < 0.0 else 1.0
				_tilt = lerpf(_tilt, atan2(to.y, absf(to.x)) * _face if to.length() > 0.5 else 0.0, 1.0 - exp(-dt * 8.0))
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
			_tilt = lerpf(_tilt, -0.25 * _face * -1.0, 1.0 - exp(-dt * 6.0))   # rears up, jaws open
		"struck":
			_vel.y += 260.0 * dt
			position += _vel * dt
			_rot += _spin * dt
			if position.y >= _ground_y and _vel.y > 0.0:
				position.y = _ground_y
				state = "flee"
				_rot = 0.0
				_tilt = 0.0
				_face = 1.0
		"flee":
			position.x += speed * 1.3 * dt
			_gait += speed * 1.3 * dt * 0.9
			modulate.a = clampf(modulate.a - dt * 0.15, 0.0, 1.0)
			if position.x > path[0].x + 40.0:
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

func _draw() -> void:
	var flip := _face < 0.0
	var span := AntArt.span_x(ART)
	var cx := -(span.x + span.y) * 0.5 * SCALE * (-1.0 if flip else 1.0)
	draw_set_transform(Vector2(0, -4), _tilt + _rot)
	var walk := _gait if state == "walk" or state == "flee" else -1.0
	var t := _t * (4.0 if state == "wait" else 1.0)
	AntArt.draw_profile(self, Vector2(cx, 4) + Vector2(0, 0.6), SCALE * 1.13, ART, Color(0.9, 0.85, 0.5, 0.35), Color(0.9, 0.85, 0.5, 0.35), "soldier", t, 1.0, Color.BLACK, walk, flip)
	draw_set_transform(Vector2(0, -4), _tilt + _rot)
	AntArt.draw_profile(self, Vector2(cx, 4), SCALE, ART, BODY, ACCENT, "worker", t, 1.0, Color.BLACK, walk, flip)
	draw_set_transform(Vector2(0, -4), _tilt + _rot)
	draw_set_transform(Vector2.ZERO)
	# impact star at the point of contact (stays where the hit happened while the raider flies off)
	if _flash > 0.0:
		var c := to_local(_flash_p)
		var r := 4.0 + (1.0 - _flash) * 10.0
		for k in 8:
			var a := k * TAU / 8.0 + 0.3
			var len := r * (1.6 if k % 2 == 0 else 0.9)
			draw_line(c, c + Vector2.from_angle(a) * len, Color(1, 0.95, 0.6, _flash), 1.6, true)
		draw_circle(c, 3.5 * _flash + 1.0, Color(1, 1, 0.9, _flash))
		draw_arc(c, r * 1.3, 0, TAU, 24, Color(1, 0.6, 0.3, _flash), 1.2, true)
	for f in _fx:
		var a: float = clampf(f["life"] * 3.0, 0.0, 1.0)
		var p: Vector2 = to_local(f["p"])
		draw_line(p, p - (f["v"] as Vector2) * 0.04, Color(f["c"], a), 1.2, true)
