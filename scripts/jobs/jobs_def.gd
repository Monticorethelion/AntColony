class_name JobsDef
## Shared constants for the jobs piece: job ids, colours, names, and procedural icons
## used by both the world overlay and the bottom job bar.

const DIG := "dig"
const HAUL := "haul"
const BUILD := "build"
const GUARD := "guard"
const IDLE := "idle"
const ALL_JOBS: Array[String] = [DIG, HAUL, BUILD, GUARD, IDLE]
static var ORDER := ALL_JOBS   ## the cards on the bar now (JobReveal holds some back from a new player)

const COLOR := {
	DIG: Color("f2a33a"),
	HAUL: Color("4fc6e0"),
	BUILD: Color("86d46b"),
	GUARD: Color("ec5f5f"),
	IDLE: Color("b3aca3"),
}
const NAME := {DIG: "Dig", HAUL: "Haul", BUILD: "Build", GUARD: "Guard", IDLE: "Idle"}

## Designation tools (bottom tool row). "look" = pan the camera with one finger.
const TOOL_LOOK := "look"
const TOOL_DIG := "dig"
const TOOL_BUILD := "build"
const TOOL_FLAG := "flag"
const TOOL_CANCEL := "cancel"
const ALL_TOOLS: Array[String] = [TOOL_LOOK, TOOL_DIG, TOOL_BUILD, TOOL_FLAG, TOOL_CANCEL]
static var TOOLS := ALL_TOOLS   ## the tools on the bar now (JobReveal)
const TOOL_NAME := {TOOL_LOOK: "Look", TOOL_DIG: "Mark", TOOL_BUILD: "Wall", TOOL_FLAG: "Rally", TOOL_CANCEL: "Clear"}
const TOOL_COLOR := {
	TOOL_LOOK: Color("d9d2c5"), TOOL_DIG: Color("f2a33a"), TOOL_BUILD: Color("86d46b"),
	TOOL_FLAG: Color("ec5f5f"), TOOL_CANCEL: Color("c9b8b0"),
}

## Resource swatch colours for pickups / HUD.
const RES_COLOR := {
	"dirt": Color("9a6b40"), "clay": Color("c27a4e"), "stone": Color("9a958f"), "fiber": Color("b89a5a"),
	"sugar": Color("f4efd8"), "iron": Color("c0644a"), "amber": Color("f0a830"), "fungus": Color("9db86a"),
}
const BUILD_MATERIALS: Array[String] = ["dirt", "clay"]

static func res_color(id: String) -> Color:
	return RES_COLOR.get(id, Color.WHITE)

## Draw an icon for a job or tool id centred at c, fitting in a box of size s.
static func draw_icon(ci: CanvasItem, id: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(2.0, s * 0.11)
	match id:
		"dig":   # shovel: handle + blade
			var a := c + Vector2(-0.38, -0.38) * s
			var b := c + Vector2(0.12, 0.12) * s
			ci.draw_line(a, b, col, w)
			ci.draw_line(a + Vector2(-0.1, 0.1) * s, a + Vector2(0.1, -0.1) * s, col, w)
			var d := (b - a).normalized()
			var n := Vector2(-d.y, d.x)
			var tip := b + d * s * 0.38
			ci.draw_colored_polygon(PackedVector2Array([b + n * s * 0.17, b - n * s * 0.17,
				tip - n * s * 0.08, tip + d * s * 0.06, tip + n * s * 0.08]), col)
		"haul":  # sack with a tie
			ci.draw_circle(c + Vector2(0, 0.1) * s, s * 0.32, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.14, -0.2) * s, c + Vector2(0.14, -0.2) * s,
				c + Vector2(0.2, -0.4) * s, c + Vector2(-0.2, -0.4) * s]), col)
			ci.draw_line(c + Vector2(-0.16, -0.22) * s, c + Vector2(0.16, -0.22) * s, Color(0, 0, 0, 0.45), w * 0.8)
		"build", "wall":  # bricks
			var bw := s * 0.36
			var bh := s * 0.2
			var g := s * 0.05
			for row in 3:
				var off := 0.0 if row % 2 == 0 else -bw * 0.5
				var y := c.y - s * 0.36 + row * (bh + g)
				for k in 3:
					var x := c.x - s * 0.42 + off + k * (bw + g)
					var r := Rect2(x, y, bw, bh).intersection(Rect2(c - Vector2(0.42, 0.42) * s, Vector2(0.84, 0.84) * s))
					if r.size.x > 1:
						ci.draw_rect(r, col)
		"guard":  # shield
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.34, -0.36) * s, c + Vector2(0.34, -0.36) * s,
				c + Vector2(0.3, 0.06) * s, c + Vector2(0, 0.42) * s, c + Vector2(-0.3, 0.06) * s]), col)
			ci.draw_line(c + Vector2(0, -0.26) * s, c + Vector2(0, 0.26) * s, Color(0, 0, 0, 0.35), w)
		"idle":  # z z
			_z(ci, c + Vector2(-0.14, 0.1) * s, s * 0.42, col, w)
			_z(ci, c + Vector2(0.22, -0.22) * s, s * 0.26, col, w * 0.8)
		"look":  # four-way move arrows
			var r2 := s * 0.4
			for d2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var tip2: Vector2 = c + d2 * r2
				var nn := Vector2(-d2.y, d2.x)
				ci.draw_line(c, tip2 - d2 * s * 0.08, col, w)
				ci.draw_colored_polygon(PackedVector2Array([tip2, tip2 - d2 * s * 0.18 + nn * s * 0.13,
					tip2 - d2 * s * 0.18 - nn * s * 0.13]), col)
		"flag":
			var base := c + Vector2(-0.22, 0.42) * s
			ci.draw_line(base, base + Vector2(0, -0.84) * s, col, w)
			ci.draw_colored_polygon(PackedVector2Array([base + Vector2(0, -0.84) * s, base + Vector2(0.5, -0.66) * s,
				base + Vector2(0, -0.46) * s]), col)
			ci.draw_line(base + Vector2(-0.14, 0) * s, base + Vector2(0.14, 0) * s, col, w)
		"mark", "wall_mark":  # a map tile as the tool leaves it: hatched (dig) or dashed with a brick (wall)
			var h := s * 0.36
			var r3 := Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0)
			if id == "mark":
				ci.draw_rect(r3, col, false, w * 0.8)
				ci.draw_line(r3.position + Vector2(0, r3.size.y), r3.position + Vector2(r3.size.x, 0), col, w * 0.7)
				ci.draw_line(r3.position + Vector2(0, h), r3.position + Vector2(h, 0), col, w * 0.7)
				ci.draw_line(r3.position + Vector2(h, r3.size.y), r3.position + Vector2(r3.size.x, h), col, w * 0.7)
				# a finger-tap dot at the corner: "paint this"
				ci.draw_circle(r3.end + Vector2(-1, -1) * s * 0.02, s * 0.1, col)
			else:
				for k in 4:
					var a0: Vector2 = [r3.position, Vector2(r3.end.x, r3.position.y), r3.end, Vector2(r3.position.x, r3.end.y)][k]
					var a1: Vector2 = [Vector2(r3.end.x, r3.position.y), r3.end, Vector2(r3.position.x, r3.end.y), r3.position][k]
					ci.draw_dashed_line(a0, a1, col, w * 0.7, s * 0.12)
				ci.draw_rect(Rect2(c - Vector2(h * 0.6, h * 0.35), Vector2(h * 1.2, h * 0.7)), col)
		"cancel":  # eraser-ish crossed circle
			ci.draw_arc(c, s * 0.36, 0, TAU, 28, col, w)
			ci.draw_line(c + Vector2(-0.22, -0.22) * s, c + Vector2(0.22, 0.22) * s, col, w)
			ci.draw_line(c + Vector2(0.22, -0.22) * s, c + Vector2(-0.22, 0.22) * s, col, w)

static func _z(ci: CanvasItem, c: Vector2, s: float, col: Color, w: float) -> void:
	var h := s * 0.5
	ci.draw_polyline(PackedVector2Array([c + Vector2(-h, -h), c + Vector2(h, -h), c + Vector2(-h, h), c + Vector2(h, h)]), col, w)

## Rounded rectangle helper (filled), used by HUD and bubbles.
static func draw_round_rect(ci: CanvasItem, r: Rect2, rad: float, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(rad))
	sb.anti_aliasing = true
	ci.draw_style_box(sb, r)

static func draw_round_frame(ci: CanvasItem, r: Rect2, rad: float, fill: Color, border: Color, bw: int) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(int(rad))
	sb.anti_aliasing = true
	ci.draw_style_box(sb, r)
