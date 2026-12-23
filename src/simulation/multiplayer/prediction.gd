extends RefCounted
# Tick numbers always belong to the guest. The host returns the last input
# it actually simulated, independently of packet and terrain sequence numbers.
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const State = preload("res://src/network/ride_state.gd")
const MAX_LEAD := 24
var timeline := preload("res://src/simulation/multiplayer/InputTimeline.cs").new()
var ack: int:
	get: return timeline.Ack
var host_tick: int:
	get: return timeline.HostTick
var landscape


func reset_body():
	timeline.ResetBody()


# Overlapping tails survive loss or frame coalescing without resending
# a one-shot command or accepting positions from the client.
func append_history(packet: PackedByteArray):
	packet.append_array(timeline.Tail())


func receive(packet: PackedByteArray):
	timeline.Receive(packet)


func consume(m: Machine, previous: Array, paused: bool) -> Array:
	var sample: PackedByteArray = timeline.Consume(paused)
	if sample.is_empty():
		return previous
	if paused:
		return State.REST
	m.air_assist = bool(sample[5] & 2)
	return State.decode_sample(sample)


func step(pair: Array, inputs: Array, assist: bool, ready: bool):
	timeline.Step(pair[0].physics, pair[1].physics, pair[0].sand.soil, landscape,
			State.sample(inputs, assist), ready)


func reconcile(pair: Array, tow, data: PackedByteArray, continuous: bool) -> bool:
	if data.size() < State.CLOCK + 8:
		return false
	var confirmed := data.decode_u32(State.CLOCK)
	var tick := data.decode_u32(State.CLOCK + 4)
	if not timeline.Capture(pair[0].physics, pair[1].physics, confirmed, tick):
		return false
	if not State.apply(pair, tow, data, 1.):
		return false
	timeline.Reconcile(pair[0].physics, pair[1].physics, pair[0].sand.soil, landscape,
			confirmed, tick, continuous)
	return true


func present(pair: Array):
	timeline.Present(pair[0].physics, pair[1].physics)


func restore(pair: Array):
	timeline.Restore(pair[0].physics, pair[1].physics)
