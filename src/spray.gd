extends MultiMeshInstance3D
const COUNT := 138
var rng := RandomNumberGenerator.new()
var seeds := []
var pending := 0.
var head := 0
var sand_grains := GPUParticles3D.new()
var nozzle := ParticleProcessMaterial.new()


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
	sand_grains.amount = 340
	sand_grains.lifetime = .44
	sand_grains.fixed_fps = 60
	sand_grains.local_coords = false
	sand_grains.emitting = false
	sand_grains.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 20, 60))
	nozzle.gravity = Vector3.DOWN * 11.4
	nozzle.spread = 26
	nozzle.scale_min = .2
	nozzle.scale_max = 1.27
	sand_grains.process_material = nozzle
	var grit := BoxMesh.new()
	grit.size = Vector3(.014, .012, .017)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("ca9956")
	grit.material = mat
	sand_grains.draw_pass_1 = grit
	sand_grains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sand_grains)


func sync(m, dt: float):
	var intensity := clampf(m.v.length() * .029 + m.skid * .054 + .22 * absf(m.throttle), 0., 1.)
	var on: bool = (
		(m.wheels[-1].contact or (m.quad and m.wheels[-2].contact))
		and m.disabled <= 0.
		and intensity > .055
	)
	sand_grains.emitting = on
	if on:
		nozzle.direction = (-m.basis.z + Vector3.UP * .55).normalized()
		nozzle.initial_velocity_max = 2. + intensity * 8.
		nozzle.initial_velocity_min = 1. + intensity * 3.
		var rear = m.wheels.back()
		if m.quad and (not rear.contact or (m.wheels[-2].contact and head % 2 == 0)):
			rear = m.wheels[-2]
		sand_grains.position = rear.hit + Vector3.UP * .077
		sand_grains.amount_ratio = intensity
		pending += dt * (14. + intensity * 69.)
		while pending >= 1.:
			pending -= 1.
			var tire = m.wheels[rng.randi_range(2, 3) if m.quad else 1]
			if not tire.contact:
				continue
			var side := rng.randf_range(-1., 1.)
			var vel: Vector3 = (
				Vector3.UP * rng.randf_range(.47, 1.4)
				+ m.basis.x * side * 1.24
				- m.basis.z * rng.randf_range(.4, 3.65)
				+ m.v * .1
			)
			seeds[head] = [
				tire.hit + Vector3.UP * .091, vel, 0., rng.randf_range(.54, 1.45), intensity, rng.randf()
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
		multimesh.set_instance_custom_data(i, Color(p[5], 1. - p[5], f, maxf(0., 1. - f) * p[4] * .395))
		if f >= 1.:
			seeds[i] = null
