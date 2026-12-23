class_name EconTreasureGlow
extends Node2D
## Treasure hints around the frontier (drawn above the veil):
##  - ore hidden under the veil shows only as a rare, faint twinkle: "something glitters down there",
##  - when the reveal front passes an ore tile it flashes with a star burst (the new place "lights up"),
##  - ore the colony can see but not dig yet (amber before Mandibles II) shimmers with a warm pulsing
##    halo and carries a small padlock badge with the tier it needs - the promise of the next upgrade.
## Scans the visible tiles only when the view, the terrain or the tier changes.

var world: WorldData
var frontier: EconFrontier
var _range := Rect2i()
var _dirty := true
var _tier := -1
var _hidden: Array[Vector2i] = []   ## ore under the veil
var _locked: Array[Vector2i] = []   ## visible ore that needs a higher tier
var _badges: Array[Vector2i] = []   ## one per locked-ore cluster (its top tile)
var _iron: Array[Vector2i] = []     ## visible, diggable iron: metallic flecks so seams read at a glance
var _time := 0.0
var _pace := RedrawPace.new()
## Below this row only iron with an open face gets flecks: deep layers are laced with iron and flecking
## every buried tile turns the rock into pale speckle (a game sets it; default: everywhere).
var deep_row := 1 << 20
## Off: TerrainView draws iron as outlined steel veins itself; square flecks on top read as grey noise.
const IRON_FLECKS := false

func _exposed(c: Vector2i) -> bool:
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if world.is_open(c + d):
			return true
	return false

func setup(wd: WorldData, fr: EconFrontier) -> void:
	world = wd
	frontier = fr
	z_index = 6
	z_as_relative = false
	wd.tile_changed.connect(func(_c: Vector2i) -> void: _dirty = true)

static func is_ore(t: int) -> bool:
	return t == Tiles.ORE_AMBER or t == Tiles.ORE_IRON or t == Tiles.ORE_SUGAR

func _process(delta: float) -> void:
	_time += delta
	if world == null:
		return
	var r := EconLockOverlay.visible_cells(self, world, 2, 8)
	if r != _range or _dirty or _tier != Game.dig_tier or frontier.busy():
		_range = r
		_dirty = false
		_tier = Game.dig_tier
		_scan()
	if (frontier.busy() or not (_hidden.is_empty() and _locked.is_empty() and _iron.is_empty())) and _pace.due(frontier.busy()):
		queue_redraw()

func _scan() -> void:
	_hidden.clear()
	_locked.clear()
	_badges.clear()
	_iron.clear()
	for y in range(_range.position.y, _range.end.y):
		for x in range(_range.position.x, _range.end.x):
			var c := Vector2i(x, y)
			var t := world.get_tile(c)
			if not is_ore(t):
				continue
			if frontier.is_sealed(c) or (frontier.busy() and frontier.reveal_delay(c) >= 0.0):
				_hidden.append(c)
			if t == Tiles.ORE_IRON and Tiles.tier(t) <= Game.dig_tier and not frontier.is_sealed(c) and (y < deep_row or _exposed(c)):
				_iron.append(c)
			if not frontier.is_sealed(c) and Tiles.tier(t) > Game.dig_tier:
				_locked.append(c)
				if world.get_tile(c + Vector2i.UP) != t and world.get_tile(c + Vector2i.LEFT) != t and not _in_band(c, t):
					_badges.append(c)
	# a handful of padlocks per screen at most (the band's own badges already say "locked")
	_badges = EconLockOverlay.thin_badges(self, world, _badges)

## Ore embedded in a locked layer of another tile (iron flecks in the rock band): the layer's badge speaks
## for it, a padlock on every fleck would bury the band in stickers.
func _in_band(c: Vector2i, t: int) -> bool:
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var n: Vector2i = c + d
		var nt := world.get_tile(n)
		if nt != t and EconLockOverlay.is_locked(world, n, Game.dig_tier):
			return true
	return false

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var rr := frontier.reveal_radius()
	var org := frontier.reveal_origin()
	for c in _hidden:
		var p := WorldData.cell_to_pos(c)
		var col := EconIcons.color(str(Tiles.DROP.get(world.get_tile(c), ["amber"])[0]))
		if rr > 0.0:
			# the front just passed: flash + star burst, then hand over to the normal look
			var since := (rr - p.distance_to(org)) / EconFrontier.REVEAL_SPEED
			if since >= 0.0 and since < 0.7:
				var k := 1.0 - since / 0.7
				# the find glows in its own colour: soft overlapping discs, so a seam reads as one glowing
				# vein (no tile squares / grid lines)
				draw_circle(p, ts * 0.6, Color(col, 0.22 * k))
				draw_circle(p, 2.2, Color(UiColors.TEXT, 0.8 * k))
				if TerrainTex._hash(c) % 3 == 0:
					_star(p, 5.0 + 8.0 * k, Color(UiColors.TEXT, k))
				continue
			if since >= 0.7:
				continue
		elif not frontier.is_hidden(c):
			continue
		# faint, slow twinkle through the veil (only some tiles, each on its own phase)
		var h := TerrainTex._hash(c)
		if h % 3 != 0:
			continue
		var ph := fmod(_time * 0.35 + float(h % 97) / 97.0, 1.0)
		if ph < 0.18:
			var k := sin(ph / 0.18 * PI)
			_star(p + Vector2(float(h % 7) - 3.0, float((h >> 3) % 7) - 3.0), 2.0 + 4.0 * k, Color(col.lightened(0.4), 0.55 * k))
	for c in _iron:
		if not IRON_FLECKS:
			break
		if frontier.is_hidden(c):
			continue
		var h := TerrainTex._hash(c)
		var p0 := Vector2(c) * ts
		# rust-dark tile under crisp metal flecks (no glow): a seam reads as a run of iron tiles
		draw_rect(Rect2(p0, Vector2(ts, ts)), Color(0.42, 0.13, 0.07, 0.45))
		# crisp metal flecks: dark-backed bright chips that glint in turn
		for j in 3:
			var q := p0 + Vector2(2.0 + float((h >> (j * 4)) % 7), 2.0 + float((h >> (j * 4 + 2)) % 7))
			var tw := 0.55 + 0.45 * GameSettings.wave(_time * 3.0 + float(j * 2 + h % 13))
			draw_rect(Rect2(q + Vector2(0.6, 0.6), Vector2(3, 3)), Color(UiColors.INK, 0.8))
			draw_rect(Rect2(q, Vector2(3, 3)), Color(0.86, 0.6, 0.48).lerp(UiColors.TEXT, tw))
	for c in _locked:
		if frontier.is_hidden(c):
			continue
		var p := WorldData.cell_to_pos(c)
		var tcol := EconLockOverlay.tier_color(Tiles.tier(world.get_tile(c)))
		var h := TerrainTex._hash(c)
		var pulse := 0.5 + 0.5 * GameSettings.wave(_time * 2.6 + float(h % 31) * 0.3)
		var tr := Rect2(Vector2(c) * ts, Vector2(ts, ts))
		draw_rect(tr, Color(tcol.lightened(0.3), 0.10 + 0.14 * pulse))
		var ph := fmod(_time * 0.6 + float(h % 53) / 53.0, 1.0)
		if ph < 0.25:
			_star(p + Vector2(float(h % 9) - 4.0, float((h >> 4) % 9) - 4.0), 3.0 + 6.0 * sin(ph / 0.25 * PI), Color(UiColors.SHINE, 0.9))
	for c in _badges:
		if frontier.is_hidden(c):
			continue
		var tier := Tiles.tier(world.get_tile(c))
		var bob := sin(_time * 2.0 + float(c.x)) * 1.2
		EconLockOverlay.draw_badge(self, c, tier, 1.0, 0.0, 10.0 + bob)

func _star(p: Vector2, s: float, col: Color) -> void:
	draw_line(p - Vector2(s, 0), p + Vector2(s, 0), col, 1.2)
	draw_line(p - Vector2(0, s), p + Vector2(0, s), col, 1.2)
	var d := s * 0.45
	draw_line(p - Vector2(d, d), p + Vector2(d, d), Color(col, col.a * 0.6), 0.8)
	draw_line(p - Vector2(d, -d), p + Vector2(d, -d), Color(col, col.a * 0.6), 0.8)
	draw_circle(p, 1.4, col)
