extends RefCounted
# Save only changed terrain. The base dunes are regenerated from the seed.
# Stage a complete replacement before renaming it over the last good file.
const Sand = preload("res://src/simulation/terrain/sand.gd")
const MAGIC := 0x53435401
const KEEP := 8
const Archive = preload("res://src/storage/TrailArchive.cs")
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
	Archive.Block(file, bytes)


func save(world: Sand, anchors: Array) -> bool:
	if (
		saved_seed == world.world_seed and saved_edits == world.edits
		and saved_at == world.clock and marks == anchors
	):
		return true
	if world.tiles.is_empty() and anchors.is_empty():
		return true
	if not Archive.Save(path_for(world.world_seed), MAGIC, world.world_seed, world.soil, anchors, KEEP):
		return false
	saved_edits = world.edits
	saved_at = world.clock
	saved_seed = world.world_seed
	marks = anchors.duplicate(true)
	return true


func restore(world: Sand) -> bool:
	saved_seed = -1
	saved_at = -1.
	marks.clear()
	var path := path_for(world.world_seed)
	if not FileAccess.file_exists(path):
		return true
	var restored = Archive.Restore(path, MAGIC, world.world_seed, world.soil)
	if restored == null:
		return false
	world.revision += 1
	world.sample_air()
	marks = restored
	saved_seed = world.world_seed
	saved_edits = world.edits
	saved_at = world.clock
	return true
