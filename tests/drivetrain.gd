extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


# Controlled level test bed. Keep production deformation and compaction.
const Patch = preload("res://tests/fixtures/DrivetrainPatch.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var s := Patch.new()
	for kind in 6:
		test_rotor(s, kind)
		test_flight(s, kind)
		test_pressure(s, kind)
		test_rescue(s, kind)
	test_bog()
	print("Drivetrain: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func test_rotor(s: Sand, kind: int):
	s.reseed(0)
	var m = MachineApi.Create(s, kind, [0, 0, 0, 0])
	var heavy = MachineApi.Create(s, kind)
	heavy.physics.EngineInertia *= 3.
	for vehicle in [m, heavy]:
		vehicle.spawn(Vector2.ZERO)
		vehicle.p.y += 40.
		vehicle.step(DT, 1., 0., 0., 0., 0., false)
	expect(m.pressure == 0 and m.physics.ContactArea == 1., "legacy setup defaults")
	expect(m.physics.Clutch > 0. and m.physics.Clutch < .5 and m.shaft_torque > 0., "progressive take-up")
	for tick in 18:
		for vehicle in [m, heavy]:
			vehicle.step(DT, 1., 0., 0., 0., 0., false)
	expect(m.rpm > heavy.rpm + 100., "larger flywheel gains speed more slowly")
	for tick in 72:
		m.step(DT, 1., 0., 0., 0., 0., false)
	expect(m.physics.Clutch > .95 and m.shaft_torque > 0., "drive through clutch")
	var before = m.physics.Omega
	for tick in 60:
		m.step(DT, 0., 0., 0., 0., 0., false)
	expect(m.physics.Omega < before and m.physics.Omega >= spec.MachineIdle and m.shaft_torque < 0., "closed throttle decay holds the wheels back")
	s.reseed(0)
	m.spawn(Vector2.ZERO)
	for tick in 60:
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(m.physics.Clutch == 0. and m.shaft_torque == 0., "clutch disengages at idle")


func test_flight(s: Sand, kind: int):
	var pitch: Array[float] = []
	var z: Array[float] = []
	for mode in 3:
		var m = MachineApi.Create(s, kind)
		m.spawn(Vector2.ZERO)
		m.p.y += 28.
		m.v.z = 18.
		m.gear = 4
		m.grounded = false
		m.physics.Omega = 700.
		m.rpm = m.physics.Omega * spec.MachineRpmPerRad
		for w in m.wheels:
			w.speed = 35.
		for tick in 20:
			m.step(DT, float(mode == 1), float(mode == 2), 0., 0., 0., false)
		pitch.append(m.basis.z.y)
		z.append(m.p.z)
		if mode == 2:
			for tick in 32:
				m.step(DT, 0., 1., 0., 0., 0., false)
			expect(m.wheels.front().speed == 0., "the brake stops a wheel in the air")
	expect(pitch.max() - pitch.min() < .0001, "wheels do not turn a machine in the air")
	expect(z.max() - z.min() < .0001, "no forward boost in ballistic mode")


func test_pressure(s: Sand, kind: int):
	var depths: Array[float] = []
	var left: Array[float] = []
	for inflation in [1, 0, 2]:
		s.reseed(0)
		var m = MachineApi.Create(s, kind, [0, 0, 0, 0, inflation])
		m.spawn(Vector2.ZERO)
		m.v.z = 10.
		for w in m.wheels:
			w.speed = m.v.z / w.radius
		var sink := 0.
		for tick in 144:
			m.step(DT, 0., 0., 0., 0., 0., false)
			s.settle(DT)
			# The first third of a second is the drop onto the tires.
			if tick >= 36:
				sink += m.wheels.front().sink
		depths.append(sink / 108.)
		left.append(m.v.z)
	print("  Model ", kind, " sink (low, stock, high) ", depths)
	expect(depths[0] < depths[1] and depths[1] < depths[2], "low pressure floats")
	expect(left[0] > left[1] and left[1] > left[2], "less energy lost to ploughing")


func test_rescue(s: Sand, kind: int):
	s.reseed(0)
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO, .41)
	s.add(Vector2i(118, -90), -.03)
	m.bury_for_rescue()
	var net := .03
	for patch in s.tiles.values():
		for h in patch.get_data().to_float32_array():
			net += h
	expect(absf(net * spec.SandPitch * spec.SandPitch) < .00001, "rescue pit redistributes volume")
	expect(is_equal_approx(s.pixel(118, -90), -.03), "unrelated sand remains")
	var start = m.p
	for tick in 120:
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(m.bogged and m.p.distance_to(start) < .32, "axle rests in the pit")
	# Apply tension as force, as the tow strap does. It cannot set a position
	# or instantly reset the buried wheel.
	var direction := Basis(Vector3.UP, .41).z
	for tick in 240:
		m.v += direction * (DT * .54 * spec.MachineG)
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
		if tick == 0:
			expect(m.bogged and m.p.distance_to(start) < .35, "no instant extraction")
	expect(not m.bogged and (m.p - start).dot(direction) > 2., "tow draws chassis free")
	m.recover()
	expect(m.physics.BogLevel == 0. and m.physics.Clutch == 0., "recovery reset")


func test_bog():
	var s := Dunes.new()
	var m = MachineApi.Create(s, spec.MachineTwin)
	m.spawn(Vector2.ZERO)
	for tick in 2280:
		m.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		if tick == 959:
			expect(not m.bogged and m.physics.BogLevel < .65, "short burn remains recoverable")
	print("  A quad digs for nineteen seconds: %.2f m deep, stuck by %.2f, %.2f m off" % [m.physics.RutDepth, m.physics.BogLevel, absf(m.p.z)])
	expect(m.physics.BogLevel > .2 and m.physics.RutDepth > .32 and absf(m.p.z) < .5, "long stationary shear buries axle")
	m.bury_for_rescue()
	expect(m.bogged, "sits in a pit")
	for tick in 260:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(not m.bogged and m.p.z > 2., "climbs out on full throttle")
	m.bury_for_rescue()
	m.recover()
	expect(not m.bogged and m.physics.BogLevel == 0., "manual rescue available")
