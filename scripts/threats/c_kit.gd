class_name CThreatKit
## Shared helpers for the deep threats of bands 11-15 (Furnace heat, Starstone bursts, Ironfall rain,
## Lodestone drift, Heart quakes). Stateless statics.

const T := Tiles.TILE_SIZE

## Slow / weaken an ant for one threat (key); 1, 1 clears. Goes through the director's shared registry.
static func slow(a: Ant, key: String, speed_k := 1.0, dig_k := 1.0) -> void:
	ThreatDirector.slow(a, key, speed_k, dig_k)

## A child canvas item drawn ABOVE the ants (threat nodes live under them): per-ant bars, icons, pops.
static func overlay(owner: Node2D, draw: Callable) -> Node2D:
	var o := Node2D.new()
	o.name = "Over"
	o.z_index = 4
	owner.add_child(o)
	o.draw.connect(draw)
	return o

## Take an ant off the roster (burned, crushed...), clearing every threat slow on it first so the
## director never touches the freed ant.
static func lose(main: Node, a: Ant, cause: String) -> void:
	if a == null or not is_instance_valid(a):
		return
	var d := ThreatDirector.inst
	if d != null:
		d._slow.erase(a)
		d._base.erase(a)
	main.js.lose_ant(a, cause)

## Clear one threat's slow on every ant (resolved / torn down).
static func clear_key(main: Node, key: String) -> void:
	if main == null or main.js == null:
		return
	for a: Ant in main.js.ants:
		if is_instance_valid(a):
			slow(a, key)

## Cells of every placed build of `id` (ThreatDirector.placed).
static func placed_cells(id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for e: Dictionary in ThreatDirector.placed(id):
		out.append(e.cell)
	return out

## Can a build stand here: an open tunnel cell with solid floor under it (or a wall beside it), inside
## rows [r.x, r.y] (r = ZERO: anywhere), and not on top of another build. "" = ok, else the reason.
static func build_spot(w: WorldData, c: Vector2i, r := Vector2i.ZERO) -> String:
	if not w.in_bounds(c) or not w.is_open(c):
		return "Build it in a tunnel"
	if r != Vector2i.ZERO and (c.y < r.x or c.y > r.y):
		return "Only needed down in this band"
	var all: Array = ThreatDirector.inst.placed_list if ThreatDirector.inst != null else []
	for e: Dictionary in all:
		if (e.cell as Vector2i) == c:
			return "Something stands there already"
	return ""

## The colony's ants (main.js.ants), filtered to rows [r.x, r.y] when r.y > r.x.
static func ants(main: Node, r := Vector2i.ZERO) -> Array[Ant]:
	var out: Array[Ant] = []
	if main == null or main.js == null:
		return out
	for a: Ant in main.js.ants:
		if not is_instance_valid(a):
			continue
		if r.y > r.x and (a.cell.y < r.x or a.cell.y > r.y):
			continue
		out.append(a)
	return out

## Rows [first, last] of deep band `tier` (11..15) including its gate rows.
static func band_rows(tier: int) -> Vector2i:
	var b := SliceDeepBands.by_tier(tier)
	if b.is_empty():
		return Vector2i.ZERO
	var i := SliceDeepBands.BANDS.find(b)
	return Vector2i(int(b["gate"]), SliceDeepBands.last_row(i))

## The live dig front (main._front), or the deepest-dug guess.
static func front(main: Node) -> Vector2i:
	var f: Vector2i = main._front if main != null else Vector2i(-1, -1)
	return f

## Rising text over the world (jobs floaters).
static func floater(main: Node, text: String, p: Vector2, col: Color) -> void:
	if main != null and main.js != null:
		main.js.floater.emit(text, p, col, null)

static func sfx(main: Node, id: String, pitch := 1.0, db := 0.0) -> void:
	if main != null and main.fx != null:
		main.fx.sfx.play(id, pitch, db)

static func shake(main: Node, trauma: float, kick := Vector2.ZERO) -> void:
	if main != null and main.fx != null:
		main.fx.punch(trauma, kick)

## World rect currently on screen (padded), for culling draws.
static func view(main: Node, pad := 40.0) -> Rect2:
	if main == null or not main.has_method("_view_rect"):
		return Rect2(-1e6, -1e6, 2e6, 2e6)
	var r: Rect2 = main._view_rect()
	return r.grow(pad)

## Count of open cells in a row run through c (how wide the space is there).
static func span_w(w: WorldData, c: Vector2i, cap := 8) -> int:
	if not w.is_open(c):
		return 0
	var n := 1
	for dx: int in [-1, 1]:
		var x := c.x + dx
		while absi(x - c.x) <= cap and w.in_bounds(Vector2i(x, c.y)) and w.is_open(Vector2i(x, c.y)):
			n += 1
			x += dx
	return n

## Open height above a floor cell (how tall the space is there).
static func span_h(w: WorldData, c: Vector2i, cap := 8) -> int:
	var n := 0
	var y := c.y
	while n < cap and w.in_bounds(Vector2i(c.x, y)) and w.is_open(Vector2i(c.x, y)):
		n += 1
		y -= 1
	return n

## A cell may be filled with fallen rock: open, not a structure, not the stash / a pickup cell, no ant.
static func can_fill(main: Node, c: Vector2i) -> bool:
	var w: WorldData = main.world
	if not w.in_bounds(c) or not w.is_open(c) or c.y < w.surface_y + 4:
		return false
	if w.has_flag(c, WorldData.FLAG_STRUCTURE) or w.water[w.idx(c)] > 0.05:
		return false
	if main.js != null and (c == main.js.stash or c == main.js.depot):
		return false
	for a: Ant in main.js.ants:
		if is_instance_valid(a) and a.cell == c:
			return false
	return true

## Drop loose rock into an open cell: the band's body rock, already cracked (one quick bite clears it).
static func fill_rubble(main: Node, c: Vector2i, tile: int) -> void:
	var w: WorldData = main.world
	w.set_tile(c, tile)
	w.damage[w.idx(c)] = Tiles.hp(tile) * 0.6

## Draw a soft glow disc.
static func glow(ci: CanvasItem, p: Vector2, r: float, col: Color, rings := 4) -> void:
	for k in rings:
		var f := 1.0 - float(k) / rings
		ci.draw_circle(p, r * f, Color(col, col.a * 0.25))

## A small round badge with a glyph letter (answer icons drawn on built things).
static func badge(ci: CanvasItem, p: Vector2, r: float, fill: Color, ring: Color) -> void:
	ci.draw_circle(p, r + 1.5, Color(0, 0, 0, 0.55))
	ci.draw_circle(p, r, fill)
	ci.draw_arc(p, r, 0, TAU, 20, ring, 1.5)

# ------------------------------------------------------------------ the pacing bot's answers

## An open cell near `c` where a build can stand (floor cells first), or (-1, -1).
static func spot_near(w: WorldData, c: Vector2i, r := 4) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := INF
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var n := c + Vector2i(dx, dy)
			if build_spot(w, n) != "":
				continue
			var d := Vector2(dx, dy).length() + (0.0 if w.is_solid(n + Vector2i(0, 1)) else 3.0)
			if d < bd:
				bd = d
				best = n
	return best

## Paying `cost` still leaves half of what the next Mandibles needs (a player keeps the gate in sight).
static func leaves_half(cost: Dictionary) -> bool:
	if EconUpgrades.is_maxed("mandibles") or not EconUpgrades.is_open("mandibles"):
		return Game.can_afford(cost)
	var need := EconUpgrades.next_cost("mandibles")
	for k in cost:
		if Game.get_res(k) - int(cost[k]) < int(need.get(k, 0)) / 2:
			return false
	return Game.can_afford(cost)

## Is a build of `bid` standing within r cells of c?
static func build_near(bid: String, c: Vector2i, r: float) -> bool:
	for e: Dictionary in ThreatDirector.placed(bid):
		if Vector2((e.cell as Vector2i) - c).length() <= r:
			return true
	return false

## The bot buys the threat's upgrade (tier 1) when it can spare it, else places `bid` near `at`
## (when none stands within r). Returns a note for the bot's log ("" = nothing done).
static func bot_answer(main: Node, upg: String, bid: String, at: Vector2i, r: float) -> String:
	if upg != "" and Game.level(upg) < 1 and EconUpgrades.is_open(upg) and leaves_half(EconUpgrades.next_cost(upg)):
		if EconUpgrades.buy(upg):
			return "bought %s" % EconUpgrades.title(upg)
	if bid != "" and ThreatDirector.inst != null and ThreatDirector.BUILDS.has(bid) and not build_near(bid, at, r):
		var cost: Dictionary = ThreatDirector.BUILDS[bid].cost
		if leaves_half(cost):
			var c := spot_near(main.world, at)
			if c.x >= 0 and ThreatDirector.inst.place_now(bid, c) == "":
				return "built %s at %s" % [ThreatDirector.BUILDS[bid].label, c]
	return ""
