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
	quit(1 if failures else 0)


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
		m.steer = lerpf(-.49, .49, amount)
		for tire in m.wheels:
			tire.compression = m.travel * amount - m.sag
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
	rig.free()
