extends SceneTree
# How each machine carries its weight. Flat ground, one drop and a row of
# whoops, all on the production solver, so the six stay apart from each other.

static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Lane = preload("res://tests/fixtures/WhoopLane.cs")
const DT := 1. / 120.
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin 350", "Turbo UTV", "Trophy Truck"]
enum { MX, ATV, RAIL, TWIN, UTV, TRUCK }
# Least and most nose dive, squat and outward roll in degrees on a firm bed.
# A bike leans into a turn instead. Whoever sits on a machine moves back under
# the brakes, so the nose of an open one hardly dips.
const DIVE := [[1., 3.5], [.8, 3.], [1.4, 3.2], [-1., 1.5], [1.6, 3.4], [2.3, 4.2]]
const SQUAT := [[5., 10.], [5., 8.5], [.7, 2.4], [5., 9.], [.8, 2.2], [2.3, 4.]]
const ROLL := [[0., 0.], [1.6, 4.], [4.5, 8.5], [2.2, 5.], [4., 7.5], [5.5, 9.5]]
var lane := Lane.new()
var failures := 0
var checks := 0


func expect(ok: bool, kind: int, label: String):
	checks += 1
	if not ok:
		printerr("FAIL %s %s" % [NAMES[kind], label])
		failures += 1


func _initialize():
	var rides := []
	for kind in 6:
		carry(kind)
		var ride := {"pitch": pitch(kind), "corner": corner(kind, .75), "drop": drop(kind), "whoops": whoops(kind, 13.4)}
		rides.append(ride)
		print("  %s dives %.1f, squats %.1f, rolls %.1f deg, inside front %.2f, settles in %.2f s, lands at %.1f loads, whoops %.2f g" % [
			NAMES[kind], ride.pitch.x, ride.pitch.y, ride.corner.roll, ride.corner.inside, ride.drop.settle, ride.drop.peak, ride.whoops])
		judge(kind, ride)
		workshop(kind)
		var high := worn(kind, 11.)
		expect(high > .04 and high < .25 and worn(kind, 3.) < .02 and worn(kind, 11., false) == 0., kind, "a landing from 11 m bends a wheel by %.2f" % high)
	compare(rides)
	print("Suspension: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func machine(kind: int, speed: float, loose := .09, parts := [], z := 0.):
	lane.loose = loose
	lane.reseed(0)
	var m = MachineApi.Create(lane, kind, parts)
	m.spawn(Vector2(0., z))
	m.parked = false
	m.v.z = speed
	m.gear = clampi(1 + int(speed / 9.), 1, 5)
	for w in m.wheels:
		w.speed = speed / w.radius
	return m


func step(m, gas := 0., brake := 0., stick := 0.):
	m.step(DT, gas, brake, stick, 0., 0., false)
	lane.settle(DT)


func hold(m, speed: float) -> float:
	return clampf(.35 + (speed - m.v.length()) * .35, 0., 1.)


func nose(m) -> float:
	return rad_to_deg(asin(m.basis.z.y))


# The springs carry each end's real share of the weight, so nothing leans at rest.
func carry(kind: int):
	var m = machine(kind, 0.)
	var weight := 0.
	var turning := 0.
	for w in m.wheels:
		weight += w.spring * w.sag
		turning += w.spring * w.sag * w.anchor.z
	expect(absf(weight / (m.mass * 9.81) - 1.) < .001 and absf(turning / weight) < .001, kind, "springs balance the weight")
	for i in 240:
		step(m)
	expect(absf(nose(m)) < .5, kind, "stands level, %.2f degrees" % nose(m))


func pitch(kind: int) -> Vector2:
	var m = machine(kind, 22.)
	for i in 90:
		step(m, hold(m, 22.))
	var dive := 0.
	for i in 100:
		step(m, 0., 1.)
		dive = maxf(dive, -nose(m))
	m = machine(kind, 6.)
	for i in 60:
		step(m, .3)
	var squat := 0.
	for i in 120:
		step(m, 1.)
		squat = maxf(squat, nose(m))
	return Vector2(dive, squat)


# Roll is positive towards the outside. Load is a share of the wheel's mean.
func corner(kind: int, stick: float, parts := []) -> Dictionary:
	var m = machine(kind, 15., .09, parts)
	var roll := 0.
	var inside := 0.
	for i in 210:
		step(m, hold(m, 15.), 0., stick if i > 30 else 0.)
		if i >= 90:
			roll -= rad_to_deg(atan2(m.basis.x.y, m.basis.y.y)) * signf(stick) / 120.
			inside += m.wheels[int(stick > 0.) if m.quad else 0].force / (m.mass * 9.81 / m.wheels.size()) / 120.
	return {"roll": roll, "inside": inside, "crash": m.crash_count}


func drop(kind: int, height := 1.5, parts := [], rates := []) -> Dictionary:
	var m = machine(kind, 5., .4, parts)
	if rates:
		m.equip([0, 0, 0, rates[0], rates[1], 0, 0, 0])
	m.p.y += height
	m.grounded = false
	var landed := -1
	var out := {"settle": 0., "peak": 0., "front": 0., "rear": 0., "kick": 0., "crash": 0}
	for i in 480:
		step(m, .1)
		if landed < 0 and m.grounded:
			landed = i
		if landed < 0:
			continue
		if absf(m.v.y) > .04 or absf(nose(m)) > 2.5:
			out.settle = (i - landed) * DT
		for w in m.wheels:
			out.kick = maxf(out.kick, -w.hop if w.contact else 0.)
			out.peak = maxf(out.peak, w.force / (m.mass * 9.81 / m.wheels.size()))
			var end := "front" if w.front else "rear"
			out[end] = maxf(out[end], w.compression / w.travel)
	out.crash = m.crash_count
	return out


# Mean vertical acceleration of the chassis over a row of 0.45 m whoops, in g.
func whoops(kind: int, speed: float) -> float:
	lane.tall = .45
	var m = machine(kind, speed, .4, [], -20.)
	var sum := 0.
	var ticks := 0
	while m.p.z < 90. and ticks < 1500 and not m.crash_count:
		var before: float = m.v.y
		step(m, hold(m, speed))
		if m.p.z > 21.:
			sum += ((m.v.y - before) / DT / 9.81) ** 2
			ticks += 1
	lane.tall = 0.
	expect(m.crash_count == 0 and m.p.z >= 90., kind, "crosses the whoops")
	return sqrt(sum / maxf(1., ticks))


# With Wear & heat a landing from high up bends a wheel for good, and ten of them or so break it.
# What one rides over all day leaves no mark, and without the setting nothing does.
func worn(kind: int, height: float, wears := true) -> float:
	var m = machine(kind, 12.)
	m.wear = wears
	m.p.y += height
	for i in 420: step(m, .1)
	return m.wheels.reduce(func(most, w): return maxf(most, w.bend), 0.)


func between(value: float, limits: Array) -> bool:
	return value > limits[0] and value < limits[1]


func judge(kind: int, ride: Dictionary):
	expect(between(ride.pitch.x, DIVE[kind]), kind, "dives under braking")
	expect(between(ride.pitch.y, SQUAT[kind]), kind, "squats under power")
	expect(ride.corner.crash + ride.drop.crash == 0, kind, "stays upright")
	expect(minf(ride.drop.front, ride.drop.rear) > .5 and maxf(ride.drop.front, ride.drop.rear) < .999, kind, "takes a 1.5 m drop on both ends, off its stops")
	if kind == MX:
		return
	expect(between(ride.corner.roll, ROLL[kind]), kind, "rolls to the outside")
	expect(between(ride.corner.inside, [.1, .75]), kind, "inside front runs light but stays down")
	var other := corner(kind, -.75)
	expect(absf(other.roll - ride.corner.roll) < .8 and absf(other.inside - ride.corner.inside) < .08, kind, "rolls alike both ways")


func compare(rides: Array):
	var truck: Dictionary = rides[TRUCK]
	var atv: Dictionary = rides[ATV]
	expect(truck.drop.settle > 1.8 * rides[UTV].drop.settle and truck.drop.settle < 2.2, TRUCK, "floats on after a landing, then settles")
	expect(truck.drop.peak < .65 * atv.drop.peak, TRUCK, "lands softer than a sport quad")
	expect(truck.whoops < .4 * atv.whoops, TRUCK, "skims whoops that kick a sport quad about")
	expect(truck.corner.roll > rides[UTV].corner.roll + 1., TRUCK, "rolls further than the UTV")
	expect(atv.drop.settle < .8, ATV, "is done with a landing at once")


# Every suspension choice in the workshop must change the ride it names. The
# drop is low enough to keep the shortest legs off their stops.
func workshop(kind: int):
	var soft := drop(kind, .6, [0, 0, 0, 1, 0])
	var firm := drop(kind, .6, [0, 0, 0, 2, 0])
	expect(firm.peak > soft.peak * 1.1, kind, "firm springs land harder than soft ones, %.1f to %.1f" % [soft.peak, firm.peak])
	var open := drop(kind, .6, [], [1, 0])
	var closed := drop(kind, .6, [], [2, 0])
	expect(open.front + open.rear > closed.front + closed.rear + .04, kind, "compression damping saves travel")
	var quick := drop(kind, .6, [], [0, 1])
	var slow := drop(kind, .6, [], [0, 2])
	expect(slow.kick < quick.kick * .97, kind, "rebound damping slows the return of the legs, %.2f to %.2f m/s" % [quick.kick, slow.kick])
	if kind != MX:
		expect(corner(kind, .75, [0, 0, 0, 1, 0]).roll > 1.15 * corner(kind, .75, [0, 0, 0, 2, 0]).roll, kind, "soft springs roll further")
