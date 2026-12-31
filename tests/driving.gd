extends SceneTree
# The new driving physics on the dirt bike. Whatever the player does with the
# controls, a little more of it may only change the forces a little. The rest
# are the things a rider wants to do: slide, spin, flip, dig and ride on.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Flat = preload("res://tests/fixtures/HandlingPatch.cs")
const Lane = preload("res://tests/fixtures/WhoopLane.cs")
const Ford = preload("res://tests/fixtures/FordPatch.cs")
const Reaction = preload("res://tests/fixtures/reaction.gd")
const DT := 1. / 120.
const LOCK := .5
enum { GAS, BRAKE, LEVER, STICK, LEAN }
const NAMES := ["gas", "brake", "lever", "stick", "lean"]
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func run():
	smooth()
	full_lock()
	slow_turn()
	slides()
	holds()
	flicks()
	no_ice()
	braking()
	bends()
	catching()
	knocks()
	stunts()
	calm_front()
	digging()
	stuck()
	paddles()
	resets()
	predicted()
	skimming()
	air()
	for kind in 6:
		if MachineApi.renewed(kind): tilting(kind)
	repeats()
	switching()
	print("Driving: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# A machine rolling straight at this speed, in the gear for it.
func rolling(bed, speed: float, z := 0., kind := 0):
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind, [0])
	m.classic = false
	m.spawn(Vector2(0., z), 0.)
	m.v = Vector3(0., 0., speed)
	m.gear = 2 if speed < 14. else 4
	for w in m.wheels: w.speed = speed / w.radius
	m.engine_omega = maxf(147., speed / m.wheels[-1].radius * m.ratios[m.gear] * m.gearing)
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


# What the bike does with these controls held: the push ahead and to the side
# in g, and how fast it turns.
func answer(bed, speed: float, c: Array) -> Vector3:
	var m = rolling(bed, speed)
	var before := Vector3.ZERO
	for i in 48:
		var on := float(i >= 12)
		ride(bed, m, on * c[GAS], on * c[BRAKE], on * c[STICK], on * c[LEAN])
		# Part of the lever's travel. The next tick lets go of a little.
		if i >= 11: m.drift = c[LEVER] + 9. * DT if c[LEVER] > 0. else 0.
		if i == 29: before = m.v
	var push: Vector3 = (m.v - before) / (18. * DT * 9.81)
	return Vector3(push.z, push.x, m.spin.y)


# Every control goes through its travel in 40 steps, alone and with every other
# one held. Then the steepest step is cut into eight. Where the forces jump, one
# of the pieces keeps the size of the whole.
func smooth():
	var bed = sand(.4)
	for speed in [3., 10., 25.]:
		for a in NAMES.size():
			var low := -1. if a >= STICK else 0.
			for b in range(-1, NAMES.size()):
				if a == b: continue
				var c := [0., 0., 0., 0., 0.]
				if b >= 0: c[b] = 1.
				var values := []
				var steep := 0
				for i in 41:
					c[a] = lerpf(low, 1., i / 40.)
					values.append(answer(bed, speed, c))
					if i > 1 and values[i].distance_to(values[i - 1]) > values[steep + 1].distance_to(values[steep]):
						steep = i - 1
				var step: float = values[steep + 1].distance_to(values[steep])
				var last: Vector3 = values[steep]
				var piece := 0.
				for i in 8:
					c[a] = lerpf(low, 1., (steep + (i + 1) / 8.) / 40.)
					var next := answer(bed, speed, c)
					piece = maxf(piece, next.distance_to(last))
					last = next
				var name := "%s%s at %.0f m/s" % [NAMES[a], "" if b < 0 else " with " + NAMES[b], speed]
				expect(piece < maxf(.03, .5 * step), "%s: a jump of %.2f" % [name, piece])
				var lowest: Vector3 = values.reduce(func(x, y): return x.min(y))
				var highest: Vector3 = values.reduce(func(x, y): return x.max(y))
				expect(step < maxf(.1, .25 * lowest.distance_to(highest)), "%s: a step of %.2f" % [name, step])


# The stick is the angle of the wheel, in every slide and at every speed.
func full_lock():
	for speed in [15., 25.]:
		var bed = sand(.4)
		var m = rolling(bed, speed)
		var least := LOCK
		var widest := 0.
		for i in 120:
			ride(bed, m, 0., 0., 1., 0., true)
			if i > 45: least = minf(least, absf(m.steer))
			widest = maxf(widest, absf(slide(m)))
		expect(least > .98 * LOCK and widest > 20., "full lock through a slide at %.0f m/s" % speed)
		var beyond := 0.
		for i in 60:
			ride(bed, m, 0., 0., 0.)
			beyond = maxf(beyond, m.steer)
		expect(beyond < .001 and absf(m.steer) < .01, "let go, the wheel goes to the middle and no further at %.0f m/s" % speed)


# Tires alone turn the bike. It follows its front wheel round.
func slow_turn():
	var bed = sand(.1)
	var m = rolling(bed, 0.)
	var turned := 0.
	var ahead := 0.
	for i in 240:
		ride(bed, m, .35, 0., 1.)
		turned -= m.spin.y * DT
		ahead = maxf(ahead, -m.spin.y - m.v.length() * tan(-m.steer) / 1.47)
	expect(turned > 1.2 and turned < 2.4, "starting off in a turn, %.0f degrees" % rad_to_deg(turned))
	expect(ahead < .5, "it turns no faster than its wheel, %.2f rad/s" % ahead)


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
		expect(most > (15. if soft < .9 else 5.) and most < 75. and m.crash_count == 0, "a power slide on %.2f, %.0f degrees" % [soft, most])
	# With the lever against the engine it goes round and round.
	for soft in [.1, .4]:
		var bed = sand(soft)
		var m = rolling(bed, 5.)
		var turned := 0.
		var room := Rect2()
		for i in 960:
			ride(bed, m, 1., 0., 1., 0., true)
			turned -= m.spin.y * DT
			var at := Vector2(m.p.x, m.p.z)
			room = Rect2(at, Vector2.ZERO) if i < 360 else room.expand(at)
		var across := maxf(room.size.x, room.size.y)
		expect(turned > 1.4 * TAU and across < 12. and m.crash_count == 0,
			"donuts on %.1f, %.1f turns in %.0f m" % [soft, turned / TAU, across])
	# Off the gas the lever locks the rear wheel and swings the tail round.
	var bed = sand(.4)
	var m = rolling(bed, 15.)
	var most := 0.
	for i in 90:
		ride(bed, m, 0., 0., 1., 0., true)
		most = maxf(most, absf(slide(m)))
	expect(absf(m.wheels[-1].speed) < .5 and most > 20., "the lever starts a slide, %.0f degrees" % most)


func path(m) -> float:
	return rad_to_deg(atan2(m.v.x, m.v.z))


# Without the lever the tires hold: the bike goes where its wheel points and
# keeps most of its speed.
func holds():
	for c in [[15., 48., 14.], [22., 36., 18.]]:
		var bed = sand(.4)
		var m = rolling(bed, c[0])
		var most := 0.
		for i in 180:
			ride(bed, m, .4, 0., 1.)
			most = maxf(most, absf(slide(m)))
		expect(absf(path(m)) > c[1] and most < c[2] and m.v.length() > .7 * c[0],
			"full stick at %.0f m/s turns it by %.0f degrees, it slides %.0f and keeps %.0f m/s" % [c[0], absf(path(m)), most, m.v.length()])
		# With it the tail comes out and stays there.
		m = rolling(bed, c[0])
		var held := 0.
		for i in 240:
			ride(bed, m, .9, 0., 1., 0., true)
			if i >= 120: held += absf(slide(m)) / 120.
		expect(held > 20. and held < 45. and m.v.length() > .35 * c[0] and m.crash_count == 0,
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


# A bike that meets the brakes a little crooked stays on its line. A rear wheel
# that locks, or a rider who stays put, would let the tail come round.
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
		expect(m.crash_count == 0 and t < 420 and absf(off) < 20. and m.p.length() < speed * speed / 15.,
			"full brake from %.0f m/s on %.1f stops in %.0f m, %.0f degrees off" % [speed, stop[0], m.p.length(), off])


# Everything at once, too fast: the brakes must not push the nose out of the
# bend, and the slide has to grow slowly enough to be seen.
func bends():
	for soft in [.1, .5, .9]:
		for speed in [8., 12., 18.]:
			var bed = sand(soft)
			var m = rolling(bed, speed)
			var turned := 0.
			for i in 120:
				ride(bed, m, 0., 1., 1.)
				turned -= rad_to_deg(m.spin.y) * DT
			expect(turned > 25. and slide(m) < 30. and m.crash_count == 0,
				"braking into a bend at %.0f m/s on %.1f turns %.0f degrees, %.0f of them a slide" % [speed, soft, turned, slide(m)])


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
				if seen < 0 and absf(slide(m)) > 10.: seen = i
				most = maxf(most, absf(slide(m)))
				calm = 0 if absf(slide(m)) > 8. or seen < 0 else calm + 1
				if calm == 60: break
			expect(calm == 60 and most < 60. and m.v.length() > 3. and m.crash_count == 0,
				"a slide of %.0f degrees on %.1f is caught by letting go" % [most, soft])


# The new bike is slower to turn round, so that a slide can be caught. What clips
# its nose must not hit it any harder for that.
func knocks():
	var after := []
	for classic in [true, false]:
		var bed = sand(.4)
		var m = rolling(bed, 15.)
		m.classic = classic
		var other = MachineApi.Create(bed, 0, [0])
		other.spawn(Vector2(.75, 1.65), PI / 4.)
		m.collide(other)
		after.append([m.v, m.spin])
	expect(after[0] == after[1] and absf(after[0][1].y) > 1.,
		"clipped by another bike it goes on at %.1f m/s, turning at %.1f rad/s" % [after[1][0].length(), after[1][1].y])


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
# All the way back holds a high wheelie.
func calm_front():
	for c in [[-.4, 0.], [-.7, .7], [-1., 1.]]:
		var bed = sand(.4)
		var m = rolling(bed, 8.)
		var up := 0
		for i in 480:
			ride(bed, m, 1., 0., c[1], c[0])
			up += int(m.wheels[0].force == 0.)
		expect(up < 12 and m.crash_count == 0, "full gas, stick %.1f back and %.1f to the side: front up for %.1f s" % [-c[0], c[1], up * DT])
	var bed = sand(.4)
	var m = rolling(bed, 8.)
	var up := 0
	for i in 480:
		ride(bed, m, 1., 0., 0., -1.)
		up += int(m.wheels[0].force == 0.)
	expect(up > 360 and m.crash_count == 0, "full gas and all the way back is a wheelie of %.1f of 4 s" % (up * DT))


# Spinning in its own hole the bike is stuck, and riding on it is free.
func stuck():
	var bed = sand(.94)
	var m = rolling(bed, 0.)
	m.bury_for_rescue()
	m.bogged = false
	m.bog_level = 0.
	for i in 960: ride(bed, m, 1., .6, 0.)
	expect(m.bog_level > .25, "eight seconds in a pit, stuck by %.2f" % m.bog_level)
	for i in 240: ride(bed, m, 1., 0., 0.)
	expect(m.bog_level == 0. and not m.bogged, "ridden out it is free again")


# Deeper paddles throw more and pull harder.
func paddles():
	var went := []
	for size in [.82, 1., 1.25]:
		var bed = sand(.94)
		var m = MachineApi.Create(bed, 0, [1])
		m.classic = false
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


# A guest leaves a crash to the host. Until word comes the bike moves on.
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


func digging():
	for soft in [.4, .94]:
		var bed = sand(soft)
		var m = rolling(bed, 0.)
		var hole := 0.
		for i in 240:
			ride(bed, m, 1., 1., 0.)
			hole = maxf(hole, m.rut_depth)
		var from: float = m.p.z
		expect(hole > .15 and absf(from) < .3, "spinning on the spot digs in, %.2f m on %.2f" % [hole, soft])
		for i in 240: ride(bed, m, 1., 0., 0.)
		expect(m.p.z - from > 8. and m.crash_count == 0, "and rides out of the hole")


# Over a dune. Returns the bike, how far it turned nose down, how often it
# swung from one side to the other and whether it rode on for a second.
func jump(tall: float, long: float, gas: float, lean := 0., stick := 0.) -> Dictionary:
	var bed := Lane.new()
	bed.tall = tall
	bed.spacing = long
	var m = rolling(bed, 23., -24.)
	var out := {"air": 0., "turned": 0., "swings": 0, "rides": false, "nose": 0.}
	var roll := 0.
	var since := 0
	for i in 900:
		var flying: bool = not m.grounded
		if since == 0:
			if flying:
				var local: Vector3 = m.spin * m.basis
				out.air += DT
				out.turned += local.x * DT
				if absf(local.z) > .1:
					if roll * local.z < 0.: out.swings += 1
					roll = local.z
			elif out.air > .3:
				since = i
				out.nose = rad_to_deg(asin(m.basis.z.y))
			else:
				out.merge({"air": 0., "turned": 0., "swings": 0}, true)
				roll = 0.
		elif i - since > 120: break
		var holds := since == 0 and flying
		ride(bed, m, gas if flying else clampf(.25 + .25 * (23. - m.v.dot(m.basis.z)), 0., 1.), 0.,
			stick if since == 0 and not flying and m.p.z > 2. else 0., lean if holds else 0.)
	out.rides = m.crash_count == 0 and since > 0
	return out


# Water that carries the bike is something to lean on. A current from the side
# must not lay it over.
func skimming():
	var bed := Ford.new()
	bed.Depth = .8
	bed.Current = Vector2(1., 0.)
	var m = rolling(bed, 26.)
	m.p.y = bed.Level + .5
	var most := 0.
	for i in 240:
		ride(bed, m, .8, 0., 0.)
		most = maxf(most, absf(m.basis.x.y))
	expect(most < .16 and m.v.z > 20. and m.crash_count == 0, "skimming across a current it leans by %.2f at %.0f m/s" % [most, m.v.z])


# In the air, lying over to its right.
func tossed(bed, kind: int, over: float):
	var m = rolling(bed, 15., 0., kind)
	m.p.y += 90.
	m.basis = Basis(Vector3.BACK, deg_to_rad(over)) * m.basis
	return m


func bank(m) -> float:
	return rad_to_deg(asin(clampf(m.basis.x.y, -1., 1.)))


func heading(m) -> float:
	return rad_to_deg(atan2(m.basis.z.x, m.basis.z.z))


# Thrown up sideways off the bank of a turn. The stick to the other side stands the
# machine up and turns the nose a little on the way. Further into it lays it down.
func tilting(kind: int):
	var bed = sand(.4)
	var m = tossed(bed, kind, 40.)
	for i in 120: ride(bed, m, 0., 0., 0.)
	expect(absf(bank(m) - 40.) < .5 and absf(heading(m)) < .5, "machine %d, hands off it lies over by %.0f degrees as before" % [kind, bank(m)])
	m = tossed(bed, kind, 40.)
	var time := 0
	while bank(m) > 0. and time < 360:
		ride(bed, m, 0., 0., -1.)
		time += 1
	var nose := heading(m)
	for i in 120: ride(bed, m, 0., 0., 0.)
	expect(time * DT < .8 and nose > 15. and nose < 40. and bank(m) > -15.,
		"machine %d stands up after %.2f s, the nose turns %.0f degrees, let go it goes on to %.0f" % [kind, time * DT, nose, bank(m)])
	m = tossed(bed, kind, 40.)
	for i in 120: ride(bed, m, 0., 0., 1.)
	expect(bank(m) > 45. and bank(m) < 75., "machine %d, further into it, %.0f degrees" % [kind, bank(m)])
	# A tap on a shoulder button puts it right and does not throw it to the other side.
	for over in [40., 20., 0.]:
		m = tossed(bed, kind, over)
		for i in 120: ride(bed, m, 0., 0., 0., 0., false, -1. if i < 24 else 0.)
		expect(bank(m) < over - 2. and bank(m) > over * .3 - 10., "machine %d, a tap from %.0f degrees leaves %.0f" % [kind, over, bank(m)])


func air():
	# Let go, every turn has lost half after .45 s, with the gas shut or open. Close to
	# upright a rider stops a tilt and a turn of the nose sooner.
	var bed = sand(.4)
	for axis in 3:
		var left := []
		for gas in [0., 1.]:
			var m = rolling(bed, 15.)
			m.p.y += 60.
			var spin := Vector3.ZERO
			spin[axis] = 3.
			m.spin = m.basis * spin
			for i in 54: ride(bed, m, gas, 0., 0.)
			left.append(m.spin * m.basis)
		expect((absf(left[0][axis] - 1.5) < .06 if axis == 0 else left[0][axis] < .3) and left[0].distance_to(left[1]) < .01,
			"half of a flip in the air is left, and little of the rest, %.2f of 3" % left[0][axis])
	# A flip takes a good second and a half, and holding on never winds it up.
	# A thumb that is a little off to the side does not spoil it.
	for way in [[-1., 0.], [1., 0.], [-1., .3], [1., -.3]]:
		var m = tossed(bed, 0, 0.)
		var turned := 0.
		var time := 0.
		var top := 0.
		var over := 0.
		for i in 360:
			ride(bed, m, 0., 0., way[1], way[0])
			turned += absf((m.spin * m.basis).x) * DT
			top = maxf(top, m.spin.length())
			if turned < TAU:
				time += DT
				over = maxf(over, absf(bank(m)))
		expect(time > 1.5 and time < 1.9 and top < 5.1 and over < 10.,
			"a flip in %.2f s, at most %.0f degrees a second, %.0f to a side" % [time, rad_to_deg(top), over])
	for way in [-1., 1.]:
		var flip := jump(6., 45., 0., way)
		expect(flip.rides and way * flip.turned > 5.4,
			"a %s flip by leaning, %.0f degrees in %.2f s" % ["front" if way > 0. else "back", rad_to_deg(flip.turned), flip.air])
	for gas in [0., 1.]:
		var still := jump(6., 50., gas)
		expect(still.rides and absf(still.nose) < 12. and absf(still.turned) < .3,
			"hands off with gas %.0f it lands on its wheels, nose at %.0f degrees" % [gas, still.nose])
	var slant := jump(4., 26., 1., 0., .1)
	expect(slant.rides and slant.swings == 0 and slant.air > 2., "a jump at a slight angle does not swing about")
	# Full gas lifts the front on every crest. It must not go over backwards.
	for wave in [[1., 40.], [2., 60.], [3., 60.]]:
		var waves := Lane.new()
		waves.tall = wave[0]
		waves.spacing = wave[1]
		var m = rolling(waves, 5., -24.)
		for i in 1200: ride(waves, m, 1., 0., 0.)
		expect(m.crash_count == 0, "full gas, hands off, over waves of %.0f m every %.0f m" % wave)


# Everything at once, for four seconds.
func record(kind: int, classic: Callable) -> Array:
	var bed := Lane.new()
	bed.tall = 1.5
	bed.spacing = 24.
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind, [0])
	m.spawn(Vector2(0., -10.), 0.)
	for i in 480:
		m.classic = classic.call(i)
		m.step(DT, .5 + .5 * sin(i * .021), maxf(0., sin(i * .013) - .7), sin(i * .017), .6 * cos(i * .031), 0., i % 200 > 170)
		bed.settle(DT)
	var out := [m.p, m.v, m.spin, m.basis, m.rpm, m.steer]
	for w in m.wheels: out += [w.speed, w.compression, w.force, w.sink]
	return out


func repeats():
	var fresh := func(_i): return false
	expect(record(0, fresh) == record(0, fresh), "the same controls give the same ride to the last bit")


func switching():
	var old := record(0, func(_i): return true)
	var both := record(0, func(i): return i % 160 < 80)
	expect(old != record(0, func(_i): return false), "the bike has two kinds of driving")
	expect(both[0].is_finite() and both[2].length() < 12. and both[0].z > 0., "changing over while riding")
	for kind in range(1, 6):
		expect(MachineApi.renewed(kind) or record(kind, func(_i): return true) == record(kind, func(_i): return false),
			"machine %d keeps the classic driving" % kind)
