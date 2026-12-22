extends SceneTree
var game


func _initialize():
	call_deferred("play")


func shot(label: String):
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/" + label + ".png")


func run_for(ticks: int):
	for i in ticks:
		game.advance(1. / 120., [[1., 0., 0., 0., 0., false], [1., 0., 0., 0., 0., false]])


func play():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	await shot("garage")
	game.press(-2, "ok")
	game.press(-2, "ok")
	await shot("start")
	run_for(339)
	await shot("wheels")
	run_for(189)
	await shot("jump")
	game.press(-2, "pause")
	await shot("pause")
	game.garage()
	game.cursor = game.rows().find("Screen")
	game.press(-2, "right")
	await shot("twogarage")
	game.cursor = game.rows().find("Ride")
	game.press(-2, "ok")
	await shot("join")
	game.press(-3, "ok")
	run_for(270)
	await shot("pair")
	game.pause_ride()
	game.cursor = game.rows().find("Split")
	game.press(-2, "ok")
	game.resume()
	await shot("stack")
	game.press(-2, "cam")
	game.press(-2, "cam")
	await shot("helmet")
	game.pause_ride()
	game.cursor = game.rows().find("Controls")
	game.press(-2, "ok")
	await shot("help")
	game.free()
	await create_timer(.3).timeout
	print("VISUAL PASS")
	quit()
