extends Node3D
const Machine = preload("res://src/machine.gd")
const BIKE = preload("res://assets/rides/moto.glb")
const ATV = preload("res://assets/rides/quad.glb")
const PILOT = preload("res://assets/rides/pilot.glb")
const SPORT = preload("res://assets/rides/motorsport.glb")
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

# Each part is stored once in the GLB. Per-rig instances share the imported mesh
# and a finish, but wheel rotation and the position of every joint are local.
var links := []
var finishes := {}
var needles := []
var axle_bind := [[], []]
var axle_rest := []
var casings := []


func part_from(kit: Node, label: String, mount: Node3D, wheel := false) -> Node3D:
	var part: MeshInstance3D = kit.find_child(label, true, false).duplicate()
	mount.add_child(part)
	for i in part.mesh.get_surface_count():
		var source: StandardMaterial3D = part.mesh.surface_get_material(i)
		var tag := source.resource_name
		var key := tag + ("_tire" if wheel else "")
		if not finishes.has(key):
			var coat := ShaderMaterial.new()
			coat.shader = preload("res://shaders/motorsport.gdshader")
			coat.set_shader_parameter("finish", source.albedo_color)
			coat.set_shader_parameter("grit", SAND)
			coat.set_shader_parameter("metal", source.metallic)
			coat.set_shader_parameter("gloss", 1. - source.roughness)
			coat.set_shader_parameter(
				"lamp", source.emission_energy_multiplier if source.emission_enabled else 0.
			)
			coat.set_shader_parameter("tire", wheel)
			coat.set_shader_parameter("paint", tag in ["cowl", "amber", "lagoon", "ink", "cherry"])
			finishes[key] = coat
		part.set_surface_override_material(i, finishes[key])
	return part


func setup(m: Machine, second: bool) -> void:
	vehicle = m
	var kit := SPORT.instantiate()
	var rail := m.kind == Machine.RAIL
	var twin := m.kind == Machine.TWIN
	frame = Node3D.new() if rail or twin else (ATV if m.quad else BIKE).instantiate()
	add_child(frame)
	frame.position.y = -m.com
	for part in frame.find_children("*", "MeshInstance3D", true, false):
		if part.name.begins_with("wheel_"):
			continue
		for k in part.mesh.get_surface_count():
			var source: StandardMaterial3D = part.mesh.surface_get_material(k)
			var hardware := part.name == "fork_fittings" and not m.quad
			if hardware or (source.albedo_texture and source.normal_texture):
				var skin := ShaderMaterial.new()
				skin.shader = preload("res://shaders/shell.gdshader")
				if hardware:
					skin.set_shader_parameter("hardware", true)
					skin.set_shader_parameter("alloy", source.albedo_color)
				else:
					skin.set_shader_parameter("paint", source.albedo_texture)
					skin.set_shader_parameter("details", source.normal_texture)
					skin.set_shader_parameter("finish", source.roughness_texture)
				if not m.quad:
					var front := part.name.begins_with("fork")
					skin.set_shader_parameter("fork", front)
					# Mesh and wheel share a parent, either the fork or the chassis.
					axle_bind[0 if front else 1].append([skin, part.basis.inverse()])
				skin.set_shader_parameter(
					"rest", frame.global_transform.affine_inverse() * part.global_transform
				)
				skin.set_shader_parameter("dust", SAND)
				skin.set_shader_parameter("quad", m.quad)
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
	if rail or twin:
		part_from(kit, "Rail" if rail else "Twin", frame)
		part_from(kit, "RailCarrier" if rail else "TwinCarrier", frame)
		bar = part_from(kit, "RailWheel" if rail else "TwinBars", frame)
		if rail:
			var cluster := part_from(kit, "Cluster", frame)
			cluster.position = Vector3(0., 1.075, .394)
			cluster.rotation.x = .51
			for sign_x in [1, -1]:
				var needle := part_from(kit, "Needle", cluster)
				needle.position = Vector3(.092 * sign_x, 0., -.016)
				needles.append(needle)
	else:
		bar = frame.find_child("handlebar" if m.quad else "fork", true, false)
		var parts := KIT.instantiate()
		for label in ["ATVHardware", "ATVPack"] if m.quad else ["MXSides", "MXSteering"]:
			var part: Node3D = parts.find_child(label, true, false)
			part.owner = null
			part.get_parent().remove_child(part)
			frame.add_child(part)
			if label == "MXSteering":
				part.reparent(bar, true)
		parts.free()
	handle_rest = bar.transform
	for s in [1, -1]:
		var pt := Vector3(.378 * s, 1.117, .255) if m.quad else Vector3(.369 * s, 1.208, .266)
		if rail:
			pt = Vector3(.161 * s, .949, .234)
		elif twin:
			pt = Vector3(.363 * s, 1.034, .258)
		grip_targets.append(handle_rest.affine_inverse() * pt)
	for i in m.wheels.size():
		var w = m.wheels[i]
		var key: String = ["FL", "FR", "RL", "RR"][i] if m.quad else ["F", "R"][i]
		var mount := frame
		if m.quad and w.front:
			if rail or twin:
				mount = Node3D.new()
				frame.add_child(mount)
				mount.position = w.anchor + Vector3.UP * m.com
			else:
				mount = frame.find_child("steer_" + key, true, false)
			forks.append(mount)
		if not m.quad and w.front:
			mount = bar
		var axle: Node3D
		if rail or twin:
			axle = Node3D.new()
			mount.add_child(axle)
			axle.name = "wheel_" + key
		else:
			# Retain the original fork and steering transforms while swapping wheels.
			axle = frame.find_child("wheel_" + key, true, false)
			for child in axle.get_children():
				child.free()
		tires.append([axle, axle.basis])
		axle_rest.append(axle.position)
		var tire_scale := Vector3(w.width, w.radius, w.radius)
		var cover := "Balloon" if m.quad else "Enduro"
		var tread: String = ["Trail", "Ribbed" if w.front else "Scoop", "Hardpack"][m.tire]
		var rubber := []
		for name_part in [cover, tread, "BeadHub" if m.quad else "EnduroHub"]:
			var wheel_mesh := part_from(kit, name_part, axle, true)
			wheel_mesh.scale = tire_scale
			if name_part == cover or name_part == tread:
				rubber.append(wheel_mesh)
		casings.append(rubber)
		if m.quad:
			pistons.append(part_from(kit, "Coil", frame))
			# Triangulated wishbones, upper link and steering or drive shaft.
			var arms := []
			for k in 4:
				arms.append(part_from(kit, "Link", frame))
			arms.append(part_from(kit, "Upright", frame))
			links.append(arms)
		else:
			pistons.append(part_from(kit, "Link", frame))
	kit.free()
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


# Reach by leaning from the hips. With the bars at full lock, the far
# shoulder must rotate forward before the elbow solution can reach the hand.
func lean_to_grips(chest: Basis, seat: Vector3) -> Basis:
	const REACH := .568
	for iteration in 2:
		for k in 2:
			var arm := chest * Vector3(.179 if k == 0 else -.179, .439, 0.)
			var grip: Vector3 = bar.transform * grip_targets[k] - seat
			if arm.distance_squared_to(grip) <= REACH * REACH:
				continue
			var cosine := (
				(arm.length_squared() + grip.length_squared() - REACH * REACH)
				/ (2. * arm.length() * maxf(.001, grip.length()))
			)
			var swing := arm.angle_to(grip) - acos(clampf(cosine, -1., 1.))
			chest = Basis(arm.cross(grip).normalized(), swing) * chest
	return chest


# Only the two rubber meshes respond to pressure. Project the load into the
# spinning wheel's local plane so the footprint stays on the bottom as it rolls.
func tire_profile(i: int, wheel: Node3D, tire: Machine.Tire) -> void:
	var m := vehicle
	var local_down := wheel.global_basis.transposed() * -m.basis.y
	var bottom := Vector2(local_down.y, local_down.z).normalized()
	var load_ratio := 1. if m.parked else 0.
	if tire.contact:
		load_ratio = tire.force * m.wheels.size() / (m.mass * Machine.G)
	var flex: float = [.031, .075, .015][m.pressure] * minf(1.54, sqrt(maxf(0., load_ratio)))
	var free_width := (m.footprint - 1.) * .72
	var profile := Vector4(bottom.x, bottom.y, flex, free_width)
	for rubber in casings[i]:
		rubber.set_instance_shader_parameter("profile", profile)


func sync() -> void:
	var m := vehicle
	transform = Transform3D(m.basis, m.p)
	var steering := Basis(Vector3.UP, m.steer)
	if m.kind == Machine.RAIL:
		steering = Basis(Vector3.BACK, -2.2 * m.steer)
		needles[0].rotation.z = 2.27 * (clampf(m.speed() * .621371192 / 60., 0., 2.) - 1.)
		needles[1].rotation.z = 2.27 * (clampf(m.rpm / 5000., 0., 2.) - 1.)
	bar.basis = handle_rest.basis * steering
	for k in forks.size():
		forks[k].rotation.y = m.steer
	var compress := 0.
	for i in m.wheels.size():
		var tire = m.wheels[i]
		var obj: Node3D = tires[i][0]
		var delta: float = tire.compression
		if m.parked:
			# Align each stationary wheel with the surface directly under it.
			# There is no dynamic suspension solve until the rider sets off.
			var patch: Vector3 = m.p + m.basis * (tire.anchor - Vector3.UP * tire.radius)
			var rise := m.sand.height(patch.x, patch.z) - patch.y - .006
			delta = clampf(rise / maxf(.5, m.basis.y.y), -m.sag, m.travel - m.sag)
		compress += delta
		var loc: Vector3 = tire.anchor + Vector3.UP * (m.com + delta)
		if tire.front and not m.quad:
			loc.z -= delta * .19
		if m.quad:
			var side := signf(loc.x)
			var rail := m.kind == Machine.RAIL
			var twin := m.kind == Machine.TWIN
			var upper := Vector3(loc.x * .45, .578, loc.z)
			if rail:
				upper = Vector3(
					side * .322, .811 if tire.front else .836, 1.148 if tire.front else -.895
				)
			elif twin:
				upper = Vector3(
					side * .165, .563 if tire.front else .667, .604 if tire.front else -.478
				)
			var upright: Vector3 = loc - Vector3.RIGHT * side * tire.width * .32
			var leg := upright + Vector3.DOWN * (.071 if rail else .042)
			var inboard := (
				Vector3(.218 * side, .381, loc.z) if rail else Vector3(.117 * side, .264, loc.z)
			)
			var span := .272 if rail else .123
			var up := Vector3.UP * (.143 if rail else .091)
			segment(pistons[i], upper, leg, 1., Vector3.FORWARD)
			segment(links[i][0], inboard + Vector3.BACK * span, leg, 1., Vector3.DOWN)
			segment(links[i][1], inboard - Vector3.BACK * span, leg, 1., Vector3.DOWN)
			segment(links[i][2], inboard + up, leg + up, 1., Vector3.BACK)
			segment(links[i][3], inboard, loc, 1., Vector3.DOWN)
			links[i][4].position = leg + up * .5
			links[i][4].scale = Vector3.ONE * up.y
		else:
			var start := Vector3(0, .64, .596) if tire.front else Vector3(.074, .47, -.235)
			var axle := loc if tire.front else loc + Vector3(.074, 0, 0)
			segment(pistons[i], start, axle, 1., Vector3.FORWARD)
		obj.position = obj.get_parent_node_3d().to_local(frame.to_global(loc))
		obj.basis = tires[i][1] * Basis(Vector3.RIGHT, tire.angle)
		tire_profile(i, obj, tire)
		if not m.quad:
			var displacement: Vector3 = obj.position - axle_rest[i]
			for binding in axle_bind[i]:
				binding[0].set_shader_parameter("axle_offset", binding[1] * displacement)
	compress /= m.wheels.size()
	var rail_driver := m.kind == Machine.RAIL
	var twin_rider := m.kind == Machine.TWIN
	var rise := clampf(-compress * .66 + minf(.073, m.air * .34), 0., .154)
	var seat_h := .825 if twin_rider else (.90 if m.quad else 1.067)
	var seat := Vector3(-m.lean_input * .072, seat_h + rise, -.224 - .052 * m.tuck)
	var weight := .13 * smoothstep(.0, .86, m.breakout)
	# Shift along the saddle when loading the front or hanging back on a wheelie.
	var load_shift := m.pitch_input * (.06 if m.grounded else .018)
	seat.z += load_shift
	seat.y += maxf(0., load_shift) * .65
	var chest := Basis(
		Vector3.RIGHT, .30 + weight + .21 * m.tuck + .218 * m.impact + m.pitch_input * .16
	)
	chest = Basis(Vector3.BACK, m.lean_input * .178 - m.steer * .46) * chest
	if rail_driver:
		seat = Vector3(0., .625, -.145)
		chest = Basis(Vector3.BACK, -.083 * m.steer) * Basis(Vector3.RIGHT, -.037 + .085 * m.impact)
	else:
		if not m.quad:
			seat.y = minf(seat.y, 1.155)
		else:
			seat.y = minf(seat.y, 1.043)
		chest = lean_to_grips(chest, seat)
	joints.Jacket.transform = Transform3D(chest, seat)
	var neck := seat + chest * Vector3(0, .659, .018)
	var look_down := .065 if rail_driver else -.236 - .155 * m.tuck
	joints.Helmet.transform = Transform3D(
		chest * Basis(Vector3.RIGHT, look_down) * Basis(Vector3.UP, m.steer * .86), neck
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
		joints["Grip" + side].transform = Transform3D(steering, grip)
		grip_error = maxf(grip_error, (sleeve.transform * (Vector3.DOWN * .263)).distance_to(grip))
		var hip := seat + Vector3(.102 * s, 0, 0)
		var ankle := Vector3(.247 * s, .316, -.086) if m.quad else Vector3(.179 * s, .413, -.153)
		var pole := Vector3(.21 * s, 0., 1)
		if twin_rider:
			ankle = Vector3(.264 * s, .332, -.055)
		elif rail_driver:
			ankle = Vector3(.113 * s, .496, .392)
			pole = Vector3(.01 * s, 1., .36)
		var knee := bend(hip, ankle, pole, .402, .392)
		segment(joints["Pants" + side], hip, knee, .402, Vector3.BACK)
		var boot: Node3D = joints["Boot" + side]
		segment(boot, knee, ankle, .392, Vector3.BACK)
		joints["Sole" + side].position = ankle
		peg_error = maxf(peg_error, (boot.transform * (Vector3.DOWN * .392)).distance_to(ankle))
