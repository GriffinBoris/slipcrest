extends SceneTree
# How the machines drive, and the things a rider wants to do with them: turn, slide,
# spin, flip, dig and ride on. Here on the machines one sits on, in driving_caged.gd on
# the others. forces.gd takes the controls through their travel step by step.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Flat = preload("res://tests/fixtures/HandlingPatch.cs")
const Lane = preload("res://tests/fixtures/WhoopLane.cs")
const Ford = preload("res://tests/fixtures/FordPatch.cs")
const Reaction = preload("res://tests/fixtures/reaction.gd")
const DT := 1. / 120.
const MACHINES := ["MX", "ATV", "rail", "Twin", "UTV", "truck"]
# How far full stick turns the way of each machine at two fifths of the gas in a
# second and a half, from 15 and from 22 m/s.
const TURNS := [[48., 36.], [41., 30.], [39., 27.], [45., 33.], [36., 25.], [31., 21.]]
# The smallest circle at a walk, its radius in metres.
const CIRCLES := [2.9, 3.2, 5.1, 3.2, 5.3, 7.3]
# How far the body rolls out of those turns on its springs, at least and at most, in
# degrees. Whoever rides a bike leans into them.
const ROLLS := [[-50., -20.], [1., 5.], [4., 9.], [1., 5.], [4., 9.], [4., 9.5]]
# How far the lever alone brings the tail round in a second, from 15 m/s.
const SWINGS := [40., 35., 20., 30., 19., 6.]
# The deceleration that stops it, in m/s².
const STOPS := [7.5, 7.5, 7., 6.7, 8., 6.2]
# How high the middle of the body lies over the ground.
const MIDDLES := [.705, .59, .585, .535, .683, .859]
# How far leaning turns it over in the air in 1.7 s, in degrees, how fast it gets, in
# rad/s, and how long it takes to stand up from 40 degrees.
const FLIPS := [[366., 5., .66], [287., 4., .7], [258., 3.7, .95], [316., 4.4, .68], [275., 3.9, .88], [213., 3.2, 1.04]]
# What is left of a flip of 3 rad/s almost half a second after the rider lets go.
const LEFT := [1.5, 1.5, .6, 1.5, .6, .6]
# How far leaning all the way turns it over off a jump of 1.7 s, at least and at most, and
# how far it rolls it, in degrees.
const TRICKS := [[340., 390., 230.], [270., 310., 180.], [200., 250., 130.], [290., 340., 200.], [210., 260., 140.], [180., 220., 120.]]
var checks := 0
var failures := 0
var kinds := [0, 1, 3]
# The machine these rides are about.
var kind := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", MACHINES[kind], ": ", label)


func run():
	for k in kinds:
		kind = k
		full_lock()
		slow_turn()
		slides()
		holds()
		flicks()
		steady()
		no_ice()
		braking()
		bends()
		catching()
		knocks()
		stones()
		calm_front()
		digging()
		paddles()
		resets()
		predicted()
		skimming()
		fading()
		flips()
		gentle()
		tilting()
		jumps()
		if k in [2, 4, 5]: whoops()
		repeats()
		if k in [0, 1, 3]: stunts()
		if k == 0: stuck()
		await process_frame
	finish("Driving" if 0 in kinds else "Driving in a cage")


func finish(title: String):
	print("%s: %d checks, %d failures" % [title, checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# A machine rolling straight at this speed, in the gear for it.
func rolling(bed, speed: float, z := 0.):
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind, [0])
	m.spawn(Vector2(0., z), 0.)
	m.v = Vector3(0., 0., speed)
	m.gear = 2 if speed < 14. else 4
	for w in m.wheels: w.speed = speed / w.radius
	m.physics.Omega = maxf(147., speed / m.wheels[-1].radius * m.ratios[m.gear] * m.physics.Gearing)
	return m


func sand(soft: float):
	var bed := Flat.new()
	bed.soft = soft
	return bed


func ride(bed, m, gas: float, brake: float, stick: float, lean := 0., lever := false, tilt := 0.):
	m.step(DT, gas, brake, stick, lean, tilt, lever)
	bed.settle(DT)


func slide(m) -> float:
	return rad_to_deg(atan2(m.v.dot(m.basis.x), maxf(.5, m.v.dot(m.basis.z))))


func path(m) -> float:
	return rad_to_deg(atan2(m.v.x, m.v.z))


# The stick is the angle of the front wheels, in every slide and at every speed. Off the
# gas the lever holds the rear wheels back and swings the tail round.
func full_lock():
	var bed = sand(.4)
	var m = rolling(bed, 5.)
	for i in 60: ride(bed, m, .2, 0., 1.)
	var lock := absf(m.physics.Steer)
	for speed in [15., 25.]:
		m = rolling(bed, speed)
		var least := lock
		var widest := 0.
		for i in 120:
			ride(bed, m, 0., 0., 1., 0., true)
			if i > 45: least = minf(least, absf(m.physics.Steer))
			widest = maxf(widest, slide(m))
		expect(lock > .3 and least > .98 * lock and widest > SWINGS[kind] and m.wheels[-1].speed * m.wheels[-1].radius < .75 * m.v.length(),
			"full lock of %.2f, %.2f through a slide of %.0f degrees at %.0f m/s" % [lock, least, widest, speed])
		var beyond := 0.
		for i in 60:
			ride(bed, m, 0., 0., 0.)
			beyond = maxf(beyond, m.physics.Steer)
		expect(beyond < .001 and absf(m.physics.Steer) < .01, "let go, the wheel goes to the middle and no further at %.0f m/s" % speed)


# Tires alone turn a machine. It follows its front wheels round.
func slow_turn():
	var bed = sand(.1)
	var m = rolling(bed, 0.)
	var turned := 0.
	var asked := 0.
	var ahead := 0.
	for i in 240:
		ride(bed, m, .35, 0., 1.)
		var ideal: float = m.v.length() * tan(-m.physics.Steer) / m.wheelbase
		turned -= m.spin.y * DT
		asked += ideal * DT
		ahead = maxf(ahead, -m.spin.y - ideal)
	expect(asked > .7 and turned > .6 * asked and turned < 2.4, "starting off in a turn, %.0f of %.0f degrees" % [rad_to_deg(turned), rad_to_deg(asked)])
	expect(ahead < .5, "it turns no faster than its wheel, %.2f rad/s" % ahead)
	# At a walk it goes round a tree.
	m = rolling(bed, 2.)
	turned = 0.
	var way := 0.
	for i in 720:
		var before := path(m)
		ride(bed, m, clampf(.95 - .4 * m.v.length(), 0., 1.), clampf(.3 * m.v.length() - .6, 0., .6), 1.)
		if i < 240: continue
		turned += absf(wrapf(path(m) - before, -180., 180.))
		way += m.v.length() * DT
	expect(rad_to_deg(way / turned) < CIRCLES[kind], "the smallest circle has a radius of %.1f m" % rad_to_deg(way / turned))


func slides():
	# Full gas and full stick hang the tail out and hold it there. In the softest
	# sand the tires carve instead.
	for soft in [.1, .4, .94]:
		var bed = sand(soft)
		var m = rolling(bed, 12.)
		var most := 0.
		for i in 300:
			ride(bed, m, 1., 0., 1.)
			most = maxf(most, absf(slide(m)))
		expect(most > (11. if soft < .9 else 5.) and most < 75. and m.crash_count == 0, "a power slide on %.2f, %.0f degrees" % [soft, most])
	# With the brake or the lever against the engine it goes round and round, from a
	# standstill too.
	for soft in [.1, .4, .94]:
		for lever in [false, true]:
			var bed = sand(soft)
			var m = rolling(bed, 0.)
			var turned := 0.
			var room := Rect2()
			for i in 960:
				ride(bed, m, 1., float(not lever), 1., 0., lever)
				turned -= m.spin.y * DT
				room = room.expand(Vector2(m.p.x, m.p.z))
			var across := maxf(room.size.x, room.size.y)
			expect(turned > 1.3 * TAU and across < 19. and m.crash_count == 0,
				"donuts with the %s on %.2f, %.1f turns in %.0f m" % ["lever" if lever else "brake", soft, turned / TAU, across])


# Without the lever the tires hold: a machine goes where its front wheels point and
# keeps most of its speed.
func holds():
	for i in 2:
		var speed: float = [15., 22.][i]
		var bed = sand(.4)
		var m = rolling(bed, speed)
		var most := 0.
		var rolled := 0.
		for k in 180:
			ride(bed, m, .4, 0., 1.)
			most = maxf(most, absf(slide(m)))
			if k >= 60: rolled -= bank(m) / 120.
		expect(rolled > ROLLS[kind][0] and rolled < ROLLS[kind][1], "in a turn at %.0f m/s the body rolls by %.1f degrees" % [speed, rolled])
		expect(absf(path(m)) > TURNS[kind][i] and most < [14., 18.][i] and m.v.length() > .7 * speed,
			"full stick at %.0f m/s turns it by %.0f degrees, it slides %.0f and keeps %.0f m/s" % [speed, absf(path(m)), most, m.v.length()])
		# With it the tail comes out and stays there.
		m = rolling(bed, speed)
		var held := 0.
		for k in 240:
			ride(bed, m, .9, 0., 1., 0., true)
			if k >= 120: held += absf(slide(m)) / 120.
		expect(held > 13. and held < 60. and m.v.length() > .35 * speed and m.crash_count == 0,
			"the lever holds a slide of %.0f degrees at %.0f m/s" % [held, m.v.length()])


# The stick thrown over and back again must not throw the tail about.
func flicks():
	for speed in [12., 17., 22., 28.]:
		var bed = sand(.4)
		var m = rolling(bed, speed)
		var most := 0.
		for i in 300:
			ride(bed, m, .5, 0., 1. if i < 48 else -1. if i < 96 else 0.)
			most = maxf(most, absf(slide(m)))
		expect(most < 24. and absf(slide(m)) < 4. and m.crash_count == 0, "left, right and let go at %.0f m/s slides %.0f degrees" % [speed, most])


# Whoever holds the stick and the gas goes round and round. The tail must not swing
# from side to side on the way.
func steady():
	for soft in [.4, .7]:
		for gas in [.7, 1.]:
			var bed = sand(soft)
			var m = rolling(bed, 12.)
			var rate := 0.
			var squares := 0.
			for i in 960:
				ride(bed, m, gas, 0., 1.)
				if i < 300: continue
				rate -= rad_to_deg(m.spin.y) / 660.
				squares += pow(rad_to_deg(m.spin.y), 2.) / 660.
			var sway := sqrt(maxf(0., squares - rate * rate))
			expect(rate > 3. and sway < 21. and m.crash_count == 0,
				"with %.1f of the gas held on %.1f it turns %.0f degrees a second, give or take %.0f" % [gas, soft, rate, sway])


# Sideways across the sand the tires dig in and plow, fast or slow.
func no_ice():
	for soft in [.4, .94]:
		for speed in [4., 10., 20.]:
			var bed = sand(soft)
			var m = rolling(bed, 0.)
			m.v = Vector3(speed, 0., 0.)
			var time := 0
			while time < 120 and m.v.length() > .35 * speed:
				ride(bed, m, 0., 0., 0.)
				time += 1
			var slowed: float = (speed - m.v.length()) / (time * DT * 9.81)
			expect(slowed > .45, "sideways at %.0f m/s on %.2f it slows with %.2f g" % [speed, soft, slowed])


# Whoever meets the brakes a little crooked stays on their line. A rear wheel that
# locks, or a rider who stays put, would let the tail come round.
func braking():
	for stop in [[.1, 15.], [.1, 30.], [.6, 15.], [.6, 20.]]:
		var bed = sand(stop[0])
		var speed: float = stop[1]
		var m = rolling(bed, speed)
		m.v = m.v.rotated(Vector3.UP, .06)
		var t := 0
		while m.v.length() > 1. and t < 600:
			ride(bed, m, 0., 1., 0.)
			t += 1
		var off := rad_to_deg(m.basis.z.signed_angle_to(Vector3.BACK, Vector3.UP))
		expect(m.crash_count == 0 and absf(off) < 20. and m.p.length() < speed * speed / 2. / STOPS[kind],
			"full brake from %.0f m/s on %.1f stops in %.0f m, %.0f degrees off" % [speed, stop[0], m.p.length(), off])


# Everything at once, too fast: the brakes must not push the nose out of the
# bend, and the slide has to grow slowly enough to be seen.
func bends():
	for soft in [.1, .5, .9]:
		for speed in [8., 12., 18.]:
			var turned := [0., 0.]
			for brake in 2:
				var bed = sand(soft)
				var m = rolling(bed, speed)
				for i in 120:
					ride(bed, m, 0., brake, 1.)
					turned[brake] -= rad_to_deg(m.spin.y) * DT
				expect(slide(m) < 30. and m.crash_count == 0, "a bend at %.0f m/s on %.1f ends in a slide of %.0f degrees" % [speed, soft, slide(m)])
			expect(turned[1] > .6 * turned[0], "braking into a bend at %.0f m/s on %.1f turns %.0f of %.0f degrees" % [speed, soft, turned[1], turned[0]])


# Whoever lets go of everything a fifth of a second after they see the tail come
# round rides on.
func catching():
	for soft in [.1, .5]:
		for hands in [[1., 0.], [0., 1.], [0., 0.]]:
			var bed = sand(soft)
			var m = rolling(bed, 20.)
			var seen := -1
			var most := 0.
			var calm := 0
			for i in 480:
				var held := float(seen < 0 or i < seen + 24)
				ride(bed, m, hands[0] * held, hands[1] * held, held)
				if m.v.length() < 3.: break
				if seen < 0 and slide(m) > 10.: seen = i
				most = maxf(most, absf(slide(m)))
				calm = 0 if absf(slide(m)) > 8. or seen < 0 else calm + 1
				if calm == 60: break
			expect((calm == 60 or seen < 0) and most < 60. and m.crash_count == 0,
				"a slide of %.0f degrees on %.1f is caught by letting go" % [most, soft])


# A machine is slower to turn round than its parts weigh, so that a slide can be caught.
# What clips its nose must not hit it any harder for that.
func knocks():
	var bed = sand(.4)
	var m = rolling(bed, 15.)
	var other = MachineApi.Create(bed, 0, [0])
	var front: Vector3 = m.wheels[0].anchor
	other.spawn(Vector2(absf(front.x) + .2, front.z + .9), PI / 4.)
	var places := [m.p, other.p]
	var turn: float = m.p.cross(m.v * m.mass).y
	m.collide(other)
	for i in 2:
		var body = [m, other][i]
		turn -= places[i].cross(body.v * body.mass).y + body.spin.y * body.physics.Build.y
	expect(absf(m.spin.y) > .2 and absf(turn) < .01 * m.mass,
		"clipped by a bike it goes on at %.1f m/s, turning at %.1f rad/s, %.2f kg m²/s out of nowhere" % [m.v.length(), m.spin.y, turn])


# Stones, trees and other machines meet the body, which stays where it is however low the
# weight sits in it. A stone low down beside it, 5 cm too close, shows where that is.
func stones():
	var m = rolling(sand(.2), 0.)
	var at: Vector3 = m.p
	var away := Vector3(-.8, .6, 0.)
	var stone: Vector3 = Vector3(at.x, MIDDLES[kind], at.z) - away * (m.body_radius + .25)
	var lot = preload("res://tests/ForestFixture.cs").new()
	lot.Lay(Vector2.ZERO, PackedVector4Array([Vector4(stone.x, stone.y, stone.z, .3)]))
	lot.Resolve(m)
	var push: Vector3 = m.p - at
	expect(push.distance_to(.05 * away) < .005, "a stone beside its body pushes it %s m" % push)


func stunts():
	var bed = sand(.4)
	var m = rolling(bed, 6.)
	var person := Reaction.new()
	var up := 0
	for i in 720:
		ride(bed, m, person.trigger(person.tilt(m), .44, .75, 2.), 0., 0., -1.)
		up += int(m.wheels[0].force == 0.)
	expect(up > 400 and m.crash_count == 0, "a wheelie of %.1f of 6 s" % (up * DT))
	m = rolling(bed, 14.)
	person = Reaction.new()
	up = 0
	for i in 240:
		ride(bed, m, 0., person.trigger(person.tilt(m, -1.), .35, .75, 2.), 0., 1.)
		up += int(m.wheels[-1].force == 0. and m.wheels[0].force > 0.)
	expect(up > 60 and m.crash_count == 0, "a stoppie of %.1f s" % (up * DT))


# A thumb that steers or rests a little back must not lift the front at full gas.
# All the way back holds a high wheelie, where a rider has the weight for it.
func calm_front():
	for c in [[0., 0.], [-.4, 0.], [-.7, .7], [-1., 1.]]:
		var bed = sand(.4)
		var m = rolling(bed, 8.)
		var up := 0
		for i in 360:
			ride(bed, m, 1., 0., c[1], c[0])
			up += int(m.wheels[0].force == 0. and m.wheels[-1].force > 0. and (m.wheels.size() == 2 or m.wheels[1].force == 0.))
		expect(up < (36 if m.physics.Caged else 12) and m.crash_count == 0, "full gas, stick %.1f back and %.1f to the side: front up for %.1f s" % [-c[0], c[1], up * DT])
	var bed = sand(.4)
	var m = rolling(bed, 8.)
	var up := 0
	for i in 480:
		ride(bed, m, 1., 0., 0., -1.)
		up += int(m.wheels[0].force == 0.)
	if m.physics.Caged: expect(m.crash_count == 0, "full gas and all the way back does not turn it over")
	else: expect(up > 360 and m.crash_count == 0, "full gas and all the way back is a wheelie of %.1f of 4 s" % (up * DT))


# Spinning in its own hole a bike is stuck, and riding on it is free.
func stuck():
	var bed = sand(.94)
	var m = rolling(bed, 0.)
	m.bury_for_rescue()
	m.bogged = false
	m.physics.BogLevel = 0.
	for i in 960: ride(bed, m, 1., .6, 0.)
	expect(m.physics.BogLevel > .15, "eight seconds in a pit, stuck by %.2f" % m.physics.BogLevel)
	for i in 240: ride(bed, m, 1., 0., 0.)
	expect(m.physics.BogLevel == 0. and not m.bogged, "ridden out it is free again")


# Deeper paddles throw more and pull harder. Only the strongest engine spins the truck's,
# and four driven wheels find enough hold with any.
func paddles():
	if kind == 4: return
	var went := []
	for size in [.82, 1., 1.25]:
		var bed = sand(.94)
		var m = MachineApi.Create(bed, kind, [1, 4, 4] if kind == 5 else [1])
		m.paddle = size
		m.spawn(Vector2.ZERO, 0.)
		for i in 240: ride(bed, m, 1., 0., 0.)
		went.append(m.p.z)
	expect(went[1] > went[0] + .05 and went[2] > went[1] + .05, "paddles of three sizes go %.1f, %.1f and %.1f m" % went)


# A reset takes the slide out of the tires too.
func resets():
	var after := []
	for before in [0, 60]:
		var bed = sand(.4)
		var m = rolling(bed, 15.)
		for i in before: ride(bed, m, 0., 0., 1., 0., true)
		bed.reseed(0)
		m.spawn(Vector2(3., 3.), 0.)
		for i in 60: ride(bed, m, 0., .3, 0.)
		after.append(m.p)
	expect(after[0].distance_to(after[1]) < .001, "after a reset in a slide it stands %.3f m off" % after[0].distance_to(after[1]))
	if kind: return
	# Nor does a wave that threw the rider still tear at the bars.
	var sea := Ford.new()
	sea.Depth = 1.8
	sea.Current = Vector2(24., 0.)
	var m = rolling(sea, 0.)
	var i := 0
	while m.crash_count == 0 and i < 120:
		ride(sea, m, 1., 0., 0.)
		i += 1
	expect(m.crash_count == 1, "a wall of water throws the rider")
	sea.Depth = -1.5
	sea.reseed(0)
	m.spawn(Vector2.ZERO, 0.)
	for k in 60: ride(sea, m, .5, 0., 0.)
	expect(m.crash_count == 1 and m.disabled == 0., "and does not throw them again after a restart")


# A guest leaves a crash to the host. Until word comes the machine moves on.
func predicted():
	var bed = sand(.4)
	var m = rolling(bed, 18.)
	m.p.y += 4.
	m.spin = m.basis.x * 4.
	bed.Predict(m)
	var stood := 0
	for i in 180:
		var from: Vector3 = m.p
		ride(bed, m, 0., 0., 0.)
		stood += int(m.p == from)
	expect(stood == 0 and m.crash_count == 0, "a predicted fall stands still for %d ticks" % stood)


# Full gas against a full brake digs a hole.
func digging():
	for soft in [.4, .94]:
		var bed = sand(soft)
		var m = rolling(bed, 0.)
		var hole := 0.
		for i in 240:
			ride(bed, m, 1., 1., 0.)
			hole = maxf(hole, m.physics.RutDepth)
		var from: float = m.p.z
		expect(hole > .09 and absf(from) < (.3 if kind == 0 else 2.2), "spinning on the spot digs in, %.2f m on %.2f, and moves it %.1f m" % [hole, soft, from])
		for i in 240: ride(bed, m, 1., 0., 0.)
		expect(m.p.z - from > 8. and m.crash_count == 0, "and rides out of the hole")


# Water that carries a machine is something to lean on. A current from the side
# must not lay it over.
func skimming():
	var bed := Ford.new()
	bed.Depth = .8
	bed.Current = Vector2(1., 0.)
	var m = rolling(bed, 26.)
	m.p.y = bed.Level + m.com - .2
	var most := 0.
	for i in 240:
		ride(bed, m, .8, 0., 0.)
		most = maxf(most, absf(m.basis.x.y))
	expect(most < .16 and m.v.z > 18. and m.crash_count == 0, "skimming across a current it leans by %.2f at %.0f m/s" % [most, m.v.z])


# In the air, lying over to its right.
func tossed(bed, over: float):
	var m = rolling(bed, 15.)
	m.p.y += 90.
	m.basis = Basis(Vector3.BACK, deg_to_rad(over)) * m.basis
	return m


func bank(m) -> float:
	return rad_to_deg(asin(clampf(m.basis.x.y, -1., 1.)))


func heading(m) -> float:
	return rad_to_deg(atan2(m.basis.z.x, m.basis.z.z))


# Let go in the air, a flip of the bike has lost half after .45 s, with the gas shut or
# open, and one of a cage more, so that it can stop level. Close to upright a rider stops
# a tilt and a turn of the nose sooner.
func fading():
	var bed = sand(.4)
	for axis in 3:
		var left := []
		for gas in [0., 1.]:
			var m = tossed(bed, 0.)
			var spin := Vector3.ZERO
			spin[axis] = 3.
			m.spin = m.basis * spin
			for i in 54: ride(bed, m, gas, 0., 0.)
			left.append(m.spin * m.basis)
		expect((absf(left[0][axis] - LEFT[kind]) < .06 if axis == 0 else left[0][axis] < .95 * LEFT[kind]) and left[0].distance_to(left[1]) < .01,
			"%.2f of 3 of a flip in the air is left, and less of the rest" % left[0][axis])


# Leaning turns a machine over, and holding on never winds it up. A thumb that is a
# little off to the side does not spoil it.
func flips():
	var bed = sand(.4)
	for way in [[-1., 0.], [1., 0.], [-1., .3], [1., -.3]]:
		var m = tossed(bed, 0.)
		var turned := 0.
		var over := 0.
		for i in 204:
			ride(bed, m, 0., 0., way[1], way[0])
			turned += absf(rad_to_deg((m.spin * m.basis).x)) * DT
			over = maxf(over, absf(bank(m)))
		for i in 156: ride(bed, m, 0., 0., way[1], way[0])
		expect(absf(turned / FLIPS[kind][0] - 1.) < .1 and m.spin.length() < FLIPS[kind][1] * 1.03 and over < 12.,
			"leaning turns it by %.0f degrees in 1.7 s, %.0f a second in the end, %.0f to a side" % [turned, rad_to_deg(m.spin.length()), over])


# A little of the stick leans it over slowly. A cage that turns as fast as it can stands
# still soon after the stick is let go.
func gentle():
	var bed = sand(.4)
	for part in [[.33, 75.], [.5, 140.]]:
		var m = tossed(bed, 0.)
		var turned := 0.
		for i in 204:
			ride(bed, m, 0., 0., 0., -part[0])
			turned += absf(rad_to_deg((m.spin * m.basis).x)) * DT
		expect(turned > 20. and turned < part[1], "%.2f of the stick turns it by %.0f degrees in 1.7 s" % [part[0], turned])
	if kind in [0, 1, 3]: return
	for way in [[-1., 0.], [1., 0.], [0., 1.]]:
		var m = tossed(bed, 0.)
		for i in 120: ride(bed, m, 0., 0., 0., way[0], false, way[1])
		var fast: float = m.spin.length()
		var half := 0
		var time := 0
		while m.spin.length() > .5 and time < 360:
			ride(bed, m, 0., 0., 0.)
			time += 1
			if m.spin.length() > .5 * fast: half = time
		expect(half * DT < .3 and time * DT < .75, "let go at %.0f degrees a second it turns half as fast after %.2f s and stands after %.2f s" % [rad_to_deg(fast), half * DT, time * DT])


# Thrown up sideways off the bank of a turn. The stick to the other side stands the
# machine up and turns the nose a little on the way. Further into it lays it down.
func tilting():
	var bed = sand(.4)
	var m = tossed(bed, 40.)
	for i in 120: ride(bed, m, 0., 0., 0.)
	expect(absf(bank(m) - 40.) < .5 and absf(heading(m)) < .5, "hands off it lies over by %.0f degrees as before" % bank(m))
	m = tossed(bed, 40.)
	var time := 0
	while bank(m) > 0. and time < 360:
		ride(bed, m, 0., 0., -1.)
		time += 1
	var nose := heading(m)
	for i in 120: ride(bed, m, 0., 0., 0.)
	expect(absf(time * DT - FLIPS[kind][2]) < .1 and nose > 15. and nose < (40. if kind in [0, 1, 3] else 75.) and bank(m) > -17.,
		"it stands up after %.2f s, the nose turns %.0f degrees, let go it goes on to %.0f" % [time * DT, nose, bank(m)])
	m = tossed(bed, 40.)
	for i in 120: ride(bed, m, 0., 0., 1.)
	expect(bank(m) > 43. and bank(m) < 75., "further into it, %.0f degrees" % bank(m))
	# A tap on a shoulder button puts it right and does not throw it to the other side.
	for over in [40., 20., 0.]:
		m = tossed(bed, over)
		for i in 120: ride(bed, m, 0., 0., 0., 0., false, -1. if i < 24 else 0.)
		expect(bank(m) < over - 2. and bank(m) > over * .3 - (10. if kind in [0, 1, 3] else 20.), "a tap from %.0f degrees leaves %.0f" % [over, bank(m)])


# Over a dune, leaning and tilting until it has turned so far. Returns the time in the
# air, how far it turned nose down and to a side, how often it swung from one side to the
# other, whether it rode on for a second and how upright it stood then.
func jump(tall: float, long: float, gas: float, lean := 0., stick := 0., tilt := 0., until := INF) -> Dictionary:
	var bed := Lane.new()
	bed.tall = tall
	bed.spacing = long
	var m = rolling(bed, 23., -24.)
	var out := {"air": 0., "turned": 0., "rolled": 0., "swings": 0, "rides": false, "nose": 0.}
	var roll := 0.
	var since := 0
	for i in 900:
		var flying: bool = not m.grounded
		if since == 0:
			if flying:
				var local: Vector3 = m.spin * m.basis
				out.air += DT
				out.turned += local.x * DT
				out.rolled += local.z * DT
				if absf(local.z) > .1:
					if roll * local.z < 0.: out.swings += 1
					roll = local.z
			elif out.air > .3:
				since = i
				out.nose = rad_to_deg(asin(m.basis.z.y))
			else:
				out.merge({"air": 0., "turned": 0., "rolled": 0., "swings": 0}, true)
				roll = 0.
		elif i - since > 120: break
		var holding: bool = since == 0 and flying and absf(out.rolled if tilt else out.turned) < until
		ride(bed, m, gas if flying else clampf(.25 + .25 * (23. - m.v.dot(m.basis.z)), 0., 1.), 0.,
			stick if since == 0 and not flying and m.p.z > 2. else 0., lean if holding else 0., false, tilt if holding else 0.)
	out.rides = m.crash_count == 0 and since > 0
	out.up = m.basis.y.y
	return out


# Thrown up as hard as this, and let go after five sixths of a turn.
func thrown(up: float, lean: float, tilt: float) -> Dictionary:
	var bed = sand(.4)
	var m = rolling(bed, 20.)
	m.v.y = up
	var turned := 0.
	var down := 0
	for i in 720:
		if i > 12 and m.grounded: down += 1
		if down > 120: break
		turned += (m.spin * m.basis)[0 if lean else 2] * DT
		var held := float(down == 0 and absf(turned) < deg_to_rad(300.))
		ride(bed, m, 0., 0., 0., lean * held, false, tilt * held)
	return {"rides": m.crash_count == 0 and down > 120, "up": m.basis.y.y, "turned": absf(rad_to_deg(turned))}


func jumps():
	# A flip off a jump of middling height. The ATV needs a higher one to land it, and a
	# cage a big one to get round.
	var tricks: Array = TRICKS[kind]
	for way in [-1., 1.]:
		var flip := jump(6., 45., 0., way)
		var turned: float = way * rad_to_deg(flip.turned)
		expect(turned > tricks[0] and turned < tricks[1] and (flip.rides or kind not in [0, 3]),
			"a %s flip by leaning, %.0f degrees in %.2f s" % ["front" if way > 0. else "back", turned, flip.air])
		var roll := jump(6., 45., 0., 0., 0., way)
		expect(absf(rad_to_deg(roll.rolled)) > tricks[2], "it rolls by %.0f degrees in %.2f s" % [rad_to_deg(roll.rolled), roll.air])
		if kind in [0, 1, 3]: continue
		for lands in [thrown(12.7, way, 0.), thrown(15.7, 0., way)]:
			expect(lands.rides and lands.up > .75 and lands.turned > 330.,
				"off a big jump it goes round by %.0f degrees and lands on its wheels, %.2f" % [lands.turned, lands.up])
	for gas in [0., 1.]:
		var still := jump(6., 50., gas)
		expect(still.rides and absf(still.nose) < 15. and absf(still.turned) < .3,
			"hands off with gas %.0f it lands on its wheels, nose at %.0f degrees" % [gas, still.nose])
	var slant := jump(4., 26., 1., 0., .1)
	expect(slant.rides and slant.swings < 2 and slant.air > 1.5, "a jump at a slight angle does not swing about, %d times in %.1f s" % [slant.swings, slant.air])
	# Full gas lifts the front on every crest. It must not go over backwards.
	for wave in [[1., 40.], [2., 60.], [3., 60.], [3., 80.]]:
		var waves := Lane.new()
		waves.tall = wave[0]
		waves.spacing = wave[1]
		var m = rolling(waves, 5., -24.)
		for i in 960: ride(waves, m, 1., 0., 0.)
		expect(m.crash_count == 0, "full gas, hands off, over waves of %.0f m every %.0f m" % wave)


# The stick held over all through the whoops of the gravel pit. A cage needs room above
# the ground to turn over.
func whoops():
	for speed in [16., 20., 28.]:
		for way in [[-1., 0.], [1., 0.], [0., 1.]]:
			var bed := Lane.new()
			bed.tall = .48
			var m = rolling(bed, speed, -12.)
			var over := 0.
			for i in 600:
				ride(bed, m, clampf(.4 + .4 * (speed - m.v.length()), 0., 1.), 0., 0., way[0], false, way[1])
				over = maxf(over, rad_to_deg(m.basis.y.angle_to(Vector3.UP)))
			expect(over < 45. and m.crash_count == 0, "leaning %.0f and tilting %.0f through the whoops at %.0f m/s it comes up by %.0f degrees" % [way[0], way[1], speed, over])


# Everything at once, for four seconds.
func record() -> Array:
	var bed := Lane.new()
	bed.tall = 1.5
	bed.spacing = 24.
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind, [0])
	m.spawn(Vector2(0., -10.), 0.)
	for i in 480:
		m.step(DT, .5 + .5 * sin(i * .021), maxf(0., sin(i * .013) - .7), sin(i * .017), .6 * cos(i * .031), 0., i % 200 > 170)
		bed.settle(DT)
	var out := [m.p, m.v, m.spin, m.basis, m.rpm, m.physics.Steer]
	for w in m.wheels: out += [w.speed, w.compression, w.force, w.sink]
	return out


func repeats():
	expect(record() == record(), "the same controls give the same ride to the last bit")
