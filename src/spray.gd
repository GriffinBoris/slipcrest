extends MultiMeshInstance3D
# Coarse packets sample the actual bed. The vertex shader splits each
# packet into a spray of individual grains. Suspended fines mix with air.
# None of these visual samples adds volume to Sand.fly()'s deposits.
const SprayFrame = preload("res://src/spray_frame.gd")
const COUNT := 212
const MAX_GRIT := 940
const GRAINS_PER_PACKET := 48
var rng := RandomNumberGenerator.new()
var seeds := []
var pending := 0.
var head := 0
var grit_mesh := MultiMesh.new()
var clouds := SprayFrame.new()
var lifetime := 0.
var grit_points := PackedVector3Array()
var grit_velocity := PackedVector3Array()
var grit_size := PackedFloat32Array()
var grit_age := PackedFloat32Array()
var clumps := PackedFloat32Array()
var skipped := PackedByteArray()
var active := 0
# Spectators see the same wheel impulses. Limit cosmetic work with distance.
var stream_scale := 1.
var grit_limit := MAX_GRIT
var emit_budget := 0.
var revision := -1
var previous := Vector3.ZERO
# Per-wheel contact history. The front and rear axle share the render budget.
var contact := [null, null, null, null]
var origin := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var thrust := [0., 0., 0., 0.]
var sideways := [0., 0., 0., 0.]
var jet_fraction := 0.
var front_share := 0.
var hold := [0., 0.]
var sand_budget := [0., 0.]


# Each patch has four vertices per fragment. The shader separates them
# in world space using the velocity, age and cohesion of the parent.
static var clusters := {}


static func grit_cluster(grains := GRAINS_PER_PACKET) -> ArrayMesh:
	if clusters.has(grains):
		return clusters[grains]
	var corners := [Vector2(-1., -1.), Vector2(1., -1.), Vector2(1., 1.), Vector2(-1., 1.)]
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in grains:
		for p: Vector2 in corners:
			vertices.append(Vector3(p.x, p.y, i))
		for index in [0, 1, 2, 0, 2, 3]:
			indices.append(4 * i + index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var aggregate := ArrayMesh.new()
	aggregate.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/grit.gdshader")
	# The sub-pixel grain fringe resolves over the shared dust volumes.
	mat.render_priority = 1
	aggregate.surface_set_material(0, mat)
	clusters[grains] = aggregate
	return aggregate


func _ready():
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = COUNT
	multimesh.visible_instance_count = 0
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://shaders/plume.gdshader")
	custom_aabb = AABB(Vector3(-1, -1, -1) * 50000, Vector3.ONE * 100000.)
	seeds.resize(COUNT)
	grit_mesh.transform_format = MultiMesh.TRANSFORM_3D
	grit_mesh.use_colors = true
	grit_mesh.use_custom_data = true
	grit_mesh.instance_count = MAX_GRIT
	grit_mesh.visible_instance_count = 0
	grit_points.resize(MAX_GRIT)
	grit_velocity.resize(MAX_GRIT)
	grit_size.resize(MAX_GRIT)
	grit_age.resize(MAX_GRIT)
	clumps.resize(MAX_GRIT)
	skipped.resize(MAX_GRIT)
	grit_mesh.mesh = grit_cluster()
	var gravel := MultiMeshInstance3D.new()
	gravel.multimesh = grit_mesh
	gravel.custom_aabb = custom_aabb
	gravel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gravel)
	add_child(shadow_cloud(multimesh))


# Let the sun cast a fractional moving shadow into the rut and across
# the spray itself. The light pass reuses the uploaded puff transforms.
static func shadow_cloud(batch: MultiMesh) -> MultiMeshInstance3D:
	var shade := MultiMeshInstance3D.new()
	shade.multimesh = batch
	shade.custom_aabb = AABB(Vector3.ONE * -50000., Vector3.ONE * 100000.)
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shade.material_override = ShaderMaterial.new()
	shade.material_override.shader = preload("res://shaders/dust_shadow.gdshader")
	return shade


# Keep the same ballistic packets and deposits at both detail levels.
# Only the number of sub-pixel grains drawn around each packet changes.
func detail(reduced: bool):
	var shape := grit_cluster(16 if reduced else GRAINS_PER_PACKET)
	if grit_mesh.mesh != shape:
		grit_mesh.mesh = shape


func distance_budget(distance:float, rank:int, lean:=false):
	stream_scale = (1.-.82*smoothstep(14.,106.,distance))/(1.+.43*maxi(0,rank-1))
	grit_limit = maxi(66,roundi(MAX_GRIT*stream_scale))
	detail(lean or rank>0 or distance>24.)

func reset(m):
	rng.seed = m.sand.world_seed ^ hash(m.p)
	revision = m.sand.revision
	emit_budget = 0.
	pending = 0.
	head = 0
	active = 0
	grit_mesh.visible_instance_count = 0
	contact.fill(null)
	jet_fraction = 0.
	hold.fill(0.)
	sand_budget.fill(0.)
	seeds.fill(null)
	clouds = SprayFrame.new()
	multimesh.visible_instance_count = 0


# Use signed shear sampled at the contact, before the next wheel impulse.
# A coasting, locked or unloaded tyre cannot launch a powered fan.
func loaded_wheels(m) -> float:
	var pickup := 0.
	# Compute the front share once for both the dust and grit streams.
	var rolling := smoothstep(.18, 2., Vector2(m.v.x, m.v.z).length())
	front_share = rolling * minf(.62, .10 + .32 * m.brake + m.skid * .062 + .32 * m.wheels[0].strike)
	var driving: bool = not m.clutch_pressed and absf(m.throttle) > .06
	for i in m.wheels.size():
		var tire = m.wheels[i]
		thrust[i] = 0.
		sideways[i] = 0.
		if not tire.contact or tire.force < 5.:
			contact[i] = null
			continue
		var at: Vector3 = tire.hit + Vector3.UP * (tire.sink + .049)
		if driving and not tire.front and not tire.roost.is_zero_approx():
			var load := smoothstep(.04, 1., tire.force * m.wheels.size() / (m.mass * m.G))
			var slip: float = tire.shear * signf(m.throttle)
			var spin := maxf(.74 * smoothstep(.75, 3.95, slip), smoothstep(1., 8., slip))
			if tire.speed * m.throttle <= 0.:
				spin = 0.
			else:
				var angle := smoothstep(.4, 3.8, absf(tire.lateral_slip))
				sideways[i] = maxf(m.powerslide, m.power_oversteer) * angle * signf(tire.lateral_slip) * load
			var pull: float = spin * load * absf(m.throttle) * (.67 + .33 * tire.loose)
			thrust[i] = maxf(pull, absf(sideways[i]))
			pickup = maxf(pickup, thrust[i])
			# Once the hub is buried, tread carries grains up the back of
			# the tyre before they clear the pit lip.
			if m.rut_depth > .16 and thrust[i] > 0.:
				var deep := smoothstep(.16, .65, m.rut_depth)
				at += tire.roost.slide(Vector3.UP).normalized() * tire.radius * .68 * deep
				at.y += deep * tire.radius * 1.16
				at.y = maxf(at.y, m.sand.height(at.x, at.z) + .033)
		# A recovery or a new contact starts a fresh sweep.
		origin[i] = (
			at if contact[i] == null or contact[i].distance_squared_to(at) > 25. else contact[i]
		)
		contact[i] = at
	return pickup


func wheel(m, jet := false) -> int:
	var rear := 2 if m.quad else 1
	if jet:
		if m.quad and thrust[3] > 0. and rng.randf() * (thrust[2] + thrust[3]) >= thrust[2]:
			return 3
		return rear
	# Front tyres raise light fans during braking and landing.
	var front := rng.randf() < front_share
	var i := 0 if front else rear
	if m.quad:
		i += rng.randi() & 1
		if contact[i] == null:
			i = i ^ 1
	if contact[i] == null and front_share > 0.:
		i = rear if front else 0
		if m.quad and contact[i] == null:
			i = i ^ 1
	return i


# Each grain starts at the actual swept patch and receives only the
# remaining fraction of the frame's flight. This also follows a pivot turn.
func source(m, i: int, side: float, age: float) -> Vector3:
	var edge: Vector3 = m.basis.x * side * m.wheels[i].width * .52
	return contact[i].lerp(origin[i], age) + edge


func impulse(m, i: int, intensity: float, side: float) -> Vector3:
	var tire = m.wheels[i]
	var kick: Vector3 = tire.roost
	var speed: float = m.v.dot(m.basis.z)
	var flow := smoothstep(.1, 13., absf(speed))
	if kick.is_zero_approx():
		kick = Vector3.UP * (.55 + intensity) - m.basis.z * signf(speed) * intensity * 1.7
		kick += m.basis.x * clampf(tire.lateral_slip * .32, -2.5, 2.5)
	var fan: float = tire.plow * (.69 + .73 * flow) + tire.strike * 3.
	if tire.front:
		# The steering tire parts the surface like a bow wave. A heavy
		# touchdown blows the grains to both sides of the contact.
		kick += m.v.slide(Vector3.UP) * .31
		kick += m.basis.x * side * (1.12 + fan * 1.86)
		kick.y = .53 * kick.y + .5 * fan
	else:
		kick += m.basis.x * side * fan
		kick.y += .51 * fan + .61 * flow * maxf(0., m.throttle)
		# At speed the rising lugs throw a fast fringe above the main arc.
		# A stationary burnout already gets its lift from the buried tread.
		var rim: float = absf(tire.speed * tire.radius)
		kick.y += minf(7., .24 * rim) * thrust[i] * flow
		# Widen a powered slide toward the moving sidewall.
		if sideways[i] != 0.:
			var left: Vector3 = m.basis.x.slide(Vector3.UP).normalized()
			kick += left * sideways[i] * minf(5.8, 1.5 + absf(tire.lateral_slip) * .74)
	return kick


func spray(m, dt: float, intensity: float, roost: float):
	if intensity > 0.:
		var curtain := maxf(m.power_oversteer, m.powerslide) * roost
		emit_budget = minf(93., emit_budget + dt * stream_scale * (intensity * 845. + roost * 495. + curtain * 635.))
	else:
		emit_budget = 0.
	var count_new := clampi(int(emit_budget),0,grit_limit-active)
	emit_budget = minf(emit_budget,count_new+1.)
	for j in count_new:
		emit_budget -= 1.
		var i := wheel(m)
		var tire = m.wheels[i]
		if contact[i] == null:
			continue
		var scatter := rng.randf_range(-1., 1.)
		var kick := impulse(m, i, intensity, scatter)
		# Sub-frame positions fill gaps between consecutive tyre contacts.
		var lag := (j + rng.randf()) / count_new
		grit_points[active] = source(m, i, scatter, lag)
		# Mix the faster grains riding the lug tips into the denser spray.
		# Even a slow frame samples both parts of the fan.
		var tip: float = thrust[i]
		var packet_size := rng.randf()
		var scale_speed := rng.randf_range(.55, 1.18 + .16 * tip)
		# A low sliding sheet separates from the high-speed tips. Large
		# damp fragments have a narrow spread and land close to the cut.
		var sheet := smoothstep(.56,.98,packet_size)
		kick.y *= 1.-.48*sheet
		kick += m.basis.x * scatter * sheet * (1.4+2.8*absf(sideways[i]))
		# A lug releases grit over part of its rotation. The body of
		# the fan stays low, with faster particles clearing the bank.
		if tip > 0.:
			var opening: float = .34 * tip * (1. - .46 * tire.moisture)
			kick = kick.rotated(m.basis.x, opening * rng.randf_range(-.64, .7))
			kick += m.basis.x * scatter * opening * 3.1
		grit_velocity[active] = (
			kick.limit_length(13.5) * scale_speed
			+ m.basis.x * scatter * (.48 + .65 * roost)
			+ Vector3.UP * rng.randf_range(-.21, .33)
		)
		# Wet fines cohere into larger, darker fragments. Preserve the
		# launch moisture while the tire crosses another seam.
		clumps[active] = tire.moisture
		skipped[active] = 0
		grit_velocity[active] *= 1. - .16 * clumps[active]
		grit_age[active] = dt * (lag - 1.)
		grit_size[active] = (
			.49 + .28 * tip + (1.58 + .52 * tire.loose) * pow(packet_size, 2.9 - .7 * tip)
		)
		grit_size[active] *= 1. + .61 * clumps[active] + .29 * absf(sideways[i])
		active += 1
	# A trailing fan stays visible through the top of its arc. Fade it
	# earlier as the rider departs on a jump.
	var fast := smoothstep(9., 28., m.v.length())
	lifetime = 1.15 - maxf(.56 * fast, minf(.5, m.air))
	var count := 0
	for i in active:
		var age := grit_age[i] + dt
		if age > lifetime:
			continue
		var vel := grit_velocity[i]
		var fraction := 1.-smoothstep(.48,2.7,grit_size[i])
		var relative: Vector3 = vel - m.sand.air * (.064+.16*fraction)
		var step := minf(dt, age)
		var drag := (.073+.105*fraction)*(1.-.41*clumps[i]) * relative.length()
		var dv := (Vector3.DOWN * 9.81 - relative * drag) * step
		var p := grit_points[i] + (vel + .5 * dv) * step
		vel += dv
		var bounced := skipped[i]
		var size := grit_size[i]
		if vel.y < .4:
			var floor_y: float = m.sand.height(p.x, p.z)
			if p.y <= floor_y:
				# A glancing dry impact kicks off one much smaller skipping
				# spray. Wet grains stick, as in the physical parcel solver.
				if bounced or vel.length_squared() < 14.:
					continue
				var shatter := fposmod(size * 23.17, 1.)
				if shatter >= .27 * (1. - clumps[i]):
					continue
				var n: Vector3 = m.sand.normal(p.x, p.z)
				var approach := -vel.dot(n)
				var tangent := vel.slide(n)
				if approach < .35 or tangent.length_squared() < 3.24:
					continue
				bounced = 1
				p.y = floor_y + .018
				vel = tangent * .52 + n * minf(1.4, .25 + approach * .21)
				# A skip changes speed and size without restarting the lifetime.
				size *= .57
		grit_points[count] = p
		grit_velocity[count] = vel
		grit_size[count] = size
		skipped[count] = bounced
		grit_age[count] = age
		clumps[count] = clumps[i]
		# Render the rounded values held by the replay, including a ricochet.
		_draw_grain(count, p, vel, grit_size[count], clumps[count], grit_age[count], lifetime)
		count += 1
	active = count
	grit_mesh.visible_instance_count = active


func _draw_grain(i: int, p: Vector3, vel: Vector3, size: float, wet: float, age: float, span: float):
	var fade := 1. - smoothstep(span - .21, span, age)
	# Keep a stable seed when the packed live list changes index.
	var seed := fposmod(size * 37.71, 1.)
	grit_mesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
	grit_mesh.set_instance_color(i, Color(size * .19, wet, seed, fade))
	grit_mesh.set_instance_custom_data(i, Color(vel.x, vel.y, vel.z, age))


# Only nine floats per active packet. Replay reconstructs all 48 grains
# from the same seed without copying their geometry or storing simulation state.
class Flight:
	var dust: SprayFrame
	var lifespan: float
	var points: PackedVector3Array
	var velocity: PackedVector3Array
	var size: PackedFloat32Array
	var moisture: PackedFloat32Array
	var age: PackedFloat32Array


func snapshot() -> Flight:
	var frame := Flight.new()
	frame.dust = clouds
	frame.lifespan = lifetime
	frame.points = grit_points.slice(0, active)
	frame.velocity = grit_velocity.slice(0, active)
	frame.size = grit_size.slice(0, active)
	frame.moisture = clumps.slice(0, active)
	frame.age = grit_age.slice(0, active)
	return frame


func display(frame: Flight):
	frame.dust.draw(multimesh)
	for i in frame.points.size():
		_draw_grain(
			i, frame.points[i], frame.velocity[i], frame.size[i],
			frame.moisture[i], frame.age[i], frame.lifespan
		)
	grit_mesh.visible_instance_count = frame.points.size()


# Impact and sliding effects only. The simulation owns the corresponding drag
# and displacement. A continuous scrape gets one burst followed by a thin tail.
func rider_contact(at: Vector3, velocity: Vector3, dt: float):
	scrape(0, at, velocity, dt)


func scrape(slot: int, at: Vector3, velocity: Vector3, dt: float):
	var speed := velocity.length()
	if speed < 1.15 or dt <= 0.:
		return
	var intensity := clampf(.18 + speed * .046, .22, 1.)
	var burst: bool = hold[slot] <= 0.
	hold[slot] = .136
	sand_budget[slot] += dt * (14. + intensity * 34.)
	if burst:
		sand_budget[slot] += 3. + 10. * intensity
	var push := velocity.slide(Vector3.UP).limit_length(24.) * .108
	while sand_budget[slot] >= 1.:
		sand_budget[slot] -= 1.
		var normal := Vector3.UP * rng.randf_range(.62, 1.38 + float(burst))
		var kick := push + normal + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * 2.41
		var origin := at + kick.slide(Vector3.UP) * .063 + Vector3.UP * .085
		seeds[head] = [
			origin,
			kick,
			0.,
			rng.randf_range(.74, 1.6),
			intensity,
			rng.randf(),
			rng.randf(),
			2.15,
			false
		]
		head = (head + 1) % COUNT
		for j in 9:
			if active >= MAX_GRIT:
				break
			grit_points[active] = origin
			grit_velocity[active] = kick * rng.randf_range(.41, 1.47) + Vector3.UP * rng.randf()
			grit_age[active] = 0.
			clumps[active] = 0.
			skipped[active] = 0
			grit_size[active] = rng.randf_range(.35, 1.23)
			active += 1


# Approximate drag over the short ballistic spray. Only the real
# parcels in Sand.fly() can deposit mass when the fan lands.
static func arc_point(puff: Array) -> Vector3:
	var velocity: Vector3 = puff[1]
	var age: float = puff[2]
	var flight := age / (1. + .06 * age * velocity.length())
	return puff[0] + (velocity + Vector3.DOWN * 4.905 * age) * flight


func sync(m, dt: float, fresh:=true):
	if m.sand.revision != revision or m.p.distance_squared_to(previous) > 400.:
		reset(m)
	previous = m.p
	if dt <= 0.:
		return
	for i in hold.size():
		hold[i] = maxf(0., hold[i] - dt)
	if fresh and m.disabled > 0. and m.scrub_velocity.length_squared() > 1.:
		var incoming: Vector3 = m.scrub_velocity
		if m.disabled > m.CRASH_TIME - .095:
			incoming = m.crash_velocity
		scrape(1, m.body_contact, incoming, dt)
	var intensity := clampf(m.v.length() * .018 + m.skid * .066 + .41 * m.sand_work, 0., 1.)
	var pickup := loaded_wheels(m) if fresh else 0.
	if not fresh:contact.fill(null)
	var roost := pickup
	for tire in m.wheels:
		if tire.contact:
			roost = maxf(roost, tire.strike)
	intensity = maxf(intensity, roost)
	var on: bool = fresh and m.grounded and m.disabled <= 0. and intensity > .055
	spray(m, dt, intensity if on else 0., roost)
	if on:
		# At speed the camera passes a released grain in a tenth of a
		# second. Trade drifting dust for frequent, short granular jets.
		var fast := smoothstep(8., 24., m.v.length()) * smoothstep(.05, .54, pickup)
		var share := minf(.9, .72 * pickup + .63 * fast)
		pending += dt * maxf(.32,stream_scale) * (14. + intensity * 89. + roost * 29. + fast * 75.)
		var count := int(pending)
		pending -= count
		for j in count:
			jet_fraction += share
			var jet := jet_fraction >= 1. and pickup > 0.
			if jet:
				jet_fraction -= 1.
			var i := wheel(m, jet)
			if contact[i] == null:
				continue
			var wet: float = m.wheels[i].moisture
			var side := rng.randf_range(-1., 1.)
			var vel := impulse(m, i, intensity, side * (.43 if jet else 1.))
			if jet:
				vel = vel.limit_length(8.6 + fast * 4.) * rng.randf_range(.81, 1.18)
				# The finest grains entrained by a moving tire retain some
				# forward velocity, filling the space behind its contact.
				vel += m.v * fast * rng.randf_range(.05, .26)
				vel = vel.rotated(m.basis.x, (.14 - .27 * (j + .5) / count) * thrust[i])
				vel += m.basis.x * side * thrust[i] * .88
				vel.y += rng.randf_range(.52, 1.43)
			else:
				vel *= rng.randf_range(.61, 1.04)
				vel += m.basis.x * side * 1.54 + m.v * .044
				vel.y += rng.randf_range(.17, .58)
			var lag := (j + rng.randf_range(.12, .88)) / count
			var pos := source(m, i, side, lag)
			seeds[head] = [
				pos,
				vel,
				dt * (lag - 1.),
				rng.randf_range(.84, 1.18) - fast * .43 if jet else rng.randf_range(.89, 1.96),
				intensity * (1. - (.19 if jet else .79) * wet),
				rng.randf(),
				rng.randf(),
				fast if jet else 1.71 - .83 * roost,
				jet
			]
			head = (head + 1) % COUNT
	clouds = SprayFrame.new()
	for i in COUNT:
		var puff = seeds[i]
		if not puff:
			continue
		puff[2] += dt
		var age: float = puff[2]
		var f: float = age / puff[3]
		if f >= 1.:
			seeds[i] = null
			continue
		var density: float = puff[4]
		if puff[8]:
			var arc := arc_point(puff)
			var span: float = (
				(.127 + .23 * puff[7] + (.75 + 1.13 * puff[7]) * age) * (.83 + .41 * puff[6])
			)
			var opacity := density * (.46 + .27 * float(puff[7])) * (1. - smoothstep(.28, 1., f))
			if puff[1].y < age * 9.81 and arc.y < m.sand.height(arc.x, arc.z):
				seeds[i] = null
				continue
			clouds.add(arc, Vector3(span * 1.31, span, 1.), Color(-puff[5], puff[6], f, opacity))
			continue
		var radius: float = .157 + (1.07 + .85 * puff[6]) * sqrt(f) * density
		# Integrate the gust over the life of the fine dust. Coarse grains
		# above follow a ballistic path with much less wind coupling.
		var delta: Vector4 = m.sand.wind_frame - m.sand.airflow(m.sand.clock - age)
		var travel: Vector3 = m.sand.DOWNWIND * delta.x + m.sand.CROSSWIND * delta.y
		var drift := travel * (.51 * smoothstep(0., .72, age)) + Vector3.DOWN * .24 * age
		# Fines peel off the low edge of the fan and roll into the wake.
		# This uses puff age, so a pause or replay never advances the curl.
		var eddy:float=TAU*puff[6]+age*4.17
		drift+=((m.sand.CROSSWIND*sin(eddy)) + Vector3.UP*cos(eddy))*.19*age
		var point: Vector3 = puff[0] + puff[1] * ((1. - exp(-3.74 * age)) / 3.74) + drift
		var alpha := (1. - f) * (1. - f) * density * .078 * float(puff[7])
		clouds.add(point, Vector3(radius * 1.22, radius, 1.), Color(puff[5], puff[6], f, alpha))
	clouds.draw(multimesh)
