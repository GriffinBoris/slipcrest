extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Hill = preload("res://tests/fixtures/HillDriveHill.cs")
const Rocking = preload("res://tests/fixtures/rocking.gd")
const DT := 1. / 120.
var checks := 0
var failures := 0


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	var s := Dunes.new()
	deep_cut(s)
	for kind in 6:
		donut(kind, -1. if kind % 2 else 1.)
		way_out(s, kind)
	print("Digging: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# Count both the height field and the fraction still in flight.
func bed(s: Sand) -> Vector3:
	var total = s.tossed
	var low := 0.
	var high := 0.
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			total += h
			low = minf(low, h)
			high = maxf(high, h)
	return Vector3(-low, high, total * spec.SandPitch * spec.SandPitch)


func deep_cut(s: Sand):
	s.reseed(0)
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	var first := 0.
	var held: Vector3
	# The meter reads while the tire touches, and a tire this deep hops.
	var depth := 0.
	var error := 0.
	for i in 2880:
		m.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		var tire = m.wheels.back()
		if tire.contact:
			depth = m.rut_depth
			error = absf(s.offset(tire.hit.x, tire.hit.z) + depth)
		if i == 0:
			held = m.wheels[0].hit
		if i == 959:
			first = depth
			expect(
				first > .46 and s.shifted > .16,
				"eight seconds moves the bed beyond a shallow groove"
			)
		if i == 1919:
			expect(depth > first + .10, "tread continues scooping as the walls collapse")
	var digging := bed(s)
	expect(m.digging and m.bogged and m.crash_count == 0, "deeply buried rear axle keeps turning")
	expect(
		depth > first + .18 and error < .055,
		"meter tracks the real depression under the tire"
	)
	# The body tips back as the axle goes down. The braked tire stays put.
	var slipped: Vector3 = (m.wheels[0].hit - held).slide(Vector3.UP)
	expect(slipped.length() < .06, "straight burnout holds position")
	expect(absf(digging.z) < .00001 and s.tossed > 0., "mass accounted for during digging")
	for i in 840:
		s.settle(DT)
	var settled := bed(s)
	print(
		(
			"  MX depth at 8 and 24 seconds %.1f, %.1f in. Settled %.1f in, volume error %.7f m3"
			% [first * 39.37, depth * 39.37, settled.x * 39.37, settled.z]
		)
	)
	expect(
		settled.x > .4 and settled.x < digging.x and settled.y > .14,
		"walls slump into a persistent pit with raised banks"
	)
	expect(absf(settled.z) < .00001 and s.in_flight.is_empty(), "all the excavated sand lands")
	m.recover()
	expect(not m.bogged and not m.digging and m.bog_level == 0., "recover clears the buried state")


# Gas, front brake and full steer held for ten seconds. The tail swings round a
# nose that nothing pins, so it wanders in a small circle, and the tail cuts a
# ring round that.
func donut(kind: int, side: float):
	var label := "model %d donut " % kind
	var ridden: bool = kind in [spec.MachineMx, spec.MachineUtility, spec.MachineTwin]
	var room := 3. if ridden else 5.
	var pace := 5. if ridden else 6.5
	var tight := 0.
	var s := Hill.new()
	for ground in [[.82, 0.], [.3, 0.], [.82, .15]]:
		s.loose = ground[0]
		s.grade = ground[1]
		var ride := spin(s, kind, side, 1., 1200)
		print("  %son %s: nose within %.1f m, first turn %.1f s, then %.1f s, up to %.1f m/s" % [
			label, ground, ride.radius, ride.first, TAU / ride.rate, ride.late
		])
		expect(ride.radius < room, label + "swings round its nose")
		expect(ride.first < 6.5, label + "comes round from standstill")
		expect(ride.rate > TAU / 5.5 and ride.rate < TAU / 2.3, label + "keeps turning")
		expect(ride.late < pace, label + "does not run away")
		if ground[0] > .5:
			expect(ride.ring >= 11, label + "leaves a ring in the sand")
		else:
			tight = ride.radius
		var m = ride.machine
		var start: Vector3 = m.p
		var ahead: Vector3 = m.basis.z
		for i in 360:
			m.step(DT, 1., 0., 0., 0., 0., false)
			s.settle(DT)
		var gone: Vector3 = (m.p - start).slide(Vector3.UP)
		expect(m.crash_count == 0 and gone.length() > 7., label + "drives out")
		expect(gone.normalized().dot(ahead) > .7, label + "leaves the way it points")
		expect(not m.digging and m.powerslide == 0., label + "releases on exit")
	s.loose = .3
	s.grade = 0.
	var wide: float = spin(s, kind, side, .15, 720).radius
	print("  %sopens from %.1f m to %.1f m with less brake" % [label, tight, wide])
	expect(wide > tight * 1.3, label + "opens out with less brake")


func spin(s: Hill, kind: int, side: float, brake: float, ticks: int) -> Dictionary:
	s.reseed(0)
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO)
	var arc := 0.
	var last := 0.
	var ride := {machine = m, first = INF, late = 0., rate = 0., radius = 0., ring = 0}
	var nose := PackedVector2Array()
	var cuts := {}
	for i in ticks:
		m.step(DT, 1., brake, side, 0., 0., false)
		s.settle(DT)
		var yaw := atan2(m.basis.z.x, m.basis.z.z)
		var turned := -wrapf(yaw - last, -PI, PI) * side
		last = yaw
		arc += turned
		if arc >= TAU:
			ride.first = minf(ride.first, i * DT)
		if i >= ticks * .6:
			ride.late = maxf(ride.late, m.v.length())
			ride.rate += turned / (ticks * .4 * DT)
		var front: Vector3 = m.p + m.basis.z * m.wheels[0].anchor.z
		if i % 6 == 0:
			nose.append(Vector2(front.x, front.z))
	# The middle of the smallest circle round the whole path, by stepping
	# towards the farthest point ever more carefully.
	var centre := nose[0]
	for step in 100:
		var far := centre
		for at in nose:
			if centre.distance_squared_to(at) > centre.distance_squared_to(far):
				far = at
		centre = centre.lerp(far, .5 * pow(.94, step))
	for at in nose:
		ride.radius = maxf(ride.radius, centre.distance_to(at))
	# A trench somewhere behind the nose in each of twelve directions.
	for step in 720:
		var way := Vector2.from_angle(step * TAU / 720.)
		for reach in range(4, 48):
			var at := centre + way * reach * .15
			if s.offset(at.x, at.y) < -.06:
				cuts[step / 60] = true
	ride.ring = cuts.size()
	return ride


# Ten seconds of spinning is deep enough to hold the heavy machines at full
# throttle. A driver who rocks still gets out, on a pad and on a keyboard.
func way_out(s: Sand, kind: int):
	var label := "model %d " % kind
	var times := PackedFloat64Array()
	for way in 3:
		s.reseed(0)
		var m = MachineApi.Create(s, kind)
		m.spawn(Vector2.ZERO)
		for i in 1200:
			m.step(DT, 1., 1., 0., 0., 0., false)
			s.settle(DT)
		var from := Vector2(m.p.x, m.p.z)
		var driver := Rocking.new()
		var ticks := 0
		while ticks < 960 and from.distance_to(Vector2(m.p.x, m.p.z)) < 2.5:
			var input := Vector2(1., 0.) if way == 0 else driver.input(m, DT, way == 2)
			m.step(DT, input.x, input.y, 0., 0., 0., false)
			s.settle(DT)
			ticks += 1
		times.append(ticks * DT)
		if way == 0:
			if kind >= spec.MachineRail:
				expect(ticks == 960, label + "full throttle only digs on")
		else:
			expect(ticks < 960 and m.crash_count == 0, label + "rocks out of its own hole")
	print("  %sout at full throttle %.1f s, rocking %.1f s, tapping keys %.1f s" % [
		label, times[0], times[1], times[2]
	])
