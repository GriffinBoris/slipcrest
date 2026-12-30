extends SceneTree
# A continuous wheelie, front-wheel stop and a second run with a bad landing.
const DT := 1. / 120.
var game
var tick := 0
var wheelie := 0
var stoppie := 0
var contact := 0
var wreck := 0
var clearance := 100.
var stretch := 0.


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.launch()
	physics_frame.connect(ride)


func ride():
	var phase := tick - 540
	if phase == 0:
		game.garage()
		game.sand.reseed(0)
		game.launch()
	var pedal := 1.
	var brake := 0.
	var pitch := 0.
	var orbit := Vector2.ZERO
	if phase < 0:
		pedal = 1. if tick < 248 else 0.
		brake = 1. if tick >= 248 and tick < 410 else 0.
		if tick >= 60 and tick < 195:
			pitch = -1.
		if tick >= 248 and tick < 404:
			pitch = 1.
		orbit = Vector2(.47, -.184)
	else:
		pitch = 1. if phase > 485 and phase < 712 else 0.
		pedal = 0. if phase > 634 and phase < 1108 else 1.
		orbit = (
			Vector2(.42, -.105)
			* smoothstep(210., 505., phase)
			* (1. - smoothstep(603., 746., phase))
		)
	game.advance(DT, [[pedal, brake, 0., pitch, 0., false, orbit, false]])
	var m = game.riders[0]
	if m.stunt == "Wheelie":
		wheelie += 1
	if m.stunt == "Stoppie":
		stoppie += 1
	if game.falls[0] != null:
		var tumble = game.falls[0]
		wreck += 1
		contact = tumble.Contacts
		for link in tumble.Links:
			var a: Vector3 = tumble.Points[int(link.x)]
			var b: Vector3 = tumble.Points[int(link.y)]
			stretch = maxf(stretch, absf(a.distance_to(b) - link.z))
	if game.cameras and tick > 12 and (phase < 0 or phase > 12):
		var eye: Vector3 = game.cameras[0].position
		clearance = minf(clearance, eye.y - game.sand.height(eye.x, eye.z))
	tick += 1
	if tick == 1812:
		physics_frame.disconnect(ride)
		print(
			"Balance ",
			wheelie,
			" / ",
			stoppie,
			" ticks, slide ",
			wreck,
			" contacts ",
			contact,
			" stretch ",
			stretch,
			" clearance ",
			clearance
		)
		var ok: bool = (
			wheelie > 60
			and stoppie > 40
			and wreck > 442
			and contact > 6
			and m.crash_count == 1
			and m.disabled == 0
			and clearance > .13
			and (not game.rigs or not game.rigs[0].pilot.top_level)
		)
		game.free()
		quit(0 if ok else 1)
