class_name ThreatSmelter
extends RefCounted
## The IRON SMELTER (iron sink). From Rustvein on, iron piles up (beetle chitin, iron veins) while the
## Mandibles keep asking for stone and clay. A smelter, placed from Menu > Build by the nest or the dig
## front's stash, burns spare iron into whichever of stone / clay the next Mandibles lacks most
## (else the scarcer of the two): 3 iron -> 2 of it every few seconds, never touching the iron the next
## Mandibles itself needs. It glows and smokes while it works, so the player sees it earning.
## Registered and ticked by ThreatDirector (Menu > Build lists it once Mandibles II opens Rustvein).

const ID := "smelter"
const COST := {"iron": 40}
const EVERY := 2.5            ## s per batch
const IN := 3                 ## iron per batch
const OUT := 2                ## stone / clay per batch
const NEAR := 10              ## tiles from the nest depot or the stash
const MAX := 2

static var _t := 0.0
static var _said := false
static var _work := {}        ## cell -> time of its last batch (glow / smoke)
static var _res := {}         ## cell -> what it made last

static func register() -> void:
	_t = 0.0
	_said = false
	_work.clear()
	_res.clear()
	ThreatDirector.add_build(ID, "Iron Smelter", _icon, COST, _ok, _place, _draw,
		"Burns spare iron into stone or clay", 0)
	ThreatDirector.BUILDS[ID]["when"] = func() -> bool: return Game.level("mandibles") >= 2
	ThreatDirector.BUILDS[ID]["stands"] = ThreatDirector.on_floor

static func _anchors() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := ThreatDirector.inst
	if d == null or d.m == null:
		return out
	var js: JobsSystem = d.m.js
	out.append(js.depot)
	if js.stash != JobsSystem.NO_CELL:
		out.append(js.stash)
	return out

static func _ok(c: Vector2i) -> String:
	var w: WorldData = Game.world
	if Game.level("mandibles") < 2:
		return "Opens with Mandibles II"
	if not w.is_open(c) or not w.is_solid(c + Vector2i.DOWN):
		return "A smelter stands on a tunnel floor"
	var near := false
	for a in _anchors():
		if absi(a.x - c.x) <= NEAR and absi(a.y - c.y) <= NEAR:
			near = true
	if not near:
		return "Build it by the nest store or the dig-front stash"
	var placed := ThreatDirector.placed(ID)
	if placed.size() >= MAX:
		return "Two smelters is plenty"
	for e: Dictionary in placed:
		if absi(int(e.cell.x) - c.x) <= 1 and absi(int(e.cell.y) - c.y) <= 1:
			return "There is a smelter here already"
	return ""

static func _place(c: Vector2i) -> Variant:
	if _ok(c) != "":
		return null
	if not _said:
		_said = true
		MsgLine.say("Smelter lit: spare iron becomes stone and clay", MsgLine.HIGH, 3.0, Color("ffb066"), "iron")
	return {}

## What to make: what the next Mandibles lacks most of (stone / clay), else the scarcer one.
static func _target() -> String:
	var need := {}
	if EconUpgrades.is_open("mandibles") and not EconUpgrades.is_maxed("mandibles"):
		need = EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
	var best := ""
	var bn := 0
	for k in ["stone", "clay"]:
		if int(need.get(k, 0)) > bn:
			bn = int(need.get(k, 0))
			best = k
	if best != "":
		return best
	var s := Game.get_res("stone")
	var cl := Game.get_res("clay")
	if mini(s, cl) >= 150:
		return ""   # both plentiful: the iron is kept
	return "stone" if s <= cl else "clay"

## Iron the smelters leave alone: what the next Mandibles (and the next of a few sinks) wants + 10.
static func _keep() -> int:
	var k := 10
	if not EconUpgrades.is_maxed("mandibles"):
		k += int(EconUpgrades.next_cost("mandibles").get("iron", 0))
	return k

static func tick(dt: float) -> void:
	var placed := ThreatDirector.placed(ID)
	if placed.is_empty():
		return
	_t += dt
	if _t < EVERY / placed.size():
		return
	_t = 0.0
	if Game.get_res("iron") < _keep() + IN:
		return
	var r := _target()
	if r == "":
		return
	var e: Dictionary = placed[randi() % placed.size()]
	Game.spend({"iron": IN})
	Game.add_res(r, OUT)
	_work[e.cell] = Time.get_ticks_msec() / 1000.0
	_res[e.cell] = r

static func _icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_rect(Rect2(c + Vector2(-15, -8) * k, Vector2(30, 24) * k), Color("5a4a3e"))
	ci.draw_rect(Rect2(c + Vector2(-6, -20) * k, Vector2(12, 14) * k), Color("4a3c32"))
	ci.draw_circle(c + Vector2(0, 6) * k, 7 * k, Color("ff9a3a"))
	ci.draw_circle(c + Vector2(0, 7) * k, 4 * k, Color("ffe08a"))
	ci.draw_circle(c + Vector2(4, -24) * k, 4 * k, Color(0.7, 0.7, 0.7, 0.6))

static func _draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var p := WorldData.cell_to_pos(c) + Vector2(0, ts * 0.5)   # its floor line
	var ghost: bool = data.get("ghost", false)
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color.WHITE
	var a := 0.6 if ghost else 1.0
	var now := Time.get_ticks_msec() / 1000.0
	var hot := 0.0 if ghost else clampf(1.0 - (now - float(_work.get(c, -99.0))) / 3.0, 0.0, 1.0)
	# a squat clay furnace with a chimney and a glowing mouth
	ci.draw_rect(Rect2(p + Vector2(-9, -13), Vector2(18, 13)), Color(Color("6a5646") * tint, a))
	ci.draw_rect(Rect2(p + Vector2(-9, -13), Vector2(18, 13)), Color(Color("2a1e16") * tint, a), false, 1.2)
	ci.draw_rect(Rect2(p + Vector2(2, -22), Vector2(5, 10)), Color(Color("54443a") * tint, a))
	var glow := Color(1.0, 0.55 + 0.3 * hot, 0.15, a)
	ci.draw_circle(p + Vector2(-2, -5), 4.0, Color(0.15, 0.06, 0.02, a))
	ci.draw_circle(p + Vector2(-2, -5), 3.0 * (0.5 + 0.5 * hot), glow)
	if hot > 0.0:
		ci.draw_circle(p + Vector2(-2, -5), 9.0, Color(1, 0.5, 0.1, 0.18 * hot))
		for i in 3:   # smoke puffs from the chimney
			var ph := fmod(now * 0.8 + i * 0.33, 1.0)
			ci.draw_circle(p + Vector2(4.5 + sin(now * 2.0 + i) * 2.0, -24 - ph * 14.0), 2.0 + ph * 3.0, Color(0.6, 0.58, 0.55, 0.5 * (1.0 - ph) * hot))
		# what it made: a tiny stone / clay chunk popping out of the mouth
		var r := str(_res.get(c, "stone"))
		var ch := p + Vector2(-8 - hot * 4.0, -2 - hot * 6.0)
		ci.draw_circle(ch, 2.4, EconIcons.color(r) if r != "" else Color.GRAY)

## Pacing bot: a sensible player lights one smelter once iron piles up while stone / clay gate.
static func bot_act(_bot: Node) -> String:
	if not ThreatDirector.placed(ID).is_empty() or Game.level("mandibles") < 2:
		return ""
	if Game.get_res("iron") < _keep() + 60 or _target() == "":
		return ""
	var d := ThreatDirector.inst
	if d == null:
		return ""
	var w: WorldData = Game.world
	for a in _anchors():
		for r in range(0, 8):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var c := a + Vector2i(dx, dy)
					if w.in_bounds(c) and _ok(c) == "" and d.place_now(ID, c) == "":
						return "lit an iron smelter at %s (iron %d)" % [c, Game.get_res("iron")]
	return ""
