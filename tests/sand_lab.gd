extends SceneTree

const Sand = preload("res://src/sand.gd")
const Spray = preload("res://src/spray.gd")
const Machine = preload("res://src/machine.gd")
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
	check_trajectory()
	check_particles()
	print("Sand: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check_weather():
	var terrain := Sand.new(37185)
	var before := terrain.folds.duplicate()
	var sample := terrain.base(4381.25, -2385.75)
	var wind := terrain.phase
	var launch := terrain.base(1.5, 210.)
	expect(
		absf(sample - terrain.base(4381.25 - Sand.PERIOD, -2385.75 + Sand.PERIOD)) < .00001,
		"seeded dunes still meet at periodic boundaries"
	)
	terrain.reseed(37965)
	expect(absf(sample - terrain.base(4381.25, -2385.75)) > .3, "new seed changes geometry")
	expect(terrain.phase != wind, "new seed changes wind")
	expect(launch == terrain.base(1.5, 210.), "launch approach preserved")
	terrain.reseed(37185)
	expect(terrain.folds == before and terrain.phase == wind, "replay volume and wind by seed")
	var at := Vector3(0., terrain.height(0., 0.), 0.)
	var kick := terrain.imprint(at, at, .23, 1., 28., DT, 0., .31, 90., Vector2.DOWN, 28.)
	expect(kick.z < 0. and kick.y > 0., "powered tread throws up and back")
	expect(terrain.tossed > 0. and not terrain.in_flight.is_empty(), "soil goes into flight")
	var balance := terrain.tossed
	for tile in terrain.tiles.values():
		for d in tile.get_data().to_float32_array():
			balance += d
	expect(absf(balance) * Sand.PITCH * Sand.PITCH < .000001, "conserves in-flight volume")
	var generation := terrain.revision
	terrain.reseed(37185)
	expect(terrain.tiles.is_empty() and terrain.in_flight.is_empty(), "no previous cuts or packets")
	expect(
		terrain.avalanches.is_empty() and terrain.bed.is_empty(), "clears cache and collapse queue"
	)
	expect(terrain.revision != generation, "invalidates stationary views")
	var repeated := terrain.imprint(at, at, .23, 1., 28., DT, 0., .31, 90., Vector2.DOWN, 28.)
	expect(kick.is_equal_approx(repeated), "stable impulse sequence")


func check_trajectory():
	var landings := []
	for blocked in [false, true]:
		var terrain := Sand.new()
		var packet := Sand.Parcel.new()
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
	var bike := Machine.new(terrain)
	bike.spawn(Vector2.ZERO)
	var plume := Spray.new()
	root.add_child(plume)
	plume.sync(bike, DT)
	var at := Vector3(0., terrain.height(0., 0.), 0.)
	plume.rider_contact(at, Vector3.ZERO, DT)
	expect(plume.active == 0, "still ragdoll emits no dust")
	plume.rider_contact(at, Vector3(4., -6., 3.), DT)
	plume.sync(bike, DT)
	expect(plume.active > 0 and plume.active <= plume.MAX_GRIT, "impact spray")
	terrain.reseed(0)
	plume.sync(bike, DT)
	expect(plume.active == 0 and plume.seeds.all(func(p): return p == null), "resets visible grit")
	plume.free()
