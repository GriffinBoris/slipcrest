extends SceneTree
# Full gas and nothing else, up to the strongest parts in the workshop. The nose goes light
# and may skim over the sand. It does not stand up by itself, and the machine still steers.
const Hill = preload("res://tests/fixtures/HillDriveHill.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin", "Turbo UTV", "Trophy Truck"]
# Tires, motor, power, suspension and pressure, then induction, gears, differential,
# dampers, paddles, wear and the tire pressure of each end.
const BUILDS := {
	"race build, unlimited": [[0, 4, 4, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build, unlimited, paddles": [[1, 4, 4, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build, unlimited, deep paddles, turbo, short gears": [[1, 4, 4, 0, 0], [1, 1, 0, 0, 0, 2, false, 0, 0, 0]],
	"big bore, unlimited, deep paddles, turbo, tall gears": [[1, 3, 4, 0, 0], [1, 2, 0, 0, 0, 2, false, 0, 0, 0]]}
# The cages at speed: the machine, its parts and the rest of its equipment, then what the front
# tires keep of their load at least, how far the nose comes up at most, in degrees, and how
# much wider a bend gets on full gas.
const CAGES := [
	["plush, race build, unlimited, paddles", 2, [1, 4, 4, 1, 0], [], .85, 4., 1.35],
	["as it comes", 2, [0, 0, 0, 0, 0], [], .85, 4., 1.35],
	["as it comes", 4, [0, 0, 0, 0, 0], [], .85, 4., 1.35],
	["paddles", 5, [1, 0, 0, 0, 0], [], .85, 4., 1.35],
	["the strongest parts", 2, [1, 4, 4, 0, 0], [1, 1, 0, 0, 0, 2, false, 0, 0, 0], .5, 7., 1.6],
	["the strongest parts", 4, [1, 4, 4, 0, 0], [1, 1, 0, 0, 0, 2, false, 0, 0, 0], .3, 7., 1.6],
	["the strongest parts", 5, [1, 4, 4, 0, 0], [1, 1, 0, 0, 0, 2, false, 0, 0, 0], .4, 7., 1.6]]
var checks := 0
var failures := 0


func expect(ok: bool, kind: int, message: String):
	checks += 1
	if not ok:
		printerr("FAIL %s %s" % [NAMES[kind], message])
		failures += 1


func _initialize():
	for kind in [0, 1, 2, 3, 5]:
		keeps_down(kind)
		comes_down(kind)
	for kind in [0, 1, 3]:
		lifts(kind)
	for cage in CAGES:
		stays_low(cage)
		steers(cage)
	for cage in CAGES.slice(0, 4):
		turns_in(cage)
	print("Full gas: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# How high the lower front wheel gets in three seconds, for how long none of them carries,
# and how far the path turns. Pitch is the stick, forward above zero.
func run(kind: int, build: String, grade: float, loose: float, speed: float, pitch := 0., stick := 0.) -> Dictionary:
	var bed := Hill.new()
	bed.grade = grade
	bed.loose = loose
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind, BUILDS[build][0])
	m.equip(BUILDS[build][1])
	m.spawn(Vector2.ZERO, 0.)
	m.v = m.basis.z * speed
	m.gear = 5 if speed > 22. else 3 if speed > 9. else 1
	for w in m.wheels: w.speed = speed / w.radius
	m.parked = false
	var ride := {high = 0., up = 0., turned = 0., over = false}
	for i in 360:
		m.step(DT, 1., 0., stick, pitch, 0., false)
		bed.settle(DT)
		var low := INF
		var load := 0.
		for w in m.wheels:
			if not w.front: continue
			var hub: Vector3 = m.p + m.basis * (w.anchor + Vector3.UP * w.compression)
			low = minf(low, hub.y - w.radius - bed.height(hub.x, hub.z))
			load += w.force
		ride.high = maxf(ride.high, low)
		if load < .01 * m.mass * 9.81: ride.up += DT
		if i == 240: ride.turned = absf(rad_to_deg(atan2(m.v.x, m.v.z)))
		if m.basis.y.y < .1 or m.crash_count > 0:
			ride.over = true
			break
	return ride


# The first two builds hold their nose down on sand, from a stand and at speed, on the
# flat and up a dune, and they steer.
func keeps_down(kind: int):
	for build in BUILDS.keys().slice(0, 2):
		for loose in [.82, .4]:
			for grade in [0., .2]:
				var high := 0.
				for speed in [0., 12., 25.]:
					high = maxf(high, run(kind, build, grade, loose, speed).high)
				expect(high < .1, kind, "%s: on %.2f and a slope of %.1f the nose comes up by %.2f m" % [build, loose, grade, high])
			var turn := run(kind, build, 0., loose, 12., 0., 1.)
			expect(turn.turned > 15., kind, "%s: on %.2f it turns %.0f degrees in two seconds" % [build, loose, turn.turned])


# The other two lift it and set it down again. Whoever pushes the stick forward never makes that worse.
func comes_down(kind: int):
	for build in BUILDS.keys().slice(2):
		for loose in [.82, .4]:
			for speed in [0., 12.]:
				var ride := run(kind, build, 0., loose, speed)
				var held := run(kind, build, 0., loose, speed, 1.)
				expect(not ride.over and ride.high < .6, kind, "%s: on %.2f from %.0f m/s the nose comes up by %.2f m" % [build, loose, speed, ride.high])
				expect(not held.over and held.high < ride.high + .1, kind, "%s: on %.2f from %.0f m/s with the stick forward by %.2f m" % [build, loose, speed, held.high])


# Whoever pulls the stick back gets their wheelie, and those who pull all the way go over.
func lifts(kind: int):
	for loose in [.82, .1]:
		var ride := run(kind, "race build, unlimited, paddles", 0., loose, 8., -.7)
		expect(ride.up > .8, kind, "on %.2f with the stick back the front is up for %.1f s" % [loose, ride.up])
		ride = run(kind, "race build, unlimited, paddles", 0., loose, 8., -1.)
		expect(ride.over, kind, "on %.2f with the stick all the way back the nose comes up by %.2f m" % [loose, ride.high])


func cage(what: Array, bed, mph: float):
	var m = MachineApi.Create(bed, what[1], what[2])
	if what[3]: m.equip(what[3])
	m.spawn(Vector2.ZERO, 0.)
	m.parked = false
	going(m, mph)
	return m


func going(m, mph: float):
	var pace := mph * .44704
	m.v = m.basis.z * pace
	m.gear = 6 if pace > 32. else 4 if pace > 14. else 2
	for w in m.wheels: w.speed = pace / w.radius


func flat(grade := 0.):
	var bed := Hill.new()
	bed.grade = grade
	bed.loose = .82
	bed.reseed(0)
	return bed


func bow(m) -> float:
	return m.wheels[0].force + m.wheels[1].force


# From a stand to 90 mph, on the flat and up a slope of a fifth. Every mph above 50 counts alike.
func stays_low(what: Array):
	var still = cage(what, flat(), 0.)
	for i in 200: still.step(DT, 0., 0., 0., 0., 0., false)
	for grade in [0., .2]:
		var m = cage(what, flat(grade), 0.)
		var load := 0.
		var nose := 0.
		var gained := 0.
		var last := 50.
		for i in 2400:
			m.step(DT, 1., 0., 0., 0., 0., false)
			var mph: float = m.v.length() / .44704
			if mph > 90.: break
			if mph <= last: continue
			load += (mph - last) * bow(m) / bow(still)
			nose += (mph - last) * rad_to_deg(asin(m.basis.z.y) - asin(still.basis.z.y) - atan(grade))
			gained += mph - last
			last = mph
		load /= gained
		nose /= gained
		expect(load > what[4] - grade and nose < what[5], what[1], "%s: on a slope of %.1f from 50 to %.0f mph the front carries %.2f of its load and the nose is %.1f degrees up" % [what[0], grade, last, load, nose])


# Two seconds of a full turn on full gas, then the same at the speed that came of it.
func steers(what: Array):
	for mph in [50., 70.]:
		var open := bend(what, mph, true)
		var steady := bend(what, open.y, false)
		expect(open.x < what[6] * steady.x, what[1], "%s: at %.0f mph on full gas it turns on %.0f m, at a steady speed on %.0f m" % [what[0], open.y, open.x, steady.x])


# The radius and the mean speed.
func bend(what: Array, mph: float, open: bool) -> Vector2:
	var m = cage(what, flat(), mph)
	var way := 0.
	var turned := 0.
	var gas := .5
	for i in 360:
		var v: float = m.v.length()
		gas = clampf(gas + .02 * (mph * .44704 - v), 0., 1.)
		var before := atan2(m.v.x, m.v.z)
		m.step(DT, 1. if open else gas, 0., 1., 0., 0., false)
		if i < 120: continue
		way += v * DT
		turned += wrapf(before - atan2(m.v.x, m.v.z), -PI, PI)
	return Vector2(way / maxf(.001, turned), way / 2. / .44704)


# The stick thrown over for a second at 90 mph down the real beach, with the gas wide open. It
# turns in, and the tail comes round no further than a thumb can catch.
func turns_in(what: Array):
	var island = load("res://tests/IslandFixture.cs")
	var most := 0.
	var mean := 0.
	var turned := 0.
	const PLACES := 9
	for j in PLACES:
		# A stretch without driftwood and rocks, south of the whale.
		var at: Vector2 = island.Strand(1150. + 32. * j, 30.)
		var ahead: Vector2 = island.Strand(1170. + 32. * j, 30.) - at
		var m = cage(what, Sand.new(), 0.)
		m.spawn(at, atan2(ahead.x, ahead.y))
		m.parked = false
		going(m, 90.)
		var slide := 0.
		var course := 0.
		for i in 420:
			if i == 60: course = atan2(m.v.x, m.v.z)
			if i == 180: turned += absf(rad_to_deg(wrapf(atan2(m.v.x, m.v.z) - course, -PI, PI))) / PLACES
			m.step(DT, 1., 0., (1. if j % 2 else -1.) if i >= 60 and i < 180 else 0., 0., 0., false)
			slide = maxf(slide, 180. if m.basis.y.y < .3 else absf(rad_to_deg(m.physics.SlipAngle)))
		most = maxf(most, slide)
		mean += slide / PLACES
	expect(turned > 8. and mean < 20. and most < 45., what[1], "%s: at 90 mph on the beach it turns %.0f degrees in a second and slides %.0f, at most %.0f" % [what[0], turned, mean, most])
