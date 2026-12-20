extends SceneTree
# Rehearse two production rides, including a continuous hold and a brake release.
const DT := 1. / 120.
var game
var tick := 0
var good := true
var depth := 0.


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.site = 4
	game.press(-2, "ok")
	physics_frame.connect(drive)


func drive():
	tick += 1
	var orbit := Vector2.ZERO
	var steering := 0.
	var brake := 0.
	var gas := 1.
	var rear := false
	if tick == 961:
		var m = game.riders[0]
		print("Divide run: ", m.total, " m, peak speed ", m.max_speed, " km/h, spills ", m.crash_count)
		good = good and m.total > 140. and m.crash_count == 0
		game.garage()
		game.site = 0
		game.selection[0] = 1
		game.press(-2, "ok")
	if tick <= 960:
		if tick < 76:
			gas = 0.
		if tick > 643 and tick < 705:
			steering = .46
		if tick > 530 and tick < 912:
			orbit.x = .34 * sin(PI * (tick - 530) / 382.)
			orbit.y = .11
	elif tick <= 1680:
		brake = 1.
		if tick > 1490:
			orbit = Vector2(.34 + .13 * smoothstep(1490., 1680., tick), -.26)
	elif tick < 1800:
		gas = 0.
		orbit = Vector2(.47, -.26)
	else:
		orbit = Vector2(.47, -.26) * (1. - smoothstep(1800., 1970., tick))
		if tick > 2076:
			rear = true
	game.advance(DT, [[gas, brake, steering, 0., 0., false, orbit, rear]])
	if tick == 1680:
		depth = game.riders[0].rut_depth
		print("Spinning tyre depth: ", depth, " m")
	if tick == 2276:
		physics_frame.disconnect(drive)
		var m = game.riders[0]
		print("Breakout: ", m.total, " m, spills ", m.crash_count)
		good = good and depth > .26 and m.total > 10 and m.crash_count == 0
		game.free()
		quit(0 if good else 1)
