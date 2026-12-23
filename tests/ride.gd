extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Reproducible game capture. Only the inputs and menu choices are scripted.
const DT = 1. / 120.
var game
var tick := 0
var worst_grip := 0.
var worst_peg := 0.
var clearances := [100., 100.]
var record := []


func _initialize():
	call_deferred("start")


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	physics_frame.connect(drive)
	process_frame.connect(measure)


func measure():
	if game.mode != spec.RideGameModeRide:
		return
	for i in game.active:
		var rig = game.rigs[i]
		worst_grip = maxf(worst_grip, rig.grip_error)
		worst_peg = maxf(worst_peg, rig.peg_error)
		var eye: Vector3 = game.cameras[i].position
		clearances[i] = minf(clearances[i], eye.y - game.sand.height(eye.x, eye.z))
		if game.riders[i].crash_count:
			push_error("Unexpected crash during capture")


func drive():
	tick += 1
	if tick == 121:
		game.press(-2, "ok")
		game.press(-2, "ok")
	if tick == 881:
		record.append(game.riders[0].best_air)
		game.garage()
		game.cursor = game.rows().find("Screen")
		game.press(-2, "right")
		game.cursor = game.rows().find("Ride")
		game.press(-2, "ok")
		game.press(-3, "ok")
	if tick == 1657:
		game.pause_ride()
		game.cursor = game.rows().find("Split")
		game.press(-2, "ok")
		game.resume()
	if tick == 2121:
		game.press(-3, "cam")
		game.press(-3, "cam")
	if game.mode == spec.RideGameModeRide:
		var curve := 0.
		var nose := 0.
		var lean := 0.
		var orbit := Vector2.ZERO
		if game.active == 1:
			# Hold the right stick around the side of the bike on takeoff.
			orbit.x = .565 * smoothstep(420., 570., tick) * (1. - smoothstep(670., 820., tick))
			orbit.y = -.47 * orbit.x
			# Carve an S before the first takeoff.
			if tick > 211 and tick < 351:
				curve = .29 * sin(TAU * (tick - 211) / 140.)
			if tick > 581 and tick < 610:
				nose = -.4
			if tick > 594 and tick < 626:
				lean = .46
		game.advance(DT, [[1., 0., curve, nose, lean, false, orbit, false], [1., 0., 0., 0., 0., false]])
	if tick == 2736:
		physics_frame.disconnect(drive)
		process_frame.disconnect(measure)
		for m in game.riders:
			record.append(m.best_air)
		print(
			"Flight records ",
			record,
			" rig errors (m) ",
			worst_grip,
			" / ",
			worst_peg,
			" minimum camera heights ",
			clearances
		)
		var valid: bool = (
			worst_peg < .0001 and worst_grip < .0001 and clearances.min() > .15 and record.min() > 1.
		)
		game.free()
		quit(0 if valid else 1)
