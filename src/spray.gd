extends MultiMeshInstance3D
const COUNT := 138
var rng := RandomNumberGenerator.new()
var seeds := []
var pending := 0.
var head := 0
const MAX_GRIT := 256
var grit_mesh := MultiMesh.new()
var grit_points := PackedVector3Array()
var grit_velocity := PackedVector3Array()
var grit_size := PackedFloat32Array()
var grit_age := PackedFloat32Array()
var active := 0
var emit_budget := 0.


func _ready():
	rng.seed = 902
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = COUNT
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://shaders/plume.gdshader")
	custom_aabb = AABB(Vector3(-1, -1, -1) * 50000, Vector3.ONE * 100000.)
	for i in COUNT:
		seeds.append(null)
		multimesh.set_instance_transform(
			i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * .0001), Vector3.DOWN * 1000.)
		)
	grit_mesh.transform_format = MultiMesh.TRANSFORM_3D
	grit_mesh.instance_count = MAX_GRIT
	grit_mesh.visible_instance_count = 0
	grit_points.resize(MAX_GRIT)
	grit_velocity.resize(MAX_GRIT)
	grit_size.resize(MAX_GRIT)
	grit_age.resize(MAX_GRIT)
	var grit := BoxMesh.new()
	grit.size = Vector3(.014, .012, .017)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("ca9956")
	grit.material = mat
	grit_mesh.mesh = grit
	var gravel := MultiMeshInstance3D.new()
	gravel.multimesh = grit_mesh
	gravel.custom_aabb = custom_aabb
	gravel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gravel)


# Short arcs of ejected sand use the contact patch as their origin. Cull
# grains that fall back through the surface and compact the live set in place.
func spray(m, dt: float, intensity: float):
	emit_budget = minf(44., emit_budget + dt * 470. * intensity)
	while emit_budget >= 1. and active < MAX_GRIT:
		emit_budget -= 1.
		var tire = m.wheels[rng.randi_range(2, 3) if m.quad else 1]
		if not tire.contact or tire.force < 5.:
			continue
		var kick := rng.randf_range(.36, 1.) * (.6 + intensity * 3. + minf(tire.slip * .07, 1.6))
		var scatter := rng.randf_range(-1., 1.)
		grit_points[active] = tire.hit + Vector3.UP * .052 + m.basis.x * scatter * tire.width * .5
		grit_velocity[active] = (
			(
				m.basis.x * scatter * .46
				- m.basis.z.slide(Vector3.UP).normalized() * 1.36
				+ Vector3.UP * rng.randf_range(.47, 1.04)
			)
			* kick
		)
		grit_age[active] = 0.
		grit_size[active] = rng.randf_range(.34, 1.18)
		active += 1
	var count := 0
	for i in active:
		var age := grit_age[i] + dt
		if age > .54:
			continue
		var velocity := grit_velocity[i] + Vector3.DOWN * 9.81 * dt
		var p := grit_points[i] + velocity * dt
		if velocity.y < 0. and p.y < m.sand.height(p.x, p.z):
			continue
		grit_points[count] = p
		grit_velocity[count] = velocity
		grit_size[count] = grit_size[i]
		grit_age[count] = age
		var scale_factor := grit_size[i] * (1. - smoothstep(.37, .54, age))
		grit_mesh.set_instance_transform(
			count, Transform3D(Basis.from_scale(Vector3.ONE * scale_factor), p)
		)
		count += 1
	active = count
	grit_mesh.visible_instance_count = active


func sync(m, dt: float):
	var intensity := clampf(m.v.length() * .029 + m.skid * .054 + .22 * absf(m.throttle), 0., 1.)
	var roost := smoothstep(3., 24., absf(m.wheels.back().slip)) * absf(m.throttle)
	intensity = maxf(intensity, roost)
	var on: bool = (
		(m.wheels[-1].contact or (m.quad and m.wheels[-2].contact))
		and m.disabled <= 0.
		and intensity > .055
	)
	spray(m, dt, intensity if on else 0.)
	if on:
		pending += dt * (14. + intensity * 69.)
		while pending >= 1.:
			pending -= 1.
			var tire = m.wheels[rng.randi_range(2, 3) if m.quad else 1]
			if not tire.contact:
				continue
			var side := rng.randf_range(-1., 1.)
			var vel: Vector3 = (
				Vector3.UP * rng.randf_range(.48, 1.41 + roost * .68)
				+ m.basis.x * side * 1.24
				- m.basis.z.slide(Vector3.UP).normalized() * rng.randf_range(.42, 3.68 + roost)
				+ m.v * .1
			)
			seeds[head] = [
				tire.hit + Vector3.UP * .091, vel, 0., rng.randf_range(.55, 1.24), intensity, rng.randf()
			]
			head = (head + 1) % COUNT
	for i in COUNT:
		var p = seeds[i]
		if not p:
			continue
		p[2] += dt
		var f: float = p[2] / p[3]
		var size: float = .14 + 1.46 * sqrt(f) * p[4]
		var point: Vector3 = p[0] + p[1] * p[2] + Vector3(.22, -.42, 0) * p[2] * p[2]
		multimesh.set_instance_transform(
			i, Transform3D(Basis.from_scale(Vector3(size * 1.29, size, 1.)), point)
		)
		multimesh.set_instance_custom_data(i, Color(p[5], 1. - p[5], f, maxf(0., 1. - f) * p[4] * .24))
		if f >= 1.:
			seeds[i] = null
