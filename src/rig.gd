extends Node3D
const Machine = preload("res://src/machine.gd")
const BIKE = preload("res://assets/rides/mx450.glb")
const MX_TRIM := [
	"Skins", "MXplate", "MXtank", "MXnose", "MXwing", "MXtail", "MXfork", "MXgrip",
	"Baffle", "Carbon", "Vinyl", "Titanium", "Cast", "Magnesium", "Guide"
]
const ATV = preload("res://assets/rides/quad.glb")
const PILOT = preload("res://assets/rides/pilot.glb")
const SPORT = preload("res://assets/rides/motorsport.glb")
const HEAVY = preload("res://assets/rides/heavy.glb")
const DRIVE = preload("res://assets/rides/running_gear.glb")
const DETAIL = preload("res://assets/rides/hardware.glb")
const DETAILS := ["MxPower", "AtvKit", "RailKit", "TwinKit", "TurboKit", "TruckKit"]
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
var vehicle: Machine
var showroom := false
var grip_error := 0.
var peg_error := 0.
var stance := preload("res://src/rider_stance.gd").new()

# Each part is stored once in the GLB. Per-rig instances share the imported mesh
# and a finish, but wheel rotation and the position of every joint are local.
var links := []
var finishes := {}
var needles := []
var clamp_tubes: Node3D
var slider_tubes: Node3D
var monoshock: Node3D
var axle_rest := []
var casings := []
# Visual travel and carcass response are local to this rig. Never feed a
# rendered pose back into tyre forces, replay state or multiplayer snapshots.
var hub_travel := PackedFloat32Array()
var casing_load := PackedFloat32Array()
var calipers: Array[Node3D] = []
var chain: Array[Node3D] = []
var chain_wrap: Node3D
var outfit := {}

# Stock uses the authored finish, then Ember, Glacier, Volt, Graphite.
const PAINTS := [
	Color.TRANSPARENT, Color("ff4016"), Color("c2edff"), Color("c5ee19"), Color("414859")
]
const RIMS := [Color.TRANSPARENT, Color("22232a"), Color("c78544"), Color("f7f5e7")]
const BODY_TAG := ["Skins", "", "amber", "lagoon", "scarlet", "cobalt"]
const PROJECTORS := [
	Vector3(0., 1.18, 1.08), Vector3(0., .84, 1.11), Vector3(0., 1.07, 1.42),
	Vector3(0., .78, .994), Vector3(0., 1.16, 1.692), Vector3(0., 1.1, 2.43)
]
var cab_shift := Vector3.ZERO
var body_finishes := {}
var rim_finishes := {}
var skins := []
var beams := []
var tail: OmniLight3D
var light_state := false
var brake_state := false
var dirt_step := 0


# The GLBs group many independent leaf meshes. Keep immutable mesh
# resources and rest transforms only. Each ride owns its own materials,
# nodes and moving parts, including split-screen twins.
static var libraries := {}


static func catalog(scene: PackedScene) -> Dictionary:
	if libraries.has(scene):
		return libraries[scene]
	var root := scene.instantiate()
	var sources := {}
	for child: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		sources[String(child.name)] = [child.mesh,child.transform,child.cast_shadow]
	root.free()
	libraries[scene] = sources
	return sources


func part_from(kit: Dictionary, label: String, mount: Node3D, wheel := false) -> Node3D:
	var spec: Array = kit[label]
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = spec[0]
	part.transform = spec[1]
	part.cast_shadow = spec[2]
	if label in ["CasingStamp","VentedRotor","Damper","BrakeSaddle","HalfShaft","Upright","Link","Coil"]:
		part.visibility_range_end = 52. if wheel else 38.
		part.visibility_range_end_margin = 3.
	mount.add_child(part)
	for i in part.mesh.get_surface_count():
		var source: StandardMaterial3D = part.mesh.surface_get_material(i)
		var tag := source.resource_name
		var dash := label in ["Cluster", "Needle", "RailWheel"]
		var key := tag + ("_tire" if wheel else "_dash" if dash else "")
		if not finishes.has(key):
			var coat := ShaderMaterial.new()
			var tint := source.albedo_color
			var trim := MX_TRIM.find(tag) if vehicle.kind == Machine.MX and not wheel else -1
			var printed := tag in ["PrintTwin", "PrintRail", "PrintAtv"]
			var body: bool = (
				printed or tag == BODY_TAG[vehicle.kind] or tag.begins_with("MX")
			) and not dash
			if trim >= 0:
				coat.shader = preload("res://shaders/mx_finish.gdshader")
				coat.set_shader_parameter("trim", trim)
				coat.set_shader_parameter("ink", preload("res://assets/rides/mx_print.png"))
			elif tag == "heavy_print":
				coat.shader = preload("res://shaders/heavy_print.gdshader")
				coat.set_shader_parameter("ink", preload("res://assets/rides/heavy_print.png"))
			else:
				coat.shader = preload("res://shaders/motorsport.gdshader")
				if printed:
					coat.set_shader_parameter("printed", true)
					coat.set_shader_parameter("ink", preload("res://assets/rides/sport_print.png"))
				if tag == "copper":
					# Aged exhaust tubing retains a warmer, duller oxide layer.
					tint = tint.lerp(Color("8d8475"), .64)
				coat.set_shader_parameter(
					"lamp", source.emission_energy_multiplier if source.emission_enabled else 0.
				)
				coat.set_shader_parameter("tire", wheel)
				coat.set_shader_parameter("rubber", tag in ["rubber", "rib", "Dirt"] and wheel)
				coat.set_shader_parameter("relief", tag == "woven" and wheel)
				coat.set_shader_parameter("fabric", not wheel and tag in ["woven", "canvas"])
				coat.set_shader_parameter(
					"paint", body or tag in ["cowl", "ceramic", "amber", "lagoon", "ink", "cherry"]
				)
				if key == "led":
					coat.set_shader_parameter("lamp", .36)
			coat.set_shader_parameter("finish", tint)
			coat.set_shader_parameter("grit", SAND)
			coat.set_shader_parameter("metal", source.metallic)
			coat.set_shader_parameter("gloss", 1. - source.roughness)
			if body:
				body_finishes[coat] = source.albedo_color
			if wheel and (tag == "Rim" if vehicle.kind == Machine.MX else tag in ["gold", "wire"]):
				rim_finishes[coat] = source.albedo_color
			finishes[key] = coat
		part.set_surface_override_material(i, finishes[key])
	return part


func setup(m: Machine, second: bool) -> void:
	vehicle = m
	var kit := catalog(SPORT)
	var details := catalog(DETAIL)
	var rail := m.kind == Machine.RAIL
	var twin := m.kind == Machine.TWIN
	var modular := m.caged() or twin
	var mx := catalog(BIKE) if m.kind == Machine.MX else {}
	frame = ATV.instantiate() if m.kind == Machine.UTILITY else Node3D.new()
	add_child(frame)
	frame.position.y = -m.com
	for part in frame.find_children("*", "MeshInstance3D", true, false):
		if part.name.begins_with("wheel_"):
			continue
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
				part.set_surface_override_material(k, skin)
				skins.append(skin)
	pilot = PILOT.instantiate()
	frame.add_child(pilot)
	for part in pilot.get_children():
		joints[str(part.name)] = part
		if not part is MeshInstance3D:
			continue
		for k in part.mesh.get_surface_count():
			var surface := _rider_material(part.name, part.mesh.surface_get_material(k), second)
			part.set_surface_override_material(k, surface)
	part_from(mx if mx else details, DETAILS[m.kind], frame)
	var heavy := catalog(HEAVY)
	if modular:
		if rail or twin:
			part_from(kit, "Rail" if rail else "Twin", frame)
			part_from(kit, "RailCarrier" if rail else "TwinCarrier", frame)
		elif m.kind == Machine.UTV:
			cab_shift = Vector3(.342, .23, 0.)
			part_from(heavy, "UTV", frame)
		elif m.kind == Machine.TRUCK:
			cab_shift = Vector3(.38, .375, .09)
			part_from(heavy, "Truck", frame)
			var spare := Node3D.new()
			frame.add_child(spare)
			spare.position = Vector3(0., 1.256, -1.674)
			spare.basis = Basis(Vector3.RIGHT, .125) * Basis(Vector3.BACK, PI * .5)
			var rear: Machine.Tire = m.wheels.back()
			part_from(details, "CasingStamp", spare, true).scale = Vector3(
				rear.width, rear.radius, rear.radius
			)
			for name_part in ["Balloon", ["Trail", "Scoop", "Hardpack"][m.tire], "BeadHub"]:
				var wheel := part_from(kit, name_part, spare, true)
				wheel.scale = Vector3(rear.width, rear.radius, rear.radius)
		bar = part_from(kit, "TwinBars" if twin else "RailWheel", frame)
		if m.caged():
			bar.position += cab_shift
			var cluster := part_from(kit, "Cluster", frame)
			cluster.position = Vector3(0., 1.075, .394) + cab_shift
			cluster.rotation.x = .51
			for sign_x in [1, -1]:
				var needle := part_from(kit, "Needle", cluster)
				needle.position = Vector3(.092 * sign_x, 0., -.016)
				needles.append(needle)
	elif mx:
		part_from(mx, "Bodywork", frame)
		bar = Node3D.new()
		bar.name = "fork"
		frame.add_child(bar)
		bar.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-27.)), Vector3(0., 1.075, .332374))
		part_from(mx, "Steering", frame).reparent(bar, true)
		clamp_tubes = part_from(mx, "Clamp", bar)
		slider_tubes = part_from(mx, "Sliders", bar)
		monoshock = part_from(mx, "Monoshock", frame)
	else:
		bar = frame.find_child("handlebar", true, false)
		var parts := catalog(KIT)
		for label in ["ATVHardware", "ATVPack"]:
			part_from(parts, label, frame)
		part_from(heavy, "QuadLamps", frame)
		part_from(kit, "Utility", frame)
	handle_rest = bar.transform
	for s in [1, -1]:
		var pt := Vector3(.378 * s, 1.117, .255) if m.quad else Vector3(.369 * s, 1.208, .266)
		if m.caged():
			pt = Vector3(.161 * s, .949, .234) + cab_shift
		elif twin:
			pt = Vector3(.363 * s, 1.034, .258)
		grip_targets.append(handle_rest.affine_inverse() * pt)
	for i in m.wheels.size():
		var w = m.wheels[i]
		var key: String = ["FL", "FR", "RL", "RR"][i] if m.quad else ["F", "R"][i]
		var mount := frame
		if m.quad and w.front:
			if modular:
				mount = Node3D.new()
				frame.add_child(mount)
				mount.position = w.anchor + Vector3.UP * m.com
			else:
				mount = frame.find_child("steer_" + key, true, false)
			forks.append(mount)
		if not m.quad and w.front:
			mount = bar
		var axle: Node3D
		if modular or mx:
			axle = Node3D.new()
			mount.add_child(axle)
			axle.name = "wheel_" + key
			if mx:
				axle.transform = Transform3D(Basis.IDENTITY, w.anchor + Vector3.UP * m.com)
				if w.front:
					axle.transform = handle_rest.affine_inverse() * axle.transform
		else:
			# Retain the utility quad's steering transforms while swapping wheels.
			axle = frame.find_child("wheel_" + key, true, false)
			for child in axle.get_children():
				child.free()
		tires.append([axle, axle.basis])
		axle_rest.append(axle.position)
		var tire_scale := Vector3(w.width, w.radius, w.radius)
		var cover := "Balloon" if m.quad else "MXcasing"
		var tread: String = ["Trail", "Ribbed" if w.front else "Scoop", "Hardpack"][m.tire]
		if mx and m.tire != 1:
			tread = "Enduro" if m.tire == 0 else "Packed"
		var rubber := []
		for name_part in [cover, tread, "BeadHub" if m.quad else "MXspokes"]:
			var library := mx if mx and name_part not in ["Ribbed", "Scoop"] else kit
			var wheel_mesh := part_from(library, name_part, axle, true)
			wheel_mesh.scale = tire_scale
			if name_part == "Scoop":
				var proud := 1. + (m.paddle - 1.) * .14
				wheel_mesh.scale *= Vector3(1., proud, proud)
			if name_part == cover or name_part == tread:
				rubber.append(wheel_mesh)
		# Raised lettering and molded ribs must deform with the casing.
		var stamp := part_from(details, "CasingStamp", axle, true)
		stamp.scale = tire_scale
		rubber.append(stamp)
		casings.append(rubber)
		hub_travel.append(0.)
		casing_load.append(0.)
		if m.quad:
			var spring := part_from(kit, "Coil", frame)
			pistons.append(spring)
			part_from(details, "Damper", spring).rotation.y = PI if w.anchor.x > 0. else 0.
			part_from(details, "VentedRotor", axle).scale = tire_scale
			var saddle := part_from(details, "BrakeSaddle", mount)
			saddle.scale = tire_scale
			calipers.append(saddle)
			# Triangulated wishbones, upper link and steering or drive shaft.
			var arms := []
			for k in 3:
				arms.append(part_from(kit, "Link", frame))
			arms.append(part_from(details, "HalfShaft", frame))
			arms.append(part_from(kit, "Upright", frame))
			links.append(arms)
		else:
			if w.front:
				var travel_link := Node3D.new()
				mount.add_child(travel_link)
				pistons.append(travel_link)
			else:
				pistons.append(part_from(mx, "Arm", mount))
	if not m.quad:
		var drive := catalog(DRIVE)
		for i in 2:
			var rotor := "FrontRotor" if i == 0 else "RearRotor"
			var axle: Node3D = tires[i][0]
			part_from(drive, rotor, axle)
			calipers.append(part_from(drive, rotor + "Caliper", axle.get_parent_node_3d()))
			var span := Node3D.new()
			frame.add_child(span)
			chain.append(span)
			part_from(drive, "RollerChain", span)
		part_from(drive, "RearSprocket", tires[1][0])
		chain_wrap = part_from(drive, "ChainWrap", frame)
		part_from(drive, "Countershaft", frame)
	_make_projectors()
	sync()


func _make_projectors() -> void:
	# A warm flood lights the foreground. A cooler pencil beam extends down
	# the course. Both are unshadowed and shared between split viewports.
	for near in [false, true]:
		var light := SpotLight3D.new()
		frame.add_child(light)
		light.position = PROJECTORS[vehicle.kind]
		light.basis = Basis.looking_at(Vector3(0., -.26 if near else -.097, 1.))
		light.spot_angle = 43. if near else 21.
		light.spot_angle_attenuation = 4.8 if near else 4.1
		light.spot_range = 25. if near else 86.
		light.spot_attenuation = .89 if near else .47
		light.light_color = Color("ffe2ae" if near else "fff4df")
		light.light_energy = 18. if near else 32.
		light.light_specular = .22
		light.visible = false
		if not vehicle.quad:
			light.reparent(bar, true)
		beams.append(light)
	tail = OmniLight3D.new()
	frame.add_child(tail)
	var rear: float = [1.05, 1., 1.53, .925, 1.64, 2.36][vehicle.kind]
	tail.position = Vector3(0., .83, -rear - .24)
	tail.light_color = Color("ff3316")
	tail.omni_range = 2.08
	tail.light_energy = .116
	tail.light_specular = .16
	tail.visible = false


func headlights(on: bool) -> void:
	if on == light_state:
		return
	light_state = on
	# Keep the stop lens emissive during the day. In direct sunlight
	# the spill from the lamp should barely tint the ground.
	tail.visible = on or brake_state
	tail.light_energy = (.108 if on else .023) if brake_state else .041
	for beam in beams:
		beam.visible = on
	if finishes.has("led"):
		finishes.led.set_shader_parameter("lamp", 5.4 if on else .36)


func paint(index: int) -> void:
	var tint: Color = PAINTS[clampi(index, 0, PAINTS.size() - 1)]
	for mat in body_finishes:
		mat.set_shader_parameter("finish", tint if tint.a > 0. else body_finishes[mat])
	for mat in skins:
		mat.set_shader_parameter("race_colour", tint)


func graphics(style: int):
	for mat in outfit.values():
		mat.set_shader_parameter("kit_style",style)
	if finishes.has("heavy_print"):
		finishes.heavy_print.set_shader_parameter("graphics", style)
	for mat in body_finishes:
		mat.set_shader_parameter("graphics", style)
	for mat in skins:
		mat.set_shader_parameter("graphics", style)


func rims(index: int) -> void:
	var tint: Color = RIMS[clampi(index, 0, RIMS.size() - 1)]
	for mat in rim_finishes:
		mat.set_shader_parameter("finish", tint if tint.a > 0. else rim_finishes[mat])


func dust(amount: float) -> void:
	var step := roundi(clampf(amount, 0., 1.) * 255.)
	if dirt_step == step:
		return
	dirt_step = step
	for mat in finishes.values():
		mat.set_shader_parameter("buildup", step / 255.)
	for mat in skins:
		mat.set_shader_parameter("buildup", step / 255.)
	for mat in outfit.values():
		mat.set_shader_parameter("buildup", step / 255.)


# Share materials within one rider. Separate instances let the two outfits
# gather spray independently even when both wear the same colors.
func _rider_material(part: StringName, source: StandardMaterial3D, second: bool) -> ShaderMaterial:
	var tag := source.resource_name
	var trousers := part.begins_with("Pants")
	var cloth := tag in ["team", "weave", "milk", "kit"] and part not in ["Helmet", "GripL", "GripR"]
	var low := part.begins_with("Sole") or part.begins_with("Boot")
	var zone := "pants" if trousers else ("feet" if low else ("fabric" if cloth else "gear"))
	var key := tag + zone
	if outfit.has(key):
		return outfit[key]
	var mat := ShaderMaterial.new()
	var tint := source.albedo_color
	var printed := tag in ["kit", "decal"]
	if printed or tag in ["team", "stripe"]:
		tint = Color("0788bf" if second else "e6360d")
		if not cloth:
			tint = Color("0ab5ec" if second else "fa4517")
	if cloth:
		mat.shader = preload("res://shaders/cloth.gdshader")
		mat.set_shader_parameter("trousers", trousers)
	else:
		mat.shader = preload("res://shaders/rider_gear.gdshader")
		mat.set_shader_parameter("rough", source.roughness)
		mat.set_shader_parameter("metal", source.metallic)
		mat.set_shader_parameter("lens", tag == "iridium")
		if tag == "iridium" and DisplayServer.get_name() != "headless":
			mat.set_shader_parameter("erg",vehicle.sand.texture())
			mat.set_shader_parameter("warp",vehicle.sand.weather_texture())
			mat.set_shader_parameter("vista",preload("res://assets/study/afternoon.hdr"))
			mat.set_shader_parameter("range_profile",preload("res://assets/sky/ranges.png"))
		if tag=="leather":
			mat.set_shader_parameter("panel_patch",true)
			mat.set_shader_parameter("patch_mask",preload("res://assets/rides/mx_print.png"))
		mat.set_shader_parameter("knitted",tag in ["webbing","knit","leather"])
		mat.set_shader_parameter("shell", tag in ["shell", "stripe", "iridium", "decal"])
		mat.set_shader_parameter("fouling", .74 if low else .405 if trousers else .206)
	if printed:
		mat.set_shader_parameter("printed", true)
		mat.set_shader_parameter("ink_map", preload("res://assets/rides/racing_kit.png"))
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("wear", SAND)
	outfit[key] = mat
	return mat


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
func tire_profile(i: int, wheel: Node3D, tire: Machine.Tire, response: float) -> void:
	var m := vehicle
	var local_down := wheel.global_basis.transposed() * -m.basis.y
	var bottom := Vector2(local_down.y, local_down.z).normalized()
	var load_ratio := 1. if m.parked else 0.
	if tire.contact:
		load_ratio = tire.force * m.wheels.size() / (m.mass * Machine.G)
	var flex: float = [.031, .075, .015][m.pressure] * minf(1.54, sqrt(maxf(0., load_ratio)))
	casing_load[i] = lerpf(casing_load[i],flex,response)
	flex = casing_load[i]
	var free_width := (m.footprint - 1.) * .72 + .065*tire.bend
	var profile := Vector4(bottom.x, bottom.y, flex, free_width)
	for rubber in casings[i]:
		rubber.set_instance_shader_parameter("profile", profile)
		rubber.set_instance_shader_parameter("pickup", tire.grit)
		rubber.set_instance_shader_parameter("scrub", Vector2(tire.sidewall*flex,tire.tread_loss))


# The two runs are the common external tangents of the sprockets. Their
# ends follow the swingarm while the countershaft stays on the chassis.
func chain_line(rear: Vector3):
	var head := Vector3(.098, .414, -.156)
	var hub := rear + Vector3.RIGHT * .098
	var axis := hub.direction_to(head)
	var lift := axis.cross(Vector3.RIGHT)
	var taper := (.122 - .04) / hub.distance_to(head)
	# Phase repeats after two links to preserve the alternating plates.
	# Keep motion on replayable transforms, independent of vehicle speed.
	var wheel: Machine.Tire = vehicle.wheels[1]
	var phase := wrapf(wheel.angle * 48. / TAU, -1., 1.)
	var wrap := Basis(Vector3.RIGHT, phase * TAU / 48.)
	chain_wrap.transform = Transform3D(Basis(Vector3.RIGHT, lift, axis) * wrap, rear)
	for i in 2:
		var radial := axis * taper + lift * sqrt(1. - taper * taper) * (1. if i == 0 else -1.)
		segment(chain[i], hub + radial * .122, head + radial * .04, .576, lift)
		chain[i].get_child(0).position.y = phase * (-.016 if i == 0 else .016)


func sync(dt := 0.) -> void:
	var m := vehicle
	# Absorb chatter at the contact threshold. Bound the offset to 2.5 cm
	# on hard landings and reset immediately on seeks and teleports.
	var snap := dt <= 0. or dt > .1 or m.parked or showroom or position.distance_squared_to(m.p) > 64.
	var response := 1. if snap else 1. - exp(-34. * dt)
	transform = Transform3D(m.basis, m.p)
	var braking := m.brake > .11
	if brake_state != braking and finishes.has("stop"):
		brake_state = braking
		tail.visible = light_state or braking
		tail.light_energy = (.108 if light_state else .023) if braking else .041
		finishes.stop.set_shader_parameter("lamp", 4.2 if braking else 1.3)
	var steering := Basis(Vector3.UP, m.steer)
	if m.caged():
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
		if showroom:
			# A level workshop slab meets the unloaded hub at exactly one radius.
			delta = 0.
		elif m.parked:
			# Align each stationary wheel with the surface directly under it.
			# There is no dynamic suspension solve until the rider sets off.
			var patch: Vector3 = m.p + m.basis * (tire.anchor - Vector3.UP * tire.radius)
			var rise := m.sand.tire_height(patch.x, patch.z) - patch.y - .006
			delta = clampf(rise / maxf(.5, m.basis.y.y), -m.sag, m.travel - m.sag)
		hub_travel[i] = clampf(lerpf(hub_travel[i],delta,response),delta-.025,delta+.025)
		delta = hub_travel[i]
		compress += delta
		var loc: Vector3 = tire.anchor + Vector3.UP * (m.com + delta)
		if tire.front and not m.quad:
			loc.z -= delta * .19
		if m.quad:
			var side := signf(loc.x)
			var rail := m.kind == Machine.RAIL
			var twin := m.kind == Machine.TWIN
			var heavy := m.kind == Machine.UTV or m.kind == Machine.TRUCK
			var upper := Vector3(loc.x * .45, .578, loc.z)
			if rail:
				upper = Vector3(
					side * .322, .811 if tire.front else .836, 1.148 if tire.front else -.895
				)
			elif twin:
				upper = Vector3(
					side * .165, .563 if tire.front else .667, .604 if tire.front else -.478
				)
			elif m.kind == Machine.UTV:
				upper = (
					Vector3(.414 * side, .966, 1.214)
					if tire.front
					else Vector3(.468 * side, 1.093, -1.015)
				)
			elif m.kind == Machine.TRUCK:
				upper = (
					Vector3(.529 * side, 1.196, 1.456)
					if tire.front
					else Vector3(.568 * side, 1.326, -1.383)
				)
			var upright: Vector3 = loc - Vector3.RIGHT * side * tire.width * .32
			var leg := upright + Vector3.DOWN * (.097 if heavy else .071 if rail else .042)
			var inboard := (
				Vector3(.218 * side, .381, loc.z) if rail else Vector3(.117 * side, .264, loc.z)
			)
			var span := .272 if rail else .123
			var up := Vector3.UP * (.143 if rail else .091)
			if heavy:
				var truck := m.kind == Machine.TRUCK
				inboard = Vector3((.343 if truck else .249) * side, .53 if truck else .433, loc.z)
				span = .322 if truck else .286
				up = Vector3.UP * .195
			segment(pistons[i], upper, leg, 1., Vector3.FORWARD)
			segment(links[i][0], inboard + Vector3.BACK * span, leg, 1., Vector3.DOWN)
			segment(links[i][1], inboard - Vector3.BACK * span, leg, 1., Vector3.DOWN)
			segment(links[i][2], inboard + up, leg + up, 1., Vector3.BACK)
			segment(links[i][3], inboard, loc, 1., Vector3.DOWN)
			links[i][4].position = leg + up * .5
			links[i][4].scale = Vector3.ONE * up.y
		obj.position = obj.get_parent_node_3d().to_local(frame.to_global(loc))
		obj.basis = tires[i][1] * Basis(Vector3.RIGHT, tire.angle)
		tire_profile(i, obj, tire, response)
		if m.quad:
			# Parent turns with the knuckle, the saddle must not spin.
			calipers[i].position = obj.position
		else:
			calipers[i].transform = Transform3D(tires[i][1], obj.position)
			if tire.front:
				# The sleeve is fixed at the crown and the slider at the hub.
				# Both stay rigid through the full stroke, even at steering lock.
				var crown := handle_rest.affine_inverse() * Vector3(0., 1.116, .365)
				segment(pistons[i], crown, obj.position, 1., Vector3.BACK)
				var rake: Basis = pistons[i].basis.orthonormalized()
				clamp_tubes.transform = Transform3D(rake, crown)
				slider_tubes.transform = Transform3D(rake, obj.position)
			else:
				segment(pistons[i], Vector3(0., .457, -.222), loc, .533, Vector3.DOWN)
				var clevis: Vector3 = pistons[i].transform * (Vector3.DOWN * .117)
				segment(monoshock, Vector3(0., .845, -.099), clevis, 1., Vector3.BACK)
				chain_line(loc)
	compress /= m.wheels.size()
	var belted := m.caged()
	var twin_rider := m.kind == Machine.TWIN
	stance.sample(m, compress)
	var peg := Vector3(.247, .316, -.086) if m.quad else Vector3(.179, .413, -.153)
	if twin_rider:
		peg = Vector3(.264, .332, -.055)
	var seat := Vector3(0., .625, -.145) + cab_shift if belted else stance.hips(m, peg)
	var chest := lean_to_grips(stance.shoulders(m), seat)
	joints.Jacket.transform = Transform3D(chest, seat)
	joints.Helmet.transform = stance.helmet(m, chest, seat)
	var bar_rotation := bar.basis * handle_rest.basis.inverse()
	peg_error = 0.
	grip_error = 0.
	for k in 2:
		var s := 1 if k == 0 else -1
		var side := "L" if k == 0 else "R"
		var shoulder := seat + chest * Vector3(s * .179, .439, .0)
		var grip: Vector3 = bar.transform * grip_targets[k]
		var pole := Vector3(s * .74, -.94, -.79)
		if not belted:
			# Elbows flare as the rider loads the front, leaving the hand
			# firmly on the bar through all steering and suspension travel.
			var outer := maxf(0., -s*stance.outside)
			var brace := clampf(m.tuck + stance.catch + stance.prepare + stance.brace*.7, 0., 1.)
			pole = Vector3(s * (1. + .32 * brace + .14*outer), -.64 + .55 * brace + .24*outer, -.92)
		var elbow := bend(shoulder, grip, pole, .31, .263)
		segment(joints["Sleeve" + side], shoulder, elbow, .31, Vector3.BACK)
		var sleeve: Node3D = joints["GloveSleeve" + side]
		# Keep the elbow cup on the outside of its bend. A fixed +Z pole
		# flips it when the forearm passes through horizontal at full lock.
		segment(sleeve, elbow, grip, .263, shoulder - elbow)
		var palm := bar_rotation
		if not belted and k == 1:
			palm *= Basis(Vector3.RIGHT, -.27 * maxf(0., m.throttle))
		joints["Grip" + side].transform = Transform3D(palm, grip)
		grip_error = maxf(grip_error, (sleeve.transform * (Vector3.DOWN * .263)).distance_to(grip))
		var hip := seat + Vector3(.102 * s, 0, 0)
		var ankle := Vector3(peg.x * s, peg.y, peg.z)
		pole = Vector3(((.21 if m.quad else .13) + .20*maxf(0., s*stance.outside)) * s, 0., 1)
		if belted:
			ankle = Vector3(.113 * s, .496, .392) + cab_shift
			pole = Vector3(.01 * s, 1., .36)
		var knee := bend(hip, ankle, pole, .402, .392)
		segment(joints["Pants" + side], hip, knee, .402, Vector3.BACK)
		var boot: Node3D = joints["Boot" + side]
		segment(boot, knee, ankle, .392, Vector3.BACK)
		joints["Sole" + side].position = ankle
		peg_error = maxf(peg_error, (boot.transform * (Vector3.DOWN * .392)).distance_to(ankle))
