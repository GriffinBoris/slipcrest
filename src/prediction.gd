extends RefCounted
# Tick numbers always belong to the guest. The host returns the last input
# it actually simulated, independently of packet and terrain sequence numbers.
const Machine = preload("res://src/machine.gd")
const State = preload("res://src/ride_state.gd")
const DT := 1. / 120.
const MAX_LEAD := 24
var seq := 0
var ack := 0
var host_tick := 0
var pending := {}
var newest_input := 0
var history: Array[PackedByteArray] = []
var elapsed := 0.
var lead := 0.
var shift := [Vector3.ZERO, Vector3.ZERO]
var rotation := [Quaternion.IDENTITY, Quaternion.IDENTITY]
var stored := []


func reset_body():
	history.clear()
	pending.clear()
	elapsed = 0.
	lead = 0.
	for i in 2:
		shift[i] = Vector3.ZERO
		rotation[i] = Quaternion.IDENTITY


# Overlapping tails survive loss or frame coalescing without resending
# a one-shot command or accepting positions from the client.
func append_history(packet: PackedByteArray):
	if history.is_empty():
		return
	packet.resize(20)
	packet.encode_u32(16, seq)
	for i in range(maxi(0, history.size() - State.INPUT_WINDOW), history.size()):
		packet.append_array(history[i])


func receive(packet: PackedByteArray):
	if packet.size() == 16:
		return
	var newest := packet.decode_u32(16)
	var first := newest - (packet.size() - 20) / 6 + 1
	if newest <= newest_input:
		return
	newest_input = newest
	# Bound both input lag and work after a hitch. Never fast-forward host
	# physics, even if a peer sends absurdly large jumps in its clock.
	for k in pending.keys():
		if k < newest - State.INPUT_WINDOW + 1:
			pending.erase(k)
	for tick in range(maxi(ack + 1, first), newest + 1):
		var at := 20 + (tick - first) * 6
		pending[tick] = packet.slice(at, at + 6)


func consume(m: Machine, previous: Array, paused: bool) -> Array:
	if pending.is_empty():
		return previous
	if paused:
		ack = pending.keys().max()
		pending.clear()
		return State.REST
	ack = ack + 1 if pending.has(ack + 1) else pending.keys().min()
	var sample: PackedByteArray = pending[ack]
	pending.erase(ack)
	m.air_assist = bool(sample[5] & 2)
	return State.decode_sample(sample)


func _drive(m: Machine, sample: PackedByteArray):
	if m.disabled > 0.:
		_project(m, DT)
		return
	var a := State.decode_sample(sample)
	m.clutch_pressed = a[8] and m.manual
	m.air_assist = bool(sample[5] & 2)
	# RideSand rejects speculative stamps. Retain the last authoritative
	# ejection velocity while solving the guest's suspension and drivetrain.
	var jets := []
	for w in m.wheels:
		jets.append(w.roost)
	m.predicting = true
	m.step(DT, a[0], a[1], a[2], a[3], a[4], a[5])
	m.predicting = false
	for j in jets.size():
		if m.wheels[j].contact:
			m.wheels[j].roost = jets[j]


func _project(m: Machine, dt: float):
	var delta := m.v * dt
	m.p += delta
	var speed := m.spin.length()
	if speed > .001:
		m.basis = (Basis(m.spin / speed, speed * dt) * m.basis).orthonormalized()
	for wheel in m.wheels:
		if wheel.contact:
			wheel.hit += delta
		wheel.angle = wrapf(wheel.angle + wheel.speed * dt, -PI, PI)


func step(pair: Array, inputs: Array, assist: bool, ready: bool):
	seq += 1
	var sample := State.sample(inputs, assist)
	history.append(sample)
	if history.size() > MAX_LEAD:
		history.pop_front()
	if not ready or elapsed >= MAX_LEAD * DT:
		return
	elapsed += DT
	_drive(pair[0], sample)
	if elapsed <= .125:
		_project(pair[1], DT)
	for i in 2:
		var decay := exp(-DT * (12. + minf(18., shift[i].length() * 6.)))
		shift[i] *= decay
		rotation[i] = Quaternion.IDENTITY.slerp(rotation[i], decay).normalized()


func reconcile(pair: Array, tow, data: PackedByteArray, continuous: bool) -> bool:
	var confirmed := data.decode_u32(State.CLOCK)
	var tick := data.decode_u32(State.CLOCK + 4)
	if confirmed > seq or confirmed < ack or tick < host_tick:
		return false
	var old := []
	for i in 2:
		var m: Machine = pair[i]
		old.append([m.p + shift[i], rotation[i] * m.basis.get_rotation_quaternion(), m.disabled > 0.])
	if not State.apply(pair, tow, data, 1.):
		return false
	ack = confirmed
	host_tick = tick
	elapsed = 0.
	var count := mini(seq - ack, history.size()) if tick else 0
	# An uninterrupted connection supplies an estimate of round-trip
	# delay in physics ticks. Smooth it so packet jitter cannot change the
	# remote rider's projection horizon by a whole frame on every update.
	var target := minf(count * DT, .125)
	lead = lerpf(lead, target, .18) if continuous else target
	for j in range(history.size() - count, history.size()):
		_drive(pair[0], history[j])
	if lead > 0.:
		_project(pair[1], lead)
	for i in 2:
		var m: Machine = pair[i]
		var delta: Vector3 = old[i][0] - m.p
		var smooth_pose: bool = continuous and delta.length() < 6. and old[i][2] == (m.disabled > 0.)
		shift[i] = delta if smooth_pose else Vector3.ZERO
		rotation[i] = (old[i][1] * m.basis.get_rotation_quaternion().inverse()).normalized() if smooth_pose else Quaternion.IDENTITY
	return true


# The camera, tires, dust and tow endpoints see the same correction.
# Never feed a display offset back into the next suspension solve.
func present(pair: Array):
	for i in 2:
		var m: Machine = pair[i]
		var hits := []
		for w in m.wheels:
			hits.append(w.hit)
			if w.contact:
				w.hit += shift[i]
		stored.append([m.p, m.basis, hits])
		m.p += shift[i]
		m.basis = Basis(rotation[i]) * m.basis


func restore(pair: Array):
	for i in 2:
		var m: Machine = pair[i]
		m.p = stored[i][0]
		m.basis = stored[i][1]
		for j in m.wheels.size():
			m.wheels[j].hit = stored[i][2][j]
	stored.clear()
