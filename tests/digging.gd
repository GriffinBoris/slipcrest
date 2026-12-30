extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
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
		swing(s, kind, -1. if kind % 2 else 1.)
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


# Spinning with the front brake on and the bars over drives the tail round the
# nose. Nothing pins the nose, so it walks a little.
func swing(s: Sand, kind: int, side: float):
	s.reseed(0)
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO)
	var label := "model %d swing " % kind
	var arc := 0.
	var last := 0.
	var cuts := 0
	var ticks := 0
	while ticks < 360 and arc < PI / 2.:
		m.step(DT, 1., 1., side, 0., 0., false)
		s.settle(DT)
		var yaw := atan2(m.basis.z.x, m.basis.z.z)
		arc -= wrapf(yaw - last, -PI, PI) * side
		last = yaw
		ticks += 1
		var at: Vector3 = m.wheels.back().hit
		if ticks % 24 == 0 and s.offset(at.x, at.z) < -.025:
			cuts += 1
	var walked := Vector2(m.p.x, m.p.z).length()
	print("  %squarter turn in %.1f s, moved %.2f m" % [label, ticks * DT, walked])
	expect(arc >= PI / 2., label + "steers with throttle and front brake")
	expect(walked < 4. * m.wheelbase, label + "stays within four of its own lengths")
	expect(cuts >= 4, label + "rear tire excavates a curved trench")
	var start = m.p
	for i in 348:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(
		m.crash_count == 0 and m.p.distance_to(start) > 7.,
		label + "drives out in the new direction"
	)
	expect(not m.digging and m.powerslide == 0., label + "releases on exit")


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
