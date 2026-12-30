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
	atmosphere()
	spin_pit()
	print("District: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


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
