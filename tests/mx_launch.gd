extends SceneTree

# A repeatable eight-second launch with the production input, physics, spray,
# chase camera and audio paths. The two side views only change the camera.
const DT := 1. / 120.


func _initialize():
	run.call_deferred()


func run():
	var game = preload("res://src/main.tscn").instantiate()
	game.demo = true
	game.event_profile = "res://build/mx-launch.cfg"
	root.add_child(game)
	game.set_process(false)
	game.hud = false
	game.ui.visible = false
	game.garage()
	game.site = 35
	game.weather = 0
	game.selection = [0, 1]
	game.sand.reseed(0)
	game.launch()
	var bike = game.riders[0]
	var cam: Camera3D = game.cameras[0]
	for i in 10:
		game.update_scene(1. / 30.)
		await process_frame
	var depth := 0.
	var captured := 0
	for i in 960:
		var turn := .19 if i > 90 and i < 227 else -.12 if i > 399 and i < 535 else 0.
		var gas := 1. if i >= 32 and i < 830 else 0.
		var brake := 1. if i >= 32 and i < 236 else 0.
		game.advance(DT, [[gas, brake, turn, 0., 0., false]])
		if i == 235:
			depth = bike.physics.RutDepth
		if i % 4 != 3:
			continue
		game.update_scene(4. * DT)
		if i >= 98 and i < 330:
			cam.global_position = bike.p + Vector3(3.43, .35, -1.66)
			cam.look_at(bike.p + Vector3(-.12, .21, -.54), Vector3.UP)
			cam.fov = 35.
		elif i >= 660:
			cam.global_position = bike.p + Vector3(3.5, .16, 1.37)
			cam.look_at(bike.p + Vector3(-.12, .21, -.54), Vector3.UP)
			cam.fov = 39.
		await RenderingServer.frame_post_draw
		captured += 1
	var ok: bool = (
		captured == 240 and depth > .17 and bike.crash_count == 0
		and bike.total > 90. and bike.best_air > .6
	)
	print("MX launch ", "PASS" if ok else "FAIL", " frames ", captured,
		" depth ", depth, " distance ", bike.total, " air ", bike.best_air)
	for engine in game.motors:
		engine.stop()
	await create_timer(.4).timeout
	game.free()
	await create_timer(.32).timeout
	quit(0 if ok else 1)
