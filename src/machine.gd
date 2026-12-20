extends RefCounted
const Sand = preload("res://src/sand.gd")

# SI units. +Z is the nose, +X the rider's left. p is the sprung centre of mass.
const G := 9.81
const SITES := [
	Vector2(0, 0),
	Vector2(1130, 928),
	Vector2(-770, -1120),
	Vector2(-1990, 2106),
	Vector2(-5296, 7304),
	Vector2(40, 948)
]
const PLACES := [
	"Launch Valley", "The Great Sea", "Razorback", "Crescent Basin", "High Divide", "Star Pass"
]
var sand: Sand
var quad: bool
var mass: float
var com: float
var inertia: Vector3
var p := Vector3.ZERO
var basis := Basis.IDENTITY
var v := Vector3.ZERO
var spin := Vector3.ZERO
var wheels := []
var grounded := true
var parked := false
var rest := Vector3.ZERO
var steer := 0.
var throttle := 0.
var brake := 0.
var tuck := 0.
var drift := 0.
var rpm := 1400.
var gear := 1
var air := 0.
var peak := 0.
var best_air := 0.
var last_air := 0.
var last_distance := 0.
var jump_origin := Vector3.ZERO
var impact := 0.
var total := 0.
var disabled := 0.
var flying := false
var landing_time := 0.
var last_peak := 0.
var max_speed := 0.
var crash_count := 0
var launch_count := 0
var skid := 0.
var ride_time := 0.
var gear_wait := 0.
var pitch_input := 0.
var lean_input := 0.
var air_assist := true
var digging := false
var rut_depth := 0.
var breakout := 0.
var launch_direction := Vector3.BACK


class Tire:
	var anchor: Vector3
	var radius: float
	var width: float
	var front: bool
	var compression := 0.
	var contact := false
	var force := 0.
	var speed := 0.
	var angle := 0.
	var slip := 0.
	var hit := Vector3.ZERO
	var previous := Vector3.ZERO
	var steer := 0.

	func _init(x: float, y: float, z: float, r: float, w: float):
		anchor = Vector3(x, y, z)
		radius = r
		width = w
		front = z > 0.


func _init(terrain: Sand, is_quad := false):
	sand = terrain
	quad = is_quad
	mass = 318. if quad else 184.
	com = .59 if quad else .705
	inertia = mass * (Vector3(.36, .465, .258) if quad else Vector3(.37, .36, .186))
	if quad:
		for s in [1, -1]:
			wheels.append(Tire.new(s * .455, .328 - com, .735, .328, .228))
		for s in [1, -1]:
			wheels.append(Tire.new(s * .44, .328 - com, -.545, .328, .26))
	else:
		wheels = [Tire.new(0, .347 - com, .728, .347, .142), Tire.new(0, .34 - com, -.742, .34, .167)]


func spawn(pos: Vector2, yaw := 0.) -> void:
	var n := sand.normal(pos.x, pos.y)
	var left := n.cross(Basis(Vector3.UP, yaw).z).normalized()
	basis = Basis(left, n, left.cross(n))
	p = Vector3(pos.x, sand.height(pos.x, pos.y), pos.y) + n * com
	v = Vector3.ZERO
	spin = v
	grounded = true
	rest = p
	breakout = 0.
	digging = false
	rut_depth = 0.
	parked = true
	air = 0
	peak = 0
	impact = 0
	disabled = 0
	steer = 0
	rpm = 1400
	flying = false
	landing_time = 0
	gear = 1
	gear_wait = 0
	throttle = 0.
	brake = 0.
	drift = 0.
	tuck = 0.
	skid = 0.
	lean_input = 0.
	pitch_input = 0.
	for w in wheels:
		w.contact = false
		w.compression = 0
		w.speed = 0
		w.slip = 0
		w.force = 0
		w.steer = 0


func recover() -> void:
	spawn(Vector2(p.x, p.z), atan2(basis.z.x, basis.z.z))


func speed() -> float:
	return v.length() * 3.6


func suspension(i: int) -> float:
	return wheels[i].compression


# Controls are normalized, sampled at fixed ticks. Brake engages reverse near rest.
func step(
	dt: float, gas: float, stopping: float, turn: float, pitch: float, roll: float, slide: bool
) -> void:
	if disabled > 0.:
		disabled -= dt
		if disabled <= 0:
			recover()
		return
	# Hold the spawn on a slope until input or a collision breaks static rest.
	if parked:
		if gas + stopping < .02 and p.is_equal_approx(rest) and basis.y.y > .65 and v.is_zero_approx():
			return
		parked = false
	ride_time += dt
	var forward_speed := v.dot(basis.z)
	var magnitude := absf(forward_speed)
	# With the front brake held, rear-wheel drive can excavate while stationary.
	digging = grounded and gas > .25 and stopping > .45 and magnitude < (2.3 if digging else 1.25)
	rut_depth = 0.
	breakout = 1.85 if digging else maxf(0., breakout - dt)
	var reverse := grounded and stopping > .1 and forward_speed < .49 and gas < .1
	gear_wait = maxf(0, gear_wait - dt)
	throttle = move_toward(throttle, -stopping if reverse else gas, dt * 6.)
	brake = move_toward(brake, 0. if reverse else stopping, dt * 9.)
	var ratio := .53 if quad else .59
	steer = lerpf(steer, -turn * ratio / (1. + magnitude * .059), 1. - exp(-dt * 9.))
	pitch_input = move_toward(pitch_input, pitch, dt * 5.)
	lean_input = move_toward(lean_input, roll, dt * 6.)
	tuck = lerpf(tuck, clampf(magnitude / 35. + pitch * .38, 0., 1.), dt * 6.)
	drift = move_toward(drift, 1. if slide else 0., dt * 6.)
	impact = maxf(0., impact - dt * 2.55)
	landing_time = maxf(0., landing_time - dt)
	var drive_rpm := absf(wheels.back().speed) * [0., 347., 242., 179., 133., 102., 82.][gear] as float
	if gear_wait <= 0. and grounded:
		if drive_rpm > 8750. and gear < 6:
			gear += 1
			gear_wait = .19
		elif drive_rpm < 4620. and gear > 1:
			gear -= 1
			gear_wait = .17
	rpm = lerpf(
		rpm, clampf(maxf(1400. + absf(throttle) * 2070., drive_rpm), 1400., 10300.), minf(1., dt * 13.)
	)
	var drive := (
		throttle * minf(mass * (7.8 if quad else 8.6), (51000. if quad else 33800.) / maxf(magnitude, 2.))
	)
	# Cut ignition at the limiter. An unloaded axle should not accelerate
	# indefinitely just because the rider holds the throttle in a jump.
	drive *= 1. - smoothstep(9330., 10250., drive_rpm)
	drive *= .64 if gear_wait > .11 else 1.
	if reverse:
		drive *= clampf(.76 + forward_speed * .105, 0., .72)
	var force := Vector3.DOWN * mass * G - v * v.length() * (.47 if quad else .342)
	var moment := Vector3.ZERO
	var load_per := mass * G / wheels.size()
	var sag := .095 if quad else .115
	var k := load_per / sag
	var damper := 1.46 * sqrt(k * mass / wheels.size())
	var bump_stops := []
	var contacts := 0
	var fronts := 0
	var worst_v := 0.
	var surface := Vector3.ZERO
	skid = 0.
	for w in wheels:
		var arm: Vector3 = basis * w.anchor
		var center := p + arm
		var floor_y := sand.height(center.x, center.z)
		# A round tyre first meets the high lip of a hole. Use a short rolling arc
		# to prevent a deep rut rising all the way through the axle in one tick.
		if breakout > 0. and not digging:
			var dx := basis.z.x * .155
			var dz := basis.z.z * .155
			var drop: float = w.radius - sqrt(w.radius * w.radius - .155 * .155)
			floor_y = maxf(
				floor_y,
				(
					maxf(
						sand.height(center.x + dx, center.z + dz), sand.height(center.x - dx, center.z - dz)
					)
					- drop
				)
			)
		var n := sand.normal(center.x, center.z)
		# Granular lips yield under load. Blend the fine normal toward the
		# wider contact support so a single clod cannot tip the axle.
		n = n.lerp(sand.support(center.x, center.z), .72).normalized()
		var gap := ((center.y - floor_y) * n.y - float(w.radius)) / maxf(.45, n.dot(basis.y))
		var old: bool = w.contact
		w.contact = gap < sag and basis.y.dot(n) > .18
		var travel := .146 if quad else .162
		w.compression = clampf(-gap, -sag, travel)
		w.steer = steer if w.front else 0.
		var load := 0.
		var radius: float = w.radius
		var driven: bool = not w.front
		var engine := drive / (2. if quad else 1.) if driven else 0.
		var iw := 2.16 if quad else (1.42 if driven else .85)
		var wheel_drive := engine * radius
		var tire_push := 0.
		w.slip = 0.
		if w.contact:
			contacts += 1
			if w.front:
				fronts += 1
			var leg: Vector3 = arm + basis.y * w.compression
			var surface_v := v + spin.cross(leg)
			var norm_speed := surface_v.dot(n)
			worst_v = maxf(worst_v, -norm_speed)
			var progressive := 1. + .116 * maxf(0., -norm_speed - 2.)
			load = clampf(k * (sag + w.compression) - damper * norm_speed * progressive, 0., load_per * 25.)
			if gap < -travel:
				bump_stops.append([leg, n, -travel - gap])
			w.hit = center - n * radius + basis.y * w.compression
			surface += n
			# Friction ellipse combines braking/drive with cornering grip.
			var fwd := basis.z.rotated(basis.y, w.steer).slide(n).normalized()
			var left := n.cross(fwd)
			var along := surface_v.dot(fwd)
			var side := surface_v.dot(left)
			var slip: float = w.speed * radius - along
			var depth: float = maxf(0., -sand.offset(center.x, center.z))
			var trench := smoothstep(.004, .135, depth)
			if driven:
				rut_depth = maxf(rut_depth, depth)
			var mu := 1.20 - trench * .21
			if digging and driven:
				mu = .16
			elif breakout > .7 and driven:
				mu = minf(mu, .85)
			var lateral: float = -side * mass * (10.1 if quad else 9.1) / wheels.size()
			if driven:
				lateral *= 1. - drift * .79
			var traction := Vector2(slip * load_per * .57, lateral)
			traction = traction.limit_length(load * mu)
			tire_push = traction.x
			var rolling: float = clampf(along * 2., -1., 1.) * load * (.048 + .079 * trench)
			var tire_force := fwd * (tire_push - rolling) + left * traction.y
			force += n * load + tire_force
			moment += leg.cross(n * load) + (leg - n * radius * .53).cross(tire_force)
			w.slip = absf(slip) + absf(side) * 1.27
			skid = maxf(skid, absf(side))
			if load > 10. and (surface_v.length_squared() > .14 or w.slip > 1.):
				sand.imprint(
					w.hit,
					w.previous if old else w.hit,
					w.width,
					load / load_per,
					w.slip,
					dt,
					w.angle,
					radius,
					w.speed,
					Vector2(fwd.x, fwd.z),
					slip,
					side
				)
			w.previous = w.hit
		w.force = load
		w.speed = clampf(w.speed + (wheel_drive - tire_push * radius) * dt / iw, -46., 154.)
		var braking: float = brake * (480. if w.front else 340.) + (drift * 580. if driven else 0.)
		if digging and driven:
			braking = 0.
		w.speed = move_toward(w.speed, 0., dt * (braking + (.36 if absf(throttle) > .1 else 1.6)) / iw)
		w.angle = wrapf(w.angle + w.speed * dt, -PI, PI)
	grounded = contacts > 0
	var local := basis.transposed() * spin
	if grounded:
		if flying and air > .32:
			last_air = air
			last_distance = Vector2(p.x - jump_origin.x, p.z - jump_origin.z).length()
			best_air = maxf(best_air, air)
			last_peak = peak
			landing_time = 2.25
			launch_count += 1
			impact = clampf(worst_v / 11., .12, 1.)
		flying = false
		air = 0
		peak = 0
		# The rider balances the bike into a bend. The quad gets a softer anti-roll bar.
		var upright := Vector3.UP.lerp(surface.normalized(), .62 if quad else .28).normalized()
		var bank := asin(clampf(basis.x.dot(upright), -1., 1.))
		var aim: float = (-steer * minf(3.0, magnitude * .21) + roll * .18) * (.16 if quad else 1.)
		var balance: float = (
			clampf(aim - bank, -.76, .76) * (51. if quad else 76.) - local.z * (6.1 if quad else 10.9)
		)
		moment += basis.z * inertia.z * balance
		# Countersteering and rider weight shift. Reduced authority when sliding.
		var yaw_rate := steer * forward_speed / (1.28 if quad else 1.47)
		yaw_rate = clampf(yaw_rate, -1.77, 1.77)
		moment += basis.y * inertia.y * (yaw_rate - local.y) * (3.0 if quad else 4.6)
		moment += basis.x * inertia.x * (pitch_input * 4.2 - local.x * 1.55)
		# On a rear-only touchdown the rider counters the drive torque.
		# Pulling back intentionally releases the correction for wheelies.
		if fronts == 0 and not digging and breakout <= 0. and v.y < 2.:
			var rise := basis.z.dot(sand.support(p.x, p.z))
			var correction := clampf((rise - .085) * 19. - local.x * 3.2, 0., 12.)
			moment += (
				basis.x
				* inertia.x
				* correction
				* smoothstep(.03, .16, rise)
				* smoothstep(-.6, -.08, pitch_input)
			)
		# Lean the rider over the bars during the climb out. Let the rider
		# override this with nose-up input and release it once the front settles.
		if breakout > 0. and not digging:
			var lift := maxf(0., basis.z.dot(sand.support(p.x, p.z)) - .057)
			var counter := maxf(0., lift * 27. - local.x * 4.6)
			moment += (
				basis.x * inertia.x * counter * smoothstep(0., .7, breakout) * (1. + minf(0., pitch_input))
			)
	else:
		if not flying:
			jump_origin = p
			launch_direction = Vector3(v.x, 0, v.z).normalized()
			if launch_direction.is_zero_approx():
				launch_direction = Vector3(basis.z.x, 0, basis.z.z).normalized()
			flying = true
		air += dt
		peak = maxf(peak, p.y - sand.height(p.x, p.z) - com)
		# Rider input and reaction torque from accelerating or braking the rear axle.
		var control := .82 if quad else 1.
		var neutral := 1. - smoothstep(.06, .61, absf(pitch_input))
		var aim := clampf(-atan2(v.y, maxf(8., magnitude)) * .55, -.29, .26)
		var level := clampf(asin(clampf(basis.z.y, -1., 1.)) + aim, -.58, .58)
		var assist := neutral * (level * 13. - local.x * 4.3)
		moment += (
			basis.x
			* inertia.x
			* (pitch_input * 8.7 - throttle * .38 + brake * .76 - local.x * 1.16 + assist)
			* control
		)
		var twist: float = -turn * 4.8 - local.y * 1.4
		if air_assist:
			# Opt-in game steering changes the trajectory as well as the pose.
			# The launch frame stays horizontal through flips. Never add lift.
			var side := launch_direction.cross(Vector3.UP)
			var side_speed := v.dot(side)
			var desired := turn * (6.4 if quad else 7.7)
			var lateral := clampf((desired - side_speed) * 1.32, -7., 7.)
			force += side * mass * lateral * control
			force += launch_direction * mass * (1.55 * gas - 4.1 * stopping) * control
			var path := Vector3(v.x, 0, v.z).normalized()
			var twist_error := clampf(basis.z.cross(path).y, -1., 1.)
			twist = -turn * 6.2 + twist_error * 8.8 - local.y * 3.05
		moment += basis.y * inertia.y * twist * control
		moment += (
			basis.z
			* inertia.z
			* (roll * 7.6 - local.z * 1.31 - (1. - absf(roll)) * (local.z * 2.65 + basis.x.y * 8.1))
			* control
		)
	# Semi-implicit Newton–Euler step including the gyroscopic term in body coordinates.
	var acceleration: Vector3 = (basis.transposed() * moment - local.cross(inertia * local)) / inertia
	local = (local + acceleration * dt).limit_length(7.)
	spin = basis * local
	v += force * (dt / mass)
	# At full travel resolve the remaining normal speed as an inelastic
	# constraint. Distributing impulses over both axles avoids a pogo rebound.
	if bump_stops:
		for _iteration in 4:
			for hit in bump_stops:
				var arm: Vector3 = hit[0]
				var n: Vector3 = hit[1]
				var target := minf(.37, hit[2] * .09 / dt)
				var closing := target - (v + spin.cross(arm)).dot(n)
				if closing <= 0.:
					continue
				var axis := arm.cross(n)
				var angular := basis * ((basis.transposed() * axis) / inertia)
				var push := closing / (1. / mass + axis.dot(angular))
				v += n * (push / mass)
				spin += angular * push
	if spin.length_squared() > .000001:
		basis = (Basis(spin.normalized(), spin.length() * dt) * basis).orthonormalized()
	if digging:
		# Static front brake resists the drawbar pull. Suspension can still settle.
		v.x = 0.
		v.z = 0.
	p += v * dt
	total += dt * v.length()
	max_speed = maxf(max_speed, speed())
	var ground := sand.height(p.x, p.z)
	if p.y - ground < .8 and (basis.y.y < .05 or p.y - ground < .16):
		disabled = .83
		crash_count += 1
		v = Vector3.ZERO
		p.y = maxf(p.y, ground + .73)
	elif p.y - ground < .34:
		p.y = ground + .34
		v.y = maxf(v.y, 0.)


# Approximate each frame and its tyres as a longitudinal capsule. Resolve
# contact at the closest pair of axle segments so a glancing hit imparts yaw.
func collide(other) -> void:
	var delta: Vector3 = other.p - p
	if delta.length_squared() > 5.3:
		return
	var a := basis.z
	var b: Vector3 = other.basis.z
	var c := a.dot(b)
	var front := .515 if quad else .705
	var rear := .515 if other.quad else .705
	var first := .56 if quad else .335
	var second := .56 if other.quad else .335
	var length_a := a.dot(delta)
	var length_b := b.dot(delta)
	var u := length_a * .5
	if absf(c) < .9999:
		u = (length_a - c * length_b) / (1. - c * c)
	u = clampf(u, -front, front)
	var w := clampf(u * c - length_b, -rear, rear)
	u = clampf(length_a + w * c, -front, front)
	var between := delta + b * w - a * u
	var gap := between.length()
	var penetration := first + second - gap
	if penetration <= 0.:
		return
	var n := between / gap if gap > .0001 else Vector3.RIGHT
	var proportion: float = other.mass / (mass + other.mass)
	p -= n * penetration * proportion
	other.p += n * penetration * (1. - proportion)
	var arm_a := a * u + n * first
	var arm_b := b * w - n * second
	var relative: Vector3 = v + spin.cross(arm_a) - other.v - other.spin.cross(arm_b)
	var closing := relative.dot(n)
	if closing <= 0.:
		return
	var moment_a := arm_a.cross(n)
	var moment_b := arm_b.cross(n)
	var angular_a := basis * ((basis.transposed() * moment_a) / inertia)
	var angular_b: Vector3 = other.basis * ((other.basis.transposed() * moment_b) / other.inertia)
	var inverse_mass: float = (
		1. / mass + 1. / other.mass + moment_a.dot(angular_a) + moment_b.dot(angular_b)
	)
	var impulse := 1.14 * closing / inverse_mass
	v -= n * (impulse / mass)
	other.v += n * (impulse / other.mass)
	spin -= angular_a * impulse
	other.spin += angular_b * impulse
	if closing > 2.:
		var kick := minf(1., closing * .085)
		impact = maxf(impact, kick)
		other.impact = maxf(other.impact, kick)
