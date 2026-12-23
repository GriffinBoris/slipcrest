extends SceneTree
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Sand = preload("res://src/simulation/terrain/sand.gd")
const DT := 1. / 120.
var checks := 0
var failures := 0


# Preserve compaction, excavation and wheel feedback on a uniform grade.
class Hill:
	extends Sand
	var grade := .38
	var loose := .83

	func base(_x: float, z: float) -> float:
		return z * grade

	func sheet(_x: float, _z: float) -> Vector2:
		return Vector2(0., loose)


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	var s := Hill.new()
	for speed in [0., 9., 16., 23.]:
		climb(s, speed)
	s.grade = 0.
	var flat := climb(s, 23.)
	expect(flat > 8., "fast throttle snap on level sand")
	s.grade = .38
	var easy := climb(s, 23., true)
	s.loose = .10
	var firm := climb(s, 23.)
	expect(easy < 5. and firm < 8., "roll-on and compacted ground retain bite")
	s.loose = .83
	for rear_brake in [true, false]:
		s.reseed(0)
		var m := Machine.new(s)
		m.spawn(Vector2.ZERO)
		var peak := 0.
		for i in 90:
			m.step(DT, 1., float(not rear_brake), 0., 0., 0., rear_brake)
			s.settle(DT)
			peak = maxf(peak, maxf(m.climb_load, m.spinup))
		expect(peak == 0., "no surge under either brake")
	print("Hill drive: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func climb(s: Hill, speed: float, gradual := false) -> float:
	s.reseed(0)
	var m := Machine.new(s)
	m.spawn(Vector2.ZERO)
	var line := m.basis.z
	m.v = line * speed
	m.gear = 1 if speed < 1. else (2 if speed < 13. else (3 if speed < 18. else 4))
	for w in m.wheels:
		w.speed = speed / w.radius
	var rear: Machine.Tire = m.wheels.back()
	var peak := 0.
	var settled := 0.
	var pulling := 0
	var kick := 0.
	for tick in 360:
		var prior := m.v.dot(line)
		m.step(DT, minf(1., tick / 240.) if gradual else 1., 0., 0., 0., 0., false)
		s.settle(DT)
		var slip: float = rear.speed * rear.radius - m.v.dot(line)
		if tick < 120 and rear.force > 0.:
			peak = maxf(peak, slip)
			kick = maxf(kick, rear.roost.y)
			if slip > 5. and m.v.dot(line) > prior:
				pulling += 1
		if tick >= 240:
			settled += slip / 120.
	var end := m.v.dot(line)
	var label := "grade %.2f speed %.0f soft %.2f easy %s " % [s.grade, speed, s.loose, gradual]
	print("  ", label, "peak %.1f settled %.1f end %.1f" % [peak, settled, end])
	expect(not m.crash_count and m.p.is_finite(), label + "stable")
	if not gradual and s.loose > .5:
		expect(end > speed + 4., label + "gains speed")
		expect(pulling > 20 and kick > 3., label + "spins and throws sand while pulling")
		if s.grade > .3:
			expect(settled > 6. and settled < 13., label + "sustains controlled shear")
	return peak
