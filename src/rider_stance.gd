extends RefCounted
# Visual rider loads, in chassis space (+X left, +Z ahead). The simulation
# owns chassis motion. Replay records the resulting joints and pauses the clock.
const Machine = preload("res://src/machine.gd")
var clock := -1.
var velocity := Vector3.ZERO
var location := Vector3.ZERO
var surge := 0.
var corner := 0.
var pressure := 0.
var prepare := 0.
var extension := 0.
var catch := 0.
var glance := 0.
var incline := 0.
var bank := 0.
var nod := 0.
var rebound := 0.
var rate_y := 0.
var stroke := 0.
var previous_sag := 0.
var brace := 0.
var outside := 0.


func sample(m: Machine, compression: float):
	var dt := m.ride_time - clock
	# A held pose may be sampled many times at the same simulation tick.
	# Respawning, recovering to a mark and changing machines reset all inertia.
	var reset := (
		clock < 0. or m.parked or dt < 0. or dt > .33
		or location.distance_to(m.p) > 2. + 100. * maxf(0., dt)
	)
	if not reset and (dt <= 0. or m.disabled > 0.):
		return
	clock = m.ride_time
	location = m.p
	if reset:
		surge = 0.
		corner = 0.
		pressure = 0.
		prepare = 0.
		extension = 0.
		catch = 0.
		glance = 0.
		incline = 0.
		bank = 0.
		nod = 0.
		rebound = 0.
		rate_y = 0.
		stroke = 0.
		brace = 0.
		outside = 0.
		previous_sag = compression
		velocity = m.v
		return

	var damping := 1. - exp(-dt * 11.5)
	var quick := 1. - exp(-dt * 23.)
	var speed := m.v.dot(m.basis.z)
	var travel := Vector3(m.v.x, 0., m.v.z)
	var rate := travel.length()
	var rolling := smoothstep(.9, 7., speed)
	# Compensate for gravity along the bike. Free fall should not feel like
	# hard braking when the bike is nose-up. The harness also takes this load.
	var force := (m.v - velocity) / (dt * Machine.G) + Vector3.UP
	velocity = m.v
	var drive := clampf(force.dot(m.basis.z), -1., 1.) if m.grounded else 0.
	var yaw := m.spin.dot(m.basis.y)
	var turn := clampf(yaw * speed / Machine.G, -1., 1.) if m.grounded else 0.
	surge = lerpf(surge, drive, damping)
	corner = lerpf(corner, turn, damping)
	pressure = lerpf(pressure, clampf(compression / m.sag, -.95, 1.2), quick)
	catch = lerpf(catch, m.impact, quick)
	# Distinguish a rapid upstroke from a held load in a bowl. Absorb
	# chatter with knees and elbows, then release more slowly over the lip.
	var piston := clampf((compression-previous_sag)/dt,-2.,2.)
	previous_sag = compression
	stroke = lerpf(stroke,piston,quick)
	var bump := smoothstep(.08,1.24,absf(stroke))*rolling
	var chop := smoothstep(.12,.82,m.surface_pulse)*rolling
	var target := maxf(bump,.78*chop) if m.grounded else 0.
	brace = lerpf(brace,target,quick if target>brace else 1.-exp(-dt*4.4))
	# Load the outer peg in a bank. Slide angle biases the bracing stance
	# toward the new direction of travel before the chassis catches up.
	var slip := clampf(m.v.dot(m.basis.x)/maxf(rate,3.),-.65,.65)
	outside = lerpf(outside,clampf(turn*.72-slip*.53,-1.,1.)*rolling if m.grounded else 0.,damping)
	# The eyes lead the turn. During a drift pick up the exit from the actual
	# direction of travel. Reduce horizon correction as the machine inverts.
	var exit := atan2(m.v.dot(m.basis.x), maxf(5., speed)) * rolling
	var aim := m.steer * .62 + m.bar_input * .24 * rolling + .47 * exit + .10 * yaw
	glance = lerpf(glance, clampf(aim, -.62, .62), damping)
	var level := smoothstep(.13, .76, m.basis.y.y)
	incline = lerpf(incline, m.basis.z.y * level, damping)
	bank = lerpf(bank, m.basis.x.y * level, damping)
	# A short damped rebound after the fork catches a landing. Keep
	# endpoints constrained by the existing four limb solvers.
	var steps := maxi(1,ceili(dt*120.))
	var h := dt/steps
	for i in steps:
		rate_y += h*(440.*(-.032*catch-.012*pressure-rebound)-23.*rate_y)
		rebound = clampf(rebound+h*rate_y,-.055,.028)
	nod = lerpf(nod, catch + .33 * pressure - .64*rate_y, damping)
	if m.caged():
		return

	# Look ahead by about a quarter second for the transition onto a face.
	# Sample the broad grade so a single tread mark cannot trigger a jump pose.
	var ready := 0.
	var reach := 0.
	if m.grounded and rate > 3.:
		var run := clampf(rate * .245, 2., 9.)
		var point := m.p + travel * (run / rate)
		var span := travel * (1.35 / rate)
		var before := point - span
		var after := point + span
		var slope := (m.sand.base(after.x, after.z) - m.sand.base(before.x, before.z)) / 2.7
		ready = smoothstep(.015, .118, slope - m.v.y / rate) * rolling
	elif not m.grounded:
		# Tuck over the crest, then extend knees before touching the down-slope.
		# The moving landing plane matters more than height at the current wheel.
		const LEAD := .17
		var there := m.p + m.v * LEAD
		var gap := there.y - .5 * Machine.G * LEAD * LEAD - m.com
		gap -= m.sand.base(there.x, there.z)
		var extend := (1. - smoothstep(-.14, .42, gap)) * smoothstep(.3, 3., -m.v.y)
		reach = smoothstep(.012, .108, m.air) * (.36 + .64 * extend)
	prepare = lerpf(prepare, ready, damping)
	extension = lerpf(extension, reach, quick)


func hips(m: Machine, ankle: Vector3) -> Vector3:
	var rest := .825 if m.kind == Machine.TWIN else (.90 if m.quad else 1.067)
	var load := smoothstep(.0, .86, m.breakout)
	var weight := m.pitch_input * lerpf(.053, .027, smoothstep(.0, .14, m.air))
	var x := corner * (.079 if m.quad else .037) - m.lean_input * .056 - outside*.016
	var z := -.224 + weight + .063 * surge + .04 * prepare + .029 * extension
	z -= .052 * m.brake + .038 * m.tuck - .035 * load
	# Stand on the pegs as the fork unloads. Under bump load the saddle does
	# not move through the pelvis. Hip height is limited by the farther leg.
	var lift := m.tuck * .046 + .064 * prepare + .054 * extension - .033 * pressure
	lift += rebound + .045 * maxf(0., m.pitch_input) + .031 * m.brake - .10 * catch
	lift += brace*.068 - .016*maxf(0.,stroke)
	var forward := maxf(0., z + .215)
	var dy := sqrt(.781 * .781 - pow(absf(x) + ankle.x - .102, 2) - pow(z - ankle.z, 2))
	var y := minf(rest + maxf(.24 * forward, lift), ankle.y + dy)
	return Vector3(x, y, z)


func shoulders(m: Machine) -> Basis:
	var pitch: float
	var tilt: float
	if m.caged():
		pitch = -.032 + .096 * catch - surge * .061 + pressure * .037
		tilt = corner * .072 - m.steer * .057
	else:
		pitch = .343 + .26 * m.tuck + .178 * catch + .101 * surge
		pitch += .156 * m.pitch_input + .168 * prepare + .15 * smoothstep(.0, .86, m.breakout)
		pitch += .121 * incline - .087 * m.brake + .06 * pressure
		pitch += .088*brace+.031*stroke
		tilt = -.071*outside + .191 * m.lean_input - m.steer * .22 - (.208 if m.quad else .052) * corner
	return Basis(Vector3.BACK, tilt) * Basis(Vector3.UP, .32 * glance) * Basis(Vector3.RIGHT, pitch)


func helmet(m: Machine, chest: Basis, seat: Vector3) -> Transform3D:
	# Turn independently at the base of the neck, counter the bank and delay
	# the head's reaction to an impact. Keep the chin clear of the chest plate.
	var pitch := .068 + incline * .67 + nod * .119 + m.pitch_input * .074
	var neck := chest * Vector3(0., .516, .0)
	var angle := atan2(chest.y.z, chest.y.y)
	pitch = clampf(pitch, angle - .645, angle + .32)
	var roll := -bank * .73 + atan2(-chest.y.x, chest.y.y) * .24
	var gaze := Basis(Vector3.BACK, roll) * Basis(Vector3.UP, glance) * Basis(Vector3.RIGHT, pitch)
	var head := chest.slerp(gaze, .46) * Vector3(0., .143, .018)
	return Transform3D(gaze, seat + neck + head)
