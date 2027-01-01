extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Exercise actual imported geometry, not just the nominal suspension inputs.
# Articulation is in the bike rest frame, with +Z towards the nose.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0


func expect(ok: bool, description: String):
	checks += 1
	if not ok:
		printerr("FAIL MX 450 ", description)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var terrain := Sand.new()
	for option in 3:
		sweep(terrain, option)
	print("MX 450: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func outer_radius(mesh: Mesh) -> float:
	var radius := 0.
	for i in mesh.get_surface_count():
		var verts: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		for v in verts:
			radius = maxf(radius, Vector2(v.y, v.z).length())
	return radius


func sweep(terrain: Sand, option: int):
	var m = MachineApi.Create(terrain, spec.MachineMx, [option, 0, 0, option, option])
	m.spawn(Vector2(23., 122.), .83)
	m.parked = false
	var r := Rig.new()
	root.add_child(r)
	r.setup(m, false)
	var crown = r.bar.to_local(r.frame.to_global(Vector3(0., 1.116, .365)))
	var gap := 0.
	var overextension := 0.
	var error := 0.
	var reaches := true
	var steer_only := true
	var upper: Transform3D = r.bar.get_node("Steering").transform
	for i in 17:
		m.physics.BarInput = i / 8. - 1.
		for w in m.wheels:
			w.compression = lerpf(-w.sag, w.travel, i / 16.)
			w.angle = i * .65
		r.sync()
		var hub: Node3D = r.tires[0][0]
		var sleeve = r.clamp_tubes
		var slider = r.slider_tubes
		var arm: Node3D = r.pistons[1]
		error = maxf(error, sleeve.position.distance_to(crown))
		error = maxf(error, slider.global_position.distance_to(hub.global_position))
		error = maxf(error, absf(slider.basis.determinant() - 1.))
		error = maxf(error, absf(sleeve.basis.determinant() - 1.))
		var span = sleeve.position.distance_to(slider.position)
		# 530 mm outer tube and 497 mm chrome slider stay overlapped.
		overextension = maxf(overextension, span - (.530 + .497))
		for side in [-1., 1.]:
			var guide := Vector3(.104 * side, -.53, -.023)
			var shaft = slider.to_local(sleeve.to_global(guide))
			error = maxf(error, absf(shaft.x - guide.x))
			error = maxf(error, absf(shaft.z - guide.z))
		var lower = r.monoshock.to_global(Vector3.DOWN)
		var top = r.frame.to_global(Vector3(0., .845, -.099))
		gap = maxf(gap, arm.to_global(Vector3.DOWN * .117).distance_to(lower))
		gap = maxf(gap, r.monoshock.global_position.distance_to(top))
		reaches = reaches and lower.distance_to(top) < .57 and lower.distance_to(top) > .36
		steer_only = steer_only and r.bar.get_node("Steering").transform == upper
	expect(error < .0001 and overextension == 0., "rigid sleeves and nested sliders")
	expect(gap < .0001 and reaches, "shock spans frame to swingarm clevis")
	expect(steer_only, "number board and fender follow steering only")
	for k in 2:
		var tread: MeshInstance3D = r.casings[k][1]
		var nameplate: String = ["Enduro", "Ribbed" if k == 0 else "Scoop", "Packed"][option]
		var radius := outer_radius(tread.mesh)
		print("  %s  %.4f radius" % [nameplate, radius])
		expect(tread.name == nameplate and tread.get_parent() == r.tires[k][0], "tire selection")
		expect(radius >= .99 and radius <= 1.002, "knobs meet the contact radius")
	var plate: ShaderMaterial = r.finishes.MXplate
	var rim: ShaderMaterial = r.finishes.Rim_tire
	var paint: Color = plate.get_shader_parameter("finish")
	var metal: Color = rim.get_shader_parameter("finish")
	r.paint(2)
	r.rims(3)
	r.dust(.64)
	expect(plate.get_shader_parameter("finish") == spec.VehicleRigPaints[2] and
		plate.get_shader_parameter("ink") != null, "garage color retains plate print")
	expect(rim.get_shader_parameter("finish") == spec.VehicleRigRims[3], "rim kit")
	expect(absf(plate.get_shader_parameter("buildup") - .64) < .003, "body wear")
	r.paint(0)
	r.rims(0)
	expect(plate.get_shader_parameter("finish") == paint and rim.get_shader_parameter("finish") == metal,
		"factory reset restores both finishes")
	r.headlights(true)
	m.brake = 1.
	r.sync()
	expect(r.finishes.stop.get_shader_parameter("lamp") > 4. and
		r.finishes.led.get_shader_parameter("lamp") > 5., "brake lens and headlamps")
	r.free()
