extends SceneTree
const Shots=preload("res://tests/sequence.gd")
func _initialize():
	root.unfocusable=true
	run.call_deferred()
func run():
	var g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	root.add_child(g)
	var reel=Shots.new()
	reel.setup(g)
	var capture=OS.get_environment("CAPTURE")
	var stills=OS.get_environment("STILLS")
	var wanted=stills.split_floats(",") if not stills.is_empty() else PackedFloat64Array()
	for n in 16:
		g.update_scene(1./30.)
		await RenderingServer.frame_post_draw
	for n in 330:
		for i in 4:
			reel.drive()
		reel.present(1./30.)
		if stills.is_empty() or float(n) in wanted:
			await RenderingServer.frame_post_draw
			if float(n) in wanted:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(capture.path_join("%03d.png"%n))
	var ok=reel.check()
	g.garage()
	await create_timer(.4).timeout
	g.free()
	await create_timer(.25).timeout
	quit(0 if ok else 1)
