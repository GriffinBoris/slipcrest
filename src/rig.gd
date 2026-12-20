extends Node3D
const Machine = preload("res://src/machine.gd")
const BIKE = preload("res://assets/rides/moto.glb")
const ATV = preload("res://assets/rides/quad.glb")
const PILOT = preload("res://assets/rides/pilot.glb")
const KIT = preload("res://assets/rides/equipment.glb")
const SAND = preload("res://assets/sand/grain.jpg")
var frame: Node3D
var pilot: Node3D
var bar: Node3D
var handle_rest: Transform3D
var tires := []
var forks := []
var joints := {}
var grip_targets := []
var pistons := []
var accents := []
var vehicle: Machine
var grip_error := 0.
var peg_error := 0.


func setup(m: Machine, second: bool) -> void:
	vehicle = m
	frame = (ATV if m.quad else BIKE).instantiate()
	add_child(frame)
	frame.position.y = -m.com
	for part in frame.find_children("*", "MeshInstance3D", true, false):
		for k in part.mesh.get_surface_count():
			var source: StandardMaterial3D = part.mesh.surface_get_material(k)
			if source.albedo_texture and source.normal_texture:
				var skin := ShaderMaterial.new()
				skin.shader = preload("res://shaders/shell.gdshader")
				skin.set_shader_parameter("paint", source.albedo_texture)
				skin.set_shader_parameter("details", source.normal_texture)
				skin.set_shader_parameter("finish", source.roughness_texture)
				skin.set_shader_parameter(
					"rest", frame.global_transform.affine_inverse() * part.global_transform
				)
				skin.set_shader_parameter("dust", SAND)
				skin.set_shader_parameter("quad", m.quad)
				skin.set_shader_parameter("tire", part.name.begins_with("wheel_"))
				part.set_surface_override_material(k, skin)
	pilot = PILOT.instantiate()
	frame.add_child(pilot)
	for part in pilot.get_children():
		joints[str(part.name)] = part
		if not part is MeshInstance3D:
			continue
		for k in part.mesh.get_surface_count():
			var res = part.mesh.surface_get_material(k)
			if (
				res.resource_name in ["team", "weave", "milk"]
				and not part.name in ["Helmet", "GripL", "GripR"]
			):
				var cloth := ShaderMaterial.new()
				cloth.shader = preload("res://shaders/cloth.gdshader")
				var colour: Color = res.albedo_color
				if res.resource_name == "team":
					colour = Color("0788bf" if second else "e6360d")
				cloth.set_shader_parameter("tint", colour)
				cloth.set_shader_parameter("wear", SAND)
				cloth.set_shader_parameter("trousers", part.name.begins_with("Pants"))
				part.set_surface_override_material(k, cloth)
			elif res.resource_name in ["team", "stripe", "lemon"]:
				var mat = res.duplicate()
				part.set_surface_override_material(k, mat)
				accents.append([mat, res.resource_name])
	paint(second)
	bar = frame.find_child("handlebar" if m.quad else "fork", true, false)
	handle_rest = bar.transform
	for s in [1, -1]:
		var pt := Vector3(.378 * s, 1.117, .255) if m.quad else Vector3(.369 * s, 1.208, .266)
		grip_targets.append(handle_rest.affine_inverse() * pt)
	for i in m.wheels.size():
		var key: String = ["FL", "FR", "RL", "RR"][i] if m.quad else ["F", "R"][i]
		var wheel = frame.find_child("wheel_" + key, true, false)
		tires.append([wheel, wheel.basis])
		if m.quad and i < 2:
			forks.append(frame.find_child("steer_" + key, true, false))
		var strut := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = .021
		cylinder.bottom_radius = .024
		cylinder.height = 1.
		cylinder.radial_segments = 14
		var alloy := StandardMaterial3D.new()
		alloy.albedo_color = Color("a9a8a1")
		alloy.metallic = .82
		alloy.roughness = .26
		strut.mesh = cylinder
		strut.material_override = alloy
		frame.add_child(strut)
		pistons.append(strut)
	var parts := KIT.instantiate()
	for label in ["ATVHardware", "ATVPack"] if m.quad else ["MXSides", "MXSteering"]:
		var part: Node3D = parts.find_child(label, true, false)
		part.owner = null
		part.get_parent().remove_child(part)
		frame.add_child(part)
		if label == "MXSteering":
			part.reparent(bar, true)
	if m.quad:
		for item in tires:
			item[0].add_child(parts.find_child("ATVLugs", true, false).duplicate())
	parts.free()
	sync()


func paint(second: bool):
	for item in accents:
		item[0].albedo_color = (
			Color("0ab5ec" if second else "fa4517") if item[1] != "lemon" else Color("ebff3c")
		)


func segment(node: Node3D, from: Vector3, to: Vector3, span: float, forward: Vector3) -> void:
	var y := to.direction_to(from)
	var x := y.cross(forward).normalized()
	if x.length_squared() < .5:
		x = y.cross(Vector3.RIGHT).normalized()
	node.transform = Transform3D(Basis(x, y * (from.distance_to(to) / span), x.cross(y)), from)


func bend(a: Vector3, b: Vector3, pole: Vector3, len1: float, len2: float) -> Vector3:
	var axis := a.direction_to(b)
	var length := maxf(.01, a.distance_to(b))
	var t := (length * length + len1 * len1 - len2 * len2) / (2. * length)
	return a + axis * t + pole.slide(axis).normalized() * sqrt(maxf(.0001, len1 * len1 - t * t))


func sync() -> void:
	var m := vehicle
	transform = Transform3D(m.basis, m.p)
	bar.basis = handle_rest.basis * Basis(Vector3.UP, m.steer)
	for k in forks.size():
		forks[k].rotation.y = m.steer
	var compress := 0.
	for i in m.wheels.size():
		var tire = m.wheels[i]
		var obj: Node3D = tires[i][0]
		var delta: float = tire.compression
		compress += delta
		var loc: Vector3 = tire.anchor + Vector3.UP * (m.com + delta)
		if tire.front and not m.quad:
			loc.z -= delta * .19
		var piston: Node3D = pistons[i]
		var start: Vector3
		if m.quad:
			start = Vector3(loc.x * .45, .578, loc.z)
		elif tire.front:
			start = Vector3(0, .64, .596)
		else:
			start = Vector3(.074, .47, -.235)
		var axle := loc if tire.front or m.quad else loc + Vector3(.074, 0, 0)
		segment(piston, start, axle, 1., Vector3.FORWARD)
		piston.position = (start + axle) * .5
		obj.position = obj.get_parent_node_3d().to_local(frame.to_global(loc))
		obj.basis = tires[i][1] * Basis(Vector3.RIGHT, tire.angle)
	compress /= m.wheels.size()
	var rise := clampf(-compress * .66 + minf(.073, m.air * .34), 0., .154)
	var seat := Vector3(-m.lean_input * .072, (.90 if m.quad else 1.067) + rise, -.224 - .052 * m.tuck)
	var weight := .13 * smoothstep(.0, .86, m.breakout)
	var chest := Basis(Vector3.RIGHT, .30 + weight + .21 * m.tuck + .218 * m.impact + m.pitch_input * .16)
	chest = Basis(Vector3.BACK, m.lean_input * .178 - m.steer * .46) * chest
	joints.Jacket.transform = Transform3D(chest, seat)
	var neck := seat + chest * Vector3(0, .659, .018)
	joints.Helmet.transform = Transform3D(
		chest * Basis(Vector3.RIGHT, -.236 - .155 * m.tuck) * Basis(Vector3.UP, m.steer * .86), neck
	)
	peg_error = 0.
	grip_error = 0.
	for k in 2:
		var s := 1 if k == 0 else -1
		var side := "L" if k == 0 else "R"
		var shoulder := seat + chest * Vector3(s * .179, .439, .0)
		var grip: Vector3 = bar.transform * grip_targets[k]
		var elbow := bend(shoulder, grip, Vector3(s * .79, -.98, -.88), .31, .263)
		segment(joints["Sleeve" + side], shoulder, elbow, .31, Vector3.BACK)
		var sleeve: Node3D = joints["GloveSleeve" + side]
		segment(sleeve, elbow, grip, .263, Vector3.BACK)
		joints["Grip" + side].transform = Transform3D(Basis(Vector3.UP, m.steer), grip)
		grip_error = maxf(grip_error, (sleeve.transform * (Vector3.DOWN * .263)).distance_to(grip))
		var hip := seat + Vector3(.102 * s, 0, 0)
		var ankle := Vector3(.247 * s, .316, -.086) if m.quad else Vector3(.179 * s, .413, -.153)
		var knee := bend(hip, ankle, Vector3(.21 * s, 0., 1), .402, .392)
		segment(joints["Pants" + side], hip, knee, .402, Vector3.BACK)
		var boot: Node3D = joints["Boot" + side]
		segment(boot, knee, ankle, .392, Vector3.BACK)
		joints["Sole" + side].position = ankle
		peg_error = maxf(peg_error, (boot.transform * (Vector3.DOWN * .392)).distance_to(ankle))
