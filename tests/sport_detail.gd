extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

# Exercise the actual glTF surfaces, mapped vinyl and rim-to-tire assembly.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const SHEET = preload("res://assets/rides/sport_print.png")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL sport detail ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var sand := Sand.new()
	for model in [spec.MachineUtility, spec.MachineRail, spec.MachineTwin]:
		exercise(sand, model)
	var parts = spec.VehicleRigSport.instantiate()
	for label in ["Trail", "Hardpack", "Scoop", "Ribbed"]:
		var tread := parts.find_child(label, true, false) as MeshInstance3D
		var r := extent(tread.mesh)
		expect(r.x > .99 and r.x < 1.002 and r.y <= .501, label + " matches contact dimensions")
	var wheel := parts.find_child("BeadHub", true, false) as MeshInstance3D
	var rim := extent(wheel.mesh)
	expect(rim.x > .48 and rim.x < .54 and rim.y < .5, "rim clamp stays inside the casing")
	parts.free()
	print("Sport detail: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func extent(mesh: Mesh) -> Vector2:
	var result := Vector2.ZERO
	for surface in mesh.get_surface_count():
		for v in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			result.x = maxf(result.x, Vector2(v.y, v.z).length())
			result.y = maxf(result.y, absf(v.x))
	return result


func exercise(sand: Sand, model: int):
	var label: String = ["Utility", "RailCarrier", "TwinCarrier"][model - 1]
	var tag: String = ["PrintAtv", "PrintRail", "PrintTwin"][model - 1]
	var m = MachineApi.Create(sand, model, [0, 0, 0, 2, 1])
	m.spawn(Vector2(5., 36.), .37)
	m.parked = false
	var r := Rig.new()
	root.add_child(r)
	r.setup(m, false)
	var peer := Rig.new()
	root.add_child(peer)
	peer.setup(m, true)
	var hull := r.frame.get_node(label) as MeshInstance3D
	var other := peer.frame.get_node(label) as MeshInstance3D
	expect(hull.mesh == other.mesh and hull != other, label + " shares geometry across views")
	var surface := -1
	for i in hull.mesh.get_surface_count():
		if hull.mesh.surface_get_material(i).resource_name == tag:
			surface = i
	expect(surface != -1, label + " printed surface")
	if surface == -1:
		peer.free()
		r.free()
		return
	var coat := hull.get_surface_override_material(surface) as ShaderMaterial
	var original: Color = coat.get_shader_parameter("finish")
	var other_coat := other.get_surface_override_material(surface) as ShaderMaterial
	r.paint(3)
	r.rims(2)
	r.dust(.72)
	expect(coat != other_coat and coat.get_shader_parameter("finish") == spec.VehicleRigPaints[3]
		and other_coat.get_shader_parameter("finish") == original, label + " independent paint")
	expect(coat.get_shader_parameter("printed") and coat.get_shader_parameter("ink") == SHEET,
		label + " retains ink after repaint")
	expect(absf(coat.get_shader_parameter("buildup") - .72) < .003
		and peer.dirt_step == 0, label + " local dust")
	expect(r.finishes.gold_tire.get_shader_parameter("finish") == spec.VehicleRigRims[2],
		label + " replaceable beadlock color")
	r.paint(0)
	expect(coat.get_shader_parameter("finish") == original, label + " restores factory print")
	var data := hull.mesh.surface_get_arrays(surface)
	var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var complete := positions.size() == uv.size() and positions.size() >= 20
	for v in uv:
		complete = complete and minf(v.x, v.y) > .001 and maxf(v.x, v.y) < .999
	expect(complete, label + " vinyl stays inside print bleed")
	# Tire-to-vinyl gap measured against both sides of the swept tread.
	# Use axle transforms including steering, not just nominal rest anchors.
	var clearance := INF
	var seated := true
	var original_hull := hull.transform
	for stop in [-1., 1.]:
		for lock in [-1., 0., 1.]:
			m.physics.BarInput = lock
			for tire in m.wheels:
				tire.compression = (tire.travel if stop > 0. else 0.) - tire.sag
				tire.angle = lock * 3.2
			r.sync()
			for k in m.wheels.size():
				var wheel: Node3D = r.tires[k][0]
				var rim := wheel.get_node("BeadHub") as MeshInstance3D
				var tire: Tire = m.wheels[k]
				var local := wheel.global_transform.affine_inverse() * hull.global_transform
				for point in positions:
					var v := local * point
					var axial: float = absf(v.x) - tire.width * .51
					var radial: float = Vector2(v.y, v.z).length() - tire.radius
					clearance = minf(clearance, maxf(axial, radial))
				seated = seated and rim.position.is_zero_approx() and rim.scale.is_equal_approx(
					Vector3(tire.width, tire.radius, tire.radius))
			seated = seated and hull.transform == original_hull
	print("  ", label, " minimum vinyl vertex clearance ", snappedf(clearance * 1000., .1), " mm")
	expect(clearance > .003, label + " printed panels outside swept tread")
	expect(seated, label + " rim hub and fixed panel transforms at steering and suspension stops")
	peer.free()
	r.free()
