extends SceneTree
# Looks for pixels that are no number, below zero, absurdly bright or without any colour,
# before glow spreads them into white spots. Needs a real renderer. Rides past every ground, rock, tree and wave
# with a low camera and names the shader behind each find. "guard" puts broken pixels into
# the finished picture and looks whether they stay as small as they are.
# godot -s tests/white_spots.gd -- [guard] [borders] [trails] [sea] [storm] [seed=1] [views=60] [limit=30000]
# With weather=6 second=110 it pours, and at second=262 the sun shines on wet ground.
const Game = preload("res://src/main.tscn")
const Bad = preload("res://tests/fixtures/bad_pixels.gd")
var isle = preload("res://tests/IslandFixture.cs").new()
var g
var lens: Camera3D
var bad = Bad.new()
var checks := 0
var failures := 0
var frame := 0
var named := 0
var brightest := 0.


func _initialize():
	run.call_deferred()


func option(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(name + "="):
			return arg.get_slice("=", 1)
	return fallback


# Draws one frame, or waits until all answers are in.
func look(name: String):
	bad.ask = name
	while bad.ask != "":
		await process_frame


func answer(name: String) -> Array:
	for i in 20:
		if bad.answers.has(name):
			break
		await process_frame
	return bad.answers.get(name, [0, 0, 0., []])


func shader_of(node: GeometryInstance3D) -> String:
	var skin: Material = node.material_override
	if skin == null and node is MeshInstance3D and node.mesh != null and node.mesh.get_surface_count() > 0:
		skin = node.get_active_material(0)
	elif skin == null and node is MultiMeshInstance3D and node.multimesh != null and node.multimesh.mesh != null and node.multimesh.mesh.get_surface_count() > 0:
		skin = node.multimesh.mesh.surface_get_material(0)
	if skin is ShaderMaterial and skin.shader != null:
		return skin.shader.resource_path.get_file() if skin.shader.resource_path != "" else "ground with holes"
	return "plain material"


# Takes the shaders out of the picture one after the other, with a full picture between them,
# since what moves changes the count. Without the right one the find is gone.
func blame(view: String) -> String:
	var kinds := {}
	for node in g.find_children("*", "GeometryInstance3D", true, false):
		if node.is_visible_in_tree() and node.layers != 0:
			var kind := shader_of(node)
			if not kinds.has(kind):
				kinds[kind] = []
			kinds[kind].append([node, node.layers])
	for kind in kinds:
		for pair in kinds[kind]:
			pair[0].layers = 0
		await look(view + kind)
		for pair in kinds[kind]:
			pair[0].layers = pair[1]
		await look(view + kind + " back")
	var guilty := []
	var full := await count(view + kinds.keys()[0] + " back")
	for kind in kinds:
		var without := await count(view + kind)
		var again := await count(view + kind + " back")
		if without < mini(full, again):
			guilty.append("%s (%d of %d)" % [kind, mini(full, again) - without, mini(full, again)])
		full = again
	return ", ".join(guilty) if guilty else "nothing alone"


func count(name: String) -> int:
	var found: Array = await answer(name)
	return found[0] + found[1]


func step(times: int):
	for i in times:
		g.advance(1. / 60., [[0., 0., 0., 0., 0., false]])
		g.update_scene(1. / 60.)
		await process_frame


# Stands the rider at a place and looks around from low down.
func visit(label: String, at: Vector2, heading: float, views: int, sea := false):
	root.set_meta("blind", true)
	g.riders[0].spawn(at, heading)
	await step(14)
	root.set_meta("blind", false)
	await step(2)
	for i in views:
		var turn := heading + (randf_range(-.5, .5) if sea else TAU * (i + randf()) / views)
		var high := randf_range(.5, 3.5) if randf() < .7 else randf_range(4., 30.)
		var eye := Vector3(at.x + randf_range(-3., 3.), 0., at.y + randf_range(-3., 3.))
		eye.y = maxf(g.sand.height(eye.x, eye.z), isle.Level(Vector2(eye.x, eye.z), g.sand.clock + g.sand.sky_offset)) + high
		g.advance(1. / 60., [[0., 0., 0., 0., 0., false]])
		g.update_scene(1. / 60.)
		lens.global_transform = Transform3D(Basis(), eye).looking_at(eye + Vector3(sin(turn), randf_range(-.35, .05), cos(turn)))
		lens.fov = randf_range(40., 80.)
		frame += 1
		var name := "%s %d" % [label, frame]
		await look(name)
		var found: Array = await answer(name)
		checks += 1
		brightest = maxf(brightest, found[2])
		if found[0] + found[1] == 0:
			continue
		failures += 1
		var first: Array = found[3][0]
		var line := "FAIL %s: %d no numbers, %d out of range, first %.1f at %s, eye %s turn %.2f fov %.0f" % [name, found[0], found[1], first[2], first[0], eye, turn, lens.fov]
		if named < int(option("names", "6")):
			named += 1
			line += "  <- " + await blame(name)
		print(line)


# The feet of the rocks on the red beach, where sand and stone share the ground by halves.
# Seen without light, because haze and shine hide that a shader gave the ground no colour.
func borders():
	bad.bare = true
	lens.get_viewport().debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	root.set_meta("blind", true)
	g.riders[0].spawn(Vector2(585, 2370), 1.9)
	await step(14)
	root.set_meta("blind", false)
	g.sand.sky_offset = 344. - g.sand.clock
	for turn in [1.57, 1.8, 2.05]:
		g.update_scene(0.)
		var eye := Vector3(600., g.sand.height(600., 2395.) + 1.8, 2395.)
		lens.global_transform = Transform3D(Basis.from_euler(Vector3(-.12, -turn - PI / 2., 0.)), eye)
		lens.fov = 15.
		for i in 4:
			await process_frame
		var name := "border %.2f" % turn
		await look(name)
		var found: Array = await answer(name)
		checks += 1
		failures += int(found[0] + found[1] > 0)
		if found[0] + found[1] > 0:
			print("FAIL %s: %d pixels without a colour, first at %s" % [name, found[0] + found[1], found[3][0][0]])
	g.sand.sky_offset = 0.
	lens.get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
	bad.bare = false


func picture() -> Image:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return lens.get_viewport().get_texture().get_image()


# The guard that every view of the game has must catch what a shader lets through, before the
# strong glow and bounced light of this check make a patch of it.
func hold():
	root.set_meta("blind", false)
	var env: Environment = g.desert.env
	var usual := [env.glow_intensity, env.ssil_intensity]
	env.glow_intensity = 2.
	env.ssil_intensity = 12.
	var world: WorldEnvironment = g.desert.find_children("*", "WorldEnvironment", true, false)[0]
	var stack := Compositor.new()
	stack.compositor_effects = world.compositor.compositor_effects if world.compositor else []
	stack.compositor_effects += [bad]
	bad.limit = 16.1
	lens.compositor = stack
	await step(2)
	var card := MeshInstance3D.new()
	card.mesh = QuadMesh.new()
	card.mesh.size = Vector2.ONE * .012
	card.position = Vector3(.31, -.3, -2.)
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.visible = false
	lens.add_child(card)
	var plain: Image = await picture()
	var broken := {"lost": "log(-FRAGCOORD.x)", "blinding": "60000.", "dark": "-900."}
	for kind in broken:
		var skin := ShaderMaterial.new()
		skin.shader = Shader.new()
		skin.shader.code = "shader_type spatial;\nrender_mode unshaded,fog_disabled;\nvoid fragment(){ALBEDO=vec3(%s);}" % broken[kind]
		card.material_override = skin
		card.visible = true
		var after: Image = await picture()
		await look(kind)
		card.visible = false
		var found: Array = await answer(kind)
		var at: Vector2 = lens.unproject_position(card.global_position)
		var spread := 0
		for y in range(maxi(0, int(at.y) - 160), mini(plain.get_height(), int(at.y) + 160)):
			for x in range(maxi(0, int(at.x) - 160), mini(plain.get_width(), int(at.x) + 160)):
				if Vector2(x, y).distance_to(at) > 24. and absf(plain.get_pixel(x, y).get_luminance() - after.get_pixel(x, y).get_luminance()) > .1:
					spread += 1
		var ok: bool = found[0] + found[1] == 0
		checks += 1
		failures += int(not ok)
		print("%s %s pixels: %d get past the guard and change %d others" % ["ok" if ok else "FAIL", kind, found[0] + found[1], spread])
		if option("stills", "") != "":
			after.get_region(Rect2i(Vector2i(at) - Vector2i.ONE * 160, Vector2i.ONE * 320)).save_png("%s/%s.png" % [option("stills", ""), kind])
		await picture()
	card.free()
	env.glow_intensity = usual[0]
	env.ssil_intensity = usual[1]


func run():
	root.unfocusable = true
	var args := OS.get_cmdline_user_args()
	seed(int(option("seed", "1")))
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	for i in 20:
		await process_frame
	while g.get("loading") and g.loading:
		await process_frame
	g.garage()
	g.weather = int(option("weather", "0"))
	g.launch()
	g.ui.visible = false
	g.set_process(false)
	lens = g.cameras[0]
	var parts := Array(args).filter(func(a): return not "=" in a)
	if parts.is_empty():
		parts = ["guard", "borders", "trails", "sea", "storm"]
	if "guard" in parts:
		parts.erase("guard")
		await hold()
	bad.limit = float(option("limit", "30000"))
	var stack := Compositor.new()
	stack.compositor_effects = [bad]
	lens.compositor = stack
	# Whatever glow, bounced light and the guard of the whole picture would do comes after this.
	g.desert.env.glow_enabled = false
	g.desert.env.ssil_enabled = false
	if "borders" in parts:
		parts.erase("borders")
		await borders()
	var total := int(option("views", "60"))
	for part in parts:
		var before := failures
		if part == "sea":
			g.sand.sky_offset = float(option("second", "0")) - g.sand.clock
			for i in total / 6:
				var out: Vector2 = [Vector2(2385, 134), Vector2(-2230, 1514), Vector2(-2230, -879), Vector2(1999, -2260), Vector2(300, 2300)][i % 5]
				await visit("sea", isle.Offing(out + Vector2(randf_range(-90., 90.), randf_range(-90., 90.)), randf_range(-60., 15.)), randf() * TAU, 6)
		else:
			g.sand.sky_offset = float(option("second", "0")) - g.sand.clock
			if part == "storm":
				g.sand.sky_offset = 90. + float(g.sand.world_seed % 60) + 1500. / 23. - g.sand.clock
			for i in total / 6:
				var at: Vector2
				if part == "storm":
					at = g.sand.storm_point(g.sand.clock, randf_range(-250., 250.), randf_range(-80., 250.))
				else:
					var trail := (i * 7 + int(option("seed", "1"))) % int(isle.Count)
					at = isle.Point(trail, randf() * isle.Length(trail))
				await visit(part, at, randf() * TAU, 6)
		print("%s: %d of %d views with bad pixels" % [part, failures - before, total])
	print("The brightest pixel that is not one of them has %.0f" % brightest)
	g.free()
	print("White spots: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
