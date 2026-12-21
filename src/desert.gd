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
	env.sky.sky_material = sky_mat
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b5c7eb")
	env.ambient_light_sky_contribution = .07
	env.ambient_light_energy = .455
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = .799
	env.tonemap_white = 6.
	env.fog_enabled = true
	env.fog_density = .000397
	env.fog_light_color = Color("efcdac")
	env.fog_light_energy = .613
	env.fog_sun_scatter = .081
	env.fog_sky_affect = .0
	env.ssao_enabled = true
	env.ssao_radius = .51
	env.ssao_power = 1.65
	env.ssao_intensity = 2.25
	env.glow_enabled = true
	env.glow_intensity = .43
	env.glow_bloom = .026
	we.environment = env
	add_child(we)
	add_child(key)
	key.light_color = Color("ffe4c2")
	key.light_energy = 2.61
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
