extends SceneTree
# Compare identical terrain with and without projecting the view footprint.
# Keep the real displacement, normal pass, ruts, lighting and shadow map.
const DRIVE := [[1.,0.,.20,0.,0.,false],[.77,0.,-.12,0.,0.,false]]
const POSES := [
	["rear",Vector3(0.,1.,-2.67),Vector3(0.,-.1,-1.),34.,0.],
	["ruts",Vector3(.42,.12,-4.8),Vector3(-.17,-.14,1.),33.,0.],
	["dunes",Vector3(-5.,12.,-15.),Vector3(-.72,-.41,.22),83.,31.],
	["air",Vector3(4.,32.,-6.),Vector3(.12,-1.,.18),54.,68.],
	["bank",Vector3(1.,.93,3.33),Vector3(.01,-.2,-1.),89.,-61.]
]
var g
var failures := 0
var shots := 0
var identical := 0
var max_error := 0.
var reference: Shader

func _initialize():
	root.unfocusable = true
	run.call_deferred()

func frame(shader: Shader) -> Image:
	for field in g.fields:
		field.material.shader = shader
	for iteration in 4:
		await process_frame
		# Freeze time-dependent shadows between the two passes.
		RenderingServer.force_draw(false,0.)
	RenderingServer.force_sync()
	return root.get_texture().get_image()

func compare(label: String):
	var stock: Shader = g.fields[0].material.shader
	var original := await frame(stock)
	var uncropped := await frame(reference)
	shots += 1
	var metrics := original.compute_image_metrics(uncropped,false)
	max_error = maxf(max_error,metrics.max)
	if metrics.max == 0.:
		identical += 1
	# Changing the shader can move the last bit of a handful of color
	# channels. A clipped triangle or a crack must still fail the test.
	if metrics.max > 1. or metrics.mean > .0001:
		printerr("FAIL ",label," ",metrics)
		var output := OS.get_environment("QA_SURFACE")
		if output:
			original.save_png(output.path_join(label+"_wedge.png"))
			uncropped.save_png(output.path_join(label+"_stock.png"))
		failures += 1
	if label.begins_with("chase"):
		# A camera seeing just sky could pass every equality check.
		for field in g.fields:
			field.hide()
		var empty := await frame(stock)
		for field in g.fields:
			field.show()
		if original.compute_image_metrics(empty,false).mean < 2.:
			printerr("FAIL missing ground in ",label)
			failures += 1
	for field in g.fields:
		field.material.shader = stock

func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	# Only the explicit zero-delta draws below should advance the renderer.
	RenderingServer.render_loop_enabled = false
	g = preload("res://src/main.tscn").instantiate()
	g.demo = true
	root.add_child(g)
	g.process_mode = Node.PROCESS_MODE_DISABLED
	g.ui.hide()
	var source := FileAccess.get_file_as_string("res://shaders/sand.gdshader").get_slice("#include",0) \
		+ FileAccess.get_file_as_string("res://shaders/sand_ground.gdshaderinc")
	reference = Shader.new()
	reference.code = source.replace("!caster && outside_view(", "false && outside_view(")
	if reference.code == source:
		printerr("FAIL untrimmed reference")
		quit(1)
		return
	for mode in 3:
		g.layout = mode
		g.site = 14 if mode==1 else 0
		g.prefs.scale = 1. if mode==0 else .85
		g.prefs.values[4] = mini(mode,1)
		g.launch()
		for i in 144:
			g.advance(1./120.,DRIVE)
			if i%12==0:
				g.update_scene(1./60.)
		g.update_scene(1./60.)
		g.desert.key.shadow_caster_mask = 0
		for i in g.active:
			var field = g.fields[i]
			for child in field.get_children():
				if child != field.caster:
					child.hide()
			g.cameras[i].cull_mask = field.layers
			g.desert.key.shadow_caster_mask |= field.layers
		g.desert.env.ssil_enabled = false
		# Let the new viewports and incremental sky finish before capturing
		# the first pose. Even two draws of the same shader can differ here.
		for i in 12:
			await process_frame
			RenderingServer.force_draw(false, 0.)
		await compare("chase"+str(mode))
		var cam = g.cameras[0]
		for pose in POSES:
			var origin: Vector3 = g.riders[0].p+pose[1]
			origin.y = g.sand.height(origin.x,origin.z)+pose[1].y
			cam.look_at_from_position(origin,origin+pose[2],Vector3.UP)
			cam.rotate_object_local(Vector3.BACK,deg_to_rad(pose[4]))
			cam.fov = pose[3]
			await compare(pose[0]+str(mode))
		g.garage()
	g.free()
	await create_timer(.3).timeout
	print("Terrain visibility ",shots," comparisons, ",identical," exact, max error ",max_error,", ",failures," failures")
	quit(int(failures>0))
