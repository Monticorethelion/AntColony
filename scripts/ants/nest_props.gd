class_name NestProps
extends Node2D
## Colony furniture the ambient ants interact with: surface food sources, food-store piles,
## the spoil heap and the brood. Pure visuals + counters, drawn procedurally.

var food_sources := {}   ## Vector2i -> {"kind": String, "amount": int, "max": int}
var store := {}          ## Vector2i -> Array[String] of stored item ids (piles on chamber floors)
var spoil := {}          ## Vector2i -> int (dirt carried out by diggers)
var brood: Array[Dictionary] = []  ## {pos: Vector2, kind: 0 egg / 1 larva / 2 pupa, ph: float}
var queen_pos := Vector2(-1000, -1000)   ## where the queen rests (glow + court centre)
var queen_eggs: Array[Vector2] = []      ## freshly laid eggs piled behind her, fetched by nurses
var court_glow := true
## Obstacles ants walk BEHIND (drawn on the back layer while inside): e.g. the brood pile. The queen's
## body is added by AntColony every frame.
var reserved: Array[Rect2] = []
var _glow_tex: GradientTexture2D
var glow_layer: CanvasItem         ## where the court glow is drawn (set by AntColony)
var _frame := 0
var _t := 0.0

func add_food_source(c: Vector2i, kind: String, amount: int) -> void:
	if food_sources.has(c):
		food_sources[c].amount += amount
		food_sources[c].max = maxi(food_sources[c].max, food_sources[c].amount)
	else:
		food_sources[c] = {"kind": kind, "amount": amount, "max": amount}
	queue_redraw()

var feeds: Array[Dictionary] = []   ## trophallaxis droplets {pos, t, life}

## A droplet passed mouth to mouth at `p` for `dur` seconds.
func add_feed(p: Vector2, dur: float) -> void:
	feeds.append({"pos": p, "t": 0.0, "life": dur})

## Take one item from a food source; returns its kind or "" if empty / gone.
func take_food(c: Vector2i) -> String:
	if not food_sources.has(c):
		return ""
	var f: Dictionary = food_sources[c]
	f.amount -= 1
	var k: String = f.kind
	if f.amount <= 0:
		food_sources.erase(c)
	queue_redraw()
	return k

func add_store(c: Vector2i, id: String) -> void:
	if not store.has(c):
		store[c] = []
	var a: Array = store[c]
	if a.size() < 14:
		a.append(id)
	queue_redraw()

func add_spoil(c: Vector2i) -> void:
	spoil[c] = mini(spoil.get(c, 0) + 1, 40)
	queue_redraw()

func add_brood(pos: Vector2, kind: int) -> void:
	brood.append({"pos": pos, "kind": kind, "ph": randf() * TAU})
	# a full nursery matures: the oldest brood moves on a stage, hatched pupae leave the pile
	if brood.size() > 54:
		var b: Dictionary = brood[0]
		brood.remove_at(0)
		if int(b.kind) < 2:
			b.kind = int(b.kind) + 1
			brood.append(b)
	queue_redraw()

## The queen lays an egg at `p` (on the floor behind her gaster). Piles up to 8.
func lay_egg(p: Vector2, qpos: Vector2) -> void:
	queen_pos = qpos
	if queen_eggs.size() < EGG_HEAP.size():
		# a loose, rounded clutch: eggs settle into the hollows of the heap, each a little askew
		var o: Vector2 = EGG_HEAP[queen_eggs.size()]
		queen_eggs.append(p + o + Vector2(randf_range(-0.4, 0.4), randf_range(-0.25, 0.2)))
	queue_redraw()

const EGG_HEAP := [Vector2(-0.4, 0.2), Vector2(2.7, 0.4), Vector2(-3.3, 0.5), Vector2(1.2, -1.9),
	Vector2(-1.9, -1.7), Vector2(5.5, 0.6), Vector2(-0.2, -3.6), Vector2(3.9, -1.5)]

func take_queen_egg() -> bool:
	if queen_eggs.is_empty():
		return false
	queen_eggs.pop_back()
	queue_redraw()
	return true

func _process(dt: float) -> void:
	_t += dt
	_frame += 1
	for i in range(feeds.size() - 1, -1, -1):
		feeds[i].t += dt
		if feeds[i].t > feeds[i].life:
			feeds.remove_at(i)
	if not feeds.is_empty():
		queue_redraw()
	elif _frame % 4 == 0 and (not brood.is_empty() or queen_pos.x > -999.0):
		queue_redraw()   # larvae squirm
		if glow_layer != null:
			glow_layer.queue_redraw()

static func _h(c: Vector2i, i: int) -> float:
	return fposmod(sin(float(c.x * 127 + c.y * 311 + i * 74)) * 43758.5453, 1.0)

## The royal chamber's warm light, drawn on `ci` (AntColony's glow layer, which sits BEHIND every
## ant, so ants further back are lit by it rather than washed out under it).
func draw_glow(ci: CanvasItem) -> void:
	if court_glow and queen_pos.x > -999.0:
		# warm light in the royal chamber: the colony's heart reads at any zoom
		if _glow_tex == null:
			_glow_tex = GradientTexture2D.new()
			_glow_tex.fill = GradientTexture2D.FILL_RADIAL
			_glow_tex.fill_from = Vector2(0.5, 0.5)
			_glow_tex.fill_to = Vector2(1.0, 0.5)
			var g := Gradient.new()
			g.set_color(0, Color(1.0, 0.78, 0.42, 0.42))
			g.set_color(1, Color(1.0, 0.6, 0.25, 0.0))
			g.add_point(0.45, Color(1.0, 0.7, 0.35, 0.16))
			_glow_tex.gradient = g
			_glow_tex.width = 128
			_glow_tex.height = 128
		var pul := 1.0 + 0.04 * sin(_t * 1.3)
		var sz := Vector2(150.0, 92.0) * pul
		ci.draw_texture_rect(_glow_tex, Rect2(queen_pos - sz * 0.5 + Vector2(0, -6), sz), false)

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for i in queen_eggs.size():
		var e: Vector2 = queen_eggs[i]
		var k := 0.85 + 0.25 * _h(Vector2i(i, 3), 1)
		draw_set_transform(e, -0.9 + 1.8 * _h(Vector2i(i, 7), 2), Vector2(0.8, 1.15) * k)
		draw_circle(Vector2.ZERO, 2.0, Color("d9cfb4"))
		draw_circle(Vector2(-0.2, -0.2), 1.6, Color("fbf7ec"))
		draw_circle(Vector2(-0.6, -0.7), 0.55, Color(1, 1, 1))
		draw_set_transform(Vector2.ZERO)
	for c: Vector2i in food_sources:
		var f: Dictionary = food_sources[c]
		var frac := clampf(f.amount / maxf(f.max, 1.0), 0.0, 1.0)
		# bigger sources make bigger mounds (a fresh drop reads as a real heap, not a few crumbs)
		var cap := clampf(f.max * 0.45, 18.0, 48.0)
		var n := clampi(int(ceil(cap * frac)), 1, 48)
		var floor_y := (c.y + 1) * ts
		var cx := (c.x + 0.5) * ts
		var col := AntCastes.carry_color(f.kind)
		var half := 3.0 + (3.0 + 0.3 * cap) * sqrt(frac)
		# soft contact shadow so the pile sits on the ground
		draw_set_transform(Vector2(cx, floor_y - 0.3), 0.0, Vector2(1.0, 0.22))
		draw_circle(Vector2.ZERO, half + 2.0, Color(0, 0, 0, 0.28))
		draw_set_transform(Vector2.ZERO)
		for i in n:
			# mound: a dome of items, back rows first, wider at the bottom
			var row := int(sqrt(float(i) * 0.8))
			var t := _h(c, i)
			var w := half * (1.0 - row * 0.22)
			var x := cx + (t - 0.5) * 2.0 * w
			var dome := sqrt(maxf(1.0 - pow((x - cx) / half, 2.0), 0.0))
			var y := floor_y - 1.6 - row * 1.9 * dome - _h(c, i + 77) * 0.8
			_item(Vector2(x, y), f.kind, col, _h(c, i + 50))
	for c: Vector2i in store:
		var a: Array = store[c]
		var floor_y := (c.y + 1) * ts
		for i in a.size():
			var row := i / 5
			var x := (c.x + 0.5) * ts + (i % 5 - 2) * 2.1 + row * 1.0 + (_h(c, i) - 0.5)
			var y := floor_y - 1.3 - row * 2.0
			_item(Vector2(x, y), a[i], AntCastes.carry_color(a[i]), _h(c, i + 9))
	for c: Vector2i in spoil:
		var n: int = spoil[c]
		var floor_y := (c.y + 1) * ts
		var w := 3.0 + sqrt(float(n)) * 2.2
		var h := 1.0 + sqrt(float(n)) * 1.0
		var pts := PackedVector2Array()
		for k in 9:
			var a := PI * k / 8.0
			pts.append(Vector2((c.x + 0.5) * ts - cos(a) * w, floor_y - sin(a) * h))
		draw_colored_polygon(pts, Color("7a5434"))
		for i in mini(n, 20):
			draw_circle(Vector2((c.x + 0.5) * ts + (_h(c, i) - 0.5) * w * 1.6, floor_y - _h(c, i + 3) * h), 0.8, Color("9a7048"))
	for b in brood:
		_brood(b)
	for fd in feeds:
		# a glistening amber droplet swelling and shrinking between the two mouths
		var u: float = fd.t / fd.life
		var r := 0.55 + 0.45 * sin(u * PI)
		var p: Vector2 = fd.pos + Vector2(0, -0.6)
		draw_circle(p, r + 0.35, Color(0.35, 0.18, 0.04, 0.8))
		draw_circle(p, r, Color(1.0, 0.72, 0.22, 0.95))
		draw_circle(p + Vector2(-0.25, -0.3) * r, r * 0.35, Color(1, 1, 0.9, 0.95))

func _item(p: Vector2, kind: String, col: Color, r: float) -> void:
	match kind:
		"sugar":
			# faceted crystal: dark rim, shaded body, bright top facet, glint
			var s := 1.5 + r * 0.8
			var a := r * 1.2 - 0.6
			var rim := PackedVector2Array()
			var body := PackedVector2Array()
			for k in 4:
				var v := Vector2.from_angle(a + k * TAU / 4.0)
				rim.append(p + v * (s + 0.55))
				body.append(p + v * s)
			draw_colored_polygon(rim, Color(0.35, 0.3, 0.22, 0.9))
			draw_colored_polygon(body, col.darkened(0.18))
			draw_colored_polygon(PackedVector2Array([body[0], body[1], p, body[3]]) if body[0].y < p.y else PackedVector2Array([body[2], body[3], p, body[1]]), col.lightened(0.25))
			draw_circle(p + Vector2(-0.4, -0.5) * s * 0.6, 0.38, Color(1, 1, 1, 0.95))
		"leaf":
			draw_set_transform(p, r * 3.0, Vector2(1.7, 0.85))
			draw_circle(Vector2.ZERO, 1.5, col.darkened(0.15))
			draw_circle(Vector2(-0.2, -0.3), 1.0, col)
			draw_set_transform(Vector2.ZERO)
		_:
			draw_circle(p, 1.4, col.darkened(0.3))
			draw_circle(p + Vector2(-0.3, -0.35), 0.9, col)

func _brood(b: Dictionary) -> void:
	var p: Vector2 = b.pos
	match int(b.kind):
		0:
			draw_set_transform(p, 0.3, Vector2(0.8, 1.15))
			draw_circle(Vector2.ZERO, 1.9, Color("e9e0c8"))
			draw_circle(Vector2(-0.2, -0.2), 1.5, Color("f8f4ea"))
			draw_circle(Vector2(-0.6, -0.7), 0.5, Color(1, 1, 1))
			draw_set_transform(Vector2.ZERO)
		1:
			var w := sin(_t * 2.3 + b.ph) * 0.35
			var pts := PackedVector2Array()
			for k in 7:
				var a := -0.4 + k * 0.62 + w
				pts.append(p + Vector2(cos(a), sin(a) * 0.9) * 2.6)
			draw_polyline(pts, Color("d8c79c"), 3.4, true)
			draw_polyline(pts, Color("f3e9cc"), 2.2, true)
			draw_circle(pts[pts.size() - 1], 1.1, Color("c9a86a"))
		_:
			draw_set_transform(p, b.ph * 0.2, Vector2(1.5, 0.85))
			draw_circle(Vector2.ZERO, 2.4, Color("c9a574"))
			draw_circle(Vector2(-0.3, -0.4), 1.8, Color("e2c79a"))
			draw_circle(Vector2(-0.8, -0.9), 0.6, Color("f4e6c8"))
			draw_set_transform(Vector2.ZERO)
