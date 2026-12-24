class_name SaveCodec
## Turns live values into plain data for a save, and back. Ants and beetles are nodes, so a save holds
## their number instead (["@ref", n]); a random generator is kept as its seed and state. Other nodes,
## callables and anything freed cannot be stored and are left out.

const SKIP := &"@skip"

## refs: Object -> its number in the save.
static func pack(v: Variant, refs := {}) -> Variant:
	match typeof(v):
		TYPE_OBJECT:
			if not is_instance_valid(v):
				return SKIP
			if v is RandomNumberGenerator:
				return ["@rng", v.seed, v.state]
			return ["@ref", refs[v]] if refs.has(v) else SKIP
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return SKIP
		TYPE_ARRAY:
			return _each(v, func(x: Variant) -> Variant: return pack(x, refs))
		TYPE_DICTIONARY:
			return _pairs(v, func(x: Variant) -> Variant: return pack(x, refs))
	if typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
		return v.duplicate()   # packed arrays are shared by reference; the copy costs nothing until one side changes
	return v

## objs: number in the save -> Object.
static func unpack(v: Variant, objs := {}) -> Variant:
	match typeof(v):
		TYPE_ARRAY:
			if v.size() == 2 and typeof(v[0]) == TYPE_STRING and v[0] == "@ref":
				return objs.get(v[1], SKIP)
			return _each(v, func(x: Variant) -> Variant: return unpack(x, objs))
		TYPE_DICTIONARY:
			return _pairs(v, func(x: Variant) -> Variant: return unpack(x, objs))
	return v

static func is_skip(v: Variant) -> bool:
	return typeof(v) == TYPE_STRING_NAME and v == SKIP

static func _each(a: Array, f: Callable) -> Array:
	var out: Array = []
	if a.is_typed() and a.get_typed_builtin() != TYPE_OBJECT:
		out = Array([], a.get_typed_builtin(), &"", null)   # keep Array[Vector2i] and friends typed
	for x: Variant in a:
		var y: Variant = f.call(x)
		if not is_skip(y):
			out.append(y)
	return out

static func _pairs(d: Dictionary, f: Callable) -> Dictionary:
	var out := {}
	for k: Variant in d:
		var kk: Variant = f.call(k)
		var vv: Variant = f.call(d[k])
		if not is_skip(kk) and not is_skip(vv):
			out[kk] = vv
	return out

## The named variables of an object, as plain data.
static func grab(o: Object, names: Array, refs := {}) -> Dictionary:
	var out := {}
	for n: String in names:
		var v: Variant = pack(o.get(n), refs)
		if not is_skip(v):
			out[n] = v
	return out

## Every variable the object's own script declares, except `skip`.
static func own_vars(o: Object, skip: Array) -> Array:
	var out := []
	for p: Dictionary in o.get_property_list():
		if (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and not skip.has(p.name):
			out.append(p.name)
	return out

## Put saved variables back. One the game no longer has, or whose type changed, is passed over.
static func put(o: Object, vars: Dictionary, objs := {}) -> void:
	for n: String in vars:
		if not n in o:
			continue
		var cur: Variant = o.get(n)
		var v: Variant = vars[n]
		if cur is RandomNumberGenerator:
			if v is Array and v.size() == 3:
				cur.seed = v[1]
				cur.state = v[2]
			continue
		v = unpack(v, objs)
		if is_skip(v):
			continue
		if cur is Array and v is Array:
			cur.assign(v)   # (keeps a typed array typed)
		elif cur is Dictionary and v is Dictionary:
			cur.clear()
			cur.merge(v)
		elif cur == null or typeof(cur) == typeof(v) or (cur is Object and v == null) or (_is_num(cur) and _is_num(v)):
			o.set(n, v)

static func _is_num(v: Variant) -> bool:
	return v is int or v is float
