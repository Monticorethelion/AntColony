extends SlicePacingBot
## Headless income probe for main.tscn (see income_check.gd). Plays exactly like the pacing bot (marks,
## job balancing, storms, raids) except that it buys upgrades in a fixed, deliberately bad order as
## soon as each is affordable - e.g. Bigger Loads and Strong Jaws before Mandibles I - and records the
## dirt / clay / everything banked per 30 s window, to prove no purchase order strands the colony.

var order: Array[String] = []
var windows: Array[Dictionary] = []   ## {t, earth, all}
var _earth := 0
var _all := 0
var _win_t := 30.0

func start(main: Node) -> void:
	super.start(main)
	Game.resources_changed.connect(_on_res)

var _last := {}
func _on_res(id: String, amount: int) -> void:
	var d := amount - int(_last.get(id, 0))
	_last[id] = amount
	if d > 0:
		_all += d
		if id in ["dirt", "clay"]:
			_earth += d

func _process(delta: float) -> void:
	super._process(delta)
	if m.time >= _win_t:
		windows.append({"t": _win_t, "earth": _earth, "all": _all})
		print("INCOME %3ds  dirt+clay banked %3d  everything %3d  bank: dirt=%d clay=%d  up=%s" % [int(_win_t), _earth, _all, Game.get_res("dirt"), Game.get_res("clay"), str(Game.upgrades)])
		_earth = 0
		_all = 0
		_win_t += 30.0

func _shop() -> bool:
	while not order.is_empty() and EconUpgrades.is_maxed(order[0]):
		order.remove_at(0)
	if order.is_empty():
		return super._shop()
	var id := order[0]
	if EconUpgrades.can_buy(id):
		order.remove_at(0)
		_buy(id)
		return true
	return false

## Earth for the shop: whenever dirt or clay is short for the next thing in the order (or Mandibles),
## and few marks are left, mark the nearest soft earth beside the colony's tunnels (what a player does:
## widen a gallery). Unlike the pacing bot's fixed gallery list it never runs dry, so a stall here
## would mean the game itself ran out of reachable earth.
func _earth_marks() -> bool:
	var js: JobsSystem = m.js
	if js.dig_marks.size() - js.rejected.size() - js.stranded().size() >= 4:
		return false
	var want := {}
	for id in order + ["mandibles"]:
		if not EconUpgrades.is_maxed(id):
			want.merge(EconUpgrades.missing(EconUpgrades.next_cost(id)))
	if not (want.has("dirt") or want.has("clay")):
		return false
	var w: WorldData = m.world
	var cands: Array[Vector2i] = []
	for c: Vector2i in js.reach(true):
		for d in JobsSystem.N4:
			var n: Vector2i = c + d
			if n.y <= SliceWorld.NEST.y + 4 or js.dig_marks.has(n) or cands.has(n):
				continue
			if w.get_tile(n) in [Tiles.SOIL, Tiles.CLAY] and w.can_dig(n, Game.dig_tier) and not Economy.is_hidden(n):
				cands.append(n)
	var home := Vector2(SliceWorld.SHAFT_X, SliceWorld.SHAFT_END)
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return Vector2(a).distance_to(home) < Vector2(b).distance_to(home))
	var k := 0
	for c in cands.slice(0, 8):
		if js.designate_dig(c) != "":
			k += 1
	print("PACING widen +%d marks at %s" % [k, _fmt(_t)])
	return k > 0
