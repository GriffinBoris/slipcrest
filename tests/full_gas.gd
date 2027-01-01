extends SceneTree
# Full gas and nothing else, up to the strongest parts in the workshop. The nose goes light
# and may skim over the sand. It does not stand up by itself, and the machine still steers.
const Hill = preload("res://tests/fixtures/HillDriveHill.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin", "Turbo UTV", "Trophy Truck"]
# Tires, motor, power, suspension and pressure, then induction, gears, differential,
# dampers, paddles, wear and the tire pressure of each end.
const BUILDS := {
	"stock": [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build": [[0, 4, 0, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build, unlimited": [[0, 4, 4, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build, unlimited, paddles": [[1, 4, 4, 0, 0], [0, 0, 0, 0, 0, 0, false, 0, 0, 0]],
	"race build, unlimited, deep paddles, turbo, short gears": [[1, 4, 4, 0, 0], [1, 1, 0, 0, 0, 2, false, 0, 0, 0]],
	"big bore, unlimited, deep paddles, turbo, tall gears": [[1, 3, 4, 0, 0], [1, 2, 0, 0, 0, 2, false, 0, 0, 0]]}
var checks := 0
var failures := 0


func expect(ok: bool, kind: int, message: String):
	checks += 1
	if not ok:
		printerr("FAIL %s %s" % [NAMES[kind], message])
		failures += 1


func _initialize():
	keeps_down(2, 4, .1)
	comes_down(2, 4)
	print("Full gas: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# How high the lower front wheel gets in five seconds, for how long none of them carries,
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
	for i in 600:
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


# The first builds of the list hold their nose down on every ground, from a stand and at
# speed, on the flat and up a dune, and they steer.
func keeps_down(kind: int, builds: int, most: float):
	for build in BUILDS.keys().slice(0, builds):
		for loose in [.82, .4, .1]:
			for grade in [0., .2]:
				var high := 0.
				var up := 0.
				for speed in [0., 12., 25.]:
					var ride := run(kind, build, grade, loose, speed)
					high = maxf(high, ride.high)
					up = maxf(up, ride.up)
				expect(high < most and up < .5, kind, "%s: on %.2f and a slope of %.1f the nose comes up by %.2f m, for %.1f s" % [build, loose, grade, high, up])
			var turn := run(kind, build, 0., loose, 12., 0., 1.)
			expect(turn.turned > 20., kind, "%s: on %.2f it turns %.0f degrees in two seconds" % [build, loose, turn.turned])


# The others lift it and set it down again. Whoever pushes the stick forward never makes that worse.
func comes_down(kind: int, builds: int):
	for build in BUILDS.keys().slice(builds):
		for loose in [.82, .4, .1]:
			for speed in [0., 12., 25.]:
				var ride := run(kind, build, 0., loose, speed)
				var held := run(kind, build, 0., loose, speed, 1.)
				expect(not ride.over and ride.high < .6, kind, "%s: on %.2f from %.0f m/s the nose comes up by %.2f m" % [build, loose, speed, ride.high])
				expect(not held.over and held.high < ride.high + .1, kind, "%s: on %.2f from %.0f m/s with the stick forward by %.2f m" % [build, loose, speed, held.high])
