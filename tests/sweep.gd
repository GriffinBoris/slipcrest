extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var DropsApi = load("res://src/gameplay/Drops.cs")
# Two reproducible control inputs. Start at riding speed in Wild Dunes, then
# take the first training jump from rest and use a short airborne roll input.
const DT := 1. / 120.
var game
var tick := 0
var air_ticks := 0
var slip := 0.
var roll_rate := 0.
var falls := 0


func _initialize():
	start.call_deferred()


func start():
	game = load("res://src/main.tscn").instantiate()
	game.demo = true
	root.add_child(game)
	game.world_seed = 275251
	game.sand.reseed(game.world_seed)
	game.wild = DropsApi.scout(game.sand)
	game.site = spec.DropsWild
	game.launch()
	var m = game.riders[0]
	m.v = m.basis.z * 24.
	for w in m.wheels:
		w.speed = 24. / w.radius
	physics_frame.connect(drive)


func drive():
	if tick == 540:
		falls = game.riders[0].crash_count
		game.garage()
		game.site = 0
		game.launch()
	var m = game.riders[0]
	var turn := 1. if tick > 34 and tick < 396 else 0.
	var roll := 0.
	if tick >= 540 and m.flying:
		air_ticks += 1
		if air_ticks < 57:
			roll = 1.
		roll_rate = maxf(roll_rate, absf(m.spin.dot(m.basis.z)))
	game.advance(DT, [[.84 if tick < 540 else 1., 0., turn, 0., roll, false]])
	if tick < 540 and not m.disabled and m.grounded:
		slip = maxf(slip, m.skid)
	tick += 1
	if tick == 1368:
		falls += m.crash_count
		print("Sweep slides %.2f m/s, rolls %.1f deg/s, %d crashes" % [slip, rad_to_deg(roll_rate), falls])
		physics_frame.disconnect(drive)
		game.free()
		quit()
