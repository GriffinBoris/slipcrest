extends SceneTree
# Controlled skid from a known lateral velocity, with neutral inputs. The
# first pass is recoverable, the second tests whether a buried edge trips.
const DT := 1. / 120.
var game
var tick := 0
var first_crashes := 0


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.launch()
	physics_frame.connect(drive)


func drive():
	if tick == 328:
		first_crashes = game.riders[0].crash_count
		game.garage()
		game.sand.reseed(0)
		game.launch()
	var m = game.riders[0]
	if tick == 75 or tick == 403:
		m.v = m.basis.x * (4. if tick == 75 else 10.) + m.basis.z
		for tire in m.wheels:
			tire.speed = 1. / tire.radius
	var orbit := Vector2(-.087, -.21)
	game.advance(DT, [[0., 0., 0., 0., 0., false, orbit, false]])
	tick += 1
	if tick == 984:
		physics_frame.disconnect(drive)
		print("Low speed falls ", first_crashes, ", fast falls ", m.crash_count)
		game.free()
		quit()
