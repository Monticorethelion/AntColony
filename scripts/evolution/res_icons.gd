class_name ResIcons
## Procedural resource icons (no image assets). draw(ci, id, centre, size) fits the icon in a size x size box.

const NAME := {"sugar": "Sugar", "fungus": "Fungus", "amber": "Amber", "iron": "Iron", "fiber": "Root fiber",
	"clay": "Clay", "dirt": "Dirt", "stone": "Stone"}
const COLOR := {"sugar": Color("f4efdc"), "fungus": Color("b9c46a"), "amber": Color("f0a024"), "iron": Color("b0644a"),
	"fiber": Color("c8a46a"), "clay": Color("c27a52"), "dirt": Color("8a6440"), "stone": Color("9a969a")}

static func label(id: String) -> String:
	return NAME.get(id, id.capitalize())

static func color(id: String) -> Color:
	return COLOR.get(id, Color.WHITE)

static func draw(ci: CanvasItem, id: String, c: Vector2, size: float, alpha := 1.0) -> void:
	var r := size * 0.5
	var ol := Color(0.07, 0.04, 0.03, 0.9 * alpha)
	match id:
		"sugar":
			# faceted crystal cluster
			var big := PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.55, -r * 0.2), c + Vector2(r * 0.35, r * 0.75), c + Vector2(-r * 0.35, r * 0.75), c + Vector2(-r * 0.55, -r * 0.2)])
			_poly(ci, big, Color(0.96, 0.94, 0.86, alpha), ol, r * 0.1)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.95), c + Vector2(r * 0.55, -r * 0.2), c + Vector2(0, r * 0.05)]), Color(1, 1, 1, alpha))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.05), c + Vector2(r * 0.35, r * 0.75), c + Vector2(-r * 0.35, r * 0.75)]), Color(0.82, 0.8, 0.72, alpha))
			var sm := PackedVector2Array([c + Vector2(r * 0.6, r * 0.1), c + Vector2(r * 0.95, r * 0.45), c + Vector2(r * 0.75, r * 0.85), c + Vector2(r * 0.42, r * 0.6)])
			_poly(ci, sm, Color(0.9, 0.88, 0.8, alpha), ol, r * 0.08)
		"fungus":
			ci.draw_rect(Rect2(c + Vector2(-r * 0.18, -r * 0.05), Vector2(r * 0.36, r * 0.85)), Color(0.93, 0.9, 0.78, alpha))
			var cap := PackedVector2Array()
			for i in 13:
				var a := PI + PI * i / 12.0
				cap.append(c + Vector2(cos(a) * r * 0.9, sin(a) * r * 0.75 + r * 0.05))
			_poly(ci, cap, Color(0.72, 0.78, 0.36, alpha), ol, r * 0.1)
			for p in [Vector2(-0.4, -0.3), Vector2(0.1, -0.5), Vector2(0.45, -0.15)]:
				ci.draw_circle(c + p * r, r * 0.11, Color(1, 1, 0.85, 0.9 * alpha))
		"amber":
			var drop := PackedVector2Array()
			for i in 20:
				var a := TAU * i / 20.0
				var k := 1.0 - 0.35 * maxf(0.0, -sin(a))
				drop.append(c + Vector2(cos(a) * r * 0.7 * k, sin(a) * r * 0.85 + r * 0.05))
			_poly(ci, drop, Color(0.94, 0.6, 0.12, alpha), ol, r * 0.1)
			ci.draw_circle(c + Vector2(-r * 0.25, -r * 0.25), r * 0.17, Color(1, 0.95, 0.7, 0.85 * alpha))
			ci.draw_circle(c + Vector2(r * 0.15, r * 0.25), r * 0.13, Color(0.5, 0.25, 0.05, 0.6 * alpha))
		"iron":
			var nug := PackedVector2Array([c + Vector2(-r * 0.8, r * 0.1), c + Vector2(-r * 0.35, -r * 0.7), c + Vector2(r * 0.45, -r * 0.6), c + Vector2(r * 0.85, r * 0.15), c + Vector2(r * 0.3, r * 0.75), c + Vector2(-r * 0.5, r * 0.6)])
			_poly(ci, nug, Color(0.42, 0.4, 0.42, alpha), ol, r * 0.1)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.35, -r * 0.7), c + Vector2(r * 0.45, -r * 0.6), c + Vector2(r * 0.05, -r * 0.1)]), Color(0.7, 0.7, 0.74, alpha))
			for p in [Vector2(-0.35, 0.2), Vector2(0.3, 0.25), Vector2(0.0, -0.3)]:
				ci.draw_circle(c + p * r, r * 0.13, Color(0.78, 0.33, 0.2, alpha))
		"fiber":
			for k in 3:
				var pts := PackedVector2Array()
				for i in 9:
					var u := i / 8.0
					pts.append(c + Vector2((u - 0.5) * r * 1.7, sin(u * 6.0 + k * 2.1) * r * 0.22 + (k - 1) * r * 0.28))
				ci.draw_polyline(pts, Color(0.8, 0.64, 0.4, alpha), r * 0.2, true)
		"clay":
			_poly(ci, AntArt.ellipse_pts(c + Vector2(0, r * 0.1), r * 0.85, r * 0.6, 0.0, 16, 2.6), Color(0.76, 0.47, 0.32, alpha), ol, r * 0.1)
			ci.draw_arc(c + Vector2(0, r * 0.1), r * 0.45, PI * 1.1, PI * 1.6, 6, Color(1, 0.8, 0.65, 0.6 * alpha), r * 0.1, true)
		"stone":
			_poly(ci, PackedVector2Array([c + Vector2(-r * 0.8, r * 0.5), c + Vector2(-r * 0.4, -r * 0.6), c + Vector2(r * 0.5, -r * 0.5), c + Vector2(r * 0.85, r * 0.5)]), Color(0.6, 0.58, 0.6, alpha), ol, r * 0.1)
		_:
			_poly(ci, AntArt.ellipse_pts(c + Vector2(0, r * 0.25), r * 0.85, r * 0.5, 0.0, 14), Color(0.54, 0.4, 0.25, alpha), ol, r * 0.1)

static func _poly(ci: CanvasItem, pts: PackedVector2Array, fill: Color, ol: Color, w: float) -> void:
	ci.draw_colored_polygon(pts, fill)
	var cl := pts.duplicate()
	cl.append(pts[0])
	ci.draw_polyline(cl, ol, maxf(1.0, w), true)
