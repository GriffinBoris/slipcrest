extends SceneTree

# Look at one landmark from given places and time it. Arguments after --:
# site=calloway or a place like site=-2200,1550 strew=500 climate=0 sea=-.3 car=x,z,yaw time and shots label:x,z,height:x,z,height[:fov]
# in metres around its anchor. A label with an underscore in front counts heights
# from the floor of a tunnel. label:@log0,distance,height,angle looks at the largest
# strewn piece of that shape. LANDMARK_STILLS keeps the pictures.
# The game's balanced preset in split screen.
const SCALE := .8
const Stage = preload("res://tests/LandmarkStage.cs")


func _initialize():
	root.unfocusable = true
	run.call_deferred()


# Without the render loop nothing waits for the display.
func draw(count):
	for i in count:
		await process_frame
		RenderingServer.force_draw(false, 1. / 60.)
	RenderingServer.force_sync()


func run():
	var out := OS.get_environment("LANDMARK_STILLS")
	var site := ""
	var climate := 0
	var sea := -.3
	var shots := []
	var cars := []
	var timed := false
	var strew := 0.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("site="): site = arg.substr(5)
		elif arg.begins_with("climate="): climate = int(arg.substr(8))
		elif arg.begins_with("sea="): sea = float(arg.substr(4))
		elif arg.begins_with("car="): cars.append(arg.substr(4).split(","))
		elif arg.begins_with("strew="): strew = float(arg.substr(6))
		elif arg == "time": timed = true
		else: shots.append(arg.split(":"))
	var stage = Stage.new()
	root.add_child(stage)
	stage.raise(site, climate, sea)
	if strew: stage.strew(strew)
	for car in cars:
		stage.machine(float(car[0]), float(car[1]), float(car[2]), car[3] if car.size() > 3 else "UTV", car.size() > 4)
	var camera := Camera3D.new()
	camera.near = .08
	camera.far = 9000.
	root.add_child(camera)
	camera.make_current()
	root.msaa_3d = Viewport.MSAA_2X
	for shot in shots:
		camera.fov = float(shot[3]) if shot.size() > 3 else 60.
		if shot[1].begins_with("@"):
			var way: PackedStringArray = shot[1].substr(1).split(",")
			var at: Vector3 = stage.piece(way[0], strew)
			var from: Vector3 = at + Vector3(sin(float(way[3])), 0, cos(float(way[3]))) * float(way[1])
			from.y = maxf(stage.rise(from.x, from.z), at.y - 1.) + float(way[2])
			camera.look_at_from_position(from, at + Vector3(0, .3, 0))
		else:
			var a = shot[1].split_floats(",")
			var b = shot[2].split_floats(",")
			var under: bool = shot[0].begins_with("_")
			camera.look_at_from_position(stage.point(a[0], a[1], a[2], under), stage.point(b[0], b[1], b[2], under))
		stage.look(camera.global_position)
		await draw(12)
		if out:
			root.get_texture().get_image().save_jpg(out.path_join(site.replace(",", "_") + "_" + shot[0] + ("" if climate == 0 else "_c" + str(climate)) + ".jpg"), .92)
		if timed:
			await clock(stage, camera, site + " " + shot[0])
	stage.free()
	camera.free()
	quit()


# The driver has no clock of its own. Draw two views of split screen from the
# same place, with and without the landmark, and compare whole frames.
func clock(stage, camera, title):
	var panes := []
	for i in 2:
		var pane := SubViewport.new()
		pane.size = Vector2i(960, 1080)
		pane.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		pane.scaling_3d_scale = SCALE
		pane.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		pane.mesh_lod_threshold = 1. / (SCALE * SCALE)
		pane.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(pane)
		var eye := Camera3D.new()
		pane.add_child(eye)
		eye.global_transform = camera.global_transform
		eye.fov = camera.fov
		eye.far = camera.far
		eye.make_current()
		panes.append(pane)
	root.disable_3d = true
	stage.balanced(true)
	var cost := [[], []]
	for turn in 10:
		stage.Landmarks.visible = turn % 2 == 0
		await draw(12)
		var start := Time.get_ticks_usec()
		await draw(60)
		cost[turn % 2].append((Time.get_ticks_usec() - start) / 60000.)
	var count: int = RenderingServer.viewport_get_render_info(panes[0].get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	stage.Landmarks.visible = true
	await draw(3)
	count = RenderingServer.viewport_get_render_info(panes[0].get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME) - count
	for side in cost: side.sort()
	if OS.has_environment("LANDMARK_PARTS"):
		await parts(stage)
	print("%s: split frame %.2f ms, landmark %.2f ms, %d triangles in a view" % [title, cost[0][1], cost[0][1] - cost[1][1], count])
	root.disable_3d = false
	stage.balanced(false)
	for pane in panes: pane.free()


# Which share the shadows, the shader and the triangles have.
func parts(stage):
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(.3, .15, .08)
	var items: Array = stage.Landmarks.find_children("*", "GeometryInstance3D", true, false)
	# Batches of loose pieces carry the name of their shape.
	var called: Array = items.map(func(item): return item.multimesh.resource_name if item is MultiMeshInstance3D and item.multimesh.resource_name else str(item.name) + "/" + str(item.get_parent().name))
	var kept: Array = items.map(func(item): return [item.material_override, item.cast_shadow])
	# Taken in turn, so that a busy moment of the machine does not fall on one alone.
	var modes := ["full", "no shadow", "plain shader", "plain, no shadow", "hidden"]
	# LANDMARK_SHADERS names other forms of a shader to compare instead, such as
	# strewn_flat.gdshader for strewn.gdshader.
	var forms := {}
	for file in OS.get_environment("LANDMARK_SHADERS").split(",", false):
		var shader := Shader.new()
		shader.code = FileAccess.get_file_as_string(file)
		forms[file.get_file()] = shader
	# LANDMARK_HIDE leaves out the parts that begin with one of these names, one by one.
	var names := OS.get_environment("LANDMARK_HIDE").split(",", false)
	if names: modes = ["full", "hidden"] + Array(names)
	if forms: modes = ["full", "hidden"] + forms.keys()
	var swapped := {}
	var cost := {}
	for turn in 7:
		for mode in modes:
			for i in items.size():
				var paint = kept[i][0]
				if mode.begins_with("plain") and kept[i][1] != 3: paint = plain
				elif forms.has(mode) and paint is ShaderMaterial and mode.begins_with(paint.shader.resource_path.get_file().get_basename() + "_"):
					paint = swapped.get_or_add([mode, paint], paint.duplicate())
					paint.shader = forms[mode]
				items[i].material_override = paint
				items[i].visible = mode != "hidden" and not (names.has(mode) and called[i].contains(mode)) and not (mode.ends_with("no shadow") and kept[i][1] == 3)
			await draw(6)
			if turn == 0 and OS.has_environment("LANDMARK_STILLS"):
				root.get_child(-1).get_texture().get_image().save_jpg(OS.get_environment("LANDMARK_STILLS").path_join("form_" + mode + ".jpg"), .9)
			var start := Time.get_ticks_usec()
			await draw(40)
			cost.get_or_add(mode, []).append((Time.get_ticks_usec() - start) / 40000.)
	for mode in modes:
		cost[mode].sort()
		print("  ", mode, ": ", snappedf(cost[mode][2], .01), " ms")
	for i in items.size():
		items[i].material_override = kept[i][0]
		items[i].visible = true
