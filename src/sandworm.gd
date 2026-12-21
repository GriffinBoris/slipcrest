extends RefCounted
# One local predator per rider. Before breach it follows a velocity estimate.
# The locked parabola is also the pose source for replays and remote viewers.
const Machine = preload("res://src/machine.gd")
const TRACK := -4.8
const LOCK := -1.1
const BITE := 1.8
const END := 5.35
const SPAN := 46.
const TRAIL := 48.
const NET_SIZE := 316
const MAGIC := 0x315752ff # reserved non-vehicle frame, never retained as a cut
var age := -7.
var start := Vector3.ZERO
var strike := Vector3.ZERO
var lead := Vector3.ZERO
var scale := 1.
var side := 1.
var caught := false
var attacks := 0
var rng := RandomNumberGenerator.new()


func _init():
	rng.randomize()


func reset(delay := 2.):
	age = TRACK - delay
	caught = false
	lead = Vector3.ZERO


static func path(a: Vector3, b: Vector3, size: float, u: float) -> Vector3:
	# Below the surface, continue on the tangent rather than stretching
	# the tail as it feeds into the arc.
	var f := clampf(u, 0., 1.)
	var rise := f * (1. - f) + (u - f) * (1. - 2. * f)
	return a.lerp(b, u) + Vector3.UP * size * (1.75 + 63. * rise)


static func tangent(a: Vector3, b: Vector3, size: float, u: float) -> Vector3:
	return b - a + Vector3.UP * size * 63. * (1. - 2. * clampf(u, 0., 1.))


func track(m: Machine, dt: float):
	var v := Vector3(m.v.x, 0., m.v.z).limit_length(55.)
	lead = lead.lerp(v, 1. - exp(-dt * 4.5))
	var heading := Vector3(m.basis.z.x, 0., m.basis.z.z).normalized()
	if heading.is_zero_approx():
		heading = Vector3.BACK
	if lead.length() > 3.:
		heading = lead.normalized()
	var flank := Vector3.UP.cross(heading)
	strike = m.p + lead * (BITE - LOCK)
	strike.y = m.sand.height(strike.x, strike.z)
	start = strike + (heading * .84 + flank * .543 * side) * SPAN
	start.y = clampf(m.sand.height(start.x, start.z), strike.y - 14., strike.y + 14.)


func tick(m: Machine, dt: float) -> bool:
	if m.disabled > 0. and age < 0.:
		reset(5.)
		return false
	if age < TRACK:
		# Tire shear and a loaded engine draw the next hunter sooner.
		var noise := clampf(m.sand_work * .48 + absf(m.throttle) * .52, 0., 1.)
		age += dt * (.82 + 1.18 * noise)
		if age < TRACK:
			return false
		side = -side
		scale = rng.randf_range(.9, 1.16)
		lead = Vector3(m.v.x, 0., m.v.z)
		attacks += 1
	else:
		age += dt
	if age < LOCK:
		track(m, dt)
	elif age > END:
		reset(rng.randf_range(13., 24.))
	elif age > BITE - .31 and age < BITE + .16 and not caught and m.disabled <= 0.:
		var center := path(start, strike, scale, age / BITE)
		if center.distance_squared_to(m.p) < pow(5.3 * scale, 2.):
			caught = true
			var kick := (strike - start).normalized()
			m.breach_hit(kick)
			return true
	return false


func snapshot() -> Array:
	if age < TRACK or age > END:
		return []
	return [age, start, strike, scale]


func encode() -> PackedByteArray:
	# A separate pose-only frame leaves terrain and older vehicle decoders intact.
	var data := PackedByteArray()
	data.resize(NET_SIZE)
	data.encode_u32(0, MAGIC)
	data.encode_float(4, age)
	if age >= TRACK:
		data.encode_float(8, scale)
		for axis in 3:
			data.encode_float(12 + axis * 4, start[axis])
			data.encode_float(24 + axis * 4, strike[axis])
	return data


static func decode(data: PackedByteArray, origin: Vector3) -> Array:
	if data.size() != NET_SIZE or data.decode_u32(0) != MAGIC:
		return []
	var t := data.decode_float(4)
	var size := data.decode_float(8)
	if not (t >= TRACK and t <= END and size >= .85 and size <= 1.2):
		return []
	var a := Vector3(data.decode_float(12), data.decode_float(16), data.decode_float(20))
	var b := Vector3(data.decode_float(24), data.decode_float(28), data.decode_float(32))
	if not a.is_finite() or not b.is_finite() or b.distance_to(origin) > 500.:
		return []
	var dist := Vector2(a.x - b.x, a.z - b.z).length()
	if absf(dist - SPAN) > 1. or absf(a.y - b.y) > 15.:
		return []
	return [t, a, b, size]
