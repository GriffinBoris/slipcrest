extends "res://src/ride_sand.gd"

# Four 120 Hz sweeps share a 30 Hz pose. The relay delivers each remote
# contact once. Local tire response never waits for a round trip.
var counts := PackedByteArray([0,0,0,0])
var cuts := PackedByteArray()
var strokes := []
var stroke_index := 0


func collect() -> bool:
	var count := mini(4, pending.size() / STRIDE)
	counts[ticks % STEPS] = count
	cuts.append_array(pending.slice(0, count * STRIDE))
	pending.clear()
	ticks += 1
	return ticks % STEPS == 0


func packet(build: PackedByteArray, pose: PackedByteArray, epoch: int, disabled: float) -> PackedByteArray:
	var frame := build.duplicate()
	frame.append(epoch & 255)
	frame.append(clampi(ceili(disabled * 30.), 0, 255))
	frame.append_array(counts)
	frame.append_array(pose)
	frame.append_array(cuts)
	cuts.clear()
	return frame


func receive(data: PackedByteArray, start: int, center: Vector3):
	if data.size() == start:
		return
	# Reuse the same bounds for LAN and internet. A pose may only mark
	# the sand near its wheels, even in a public session.
	# Validate in place. Nine four-wheelers used to allocate and copy
	# over 4,000 tiny byte arrays a second just for checking the stream.
	var focus := Vector2(center.x, center.z)
	var at := start
	var last_sweep := start
	for i in STEPS:
		var count := data[14 + i]
		if count > 4 or at + count * STRIDE > data.size():
			return
		if count:
			last_sweep = at
		for j in count:
			var pos := Vector2(data.decode_float(at), data.decode_float(at + 4))
			if pos.distance_squared_to(focus) > 144. or not valid_cut(data, at):
				return
			at += STRIDE
	if at != data.size():
		return
	if strokes.size() >= 512:
		strokes.pop_front()
		stroke_index = 0
	# Hold the immutable packet until its final sweep is applied.
	strokes.append([data, start, last_sweep])


func drain_contacts(focus: Vector3):
	# Bound catch-up after joining. Very distant tracks use fewer sweeps.
	var budget := 12
	var flush := strokes.size() > 18
	while budget > 0 and strokes:
		var batch: PackedByteArray = strokes[0][0]
		if stroke_index == 0:
			stroke_index = strokes[0][1]
			var point := Vector2(batch.decode_float(stroke_index), batch.decode_float(stroke_index+4))
			# Under load keep the last complete set of wheels. Sampling every
			# other contact would repeatedly omit one side of a four-wheeler.
			if flush or strokes.size() > 12 or point.distance_squared_to(Vector2(focus.x, focus.z)) > 160000.:
				stroke_index = strokes[0][2]
		while stroke_index < batch.size() and budget > 0:
			_cut(batch, stroke_index)
			stroke_index += STRIDE
			budget -= 1
		if stroke_index >= batch.size():
			stroke_index = 0
			strokes.pop_front()
