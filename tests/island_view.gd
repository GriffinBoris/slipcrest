extends SceneTree
# Pictures of the island from the saddle and from the air. Run it in a window:
# godot -s tests/island_view.gd -- [--out dir] [--weather 0] [--time s] [name | x,z,heading]…
# Without a name it visits every place. --air and --ride keep one of the two.
const Game = preload("res://src/main.tscn")
var lab = preload("res://tests/RideFixtures.cs").new()
var isle = preload("res://tests/IslandFixture.cs").new()
var game
var canvas: SubViewport
var lens: Camera3D
var out := "build/view"


func _initialize():
	run.call_deferred()


func option(name: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback


func save(image: Image, name: String):
	image.convert(Image.FORMAT_RGB8)
	image.save_jpg(out + "/" + name.to_lower().replace(" ", "_") + ".jpg", .9)


func frames(n: int):
	for i in n:
		await process_frame
	await RenderingServer.frame_post_draw


func shoot(name: String, at: Vector3, aim: Vector3, fov := 62.):
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	lens.fov = fov
	lens.look_at_from_position(at, aim)
	# The fine ground lies around the rider. Bring it along, or the lens looks at
	# the coarse rings from close by.
	game.fields[0].sync(at)
	await frames(6)
	save(canvas.get_texture().get_image(), name)
	canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED


func run():
	root.unfocusable = true
	DirAccess.make_dir_recursive_absolute(out)
	out = option("out", out)
	DirAccess.make_dir_recursive_absolute(out)
	var stops := []
	var skip := false
	for arg in OS.get_cmdline_user_args():
		if skip:
			skip = false
		elif arg in ["--out", "--weather", "--time"]:
			skip = true
		elif not arg.begins_with("--"):
			stops.append(arg)
	if stops.is_empty():
		for id in lab.PlaceIds:
			stops.append(lab.PlaceName(id))
	game = Game.instantiate()
	game.demo = true
	root.add_child(game)
	game.layout = 0
	game.weather = int(option("weather", "0"))
	canvas = SubViewport.new()
	canvas.size = root.size
	canvas.world_3d = root.world_3d
	canvas.msaa_3d = Viewport.MSAA_4X
	root.add_child(canvas)
	lens = Camera3D.new()
	canvas.add_child(lens)
	lens.far = 12000.
	lens.cull_mask = 1 | 2 | 8 | 16
	lens.current = true
	var args := OS.get_cmdline_user_args()
	for stop in stops:
		var at := Vector2.INF
		var name: String = stop
		var turn := 0.
		if "," in stop:
			var part: PackedStringArray = stop.split(",")
			at = Vector2(float(part[0]), float(part[1]))
			turn = float(part[2]) if part.size() > 2 else 0.
			name = "at_%d_%d" % [at.x, at.y]
			game.site = lab.PlaceIds[0]
		else:
			for id in lab.PlaceIds:
				if lab.PlaceName(id).to_lower() == stop.to_lower():
					game.site = id
					at = lab.PlaceAt(id)
		game.launch()
		var m = game.riders[0]
		if "," in stop:
			m.spawn(at, turn)
			game.cameras[0].initialized = false
		game.sand.sky_offset = float(option("time", "0"))
		await frames(45)
		game.set_process(false)
		if "--air" not in args:
			save(root.get_texture().get_image(), name + "_ride")
		if "--ride" not in args:
			var p: Vector3 = m.p
			var nose: Vector3 = m.basis.z
			await shoot(name + "_low", p - nose * 9. + Vector3.UP * 14., p + nose * 60.)
			await shoot(name + "_air", p - nose * 260. + Vector3.UP * 190., p + nose * 260.)
		game.set_process(true)
	for motor in game.motors:
		motor.stop()
	game.free()
	canvas.free()
	await create_timer(.3).timeout
	quit()
