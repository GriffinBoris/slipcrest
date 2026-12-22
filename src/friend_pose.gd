extends RefCounted

# Fixed little-endian words. Two u32s (schema + model, flags) then float32s for
# p, orientation quaternion, velocity, spin, controls, and one record per axle
# end (contact point, ejecta velocity, wheel state). Only local constants
# name properties. A packet carries no object IDs, strings or array lengths.
const Machine = preload("res://src/machine.gd")
const Sand = preload("res://src/sand.gd")
# Keep the low nibble for the model. A pose also identifies the contact
# solver used for any attached sand sweeps, including historical room data.
const PREVIOUS_MAGIC := 0x53435020
const MAGIC := 0x53435030
const CONTROL_WORD := 15
const LIMIT := 2. * Sand.PERIOD
const ALTITUDE_LIMIT := 768.
const GROUND_TOLERANCE := 12.
const CONTROLS := {
	&"steer": Vector2(-.6, .6), &"bar_input": Vector2(-1., 1.),
	&"throttle": Vector2(-1., 1.), &"brake": Vector2(0., 1.),
	&"pitch_input": Vector2(-1., 1.), &"lean_input": Vector2(-1., 1.),
	&"tuck": Vector2(0., 1.), &"impact": Vector2(0., 1.),
	&"rpm": Vector2(0., 10400.), &"ride_time": Vector2(0., 1e7),
	&"air": Vector2(0., 45.), &"breakout": Vector2(0., 1.85),
	&"dust_load": Vector2(0., 1.), &"sand_work": Vector2(0., 1.6),
	&"skid": Vector2(0., 200.), &"rut_depth": Vector2(0., 2. * ALTITUDE_LIMIT),
	&"powerslide": Vector2(0., 1.), &"spinup": Vector2(0., 1.),
	&"front_hold": Vector2(0., 1.), &"climb_load": Vector2(0., 1.),
	&"boost": Vector2(0., 1.), &"gear_wait": Vector2(0., .155),
	&"surface_pulse": Vector2(0., 1.), &"side_load": Vector2(0., 1.5)
}
static var rut_word := CONTROL_WORD + CONTROLS.keys().find(&"rut_depth")
const WHEEL := {
	&"compression": Vector2(-.26, .35), &"angle": Vector2(-PI, PI),
	&"speed": Vector2(-46., 280.), &"force": Vector2(0., 120000.),
	&"shear": Vector2(-280., 280.), &"lateral_slip": Vector2(-200., 200.),
	&"sink": Vector2(0., .19), &"loose": Vector2(0., 1.),
	&"moisture": Vector2(0., 1.), &"caught": Vector2(0., 1.5),
	&"grit": Vector2(0., 1.), &"strike": Vector2(0., 1.)
}


static func encode(m: Machine) -> PackedByteArray:
	if (
		not m.basis.is_finite() or not m.basis.is_conformal()
		or absf(m.basis.determinant() - 1.) > .001
	):
		return PackedByteArray()
	var q := m.basis.get_rotation_quaternion()
	var flags := int(m.grounded and m.disabled <= 0.) | int(m.parked) << 1 | int(m.digging) << 2
	flags |= int(m.clutch_pressed) << 3
	var f := PackedFloat32Array([
		0., 0., m.p.x, m.p.y, m.p.z, q.x, q.y, q.z, q.w,
		m.v.x, m.v.y, m.v.z, m.spin.x, m.spin.y, m.spin.z
	])
	for field in CONTROLS:
		f.append(m[field])
	for i in m.wheels.size():
		var w: Machine.Tire = m.wheels[i]
		flags |= int(w.contact) << (4 + i)
		# Hit persists through jumps in the simulation, but no airborne
		# snapshot should carry an obsolete point from another location.
		var h := w.hit if w.contact else Vector3.ZERO
		f.append_array(PackedFloat32Array([h.x, h.y, h.z, w.roost.x, w.roost.y, w.roost.z]))
		for field in WHEEL:
			f.append(w[field])
	var data := f.to_byte_array()
	data.encode_u32(0, MAGIC | m.kind)
	# The two four-wheel poses with clock and transport headers already
	# use 1022 of 1024 bytes. Keep this spray/camera weight in the spare
	# second byte of the flags word. The top two bytes stay reserved.
	data.encode_u32(4, flags)
	data[5] = roundi(clampf(m.power_oversteer, 0., 1.) * 255.)
	return data


static func _vec(f: PackedFloat32Array, at: int) -> Vector3:
	return Vector3(f[at], f[at + 1], f[at + 2])


static func _ranges(f: PackedFloat32Array, at: int, fields: Dictionary) -> bool:
	for field in fields:
		var bounds: Vector2 = fields[field]
		if f[at] < bounds.x or f[at] > bounds.y:
			return false
		at += 1
	return true


static func byte_count(m: Machine) -> int:
	return 4 * (CONTROL_WORD + CONTROLS.size() + (6 + WHEEL.size()) * m.wheels.size())


static func apply(m: Machine, data: PackedByteArray, blend: float, check_only := false) -> bool:
	var count := m.wheels.size()
	var first := CONTROL_WORD + CONTROLS.size()
	var stride := 6 + WHEEL.size()
	if data.size() != 4 * (first + stride * count) or data.decode_u32(0) != (MAGIC | m.kind):
		return false
	if not is_finite(blend) or blend < 0. or blend > 1.:
		return false
	if data.decode_u16(6) != 0:
		return false
	var flags := data[4]
	if flags >= (16 << count) or (flags >= 16 and (flags & 3) != 1):
		return false
	var f := data.to_float32_array()
	for i in range(2, f.size()):
		if not is_finite(f[i]):
			return false
	var p := _vec(f, 2)
	var q := Quaternion(f[5], f[6], f[7], f[8])
	var velocity := _vec(f, 9)
	var spin := _vec(f, 12)
	if absf(p.x) > LIMIT or absf(p.z) > LIMIT or absf(p.y) > ALTITUDE_LIMIT:
		return false
	if absf(q.length_squared() - 1.) > .001 or velocity.length() > 130. or spin.length() > 50.:
		return false
	var clearance := p.y - m.sand.base(p.x, p.z)
	if clearance > 384. or not _ranges(f, CONTROL_WORD, CONTROLS):
		return false
	# Most packets can be checked against the survey alone. For a deep
	# cut, require corroboration by the receiving player's terrain.
	if clearance < -GROUND_TOLERANCE and p.y < m.sand.height(p.x, p.z) - GROUND_TOLERANCE:
		return false
	var depth_ok := f[rut_word] <= GROUND_TOLERANCE
	q = q.normalized()
	var basis := Basis(q)
	var weight := m.mass * Machine.G / count
	for i in count:
		var at := first + stride * i
		var w: Machine.Tire = m.wheels[i]
		var h := _vec(f, at)
		var roost := _vec(f, at + 3)
		if not _ranges(f, at + 6, WHEEL) or roost.length() > 40.:
			return false
		var compression := f[at + 6]
		var speed := f[at + 8]
		var force := f[at + 9]
		var sink := f[at + 12]
		if compression < -m.sag - .0001 or compression > m.travel + .0001:
			return false
		if speed > 75. / w.radius + .001 or force > 25. * weight + .1 or sink > w.radius * .39 + .0001:
			return false
		if flags & (16 << i):
			# A hit is computed one physics tick before the chassis pose.
			# Allow one tick of travel, tire radius and landing deflection.
			var hub := p + basis * (w.anchor + Vector3.UP * compression)
			if h.distance_to(hub) > 2.25:
				return false
			if absf(h.y - m.sand.base(h.x, h.z)) > GROUND_TOLERANCE:
				if absf(h.y - m.sand.height(h.x, h.z)) > GROUND_TOLERANCE:
					return false
			if not depth_ok and not w.front:
				depth_ok = f[rut_word] <= -m.sand.offset(h.x, h.z) + 2.25
		elif h != Vector3.ZERO or force != 0. or roost != Vector3.ZERO:
			return false

	if not depth_ok:
		return false
	if check_only:
		return true
	# Commit only after every wheel passes. Snap across a respawn.
	# Only the ordered contact stream is allowed to write to the sand.
	var reset := m.p.distance_to(p) > 8.
	var t := 1. if reset else blend
	m.p = p if t == 1. else m.p.lerp(p, t)
	m.basis = basis if t == 1. else Basis(m.basis.get_rotation_quaternion().slerp(q, t).normalized())
	m.v = velocity
	m.spin = spin
	m.grounded = bool(flags & 1)
	m.parked = bool(flags & 2)
	m.digging = bool(flags & 4)
	m.clutch_pressed = bool(flags & 8)
	m.power_oversteer = lerpf(m.power_oversteer, data[5] / 255., t)
	var index := CONTROL_WORD
	for field in CONTROLS:
		m[field] = f[index] if field == &"ride_time" else lerpf(m[field], f[index], t)
		index += 1
	for i in count:
		var w: Machine.Tire = m.wheels[i]
		var at := first + stride * i
		var hit := _vec(f, at)
		var old := w.contact and not reset
		w.contact = bool(flags & (16 << i))
		w.hit = w.hit.lerp(hit, t) if old and w.contact and t < 1. else hit
		w.roost = _vec(f, at + 3)
		w.steer = m.steer if w.front else 0.
		var angle := w.angle
		var compression := w.compression
		index = at + 6
		for field in WHEEL:
			w[field] = f[index]
			index += 1
		w.slip = absf(w.shear) + 1.27 * absf(w.lateral_slip) if w.contact else 0.
		w.previous = hit
		if t < 1.:
			w.compression = lerpf(compression, w.compression, t)
			w.angle = wrapf(lerp_angle(angle, w.angle, t), -PI, PI)
	return true
