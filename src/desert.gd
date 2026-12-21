extends Node3D
var key := DirectionalLight3D.new()
var env := Environment.new()
var sky_mat := ShaderMaterial.new()


func _ready() -> void:
	var we := WorldEnvironment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	sky_mat.shader = preload("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("clouds", preload("res://assets/sky/dusk.hdr"))
	sky_mat.set_shader_parameter("daylight", preload("res://assets/sky/daylight.hdr"))
	env.sky.sky_material = sky_mat
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("abc7ef")
	env.ambient_light_sky_contribution = .07
	env.ambient_light_energy = .53
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = .799
	env.tonemap_white = 6.
	env.fog_enabled = true
	env.fog_density = .00053
	env.fog_light_color = Color("e2c1aa")
	env.fog_light_energy = .613
	env.fog_sun_scatter = .081
	env.fog_sky_affect = .0
	env.ssao_enabled = true
	env.ssao_radius = .64
	env.ssao_power = 1.65
	env.ssao_intensity = 2.45
	env.glow_enabled = true
	env.glow_intensity = .31
	env.glow_bloom = .012
	we.environment = env
	add_child(we)
	add_child(key)
	if DisplayServer.get_name() != "headless":
		add_child(preload("res://src/camp.gd").new())
	key.light_color = Color("ffebd4")
	key.light_energy = 2.38
	key.shadow_enabled = true
	# Distant dunes already have the sun horizon. Concentrate the four
	# shadow cascades near the tires to avoid streaks on grazing slopes.
	key.shadow_bias = .10
	key.shadow_normal_bias = 1.55
	key.directional_shadow_max_distance = 90.
	key.directional_shadow_split_1 = .056
	key.directional_shadow_split_2 = .148
	key.directional_shadow_split_3 = .394
	key.directional_shadow_blend_splits = true
	key.shadow_blur = 1.22
	key.look_at(-Vector3(1., .608, 1.), Vector3.UP)


func quality(high: bool) -> void:
	env.ssao_enabled = high
	env.glow_enabled = high
	key.directional_shadow_max_distance = 90. if high else 66.


# Sun directions match the two horizon maps. Keep changes to the sky discrete
# so the engine can reuse its filtered reflection cube between weather changes.
const SUN := ["ffebd4", "ffad72", "99bdff", "ffcb86"]
const ENERGY := [2.38, 2.06, .40, 1.22]
const FILL := ["abc7ef", "c3a7c3", "8daaff", "edb584"]
const AMBIENT := [.53, .345, .122, .57]
const HAZE := ["e2c1aa", "f29074", "778dc5", "efac6c"]
const DENSITY := [.00053, .00081, .00061, .0137]
const HAZE_ENERGY := [.613, .542, .104, .664]
const SCATTER := [.081, .245, .026, .16]
var climate := -1
var storm_time := 0.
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
	# reflection map incrementally at most twice a second.
	if dusk_time - sky_stamp >= .5 or dusk_time == DUSK_LENGTH:
		sky_stamp = dusk_time
		sky_mat.set_shader_parameter("evening", Vector3(gold, night, slope))


func conditions(index: int, dt: float, riders: Array) -> void:
	for m in riders:
		if m and m.sand:
			m.sand.storm = index == 3
	var changed := index != climate
	if changed:
		climate = index
		sky_mat.set_shader_parameter("climate", index)
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL if index == 4 else Sky.PROCESS_MODE_QUALITY
		receivers.clear()
		for item in get_children():
			if item.has_method("atmosphere"):
				item.atmosphere(index)
			if item.has_method("sunlight"):
				receivers.append(item)
		if index == 4:
			begin_dusk()
	if index == 4:
		_dusk(dt)
		return
	if changed:
		key.look_at(-Vector3(1., .162 if index == 1 else .608, 1.), Vector3.UP)
		key.light_color = Color(SUN[index])
		key.light_energy = ENERGY[index]
		env.ambient_light_color = Color(FILL[index])
		env.ambient_light_energy = AMBIENT[index]
		env.fog_light_color = Color(HAZE[index])
		env.fog_density = DENSITY[index]
		env.fog_light_energy = HAZE_ENERGY[index]
		env.fog_sun_scatter = SCATTER[index]
	if index == 3:
		storm_time += dt
		var pulse := sin(.68 * storm_time + 1.7 * sin(.22 * storm_time))
		env.fog_density = DENSITY[index] * (1. + .224 * pulse)
		key.light_energy = ENERGY[index] * (1. - .17 * pulse)
