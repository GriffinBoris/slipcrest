extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Sweep every suspension to its mechanical stops in both steering directions.
# Verify wheel and steering transforms independently of the driving tests.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0


func expect(ok: bool, model: int, label: String):
	checks += 1
	if not ok:
		printerr("FAIL vehicle %d %s" % [model, label])
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var terrain := Sand.new()
	for model in 6:
		sweep(terrain, model)
	print("Hardware: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func sweep(ground: Sand, model: int):
	var m = MachineApi.Create(ground, model, [model % 3, 0, 0, 0, model % 3])
	m.spawn(Vector2.ZERO)
	m.parked = false
	var rig := Rig.new()
	root.add_child(rig)
	rig.setup(m, false)
	var kit := rig.frame.get_node(spec.VehicleRigDetails[model]) as MeshInstance3D
	expect(kit != null and kit.mesh.get_surface_count() >= 4, model, "chassis kit")
	var before := []
	for saddle in rig.calipers:
		before.append(saddle.basis)
	var stamps := true
	var hold := true
	var braking := true
	var suspension_error := 0.
	var orientated := true
	var spin := true
	for n in 11:
		var amount := n * .1
		m.physics.BarInput = lerpf(-1., 1., amount)
		for tire in m.wheels:
			tire.compression = lerpf(-tire.sag, tire.travel, amount)
			tire.angle = n * TAU / 96.
		rig.sync()
		for i in m.wheels.size():
			var wheel: Node3D = rig.tires[i][0]
			var tire: Tire = m.wheels[i]
			var caliper: Node3D = rig.calipers[i]
			var word: MeshInstance3D = rig.casings[i].back()
			var unit := Vector3(tire.width, tire.radius, tire.radius)
			stamps = stamps and word.name == "CasingStamp" and word.scale.is_equal_approx(unit)
			stamps = stamps and word.get_parent() == wheel
			hold = hold and caliper.basis.is_equal_approx(before[i])
			braking = braking and wheel.global_position.distance_to(caliper.global_position) < .0001
			var part: Node3D = rig.links[i][3] if m.quad else rig.pistons[i]
			var span := 1. if m.quad or tire.front else .533
			var end := part.to_global(Vector3.DOWN * span)
			suspension_error = maxf(suspension_error, end.distance_to(wheel.global_position))
			orientated = orientated and part.global_basis.determinant() > .01
			if m.quad:
				var disc := wheel.get_node("VentedRotor") as MeshInstance3D
				spin = spin and disc.scale.is_equal_approx(unit) and disc.position.is_zero_approx()
			else:
				var shift := wrapf(tire.angle * 48. / TAU, -1., 1.)
				if absf(shift) < .95:
					var plate: Node3D = rig.chain[i].get_child(0)
					spin = spin and absf(plate.position.y - (.016 if i else -.016) * shift) < .00001
	expect(stamps, model, "sidewall detail follows wheel scale and spin")
	expect(hold, model, "calipers stay fixed to their uprights")
	expect(braking, model, "caliper and wheel share a hub")
	expect(orientated, model, "no mirrored or collapsed links")
	expect(suspension_error < .0001, model, "moving link reaches the hub")
	expect(spin, model, "drive and brake geometry matches tire phase and scale")
	rig.dust(.66)
	var finished := true
	for i in kit.mesh.get_surface_count():
		var coat := kit.get_surface_override_material(i) as ShaderMaterial
		finished = finished and coat and absf(coat.get_shader_parameter("buildup") - .66) < .003
	expect(finished, model, "kit materials collect the same dirt as the chassis")
	check_shadows(rig,model)
	rig.free()


func check_shadows(rig: Node3D, model: int):
	var valid := true
	var before := 0
	var after := 0
	var shapes := 0
	var gap := 0.
	for part in rig.find_children("*", "MeshInstance3D", true, false):
		var depth := part.get_node_or_null("Silhouette") as MeshInstance3D
		if not depth:
			continue
		shapes+=1
		valid = valid and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		valid = valid and depth.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		valid = valid and depth.mesh.get_surface_count()==1 and depth.transform==Transform3D.IDENTITY
		var source: AABB = part.mesh.get_aabb()
		var proxy := depth.mesh.get_aabb()
		gap = maxf(gap,maxf(source.position.distance_to(proxy.position),source.end.distance_to(proxy.end)))
		for i in part.mesh.get_surface_count():
			before+=part.mesh.surface_get_array_index_len(i)
		after+=depth.mesh.surface_get_array_index_len(0)
	print("  %d casters, %d -> %d triangles, max corner displacement %.4f m" % [shapes,before/3,after/3,gap])
	expect(valid and gap<.015 and shapes>=19, model, "rigid parts shadow their own frame")
	expect(before/3<300000,model,"avoid subpixel bevels on the chassis")
	expect(after>0 and after<before*.3,model,"single-surface shadow budget")
	for casing in rig.casings:
		for i in 2:
			expect(casing[i].cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON and
				not casing[i].has_node("Silhouette"),model,"tire casts with its deformation shader")
