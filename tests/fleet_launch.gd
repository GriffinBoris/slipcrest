extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

# Six identical roll-outs in Launch Valley. Production physics at 120 Hz,
# player camera after two closer angles to inspect suspension and tire shear.
const DT := 1. / 120.
const SPAN := [1.16, 1.28, 1.87, 1.15, 1.97, 2.64]


func _initialize():
	run.call_deferred()


func run():
	var game = preload("res://src/main.tscn").instantiate()
	game.demo = true
	game.event_profile = "res://build/rollout.cfg"
	root.add_child(game)
	game.set_process(false)
	game.hud = false
	game.ui.visible = false
	game.garage()
	game.site = 0
	game.weather = 0
	var ok := true
	for kind in [5, 3, 2, 4, 1, 0]:
		game.selection = [kind, 1]
		game.sand.reseed(0)
		game.launch()
		var m = game.riders[0]
		var cam: Camera3D = game.cameras[0]
		var span: float = SPAN[kind]
		for frame in 120:
			for tick in 4:
				var turn := .14 if frame >= 54 and frame < 83 else 0.
				var gas := 1. if frame >= 16 else 0.
				var brake := 1. if frame >= 16 and frame < 50 else 0.
				game.advance(DT, [[gas, brake, turn, 0., 0., false]])
			game.update_scene(4. * DT)
			var target: Vector3 = m.p + Vector3.UP * (.12 if kind != 0 else .21)
			if frame < 40:
				var yaw := .84 + .014 * frame
				cam.global_position = target + span * Vector3(3.41 * sin(yaw), .56, 3.41 * cos(yaw))
				cam.look_at(target)
				cam.fov = 33.
			elif frame < 82:
				var yaw := 1.81 + .012 * (frame - 40)
				target.z -= span * .31
				cam.global_position = target + span * Vector3(3.38 * sin(yaw), .29, 3.38 * cos(yaw))
				cam.look_at(target)
				cam.fov = 36.
			await RenderingServer.frame_post_draw
		print(spec.RideGameRides[kind], " distance ", m.total, " m, crashes ", m.crash_count)
		ok = ok and m.total > 8. and m.crash_count == 0
		for engine in game.motors:
			engine.stop()
	await create_timer(.4).timeout
	game.free()
	await create_timer(.32).timeout
	print("Fleet launch ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
