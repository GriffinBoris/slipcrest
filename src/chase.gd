extends Camera3D
var heading := 0.
var look := 0.
var elevation := 0.
var focus := Vector3.ZERO
var initialized := false
var mode := 0
var slot := 0
var rear := false
var slope := 0.
var slot_aspect := 1.7778
var shake := true
var pull_view := 0.
var head_travel := 0.
var head_lean := 0.
var partner_offset := Vector3.ZERO


func follow(m, dt: float, orbit: Vector2, look_back: bool, fall = null, partner = null) -> void:
	if m.digging and not partner and mode != 2 and orbit.length() < .1:
		orbit = Vector2(.34, -.26)
	var dir: Vector3 = m.basis.z
	var speed: float = m.v.length()
	var path := Vector3(m.v.x, 0, m.v.z).normalized()
	if (not m.grounded or m.disabled > 0.) and speed > 5.:
		dir = path
	var rail: bool = m.caged()
	var yaw := atan2(dir.x, dir.z)
	var down: bool = m.disabled > 0.
	# Show the second chassis and both ends of the strap at walking speed.
	# Hand back the regular chase view on launch, orbit input or release.
	var frame_pair := 0.
	if partner and not down and not look_back and mode == 0:
		var separation: Vector3 = partner.p - m.p
		frame_pair = (
			(1. - smoothstep(3., 11., speed)) * (1. - smoothstep(8., 13., separation.length()))
		)
		frame_pair *= 1. - smoothstep(.02, .25, orbit.length())
		if frame_pair > 0.:
			partner_offset = separation
	if not initialized:
		pull_view = frame_pair
	pull_view = lerpf(pull_view, frame_pair, 1. - exp(-dt * 6.))
	var fall_blend := 0.
	if down:
		var elapsed: float = m.CRASH_TIME - m.disabled
		fall_blend = smoothstep(.0, .61, elapsed)
		# Keep the horizon and travel direction steady as the wreck rotates.
		if fall != null:
			yaw = fall.heading - fall.flank * .76 * fall_blend
			orbit.x *= 1. - fall_blend
		else:
			yaw = heading
		look_back = false
	if not initialized:
		heading = yaw
	heading = lerp_angle(heading, yaw, 1. - exp(-dt * (5.3 if not m.grounded else 8.6)))
	look = lerpf(look, -orbit.x * 2.71, 1. - exp(-dt * 8.))
	elevation = lerpf(elevation, orbit.y * 1.6, 1. - exp(-dt * 7.))
	rear = look_back
	var facing := Basis(Vector3.UP, heading + look + (PI if rear else 0.)).z
	var wide := mode == 1
	var helmet: bool = mode == 2 and not rear and not m.disabled > 0.
	# Each player can hide only their own head in helmet mode.
	cull_mask = 1 | (2 << slot) | (8 << (1 - slot))
	if not helmet:
		cull_mask |= 8 << slot
	near = .064 if helmet else .119
	far = 5400.
	keep_aspect = Camera3D.KEEP_HEIGHT
	var normal := smoothstep(.0, 42., speed)
	var blend := 1. if not initialized else 1. - exp(-dt * 15.)
	var desired: Vector3 = m.p
	if fall != null:
		desired = desired.lerp(fall.center(), smoothstep(.0, .19, fall.age))
	focus = focus.lerp(desired, blend)
	focus.x = desired.x
	focus.z = desired.z
	var split_factor := clampf(1.5 / slot_aspect, 1., 1.34)
	if helmet:
		var eye := Vector3(0, .735, .012) if rail else Vector3(0, .952, -.062)
		if m.kind == m.UTV:
			eye = Vector3(.342, .857, .011)
		elif m.kind == m.TRUCK:
			eye = Vector3(.38, .849, .102)
		# Seat load compresses the rider after a landing. Use only the
		# sprung motion, never add vibration in reduced-motion mode.
		var load := clampf(m.v.y * .002 - m.impact * .049 - m.surface_pulse * .017, -.06, .042)
		head_travel = lerpf(head_travel, load, 1. - exp(-dt * 11.)) if initialized and shake else 0.
		head_lean = (
			lerpf(head_lean, clampf(-m.spin.y * .071, -.072, .072), 1. - exp(-dt * 7.))
			if initialized and shake
			else 0.
		)
		position = m.p + m.basis * (eye + Vector3(head_lean, head_travel, 0.))
		var ahead := (
			facing
			+ (
				Vector3.UP
				* clampf(dir.y * .92 - (.224 if rail else .309) - elevation * .23, -.94, .54)
			)
		)
		look_at(position + ahead, Vector3.UP)
		rotate_z(head_lean * .55)
		fov = 88. if slot_aspect < 2. else 72.
	else:
		var back: float = (6.12 if wide else 4.02) + .66 * normal
		var vertical: float = (2.13 if wide else 1.48) + .36 * normal + elevation
		if rail:
			back += 2.22 if m.kind == m.TRUCK else 1.38
			vertical += .58 if m.kind == m.TRUCK else .39
		back += 1.63 * fall_blend
		vertical += .78 * fall_blend
		var forecast: Vector3 = desired + facing * 9.
		var gradient: float = (
			(m.sand.base(forecast.x, forecast.z) - m.sand.base(desired.x, desired.z)) / 9.
		)
		slope = lerpf(slope, clampf(gradient, -.52, .44), 1. - exp(-dt * 5.))
		if slot_aspect > 2.4:
			back *= 1.20
		var pos := focus - facing * back + Vector3.UP * (vertical - slope * back * .55)
		var target := focus + Vector3.UP * (.44 + slope * .95) + facing * 1.15
		target = target.lerp(focus + Vector3.UP * .15, fall_blend)
		if pull_view > .001 and not rear and not wide:
			var mid := focus + partner_offset * .45 + Vector3.UP * .15
			var angle := 1.07 if partner_offset.dot(m.basis.z) < 0. else -.65
			var ray := Basis(Vector3.UP, angle) * facing
			var arm := (3.25 + partner_offset.length() * .54) * clampf(1.34 / slot_aspect, 1., 1.4)
			pos = pos.lerp(mid - ray * arm + Vector3.UP * 2.15, pull_view)
			target = target.lerp(mid, pull_view)
		# Sweep the boom to prevent the camera passing through a crest.
		for i in range(1, 10):
			var t := i / 9.
			var probe := target.lerp(pos, t)
			var floor_y: float = m.sand.height(probe.x, probe.z)
			pos.y += maxf(0., (floor_y + .41 - probe.y) / t)
		if shake:
			pos.y += .073 * sin(m.ride_time * 41.) * m.impact
		position = pos
		look_at(target, Vector3.UP)
		fov = (57. + normal * 8.) * split_factor if slot_aspect < 2.4 else 40. + normal * 4.
	initialized = true
