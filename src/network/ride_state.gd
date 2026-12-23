extends RefCounted
# The host is the only physics writer. A client sends bounded controls,
# never its desired location, collision impulse, tow force or sand edits.
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Pose = preload("res://src/network/friend_pose.gd")
const Tow = preload("res://src/simulation/vehicles/tow.gd")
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
const Codec = preload("res://src/network/RideCodec.cs")
const REST := [0., 0., 0., 0., 0., false]


static func sample(inputs: Array, assist: bool) -> PackedByteArray:
	return Codec.Sample(inputs, assist)


static func request(inputs: Array, assist: bool, action: int, serial: int, soil) -> PackedByteArray:
	return Codec.Request(inputs, assist, action, serial, soil.missing, soil.played)


static func controls(packet: PackedByteArray) -> Array:
	return Codec.Controls(packet, ACTIONS.size())


static func decode_sample(packet: PackedByteArray) -> Array:
	return Codec.Decode(packet)


static func snapshot(pair: Array, tow: Tow, guest: PackedByteArray, serial: int, notice: int,
		reason: int, ack := 0, tick := 0) -> PackedByteArray:
	var host: Machine = pair[0]
	var driver: Machine = pair[1]
	if not Pose.valid_basis(host.basis) or not Pose.valid_basis(driver.basis):
		return PackedByteArray()
	return Codec.Snapshot(host.physics, driver.physics, host.basis.get_rotation_quaternion(),
		driver.basis.get_rotation_quaternion(), Pose.MAGIC, guest, serial, notice, reason, ack, tick,
		tow.strap if tow.attached else null, tow.pins[0], tow.pins[1])


static func apply(pair: Array, tow: Tow, data: PackedByteArray, blend: float) -> bool:
	# Network order is host first. Local view slots are driver first.
	var driver: Machine = pair[0]
	var host: Machine = pair[1]
	if not Codec.Apply(driver.physics, host.physics, driver.sand.soil, host.sand.soil,
			Pose.MAGIC, data, blend, MESSAGES.size(), Tow.MAX_FORCE, tow.strap, tow.pins):
		return false
	if data.decode_half(28) > 0.:
		tow.attached = true
		tow.pair = pair.duplicate()
	elif tow.attached:
		tow.release()
	return true
