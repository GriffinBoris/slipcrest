extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var ParcelApi = load("res://src/simulation/terrain/Parcel.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")

const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
var failures := 0
var checks := 0


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	call_deferred("run")


func run():
	check_weather()
	check_treads()
	check_wind()
	check_trajectory()
	check_particles()
	print("Sand: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func check_weather():
	var terrain = SandApi.Create(37185)
	var before = terrain.folds.duplicate()
	# The previous sample now lies under the coastal survey. Exercise the
	# same seeded generator there and a complete dry tile further south.
	var sample = terrain._dunes(4381.25, -2385.75)
	var inland = terrain.base(4381.25, 2385.75)
	var wind = terrain.phase
	var launch = terrain.base(1.5, 210.)
	expect(
		absf(sample - terrain._dunes(4381.25 - spec.SandPeriod, -2385.75 + spec.SandPeriod)) < .00001,
		"seeded dunes still meet at periodic boundaries"
	)
	expect(absf(inland - terrain.base(4381.25 - spec.SandPeriod, 2385.75 + spec.SandPeriod)) < .00001,
		"whole inland surface meets at periodic boundaries")
	terrain.reseed(37965)
	expect(absf(sample - terrain._dunes(4381.25, -2385.75)) > .3, "new seed changes geometry")
	expect(terrain.phase != wind, "new seed changes wind")
	expect(launch == terrain.base(1.5, 210.), "launch approach preserved")
	terrain.reseed(37185)
	expect(terrain.folds == before and terrain.phase == wind, "replay volume and wind by seed")
	var at := Vector3(0., terrain.height(0., 0.), 0.)
	var kick = terrain.imprint(at, at, .23, 1., 28., DT, 0., .31, 90., Vector2.DOWN, 28.)
	expect(kick.z < 0. and kick.y > 0., "powered tread throws up and back")
	expect(terrain.tossed > 0. and not terrain.in_flight.is_empty(), "soil goes into flight")
	var balance = terrain.tossed
	for tile in terrain.tiles.values():
		for d in tile.get_data().to_float32_array():
			balance += d
	expect(absf(balance) * spec.SandPitch * spec.SandPitch < .000001, "conserves in-flight volume")
	var generation = terrain.revision
	terrain.reseed(37185)
	expect(terrain.tiles.is_empty() and terrain.in_flight.is_empty(), "no previous cuts or packets")
	expect(
		terrain.pending_slopes == 0 and terrain.soil.Samples == 0, "clears cache and collapse queue"
	)
	expect(terrain.revision != generation, "invalidates stationary views")
	var repeated = terrain.imprint(at, at, .23, 1., 28., DT, 0., .31, 90., Vector2.DOWN, 28.)
	expect(kick.is_equal_approx(repeated), "stable impulse sequence")


func check_wind():
	var terrain = SandApi.Create(275251)
	var initial = terrain.wind_frame
	var speed = terrain.air
	for tick in 120:
		terrain.settle(DT)
	var gust = terrain.wind_frame
	expect(not terrain.air.is_equal_approx(speed), "the gust varies over a ride")
	var d = (terrain.airflow(1. + DT) - terrain.airflow(1. - DT)) / (2. * DT)
	expect(
		Vector2(d.x, d.y).distance_to(Vector2(gust.z, gust.w)) < .001,
		"gust transport and air velocity agree"
	)
	expect(terrain.tiles.is_empty(), "ambient dust leaves the solid bed intact")
	terrain.reseed(275251)
	expect(terrain.wind_frame == initial, "the same seed resets gust motion")
	terrain.reseed(275252)
	expect(terrain.wind_frame != initial, "fresh seeds change the gusts")
	# A straight vertical throw has no initial horizontal motion.
	var parcel = ParcelApi.new()
	parcel.pos = Vector3(0., terrain.height(0., 0.) + .1, 0.)
	parcel.velocity = Vector3.UP * 3.
	parcel.amount = .001
	terrain.in_flight.append(parcel)
	terrain.tossed = parcel.amount
	for tick in 21:
		terrain.settle(DT)
	expect(parcel.pos.dot(spec.SandDownwind) > 0., "wind carries ejected material downwind")


func check_trajectory():
	var landings := []
	for blocked in [false, true]:
		var terrain := Sand.new()
		var packet = ParcelApi.new()
		packet.pos = Vector3(0., terrain.height(0., 0.) + .05, 0.)
		packet.velocity = Vector3(0., 2.18, 4.45)
		packet.amount = .001
		terrain.in_flight.append(packet)
		terrain.tossed = packet.amount
		for tick in 144:
			if blocked and tick == 12:
				# Raise a bank *after* the packet has already left the wheel.
				for j in range(11, 16):
					terrain.get_tile(Vector2i.ZERO).set_pixel(0, j, Color(.45, 0., 0.))
			terrain.settle(DT)
			if tick == 14:
				expect(packet.velocity.y < 2. and packet.velocity.z < 4.45, "gravity and drag")
			if terrain.in_flight.is_empty():
				landings.append(tick)
				break
		expect(terrain.tossed < .000001, "parcel lands")
	expect(landings.size() == 2 and landings[1] + 5 < landings[0], "bank intercepts spray")


func check_particles():
	var terrain := Sand.new()
	var bike = MachineApi.Create(terrain)
	bike.spawn(Vector2.ZERO)
	var plume := Spray.new()
	root.add_child(plume)
	plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, DT, true)
	var at := Vector3(0., terrain.height(0., 0.), 0.)
	plume.RiderContact(at, Vector3.ZERO, DT)
	expect(plume.Active == 0, "still ragdoll emits no dust")
	plume.RiderContact(at, Vector3(4., -6., 3.), DT)
	plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, DT, true)
	expect(plume.Active > 0 and plume.Active <= plume.MaxGrit, "impact spray")
	terrain.reseed(0)
	plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, DT, true)
	expect(plume.Active == 0 and plume.LiveDust == 0, "resets visible grit")
	plume.free()


func check_treads():
	var s := Sand.new()
	var patterns := []
	for kind in 4:
		s.reseed(0)
		var width := .28
		var r := .35
		for i in 80:
			var at := Vector3(0., 0., i * .10)
			s.imprint(
				at, at - Vector3.BACK * .10, width, 1., .1, 1. / 120.,
				wrapf(i * .1 / r, -PI, PI), r, 12. / r, Vector2.DOWN,
				.1, 0., .84, 0., 0., 0., 0., kind
			)
		var sum = s.tossed
		for image in s.tiles.values():
			for v in image.get_data().to_float32_array():
				sum += v
		expect(absf(sum * spec.SandPitch * spec.SandPitch) < .000001, "tread %d conserves sand" % kind)
		var pattern := PackedFloat32Array()
		for z in range(5, 190):
			pattern.append(s.pixel(0, z))
		patterns.append(pattern)
	for i in 4:
		for j in i:
			var diff := 0.
			for k in patterns[i].size():
				diff += absf(patterns[i][k] - patterns[j][k])
			expect(diff > .04, "distinct tread floors for %d and %d" % [i, j])
