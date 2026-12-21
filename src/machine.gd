extends RefCounted
const Sand = preload("res://src/sand.gd")

# SI units. +Z is the nose, +X the rider's left. p is the sprung centre of mass.
const G := 9.81
const CRASH_TIME := 3.8
const MX := 0
const UTILITY := 1
const RAIL := 2
const TWIN := 3
const SITES := [
	Vector2(0, 0),
	Vector2(1130, 928),
	Vector2(-770, -1120),
	Vector2(-1990, 2106),
	Vector2(-5300, 7308),
	Vector2(44, 1148)
]
const PLACES := [
	"Launch Valley", "The Great Sea", "Razorback", "Crescent Basin", "High Divide", "Star Pass"
]
var sand: Sand
var kind: int
var quad: bool
var tire: int
var motor: int
var power: int
var suspension: int
var wheelbase: float
var pull: float
var watts: float
var gearing: float
var air_drag: float
var sag: float
var travel: float
var stiffness: float
var damping: float
var wheel_inertia: float
var body_reach: float
var body_radius: float
var stunt := ""
var lift := 0.
var touchdown := 0.
var crash_velocity := Vector3.ZERO
var crash_spin := Vector3.ZERO
var crash_yaw := 0.
var shell := PackedVector3Array()
var body_contact := Vector3.ZERO
var scrub_velocity := Vector3.ZERO
var side_load := 0.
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
	var roost := Vector3.ZERO
	var steer := 0.

	func _init(x: float, y: float, z: float, r: float, w: float):
		anchor = Vector3(x, y, z)
		radius = r
		width = w
		front = z > 0.


# Slots are tyres, motor, power map and suspension. The first two model IDs
# preserve the legacy bike / quad boolean used by older ride scripts.
func _init(terrain: Sand, model = MX, setup_values: Array = []):
	sand = terrain
	kind = clampi(int(model), MX, TWIN)
	quad = kind != MX
	var parts := [0, 0, 0, 0]
	for i in mini(4, setup_values.size()):
		parts[i] = clampi(int(setup_values[i]), 0, 2)
	tire = parts[0]
	motor = parts[1]
	power = parts[2]
	suspension = parts[3]
	mass = [184., 318., 535., 255.][kind]
	com = [.705, .59, .585, .535][kind]
	inertia = (
		mass
		* [
			Vector3(.37, .36, .186),
			Vector3(.36, .465, .258),
			Vector3(.82, 1.06, .485),
			Vector3(.323, .421, .24)
		][kind]
	)
	match kind:
		MX:
			_axle(0., .347, .728, .142)
			_axle(0., .34, -.742, .167)
		UTILITY:
			_axle(.455, .328, .735, .228)
			_axle(.44, .328, -.545, .26)
		RAIL:
			_axle(.78, .365, 1.18, .235)
			_axle(.795, .415, -1.06, .365)
		TWIN:
			_axle(.49, .272, .69, .185)
			_axle(.485, .28, -.6, .258)
	wheelbase = wheels.front().anchor.z - wheels.back().anchor.z
	body_reach = [.705, .515, .94, .535][kind]
	body_radius = [.335, .56, .867, .595][kind]
	wheel_inertia = [1.42, 2.16, 4.3, 1.37][kind]
	air_drag = [.342, .47, .635, .406][kind]
	# The torque motor pulls a shorter final drive. The taller high-rev
	# motor has less thrust off idle but a larger power budget at speed.
	var map: float = [1., .76, 1.175][power]
	pull = [8.6, 7.8, 10.4, 9.65][kind] * [1., 1.17, .905][motor] * map
	watts = [33800., 51000., 112000., 54800.][kind] * [1., .89, 1.205][motor] * map
	gearing = [1., 1., 1.12, .757][kind] * [1., 1.14, .906][motor]
	# Preserve ride height by changing spring preload with the spring rate.
	var share := mass / wheels.size()
	sag = [.115, .095, .17, .109][kind] * [1., 1.21, .82][suspension]
	travel = [.162, .146, .245, .138][kind] * [1., 1.09, .935][suspension]
	stiffness = share * G / sag
	damping = [1.46, 1.29, 1.64][suspension] * sqrt(stiffness * share)
	# Frame, controls and roll cage in chassis-local metres. The same
	# wheel centres used by the suspension provide the tyre contacts.
	var roof: float = [1.18, 1.10, 1.51, 1.02][kind]
	for side in [-1., 1.]:
		for end in [-1., 1.]:
			shell.append(Vector3(side * body_radius * .58, .23 - com, end * body_reach * .74))
			shell.append(Vector3(side * body_radius * .69, roof - com, end * body_reach * .5))


func _axle(track_half: float, radius: float, z: float, width: float):
	wheels.append(Tire.new(track_half, radius - com, z, radius, width))
	if track_half > 0.:
		wheels.append(Tire.new(-track_half, radius - com, z, radius, width))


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
	stunt = ""
	lift = 0.
	touchdown = 0.
	side_load = 0.
	body_contact = p
	scrub_velocity = Vector3.ZERO
	crash_spin = Vector3.ZERO
	crash_velocity = Vector3.ZERO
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
		w.roost = Vector3.ZERO
		w.slip = 0
		w.force = 0
		w.steer = 0


func recover() -> void:
	var yaw := crash_yaw if disabled > 0. else atan2(basis.z.x, basis.z.z)
	spawn(Vector2(p.x, p.z), yaw)


func speed() -> float:
	return v.length() * 3.6


func compression(i: int) -> float:
	return wheels[i].compression


# Controls are normalized, sampled at fixed ticks. Brake engages reverse near rest.
func step(
	dt: float, gas: float, stopping: float, turn: float, pitch: float, roll: float, slide: bool
) -> void:
	if disabled > 0.:
		_tumble(dt)
		disabled -= dt
		if disabled <= 0.:
			spawn(Vector2(p.x, p.z), crash_yaw)
		return
	# Hold the spawn on a slope until input or a collision breaks static rest.
	if parked:
		if (
			gas + stopping < .02
			and p.is_equal_approx(rest)
			and basis.y.y > .65
			and v.is_zero_approx()
		):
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
	var ratio: float = [.59, .53, .57, .555][kind]
	steer = lerpf(steer, -turn * ratio / (1. + magnitude * .059), 1. - exp(-dt * 9.))
	pitch_input = move_toward(pitch_input, pitch, dt * 5.)
	lean_input = move_toward(lean_input, roll, dt * 6.)
	tuck = lerpf(tuck, clampf(magnitude / 35. + pitch * .38, 0., 1.), dt * 6.)
	drift = move_toward(drift, 1. if slide else 0., dt * 6.)
	impact = maxf(0., impact - dt * 2.55)
	landing_time = maxf(0., landing_time - dt)
	var axle_rate: float = absf(wheels.back().speed)
	if quad:
		axle_rate = (axle_rate + absf(wheels[-2].speed)) * .5
	var drive_rpm := axle_rate * gearing * [0., 347., 242., 179., 133., 102., 82.][gear] as float
	if gear_wait <= 0. and grounded:
		if drive_rpm > 8750. and gear < 6:
			gear += 1
			gear_wait = .19
		elif drive_rpm < 4620. and gear > 1:
			gear -= 1
			gear_wait = .17
	rpm = lerpf(
		rpm,
		clampf(maxf(1400. + absf(throttle) * 2070., drive_rpm), 1400., 10300.),
		minf(1., dt * 13.)
	)
	var drive := throttle * minf(mass * pull, watts / maxf(magnitude, 2.))
	# Cut ignition at the limiter. An unloaded axle should not accelerate
	# indefinitely just because the rider holds the throttle in a jump.
	drive *= 1. - smoothstep(9330., 10250., drive_rpm)
	drive *= .64 if gear_wait > .11 else 1.
	if reverse:
		drive *= clampf(.76 + forward_speed * .105, 0., .72)
	var force := Vector3.DOWN * mass * G - v * v.length() * air_drag
	var moment := Vector3.ZERO
	var load_per := mass * G / wheels.size()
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
						sand.height(center.x + dx, center.z + dz),
						sand.height(center.x - dx, center.z - dz)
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
		w.compression = clampf(-gap, -sag, travel)
		w.steer = steer if w.front else 0.
		var load := 0.
		var radius: float = w.radius
		var driven: bool = not w.front
		var engine := drive / (2. if quad else 1.) if driven else 0.
		var iw := wheel_inertia if driven or quad else .85
		var wheel_drive := engine * radius
		var tire_push := 0.
		w.roost = Vector3.ZERO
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
			load = clampf(
				stiffness * (sag + w.compression) - damping * norm_speed * progressive,
				0.,
				load_per * 25.
			)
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
			var bite := .57
			var resistance := .048 + .079 * trench
			var side_grip := 1.
			var shear := 1.
			# Paddles scoop more loose sand under power but scrub sideways.
			# The round hardpack profile rolls easily and resists a drift.
			if tire == 1:
				if driven:
					mu += .19 + .085 * trench
					bite = .91
					shear = 1.44
					resistance += .019
					side_grip = .73
				else:
					side_grip = 1.09
			elif tire == 2:
				mu -= .128 + .078 * trench
				bite = .47
				resistance *= .76
				side_grip = 1.16
				shear = .81
			if digging and driven:
				mu = .16
			elif breakout > .7 and driven:
				mu = minf(mu, .85)
			var lateral: float = -side * side_grip * mass * (10.1 if quad else 9.1) / wheels.size()
			if driven:
				lateral *= 1. - drift * .79
			var traction := Vector2(slip * load_per * bite, lateral)
			var budget := load * mu
			# The performance drivetrain can saturate the rear tyres at
			# launch. Preserve some cornering grip for directional stability.
			if driven and (kind == RAIL or kind == TWIN):
				traction.y = clampf(lateral, -.83 * budget, .83 * budget)
				var spare := sqrt(maxf(0., budget * budget - traction.y * traction.y))
				traction.x = clampf(traction.x, -spare, spare)
			else:
				traction = traction.limit_length(budget)
			tire_push = traction.x
			var rolling: float = clampf(along * 2., -1., 1.) * load * resistance
			var tire_force := fwd * (tire_push - rolling) + left * traction.y
			force += n * load + tire_force
			moment += leg.cross(n * load) + (leg - n * radius * .53).cross(tire_force)
			w.slip = absf(slip) + absf(side) * 1.27
			skid = maxf(skid, absf(side))
			if load > 10. and (surface_v.length_squared() > .14 or w.slip > 1.):
				w.roost = sand.imprint(
					w.hit,
					w.previous if old else w.hit,
					w.width,
					load / load_per * shear,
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
		if kind == RAIL:
			braking *= 1.97
		elif kind == TWIN:
			braking *= .76
		if digging and driven:
			braking = 0.
		w.speed = move_toward(
			w.speed, 0., dt * (braking + (.36 if absf(throttle) > .1 else 1.6)) / iw
		)
		w.angle = wrapf(w.angle + w.speed * dt, -PI, PI)
	grounded = contacts > 0
	stunt = ""
	touchdown = maxf(0., touchdown - dt)
	var local := basis.transposed() * spin
	if grounded:
		if flying and air > .32:
			var up := surface.normalized()
			var tilt := basis.y.dot(up)
			var sideways := absf(v.dot(basis.x))
			if worst_v > 5. and (tilt < .56 or sideways > 12.5):
				_crash(v, spin)
				return
			touchdown = .24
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
		# A lateral slide can catch the outside tyre. Demand sustained
		# slip and opposite lean at speed; gentle carving remains safe.
		var crossed := absf(v.dot(basis.x)) > 5.4 and v.length() > 11.
		var high_side := kind != RAIL and crossed and absf(turn) > .72 and turn * lean_input < -.57
		side_load = move_toward(side_load, 1. if high_side else 0., dt * (4. if high_side else 6.))
		if side_load > .96:
			_crash(v, spin)
			return
		# The rider balances the bike into a bend. The quad gets a softer anti-roll bar.
		var upright := Vector3.UP.lerp(surface.normalized(), .62 if quad else .28).normalized()
		var bank := asin(clampf(basis.x.dot(upright), -1., 1.))
		var aim: float = (-steer * minf(3.0, magnitude * .21) + roll * .18) * (.16 if quad else 1.)
		var balance: float = (
			clampf(aim - bank, -.76, .76) * (51. if quad else 76.)
			- local.z * (6.1 if quad else 10.9)
		)
		moment += basis.z * inertia.z * balance
		# Countersteering and rider weight shift. Reduced authority when sliding.
		var yaw_rate := steer * forward_speed / wheelbase
		yaw_rate = clampf(yaw_rate, -1.77, 1.77)
		moment += (
			basis.y
			* inertia.y
			* (yaw_rate - local.y)
			* (5.2 if kind == RAIL else (3.0 if quad else 4.6))
		)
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
			var lip := maxf(0., basis.z.dot(sand.support(p.x, p.z)) - .057)
			var counter := maxf(0., lip * 27. - local.x * 4.6)
			moment += (
				basis.x
				* inertia.x
				* counter
				* smoothstep(0., .7, breakout)
				* (1. + minf(0., pitch_input))
			)
		# Use the loaded axle as a pivot. A bounded rider torque controls
		# pitch relative to the slope, never setting the transform or adding lift.
		var incline := asin(clampf(basis.z.dot(surface.normalized()), -1., 1.))
		var target := 0.
		if kind != RAIL and not digging and touchdown <= 0. and forward_speed > .55:
			if contacts > fronts and throttle > .29 and brake < .18 and pitch_input < -.27:
				var effort := smoothstep(.27, .98, -pitch_input) * smoothstep(.3, .87, throttle)
				target = (.525 if quad else .665) * effort
			elif fronts and brake > .32 and pitch_input > .26:
				var effort := smoothstep(.26, .98, pitch_input) * smoothstep(.32, .93, brake)
				target = -(.425 if quad else .55) * effort * smoothstep(.7, 4.6, forward_speed)
		if absf(target) > .02 or absf(lift) > .01:
			lift = move_toward(lift, target, dt * 1.72)
			var command := clampf((incline - lift) * 54. - local.x * 10.5, -10.5, 10.5)
			var correction := command - moment.dot(basis.x) / inertia.x
			moment += basis.x * inertia.x * clampf(correction, -27., 27.)
			if fronts == 0 and incline > .224:
				stunt = "Wheelie"
			elif fronts == contacts and incline < -.25:
				stunt = "Stoppie"
	else:
		lift = 0.
		side_load = 0.
		if not flying:
			jump_origin = p
			launch_direction = Vector3(v.x, 0, v.z).normalized()
			if launch_direction.is_zero_approx():
				launch_direction = Vector3(basis.z.x, 0, basis.z.z).normalized()
			flying = true
		air += dt
		peak = maxf(peak, p.y - sand.height(p.x, p.z) - com)
		# Rider input and reaction torque from accelerating or braking the rear axle.
		var control: float = [1., .82, .545, .94][kind]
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
	# Keep the incoming momentum for ejection before a bump stop or
	# normal impulse has absorbed the impact.
	var incoming := v
	var incoming_spin := spin
	# Semi-implicit Newton–Euler step including the gyroscopic term in body coordinates.
	var acceleration: Vector3 = (
		(basis.transposed() * moment - local.cross(inertia * local)) / inertia
	)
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
	var clearance := p.y - ground
	if clearance < 1.1 and (basis.y.y < .12 or clearance < .16):
		_crash(incoming, incoming_spin)
	elif clearance < .34:
		p.y = ground + .34
		v.y = maxf(v.y, 0.)


# Approximate each frame and its tyres as a longitudinal capsule. Resolve
# contact at the closest pair of axle segments so a glancing hit imparts yaw.
func collide(other) -> void:
	var delta: Vector3 = other.p - p
	if disabled > 0. or other.disabled > 0.:
		return
	var reach: float = body_reach + other.body_reach + body_radius + other.body_radius
	if delta.length_squared() > reach * reach:
		return
	var a := basis.z
	var b: Vector3 = other.basis.z
	var c := a.dot(b)
	var front := body_reach
	var rear: float = other.body_reach
	var first := body_radius
	var second: float = other.body_radius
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
	var incoming := v
	var other_incoming: Vector3 = other.v
	var incoming_spin := spin
	var other_spin: Vector3 = other.spin
	var impulse := 1.14 * closing / inverse_mass
	v -= n * (impulse / mass)
	other.v += n * (impulse / other.mass)
	spin -= angular_a * impulse
	other.spin += angular_b * impulse
	if closing > 2.:
		var kick := minf(1., closing * .085)
		impact = maxf(impact, kick)
		other.impact = maxf(other.impact, kick)
	if impulse > mass * 11.:
		_crash(incoming, incoming_spin)
	if impulse > other.mass * 11.:
		other._crash(other_incoming, other_spin)


func _crash(incoming: Vector3, rotation: Vector3):
	if disabled > 0.:
		return
	crash_count += 1
	crash_velocity = incoming
	crash_spin = rotation
	var line := Vector2(incoming.x, incoming.z)
	if line.length() > 3. and incoming.dot(basis.z) < 0.:
		crash_yaw = atan2(incoming.x, incoming.z)
	else:
		crash_yaw = atan2(basis.z.x, basis.z.z)
	disabled = CRASH_TIME
	parked = false
	stunt = ""
	lift = 0.
	impact = 1.
	digging = false
	flying = false
	skid = 0.
	air = 0.
	throttle = 0.
	brake = 0.
	for w in wheels:
		w.contact = false
		w.roost = Vector3.ZERO
		w.slip = 0.
		w.force = 0.


# Continue the loose chassis as a rigid body. Contacts dissipate energy
# at the actual lever arm, so a bar or cage digging in produces a tumble.
func _tumble(dt: float):
	v.y -= G * dt
	v *= 1. - air_drag * v.length() * dt / mass
	rpm = move_toward(rpm, 1100., dt * 9000.)
	impact = maxf(0., impact - dt * 2.55)
	var contacts := []
	for local_point in shell:
		_add_contact(contacts, basis * local_point)
	for w in wheels:
		w.compression = move_toward(w.compression, 0., dt * 1.2)
		w.speed = move_toward(w.speed, 0., dt * 54.)
		w.angle = wrapf(w.angle + w.speed * dt, -PI, PI)
		var center: Vector3 = basis * (w.anchor + Vector3.UP * w.compression)
		var n := sand.support(p.x + center.x, p.z + center.z)
		var down := -n.slide(basis.x).normalized()
		var rim: Vector3 = basis.x * signf(n.dot(basis.x)) * w.width * .5
		_add_contact(contacts, center + down * w.radius - rim)
	scrub_velocity = Vector3.ZERO
	var impulses := Vector3.ZERO
	for hit in contacts:
		var velocity := v + spin.cross(hit[0])
		if velocity.length_squared() > scrub_velocity.length_squared():
			scrub_velocity = velocity
			body_contact = p + hit[0]
	for iteration in 3:
		for hit in contacts:
			var arm: Vector3 = hit[0]
			var normal: Vector3 = hit[1]
			var velocity := v + spin.cross(arm)
			var closing := minf(.41, .125 * hit[2] / dt) - velocity.dot(normal)
			if closing <= 0.:
				continue
			var axis := _angular_response(arm, normal)
			var impulse := closing / (1. / mass + axis.dot(arm.cross(normal)))
			impulses += normal * (impulse / mass)
			v += normal * (impulse / mass)
			spin += axis * impulse
			var slide := (v + spin.cross(arm)).slide(normal)
			var tangent := slide.normalized()
			axis = _angular_response(arm, tangent)
			var friction := minf(
				.72 * impulse, slide.length() / (1. / mass + axis.dot(arm.cross(tangent)))
			)
			v -= tangent * (friction / mass)
			spin -= axis * friction
	# A bar, axle or roof ploughing into loose sand transfers momentum to
	# the bed. Scale rebound loss by the normal impulse, including the
	# rotation that would otherwise launch the opposite end of the frame.
	if not impulses.is_zero_approx():
		var n := impulses.normalized()
		var shock := impulses.length()
		v -= n * maxf(0., v.dot(n)) * (1. - exp(-.265 * shock))
		spin *= exp(-.059 * shock)
		var slide_speed := scrub_velocity.length()
		if slide_speed > 1.5:
			var from := body_contact - scrub_velocity.slide(n) * dt
			sand.imprint(body_contact, from, .2, .65, minf(5., slide_speed * .5), dt)
	p += v * dt
	spin = spin.limit_length(12.) * (1. - dt * (1.5 if contacts else .09))
	if spin.length_squared() > .000001:
		basis = (Basis(spin.normalized(), spin.length() * dt) * basis).orthonormalized()


func _angular_response(arm: Vector3, direction: Vector3) -> Vector3:
	return basis * ((basis.transposed() * arm.cross(direction)) / inertia)


func _add_contact(contacts: Array, arm: Vector3):
	var pos := p + arm
	var depth := sand.height(pos.x, pos.z) - pos.y
	if depth >= -.005:
		var n := sand.normal(pos.x, pos.z)
		contacts.append([arm, n, maxf(0., depth * n.y)])
