extends SceneTree
# The start picture, the README picture and the Steam tiles, shot in the game:
# a sand rail and a dirt bike ride side by side along the red beach at dusk.
#   tools/godot --audio-driver Dummy -s tools/artwork.gd -- [splash hero landscape portrait]
# Each shape is a ride of its own, because a tile that is cropped loses a machine.

const Game = preload("res://src/main.tscn")
const LOGO = "res://art/logo.png"
# Places are metres on the map, turns are degrees, `at` is the second of the ride
# and `logo` is its left, top and width as shares of the picture.
const SHOTS = {
	splash = {
		file = "res://assets/splash.png", size = Vector2i(1920, 1080), logo = Vector3(.075, .13, .34),
		eye = Vector3(599, 2.6, 2377), look = Vector2(79, -.5), fov = 46.,
		rail = Vector2(600.6, 2385.9), bike = Vector2(605.2, 2387.3), way = -27., at = 1.62
	},
	hero = {
		file = "res://art/hero.png", size = Vector2i(1920, 620),
		eye = Vector3(596, 3, 2373.5), look = Vector2(66, -5.6), fov = 24.,
		rail = Vector2(598.5, 2386.3), bike = Vector2(603.5, 2387.6), way = -27., at = 1.58
	},
	landscape = {
		file = "res://art/landscape.png", size = Vector2i(920, 430), logo = Vector3(.03, .04, .44),
		eye = Vector3(597, 2.8, 2375), look = Vector2(67, -4), fov = 32.,
		rail = Vector2(599.2, 2386.3), bike = Vector2(604.2, 2387.8), way = -26., at = 1.58
	},
	portrait = {
		file = "res://art/portrait.png", size = Vector2i(600, 900), logo = Vector3(.045, .07, .91),
		eye = Vector3(606, 2.2, 2372), look = Vector2(92, 4), fov = 54.,
		rail = Vector2(605.1, 2381), bike = Vector2(606.7, 2383.8), way = -43., at = 1.58
	}
}
const RUN_UP := 28.
const SPEED := 13.
const DUSK := 42.
# A race engine on paddle tires, which throw the most sand.
const BUILD = [1, 4, 2, 0, 0]
# The contrast and the colours of a film print, darker corners, and shade behind the logo.
const PRINT = "shader_type canvas_item;
uniform vec4 words;
void fragment() {
	vec3 c = texture(TEXTURE, UV).rgb;
	float l = dot(c, vec3(.3, .59, .11));
	c = mix(c, c * c * (3. - 2. * c), .3) + mix(vec3(-.012, .002, .016), vec3(.018, .004, -.016), l);
	vec2 d = (UV - .5) * vec2(1.07, 1.);
	c *= 1. - .34 * pow(clamp((length(d) - .34) / .42, 0., 1.), 1.6);
	vec2 w = (UV - words.xy) / words.zw;
	c = mix(c, c * vec3(.16, .21, .28), .84 * exp(-dot(w, w)));
	COLOR = vec4(c, 1.);
}"

var g


func _initialize():
	run.call_deferred()


func run():
	root.unfocusable = true
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	await process_frame
	while g.loading:
		await process_frame
	var wanted := OS.get_cmdline_user_args()
	for name in SHOTS:
		if wanted.is_empty() or name in wanted:
			var picture := await shoot(SHOTS[name])
			await print_picture(picture, SHOTS[name])
			print("ARTWORK ", name)
	g.free()
	quit()


func shoot(shot: Dictionary) -> Image:
	g.garage()
	g.selection = [2, 0]
	g.builds[0][2] = BUILD
	g.builds[1][0] = BUILD
	g.trims[0][2] = [0, 2, 2, 0]
	g.trims[1][0] = [0, 1, 2, 0]
	g.layout = 1
	g.weather = 4
	g.launch()
	g.ui.visible = false
	g.set_process(false)
	g.prefs.scale = 1.
	g.sand.reseed(3)
	g.sand.sky_offset = 0.
	var way := Vector2.from_angle(deg_to_rad(shot.way))
	for i in 2:
		var start: Vector2 = [shot.rail, shot.bike][i] - way * RUN_UP
		g.riders[i].spawn(start, atan2(way.x, way.y))
		g.riders[i].v = Vector3(way.x, 0, way.y) * SPEED
	await process_frame
	g.views[1].render_target_update_mode = SubViewport.UPDATE_DISABLED
	g.views[0].size = shot.size * 2
	var camera: Camera3D = g.cameras[0]
	var eye: Vector3 = shot.eye
	eye.y += g.sand.height(eye.x, eye.z)
	var look := Basis.from_euler(Vector3(deg_to_rad(shot.look.y), -deg_to_rad(shot.look.x + 90.), 0))
	var ticks := roundi(shot.at * 60.)
	for tick in ticks + 3:
		var moves := tick < ticks
		if moves:
			var turn := 1. if tick >= 60 else 0.
			g.advance(1. / 60., [[1., 0., .35 * turn, 0., 0., false], [1., 0., .2 * turn, 0., 0., false]])
		g.desert.dusk_time = DUSK
		g.desert.lamp_needed = false
		g.update_scene(1. / 60. if moves else 0.)
		g.desert.env.adjustment_contrast = 1.07
		g.desert.env.adjustment_saturation = 1.02
		camera.global_transform = Transform3D(look, eye)
		camera.fov = shot.fov
		await process_frame
	await RenderingServer.frame_post_draw
	return g.views[0].get_texture().get_image()


func print_picture(picture: Image, shot: Dictionary):
	picture.convert(Image.FORMAT_RGB8)
	picture.resize(shot.size.x, shot.size.y, Image.INTERPOLATE_LANCZOS)
	var table := SubViewport.new()
	table.size = shot.size
	table.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(table)
	var sheet := TextureRect.new()
	sheet.texture = ImageTexture.create_from_image(picture)
	var print_shader := Shader.new()
	print_shader.code = PRINT
	var film := ShaderMaterial.new()
	film.shader = print_shader
	film.set_shader_parameter("words", Vector4(-9, -9, 1, 1))
	sheet.material = film
	table.add_child(sheet)
	if shot.has("logo"):
		var mark := Image.load_from_file(LOGO)
		var wide := roundi(shot.logo.z * shot.size.x)
		mark.resize(wide, wide * mark.get_height() / mark.get_width(), Image.INTERPOLATE_LANCZOS)
		var words := Sprite2D.new()
		words.centered = false
		words.texture = ImageTexture.create_from_image(mark)
		words.position = (Vector2(shot.logo.x, shot.logo.y) * Vector2(shot.size)).round()
		table.add_child(words)
		var half := Vector2(mark.get_size()) / Vector2(shot.size) * .5
		film.set_shader_parameter(
			"words", Vector4(shot.logo.x + half.x, shot.logo.y + half.y, half.x * 1.7, half.y * 2.6)
		)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var done := table.get_texture().get_image()
	done.convert(Image.FORMAT_RGB8)
	done.save_png(shot.file)
	table.queue_free()
