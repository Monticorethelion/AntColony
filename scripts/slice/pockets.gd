class_name SlicePockets
extends Node2D
## The main world's sealed pockets (SliceWorld.pockets): hidden hollows lined with their band's riches,
## each one a DigCaveBreach (seal painted as earth, burns away with a flood of light when broken into).
## A pocket opens the moment a tile touching it is dug, from any side. Far-off pockets are not processed
## (their teaser glints only matter on screen), so a dozen of them cost nothing.
## Add this node right after the main cave (the seals must sit over the terrain but under the ants) and
## `lights` above the ants, like the main cave's light.

signal opened(label: String, at: Vector2, heart: bool)

var world: WorldData
var breaches: Array[DigCaveBreach] = []
var infos: Array[Dictionary] = []
var lights: Node2D
var _edge := {}       ## solid cell touching a pocket -> pocket index
var _t := 0.0

func setup(wd: WorldData, terrain: TerrainView, pockets: Array[Dictionary]) -> void:
	world = wd
	lights = Node2D.new()
	lights.name = "PocketLights"
	_terrain = terrain
	for p in pockets:
		add(p)
	wd.tile_dug.connect(_on_dug)

var _terrain: TerrainView

## One more sealed pocket (the deep world adds them as its rows are generated). Returns its breach.
func add(p: Dictionary) -> DigCaveBreach:
	var i := breaches.size()
	var b := DigCaveBreach.new()
	add_child(b)
	var none: Array[Vector2i] = []
	b.setup(world, _terrain, p["hollow"], none, p.get("disguise", {}))
	if lights != null:
		lights.add_child(b.light)
	breaches.append(b)
	infos.append(p)
	for c: Vector2i in p["hollow"]:
		for d: Vector2i in JobsSystem.N8:   # diagonal too: the nav lets ants slip through corners
			if not p["hollow"].has(c + d):
				_edge[c + d] = i
	b.process_mode = Node.PROCESS_MODE_DISABLED   # woken when near the screen (_process)
	b.light.visible = false
	return b

func _on_dug(c: Vector2i, _old: int) -> void:
	if not _edge.has(c):
		return
	var i: int = _edge[c]
	var b := breaches[i]
	if b.is_open:
		return
	b.process_mode = Node.PROCESS_MODE_INHERIT
	b.open(WorldData.cell_to_pos(c))
	opened.emit(str(infos[i].get("label", "")), b.center(), bool(infos[i].get("heart", false)))

## An open cell that is still part of an unbroken pocket (reads as solid ground).
func is_sealed(c: Vector2i) -> bool:
	for b in breaches:
		if not b.is_open and b.bounds.has_point(c) and b.contains(c):
			return true
	return false

## The pocket a cell belongs to (-1 if none).
func index_of(c: Vector2i) -> int:
	for i in breaches.size():
		if breaches[i].bounds.has_point(c) and breaches[i].contains(c):
			return i
	return -1

func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.3
	# only pockets near the screen animate (glints, light shafts); the rest sleep
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var view := Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end).grow(240.0)
	for b in breaches:
		var r := Rect2(Vector2(b.bounds.position) * Tiles.TILE_SIZE, Vector2(b.bounds.size) * Tiles.TILE_SIZE)
		var near := view.intersects(r)
		var busy := b.is_open and b.t_open >= 0.0 and b.t_open < 6.0
		b.process_mode = Node.PROCESS_MODE_INHERIT if (near or busy) else Node.PROCESS_MODE_DISABLED
		b.light.visible = near or busy
