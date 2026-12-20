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
	env.ambient_light_color = Color("adc4ea")
	env.ambient_light_sky_contribution = .07
	env.ambient_light_energy = .38
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = .83
	env.tonemap_white = 6.
	env.fog_enabled = true
	env.fog_density = .00096
	env.fog_light_color = Color("efcdac")
	env.fog_light_energy = .56
	env.fog_sun_scatter = .18
	env.fog_sky_affect = .0
	env.ssao_enabled = true
	env.ssao_radius = .51
	env.ssao_power = 1.65
	env.ssao_intensity = 3.5
	env.glow_enabled = true
	env.glow_intensity = .43
	env.glow_bloom = .026
	we.environment = env
	add_child(we)
	add_child(key)
	key.light_color = Color("ffdfad")
	key.light_energy = 2.04
	key.shadow_enabled = true
	key.shadow_bias = .017
	key.shadow_normal_bias = .53
	key.directional_shadow_max_distance = 115.
	key.directional_shadow_split_1 = .066
	key.directional_shadow_split_2 = .17
	key.directional_shadow_split_3 = .48
	key.directional_shadow_blend_splits = true
	key.shadow_blur = 1.1
	key.look_at(-Vector3(sin(.96), .352, cos(.96)), Vector3.UP)


func quality(high: bool) -> void:
	env.ssao_enabled = high
	env.glow_enabled = high
	key.directional_shadow_max_distance = 115. if high else 66.
