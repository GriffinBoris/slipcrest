extends "res://tests/garage_frames.gd"

const DUNE := Vector2(1376,-740)
var lab = preload("res://tests/IslandFixture.cs").new()

# Use the engine's real physics cadence, including catch-up ticks. Only
# replace polling the keyboard with a repeatable throttle and steering.
var throttle := 0.
var driving := false
var choosing := false
var wake := 0
var water
var rear := false


func advance():
	if not driving or game.loading:
		return
	# The desktop can take focus while a queued window is running. Include
	# the real pause/resume cost, but never measure an idle menu as a drive.
	if not choosing and game.mode == spec.RideGameModePause:
		print("FOCUS resumed at ", game.sand.clock)
		game.resume()
	if game.loading or game.mode != spec.RideGameModeRide:
		return
	var start := Time.get_ticks_usec()
	var before: int = managed.ThreadBytes
	game.advance(1./120., [[throttle, 0., 0., 0., 0., false, Vector2.ZERO, rear]])
	physics_bytes += managed.ThreadBytes - before
	ticks += 1
	physics_us += Time.get_ticks_usec() - start
	if water:
		wake = maxi(wake, water.get("WakeCount"))


func check(ok: bool, label: String):
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func place(at: Vector2, yaw := 0.):
	driving = false
	game.riders[0].spawn(at, yaw)
	game.cameras[0].initialized = false
	var start := Time.get_ticks_usec()
	await process_frame
	while game.loading:
		await process_frame
	print("LOAD travel %.3f s" % ((Time.get_ticks_usec() - start) / 1e6))
	driving = true


func crossing(label: String, at: Vector2, yaw: float, speed: float):
	await place(at, yaw)
	water = game.desert.get_node("Wakes")
	wake = 0
	var m = game.riders[0]
	m.v = m.basis.z * speed
	m.gear = 3
	for w in m.wheels:
		w.speed = speed / w.radius
	throttle = .85
	await step(label, "", "", 1500, Callable(), 3.5)
	throttle = 0.
	print("DRIVE ", label, " from ", at, " to ", m.p, " wakes ", wake)
	check(wake > 0, label + " must enter water")
	check(game.mode == spec.RideGameModeRide, label + " interrupted during the drive")
	water = null


func run():
	await start_game()
	game.set_physics_process(false)
	physics_frame.connect(advance)
	game.selection[0] = spec.MachineRail
	game.prefs.values[9] = 1
	if "--native" in OS.get_cmdline_user_args() or "--downshift" in OS.get_cmdline_user_args():
		game.prefs.scale = 1.
	game.launch()
	var start := Time.get_ticks_usec()
	while game.loading:
		await process_frame
	print("LOAD ride %.3f s" % ((Time.get_ticks_usec() - start) / 1e6))
	print("Render scale ", game.views[0].scaling_3d_scale)
	driving = true
	throttle = 1.
	await step("First throttle", "", "", 600, Callable(), 1.5)
	throttle = 0.
	if "--downshift" in OS.get_cmdline_user_args():
		await step("Adaptive scale", "", "", 10, func():
			game.prefs.scale = .85
			game.prefs.cuts = spec.RidePreferencesCuts
			game.prefs.apply_scale(game))
	await crossing("River", Vector2(-640,-680), -PI/2., 16.)
	if "--downshift" in OS.get_cmdline_user_args():
		await step("Adaptive recovery", "", "", 10, func():
			game.prefs.scale = .95
			game.prefs.cuts = 0
			game.prefs.apply_scale(game))
	await crossing("Lake", Vector2(1275,-548), -PI/2., 16.)
	await crossing("Flats", Vector2(-60,-1080), PI, 19.)
	await crossing("Surf", lab.Strand(200.,45.), PI/2., 23.)
	await place(DUNE)
	for i in 3:
		await step("Camera/%d" % ((i+1)%3), "cam", "", 30)
		if i == 1:
			check(game.rear_view.view != null, "cockpit mirror")
			rear = true
			await step("Look back")
			rear = false
	# Bring the first front to the middle of its path (see living_sands.gd).
	var storm: Vector2 = game.sand.storm_progress(game.sand.clock)
	await step("Storm front", "", "", 60, func(): game.sand.sky_offset += (1. - storm.x)*480. - storm.y/23. + 65.)
	check(game.desert.get_node("DustStorm").visible, "dust front shown")
	game.sand.sky_offset = 0.
	for index in [2,3,0]:
		await step("Sky/%d" % index, "", "", 45, func(): game.weather = index)
	# A fast GPU can have reached native resolution again by now.
	if "--downshift" in OS.get_cmdline_user_args():
		await step("Adaptive swaps", "", "", 10, func():
			game.prefs.fast = 0
			game.prefs.scale = .95
			game.prefs.cuts = 1
			game.prefs.apply_scale(game))
	for i in spec.RideGameRides.size():
		choosing = true
		await step("Pause", "pause")
		await step("Choose swap", "right", "Swap vehicle")
		choosing = false
		await step("Swap/" + game.value("Swap vehicle"), "ok", "", 25)
		if game.selection[0] == spec.MachineMx:
			await step("Crash", "", "", 40, func(): game.riders[0].basis = Basis(Vector3.RIGHT, PI))
			check(game.riders[0].disabled > 0, "inverted landing")
			game.riders[0].spawn(DUNE)
	await step("Recovery", "", "", 20, func(): game.atlas.dispatch(game))
	check(game.atlas.stranded != null, "recovery available")
	if game.atlas.stranded:
		await place(game.atlas.origin + Vector2(0,6))
		await step("Approach strap", "", "", 60)
		await step("Tow strap", "tow", "", 35)
		check(game.tow.attached, "strap attached")
		game.atlas.dispatch(game)
	await place(DUNE)
	await step("Enable worms", "", "", 10, game.toggle_hunt)
	game.hunt.hunters[0].Rng.seed = 11
	game.hunt.hunters[0].Age = -1.5
	await step("Sandworm", "", "", 1500, Callable(), 4.)
	check(not game.hunt.visuals.is_empty(), "worm breach")
	driving = false
	physics_frame.disconnect(advance)
	memory("ride")
	finish("Ride")
