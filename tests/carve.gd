extends SceneTree
# Start on the same fresh surface each run. The right stick first looks at
# the near wheels, then returns to the rider's chase camera for the carve.
const DT := 1. / 120.
var game
var tick := 0
var safe := true


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.world_seed = 275251
	game.sand.reseed(game.world_seed)
	game.selection[0] = 3
	game.launch()
	physics_frame.connect(drive)


func drive():
	var gas := 1.
	var brake := 0.
	var steer := 0.
	var orbit := Vector2.ZERO
	var slide := false
	if tick < 660:
		gas = 0. if tick < 86 or tick > 515 else 1.
		brake = 1. if tick < 196 and tick >= 86 else 0.
		orbit = Vector2(.415, -.27) * (1. - smoothstep(294., 502., tick))
		steer = .48 * smoothstep(324., 390., tick)
		slide = tick > 438 and tick < 492
	else:
		if tick == 660:
			game.garage()
			game.selection[0] = 0
			game.launch()
		orbit = Vector2(-.37, -.24) * (1. - smoothstep(953., 1118., tick))
		if tick > 1340:
			gas = .0
	game.advance(DT, [[gas, brake, steer, 0., 0., slide, orbit, false]])
	var m = game.riders[0]
	safe = safe and m.crash_count == 0 and m.p.is_finite()
	if tick % 120 == 119:
		print("tick ", tick + 1, " mph ", snappedf(m.speed() * .62137, .1),
			" slip ", snappedf(m.wheels.back().slip, .01), " travel ", snappedf(m.total, .1),
			" soil ", snappedf(game.sand.shifted, .01))
	tick += 1
	if tick == 1500:
		physics_frame.disconnect(drive)
		print("Carve ", safe, " air ", m.best_air)
		game.free()
		quit(0 if safe else 1)
