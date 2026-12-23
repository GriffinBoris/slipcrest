extends SceneTree

static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
func _initialize():
	root.unfocusable=true
	run.call_deferred()
func run():
	var g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	root.add_child(g)
	var reel=preload("res://src/delivery/DispatchTour.cs").new()
	var route
	var site
	if "--original" not in OS.get_cmdline_user_args():
		route=CopperRunApi.create()
		CopperRunApi.attach(route, g)
		site=preload('res://src/delivery/Works.cs').new()
		g.desert.add_child(site)
		site.start(g,route)
	reel.setup(g,route,site)
	var path=OS.get_environment("CAPTURE")
	var quick="--proof" in OS.get_cmdline_user_args()
	for n in 16:
		g.update_scene(.033)
		await RenderingServer.frame_post_draw
	for n in 600:
		for i in 4:
			reel.drive()
		reel.present(1./30.)
		if not quick or n%30==14:
			await RenderingServer.frame_post_draw
			if quick:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(path.path_join("%03d.png"%n))
		if n%30==14: print(n," truck ",(route.truck_pos if route else Vector2.ZERO)," ",g.riders[0].p," ",g.riders[0].speed()," km/h")
	var ok=reel.check()
	g.garage()
	await create_timer(.38).timeout
	g.free()
	await create_timer(.29).timeout
	quit(0 if ok else 1)
