extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Drive the production solver at the same fixed rate as the game.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Hill = preload("res://tests/fixtures/HillDriveHill.cs")
const Reaction = preload("res://tests/fixtures/reaction.gd")
const DT := 1. / 120.
var failures := 0
var checks := 0


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	for kind in 4:
		test_launch(kind)
		test_balance(kind)
		# A cage keeps its driver and rolls on. The rolling suite covers that.
		if kind != spec.MachineRail:
			test_wheelie(kind)
			test_stoppie(kind)
			test_crash(kind)
			test_rise(kind)
		test_options(kind)
	test_collision()
	print("Dynamics: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func test_launch(kind: int):
	var sand := Dunes.new()
	sand.Tall = 2.1
	var m = MachineApi.Create(sand, kind)
	m.spawn(Vector2.ZERO)
	expect(m.kind == kind and m.wheels.size() == (2 if kind == spec.MachineMx else 4), "wheel set")
	var starter := 0
	var flight := 0.
	for i in 2400:
		# Loose sand no longer holds a heading, so a light hand keeps the line.
		m.step(DT, 1., 0., clampf(m.p.x * .03 + m.v.x * .1, -.3, .3), 0., 0., false)
		sand.settle(DT)
		if m.p.z < 425.:
			starter = m.physics.LaunchCount
			flight = m.best_air
	expect(starter >= 4 and m.p.z > 425., "launch line for model " + str(kind))
	expect(m.crash_count == 0 and flight > .82 and flight < 1.3, "stable neutral touchdown")
	print("  Model %d, %d launches, %.2f s longest flight" % [kind, m.physics.LaunchCount, m.best_air])


func test_balance(kind: int):
	# Level ground, so only the rider and the machine decide how it goes.
	var sand := Hill.new()
	sand.grade = 0.
	sand.reseed(0)
	var m = MachineApi.Create(sand, kind)
	m.spawn(Vector2.ZERO)
	var driver := Reaction.new()
	var nose := 0
	var tail := 0
	var raised := true
	var min_clearance := INF
	var peak_front := 0.
	var peak_rear := 0.
	for i in 500:
		var pitch := 0.
		var gas := 1. if i < 248 else 0.
		if i >= 60 and i < 190:
			pitch = -1.
			gas = driver.trigger(driver.tilt(m), .5, .75, 2.5)
		if i >= 248 and i < 404:
			pitch = 1.
		var brake := 0.
		if i == 248:
			driver = Reaction.new()
		if i >= 248 and i < 410:
			brake = driver.trigger(driver.tilt(m, -1.), .42, .7, 2.)
		m.step(DT, gas, brake, 0., pitch, 0., false)
		sand.settle(DT)
		if m.stunt == "":
			continue
		var wheelie = m.stunt == "Wheelie"
		if wheelie:
			nose += 1
		else:
			tail += 1
		# A supported stunt must physically unload one axle. A flight
		# with both axles off the ground does not count.
		var loaded := false
		for wheel in m.wheels:
			if wheel.front == wheelie:
				raised = raised and not wheel.contact and wheel.force == 0.
				var axle: Vector3 = wheel.anchor + Vector3.UP * wheel.compression
				if kind == spec.MachineMx and wheel.front:
					axle.z -= .19 * wheel.compression
				var center = m.p + m.basis * axle
				var gap: float = (
					(center.y - sand.height(center.x, center.z)) * sand.normal(center.x, center.z).y
				)
				gap -= wheel.radius
				min_clearance = minf(min_clearance, gap)
				if wheelie:
					peak_front = maxf(peak_front, gap)
				else:
					peak_rear = maxf(peak_rear, gap)
			elif wheel.force > 0.:
				loaded = true
		raised = raised and m.grounded and loaded
	if kind == spec.MachineRail:
		expect(nose == 0 and tail == 0, "long wheelbase stays planted")
	else:
		expect(nose > 60 and (tail > 40 or kind == spec.MachineUtility), "sustained wheelie and stoppie " + str(kind))
		expect(raised, "stunt labels match suspension load " + str(kind))
		expect(min_clearance > .015 and peak_front > .28 and (peak_rear > .14 or tail == 0), "axle clearances")
	expect(m.crash_count == 0 and m.stunt == "" and m.grounded, "both axles returned")
	print("  Wheelie %.2f s, stoppie %.2f s" % [nose * DT, tail * DT])


# Engine torque and the rider's weight lift the front. Somebody with ordinary
# reactions holds it there with a trigger, with the throttle key or with the
# lean key. Holding everything loops the bike over backwards. On a quad the
# rider eases the gas before that.
func test_wheelie(kind: int):
	var ground := Hill.new()
	ground.grade = 0.
	ground.loose = .3
	var held := PackedFloat64Array()
	for way in 4:
		ground.reseed(0)
		var m = MachineApi.Create(ground, kind)
		m.spawn(Vector2.ZERO)
		while m.v.z < 6.:
			m.step(DT, .6, 0., 0., 0., 0., false)
			ground.settle(DT)
		var driver := Reaction.new()
		var up := 0
		for i in 720:
			var tilt := driver.tilt(m)
			var gas := 1.
			var lean := -1.
			if way == 0:
				gas = driver.trigger(tilt, .5, .75, 2.5)
			elif way == 1:
				gas = driver.key(tilt, .5)
			elif way == 2:
				lean = -driver.key(tilt, .5)
			m.step(DT, gas, 0., 0., lean, 0., false)
			ground.settle(DT)
			up += int(m.stunt == "Wheelie")
			if m.crash_count:
				break
		held.append(up * DT)
		if way < 3 or m.quad:
			expect(up > 420 and m.crash_count == 0, "wheelie held by hand %d %d" % [kind, way])
		else:
			expect(m.crash_count == 1, "full throttle loops over " + str(kind))
	print(
		"  Wheelie in 6 s, trigger %.1f s, throttle key %.1f s, lean key %.1f s"
		% [held[0], held[1], held[2]]
	)


# Brake force and the rider's weight lift the tail. A pad or a keyboard can hold
# it there, and braking alone keeps it down. Nobody goes over the front with all
# of both. The tail of the heavy ATV stays too low for a stoppie.
func test_stoppie(kind: int):
	var ground := Hill.new()
	ground.grade = 0.
	ground.loose = .3
	var held := PackedFloat64Array()
	for way in 4:
		ground.reseed(0)
		var m = MachineApi.Create(ground, kind)
		m.spawn(Vector2.ZERO)
		while m.v.z < 13.:
			m.step(DT, 1., 0., 0., 0., 0., false)
			ground.settle(DT)
		var driver := Reaction.new()
		var up := 0
		var peak := 0.
		for i in 360:
			var tilt := driver.tilt(m, -1.)
			var brake := 1.
			if way == 0:
				brake = driver.trigger(tilt, .42, .7, 2.)
			elif way == 1:
				brake = driver.key(tilt, .45)
			var moving: bool = m.v.z > .8
			m.step(DT, 0., brake if moving else 0., 0., 1. if way != 2 and moving else 0., 0., false)
			ground.settle(DT)
			peak = maxf(peak, asin(clampf(-m.basis.z.y, -1., 1.)))
			up += int(m.stunt == "Stoppie")
			if m.crash_count:
				break
		held.append(up * DT)
		expect(m.crash_count == 0 and peak < .5, "stays on its wheel under the brake %d %d" % [kind, way])
		if way == 2:
			expect(up == 0 and peak < .2, "braking alone keeps the tail down " + str(kind))
		elif kind != spec.MachineUtility:
			expect(up > 54, "stoppie held by hand %d %d" % [kind, way])
	print("  Stoppie from 13 m/s, pad %.2f s, keys %.2f s" % [held[0], held[1]])


func test_crash(kind: int):
	var s := Dunes.new()
	s.Tall = 2.1
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO)
	# Only a throw with the rear brake held turns a machine right over in the air.
	for i in 860:
		m.step(DT, 1., 0., 0., 1. if i > 485 else 0., 0., i > 485 and m.physics.Flying)
		s.settle(DT)
		if m.disabled > 0.:
			break
	expect(m.crash_count == 1 and m.physics.CrashVelocity.length() > 12., "crash captures momentum")
	expect(m.disabled == spec.MachineCrashTime and m.stunt == "", "single release tick")
	var start = m.p
	var incoming = m.physics.CrashVelocity
	var moved = s.shifted
	var peak := 0.
	var scrub := false
	for i in 300:
		m.step(DT, 1., 1., 1., 1., 1., true)
		s.settle(DT)
		peak = maxf(peak, m.p.y - s.height(m.p.x, m.p.z))
		scrub = scrub or m.physics.Scrub.length() > 1.5
	# It cartwheels at 25 m/s. Standing on its tail puts the middle of the
	# machine 1.2 m up, and a corner that digs in vaults it further.
	expect(peak < 2.2, "soft sand absorbs the landing")
	expect(scrub and s.shifted > moved, "tumbling chassis marks the sand")
	expect(m.disabled > 0. and m.p.distance_to(start) > 1., "loose chassis carries momentum")
	expect(m.v.length() < incoming.length() and m.physics.CrashVelocity == incoming, "skid dissipation")
	expect(m.p.y > s.height(m.p.x, m.p.z), "chassis stays above sand")
	for i in 480:
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(m.disabled > 0. and m.can_rise, "stays down until the rider wants up")
	m.get_up()
	m.step(DT, 0., 0., 0., 0., 0., false)
	expect(m.disabled == 0. and m.parked and m.basis.y.y > .78, "gets up when asked")
	expect(m.crash_count == 1 and m.physics.CrashVelocity == Vector3.ZERO, "reset clears ejection state")


# An early press waits for the throw to end. Nobody has to press at all.
func test_rise(kind: int):
	var s := Sand.new()
	for pressed in [true, false]:
		s.reseed(0)
		var m = MachineApi.Create(s, kind)
		m.spawn(Vector2.ZERO)
		m.v = Vector3(0., 0., 12.)
		m.physics.Crash(m.v, Vector3.ZERO)
		var down := 0
		while m.disabled > 0. and down < 2400:
			if pressed and down == 12:
				m.get_up()
			m.step(DT, 0., 0., 0., 0., 0., false)
			s.settle(DT)
			down += 1
		var want: float = spec.MachineThrowTime if pressed else spec.MachineCrashTime
		expect(absf(down * DT - want) < .03, "down for %.1f s, model %d" % [want, kind])
		m.get_up()
		m.physics.Crash(Vector3.ZERO, Vector3.ZERO)
		for i in 240:
			m.step(DT, 0., 0., 0., 0., 0., false)
		expect(m.disabled > 0., "an old press does not count for the next fall")


func test_options(kind: int):
	var terrain := Dunes.new()
	var stock = MachineApi.Create(terrain, kind)
	var trail = MachineApi.Create(terrain, kind, [2, 2, 1, 1])
	var sprint = MachineApi.Create(terrain, kind, [1, 1, 2, 2])
	expect(trail.sag > stock.sag and sprint.stiffness > stock.stiffness, "spring options")
	expect(trail.physics.Gearing < stock.physics.Gearing and sprint.physics.Gearing > stock.physics.Gearing, "final drive options")
	expect(trail.pull < stock.pull and sprint.pull > stock.pull, "power map options")
	var shifted: Array[float] = []
	for vehicle in [trail, stock, sprint]:
		terrain.reseed(0)
		vehicle.spawn(Vector2.ZERO)
		for i in 255:
			vehicle.step(DT, 1., 0., 0., 0., 0., false)
			terrain.settle(DT)
		shifted.append(terrain.shifted)
	expect(sprint.p.z > stock.p.z and stock.p.z > trail.p.z, "builds alter acceleration")
	expect(shifted.max() - shifted.min() > .01, "different cuts in the sand")


func test_collision():
	var s := Dunes.new()
	var a = MachineApi.Create(s, spec.MachineMx)
	var b = MachineApi.Create(s, spec.MachineRail)
	a.spawn(Vector2.ZERO)
	b.spawn(Vector2(0., 2.55), PI)
	a.v.z = 19.
	b.v.z = -18.
	a.collide(b)
	expect(a.crash_count == 1 and a.physics.CrashVelocity.z == 19., "impact before impulse")
	a.collide(b)
	expect(a.crash_count == 1, "one handoff per crash")
	a.recover()
	expect(a.disabled == 0. and a.spin == Vector3.ZERO, "early manual recovery")
