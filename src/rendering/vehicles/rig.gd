extends Node3D
const Machine = preload("res://src/simulation/vehicles/machine.gd")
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
var test_travel := 0.
var grip_error: float:
	get: return stance.GripError
var peg_error: float:
	get: return stance.PegError
var stance := preload("res://src/rendering/vehicles/RiderStance.cs").new()

# Each part is stored once in the GLB. Per-rig instances share the imported mesh
# and a finish, but wheel rotation and the position of every joint are local.
var links := []
var finishes := {}
var needles := []
var clamp_tubes: Node3D
var slider_tubes: Node3D
var monoshock: Node3D
var casings := []
# Visual travel and carcass response are local to this rig. Never feed a
# rendered pose back into tyre forces, replay state or multiplayer snapshots.
var gear := preload("res://src/rendering/vehicles/RunningGear.cs").new()
var hub_travel: PackedFloat32Array:
	get: return gear.Travel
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
		# Fine hub hardware is already inside the wheel silhouette.
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	stance.Bind(pilot, joints, handle_rest.basis, grip_targets[0], grip_targets[1], cab_shift)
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
	gear.Bind(frame, bar, handle_rest.basis, forks, needles, tires.size())
	for i in tires.size():
		gear.BindWheel(i, tires[i][0], tires[i][1], pistons[i], calipers[i], casings[i], links[i] if m.quad else [])
	if not m.quad:
		gear.BindDrive(clamp_tubes, slider_tubes, monoshock, chain_wrap, chain, handle_rest)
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


func sync(dt := 0.) -> void:
	var m := vehicle
	gear.Sync(self, m.physics, m.sand.soil, stance, m.pressure, dt, showroom, test_travel)
	var braking := m.brake > .11
	if brake_state != braking and finishes.has("stop"):
		brake_state = braking
		tail.visible = light_state or braking
		tail.light_energy = (.108 if light_state else .023) if braking else .041
		finishes.stop.set_shader_parameter("lamp", 4.2 if braking else 1.3)
