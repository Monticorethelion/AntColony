class_name FluidRainView
extends Node2D
## Rain streaks over the visible area. Each drop falls until it reaches the ground or
## water surface of its column, then bursts into a couple of tiny splash droplets.
## Drawn as one triangle batch per frame.

var world: WorldData
var weather: FluidWeather
var max_drops := 700

var _pos := PackedVector2Array()
var _pace := RedrawPace.new()
var _vel := PackedVector2Array()
var _spl_pos := PackedVector2Array()
var _spl_vel := PackedVector2Array()
var _spl_life := PackedFloat32Array()
var _ground := PackedFloat32Array()   ## per column: y (px) where drops stop
var _rng := RandomNumberGenerator.new()
var _spawn_acc := 0.0

func setup(wd: WorldData, wx: FluidWeather) -> void:
	world = wd
	weather = wx
	_ground.resize(wd.width)
	_rng.seed = 3

func _visible_rect() -> Rect2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(xf * vr.position, (xf * vr.end) - (xf * vr.position))

var _wet := true

func _process(delta: float) -> void:
	if world == null:
		return
	if weather.intensity <= 0.0 and _pos.is_empty() and _spl_pos.is_empty():
		if _wet:   # one last redraw to wipe the final drops
			_wet = false
			queue_redraw()
		return
	_wet = true
	var ts := Tiles.TILE_SIZE
	var vis := _visible_rect()
	# ground line per column: first solid or noticeably wet cell from the top
	for x in world.width:
		var y := 0
		while y < world.height:
			var i := y * world.width + x
			if world.tiles[i] != Tiles.AIR or world.water[i] > 0.5:
				break
			y += 1
		var gy := y * ts
		if y < world.height and world.tiles[y * world.width + x] == Tiles.AIR:
			gy = (y + 1.0 - minf(world.water[y * world.width + x], 1.0)) * ts
		_ground[x] = gy
	# spawn
	var inten := weather.intensity
	_spawn_acc += delta * inten * 900.0
	var wind := weather.wind
	while _spawn_acc >= 1.0 and _pos.size() < max_drops:
		_spawn_acc -= 1.0
		var x := _rng.randf_range(vis.position.x - 80, vis.end.x + 40)
		var y := vis.position.y - _rng.randf_range(0, 120)
		_pos.append(Vector2(x, y))
		_vel.append(Vector2(wind * 260.0, _rng.randf_range(620, 820)))
	_spawn_acc = minf(_spawn_acc, 1.0)
	# move drops
	var i := 0
	while i < _pos.size():
		var p := _pos[i] + _vel[i] * delta
		var cx := clampi(int(p.x / ts), 0, world.width - 1)
		var dead := p.y > vis.end.y + 20 or p.x < 0 or p.x > world.width * ts
		if not dead and p.y >= _ground[cx]:
			dead = true
			if p.y < vis.end.y and _spl_pos.size() < 300:
				for k in 2:
					_spl_pos.append(Vector2(p.x, _ground[cx] - 1))
					_spl_vel.append(Vector2(_rng.randf_range(-50, 50), _rng.randf_range(-110, -50)))
					_spl_life.append(_rng.randf_range(0.15, 0.3))
		if dead:
			_pos.remove_at(i)
			_vel.remove_at(i)
			continue
		_pos[i] = p
		i += 1
	i = 0
	while i < _spl_pos.size():
		_spl_life[i] -= delta
		if _spl_life[i] <= 0.0:
			_spl_pos.remove_at(i)
			_spl_vel.remove_at(i)
			_spl_life.remove_at(i)
			continue
		_spl_vel[i] += Vector2(0, 600) * delta
		_spl_pos[i] += _spl_vel[i] * delta
		i += 1
	if _pace.live(not (_pos.is_empty() and _spl_pos.is_empty())):
		queue_redraw()

func _draw() -> void:
	if _pos.is_empty() and _spl_pos.is_empty():
		return
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var head := Color(0.85, 0.9, 1.0, 0.55)
	var tail := Color(0.75, 0.82, 0.95, 0.0)
	for k in _pos.size():
		var p := _pos[k]
		var v := _vel[k].normalized()
		var side := Vector2(-v.y, v.x) * 0.6
		var t := p - v * 14.0
		var b := pts.size()
		pts.append_array([t - side, t + side, p + side, p - side])
		cols.append_array([tail, tail, head, head])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	var sc := Color(0.85, 0.92, 1.0, 0.8)
	for k in _spl_pos.size():
		var p := _spl_pos[k]
		var b := pts.size()
		pts.append_array([p, p + Vector2(1.5, 0), p + Vector2(1.5, 1.5), p + Vector2(0, 1.5)])
		cols.append_array([sc, sc, sc, sc])
		idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
