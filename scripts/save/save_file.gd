class_name SaveFile
## The colony's save on disk: one file, the one before it as a fallback, and rules for bad files.
##   <name>.save        the last good save
##   <name>.prev.save   the save before it (used when the last one is damaged)
##   <name>.tmp         a save being written; it only becomes <name>.save once it is complete
##   <name>.bad-*.save  a save the game could not use, set aside, never deleted
## Layout: 4 bytes "ANTC", version (u32), size of the unpacked data (u32), SHA-256 of the packed
## data (32 bytes), then the packed data (Zstandard over var_to_bytes, which cannot hold objects).

const VERSION := 1              ## raise it when an older game could not read the new data
const MAGIC := 0x43544E41       ## "ANTC"
const HEAD := 44
const MAX_RAW := 256 * 1024 * 1024

enum { OK_, MISSING, DAMAGED, NEWER }

static func path_of(name: String) -> String:
	return "user://%s.save" % name

static func prev_of(name: String) -> String:
	return "user://%s.prev.save" % name

static func pack(data: Dictionary, version := VERSION) -> PackedByteArray:
	var raw := var_to_bytes(data)
	var body := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.resize(12)
	out.encode_u32(0, MAGIC)
	out.encode_u32(4, version)
	out.encode_u32(8, raw.size())
	out.append_array(_sum(body))
	out.append_array(body)
	return out

## {state, data}: data is filled only when state is OK_. The header is read before anything else, so a
## newer game's file is never unpacked.
static func unpack(b: PackedByteArray) -> Dictionary:
	if b.size() <= HEAD or b.decode_u32(0) != MAGIC:
		return {"state": DAMAGED}
	if b.decode_u32(4) > VERSION:
		return {"state": NEWER}
	var body := b.slice(HEAD)
	var size := b.decode_u32(8)
	if _sum(body) != b.slice(12, HEAD) or size <= 0 or size > MAX_RAW:
		return {"state": DAMAGED}
	var data: Variant = bytes_to_var(body.decompress(size, FileAccess.COMPRESSION_ZSTD))
	return {"state": OK_, "data": data} if data is Dictionary else {"state": DAMAGED}

static func _sum(b: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(b)
	return h.finish()

## Write a save: the new file is complete on disk before it takes the old one's place. Safe to call
## from a worker thread. Returns false when it could not be written (the old save is still there).
static func write(name: String, data: Dictionary) -> bool:
	var tmp := "user://%s.tmp" % name
	var b := pack(data)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(b)
	f.flush()
	var good := f.get_error() == OK
	f.close()
	if not good or FileAccess.get_file_as_bytes(tmp).size() != b.size():
		return false
	if FileAccess.file_exists(path_of(name)) and not _move(path_of(name), prev_of(name)):
		return false
	return _move(tmp, path_of(name))

## Read the last save, else the one before it. A file that cannot be used is set aside.
## {data: Dictionary ({} = none), bad: state of the first file set aside (OK_ = none)}
## usable (optional): (data) -> bool, a last check that the data fits this game.
static func read(name: String, usable := Callable()) -> Dictionary:
	var bad := OK_
	for p: String in [path_of(name), prev_of(name)]:
		if not FileAccess.file_exists(p):
			continue
		var r := unpack(FileAccess.get_file_as_bytes(p))
		if r.state == OK_ and usable.is_valid() and not bool(usable.call(r.data)):
			r = {"state": DAMAGED}
		if r.state == OK_:
			return {"data": r.data, "bad": bad}
		if bad == OK_:
			bad = r.state
		_set_aside(name, p)
	return {"data": {}, "bad": bad}

## The save read() just gave could not be put into the game after all.
static func reject(name: String) -> void:
	_set_aside(name, path_of(name) if FileAccess.file_exists(path_of(name)) else prev_of(name))

static func _set_aside(name: String, p: String) -> void:
	_move(p, "user://%s.bad-%d%s.save" % [name, int(Time.get_unix_time_from_system()), "-prev" if p == prev_of(name) else ""])

## Throw the run away (the player started a new colony).
static func erase(name: String) -> void:
	for p: String in [path_of(name), prev_of(name), "user://%s.tmp" % name]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

static func _move(from: String, to: String) -> bool:
	return DirAccess.rename_absolute(from, to) == OK
