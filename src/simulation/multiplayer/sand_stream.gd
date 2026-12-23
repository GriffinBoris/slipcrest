extends RefCounted

# Poses may skip frames. Terrain must never skip or stamp a batch twice.
const RideSand = preload("res://src/simulation/multiplayer/ride_sand.gd")
var channel := preload("res://src/simulation/multiplayer/SandChannel.cs").new()
var sent: int:
	get: return channel.Sent
	set(value): channel.Sent = value
var played: int:
	get: return channel.Played
var missing: bool:
	get: return channel.Missing


func receive(number: int, batch: PackedByteArray) -> bool:
	return channel.Receive(number, batch)


func pump(s: RideSand, dt: float) -> bool:
	return channel.Pump(s.soil, dt, s.storm, s.fronts, s.sky_offset, s.world_seed)


func drain(s: RideSand, budget := 16) -> bool:
	return channel.Drain(s.soil, budget, s.storm, s.fronts, s.sky_offset, s.world_seed)


func acknowledge(s: RideSand, number: int, gap: bool):
	channel.Acknowledge(s.stream, number, gap)


func _emit(link, surface: RideSand, number: int):
	var payload := PackedByteArray()
	payload.resize(4)
	payload.encode_u32(0, number)
	payload.append_array(surface.history[number])
	link.send(link.SOIL, payload)


func flush(link, surface: RideSand, now: int):
	var udp: bool = link.socket != null
	var retry: int = channel.BeginSend(udp, now)
	if retry:
		_emit(link, surface, retry)
	for i in 6:
		if surface.batches <= sent or not link.can_send_soil():
			break
		var number: int = channel.Next(udp)
		if not number:
			break
		_emit(link, surface, number)
		if link.phase.is_empty():
			break
