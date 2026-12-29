extends SceneTree
# Return to the same pair of cameras after each weather preset. Check the
# visible sky as well as the ambient source and the animated sun and moon.
var g
var errors := 0

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		printerr("FAIL ",message)
		errors+=1

func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	root.add_child(g)
	g.set_process(false)
	g.layout=1
	g.site=14
	g.prefs.scale=.85
	g.launch()
	g.ui.hide()
	g.update_scene(.016)
	var daylight: Image
	for climate in [0,1,2,3,4,5,0]:
		g.weather=climate
		g.desert.conditions(climate, .016, g.riders)
		var material: ShaderMaterial = g.desert.env.sky.sky_material
		var stationary: bool = climate in [0,1,3]
		check((material.shader==preload("res://shaders/panorama.gdshader"))==stationary,"sky preset "+str(climate))
		check(material.get_shader_parameter("climate")==climate,"sky index")
		check(material.get_shader_parameter("solar").is_equal_approx(g.desert.sun_dir),"sun direction")
		if not stationary:
			check(material.get_shader_parameter("lunar").is_equal_approx(g.desert.moon_dir),"moon direction")
		for frame in 16:
			await process_frame
			RenderingServer.force_draw(false,1./60.)
		RenderingServer.force_sync()
		var shot := root.get_texture().get_image()
		var out := OS.get_environment("SLIPCREST_SKIES")
		if out:
			check(shot.save_png(out.path_join("sky_%s.png"%climate))==OK,"save sky")
		var patch := shot.get_region(Rect2i(0,0,shot.get_width(),int(shot.get_height()*.2)))
		patch.resize(32,4,Image.INTERPOLATE_LANCZOS)
		for eye in 2:
			var light := 0.
			for x in range(eye*16,eye*16+16):
				for y in 4:
					light+=patch.get_pixel(x,y).get_luminance()/64.
			print("Sky ",climate," view ",eye," luminance ",light)
			check(light>.018 and light<.99,"sky range "+str(climate))
		if not daylight:
			daylight=patch
		else:
			var delta := 0.
			for x in 32:
				for y in 4:
					var d := patch.get_pixel(x,y)-daylight.get_pixel(x,y)
					delta+=(absf(d.r)+absf(d.g)+absf(d.b))/384.
			check(delta<.006 if climate==0 else delta>.01,"sky changed and returned "+str(climate))
	g.garage()
	g.free()
	await create_timer(.3).timeout
	print("Sky failures ",errors)
	quit(1 if errors else 0)
