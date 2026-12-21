extends MultiMeshInstance3D
# Two populations share one tyre impulse. Dense clumps follow ballistic arcs.
# Fine airborne dust rapidly loses velocity to the surrounding air and drifts.
const COUNT := 212
const MAX_GRIT := 940
var rng := RandomNumberGenerator.new()
var seeds := []
var pending := 0.
var head := 0
var grit_mesh := MultiMesh.new()
var grit_points := PackedVector3Array()
var grit_velocity := PackedVector3Array()
var grit_size := PackedFloat32Array()
var grit_age := PackedFloat32Array()
var active := 0
var emit_budget := 0.
var revision := -1
var previous := Vector3.ZERO
var hold := [0., 0.]
var sand_budget := [0., 0.]


func _ready():
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = COUNT
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://shaders/plume.gdshader")
	custom_aabb = AABB(Vector3(-1, -1, -1) * 50000, Vector3.ONE * 100000.)
	seeds.resize(COUNT)
	grit_mesh.transform_format = MultiMesh.TRANSFORM_3D
	grit_mesh.use_colors = true
	grit_mesh.instance_count = MAX_GRIT
	grit_mesh.visible_instance_count = 0
	grit_points.resize(MAX_GRIT)
	grit_velocity.resize(MAX_GRIT)
	grit_size.resize(MAX_GRIT)
	grit_age.resize(MAX_GRIT)
	var grit := SphereMesh.new()
	grit.radius = .0058
	grit.height = .0105
	grit.radial_segments = 5
	grit.rings = 1
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color("f3dcc5")
	mat.metallic_specular = .14
	mat.roughness = .84
	grit.material = mat
	grit_mesh.mesh = grit
	var gravel := MultiMeshInstance3D.new()
	gravel.multimesh = grit_mesh
	gravel.custom_aabb = custom_aabb
	gravel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gravel)


func reset(m):
	rng.seed = m.sand.world_seed ^ hash(m.p)
	revision = m.sand.revision
	emit_budget = 0.
	pending = 0.
	head = 0
	active = 0
	hold.fill(0.)
	sand_budget.fill(0.)
	seeds.fill(null)
	for i in COUNT:
		multimesh.set_instance_custom_data(i, Color.TRANSPARENT)
		multimesh.set_instance_transform(
			i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * .0001), Vector3.DOWN * 1000.)
		)


func wheel(m):
	# Front tyres raise light fans in a hard slide, and when braking nose-down.
	# A stationary brake holds the front tyre still during a burnout.
	var front: bool = (
		m.wheels.front().contact
		and not m.digging
		and (
			not m.wheels.back().contact
			or (
				rng.randf()
				< minf(.62, .10 + m.skid * .062 + .32 * m.brake + .32 * m.wheels[0].strike)
			)
		)
	)
	var i := 0 if front else (2 if m.quad else 1)
	if m.quad:
		i += rng.randi() & 1
		if not m.wheels[i].contact or m.wheels[i].force < 5.:
			i = i ^ 1
	return m.wheels[i]


# Start at the exposed edge of the contact where the displaced grains
# become visible. Buried treads eject through the loose layer above them.
func source(m, tire, side: float, dt: float) -> Vector3:
	var trail: Vector3 = m.v * rng.randf_range(0., minf(dt, .033))
	var edge: Vector3 = m.basis.x * side * tire.width * .52
	var lift: float = minf(.115, tire.sink) + .049
	return tire.hit + edge + Vector3.UP * lift - trail


func impulse(m, tire, intensity: float, side: float) -> Vector3:
	var kick: Vector3 = tire.roost
	var speed: float = m.v.dot(m.basis.z)
	var flow := smoothstep(.1, 13., absf(speed))
	if kick.is_zero_approx():
		kick = Vector3.UP * (.55 + intensity) - m.basis.z * signf(speed) * intensity * 1.7
		kick += m.basis.x * clampf(tire.lateral_slip * .32, -2.5, 2.5)
	var fan: float = tire.plow * (.69 + .73 * flow) + tire.strike * 3.
	if tire.front:
		# The steering tire parts the surface like a bow wave. A heavy
		# touchdown blows the grains to both sides of the contact.
		kick += m.v.slide(Vector3.UP) * .31
		kick += m.basis.x * side * (1.12 + fan * 1.86)
		kick.y = .53 * kick.y + .5 * fan
	else:
		kick += m.basis.x * side * fan
		kick.y += .51 * fan + .61 * flow * maxf(0., m.throttle)
	return kick


func spray(m, dt: float, intensity: float, roost: float):
	if intensity > 0.:
		emit_budget = minf(78., emit_budget + dt * (intensity * 845. + roost * 495.))
	else:
		emit_budget = 0.
	while emit_budget >= 1. and active < MAX_GRIT:
		emit_budget -= 1.
		var tire = wheel(m)
		if not tire.contact or tire.force < 5.:
			continue
		var scatter := rng.randf_range(-1., 1.)
		var kick := impulse(m, tire, intensity, scatter)
		# Sub-frame positions fill gaps between consecutive tyre contacts.
		grit_points[active] = source(m, tire, scatter, dt)
		# Mix the faster grains riding the lug tips into the denser spray.
		# Even a slow frame samples both parts of the fan.
		var tip := roost if not tire.front else 0.
		var scale_speed := rng.randf_range(.52, 1.22 + .23 * tip)
		grit_velocity[active] = (
			kick.limit_length(11.5) * scale_speed
			+ m.basis.x * scatter * (.48 + .65 * roost)
			+ Vector3.UP * rng.randf_range(-.21, .33)
		)
		grit_age[active] = 0.
		grit_size[active] = (
			.49 + .28 * tip + (1.58 + .52 * tire.loose) * pow(rng.randf(), 2.9 - .7 * tip)
		)
		active += 1
	# A trailing fan stays visible through the top of its arc. Fade it
	# earlier as the rider departs on a jump.
	var lifetime := 1.15 - minf(.5, m.air)
	var count := 0
	for i in active:
		var age := grit_age[i] + dt
		if age > lifetime:
			continue
		var vel := grit_velocity[i]
		var relative: Vector3 = vel - m.sand.air * m.sand.GRIT_WIND
		var dv := (Vector3.DOWN * 9.81 - relative * (.12 * relative.length())) * dt
		var p := grit_points[i] + (vel + .5 * dv) * dt
		vel += dv
		if vel.y < .4 and p.y <= m.sand.height(p.x, p.z):
			continue
		grit_points[count] = p
		grit_velocity[count] = vel
		grit_size[count] = grit_size[i]
		grit_age[count] = age
		var size := grit_size[i] * (1. - smoothstep(lifetime - .21, lifetime, age))
		var stretch := Basis.IDENTITY
		if vel.length_squared() > .01:
			var axis := Vector3.RIGHT if absf(vel.normalized().y) > .96 else Vector3.UP
			stretch = Basis.looking_at(vel, axis)
		# The elongated axis follows motion, a short exposure streak.
		stretch.z *= 1. + .24 * vel.length()
		grit_mesh.set_instance_transform(count, Transform3D(stretch.scaled(Vector3.ONE * size), p))
		grit_mesh.set_instance_color(
			count, Color("eaba78").lerp(Color("855430"), minf(.91, .67 * grit_size[i]))
		)
		count += 1
	active = count
	grit_mesh.visible_instance_count = active


# Impact and sliding effects only. The simulation owns the corresponding drag
# and displacement. A continuous scrape gets one burst followed by a thin tail.
func rider_contact(at: Vector3, velocity: Vector3, dt: float):
	scrape(0, at, velocity, dt)


func scrape(slot: int, at: Vector3, velocity: Vector3, dt: float):
	var speed := velocity.length()
	if speed < 1.15 or dt <= 0.:
		return
	var intensity := clampf(.18 + speed * .046, .22, 1.)
	var burst: bool = hold[slot] <= 0.
	hold[slot] = .136
	sand_budget[slot] += dt * (14. + intensity * 34.)
	if burst:
		sand_budget[slot] += 3. + 10. * intensity
	var push := velocity.slide(Vector3.UP).limit_length(24.) * .108
	while sand_budget[slot] >= 1.:
		sand_budget[slot] -= 1.
		var normal := Vector3.UP * rng.randf_range(.62, 1.38 + float(burst))
		var kick := push + normal + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * 2.41
		var origin := at + kick.slide(Vector3.UP) * .063 + Vector3.UP * .085
		seeds[head] = [
			origin,
			kick,
			0.,
			rng.randf_range(.74, 1.6),
			intensity,
			rng.randf(),
			rng.randf(),
			2.15,
			false
		]
		head = (head + 1) % COUNT
		for j in 9:
			if active >= MAX_GRIT:
				break
			grit_points[active] = origin
			grit_velocity[active] = kick * rng.randf_range(.41, 1.47) + Vector3.UP * rng.randf()
			grit_age[active] = 0.
			grit_size[active] = rng.randf_range(.35, 1.23)
			active += 1


func sync(m, dt: float):
	if m.sand.revision != revision or m.p.distance_squared_to(previous) > 400.:
		reset(m)
	previous = m.p
	for i in hold.size():
		hold[i] = maxf(0., hold[i] - dt)
	if m.disabled > 0. and m.scrub_velocity.length_squared() > 1.:
		var incoming: Vector3 = m.scrub_velocity
		if m.disabled > m.CRASH_TIME - .095:
			incoming = m.crash_velocity
		scrape(1, m.body_contact, incoming, dt)
	var intensity := clampf(m.v.length() * .018 + m.skid * .066 + .41 * m.sand_work, 0., 1.)
	var roost := 0.
	var pickup := 0.
	for tire in m.wheels:
		if tire.contact:
			roost = maxf(roost, tire.strike)
			intensity = maxf(intensity, tire.strike)
			if not tire.front and tire.force > 5. and not tire.roost.is_zero_approx():
				var excess: float = tire.speed * tire.radius - m.v.dot(m.basis.z)
				var spin := smoothstep(1.5, 10., excess * signf(m.throttle))
				pickup = maxf(pickup, spin * absf(m.throttle) * (.66 + .34 * tire.loose))
	roost = maxf(roost, pickup)
	intensity = maxf(intensity, roost)
	var on: bool = m.grounded and m.disabled <= 0. and intensity > .055
	spray(m, dt, intensity if on else 0., roost)
	if on:
		pending += dt * (14. + intensity * 89. + roost * 29.)
		while pending >= 1.:
			pending -= 1.
			var tire = wheel(m)
			if not tire.contact or tire.force < 5.:
				continue
			var side := rng.randf_range(-1., 1.)
			# Coarse grains stay together for the initial part of the arc.
			# Draw them from the existing dust budget to avoid extra smoke.
			var jet: bool = not tire.front and pickup > .18 and rng.randf() < .65 * pickup
			var vel := impulse(m, tire, intensity, side * (.43 if jet else 1.))
			if jet:
				vel = vel.limit_length(8.6) * rng.randf_range(.81, 1.18)
				vel.y += rng.randf_range(.52, 1.43)
			else:
				vel *= rng.randf_range(.61, 1.04)
				vel += m.basis.x * side * 1.54 + m.v * .044
				vel.y += rng.randf_range(.17, .58)
			var pos := source(m, tire, side, dt)
			seeds[head] = [
				pos,
				vel,
				0.,
				rng.randf_range(.84, 1.18) if jet else rng.randf_range(.89, 1.96),
				intensity,
				rng.randf(),
				rng.randf(),
				1.71 - .83 * roost,
				jet
			]
			head = (head + 1) % COUNT
	for i in COUNT:
		var puff = seeds[i]
		if not puff:
			continue
		puff[2] += dt
		var age: float = puff[2]
		var f: float = age / puff[3]
		if f >= 1.:
			seeds[i] = null
			multimesh.set_instance_custom_data(i, Color.TRANSPARENT)
			continue
		var density: float = puff[4]
		if puff[8]:
			# Approximate drag over the short ballistic spray. Only the real
			# parcels in Sand.fly() can deposit mass when the fan lands.
			var velocity: Vector3 = puff[1]
			var flight := age / (1. + .06 * age * velocity.length())
			var arc: Vector3 = puff[0] + (velocity + Vector3.DOWN * 4.905 * age) * flight
			var span: float = (.125 + .82 * age) * (.83 + .41 * puff[6])
			var opacity := density * .54 * (1. - smoothstep(.28, 1., f))
			if velocity.y < age * 9.81 and arc.y < m.sand.height(arc.x, arc.z):
				seeds[i] = null
				multimesh.set_instance_custom_data(i, Color.TRANSPARENT)
				continue
			multimesh.set_instance_transform(
				i, Transform3D(Basis.from_scale(Vector3(span * 1.31, span, 1.)), arc)
			)
			multimesh.set_instance_custom_data(i, Color(-puff[5], puff[6], f, opacity))
			continue
		var radius: float = .154 + (1.32 + .91 * puff[6]) * sqrt(f) * density
		# Integrate the gust over the life of the fine dust. Coarse grains
		# above follow a ballistic path with much less wind coupling.
		var delta: Vector4 = m.sand.wind_frame - m.sand.airflow(m.sand.clock - age)
		var travel: Vector3 = m.sand.DOWNWIND * delta.x + m.sand.CROSSWIND * delta.y
		var drift := travel * (.33 * smoothstep(0., .72, age)) + Vector3.DOWN * .19 * age
		var point: Vector3 = puff[0] + puff[1] * ((1. - exp(-2.66 * age)) / 2.66) + drift
		multimesh.set_instance_transform(
			i, Transform3D(Basis.from_scale(Vector3(radius * 1.22, radius, 1.)), point)
		)
		var alpha := (1. - f) * (1. - f) * density * .123 * float(puff[7])
		multimesh.set_instance_custom_data(i, Color(puff[5], puff[6], f, alpha))
