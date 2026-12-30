extends SceneTree
# Pictures of the landmarks in the game itself. Run it in a window:
# godot -s tests/landmark_shot.gd -- [--out dir] [--weather 0] [--time 0] [--fov 62] shot…
# A shot is name=landmark:x,z,rise>x,z,rise in the plan of the landmark, from the
# eye to what it looks at. A ~ before a point counts its rise from the tunnel floor.
# With --clock it also times split screen with and without all landmarks.
const Game = preload("res://src/main.tscn")
var lab = preload("res://tests/PassageFixture.cs").new()


func _initialize():
	run.call_deferred()


func option(name: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


func point(site: String, text: String) -> Vector3:
	var under := text.begins_with("~")
	var at := text.trim_prefix("~").split_floats(",")
	return lab.Point(site, at[0], at[1], at[2], under)


func run():
	root.unfocusable = true
	# A covered window would wait for the screen for ever.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var out := option("out", "build/look/real")
	DirAccess.make_dir_recursive_absolute(out)
	var game = Game.instantiate()
	game.demo = true
	root.add_child(game)
	game.layout = 0
	game.weather = int(option("weather", "0"))
	game.launch()
	game.sand.sky_offset = float(option("time", "0"))
	for i in 45:
		await process_frame
	game.set_process(false)
	var canvas := SubViewport.new()
	canvas.size = Vector2i(1600, 900)
	canvas.world_3d = root.world_3d
	canvas.msaa_3d = Viewport.MSAA_4X
	root.add_child(canvas)
	var lens := Camera3D.new()
	canvas.add_child(lens)
	lens.far = 12000.
	lens.fov = float(option("fov", "62"))
	lens.cull_mask = 1 | 2 | 8 | 16
	lens.current = true
	for arg in OS.get_cmdline_user_args():
		if not ("=" in arg and ">" in arg):
			continue
		var name := arg.get_slice("=", 0)
		var shot := arg.get_slice("=", 1)
		var site := shot.get_slice(":", 0)
		var way := shot.get_slice(":", 1).split(">")
		var at := point(site, way[0])
		lens.look_at_from_position(at, point(site, way[1]))
		game.fields[0].sync(at)
		lab.Hang(game, at)
		canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		await draw(8)
		var image := canvas.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		image.save_jpg(out + "/" + name + ".jpg", .9)
		canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED
		print("saw ", name, " from ", at)
		if "--clock" in OS.get_cmdline_user_args():
			await clock(game, lens, name)
	quit()


# As in landmark_view.gd: the balanced preset, both halves from the same place.
func clock(game, lens: Camera3D, title: String):
	const SCALE := .8
	for view in game.find_children("*", "SubViewport", true, false):
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var panes := []
	for i in 2:
		var pane := SubViewport.new()
		pane.world_3d = root.world_3d
		pane.size = Vector2i(960, 1080)
		pane.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		pane.scaling_3d_scale = SCALE
		pane.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		pane.mesh_lod_threshold = 1. / (SCALE * SCALE)
		pane.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(pane)
		var eye := Camera3D.new()
		pane.add_child(eye)
		eye.global_transform = lens.global_transform
		eye.fov = lens.fov
		eye.far = lens.far
		eye.cull_mask = lens.cull_mask
		eye.make_current()
		panes.append(pane)
	root.disable_3d = true
	var landmarks: Node3D = game.find_child("landmarks", true, false)
	var cost := [[], []]
	var count := [0, 0]
	for turn in 10:
		landmarks.visible = turn % 2 == 0
		await draw(10)
		var start := Time.get_ticks_usec()
		await draw(50)
		cost[turn % 2].append((Time.get_ticks_usec() - start) / 50000.)
		count[turn % 2] = RenderingServer.viewport_get_render_info(panes[0].get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	landmarks.visible = true
	for side in cost: side.sort()
	print("%s: split frame %.2f ms, landmarks %.2f ms, %d triangles in a view" % [title, cost[0][1], cost[0][1] - cost[1][1], count[0] - count[1]])
	root.disable_3d = false
	for pane in panes: pane.free()


# Without the swap of the window, which waits for the screen.
func draw(count: int):
	for i in count:
		await process_frame
		RenderingServer.force_draw(false, 1. / 60.)
