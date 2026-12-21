extends MultiMeshInstance3D
# Two populations share one tyre impulse. Dense clumps follow ballistic arcs.
# Fine airborne dust rapidly loses velocity to the surrounding air and drifts.
const COUNT := 186
const MAX_GRIT := 640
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
	mat.albedo_color = Color("d69e6b")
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
	var front: bool = (
		m.wheels.front().contact
		and (not m.wheels.back().contact or rng.randf() < minf(.28, .045 + m.skid * .045))
	)
	var i := 0 if front else (2 if m.quad else 1)
	if m.quad:
		i += rng.randi() & 1
	return m.wheels[i]


func impulse(m, tire, intensity: float) -> Vector3:
	var kick: Vector3 = tire.roost
	if kick.is_zero_approx():
		var moving := signf(m.v.dot(m.basis.z))
		kick = Vector3.UP * (.55 + intensity) - m.basis.z * moving * intensity * 1.7
		kick += m.basis.x * clampf(m.v.dot(m.basis.x) * .21, -2.5, 2.5)
	return kick


func spray(m, dt: float, intensity: float, roost: float):
	if intensity > 0.:
		emit_budget = minf(78., emit_budget + dt * (intensity * 555. + roost * 584.))
	else:
		emit_budget = 0.
	while emit_budget >= 1. and active < MAX_GRIT:
		emit_budget -= 1.
		var tire = wheel(m)
		if not tire.contact or tire.force < 5.:
			continue
		var kick := impulse(m, tire, intensity)
		var scatter := rng.randf_range(-1., 1.)
		# Sub-frame positions fill gaps between consecutive tyre contacts.
		var trail: Vector3 = m.v * rng.randf_range(0., minf(dt, .033))
		var p: Vector3 = tire.hit + Vector3.UP * .051 - trail
		grit_points[active] = p + m.basis.x * scatter * tire.width * .41
		grit_velocity[active] = (
			kick * rng.randf_range(.52, 1.22)
			+ m.basis.x * scatter * (.48 + .65 * roost)
			+ Vector3.UP * rng.randf_range(-.21, .33)
		)
		grit_age[active] = 0.
		grit_size[active] = .35 + 1.05 * pow(rng.randf(), 2.7)
		active += 1
	var count := 0
	for i in active:
		var age := grit_age[i] + dt
		if age > .655:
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
		var size := grit_size[i] * (1. - smoothstep(.48, .655, age))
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
			origin, kick, 0., rng.randf_range(.74, 1.6), intensity, rng.randf(), rng.randf(), 2.15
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
	var intensity := clampf(m.v.length() * .027 + m.skid * .061 + .19 * absf(m.throttle), 0., 1.)
	var roost := smoothstep(3., 24., absf(m.wheels.back().slip)) * absf(m.throttle)
	intensity = maxf(intensity, roost)
	var on: bool = m.grounded and m.disabled <= 0. and intensity > .055
	spray(m, dt, intensity if on else 0., roost)
	if on:
		pending += dt * (12. + intensity * 61. + roost * 19.)
		while pending >= 1.:
			pending -= 1.
			var tire = wheel(m)
			if not tire.contact or tire.force < 5.:
				continue
			var side := rng.randf_range(-1., 1.)
			var vel := impulse(m, tire, intensity) * rng.randf_range(.42, .82)
			vel += m.basis.x * side * 1.54 + m.v * .044
			vel.y += rng.randf_range(.17, .58)
			var pos: Vector3 = tire.hit + Vector3.UP * .075 + m.basis.x * side * tire.width * .6
			pos -= m.v * rng.randf_range(0., minf(dt, .033))
			seeds[head] = [
				pos,
				vel,
				0.,
				rng.randf_range(.89, 1.96),
				intensity,
				rng.randf(),
				rng.randf(),
				1.37 - .37 * roost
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
		var radius: float = .115 + (1.17 + .88 * puff[6]) * sqrt(f) * density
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
