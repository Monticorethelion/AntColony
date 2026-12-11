class_name EvoGlyphs
## Small procedural icons for trait nodes. draw(ci, glyph, centre, size, colour) fits a size x size box.

static func draw(ci: CanvasItem, glyph: String, c: Vector2, s: float, col: Color) -> void:
	var r := s * 0.5
	var lw := maxf(2.0, s * 0.09)
	match glyph:
		"shield":
			# flat armoured face plate
			var pts := PackedVector2Array([c + Vector2(-r * 0.7, -r * 0.6), c + Vector2(r * 0.7, -r * 0.6), c + Vector2(r * 0.6, r * 0.2), c + Vector2(0, r * 0.8), c + Vector2(-r * 0.6, r * 0.2)])
			ci.draw_colored_polygon(pts, col)
			ci.draw_line(c + Vector2(0, -r * 0.45), c + Vector2(0, r * 0.55), Color(0, 0, 0, 0.35), lw * 0.7)
		"jaws":
			for sx in [-1.0, 1.0]:
				var pts := PackedVector2Array()
				for i in 9:
					var a: float = PI * 0.5 + sx * (PI * 0.5 - i * PI / 10.0)
					pts.append(c + Vector2(cos(a) * r * 0.75 * sx * -1.0, -sin(a) * r * 0.75) + Vector2(sx * r * 0.1, r * 0.25))
				ci.draw_polyline(pts, col, lw * 1.3, true)
				for k in 3:
					var p := c + Vector2(sx * r * (0.62 - k * 0.18), -r * (0.1 + k * 0.18))
					ci.draw_circle(p, lw * 0.6, col)
		"pick":
			ci.draw_line(c + Vector2(-r * 0.6, r * 0.65), c + Vector2(r * 0.25, -r * 0.2), col, lw * 1.3, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.15, -r * 0.7), c + Vector2(r * 0.75, r * 0.2), c + Vector2(r * 0.55, -r * 0.55)]), col)
		"sense":
			ci.draw_circle(c + Vector2(-r * 0.45, r * 0.2), r * 0.2, col)
			for k in 3:
				ci.draw_arc(c + Vector2(-r * 0.45, r * 0.2), r * (0.45 + k * 0.3), -1.0, 0.4, 8, Color(col, 1.0 - k * 0.25), lw, true)
		"crop":
			var drop := PackedVector2Array()
			for i in 20:
				var a := TAU * i / 20.0
				var k := 1.0 - 0.4 * maxf(0.0, -sin(a))
				drop.append(c + Vector2(cos(a) * r * 0.62 * k, sin(a) * r * 0.62 + r * 0.12))
			ci.draw_colored_polygon(drop, col)
			ci.draw_line(c + Vector2(-r * 0.4, r * 0.15), c + Vector2(r * 0.4, r * 0.15), Color(0, 0, 0, 0.3), lw * 0.7)
			ci.draw_line(c + Vector2(-r * 0.3, r * 0.45), c + Vector2(r * 0.3, r * 0.45), Color(0, 0, 0, 0.3), lw * 0.7)
		"stride":
			for k in 3:
				var hip := c + Vector2(-r * 0.3 + k * r * 0.3, -r * 0.35)
				var knee := hip + Vector2(r * 0.25, -r * 0.25)
				var foot := hip + Vector2(r * 0.45 - k * r * 0.1, r * 0.95)
				ci.draw_polyline(PackedVector2Array([hip, knee, foot]), col, lw, true)
			ci.draw_line(c + Vector2(-r * 0.5, -r * 0.35), c + Vector2(r * 0.4, -r * 0.35), col, lw * 1.4, true)
		"bubble":
			ci.draw_arc(c + Vector2(-r * 0.12, r * 0.1), r * 0.55, 0, TAU, 24, col, lw, true)
			ci.draw_arc(c + Vector2(r * 0.5, -r * 0.45), r * 0.22, 0, TAU, 16, col, lw * 0.8, true)
			ci.draw_circle(c + Vector2(-r * 0.32, -r * 0.12), r * 0.12, col)
		"paddle":
			ci.draw_line(c + Vector2(-r * 0.7, -r * 0.6), c + Vector2(r * 0.2, r * 0.3), col, lw, true)
			ci.draw_colored_polygon(AntArt.ellipse_pts(c + Vector2(r * 0.35, r * 0.45), r * 0.42, r * 0.2, PI * 0.25, 14), col)
			for k in 4:
				var p := c + Vector2(-r * 0.5 + k * r * 0.22, -r * 0.4 + k * r * 0.22)
				ci.draw_line(p, p + Vector2(r * 0.22, -r * 0.22), Color(col, 0.7), lw * 0.6, true)
		"scent":
			# alarm musk: a gland drop with waves spreading out
			ci.draw_circle(c + Vector2(-r * 0.4, r * 0.3), r * 0.22, col)
			for k in 3:
				var y := -r * 0.35 + k * r * 0.32
				var pts := PackedVector2Array()
				for i in 7:
					var u := i / 6.0
					pts.append(c + Vector2(lerpf(-r * 0.1, r * 0.75, u), y + sin(u * TAU) * r * 0.1))
				ci.draw_polyline(pts, Color(col, 1.0 - k * 0.2), lw, true)
		"rock":
			# a cracked boulder
			var pts := PackedVector2Array([c + Vector2(-r * 0.7, r * 0.5), c + Vector2(-r * 0.55, -r * 0.2), c + Vector2(-r * 0.1, -r * 0.6),
				c + Vector2(r * 0.5, -r * 0.4), c + Vector2(r * 0.7, r * 0.5)])
			ci.draw_colored_polygon(pts, col)
			ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.05, -r * 0.55), c + Vector2(r * 0.1, -r * 0.1), c + Vector2(-r * 0.1, r * 0.15), c + Vector2(r * 0.05, r * 0.5)]), Color(0, 0, 0, 0.55), lw, true)
		"honeypot":
			# a swollen round barrel belly
			ci.draw_circle(c + Vector2(0, r * 0.12), r * 0.62, col)
			for k in 3:
				ci.draw_arc(c + Vector2(0, r * 0.12), r * (0.25 + k * 0.17), PI * 0.15, PI * 0.85, 10, Color(0, 0, 0, 0.3), lw * 0.6, true)
			ci.draw_circle(c + Vector2(-r * 0.22, -r * 0.15), r * 0.12, Color(1, 1, 1, 0.45))
		"lung":
			# a big air bubble with a diving arrow
			ci.draw_arc(c + Vector2(-r * 0.15, -r * 0.1), r * 0.48, 0, TAU, 24, col, lw, true)
			ci.draw_circle(c + Vector2(-r * 0.32, -r * 0.3), r * 0.1, col)
			ci.draw_line(c + Vector2(r * 0.45, -r * 0.2), c + Vector2(r * 0.45, r * 0.7), col, lw, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.25, r * 0.45), c + Vector2(r * 0.65, r * 0.45), c + Vector2(r * 0.45, r * 0.8)]), col)
		_:
			ci.draw_circle(c, r * 0.4, col)
