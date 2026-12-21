extends RefCounted
# The host is the only physics writer. A client sends bounded controls,
# never its desired location, collision impulse, tow force or sand edits.
const Machine = preload("res://src/machine.gd")
const Pose = preload("res://src/friend_pose.gd")
const Tow = preload("res://src/tow.gd")
const ACTIONS := ["", "attach", "release", "reset", "restart", "shift_up", "shift_down"]
const MESSAGES := [
	"", "Tow strap attached  •  Ease onto the throttle", "Tow strap released",
	"Recover both vehicles first", "Land both vehicles to attach", "Move within 30 ft to attach",
	"Slow both vehicles below 3 mph", "Leave a little space between vehicles",
	"Tow strap snapped  •  Reconnect at rest", "Tow strap snapped  •  Pull more gently",
	"Tow strap released after crash", "Wait for the other rider to resume"
]
const META := 24
const CLOCK := 36 + 2 * META
const HEADER := CLOCK + 16
const INPUT_WINDOW := 12
const REST := [0., 0., 0., 0., 0., false]


static func sample(inputs: Array, assist: bool) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(6)
	for i in 5:
		out.encode_s8(i, roundi(clampf(inputs[i], -1., 1.) * 127.))
	out[5] = int(inputs[5]) | int(assist) << 1 | int(inputs.size() > 8 and inputs[8]) << 2
	return out


static func request(inputs: Array, assist: bool, action: int, serial: int, soil) -> PackedByteArray:
	var out := sample(inputs, assist)
	out.resize(16)
	out[6] = action
	out[7] = int(soil.missing)
	out.encode_u32(8, serial)
	out.encode_u32(12, soil.played)
	return out


static func controls(packet: PackedByteArray) -> Array:
	if packet.size() < 16 or packet[6] >= ACTIONS.size() or packet[7] > 1:
		return []
	var n := packet.size()
	if n != 16:
		if n < 26 or n > 20 + INPUT_WINDOW * 6 or (n - 20) % 6 or packet.decode_u32(16) < (n - 20) / 6:
			return []
		for i in range(20, n, 6):
			if not valid_sample(packet, i):
				return []
	return decode_sample(packet) if valid_sample(packet, 0) else []


static func valid_sample(packet: PackedByteArray, i: int) -> bool:
	return packet[i] <= 127 and packet[i + 1] <= 127 and packet[i + 5] <= 7


static func decode_sample(packet: PackedByteArray) -> Array:
	var inputs := []
	for i in 5:
		inputs.append(maxf(-1., packet.decode_s8(i) / 127.))
	inputs.append(bool(packet[5] & 1))
	inputs.append_array([Vector2.ZERO, false, bool(packet[5] & 4)])
	return inputs


static func _vec(out: PackedByteArray, i: int, v: Vector3):
	out.encode_half(i, v.x)
	out.encode_half(i + 2, v.y)
	out.encode_half(i + 4, v.z)


static func _read(data: PackedByteArray, i: int) -> Vector3:
	return Vector3(data.decode_half(i), data.decode_half(i + 2), data.decode_half(i + 4))


static func snapshot(pair: Array, tow: Tow, guest: PackedByteArray, serial: int, notice: int, reason: int, ack := 0, tick := 0) -> PackedByteArray:
	var out := PackedByteArray()
	out.append_array(guest)
	out.resize(HEADER)
	out.encode_u32(10, serial)
	out[14] = notice
	out[15] = reason
	out.encode_u32(CLOCK, ack)
	out.encode_u32(CLOCK + 4, tick)
	var driver: Machine = pair[1]
	var state := [driver.bog_level, driver.clutch, driver.settled_demand, driver.drift, driver.slide_control]
	for j in state.size():
		out[CLOCK + 8 + j] = roundi(clampf(state[j], 0., 1.) * 255.)
	out.encode_s8(CLOCK + 13, roundi(driver.stoppie * 127.))
	out[CLOCK + 14] = int(driver.rear_balance) | int(driver.flying) << 1
	out[CLOCK + 15] = roundi(clampf(driver.tow_load, 0., 1.) * 255.)
	if tow.attached:
		_vec(out, 16, tow.pins[0])
		_vec(out, 22, tow.pins[1])
		out.encode_half(28, tow.resting)
		out.encode_half(30, tow.pull)
		out.encode_half(32, tow.tension)
	for i in 2:
		var m: Machine = pair[i]
		var offset := 36 + i * META
		out[offset] = m.gear
		out[offset + 1] = int(m.bogged) | int(m.stunt == "Wheelie") << 1 | int(m.stunt == "Stoppie") << 2
		out.encode_half(offset + 2, m.disabled)
		out.encode_float(offset + 4, m.total)
		out.encode_half(offset + 8, m.best_air)
		out.encode_half(offset + 10, m.drift_angle())
		_vec(out, offset + 12, m.crash_velocity)
		_vec(out, offset + 18, m.crash_spin)
		out.append_array(Pose.encode(m))
	return out


static func _valid_meta(data: PackedByteArray, offset: int) -> bool:
	var disabled := data.decode_half(offset + 2)
	var total := data.decode_float(offset + 4)
	return (
		data[offset] in [1, 2, 3, 4, 5, 6] and data[offset + 1] <= 5
		and disabled >= -.02 and disabled <= 3.81 and total >= 0. and total <= 1e9
		and absf(data.decode_half(offset + 8)) <= 90. and absf(data.decode_half(offset + 10)) <= 3.15
		and _read(data, offset + 12).length() <= 200. and _read(data, offset + 18).length() <= 150.
	)


static func apply(pair: Array, tow: Tow, data: PackedByteArray, blend: float) -> bool:
	# Packets are always host first. Render slots are always local first.
	if data.size() < HEADER or data[15] >= MESSAGES.size():
		return false
	var length := data.decode_half(28)
	var force := data.decode_half(30)
	var strain := data.decode_half(32)
	if not (length >= 0. and length <= 20. and force >= 0. and force <= Tow.MAX_FORCE and strain >= 0. and strain <= 1.):
		return false
	var pieces := []
	var cursor := HEADER
	for i in 2:
		var m: Machine = pair[1 - i]
		var end := cursor + Pose.byte_count(m)
		if end > data.size() or not _valid_meta(data, 36 + i * META) or not (_read(data, 16 + 6 * i).length() <= 3.):
			return false
		var part := data.slice(cursor, end)
		if not Pose.apply(m, part, blend, true):
			return false
		pieces.append(part)
		cursor = end
	if cursor != data.size():
		return false
	for i in 2:
		var m: Machine = pair[1 - i]
		Pose.apply(m, pieces[i], blend)
		var at := 36 + i * META
		m.gear = data[at]
		m.bogged = bool(data[at + 1] & 1)
		m.stunt = ["", "Wheelie", "Stoppie"][data[at + 1] >> 1]
		m.disabled = data.decode_half(at + 2)
		m.total = data.decode_float(at + 4)
		m.best_air = data.decode_half(at + 8)
		m.slip_angle = data.decode_half(at + 10)
		m.slide_control = 1. if m.slip_angle > 0. else 0.
		m.crash_velocity = _read(data, at + 12)
		m.crash_spin = _read(data, at + 18)
		m.crash_yaw = atan2(m.basis.z.x, m.basis.z.z)
	var driver: Machine = pair[0]
	driver.engine_omega = driver.rpm / Machine.RPM_PER_RAD
	driver.bog_level = data[CLOCK + 8] / 255.
	driver.clutch = data[CLOCK + 9] / 255.
	driver.settled_demand = data[CLOCK + 10] / 255.
	driver.drift = data[CLOCK + 11] / 255.
	driver.slide_control = data[CLOCK + 12] / 255.
	driver.stoppie = data.decode_s8(CLOCK + 13) / 127.
	driver.rear_balance = bool(data[CLOCK + 14] & 1)
	driver.flying = bool(data[CLOCK + 14] & 2)
	driver.tow_load = data[CLOCK + 15] / 255.
	if driver.parked:
		driver.rest = driver.p
	if length > 0.:
		tow.attached = true
		tow.pair = pair.duplicate()
		tow.pins[0] = _read(data, 22)
		tow.pins[1] = _read(data, 16)
		tow.resting = length
		tow.pull = force
		tow.tension = strain
	elif tow.attached:
		tow.release()
	return true
