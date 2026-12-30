extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Validate the imported rigid bodies in chassis coordinates, including the
# surfaces actually seen by the two workshop and cockpit cameras.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0


func expect(ok: bool, model: String, description: String):
	checks += 1
	if not ok:
		printerr("FAIL ", model, " ", description)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var sand := Sand.new()
	inspect_vehicle(sand, spec.MachineUtv, "UTV")
	inspect_vehicle(sand, spec.MachineTruck, "Truck")
	print("Heavy detail: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func inspect_vehicle(sand: Sand, kind: int, label: String):
	# The firmest option has the highest upper wheel stop on these machines.
	var m = MachineApi.Create(sand, kind, [0, 0, 0, 2, 0])
	m.spawn(Vector2.ZERO)
	m.parked = false
	var rig := Rig.new()
	root.add_child(rig)
	rig.setup(m, false)
	var body: MeshInstance3D = rig.frame.get_node(label)
	var mesh := body.mesh
	var samples := PackedVector3Array()
	var print_index := -1
	for k in mesh.get_surface_count():
		var surface := mesh.surface_get_material(k)
		if surface.resource_name == "heavy_print":
			print_index = k
		var arrays := mesh.surface_get_arrays(k)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		samples.append_array(positions)
		# Centroids also catch penetration in the long spans of the crash bars.
		for j in range(0, indices.size(), 3):
			samples.push_back((positions[indices[j]] + positions[indices[j + 1]] +
				positions[indices[j + 2]]) / 3.)
	expect(body.transform.is_equal_approx(Transform3D.IDENTITY), label, "body at chassis origin")
	expect(print_index >= 0, label, "printed number boards")
	if print_index >= 0:
		inspect_print(body, print_index, label, kind)
	for front in [false, true]:
		var wheel: Tire = m.wheels[0 if front else 2]
		var lock := (.526 if kind == spec.MachineUtv else .493) if front else 0.
		var clear := cleared(samples, wheel, wheel.travel - wheel.sag, lock)
		expect(clear, label, ("front" if front else "rear") + " arch clears tire at full bump")

	# Repainting one rig must not affect the other or tint the badges.
	var other := Rig.new()
	root.add_child(other)
	other.setup(m, true)
	var paint: ShaderMaterial = rig.finishes[spec.VehicleRigBodyTag[kind]]
	var other_paint: ShaderMaterial = other.finishes[spec.VehicleRigBodyTag[kind]]
	var stock: Color = other_paint.get_shader_parameter("finish")
	rig.paint(3)
	rig.dust(.82)
	expect(paint.get_shader_parameter("finish") == spec.VehicleRigPaints[3] and
		other_paint.get_shader_parameter("finish") == stock, label, "per-player body paint")
	if print_index >= 0:
		var vinyl := body.get_surface_override_material(print_index) as ShaderMaterial
		expect(vinyl.get_shader_parameter("finish") == Color.WHITE and
			absf(vinyl.get_shader_parameter("buildup") - .82) < .003, label, "printed ink collects dirt")
	rig.paint(0)
	expect(paint.get_shader_parameter("finish") == stock, label, "restore factory finish")
	rig.headlights(true)
	m.brake = 1.
	rig.sync()
	expect(rig.finishes.stop.get_shader_parameter("lamp") > 4. and
		rig.finishes.led.get_shader_parameter("lamp") > 5., label, "lights and brake lenses respond")
	other.free()
	rig.free()


func inspect_print(body: MeshInstance3D, index: int, label: String, kind: int):
	var material := body.get_surface_override_material(index) as ShaderMaterial
	expect(material.get_shader_parameter("ink") == preload("res://assets/rides/heavy_print.png"),
		label, "livery atlas")
	var arrays := body.mesh.surface_get_arrays(index)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var left := false
	var right := false
	var roof := false
	var tail := false
	var aligned := true
	for i in uv.size():
		var p := positions[i]
		var n := normals[i]
		var t := uv[i]
		if t.y < .31:
			aligned = aligned and n.x * signf(p.x) > .85 and (t.x > .5) == (kind == spec.MachineTruck)
			left = left or p.x > .74
			right = right or p.x < -.74
		if p.y > 1.8:
			roof = roof or n.y > .95
		if p.z < -1.48:
			tail = tail or n.z < -.9
	expect(aligned and left and right, label, "door atlas and outward normals on both sides")
	expect(roof and tail, label, "roof and rear plates face the chase camera")


func cleared(samples: PackedVector3Array, wheel: Tire, rise: float, lock: float) -> bool:
	# Reflect the left and right tests into one half-space. Test the swept
	# cylinder at steering lock and between locks, including the shoulders.
	var side := absf(wheel.anchor.x)
	var top: float = wheel.radius + rise
	var r2: float = wheel.radius * wheel.radius
	var half: float = wheel.width * .5
	var extent2: float = r2 + half * half
	var directions := PackedVector2Array()
	for k in (9 if lock > 0. else 1):
		directions.append(Vector2.from_angle(lock * (.25 * k - 1.)))
	for p in samples:
		var y := maxf(0., p.y - top)
		if y > wheel.radius:
			continue
		var q := Vector2(absf(p.x) - side, p.z - wheel.anchor.z)
		if q.length_squared() + y * y > extent2:
			continue
		for direction in directions:
			if absf(direction.dot(q)) <= half:
				var z := direction.cross(q)
				if y * y + z * z < r2:
					print("Body sample inside tire ", p)
					return false
	return true
