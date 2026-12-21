extends RefCounted

# Poses may skip frames. Terrain must never skip or stamp a batch twice.
const RideSand = preload("res://src/ride_sand.gd")
var inbox := {}
var sent := 0
var acked := 0
var played := 0
var retransmit := 0
var retry_at := 0
var missing := false
var allowance := 6.
var last := -1
var cursor := 0
var credit := 0.


func receive(number: int, batch: PackedByteArray) -> bool:
	if number <= played or inbox.has(number):
		return true
	if number > played + RideSand.WINDOW or not RideSand.valid(batch):
		return false
	inbox[number] = batch
	return true


# Keep a few ticks in reserve between 30 Hz batches. A long frame or
# network burst repays its backlog gradually, never all in one upload.
func pump(surface: RideSand, dt: float) -> bool:
	var ahead := inbox.size() * RideSand.STEPS - surface.ticks % RideSand.STEPS
	var rate := 1. + clampf((ahead - 6.) * .035, -.15, .65)
	credit = minf(8., credit + dt / RideSand.DT * rate)
	var budget := floori(credit)
	credit -= budget
	return drain(surface, budget)


func drain(surface: RideSand, budget := 16) -> bool:
	if surface.authority or surface.applied != played:
		return false
	for i in budget:
		var data: PackedByteArray = inbox.get(played + 1, PackedByteArray())
		if data.is_empty():
			break
		cursor = surface.replay_step(data, cursor)
		if cursor == data.size():
			cursor = 0
			played += 1
			inbox.erase(played)
	missing = not inbox.is_empty() and not inbox.has(played + 1)
	return true


func acknowledge(surface: RideSand, number: int, gap: bool):
	if number < acked or number > sent:
		return
	if number > acked:
		retransmit = 0
		retry_at = 0
		while acked < number:
			acked += 1
			surface.history.erase(acked)
	missing = gap


func _emit(link, surface: RideSand, number: int):
	var payload := PackedByteArray()
	payload.resize(4)
	payload.encode_u32(0, number)
	payload.append_array(surface.history[number])
	link.send(link.SOIL, payload)


func flush(link, surface: RideSand, now: int):
	# Native WebSockets already guarantee order. On UDP a gap asks for the
	# oldest missing batch immediately, with a timer for a lost final packet.
	if link.socket and sent > acked and not retry_at:
		retry_at = now + 200
	if link.socket and sent > acked and now >= retransmit and (missing or now >= retry_at):
		_emit(link, surface, acked + 1)
		retransmit = now + 85
		retry_at = now + 200
		missing = false
	if last >= 0:
		allowance = minf(10., allowance + (now - last) * .032)
	last = now
	for i in 6:
		if surface.batches <= sent or not link.can_send_soil():
			break
		if not link.socket:
			if allowance < 1.:
				break
			allowance -= 1.
		sent += 1
		_emit(link, surface, sent)
		if link.phase.is_empty():
			break
