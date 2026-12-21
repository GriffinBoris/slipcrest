extends SceneTree
# Reproduce the distant shadow pattern in the top rider's view, then isolate
# the sun pass and verify that gusts move independently of the camera.
var game
var failed := false


func _initialize():
	play.call_deferred()


func frame() -> Image:
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func difference(a: Image, b: Image, rect: Rect2i) -> float:
	var sum := 0.
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			sum += absf(a.get_pixel(x, y).g - b.get_pixel(x, y).g)
	return 255. * sum / (rect.get_area() * .25)


func play():
	root.size = Vector2i(1920, 1080)
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.layout = 2
	game.selection = [2, 3]
	game.builds[0][2][0] = 1
	game.world_seed = 275251
	game.sand.reseed(game.world_seed)
	game.wild = game.Drops.scout(game.sand)
	game.site = game.Drops.WILD
	game.launch()
	game.set_process(false)
	var go := [1., 0., 0., 0., 0., false]
	for tick in 600:
		game.advance(1. / 120., [go, go])
		if tick % 6 == 5:
			game.update_scene(.05)
	var lit := await frame()
	if lit.get_size() != root.size or root.size != Vector2i(1920, 1080):
		printerr("Wind check requires a 1920 x 1080 framebuffer")
		quit(1)
		return
	lit.save_png("res://build/Wild-Dunes.png")
	game.desert.key.shadow_enabled = false
	var unlit := await frame()
	var distant := difference(lit, unlit, Rect2i(1220, 151, 550, 136))
	var contact := difference(lit, unlit, Rect2i(765, 205, 405, 310))
	print("Shadow difference, distant slope ", distant, " nearby ", contact)
	failed = distant > 1. or contact < .12
	game.desert.key.shadow_enabled = true
	for i in 2:
		var still := await frame()
		var area := Rect2i(0, 540 * i + 65, 1920, 356)
		var drift := difference(lit, still, area)
		game.fields[i].wind_at(game.sand.airflow(game.sand.clock + 2.))
		var moved := await frame()
		var motion := difference(still, moved, area)
		print("Viewport ", i, " paused ", drift, " blowing ", motion)
		failed = failed or motion <= drift + .018
	game.free()
	await create_timer(.2).timeout
	if not failed:
		print("WIND PASS")
	quit(1 if failed else 0)
