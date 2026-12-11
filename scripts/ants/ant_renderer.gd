class_name AntRenderer
extends MultiMeshInstance2D
## Draws every ColonyAnt of a colony in ONE draw call: a MultiMesh of quads whose body, legs,
## antennae and carried item are painted procedurally (side view) by ant_body.gdshader.
## The colony fills `buf` (STRIDE floats per ant) and calls commit(count) once per frame.

const FLOATS := 16            ## per instance: 8 transform + 4 colour + 4 custom
const QUAD := Rect2(-11.5, -8.5, 24.0, 13.5)  ## local box (side view: x = forward, y = toward the surface)

var buf := PackedFloat32Array()
var capacity := 0

func _init() -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = _make_quad()
	# instances move every frame: skip per-frame bounds, never cull the colony
	multimesh.custom_aabb = AABB(Vector3(-100000, -100000, -1), Vector3(200000, 200000, 2))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/ants/ant_body.gdshader")
	var sh: Array[Vector4] = []
	var sh2: Array[Vector4] = []
	var col: Array[Vector4] = []
	var gas: Array[Vector4] = []
	for i in AntCastes.COUNT:
		sh.append(AntCastes.SHAPE[i])
		sh2.append(AntCastes.SHAPE2[i])
		var c: Color = AntCastes.COLOR[i]
		col.append(Vector4(c.r, c.g, c.b, c.a))
		var g: Color = AntCastes.GASTER[i]
		gas.append(Vector4(g.r, g.g, g.b, g.a))
	var pal: Array[Vector4] = []
	for c: Color in AntCastes.CARRY_COLORS:
		pal.append(Vector4(c.r, c.g, c.b, c.a))
	mat.set_shader_parameter("c_shape", sh)
	mat.set_shader_parameter("c_shape2", sh2)
	mat.set_shader_parameter("c_col", col)
	mat.set_shader_parameter("c_gas", gas)
	mat.set_shader_parameter("carry_pal", pal)
	var sp: Color = AntCastes.SPECIES
	mat.set_shader_parameter("species", Vector3(sp.r, sp.g, sp.b))
	material = mat
	ensure_capacity(64)

func _make_quad() -> ArrayMesh:
	var r := QUAD
	var verts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func ensure_capacity(n: int) -> void:
	if n <= capacity:
		return
	capacity = maxi(n, capacity * 2)
	multimesh.instance_count = capacity
	buf.resize(capacity * FLOATS)

func commit(count: int) -> void:
	multimesh.visible_instance_count = count
	if count > 0:
		multimesh.buffer = buf
