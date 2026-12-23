extends RefCounted

# Bind a correction to the current room's elected sender and live world.
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Pose = preload("res://src/network/friend_pose.gd")
const CODE := 0xd3
const SIZE := 450
const BLOCK := 32
const STEP := BLOCK * Sand.PITCH
var patches := preload("res://src/simulation/multiplayer/PatchRepair.cs").new()
var source: int:
	get: return patches.Source
var origin: Vector2i:
	get: return patches.Origin
var change: Image:
	get: return patches.Change


func touch(at: Vector2, time: float):
	patches.Touch(at, time)


func extend(session, out: PackedByteArray):
	var room = session.room
	if not patches.Active or not session.peers or not room.seats or room.you != room.seats.keys().min():
		return
	var bed = session.ground
	var ids: Array = session.peers.keys()
	var target: Vector3 = session.peers[ids[patches.Sequence % ids.size()]].model.p
	var packet: PackedByteArray = patches.Extend(out, bed.tiles, bed.packing, target, bed.clock, Pose.MAGIC, CODE)
	if not packet.is_empty():
		out.clear()
		out.append_array(packet)


func receive(g, id: int, data: PackedByteArray):
	var room = g.session.room
	if data.size() != SIZE or data[49] != CODE or not room.seats or id != room.seats.keys().min() or id == room.you:
		return
	if data.decode_u32(50) != Pose.MAGIC:
		return
	var square := Vector2i(data.decode_s16(42), data.decode_s16(44))
	if not g.inside_area((Vector2(square) + Vector2(.5, .5)) * STEP):
		return
	var bed = g.sand
	patches.Receive(data, id, g.riders[0].p, bed.clock, bed.tiles, bed.packing)


func check_roster(seats: Dictionary):
	if source and not seats.has(source):
		patches.ForgetSource()


func apply_rows(bed, focus: Vector3):
	if not change:
		return
	var key := Vector2i(origin.x >> 7, origin.y >> 7)
	if patches.Ready(focus, bed.tiles.has(key)):
		patches.ApplyRows(bed.get_tile(key), bed.packing[key])
