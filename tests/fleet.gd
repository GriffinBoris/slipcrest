extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var DropsApi = load("res://src/gameplay/Drops.cs")
# Use the real garage and riding code to show a loaded rail, a sport quad
# and the same seeded valley in solo and both two-player layouts.
const DT := 1. / 120.
var game
var tick := 0
var ok := true
var lowest := 100.


func _initialize():
	setup.call_deferred()


func setup():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.selection = [2, 3]
	game.layout = 1
	game.world_seed = 74105
	game.sand.reseed(game.world_seed)
	game.wild = DropsApi.scout(game.sand)
	game.site = spec.DropsWild
	game.showcase()
	physics_frame.connect(drive)


func command(label: String, action := "ok"):
	game.cursor = game.rows().find(label)
	assert(game.cursor >= 0)
	game.press(-2, action)


func finish_run():
	for m in game.riders:
		print(
			"  ",
			spec.RideGameRides[m.kind],
			" speed ",
			int(m.max_speed * .621371),
			" mph, distance ",
			m.total,
			" m, crashes ",
			m.crash_count
		)
		ok = ok and m.crash_count == 0 and m.total > 65.


func drive():
	if tick == 108:
		command("Workshop")
		game.cursor = game.rows().find("Tires")
	if tick == 192:
		command("Tires", "right")
	if tick == 350:
		command("Rider", "right")
		game.cursor = game.rows().find("Tires")
	if tick == 524:
		command("Done")
		game.cursor = game.rows().find("Drop zone")
	if tick == 720:
		command("Screen", "left")
		command("Ride")
	if tick == 1500:
		finish_run()
		game.garage()
		command("Screen", "right")
		command("Ride")
		game.press(-3, "ok")
	if tick == 1976:
		game.pause_ride()
		command("Split")
		game.resume()
	if tick == 2232:
		game.press(-2, "cam")
		game.press(-2, "cam")
	if tick == 2444:
		game.press(-2, "cam")
	if game.mode == spec.RideGameModeRide:
		var orbit := Vector2.ZERO
		if tick < 1500:
			orbit = (
				Vector2(.264, -.139)
				* smoothstep(865., 1168., tick)
				* (1. - smoothstep(1200., 1460., tick))
			)
		game.advance(DT, [[1., 0., 0., 0., 0., false, orbit, false], [1., 0., 0., 0., 0., false]])
		if tick > 736 and (tick < 1500 or tick > 1516):
			for k in game.active:
				var eye: Vector3 = game.cameras[k].position
				lowest = minf(lowest, eye.y - game.sand.height(eye.x, eye.z))
	tick += 1
	if tick == 2700:
		physics_frame.disconnect(drive)
		finish_run()
		ok = ok and lowest > .1 and game.layout == 2 and game.riders[0].tire == 1
		print("Fleet clearance ", lowest)
		game.free()
		await create_timer(.24).timeout
		quit(0 if ok else 1)
