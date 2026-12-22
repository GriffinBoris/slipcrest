extends Camera3D
var heading := 0.
var look := 0.
var elevation := 0.
var focus := Vector3.ZERO
var initialized := false
var mode := 0
var slot := 0
var rear := false
var grade := Vector3.ZERO
var slot_aspect := 1.7778
var shake := true
var pull_view := 0.
var breach := 0.
var head_travel := 0.
var previous_speed := 0.
var surge := 0.
var head_lean := 0.
var partner_offset := Vector3.ZERO


# Filter the slope in world space. Orbit and rear view can then sample the
# incline in their own direction without waiting for a filter to reverse.
func travel_angle(m, dt: float, facing: Vector3, planar: Vector3) -> float:
	var speed := planar.length()
	var path := planar.normalized()
	var rise: float = m.v.y / maxf(5., speed)
	var target := path * rise * smoothstep(1., 5., speed)
	# Blend into the landing face shortly before touchdown. An airborne
	# rider still climbing a launch should never look down its far side.
	var weight := 1. if m.grounded else 0.
	var at: Vector3 = m.p + planar * .075
	if not m.grounded and m.v.y < 0.:
		const LEAD := .18
		at = m.p + m.v * LEAD
		at.y -= .5 * m.G * LEAD * LEAD
		var gap: float = at.y - m.com - m.sand.base(at.x, at.z)
		weight = 1. - smoothstep(-1.2, 1.2, gap)
	if weight > 0.:
		var n: Vector3 = m.sand.support(at.x, at.z)
		var plane := Vector3(-n.x, 0., -n.z) / maxf(.5, n.y)
		if m.grounded:
			# Give the actual climb rate more weight as speed rises.
			plane += path * (rise - plane.dot(path)) * .66 * smoothstep(3., 13., speed)
		target = target.lerp(plane, weight)
	target = target.limit_length(.82)
	if initialized:
		var filtered := grade.lerp(target, 1. - exp(-dt * 8.))
		grade = grade.move_toward(filtered, dt * 1.14)
	else:
		grade = target
	var tilt := atan(grade.dot(facing))
	return maxf(-.25, tilt * .55) if tilt < 0. else tilt


func follow(m, dt: float, orbit: Vector2, look_back: bool, fall = null, partner = null) -> void:
	if m.digging and not partner and mode != 2 and orbit.length() < .1:
		orbit = Vector2(.34, -.26)
	var dir: Vector3 = m.basis.z
	var speed: float = m.v.length()
	var planar := Vector3(m.v.x, 0., m.v.z)
	var rail: bool = m.caged()
	var forward: float = planar.dot(dir)
	if initialized and shake and dt > 0. and m.grounded and m.disabled <= 0.:
		var load := clampf((forward - previous_speed) / (dt * 12.), -1., 1.)
		surge = lerpf(surge, load, 1. - exp(-dt * 5.))
	else:
		surge = move_toward(surge, 0., dt * 4.) if initialized and shake else 0.
	previous_speed = forward
	var yaw := atan2(dir.x, dir.z)
	# The projected nose changes direction at vertical. Steer the camera
	# with travel through tricks and keep its heading on a vertical hop.
	if not m.grounded or absf(dir.y) > .86 or m.basis.y.y < .25:
		if planar.length_squared() > 4.:
			yaw = atan2(planar.x, planar.z)
		elif initialized:
			yaw = heading
	elif maxf(m.slide_control, m.power_oversteer) > 0. and mode != 2:
		# Look along the slide so the rider can see both the exit and the
		# rear wheel stepping out. The helmet stays aligned with the bars.
		yaw = lerp_angle(yaw, atan2(planar.x, planar.z), .58 * maxf(m.slide_control, m.power_oversteer))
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
		look = 0.
		elevation = 0.
	heading = lerp_angle(heading, yaw, 1. - exp(-dt * (5.3 if not m.grounded else 8.6)))
	look = lerpf(look, -orbit.x * 2.71, 1. - exp(-dt * 8.))
	elevation = lerpf(elevation, orbit.y * 1.6, 1. - exp(-dt * 7.))
	rear = look_back
	var facing := Basis(Vector3.UP, heading + look + (PI if rear else 0.)).z
	var wide := mode == 1
	var helmet: bool = mode == 2 and not rear and not m.disabled > 0.
	# Each player can hide their own helmet, shoulders and upper arms in helmet mode.
	cull_mask = 1 | (2 << slot) | (8 << (1 - slot))
	if not helmet:
		cull_mask |= 8 << slot
	near = .064 if helmet else .119
	far = 7000.
	keep_aspect = Camera3D.KEEP_HEIGHT
	var normal := smoothstep(.0, 42., speed)
	var blend := 1. if not initialized else 1. - exp(-dt * 15.)
	var desired: Vector3 = m.p
	if fall != null:
		desired = desired.lerp(fall.center(), smoothstep(.0, .19, fall.age))
	# Carry sustained vertical motion through the suspension filter, so
	# rising fast doesn't leave the camera aim behind the rider.
	if initialized and not down:
		focus.y += m.v.y * dt * smoothstep(1., 5., absf(m.v.y))
	focus = focus.lerp(desired, blend)
	focus.x = desired.x
	focus.z = desired.z
	var split_factor := clampf(1.5 / slot_aspect, 1., 1.34)
	var tilt := travel_angle(m, dt, facing, planar) * (1. - fall_blend)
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
		position = m.p + m.basis * (eye + Vector3(head_lean, head_travel, -.043 * surge))
		var nose: float = 0. if not m.grounded and speed > 5. else dir.y
		var ahead := (
			facing
			+ (
				Vector3.UP
				* clampf(nose * .92 - (.224 if rail else .309) - elevation * .23, -.94, .54)
			)
		)
		look_at(position + ahead, Vector3.UP)
		rotate_z(head_lean * .55)
		fov = 88. if slot_aspect < 2. else 72.
	else:
		var back: float = (6.12 if wide else 4.02) + .66 * normal + .28 * surge
		var vertical: float = (2.13 if wide else 1.48) + .36 * normal + elevation
		if rail:
			back += 2.22 if m.kind == m.TRUCK else 1.38
			vertical += .58 if m.kind == m.TRUCK else .39
		# Give the arc headroom while preserving rider control of orbit and yaw.
		var frame := breach * (1. - smoothstep(.02,.27,orbit.length())) if not rear and shake else 0.
		back += 3.4 * frame
		back += 1.63 * fall_blend
		vertical += .78 * fall_blend
		if slot_aspect > 2.4:
			back *= 1.28
		# Rotate the entire boom around the rider. Taking a climb should
		# pitch the lens up without moving the machine out of frame.
		var along := facing * cos(tilt) + Vector3.UP * sin(tilt)
		var up := Vector3.UP * cos(tilt) - facing * sin(tilt)
		var climb := smoothstep(.0, .25, tilt)
		var pos := focus - along * back + up * (vertical - .18 * climb)
		var target := focus + up * (.44 + .11 * climb) + along * 1.15
		target += up * ((vertical + 1.26) * frame)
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
		fov += surge * 1.6
		fov = lerpf(fov, maxf(fov, 83. if slot_aspect < 2.4 else 66.), frame)
	initialized = true


# The rider stays in focus. Close lenses have a finite depth of field,
# while the normal ride view must leave the next dune legible.
func portrait(subject: float):
	if subject <= 0.:
		attributes = null
		return
	if not attributes:
		attributes = CameraAttributesPractical.new()
	var lens: CameraAttributesPractical = attributes
	var close := 1.-smoothstep(1.7,3.9,subject)
	lens.dof_blur_far_enabled = true
	lens.dof_blur_far_distance = subject+lerpf(1.14,.34,close)
	lens.dof_blur_far_transition = lerpf(19.,4.7,close)
	lens.dof_blur_near_enabled = true
	lens.dof_blur_near_distance = maxf(.12,subject*.64)
	lens.dof_blur_near_transition = .57*subject
	lens.dof_blur_amount = .056+.116*close
