class_name EconGoal
extends Control
## "What next" banner under the resource bar. Goals always run forward:
##   reach - a tier was just bought but the colony isn't at its gate yet: "Dig down to the amber seam"
##           (tiles of plain earth still in the way; an arrow at the screen edge points at the gate)
##   break - at the gate: "Smash into the rock band!"  (n / BREAK_N tiles of the new layer, or done the
##           moment the colony is through into the ground it opened)
##   ready - next Mandibles affordable: "Mandibles I is ready - tap UPGRADES!"
##   need  - otherwise: "Haul dirt & clay for Mandibles I" with one chip per cost (icon, name, have/need)
## Every number comes straight from Game.resources (credited when a load lands on its heap), so the
## chips, the top bar, the heaps and the shop always show the same counts.
## A finished goal flashes green with a tick before the next one slides in.

const Y := 78.0
const H := 104.0
const BREAK_N := 12
## How the banner tells the player to open the shop (a game with a different menu can change it).
static var shop_hint := "tap UPGRADES"
static var LAYER := {1: "rock band", 2: "amber seam", 3: "granite shelf"}
## Optional deep-game goals (a game's milestones once the Mandibles chain is done or waiting):
## func(ready_only: bool) -> Dictionary with the same shape as compute()'s goals (key, kind, text, short,
## prog, cost?, cell?, upg + lvl to tell "bought" from "replaced"). ready_only asks only for a goal that
## can be bought right now; it then beats the "haul X for Mandibles N" goal.
static var late_goal: Callable
## Optional: func(tier: int) -> {cell, earth}, the gate of a layer so deep that the game has not made its
## ground yet when its tier is bought ({} when the game cannot tell).
static var far_gate: Callable
## Compact: one slim line inside a game's top bar (`row`) instead of the two-line card under it.
var compact := false
var row := Rect2(0, 62, 548, 50)

var _goal := {}
var _prev := {}
var _swap_t := -10.0
var _done_t := -10.0
var _time := 0.0
var _hooked: WorldData
var _broken := {}   ## tier -> tiles of that tier dug since it opened
var _pulse := {}    ## res -> time a load of it landed
var _gate := {}     ## tier -> {cell, earth, earth0}: where the colony breaks into what that tier opened
var _poll_t := 0.0
var _recheck := false ## a tile of the new layer was bitten somewhere: is the colony through yet?
var _shown := 0.0   ## broken-tile counter as drawn (counts up, never jumps)
var _arrow_a := 0.0
## Where a needed resource comes from, when the layer the colony is digging yields too little of it:
## {res, text, cell}. Said on the message line now and then; the goal pointer marks the nearest seam.
var _src := {}
var _src_t := 0.0
var _said_t := -100.0
var _deepest := 0     ## deepest row the colony has dug (the dig front)
const SRC_EVERY := 3.0
const SAY_EVERY := 22.0
## What each resource is dug out of, for "Stone: grey slate in Rootweave Deeps, 2.4 m up".
const SOURCE := {"stone": "grey slate", "fiber": "tough roots", "iron": "rust-red iron seams",
	"amber": "amber nodules", "clay": "clay lenses", "dirt": "loam", "sugar": "sugar crystals", "fungus": "fungus beds"}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _hook() -> void:
	if Game.world == null or _hooked == Game.world:
		return
	_hooked = Game.world
	Game.world.tile_dug.connect(func(_c: Vector2i, old: int) -> void:
		_deepest = maxi(_deepest, _c.y)
		var t := Tiles.tier(old)
		if t > 0 and t == Game.dig_tier:
			_broken[t] = int(_broken.get(t, 0)) + 1
			_recheck = true)

## Economy: tier `tier` was bought; `cell` is the first tile of it on the colony's way into what it
## opened, `earth` the plain ground still in between.
func set_gate(tier: int, cell: Vector2i, earth: int) -> void:
	if cell.x < 0:
		_follow_far_gate(tier)
		return
	_gate[tier] = {"cell": cell, "earth": earth, "earth0": maxi(earth, 1)}
	_shown = 0.0

## World cell the current goal points at (the gate of the layer to reach / smash), or (-1,-1).
func target_cell() -> Vector2i:
	var k: String = _goal.get("kind", "")
	if (k == "reach" or k == "break") and _gate.has(Game.dig_tier):
		return _gate[Game.dig_tier].cell
	if _goal.has("cell"):
		return _goal.cell   # a deep-game goal that points somewhere (the Heart, a vault)
	if k == "need" and not _src.is_empty():
		return _src.cell   # the nearest seam of what the dig front's layer does not yield
	return Vector2i(-1, -1)

## "Stone: grey slate in Rootweave Deeps, 2.4 m up" while a needed resource has to come from another
## layer than the one being dug, else "".
func source_line() -> String:
	return str(_src.get("text", ""))

## Every few seconds while the goal is "haul X for Mandibles N": for each missing resource, does the
## layer at the dig front hold enough of it (diggable, not under the veil)? If not, find the nearest
## seam of it elsewhere and say where it is.
func _poll_sources(delta: float) -> void:
	_src_t -= delta
	if _src_t > 0.0:
		return
	_src_t = SRC_EVERY
	var w := Game.world
	if w == null or _goal.get("kind", "") != "need":
		_src = {}
		return
	var miss := EconUpgrades.missing(next_cost())
	var front := maxi(_deepest, w.surface_y)
	var band := Strata.band_at(float(front - w.surface_y))
	var found := {}
	for res: String in miss:
		found = _source_of(res, int(miss[res]), front, band)
		if not found.is_empty():
			break
	var was := str(_src.get("text", ""))
	_src = found
	if not found.is_empty() and (found.text != was or _time - _said_t > SAY_EVERY) and _time - _said_t > 8.0:
		_said_t = _time
		MsgLine.say(found.text, MsgLine.NORMAL, 4.5, EconIcons.color(found.res), found.res)

func _source_of(res: String, need: int, front: int, band: int) -> Dictionary:
	var w := Game.world
	var here := 0
	var best := Vector2i(-1, -1)
	var bd := INF
	for i in w.tiles.size():
		var t := w.tiles[i]
		if not Tiles.DROP.has(t) or Tiles.DROP[t][0] != res or Tiles.tier(t) > Game.dig_tier:
			continue
		var c := Vector2i(i % w.width, i / w.width)
		if Economy.is_hidden(c):
			continue
		var b := Strata.band_at(float(c.y - w.surface_y))
		if b == band:
			here += int(Tiles.DROP[t][1])
			if here >= need * 2:
				return {}   # the layer being dug has plenty: no hint needed
			continue
		var d := absf(c.y - front) * 1.0 + absf(c.x - w.width * 0.5) * 0.3
		if d < bd:
			bd = d
			best = c
	if best.x < 0:
		return {}
	var dm := Strata.meters(absf(best.y - front))
	var where := "%.1f m %s" % [dm, "up" if best.y < front else "down"]
	var nm := str(EconIcons.LABEL.get(res, res))
	var text := "%s: %s in %s, %s" % [nm, SOURCE.get(res, "seams"), Strata.name_at(float(best.y - w.surface_y)), where]
	return {"res": res, "text": text, "cell": best}

## Every so often: how far the colony still is from the gate, and whether it is through already.
func _poll_gate(delta: float) -> void:
	var tier := Game.dig_tier
	if int(_broken.get(tier, 0)) >= BREAK_N:
		return
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = 0.5
	if not _gate.has(tier) or _gate[tier].has("far"):
		_follow_far_gate(tier)
		return
	var fr: EconFrontier = Economy.instance.frontier if Economy.instance != null else null
	if fr == null or fr.busy():
		return
	var g: Dictionary = _gate[tier]
	var cell: Vector2i = g.cell
	if _recheck or Tiles.tier(Game.world.get_tile(cell)) != tier:
		# the layer was bitten: through already (anywhere), or move the gate to the nearest band tile
		_recheck = false
		var info := fr.gate_info(WorldData.cell_to_pos(cell))
		if info.target.x >= 0 and info.gate.x < 0:
			finish_break(tier)
			return
		if info.gate.x >= 0:
			g.cell = info.gate
			cell = info.gate
	var e := fr.earth_to(cell)
	if e >= 0:
		g.earth = e

## The way to a gate the frontier could not find: straight down from the dig, as the game tells it.
func _follow_far_gate(tier: int) -> void:
	var f: Dictionary = far_gate.call(tier) if far_gate.is_valid() else {}
	if not f.is_empty():
		var before: Dictionary = _gate.get(tier, {"earth0": maxi(int(f.earth), 1)})
		_gate[tier] = {"cell": f.cell, "earth": f.earth, "earth0": before.earth0, "far": true}

## The game decides a layer is broken open (e.g. a breakthrough into a cave behind it): the "Smash
## into ..." goal completes even if fewer than BREAK_N tiles of that tier were dug.
func finish_break(tier: int) -> void:
	_broken[tier] = maxi(int(_broken.get(tier, 0)), BREAK_N)

func pulse(res: String) -> void:
	_pulse[res] = _time

## Cost of the next Mandibles tier ({} when maxed).
static func next_cost() -> Dictionary:
	var m := Game.level("mandibles")
	return {} if m >= EconUpgrades.max_level("mandibles") else EconUpgrades.cost("mandibles", m + 1)

## Resources the player should care about now (the top bar always shows these).
func relevant() -> Dictionary:
	return next_cost()

## "18 / 20 for Mandibles I" for a resource that counts toward the next tier, else "".
func progress_line(res: String) -> String:
	var c := next_cost()
	if not c.has(res):
		return ""
	var nm := EconUpgrades.tier_name(Game.level("mandibles") + 1)
	return "%d / %d for %s" % [mini(Game.get_res(res), c[res]), c[res], nm]

func res_done(res: String) -> bool:
	var c := next_cost()
	return c.has(res) and Game.get_res(res) >= c[res]

static func _names(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k: String in cost:
		parts.append(str(EconIcons.LABEL.get(k, k)).to_lower())
	if parts.size() <= 1:
		return "".join(parts)
	return ", ".join(parts.slice(0, parts.size() - 1)) + " & " + parts[-1]

func compute() -> Dictionary:
	var m := Game.level("mandibles")
	var tier := Game.dig_tier
	if tier > 0 and (int(_broken.get(tier, 0)) < BREAK_N or (_shown < BREAK_N - 0.01 and _gate.has(tier))):
		var layer: String = LAYER.get(tier, "new layer")
		var n := int(_broken.get(tier, 0))
		var g: Dictionary = _gate.get(tier, {})
		if not g.is_empty() and int(g.earth) > 0:
			var e := int(g.earth)
			return {"key": "reach%d" % tier, "kind": "reach", "text": "Dig down to the %s" % layer,
				"prog": 1.0 - float(e) / float(g.earth0),
				"detail": "%d tile%s of earth to go - follow the arrow" % [e, "" if e == 1 else "s"],
				"short": "Dig to the %s: %d to go" % [layer, e],
				"done": "Reached the %s!" % layer, "done_detail": "Now smash through it"}
		var shown := mini(int(_shown), n)
		return {"key": "break%d" % tier, "kind": "break", "text": "Smash into the %s!" % layer,
			"prog": _shown / BREAK_N, "detail": "%d / %d tiles broken" % [shown, BREAK_N],
			"short": "Smash the %s: %d/%d" % [layer, shown, BREAK_N],
			"done": "%s%s broken open!" % [layer.left(1).to_upper(), layer.substr(1)],
			"done_detail": "Haul the new finds up to the nest"}
	if m < EconUpgrades.max_level("mandibles"):
		var nm := EconUpgrades.tier_name(m + 1)
		var cost := EconUpgrades.cost("mandibles", m + 1)
		if Game.can_afford(cost):
			return {"key": "ready%d" % m, "kind": "ready", "text": "%s is ready - %s!" % [nm, shop_hint], "prog": 1.0,
				"short": "%s ready: %s" % [nm, shop_hint],
				"cost": cost, "done": "%s bought!" % nm, "m": m,
				"done_detail": "Watch the %s crack open" % str(LAYER.get(m + 1, "layer"))}
		var lr := _late(true)
		if not lr.is_empty():
			return lr
		var have := 0.0
		var need := 0.0
		for k: String in cost:
			have += mini(Game.get_res(k), cost[k])
			need += cost[k]
		return {"key": "need%d" % m, "kind": "need", "text": "Haul %s for %s" % [_names(cost), nm],
			"short": "Next: %s" % nm,
			"prog": have / need, "cost": cost, "done": "Enough for %s!" % nm}
	var lg := _late(false)
	if not lg.is_empty():
		return lg
	return {"key": "core", "kind": "core", "text": "Dig toward the core!", "prog": 1.0, "done": "Deeper!"}

func _late(ready_only: bool) -> Dictionary:
	if late_goal.is_valid():
		var g: Variant = late_goal.call(ready_only)
		if g is Dictionary:
			return g
	return {}

## Was the old goal completed (vs. merely replaced, e.g. resources spent elsewhere)?
func _achieved(old: Dictionary, now: Dictionary) -> bool:
	if old.has("upg"):
		return Game.level(str(old.upg)) > int(old.get("lvl", 0))
	if old.has("done_if"):
		return bool((old.done_if as Callable).call())
	match old.get("kind", ""):
		"ready":
			return Game.level("mandibles") > int(old.get("m", 99))
		"need":
			return now.get("kind", "") == "ready"
	return true

func _process(delta: float) -> void:
	_time += delta
	_hook()
	_poll_gate(delta)
	_poll_sources(delta)
	# the counter climbs tile by tile even when a smash crew (or finish_break) moves it in one go
	var nb := float(_broken.get(Game.dig_tier, 0))
	_shown = minf(nb, _shown + delta * 9.0) if _shown < nb else nb
	var g := compute()
	if _goal.is_empty() or g.key != _goal.key:
		if not _goal.is_empty() and _achieved(_goal, g):
			_prev = _goal.duplicate()
			_prev.prog = 1.0
			_done_t = _time
			_swap_t = _time + 1.0
		else:
			_swap_t = _time
	_goal = g
	queue_redraw()

func _draw() -> void:
	if _goal.is_empty():
		return
	_draw_pointer()
	if compact:
		_draw_compact()
		return
	var r := Rect2(12, Y, size.x - 24, H)
	var showing_done := _time < _swap_t and not _prev.is_empty()
	var g: Dictionary = _prev if showing_done else _goal
	var in_t := _time - _swap_t
	var slide := 0.0 if showing_done else (1.0 - clampf(in_t / 0.25, 0.0, 1.0)) * -24.0
	var kind: String = g.get("kind", "")
	var hot: bool = kind == "ready" or kind == "break" or kind == "reach"
	var border := Color(0.85, 0.65, 0.35, 0.45)
	if hot:
		border = Color("f2c544").lerp(Color.WHITE, 0.5 + 0.5 * sin(_time * 6.0))
	if showing_done:
		border = Color("8fe07a")
	var bg := Color(0.07, 0.05, 0.035, 0.88)
	if showing_done:
		bg = bg.lerp(Color("2f5a22"), 0.6 * exp(-(_time - _done_t) * 2.0) + 0.25)
	EconDraw.panel(self, r, bg, 18, border, 2, 6)
	var ic := Vector2(r.position.x + 36, r.position.y + 32 + slide)
	if showing_done:
		draw_circle(ic, 18, Color("8fe07a"))
		draw_polyline(PackedVector2Array([ic + Vector2(-9, 0), ic + Vector2(-2, 8), ic + Vector2(10, -8)]), Color(0.08, 0.12, 0.05), 5.0)
	elif kind == "break" or kind == "reach":
		EconDraw.lock(self, ic, 30.0, EconLockOverlay.tier_color(Game.dig_tier), 0.8 + 0.2 * sin(_time * 8.0))
	else:
		_draw_flag(ic, hot)
	var text: String = g.get("done", "Done!") if showing_done else g.text
	EconDraw.text(self, Vector2(r.position.x + 66, r.position.y + 30 + slide), text, 26, Color(1, 0.96, 0.88), 4)
	var by := r.position.y + 70 + slide
	var x := r.position.x + 66
	if g.has("cost") and not showing_done:
		for k: String in g.cost:
			x += _chip(Vector2(x, by), k, g.cost[k]) + 12
	elif g.has("detail") and not showing_done:
		EconDraw.text(self, Vector2(x, by), g.detail, 24, Color(1, 0.9, 0.75), 3)
	elif showing_done and g.get("kind", "") == "need" and g.has("cost"):
		# all the chips, now green: what was collected
		for k: String in g.cost:
			x += _chip(Vector2(x, by), k, g.cost[k]) + 12
	elif showing_done and g.has("done_detail"):
		EconDraw.text(self, Vector2(x, by), g.done_detail, 24, Color("c9f0b0"), 3)
	# thin progress bar along the bottom edge
	var bar := Rect2(r.position.x + 16, r.end.y - 9, r.size.x - 32, 5)
	draw_rect(bar, Color(0, 0, 0, 0.5))
	var p: float = clampf(g.prog, 0.0, 1.0)
	var fc := Color("8fe07a") if (showing_done or kind == "ready") else Color("e0a44a")
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * p, bar.size.y)), fc)

## Cost chip: icon on a coloured disc, resource name, have/need. Returns its width.
func _chip(at: Vector2, res: String, need: int) -> float:
	var have := Game.get_res(res)
	var ok := have >= need
	var pt := _time - float(_pulse.get(res, -10.0))
	var pop := exp(-pt * 8.0) if pt < 1.0 else 0.0
	var s := "%s %d/%d" % [EconIcons.LABEL.get(res, res), mini(have, 999), need]
	var tw := EconDraw.text_width(s, 22)
	var w := 46.0 + tw + 12.0
	var bg := Color(0.2, 0.34, 0.14, 0.85) if ok else Color(0.16, 0.11, 0.08, 0.9)
	if pop > 0.01:
		bg = bg.lerp(EconIcons.color(res).darkened(0.2), pop * 0.7)
	EconDraw.panel(self, Rect2(at.x, at.y - 19 - pop * 3.0, w, 38), bg, 19, Color(EconIcons.color(res), 0.6), 2)
	var ic := Vector2(at.x + 20, at.y - pop * 3.0)
	draw_circle(ic, 16, EconIcons.color(res).darkened(0.55))
	EconIcons.draw(self, res, ic, 26.0 * (1.0 + 0.35 * pop))
	EconDraw.text(self, Vector2(at.x + 42, at.y - pop * 3.0), s, 22, Color("b8f09a") if ok else Color(1, 0.92, 0.82), 3)
	return w

func _draw_flag(c: Vector2, ready: bool) -> void:
	var col := Color("f2c544") if ready else Color("e0a44a")
	draw_line(c + Vector2(-9, 16), c + Vector2(-9, -16), Color(0.9, 0.85, 0.75), 3.0)
	var wave := sin(_time * 4.0) * 2.0
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -16), c + Vector2(12, -12 + wave), c + Vector2(-8, -3)]), col)

## Points at the gate of the layer to reach / smash: a bouncing chevron over it when it is on screen,
## an arrow on the screen edge toward it when it is not. Hidden while a shop or cinematic is up.
func _draw_pointer() -> void:
	var c := target_cell()
	var busy := Economy.instance != null and (Economy.is_staging() or Economy.instance.shop.visible)
	_arrow_a = move_toward(_arrow_a, 0.0 if (c.x < 0 or busy) else 1.0, get_process_delta_time() * 4.0)
	if _arrow_a <= 0.0 or c.x < 0:
		return
	var col := EconLockOverlay.tier_color(Game.dig_tier)
	var sp := get_viewport().get_canvas_transform() * (WorldData.cell_to_pos(c) + Vector2(0, -float(Tiles.TILE_SIZE) * 0.5))
	var top := (row.end.y + 70.0) if compact else (Y + H + 40)
	# compact (main game): stay above the NEST / DIG FRONT buttons that sit over the bottom panel
	var bottom := float(JobsBar.PANEL_H) + 110.0 if compact else 200.0
	var safe := Rect2(40, top, size.x - 100, size.y - top - bottom)
	var bob := sin(_time * 6.0) * 8.0
	if safe.has_point(sp):
		var tip := sp + Vector2(0, -6 + bob)
		for k in 2:
			var o := tip + Vector2(0, -18.0 * k)
			var pts := PackedVector2Array([o + Vector2(-16, -14), o, o + Vector2(16, -14)])
			draw_polyline(pts, Color(0, 0, 0, 0.55 * _arrow_a), 9.0)
			draw_polyline(pts, Color(col.lightened(0.2 * k), _arrow_a * (1.0 - 0.35 * k)), 5.0)
		return
	# off screen: an arrow on the safe rect's edge, pointing at it
	var ctr := safe.get_center()
	var dir := (sp - ctr).normalized()
	var tx := INF if absf(dir.x) < 0.001 else (safe.size.x * 0.5) / absf(dir.x)
	var ty := INF if absf(dir.y) < 0.001 else (safe.size.y * 0.5) / absf(dir.y)
	var at := ctr + dir * minf(tx, ty) - dir * bob * 0.6
	var side := Vector2(-dir.y, dir.x)
	draw_circle(at - dir * 14.0, 30.0, Color(0.07, 0.05, 0.035, 0.85 * _arrow_a))
	draw_arc(at - dir * 14.0, 30.0, 0, TAU, 32, Color(col, _arrow_a), 2.5)
	var tri := PackedVector2Array([at + dir * 6.0, at - dir * 24.0 + side * 15.0, at - dir * 24.0 - side * 15.0])
	draw_colored_polygon(tri, Color(col, _arrow_a))

## One line in the top bar: icon, short goal text, compact cost chips (icon + have/need) on the right,
## a thin progress bar along the bottom. A finished goal flashes green with a tick, as the card does.
func _draw_compact() -> void:
	var r := row
	var showing_done := _time < _swap_t and not _prev.is_empty()
	var g: Dictionary = _prev if showing_done else _goal
	var kind: String = g.get("kind", "")
	var cy := r.position.y + r.size.y * 0.5 - 2.0
	var slide := 0.0 if showing_done else (1.0 - clampf((_time - _swap_t) / 0.25, 0.0, 1.0)) * -14.0
	if showing_done:
		var k := exp(-(_time - _done_t) * 2.0)
		draw_rect(Rect2(r.position + Vector2(8, 3), r.size - Vector2(16, 6)), Color(0.3, 0.6, 0.2, 0.25 + 0.35 * k))
	var ic := Vector2(r.position.x + 30, cy + slide)
	if showing_done:
		draw_circle(ic, 15, Color("8fe07a"))
		draw_polyline(PackedVector2Array([ic + Vector2(-7, 0), ic + Vector2(-2, 6), ic + Vector2(8, -6)]), Color(0.08, 0.12, 0.05), 4.0)
	elif kind == "break" or kind == "reach":
		EconDraw.lock(self, ic, 26.0, EconLockOverlay.tier_color(Game.dig_tier), 0.8 + 0.2 * sin(_time * 8.0))
	else:
		_draw_flag(ic, kind == "ready")
	# chips first (right-aligned), then the text gets what is left
	var cost: Dictionary = g.get("cost", {})
	var text: String = g.get("done", "Done!") if showing_done else str(g.get("short", g.text))
	var x0 := r.position.x + 54
	# the title never runs under the chips: drop "Next: ", then tighten the chips, then leave out the
	# chips already met (green), and only then shorten the title with an ellipsis
	var chips: Array = cost.keys() if kind == "need" else []
	var tight := false
	var chips_w := _chips_w(chips, cost, tight)
	var fs := 24
	for step in 4:
		var avail0 := r.end.x - x0 - chips_w - 12.0
		fs = 24
		while fs > 20 and EconDraw.text_width(text, fs) > avail0:
			fs -= 1
		if EconDraw.text_width(text, fs) <= avail0:
			break
		match step:
			0:
				if text.begins_with("Next: "):
					text = text.trim_prefix("Next: ")
			1:
				tight = true
			2:
				chips = chips.filter(func(k: String) -> bool: return Game.get_res(k) < int(cost[k]))
		chips_w = _chips_w(chips, cost, tight)
	var avail := r.end.x - x0 - chips_w - 12.0
	if EconDraw.text_width(text, fs) > avail:
		while text.length() > 3 and EconDraw.text_width(text + "…", fs) > avail:
			text = text.left(text.length() - 1)
		text = text.strip_edges() + "…"
	var hot := kind == "ready" or kind == "break" or kind == "reach"
	var tc := Color(1, 0.96, 0.88)
	if hot and not showing_done:
		tc = Color(1, 0.86, 0.45).lerp(Color.WHITE, 0.35 + 0.35 * sin(_time * 5.0))
	EconDraw.text(self, Vector2(x0, cy + slide), text, fs, tc, 4)
	var x := r.end.x - chips_w
	for k: String in chips:
		x += _mini_chip(Vector2(x, cy + slide), k, cost[k], tight) + (4.0 if tight else 8.0)
	var bar := Rect2(r.position.x + 14, r.end.y - 6, r.size.x - 28, 4)
	draw_rect(bar, Color(0, 0, 0, 0.5))
	var p: float = clampf(g.prog, 0.0, 1.0)
	var fc := Color("8fe07a") if (showing_done or kind == "ready") else Color("e0a44a")
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * p, bar.size.y)), fc)

func _mini_chip_w(res: String, need: int, tight := false) -> float:
	if tight:
		return 32.0 + EconDraw.text_width("%d/%d" % [mini(Game.get_res(res), 999), need], 20) + 7.0
	return 40.0 + EconDraw.text_width("%d/%d" % [mini(Game.get_res(res), 999), need], 22) + 10.0

func _chips_w(chips: Array, cost: Dictionary, tight: bool) -> float:
	var w := 0.0
	for k: String in chips:
		w += _mini_chip_w(k, cost[k], tight) + (4.0 if tight else 8.0)
	return w

## Compact cost chip: icon on its coloured disc + "have/need" (green when met). Returns its width.
func _mini_chip(at: Vector2, res: String, need: int, tight := false) -> float:
	var have := Game.get_res(res)
	var ok := have >= need
	var pt := _time - float(_pulse.get(res, -10.0))
	var pop := exp(-pt * 8.0) if pt < 1.0 else 0.0
	var s := "%d/%d" % [mini(have, 999), need]
	var w := _mini_chip_w(res, need, tight)
	var bg := Color(0.2, 0.34, 0.14, 0.85) if ok else Color(0.16, 0.11, 0.08, 0.9)
	if pop > 0.01:
		bg = bg.lerp(EconIcons.color(res).darkened(0.2), pop * 0.7)
	EconDraw.panel(self, Rect2(at.x, at.y - 17, w, 34), bg, 17, Color(EconIcons.color(res), 0.6), 2)
	var ir := 12.0 if tight else 14.0
	var ic := Vector2(at.x + ir + 3.0, at.y)
	draw_circle(ic, ir, EconIcons.color(res).darkened(0.55))
	EconIcons.draw(self, res, ic, (19.0 if tight else 22.0) * (1.0 + 0.35 * pop))
	EconDraw.text(self, Vector2(at.x + (30.0 if tight else 36.0), at.y), s, 20 if tight else 22, Color("b8f09a") if ok else Color(1, 0.92, 0.82), 3)
	return w
