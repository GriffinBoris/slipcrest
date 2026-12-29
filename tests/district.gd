extends SceneTree

static var constants = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Desert = preload("res://src/rendering/terrain/DesertSky.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func run():
	terrain()
	atmosphere()
	spin_pit()
	ride(0)
	ride(2)
	ride(2, true)
	print("District: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func terrain():
	var s = SandApi.Create(412)
	for spec in [["park", 2], ["park_light", 4], ["twilight", 1]]:
		var file := FileAccess.open("res://assets/sand/" + spec[0] + ".bin", FileAccess.READ)
		expect(file and file.get_length() == constants.ParksSize * constants.ParksSize * spec[1], spec[0])
	for p in constants.ParksSites:
		expect(s.support(p.x, p.y).y > .945, "safe start at " + str(p))
		var corners := 0.
		for i in 2:
			for j in 2:
				corners += s.base(p.x + i, p.y + j)
		expect(absf(s.base(p.x + .5, p.y + .5) - .25 * corners) < .00001, "bilinear contact")
	for border: float in [-1022., -866., 755., 1022.]:
		var x = constants.ParksX + border
		expect(absf(s.base(x + .002, 31.) - s.base(x - .002, 31.)) < .015, "edge continuity")
	var wall = constants.ParksSites[0]
	var climb = s.base(wall.x, wall.y + 108.) - s.base(wall.x, wall.y)
	expect(climb > 32. and climb < 35., "hill climb elevation gain")
	var bowl = constants.ParksSites[1]
	var low = s.base(bowl.x, bowl.y + 135.)
	var drop = s.base(bowl.x, bowl.y) - low
	expect(drop > 44. and drop < 48., "bowl descent")
	expect(s.base(bowl.x, bowl.y + 276.) - low > 39., "opposite rim of Titan Bowl")
	var canyon = constants.ParksSites[3]
	for side in [-1., 1.]:
		var lift = s.base(canyon.x + side * 108., canyon.y) - s.base(canyon.x, canyon.y)
		expect(lift > 31., "solid canyon wall")
	var flat = constants.ParksSites[5]
	for side: float in [-32., 0., 32.]:
		var peak := 0.
		var x = flat.x + side
		for i in 1281:
			peak = maxf(peak, absf(s.height(x, flat.y + i) - 71.))
		expect(peak < .096, "level half mile plus braking area")
	var camp = constants.ParksSites[4]
	expect(s.base(camp.x + 18., camp.y + 40.) - s.base(camp.x, camp.y + 40.) > 4., "camp ledge")


func atmosphere():
	var world := Desert.new()
	root.add_child(world)
	var s = SandApi.Create(4466)
	var riders := [MachineApi.Create(s), MachineApi.Create(s)]
	world.conditions(0, 0., riders)
	var sun = world.key.basis.z.y
	var gust = s.airflow(10.).z
	world.conditions(1, 0., riders)
	expect(world.key.basis.z.y < sun * .4, "low sunset angle")
	world.conditions(2, 0., riders)
	expect(world.key.light_energy < .65 and world.env.fog_light_energy < .18, "moonlight")
	world.conditions(3, DT, riders)
	expect(s.airflow(10.).z > gust + 8. and s.storm, "wind changes in the contact model")
	var haze = world.env.fog_density
	world.conditions(3, .83, riders)
	expect(world.env.fog_density > .008 and world.env.fog_density != haze, "storm visibility")
	world.conditions(0, 0., riders)
	expect(not s.storm and is_equal_approx(s.airflow(10.).z, gust), "clear air restored")
	world.conditions(4, 66., riders)
	var low = world.key.basis.z.y
	expect(low < .16 and world.key.light_energy > 1.5, "low sun during a dusk ride")
	world.conditions(4, 0., riders)
	expect(world.dusk_time == 66., "pausing freezes the dusk clock")
	world.conditions(4, 61., riders)
	expect(world.key.light_energy < .41, "twilight direct light dims")
	world.conditions(4, 80., riders)
	expect(world.dusk_time == 180. and is_equal_approx(world.key.basis.z.y, sun), "moon rises")
	world.begin_dusk()
	world.conditions(4, 0., riders)
	expect(world.dusk_time == 0. and world.key.light_energy > 2., "new ride restarts dusk")
	world.free()


func spin_pit():
	var s := Sand.new()
	var at := Vector3(0., s.height(0., 0.), 0.)
	var slipping := 0
	for tick in 250:
		s.imprint(at, at, .26, 1., 22., DT, 0., .35, 65., Vector2.DOWN, 22.)
		s.settle(DT)
		for wave in s.slides:
			if wave.undercut and wave.transport > 0.:
				slipping += 1
	expect(slipping > 5 and s.slid > .0001, "loose pit walls slip under wheelspin")
	for tick in 600:
		s.settle(DT)
	var volume = s.tossed
	for tile in s.tiles.values():
		for d in tile.get_data().to_float32_array():
			volume += d
	expect(absf(volume * constants.SandPitch * constants.SandPitch) < .000001, "pit slippage conserves sand")
	expect(s.slides.is_empty() and s.in_flight.is_empty(), "pit settles after spin stops")


func ride(site: int, coast := false):
	var s := Sand.new()
	var m = MachineApi.Create(s)
	var start = constants.ParksSites[site]
	m.spawn(start)
	var distance := 108. if site == 0 else 470.
	var label: String = constants.ParksPlaces[site] + (" coast" if coast else " full power")
	var landings := [66., 118., 190., 245., 345.]
	var on_line := true
	for tick in 4200:
		# Roll off after the apex of the fifth jump to settle the rear.
		# The other pass stays at full throttle all the way through.
		var lift = coast and m.launch_count == 4 and m.air > .3 and m.v.y < 0.
		var before = m.launch_count
		m.step(DT, 0. if lift else 1., 0., 0., 0., 0., false)
		s.settle(DT)
		var progress = m.p.z - start.y
		if site == 2 and m.launch_count > before:
			if before < landings.size():
				on_line = on_line and m.last_air > .9 and absf(progress - landings[before]) < 15.
			else:
				# A short rebound can follow the final full-power landing.
				on_line = on_line and m.last_air < .45 and progress < 380.
		if progress >= distance or m.disabled > 0.:
			break
	expect(m.crash_count == 0 and m.p.z - start.y >= distance, "ride " + label)
	if site == 0:
		expect(absf(m.p.x - start.x) < 16., "reach finish inside climb gates")
	else:
		print("  ", label, " landings ", m.launch_count, " longest airtime ", m.best_air)
		expect(on_line and m.best_air > 1.5 and m.best_air < 2.05, label + " landing zones")
		if coast:
			expect(m.launch_count == 5, "five clean dune jumps")
		else:
			expect(m.launch_count in [5, 6], "five dune jumps with at most one rebound")
