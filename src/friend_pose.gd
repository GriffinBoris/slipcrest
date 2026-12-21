extends RefCounted

# Fixed little-endian words. Two u32s (schema + model, flags) then float32s for
# p, orientation quaternion, velocity, spin, controls, and one record per axle
# end (contact point, ejecta velocity, wheel state). Only local constants
# name properties. A packet carries no object IDs, strings or array lengths.
const Machine = preload("res://src/machine.gd")
const Sand = preload("res://src/sand.gd")
const MAGIC := 0x53435010
const CONTROL_WORD := 15
const LIMIT := 2. * Sand.PERIOD
const CONTROLS := {
	&"steer": Vector2(-.6, .6), &"bar_input": Vector2(-1., 1.),
	&"throttle": Vector2(-1., 1.), &"brake": Vector2(0., 1.),
	&"pitch_input": Vector2(-1., 1.), &"lean_input": Vector2(-1., 1.),
	&"tuck": Vector2(0., 1.), &"impact": Vector2(0., 1.),
	&"rpm": Vector2(0., 10400.), &"ride_time": Vector2(0., 1e7),
	&"air": Vector2(0., 45.), &"breakout": Vector2(0., 1.85),
	&"dust_load": Vector2(0., 1.), &"sand_work": Vector2(0., 1.6),
	&"skid": Vector2(0., 200.), &"rut_depth": Vector2(0., 12.),
	&"powerslide": Vector2(0., 1.), &"spinup": Vector2(0., 1.),
	&"front_hold": Vector2(0., 1.), &"climb_load": Vector2(0., 1.),
	&"boost": Vector2(0., 1.), &"gear_wait": Vector2(0., .155),
	&"surface_pulse": Vector2(0., 1.), &"side_load": Vector2(0., 1.5)
}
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
	data.encode_u32(4, flags)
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


static func apply(m: Machine, data: PackedByteArray, blend: float, stamp: bool) -> bool:
	var count := m.wheels.size()
	var first := CONTROL_WORD + CONTROLS.size()
	var stride := 6 + WHEEL.size()
	if data.size() != 4 * (first + stride * count) or data.decode_u32(0) != (MAGIC | m.kind):
		return false
	if not is_finite(blend) or blend < 0. or blend > 1.:
		return false
	var flags := data.decode_u32(4)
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
	if absf(p.x) > LIMIT or absf(p.z) > LIMIT or absf(p.y) > 768.:
		return false
	if absf(q.length_squared() - 1.) > .001 or velocity.length() > 130. or spin.length() > 50.:
		return false
	var clearance := p.y - m.sand.base(p.x, p.z)
	if clearance < -12. or clearance > 384. or not _ranges(f, CONTROL_WORD, CONTROLS):
		return false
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
			if h.distance_to(hub) > 2.25 or absf(h.y - m.sand.base(h.x, h.z)) > 12.:
				return false
		elif h != Vector3.ZERO or force != 0. or roost != Vector3.ZERO:
			return false

	# Commit only after every wheel passes. Snap across a respawn; never
	# draw a single trench from the old location to the new start.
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
		if stamp and old and w.contact and w.force > 10.:
			_track(m, w, hit, basis, weight)
		w.previous = hit
		if t < 1.:
			w.compression = lerpf(compression, w.compression, t)
			w.angle = wrapf(lerp_angle(angle, w.angle, t), -PI, PI)
	return true


static func _track(m: Machine, w: Machine.Tire, hit: Vector3, basis: Basis, weight: float):
	# 30 Hz snapshots span four simulation ticks. Sand.imprint declines
	# sweeps over 22 cells; subdivide at speed, never chase a missing packet
	# or a teleport with an unbounded number of samples.
	var distance := w.previous.distance_to(hit)
	if distance > 4.5 or (distance < .001 and w.slip < 1.):
		return
	var steps := maxi(4, ceili(distance / (20. * Sand.PITCH)))
	var dt := 1. / (30. * steps)
	var dir := basis.z.rotated(basis.y, w.steer)
	var tread := 3 if m.tire == 1 and w.front else m.tire
	var shear: float = [1., 1.44, .81, 1.][tread]
	var load := w.force / weight * shear / m.contact_area
	var power := 0.
	if not w.front and w.shear > 0. and not m.clutch_pressed:
		var effort := maxf(maxf(m.spinup, m.climb_load), maxf(m.front_hold, m.powerslide))
		power = (1. if m.digging else effort) * smoothstep(.19, .86, m.throttle)
	var last := w.previous
	for j in steps:
		var point := w.previous.lerp(hit, float(j + 1) / steps)
		var angle := w.angle - w.speed * dt * (steps - j)
		m.sand.imprint(
			point, last, w.width * m.footprint, load, w.slip, dt, angle, w.radius,
			w.speed, Vector2(dir.x, dir.z), w.shear, w.lateral_slip, w.loose, w.strike,
			w.caught, w.sink, power, tread
		)
		last = point
