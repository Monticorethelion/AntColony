class_name CasteMarker
extends Node2D
## Child of a core Ant that makes its caste readable in the world. It hides the parent's baseline blob
## (self_modulate only affects the parent's own drawing, not children) and draws the caste's side-view
## AntArt silhouette at ant scale, walking when the ant moves, plus a floating caste badge.
## The ants piece can drop this once it draws castes itself; nothing else depends on it.

const SCALE := 4.9         ## px per ant unit -> a worker is ~13 px long (one tile is 12)

var show_badge := true
var callow := 0.0          ## 1 = freshly hatched (pale cream), fades to 0 as the cuticle darkens
## Plug pose (Shield Head): 0 = normal, 1 = standing on end in a vertical neck, face up and flush
## with the tunnel mouth like a door. plug_lift: px the body is pushed up the neck; brace: px it is
## driven back down by an impact; jaw_open >= 0 overrides the idle jaw sway (snap = wide then shut).
var plug := 0.0
var plug_lift := 8.0
var brace := 0.0
var jaw_open := -1.0
var force_walk := false    ## animate the gait while a director moves the ant directly
var _ant: Ant
var _t := 0.0
var _gait := 0.0
var _last := Vector2.ZERO

func _ready() -> void:
	_ant = get_parent() as Ant
	_ant.self_modulate = Color(1, 1, 1, 0)
	_last = _ant.position
	_t = randf() * 10.0

func _process(dt: float) -> void:
	_t += dt
	var moved := _ant.position.distance_to(_last)
	_last = _ant.position
	_gait += moved * 0.9
	queue_redraw()

func _draw() -> void:
	if _ant == null:
		return
	var id := _ant.caste
	var d := Castes.info(id)
	var h := _ant.heading
	var flip := h.x < -0.01
	var ang := h.angle() - PI if flip else h.angle()
	if absf(h.x) < 0.2:
		ang = 0.0   # climbing a shaft: keep the profile upright rather than standing on its nose
	var walking := _ant.moving or force_walk
	var art := AntArt.art_for(id)
	var off := Vector2.ZERO
	if plug > 0.0:
		flip = false
		ang = lerp_angle(ang, -PI * 0.5, plug)
		off = Vector2(0, -plug_lift * plug + brace)
		walking = walking and plug < 0.5
	if jaw_open >= 0.0:
		art = art.duplicate()
		art["jaw_open"] = jaw_open
	var span := AntArt.span_x(art)
	var sc: float = SCALE * float(d.get("size", 1.0))
	var cx := -(span.x + span.y) * 0.5 * sc * (-1.0 if flip else 1.0)
	AntArt.base_xf = Transform2D(ang, off)
	# warm rim so a dark ant reads on a dark tunnel
	var ground := Vector2(cx, 5.5)
	# rim so a dark ant reads on a dark tunnel; castes get a rim in their own accent colour
	var rim := Color(1, 0.86, 0.66, 0.32) if id == "worker" else Color(d["accent"], 0.6)
	# a callow darkens head-first: the colour is lerped, with the accent lagging a little behind
	var k := callow * callow * (3.0 - 2.0 * callow)
	var body: Color = (d["color"] as Color).lerp(BroodChamber.PALE, k)
	var acc: Color = (d["accent"] as Color).lerp(BroodChamber.PALE, minf(1.0, k * 1.3))
	rim = rim.lerp(Color(1, 0.9, 0.7, 0.3), k)
	AntArt.draw_profile(self, ground + Vector2(0, 0.6), sc * 1.14, art, body, acc, id, _t, 0.0, rim, _gait if walking else -1.0, flip)
	AntArt.draw_profile(self, ground, sc, art, body, acc, id, _t, 1.0, Color.BLACK, _gait if walking else -1.0, flip)
	AntArt.base_xf = Transform2D.IDENTITY
	draw_set_transform(Vector2.ZERO)
	if _ant.carrying != "":
		ResIcons.draw(self, _ant.carrying, Vector2(6.0 * (-1.0 if flip else 1.0), -3), 5)
	if show_badge and id != "worker" and callow < 0.2 and plug < 0.05:
		var z := maxf(0.5, get_viewport().get_canvas_transform().get_scale().x)
		var r := maxf(3.0, 11.0 / z)
		AntArt.draw_badge(self, Vector2(0, -7.0 - r + sin(_t * 3.0) * 0.6), id, r)
