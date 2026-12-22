extends Node3D

# One shared effect for the two cameras. A visible pulse is emitted only
# when a moving bank actually transported volume at the last physics step.
const Sand = preload("res://src/sand.gd")
const Spray = preload("res://src/spray.gd")
const SprayFrame = preload("res://src/spray_frame.gd")
# 120 Hz, two seconds per flight, two riders with four wheels each.
const MAX_PARCELS := 2 * 120 * 2 * 4
const CAP := 72
const GRAINS := 192
const RANGE_SQ := 34. * 34.
var core_frame := SprayFrame.new()
var dust_frame := SprayFrame.new()
var grit_frame := SprayFrame.new()
var core := MultiMesh.new()
var dust := MultiMesh.new()
var grit := MultiMesh.new()
var pulses: Array[Pulse] = []
var observed := {}
var revision := -1
var stamp := -1.


class Pulse:
	var birth: float
	var origin: Vector3
	var forward: Vector3
	var across: Vector3
	var gust: Vector3
	var energy: float
	var turn: float
	var damp: float


func _batch(batch: MultiMesh, mesh: Mesh, count: int, plume: bool):
	var item := MultiMeshInstance3D.new()
	item.layers = 1
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.custom_aabb = AABB(Vector3.ONE * -50000., Vector3.ONE * 100000.)
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = plume
	batch.use_colors = not plume
	batch.mesh = mesh
	batch.instance_count = count
	batch.visible_instance_count = 0
	item.multimesh = batch
	add_child(item)


func _ready():
	var cloud := QuadMesh.new()
	var puff := ShaderMaterial.new()
	puff.shader = preload("res://shaders/plume.gdshader")
	cloud.material = puff
	_batch(dust, cloud, CAP, true)
	_batch(core, cloud, MAX_PARCELS, true)
	add_child(Spray.shadow_cloud(core))
	var clump := SphereMesh.new()
	clump.radius = .0046
	clump.height = .0071
	clump.radial_segments = 8
	clump.rings = 3
	var pigment := StandardMaterial3D.new()
	pigment.vertex_color_use_as_albedo = true
	pigment.roughness = .91
	pigment.metallic_specular = .12
	clump.material = pigment
	_batch(grit, clump, GRAINS, false)


func clear():
	pulses.clear()
	observed.clear()
	stamp = -1.
	core_frame = SprayFrame.new()
	dust_frame = SprayFrame.new()
	grit_frame = SprayFrame.new()
	if is_node_ready():
		core.visible_instance_count = 0
		dust.visible_instance_count = 0
		grit.visible_instance_count = 0


func _release(sand: Sand, riders: Array):
	for old in observed.keys():
		if not old in sand.slides:
			observed.erase(old)
	for fan in sand.slides:
		if fan.transport < .026 or fan.last - observed.get(fan, -1.) < .068:
			continue
		observed[fan] = fan.last
		var dist := RANGE_SQ
		for rider in riders:
			var pos := Vector2(rider.p.x, rider.p.z)
			dist = minf(dist, pos.distance_squared_to(fan.position))
		if dist >= RANGE_SQ:
			continue
		# Keep this independent of the random stream used by tire physics.
		# Follow the same curved front as the transfer solver. A widening
		# slide spreads the available grit over both trailing margins.
		var spans := ceili(fan.width / .56)
		var lateral := Vector2(-fan.direction.y, fan.direction.x)
		for i in spans:
			var t := (i + .5) * 2. / spans - 1.
			var trail := minf(.24, fan.width * .21) * t * t
			var q := fan.position + lateral * (.5 * fan.width * t) - fan.direction * trail
			var pulse := Pulse.new()
			pulse.birth = fan.last
			pulse.damp = sand.strata(q.x, q.y).y
			pulse.origin = Vector3(q.x, sand.height(q.x, q.y) + .071, q.y)
			var n := sand.support(q.x, q.y)
			var tangent := Vector3(fan.direction.x, 0., fan.direction.y).slide(n).normalized()
			pulse.forward = tangent * fan.speed
			pulse.across = tangent.cross(n) * (fan.width / spans)
			pulse.gust = sand.air.slide(n) * .115
			pulse.energy = sqrt(fan.transport) * (1. - smoothstep(100., RANGE_SQ, dist))
			pulse.energy *= 1. - .42 * absf(t)
			pulse.turn = float(hash(Vector3(q.x, fan.age, q.y)) & 65535) / 65535.
			if pulses.size() == CAP:
				pulses.pop_front()
			pulses.append(pulse)


# The inner stream follows the actual conserved mass shared by both
# riders, including any partial deposit or ricochet. Predict from the last
# staggered 30 Hz update using the same integrator as Sand.fly(). Never
# advance the real parcel or add a second hand-authored deposit.
func _parcels(sand: Sand):
	grit_frame = SprayFrame.new()
	core_frame = SprayFrame.new()
	for packet in sand.in_flight:
		var volume := packet.amount * Sand.PITCH * Sand.PITCH
		if volume < .000002:
			continue
		var dt := clampf(sand.clock - packet.update, 0., .03334)
		var dv := packet.acceleration(sand.air) * dt
		var at := packet.pos + (packet.velocity + .5 * dv) * dt
		var velocity := packet.velocity + dv
		var age := packet.age + dt
		# Air drag and the lateral spread at launch diffuse the packet.
		# Optical depth scales with volume per projected area.
		var dry := 1. - packet.moisture
		var width := .076 + .89 * packet.spread.length() * Sand.PITCH
		width += age * (.138 + .34 * dry + .16 * (packet.fineness if packet.fineness>=0. else .5))
		if packet.bounced:
			width *= .61
		var span := width + .029 * velocity.length()
		# Stretched dry tufts break up as they climb out of the slipstream.
		var fade := 1.-.69*dry*smoothstep(.19,.67,age)
		var opacity := minf(1.48, 409. * volume / (span * width))*fade
		if opacity < .013:
			continue
		# The sign of y marks a dense parcel, as opposed to entrained dust.
		var phase := fposmod(packet.amount * 111.71, 1.)
		var seed := Color(phase, -1. - packet.moisture, age * .5, opacity)
		core_frame.add(at, Vector3(span, width, 1.), seed)
		core_frame.headings.append(velocity)
		# Dense, freshly detached pieces travel with the actual mass
		# parcel, then fragment into its dust. Wet clods cohere longer.
		var life := .22 + .48 * packet.moisture
		if age < life and volume > .000024 and grit_frame.centers.size() < GRAINS / 2:
			var scale_r := clampf(pow(volume, .3333) * 37., .9, 4.5)
			scale_r *= 1. - smoothstep(.42 * life, life, age)
			var wobble := sin(phase * TAU + age * 18.)
			var dims := Vector3(1. + .24 * wobble, .93, 1. - .24 * wobble) * scale_r
			var tint := Color("b48555").lerp(Color("613c21"), .29 * phase + .67 * packet.moisture)
			grit_frame.add(at, dims, tint)
		if core_frame.centers.size() == MAX_PARCELS:
			break
	core_frame.draw(core)


func snapshot() -> Array:
	return [core_frame, dust_frame, grit_frame]


func display(frame: Array):
	frame[0].draw(core)
	frame[1].draw(dust)
	frame[2].draw(grit)


func sync(sand: Sand, riders: Array, dt: float):
	if revision != sand.revision:
		clear()
		revision = sand.revision
	if dt <= 0. or sand.clock <= stamp:
		return
	stamp = sand.clock
	_parcels(sand)
	if not sand.slides.is_empty() or not observed.is_empty():
		_release(sand, riders)
	if pulses.is_empty():
		grit_frame.draw(grit)
		return
	var count := 0
	dust_frame = SprayFrame.new()
	for pulse in pulses:
		var age := stamp - pulse.birth
		if age >= .52:
			continue
		pulses[count] = pulse
		var f := age / .52
		var point := pulse.origin + age * (pulse.forward * .64 + pulse.gust)
		point.y += .091 * f
		var size := (.448 + .664 * sqrt(f)) * (.58 + .54 * pulse.energy)
		var volume := Vector3(size * 1.26, size * .71, 1.)
		# Cohesive clods shed much less fine dust than a dry crest.
		var opacity := .36 * pulse.energy * (1. - f) * (1. - f) * (1. - .87 * pulse.damp)
		dust_frame.add(point, volume, Color(pulse.turn, 1. - pulse.turn, f, opacity))
		count += 1
		if age > .25:
			continue
		for i in 5:
			if grit_frame.centers.size() >= GRAINS:
				break
			var a := pulse.turn * TAU + i * 2.399963
			var v := pulse.forward * (1. + .37 * cos(a)) + pulse.across * .67 * sin(a)
			v.y += (.54 + .51 * cos(a * 1.7)) * (1. - .43 * pulse.damp)
			var p := pulse.origin + (pulse.across * .37 * sin(a)) + v * age
			p.y -= 4.905 * age * age
			if age > .073 and p.y < sand.height(p.x, p.z):
				continue
			var r := pulse.energy * (1.30 + .78 * cos(a * 2.)) * (1. - smoothstep(.14, .25, age))
			r *= 1. + .51 * pulse.damp
			var size_v := Vector3(1., .75 + .34 * sin(a), 1.18) * r
			var sand_tint := Color("834122").lerp(Color("eeb875"), .5 + .5 * sin(a))
			grit_frame.add(p, size_v, sand_tint.lerp(Color("774022"), .64 * pulse.damp))
	pulses.resize(count)
	dust_frame.draw(dust)
	grit_frame.draw(grit)
