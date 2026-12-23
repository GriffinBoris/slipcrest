extends "res://src/simulation/multiplayer/ride_sand.gd"

const Repair = preload("res://src/simulation/multiplayer/room_repair.gd")
var repair := Repair.new()
var contacts := preload("res://src/simulation/multiplayer/RoomContacts.cs").new()
var backlog: int:
	get: return contacts.Count
var peer_count: int:
	get: return contacts.Peers
	set(value): contacts.Peers = value


func _init(seed_value: int = 0):
	super(seed_value)
	stream.Repair = repair.patches


func clear_remote():
	contacts.ClearRemote()
	repair = Repair.new()
	stream.Repair = repair.patches


func collect() -> bool:
	contacts.Collect(stream, ticks)
	ticks += 1
	return ticks % STEPS == 0


func packet(build: PackedByteArray, pose: PackedByteArray, epoch: int, disabled: float) -> PackedByteArray:
	return contacts.Packet(build, pose, epoch, disabled)


func receive(data: PackedByteArray, start: int, center: Vector3):
	contacts.Receive(data, start, center)


func settle(dt: float, budget := 88):
	super.settle(dt, contacts.Budget(budget, not in_flight.is_empty(), pending_slopes))


func drain_contacts(focus: Vector3):
	repair.apply_rows(self, focus)
	contacts.Drain(soil, focus)
