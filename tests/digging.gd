extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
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
	for side in [-1., 1.]:
		pivot(s, spec.MachineMx, side)
	pivot(s, spec.MachineUtility, 1.)
	pivot(s, spec.MachineTruck, -1.)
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
	for i in 2880:
		m.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		if i == 959:
			first = m.rut_depth
			expect(
				first > .46 and s.shifted > .16,
				"eight seconds moves the bed beyond a shallow groove"
			)
		if i == 1919:
			expect(m.rut_depth > first + .06 and m.rut_depth > .6, "tread continues scooping as the walls collapse, %.3f after %.3f m" % [m.rut_depth, first])
	var digging := bed(s)
	var at: Vector3 = m.wheels.back().hit
	expect(m.digging and m.bogged and m.crash_count == 0, "deeply buried rear axle keeps turning")
	expect(
		m.rut_depth > first + .18 and absf(s.offset(at.x, at.z) + m.rut_depth) < .055,
		"meter tracks the real depression under the tire"
	)
	expect(Vector2(m.p.x, m.p.z).length() < .04, "straight burnout holds position")
	expect(absf(digging.z) < .00001 and s.tossed > 0., "mass accounted for during digging")
	for i in 840:
		s.settle(DT)
	var settled := bed(s)
	print(
		(
			"  MX depth at 8 and 24 seconds %.1f, %.1f in. Settled %.1f in, volume error %.7f m3"
			% [first * 39.37, m.rut_depth * 39.37, settled.x * 39.37, settled.z]
		)
	)
	expect(
		settled.x > .4 and settled.x < digging.x and settled.y > .14,
		"walls slump into a persistent pit with raised banks"
	)
	expect(absf(settled.z) < .00001 and s.in_flight.is_empty(), "all the excavated sand lands")
	m.recover()
	expect(not m.bogged and not m.digging and m.pivot == 0., "recover clears the buried state")


func pivot(s: Sand, kind: int, side: float):
	s.reseed(0)
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO)
	var label := "model %d direction %.0f " % [kind, side]
	var nose: Vector3 = m.p + m.basis.z * m.wheels.front().anchor.z
	var rear: Vector3 = m.p + m.basis.z * m.wheels.back().anchor.z
	var sweep := PackedVector3Array()
	var hold := 480 if kind == spec.MachineMx else 105
	for i in hold + 192:
		m.step(DT, 1., 1., side if i >= hold else 0., 0., 0., false)
		s.settle(DT)
		if i >= hold + 42 and i % 24 == 0:
			sweep.append(m.wheels.back().hit)
	var arc := -atan2(m.basis.z.x, m.basis.z.z) * side
	var front: Vector3 = m.p + m.basis.z * m.wheels.front().anchor.z - nose
	var back: Vector3 = m.p + m.basis.z * m.wheels.back().anchor.z - rear
	print(
		"  ",
		label,
		"swing %.1f deg, rear travel %.2f m" % [rad_to_deg(arc), back.slide(Vector3.UP).length()]
	)
	expect(m.digging and arc > .54 and arc < 2.3, label + "steers with throttle and front brake")
	expect(
		front.slide(Vector3.UP).length() < .25 and back.slide(Vector3.UP).length() > 1.3,
		label + "rear swings about front axle"
	)
	var cuts := 0
	for point in sweep:
		if s.offset(point.x, point.z) < -.025:
			cuts += 1
	expect(cuts >= 4, label + "rear tire excavates a curved trench")
	var start = m.p
	for i in 348:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
	expect(
		m.crash_count == 0 and m.p.distance_to(start) > 7.,
		label + "drives out in the new direction"
	)
	expect(not m.digging and m.pivot == 0. and m.powerslide == 0., label + "releases on exit")
