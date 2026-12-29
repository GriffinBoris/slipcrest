extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Desert = preload("res://src/rendering/terrain/DesertSky.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Camp = preload("res://src/world/DesertCamp.cs")
var checks := 0
var failures := 0


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	run.call_deferred()


func run():
	var sky := Desert.new()
	root.add_child(sky)
	var camp := Camp.new()
	sky.add_child(camp)
	var s = SandApi.Create(887)
	var pair := [MachineApi.Create(s), MachineApi.Create(s)]
	pair[1].p.x = 1780.
	var noon := Vector3.ZERO
	var morning := Vector3.ZERO
	for instant: float in [0., 166., 390., 402., 480., 527., 641., 658., 720.]:
		s.clock = instant
		s.sample_air()
		sky.conditions(spec.DesertSkyCycle, .25, pair)
		var dir = sky.key.basis.z
		expect(dir.is_finite() and is_equal_approx(dir.length(), 1.), "valid key light")
		expect(sky.moon_dir.is_equal_approx(-sky.sun_dir), "opposing moon")
		expect(sky.cycle_time == fposmod(instant, spec.DesertSkyCycleLength), "time follows saved world")
		var airflow = sky.cloud_state
		sky.conditions(spec.DesertSkyCycle, 0., pair)
		expect(sky.cloud_state == airflow and sky.key.basis.z == dir, "frozen while paused")
		match int(instant):
			0:
				morning = dir
				expect(dir.x < 0. and not sky.lamp_needed, "first morning from the east")
			166:
				noon = dir
				expect(noon.y > .85 and not camp.poles[0].visible, "daylight")
			390:
				expect(dir.x > 0. and dir.y < .14 and sky.lamp_needed, "sundown headlights")
			402:
				expect(sky.key.light_energy < .65, "fading direct sun")
			527:
				expect(camp.poles[0].visible and sky.lamp_needed, "full night")
				expect(dir.dot(noon) > .99 and sky.key.light_energy < .54, "moon shadows")
			658:
				expect(sky.sun_dir.x < 0. and sky.sun_dir.y > 0., "sun rises opposite sunset")
			720:
				expect(morning.is_equal_approx(dir), "continuous loop")
	var old = sky.cloud_state
	s.clock += 20.
	s.sample_air()
	sky.conditions(0, 0., pair)
	expect(not sky.lamp_needed and not camp.poles[0].visible, "return to normal daylight")
	expect(old.distance_to(sky.cloud_state) > 133., "upper wind drives cloud projection")
	var day = sky.cloud_state
	sky.conditions(0, 0., [pair[1]])
	expect(day == sky.cloud_state, "switching camera cannot move shadows")
	s.reseed(885)
	sky.conditions(0, 0., pair)
	expect(day != sky.cloud_state, "seed dependent sky")
	sky.free()
	print("Day cycle: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
