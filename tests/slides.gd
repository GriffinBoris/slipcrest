extends SceneTree
# How the machines ride loose sand, in numbers. Flat ground and the production
# solver, so neither a slope nor a script can hide what the tires do.

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/HillDriveHill.cs")
const DT := 1. / 120.
const LOOSE := .82
const FIRM := .09
# Metres that five slides with a shut throttle may take together.
const BITE := [25., 25.5, 25., 25., 26., 28.]
# Least sideways pull in loose sand at 34 mph, in m/s². The heavy ones push wide.
const PULL := [8., 7.5, 5., 8., 4.2, 4.3]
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
		float_slide(kind)
		bite(kind)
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
	return rad_to_deg(m.physics.SlipAngle)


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


# Full lock and full power, with nobody catching it. In sand this deep the tires
# carve, and the rear brake slides the tail. It comes round over a second or two,
# never at once. The bars never take the slide away: the front wheel does not turn
# against the way the player holds it.
func drift(kind: int):
	var mean := [0., 0.]
	var against := 0.
	for lever in 2:
		var m = machine(kind, 18.)
		var fastest := 0.
		var swung := []
		for i in 204:
			step(m, 1., 1. if i > 24 else 0., lever == 1 and i > 24)
			swung.append(slip(m))
			if i > 60:
				fastest = maxf(fastest, (slip(m) - swung[i - 30]) / .25)
				against = maxf(against, rad_to_deg(m.physics.Steer))
			if i >= 84:
				mean[lever] += slip(m) / 120.
		expect(fastest < 75., kind, "the slide builds up in plain sight, %.0f degrees a second" % fastest)
		expect(m.crash_count == 0 and m.v.length() > 11., kind, "drives through the slide at %.0f m/s" % m.v.length())
		if lever == 1:
			continue
		# Hands off and off the gas, and it comes back in line by itself.
		for i in 156:
			step(m, 0.)
		expect(absf(slip(m)) < 6., kind, "straightens when let go, %.0f degrees" % slip(m))
	print("  Model %d drifts at %.0f degrees on power, %.0f with the rear brake" % [kind, mean[0], mean[1]])
	expect(against < 1., kind, "the bars stay where the player holds them, %.1f degrees against" % against)
	expect(mean[0] > 0. and mean[0] < 20., kind, "power alone carves, the tail out by %.0f degrees" % mean[0])
	expect(mean[1] > mean[0] + 7. and mean[1] < 45., kind, "the rear brake opens the slide to %.0f degrees" % mean[1])


# Somebody with three keys and a slow hand floats a long slide on the rear brake:
# into it, hands off, and against it once it goes too far. They see what happened
# .15 s ago.
func float_slide(kind: int):
	var m = machine(kind, 20.)
	var seen := []
	var held := 0
	var turn := 0.
	for i in 660:
		seen.append(slip(m))
		var at: float = seen[maxi(0, i - 18)]
		var ahead: float = at + (at - seen[maxi(0, i - 30)]) * 1.5
		if i > 24:
			turn = 1. if ahead < 28. else 0. if ahead < 42. else -1.
		step(m, 1., turn, i > 60)
		held += int(i > 180 and slip(m) > 12. and slip(m) < 65.)
	print("  Model %d floats a slide for %.1f of 4 s, %.0f m/s" % [kind, held * DT, m.v.length()])
	expect(m.crash_count == 0 and held * DT > 1.6, kind, "a slow hand floats a slide for %.1f of 4 s" % (held * DT))


# Sideways across soft sand with the gas shut. The tires plow in and end it
# within a few metres, at a walk as at speed, at a small angle as at a large one.
func bite(kind: int):
	var total := 0.
	for run in [[6., 15.], [6., 45.], [9., 15.], [9., 45.], [20., 15.]]:
		var m = machine(kind, 0.)
		m.v = m.basis.z.rotated(Vector3.UP, deg_to_rad(run[1])) * run[0]
		for w in m.wheels:
			w.speed = run[0] * cos(deg_to_rad(run[1])) / w.radius
		var from: Vector3 = m.p
		var time := DT
		step(m, 0.)
		while time < 3. and absf(slip(m)) > 5. and m.v.length() > 1.:
			step(m, 0.)
			time += DT
		total += from.distance_to(m.p)
		print("  Model %d sideways at %.0f m/s and %.0f degrees for %.1f m" % [kind, run[0], run[1], from.distance_to(m.p)])
	expect(total < BITE[kind], kind, "plows to a stop, %.1f m over all five slides" % total)


func countersteer(kind: int):
	var m = machine(kind, 14.)
	for i in 54:
		step(m, 1., 1. if i > 24 else 0.)
	var yaw := absf(m.spin.y)
	expect(yaw > .4, kind, "answers the bars in deep sand within a quarter second, %.2f rad/s" % yaw)
	m = machine(kind, 14.)
	for i in 174:
		step(m, 1., 1. if i > 24 else 0., i > 24)
	var wide := slip(m)
	var crossed := 0
	for i in 180:
		step(m, 1., -1., true)
		if slip(m) > 0.:
			crossed = i + 1
	print("  Model %d turns in at %.2f rad/s, swaps a slide of %.0f degrees in %.2f s" % [kind, yaw, wide, crossed * DT])
	expect(wide > 15. and crossed * DT < 1.4 and slip(m) < -10., kind, "swaps the slide from one side to the other")


# Salt crust and packed trail stay clearly grippier than dune sand. The light
# quads corner as hard as they can without tipping on either. What firm ground
# saves them is the slide.
func grip(kind: int):
	var pull := [0., 0.]
	var angle := [0., 0.]
	for ground in 2:
		var m = machine(kind, 15., [LOOSE, FIRM][ground])
		# One gear throughout, or a shift in the corner is measured as grip.
		m.manual = true
		m.gear = 3
		var course := 0.
		for i in 150:
			var last := atan2(m.v.x, m.v.z)
			step(m, hold(m, 15.), .75 if i > 30 else 0.)
			if i >= 80:
				course += absf(wrapf(atan2(m.v.x, m.v.z) - last, -PI, PI)) / DT * m.v.length() / 70.
				angle[ground] += slip(m) / 70.
		pull[ground] = course
	print("  Model %d corners at %.1f m/s² on sand, %.1f on a firm bed, sliding by %.1f and %.1f degrees" % [kind, pull[0], pull[1], angle[0], angle[1]])
	expect(pull[1] > pull[0] * 1.03 or pull[1] > pull[0] and angle[1] < angle[0] - 1., kind, "firm ground grips harder")
	expect(pull[0] > PULL[kind], kind, "loose sand still turns the machine")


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
