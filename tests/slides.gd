extends SceneTree
# How the machines ride loose sand, in numbers. Flat ground and the production
# solver, so neither a slope nor a script can hide what the tires do.

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/HillDriveHill.cs")
const DT := 1. / 120.
const LOOSE := .82
const FIRM := .09
# Lowest and highest mean drift angle in degrees at full lock and full power.
const DRIFT := [[18., 32.], [17., 32.], [21., 36.], [17., 33.], [21., 36.], [22., 37.]]
var bed := Bed.new()
var failures := 0
var checks := 0


func expect(ok: bool, kind: int, label: String):
	checks += 1
	if not ok:
		printerr("FAIL model %d %s" % [kind, label])
		failures += 1


func _initialize():
	bed.grade = 0.
	for kind in 6:
		planted(kind)
		drift(kind)
		countersteer(kind)
		grip(kind)
		leave_rut(kind)
	print("Slides: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func machine(kind: int, speed: float, loose := LOOSE, fresh := true, at := Vector2.ZERO):
	bed.loose = loose
	if fresh:
		bed.reseed(0)
	var m = MachineApi.Create(bed, kind)
	m.spawn(at)
	m.v = m.basis.z * speed
	m.gear = clampi(1 + int(speed / 9.), 1, 5)
	for w in m.wheels:
		w.speed = speed / w.radius
	return m


func step(m, gas: float, stick := 0., lever := false):
	m.step(DT, gas, 0., stick, 0., 0., lever)
	bed.settle(DT)


# Positive when the tail hangs out of a right-hand bend.
func slip(m) -> float:
	return rad_to_deg(m.slip_angle)


func hold(m, speed: float) -> float:
	return clampf(.35 + (speed - m.v.length()) * .35, 0., 1.)


# A machine must not skip across flat sand on the walls of its own cut. In a
# full lock slide the inside wheels go light, so there a few more may lift.
func planted(kind: int):
	for stick in [0., 1.]:
		var m = machine(kind, 33.)
		var light := 0
		for i in 300:
			step(m, 1., stick if i > 30 else 0.)
			if i < 60:
				continue
			for w in m.wheels:
				light += int(w.force <= 0.)
		var share: float = light / (240. * m.wheels.size())
		expect(share < .10 + .15 * stick, kind, "keeps its wheels loaded at 74 mph, stick %.0f (%.0f%% light)" % [stick, share * 100.])


func drift(kind: int):
	var mean := [0., 0.]
	for lever in 2:
		var m = machine(kind, 18.)
		var low := INF
		var high := 0.
		for i in 330:
			step(m, 1., 1. if i > 24 else 0., lever == 1 and i > 24)
			if i >= 150:
				mean[lever] += slip(m) / 180.
				low = minf(low, slip(m))
				high = maxf(high, slip(m))
		expect(low > 10. and high < 46., kind, "holds the slide, %.0f to %.0f degrees" % [low, high])
		expect(m.crash_count == 0 and m.v.length() > 9.5, kind, "drives through the slide at %.0f m/s" % m.v.length())
		if lever == 1:
			continue
		# A shut throttle tucks the nose back in while the bars stay turned. The
		# tires do it, so it takes them the best part of a second.
		var before: float = mean[0]
		for i in 108:
			step(m, 0., 1.)
		expect(slip(m) < before * .8, kind, "lifting narrows the slide, %.0f to %.0f" % [before, slip(m)])
	print("  Model %d drifts at %.0f degrees on power, %.0f with the rear brake" % [kind, mean[0], mean[1]])
	expect(mean[0] > DRIFT[kind][0] and mean[0] < DRIFT[kind][1], kind, "drift angle on power")
	expect(mean[1] > mean[0] + 2., kind, "the rear brake opens the slide")


func countersteer(kind: int):
	var m = machine(kind, 14.)
	var yaw := 0.
	for i in 174:
		step(m, 1., 1. if i > 24 else 0.)
		if i == 54:
			yaw = absf(m.spin.y)
	expect(yaw > .75, kind, "answers the bars in deep sand within a quarter second, %.2f rad/s" % yaw)
	var crossed := 0
	for i in 108:
		step(m, 1., -1.)
		if slip(m) > 0.:
			crossed = i + 1
	print("  Model %d turns in at %.2f rad/s, swaps the slide in %.2f s" % [kind, yaw, crossed * DT])
	expect(crossed * DT < .75 and slip(m) < -10., kind, "swaps the slide from one side to the other")


# Salt crust and packed trail stay clearly grippier than dune sand.
func grip(kind: int):
	var pull := [0., 0.]
	var angle := [0., 0.]
	for ground in 2:
		var m = machine(kind, 15., [LOOSE, FIRM][ground])
		var course := 0.
		for i in 150:
			var last := atan2(m.v.x, m.v.z)
			step(m, hold(m, 15.), .75 if i > 30 else 0.)
			if i >= 80:
				course += absf(wrapf(atan2(m.v.x, m.v.z) - last, -PI, PI)) / DT * m.v.length() / 70.
				angle[ground] = slip(m)
		pull[ground] = course
	print("  Model %d corners at %.1f m/s² on sand, %.1f on a firm bed" % [kind, pull[0], pull[1]])
	expect(pull[1] > pull[0] * 1.2, kind, "firm ground grips harder")
	expect(pull[0] > 5.5, kind, "loose sand still turns the machine")


# Half a turn of the bars climbs out of a track four passes deep about as
# quickly as it leaves untouched sand.
func leave_rut(kind: int):
	var taken := [0., 0.]
	for worn in 2:
		bed.reseed(0)
		if worn:
			for lap in 4:
				var a = machine(kind, 6., LOOSE, false, Vector2(0., -12.))
				while a.p.z < 26.:
					step(a, hold(a, 6.), clampf(a.p.x * .4 + a.v.x * .6, -1., 1.))
		var m = machine(kind, 8., LOOSE, worn == 0, Vector2(0., -8.))
		for i in 60:
			step(m, hold(m, 8.))
		var start: float = m.p.x
		var ticks := 0
		while absf(m.p.x - start) < .6 and ticks < 240:
			step(m, hold(m, 8.), .5)
			ticks += 1
		taken[worn] = ticks * DT
	print("  Model %d leaves its track in %.2f s, fresh sand %.2f s" % [kind, taken[1], taken[0]])
	expect(taken[1] < .75 and taken[1] < taken[0] + .08, kind, "steers out of its own rut")
