extends RefCounted
# Save only changed terrain. The base dunes are regenerated from the seed.
# Stage a complete replacement before renaming it over the last good file.
const Sand = preload("res://src/sand.gd")
const MAGIC := 0x53435401
const CELLS := Sand.TILE * Sand.TILE
const KEEP := 3
const LIMIT := 16 * 1024 * 1024
var marks := []
var saved_at := -1.
var saved_seed := -1
var directory: String


func _init(profile: String):
	directory = profile.get_basename() + "-tracks"


func path_for(seed_value: int) -> String:
	return directory.path_join("%06d.sct" % seed_value)


func _block(file: FileAccess, bytes: PackedByteArray):
	var data := bytes.compress(FileAccess.COMPRESSION_ZSTD)
	file.store_32(bytes.size())
	file.store_32(data.size())
	file.store_32(hash(data))
	file.store_buffer(data)


func _read(file: FileAccess, cap: int) -> PackedByteArray:
	var count := file.get_32()
	var length := file.get_32()
	var check := file.get_32()
	if count < 1 or count > cap or length < 1 or length > cap + 4096:
		return PackedByteArray()
	if length > file.get_length() - file.get_position():
		return PackedByteArray()
	var data := file.get_buffer(length)
	if hash(data) != check:
		return PackedByteArray()
	return data.decompress(count, FileAccess.COMPRESSION_ZSTD)


func save(world: Sand, anchors: Array) -> bool:
	if saved_seed == world.world_seed and saved_at == world.clock and marks == anchors:
		return true
	if world.tiles.is_empty() and anchors.is_empty():
		return true
	var folder := ProjectSettings.globalize_path(directory)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	var path := ProjectSettings.globalize_path(path_for(world.world_seed))
	var stage := path + ".tmp"
	var f := FileAccess.open(stage, FileAccess.WRITE)
	if not f:
		return false
	# Save moving material, too. A pause during a burnout must not remove
	# the volume that has just been thrown out of the hole.
	var flying := []
	for p in world.in_flight:
		flying.append([p.pos, p.velocity, p.amount, p.spread, p.update, p.age])
	var keys := world.tiles.keys()
	var info := var_to_bytes([world.clock, anchors, keys, world.queue.slice(world.cursor), flying])
	if info.size() > LIMIT:
		f.close()
		DirAccess.remove_absolute(stage)
		return false
	f.store_32(MAGIC)
	f.store_32(world.world_seed)
	_block(f, info)
	for key in keys:
		var height: Image = world.tiles[key]
		var density: Image = world.packing[key]
		var record := height.get_data()
		record.append_array(density.get_data())
		_block(f, record)
		if f.get_error() != OK:
			break
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	if not ok or DirAccess.rename_absolute(stage, path) != OK:
		DirAccess.remove_absolute(stage)
		return false
	saved_at = world.clock
	saved_seed = world.world_seed
	marks = anchors.duplicate(true)
	# Keep only this game's three most recently saved deserts.
	var older := []
	for name in DirAccess.get_files_at(folder):
		if name.length() != 10 or not name.ends_with(".sct") or not name.left(6).is_valid_int():
			continue
		var item := folder.path_join(name)
		if item != path:
			older.append(item)
	older.sort_custom(
		func(a, b): return FileAccess.get_modified_time(a) > FileAccess.get_modified_time(b)
	)
	for i in range(KEEP - 1, older.size()):
		DirAccess.remove_absolute(older[i])
	return true


# Call on a freshly seeded sandbox. Never apply a partial file.
func restore(world: Sand) -> bool:
	saved_seed = -1
	saved_at = -1.
	marks.clear()
	var path := path_for(world.world_seed)
	if not FileAccess.file_exists(path):
		return true
	var f := FileAccess.open(path, FileAccess.READ)
	if not f or f.get_32() != MAGIC or f.get_32() != world.world_seed:
		return false
	var info := _read(f, LIMIT)
	if info.is_empty():
		return false
	var data = bytes_to_var(info)
	if not data is Array or data.size() != 5 or not data[0] is float or not is_finite(data[0]):
		return false
	for i in range(1, 5):
		if not data[i] is Array:
			return false
	if data[1].size() > 2 or data[2].size() > Sand.MAX_TILES:
		return false
	for a in data[1]:
		if not a is Array or a.size() != 2 or not a[0] is Vector2 or not a[1] is float:
			return false
		if not a[0].is_finite() or not is_finite(a[1]):
			return false
	var tiles := {}
	var packing := {}
	for key in data[2]:
		if not key is Vector2i or tiles.has(key):
			return false
		var raw := _read(f, 5 * CELLS)
		if raw.size() != 5 * CELLS:
			return false
		tiles[key] = Image.create_from_data(
			Sand.TILE, Sand.TILE, false, Image.FORMAT_RF, raw.slice(0, 4 * CELLS)
		)
		packing[key] = Image.create_from_data(
			Sand.TILE, Sand.TILE, false, Image.FORMAT_R8, raw.slice(4 * CELLS)
		)
	if f.get_position() != f.get_length():
		return false
	var airborne: Array[Sand.Parcel] = []
	for item in data[4]:
		if (
			not item is Array
			or item.size() != 6
			or not item[0] is Vector3
			or not item[1] is Vector3
		):
			return false
		if (
			not item[2] is float
			or not item[3] is Vector2
			or not item[4] is float
			or not item[5] is float
		):
			return false
		var p := Sand.Parcel.new()
		p.pos = item[0]
		p.velocity = item[1]
		p.amount = item[2]
		p.spread = item[3]
		p.update = item[4]
		p.age = item[5]
		airborne.append(p)
	for cell in data[3]:
		if not cell is Vector2i:
			return false
	world.tiles = tiles
	world.packing = packing
	world.revision += 1
	world.clock = data[0]
	world.sample_air()
	world.in_flight = airborne
	for p in airborne:
		world.tossed += p.amount
	for cell in data[3]:
		world.wake(cell)
	world.resume_wind()
	marks = data[1]
	saved_seed = world.world_seed
	saved_at = world.clock
	return true
