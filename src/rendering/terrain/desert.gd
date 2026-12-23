extends Node3D
var key := DirectionalLight3D.new()
var env := Environment.new()
var sky_mat := ShaderMaterial.new()
const CYCLE := 5
const CYCLE_LENGTH := 720.
const MOON := Vector3(1., .608, 1.)
var cycle_time := 0.
var lamp_needed := false
var cloud_state := Vector4.ZERO
var sun_dir := MOON.normalized()
var moon_dir := MOON.normalized()
static var weather_map: ImageTexture


static func _clouds():
	if weather_map:
		return
	# Generate the optical density field once. Clouds and their shadows
	# sample several differently oriented scales of the same field.
	var field := FastNoiseLite.new()
	field.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	field.seed = 2971
	field.frequency = .017
	field.fractal_type = FastNoiseLite.FRACTAL_FBM
	field.fractal_octaves = 6
	field.fractal_gain = .52
	var cells := field.get_seamless_image(512, 512, false, false, .19)
	cells.generate_mipmaps()
	weather_map = ImageTexture.create_from_image(cells)
	RenderingServer.global_shader_parameter_set("cloud_cells", weather_map)


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_clouds()
	var we := WorldEnvironment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	sky_mat.shader = preload("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("clouds", preload("res://assets/sky/dusk.hdr"))
	sky_mat.set_shader_parameter("daylight", preload("res://assets/sky/daylight.hdr"))
	sky_mat.set_shader_parameter("afternoon", preload("res://assets/study/afternoon.hdr"))
	sky_mat.set_shader_parameter("ranges", preload("res://assets/sky/ranges.png"))
	env.sky.sky_material = sky_mat
	env.sky.radiance_size = Sky.RADIANCE_SIZE_512
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color("90b8ef")
	env.ambient_light_sky_contribution = .335
	env.ambient_light_energy = .409
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	# Leave room for sand glare and polished metal without clipping gear.
	env.tonemap_exposure = 1.10
	env.tonemap_agx_contrast = 1.48
	env.adjustment_enabled = true
	env.adjustment_saturation = .938
	env.fog_enabled = true
	env.fog_density = .00055
	env.fog_light_color = Color("c7c4ca")
	env.fog_light_energy = .545
	env.fog_sun_scatter = .081
	env.fog_sky_affect = .0
	env.ssao_enabled = true
	env.ssao_radius = .51
	env.ssil_radius = 2.14
	env.ssil_intensity = 1.11
	env.ssil_sharpness = .68
	env.ssil_normal_rejection = .72
	env.ssao_power = 1.82
	env.ssao_intensity = 3.05
	env.glow_enabled = true
	env.glow_intensity = .092
	env.glow_bloom = .003
	we.environment = env
	add_child(we)
	add_child(key)
	if DisplayServer.get_name() != "headless":
		add_child(preload("res://src/world/camp.gd").new())
	key.light_color = Color("fff0df")
	key.light_energy = 3.06
	key.shadow_enabled = true
	# Distant dunes already have the sun horizon. Concentrate the four
	# shadow cascades near the tires to avoid streaks on grazing slopes.
	# Use filtered shadow maps with a bounded kernel. The contact-hardening
	# search was especially expensive when sand filled the garage view.
	key.light_angular_distance = 0.
	key.shadow_bias = .041
	key.shadow_normal_bias = .84
	key.directional_shadow_max_distance = 90.
	key.directional_shadow_split_1 = .066
	key.directional_shadow_split_2 = .148
	key.directional_shadow_split_3 = .394
	key.directional_shadow_blend_splits = true
	key.shadow_blur = 1.36
	key.look_at(-Vector3(1., .608, 1.), Vector3.UP)


func quality(high: bool, full_detail := true, economy := false, district := false) -> void:
	env.ssao_enabled = high and full_detail
	env.ssil_enabled = high and full_detail
	env.glow_enabled = high and not economy
	if not full_detail:
		env.volumetric_fog_enabled = false
	# Baked dune horizons take over beyond the two local shadow cascades.
	var short_range := economy or district
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if short_range else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	key.directional_shadow_split_1 = .195 if short_range else .066
	if short_range:
		key.directional_shadow_max_distance = 42. if economy else 51.
	else:
		key.directional_shadow_max_distance = 94. if high and full_detail else 74.


# Fixed presets use baked horizons. The day cycle traces its own sun path.
const SUN := ["fff0df", "ffad72", "99bdff", "ffcb86"]
const ENERGY := [3.06, 2.06, .40, 1.22]
const FILL := ["90b8ef", "c3a7c3", "8daaff", "edb584"]
const AMBIENT := [.409, .39, .122, .57]
const HAZE := ["c7c4ca", "f29074", "778dc5", "efac6c"]
const DENSITY := [.00055, .00072, .00058, .0137]
const HAZE_ENERGY := [.545, .542, .104, .664]
const SCATTER := [.081, .245, .026, .16]
var climate := -1
var storm_time := 0.
var front := Vector4.ZERO
var shimmer := true
var budget := 1.
const DUSK_LENGTH := 180.
var dusk_time := 0.
var sky_stamp := -1.
var receivers: Array[Node] = []


func begin_dusk():
	dusk_time = 0.
	sky_stamp = -1.


func _dusk(dt: float):
	if dt <= 0. and sky_stamp >= 0.:
		return
	if sky_stamp == DUSK_LENGTH:
		return
	dusk_time = minf(DUSK_LENGTH, dusk_time + dt)
	var gold := .34 + .66 * smoothstep(0., 64., dusk_time)
	var night := smoothstep(60., DUSK_LENGTH, dusk_time)
	var sink := smoothstep(58., 111., dusk_time)
	var slope := lerpf(.608, .162, gold) - .23 * sink
	# After the disc sinks, the cold night key grows into the moon's
	# direction. Both sun and moon shadows have a matching distant map.
	var moon := smoothstep(104., 156., dusk_time)
	sun_dir = Vector3(1., slope, 1.).normalized()
	key.look_at(-Vector3(1., lerpf(maxf(.015, slope), .608, moon), 1.), Vector3.UP)
	key.light_color = Color(SUN[0]).lerp(Color(SUN[1]), gold).lerp(Color(SUN[2]), night)
	key.light_energy = lerpf(ENERGY[0], ENERGY[1], gold) * (1. - .975 * sink) * (1. - moon)
	key.light_energy += ENERGY[2] * moon
	env.ambient_light_color = Color(FILL[0]).lerp(Color(FILL[1]), gold).lerp(Color(FILL[2]), night)
	env.ambient_light_energy = lerpf(lerpf(AMBIENT[0], AMBIENT[1], gold), AMBIENT[2], night)
	env.fog_light_color = Color(HAZE[0]).lerp(Color(HAZE[1]), gold).lerp(Color(HAZE[2]), night)
	env.fog_density = lerpf(lerpf(DENSITY[0], DENSITY[1], gold), DENSITY[2], night)
	env.fog_light_energy = lerpf(lerpf(HAZE_ENERGY[0], HAZE_ENERGY[1], gold), HAZE_ENERGY[2], night)
	env.fog_sun_scatter = lerpf(lerpf(SCATTER[0], SCATTER[1], gold), SCATTER[2], night)
	for receiver in receivers:
		receiver.sunlight(gold, night)
	# Integrate the light and fog each rendered frame. Filter the sky's
	# reflection map incrementally at most four times per second.
	if sky_stamp < 0. or dusk_time - sky_stamp >= .25 or dusk_time == DUSK_LENGTH:
		sky_stamp = dusk_time
		sky_mat.set_shader_parameter("evening", Vector3(gold, night, slope))


func conditions(index: int, dt: float, riders: Array) -> void:
	for m in riders:
		if m and m.sand:
			m.sand.storm = index == 3
			m.sand.fronts = index == CYCLE
	var changed := index != climate
	if changed:
		climate = index
		sky_mat.set_shader_parameter("climate", index)
		sun_dir = Vector3(1., .162 if index == 1 else .608, 1.).normalized()
		moon_dir = MOON.normalized()
		lamp_needed = index > 0
		receivers.clear()
		for item in get_children():
			if item.has_method("atmosphere"):
				item.atmosphere(index)
			if item.has_method("sunlight"):
				receivers.append(item)
		if index == 4:
			begin_dusk()
	var terrain = riders[0].sand if not riders.is_empty() else null
	front = Vector4.ZERO
	if index == 4:
		_dusk(dt)
	elif index == CYCLE:
		_cycle(terrain.clock + terrain.sky_offset if terrain else cycle_time + dt)
		if terrain:
			_front(terrain.front_age(terrain.clock))
	elif changed:
		_fixed(index)
	if index == 3:
		storm_time += dt
		var pulse := sin(.68 * storm_time + 1.7 * sin(.22 * storm_time))
		env.fog_density = DENSITY[index] * (1. + .224 * pulse)
		key.light_energy = ENERGY[index] * (1. - .17 * pulse)
	# Use near-field light shafts only in suspended dust and night air.
	# Distant extinction remains governed by the horizon fog.
	var thickness := maxf(front.y,1. if index==3 else (.14 if lamp_needed else 0.))
	var fog := env.ssao_enabled and budget>=.82 and thickness>.01
	if env.volumetric_fog_enabled!=fog:
		env.volumetric_fog_enabled = fog
	if fog:
		env.volumetric_fog_length = 105.
		env.volumetric_fog_density = .0022*thickness
		env.volumetric_fog_albedo = Color("bcd3ea").lerp(Color("ffca93"),thickness)
		env.volumetric_fog_anisotropy = .43
	_air(terrain)


# X is signed front distance, Y local optical thickness, Z wall
# visibility, W heat shimmer. The dry lee gradually clears after passage.
func _front(age: float):
	var veil := smoothstep(-5., 12., age) * (1. - smoothstep(43., 76., age))
	var wall := smoothstep(-49., -24., age) * (1. - smoothstep(42., 74., age))
	front = Vector4(-age * 23., veil, wall, 0.)
	if wall <= 0.:
		return
	var gust := .88 + .12 * sin(age * .73 + 1.41 * sin(age * .32))
	key.light_energy *= 1. - .67 * veil
	key.light_color = key.light_color.lerp(Color("ffbb79"), veil)
	env.fog_density = lerpf(env.fog_density, .0104 * gust, veil)
	env.fog_light_color = env.fog_light_color.lerp(Color("e9aa70"), veil)
	env.fog_sun_scatter = lerpf(env.fog_sun_scatter, .18, veil)
	env.ambient_light_color = env.ambient_light_color.lerp(Color("ffd6ae"), veil)
	lamp_needed = lamp_needed or veil > .47


func _fixed(index: int):
	key.look_at(-Vector3(1., .162 if index == 1 else .608, 1.), Vector3.UP)
	key.light_color = Color(SUN[index])
	key.light_energy = ENERGY[index]
	env.ambient_light_color = Color(FILL[index])
	env.ambient_light_energy = AMBIENT[index]
	env.fog_light_color = Color(HAZE[index])
	env.fog_density = DENSITY[index]
	env.fog_light_energy = HAZE_ENERGY[index]
	env.fog_sun_scatter = SCATTER[index]
	if index in [0,1]:
		var late := index == 1
		key.light_color = Color("ffba81" if late else "ffdfbb")
		key.light_energy = 2.89 if late else 3.28
		env.ambient_light_color = Color("aabed8" if late else "b0ccec")
		env.ambient_light_sky_contribution = .68
		env.ambient_light_energy = .41 if late else .356
		env.fog_density = .00221 if late else .00102
		env.fog_light_color = Color("ffca92" if late else "e0e3eb")
		env.fog_light_energy = .54 if late else .685
		env.fog_sun_scatter = .19 if late else .118
	else:
		env.ambient_light_sky_contribution = .335


# Eight minutes of daylight and four of night. The accelerated clock is
# attached to the desert, so weather pauses with play and survives a save.
func _cycle(seconds: float):
	cycle_time = fposmod(seconds, CYCLE_LENGTH)
	var local := fposmod(cycle_time / CYCLE_LENGTH + .103, 1.)
	var orbit := PI * (local * 1.5 if local < 2./3. else 1. + 3. * (local - 2./3.))
	var east := -cos(orbit) * .70710678
	var sweep := sin(orbit) * .31464265
	sun_dir = Vector3(east + sweep, sin(orbit) * .89555, east - sweep).normalized()
	moon_dir = -sun_dir
	var altitude := sun_dir.y
	var gold := 1. - smoothstep(.025, .395, altitude)
	var night := 1. - smoothstep(-.25, -.016, altitude)
	var visible := smoothstep(-.015, .115, altitude)
	var moon := 1. - smoothstep(-.30, -.076, altitude)
	# Switch hemispheres only with the direct light extinguished.
	var ray := sun_dir if altitude >= -.022 else moon_dir
	key.look_at(-ray, Vector3.UP)
	key.light_color = Color(SUN[0]).lerp(Color(SUN[1]), gold).lerp(Color(SUN[2]), night)
	key.light_energy = lerpf(2.87, ENERGY[1], gold) * visible + .455 * moon
	env.ambient_light_color = Color(FILL[0]).lerp(Color(FILL[1]), gold).lerp(Color(FILL[2]), night)
	env.ambient_light_energy = lerpf(lerpf(.435, .39, gold), .147, night)
	env.fog_light_color = Color(HAZE[0]).lerp(Color(HAZE[1]), gold).lerp(Color(HAZE[2]), night)
	env.fog_density = lerpf(lerpf(.00051, .00073, gold), .00067, night)
	env.fog_light_energy = lerpf(lerpf(.58, .48, gold), .125, night)
	env.fog_sun_scatter = lerpf(lerpf(.085, .23, gold), .031, night)
	lamp_needed = altitude < .19
	for receiver in receivers:
		receiver.sunlight(gold, night)
	sky_mat.set_shader_parameter("evening", Vector3(gold, night, altitude))


func _air(terrain):
	var drift := Vector2.ZERO
	var threshold := .606
	if terrain:
		var flow: Vector4 = terrain.wind_frame
		# Integrated travel remains continuous through a gust. Use a steady
		# upper wind through a storm transition, unlike saltating grit.
		var distance: float = terrain.clock * 9.1 + (flow.x - terrain.clock *
			(13.8 if terrain.storm else 4.1)) * .82
		drift = Vector2(-.357, .934) * distance + terrain.phase * 9.7
		drift += Vector2(.934, .357) * (flow.y * 4.1 + 28. * sin(terrain.clock * .041))
		threshold += .038 * sin(terrain.clock * .034 + .37 * terrain.phase.x)
	var depth := (.14 if climate < 2 else .69) * smoothstep(.05, .36, key.basis.z.y)
	if climate == 3:
		depth = 0.
	cloud_state = Vector4(drift.x, drift.y, threshold, depth)
	if DisplayServer.get_name() == "headless":
		return
	if shimmer and env.ssao_enabled and climate in [0, CYCLE]:
		front.w = smoothstep(.18, .73, sun_dir.y) * (1. - front.y)
	RenderingServer.global_shader_parameter_set("dust_front", front)
	RenderingServer.global_shader_parameter_set("air_mass", cloud_state)
	RenderingServer.global_shader_parameter_set("key_ray", key.basis.z)
	sky_mat.set_shader_parameter("solar", sun_dir)
	sky_mat.set_shader_parameter("lunar", moon_dir)
