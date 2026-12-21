extends RefCounted
# Save only changed terrain. The base dunes are regenerated from the seed.
# Stage a complete replacement before renaming it over the last good file.
const Sand = preload("res://src/sand.gd")
const MAGIC := 0x53435401
const KEEP := 8
const LIMIT := 16 * 1024 * 1024
var marks := []
var saved_edits := -1
var saved_at := -1.
var saved_seed := -1
var directory: String


func _init(profile: String):
	directory = profile.get_basename() + "-tracks"


func path_for(seed_value: int) -> String:
	return directory.path_join("%06d.sct" % seed_value)


func _block(file: FileAccess, bytes: PackedByteArray):
	_compressed(file, bytes.size(), bytes.compress(FileAccess.COMPRESSION_ZSTD))


func _compressed(file: FileAccess, size: int, data: PackedByteArray):
	file.store_32(size)
	file.store_32(data.size())
	file.store_32(hash(data))
	file.store_buffer(data)


func _encoded(file: FileAccess, count: int, cap: int) -> PackedByteArray:
	var length := file.get_32()
	var check := file.get_32()
	if count < 1 or count > cap or length < 1 or length > cap + 4096:
		return PackedByteArray()
	if length > file.get_length() - file.get_position():
		return PackedByteArray()
	var data := file.get_buffer(length)
	if hash(data) != check:
		return PackedByteArray()
	return data


func save(world: Sand, anchors: Array) -> bool:
	if (
		saved_seed == world.world_seed and saved_edits == world.edits
		and saved_at == world.clock and marks == anchors
	):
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
		flying.append([p.pos, p.velocity, p.amount, p.spread, p.update, p.age, p.moisture, p.bounced])
	# Oldest first. Cold records already have the exact on-disk encoding.
	var keys := world.archived.keys() + world.tiles.keys()
	var fronts := []
	for fan in world.slides:
		fronts.append([
			fan.position, fan.direction, fan.speed, fan.strength, fan.width, fan.age,
			fan.last, fan.duration, fan.transport, fan.undercut
		])
	var wind := []
	for record in world.lanes:
		wind.append([record.key, record.stamp, record.strip])
	var state := [
		world.grains.state, world.release_time, fronts, wind, world.lane, world.local_lane,
		world.grouped, world.busy
	]
	var info := var_to_bytes([world.clock, anchors, keys, world.queue.slice(world.cursor), flying, state])
	if info.size() > LIMIT:
		f.close()
		DirAccess.remove_absolute(stage)
		return false
	f.store_32(MAGIC)
	f.store_32(world.world_seed)
	_block(f, info)
	for key in keys:
		_compressed(f, world.patch_bytes(key), world.encoded_patch(key))
		if f.get_error() != OK:
			break
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	if not ok or DirAccess.rename_absolute(stage, path) != OK:
		DirAccess.remove_absolute(stage)
		return false
	saved_edits = world.edits
	saved_at = world.clock
	saved_seed = world.world_seed
	marks = anchors.duplicate(true)
	# Keep only the most recently saved deserts.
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
	var header_size := f.get_32()
	var encoded := _encoded(f, header_size, LIMIT)
	if encoded.is_empty():
		return false
	var info := encoded.decompress(header_size, FileAccess.COMPRESSION_ZSTD)
	if info.size() != header_size:
		return false
	var data = bytes_to_var(info)
	if not data is Array or data.size() not in [5, 6] or not data[0] is float or not is_finite(data[0]):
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
	var substrate := {}
	var archived := {}
	var legacy_cold := {}
	var cold_bytes := 0
	var cold_count: int = maxi(0, data[2].size() - world.resident_limit)
	for key in data[2]:
		if not key is Vector2i or tiles.has(key) or archived.has(key):
			return false
		var count := f.get_32()
		if count != Sand.BLOCK_BYTES and count != Sand.LEGACY_BYTES:
			return false
		var block := _encoded(f, count, count)
		if block.is_empty():
			return false
		var raw := block.decompress(count, FileAccess.COMPRESSION_ZSTD)
		if raw.size() != count:
			return false
		if archived.size() < cold_count:
			if count == Sand.LEGACY_BYTES:
				legacy_cold[key] = true
			cold_bytes += block.size()
			if cold_bytes > Sand.MAX_COLD_BYTES:
				return false
			archived[key] = block
		else:
			var layers := Sand.images(raw)
			tiles[key] = layers[0]
			packing[key] = layers[1]
			substrate[key] = layers[2]
	if f.get_position() != f.get_length():
		return false
	var airborne: Array[Sand.Parcel] = []
	for item in data[4]:
		if (
			not item is Array
			or item.size() not in [6, 8]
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
		if item.size() == 8:
			if (not item[6] is float or not is_finite(item[6]) or item[6] < .0
				or item[6] > 1. or not item[7] is bool):
				return false
			p.moisture = item[6]
			p.bounced = item[7]
		airborne.append(p)
	for cell in data[3]:
		if not cell is Vector2i:
			return false
	# Five-field files from earlier versions have no live slope fronts.
	var slides: Array[Sand.Slough] = []
	if data.size() == 6:
		var state = data[5]
		if (not state is Array or state.size() not in [6, 8] or not state[0] is int
			or not state[1] is float or not is_finite(state[1]) or not state[2] is Array
			or state[2].size() > Sand.MAX_FRONTS or not state[3] is Array
			or state[3].size() > Sand.RESIDENT or not state[4] is int or not state[5] is int):
			return false
		if state[4] < 0 or state[4] > Sand.RESIDENT or state[5] < 0 or state[5] >= 50:
			return false
		if state.size() == 8 and (not state[6] is bool or not state[7] is bool):
			return false
		for v in state[2]:
			if (not v is Array or v.size() != 10 or not v[0] is Vector2 or not v[1] is Vector2
				or not v[0].is_finite() or not v[1].is_finite() or not v[9] is bool):
				return false
			for k in range(2, 9):
				if not v[k] is float or not is_finite(v[k]):
					return false
			var fan := Sand.Slough.new()
			fan.position = v[0]
			fan.direction = v[1]
			fan.speed = v[2]
			fan.strength = v[3]
			fan.width = v[4]
			fan.age = v[5]
			fan.last = v[6]
			fan.duration = v[7]
			fan.transport = v[8]
			fan.undercut = v[9]
			slides.append(fan)
		for row in state[3]:
			if (not row is Array or row.size() != 3 or not row[0] is Vector2i
				or not row[1] is float or not is_finite(row[1]) or not row[2] is int
				or row[2] < 0 or row[2] >= Sand.TILE):
				return false
		world.grains.state = state[0]
		world.release_time = state[1]
	world.slides = slides
	world.archived = archived
	world.legacy_cold = legacy_cold
	world.cold_bytes = cold_bytes
	world.tiles = tiles
	world.packing = packing
	world.substrate = substrate
	world.revision += 1
	world.clock = data[0]
	world.sample_air()
	world.in_flight = airborne
	for p in airborne:
		world.tossed += p.amount
	for cell in data[3]:
		world.wake(cell)
	world.resume_wind()
	if data.size() == 6:
		for row in data[5][3]:
			var record: Sand.WindPatch = world.records.get(row[0])
			if record:
				record.stamp = row[1]
				record.strip = row[2]
		world.lane = data[5][4]
		world.local_lane = data[5][5]
		# The queue above already holds the exact pending cell keys. Wait
		# until it is restored before coalescing new slope work again.
		if data[5].size() == 8:
			world.grouped = data[5][6]
			world.busy = data[5][7]
	marks = data[1]
	saved_seed = world.world_seed
	saved_edits = world.edits
	saved_at = world.clock
	return true
