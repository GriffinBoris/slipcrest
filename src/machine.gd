extends RefCounted
const Sand = preload("res://src/sand.gd")

# SI units. +Z is the nose, +X the rider's left. p is the sprung centre of mass.
const G := 9.81
const RPM_PER_RAD := 60. / TAU
const IDLE := 1400. / RPM_PER_RAD
# Combined gearbox and final drive. 120 Hz simulation uses rad/s internally.
const RATIOS := [0., 29.5, 20.35, 14.42, 10.65, 8.04, 6.27]
# Wider spread for the high-output rail, UTV and truck. Shorter low
# gears carry the extra load of moving sand. Sixth stays unchanged.
const WIDE_RATIOS := [0., 38., 26.5, 17., 11.8, 8.7, 6.27]
# Save-compatible indices. Each motor changes the rotating assembly, torque
# peak and final drive. A map selects output, throttle rise and launch slip.
enum Motor { STOCK, TORQUE, HIGH_REV, BIG_BORE, RACE_BUILD }
enum Power { STANDARD, MELLOW, RACE, HOLESHOT, UNLIMITED }
const PART_COUNTS := [3, 5, 5, 3, 3]
const RATED_WATTS := [67800., 99000., 222000., 111500., 246000., 566400.]
const DRAWBAR := [12.72, 11.44, 14.51, 13.66, 13.65, 13.05]
const CRASH_TIME := 3.8
const MX := 0
const UTILITY := 1
const RAIL := 2
const TWIN := 3
const UTV := 4
const TRUCK := 5
const SITES := [
	Vector2(0, 0),
	Vector2(1130, 928),
	Vector2(-828, -1104),
	Vector2(-1990, 2106),
	Vector2(-5216, 7240),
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
var pressure: int
var footprint: float
var contact_area: float
var bogged := false
var bog_level := 0.
var settled_demand := 0.
var spinup := 0.
var climb_load := 0.
var front_hold := 0.
var tow_load := 0.
var engine_omega := IDLE
var boost := 0.
var induction := 0
var paddle := 1.
var coupling := 0.
var bump_rate := 1.
var rebound_rate := 1.
var livery := 0
var wear := false
var cutout := 0.
var kick := 0.
var clutch_held := false
var damage := 0.
var temperature := 75.
var manual := false
var clutch_pressed := false
var clutch := 0.
var engine_inertia: float
var shaft_torque := 0.
var wheel_reaction := 0.
var wheelbase: float
var pull: float
var watts: float
var ratios := RATIOS
var gearing: float
var throttle_rate: float
var torque_peak: float
var launch_slip: float
var air_drag: float
var sag: float
var travel: float
var stiffness: float
var damping: float
var wheel_inertia: float
var body_reach: float
var body_radius: float
var stunt := ""
var stoppie := 0.
var rear_balance := false
var air_hold := Vector2.ZERO
var air_carve := 0.
var touchdown := 0.
var landing_slide := 0.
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
var bar_input := 0.
var throttle := 0.
var brake := 0.
var tuck := 0.
var drift := 0.
var slide_control := 0.
var powerslide := 0.
var power_oversteer := 0.
var slip_angle := 0.
var pivot := 0.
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
var predicting := false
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
# Front brake anchor for a standing burnout. Kept in the shared rider pose.
# This constrains the chassis only. Every wheel uses the same sand solver.
var digging := false
var rut_depth := 0.
var rut_gauge := 0.
var sand_work := 0.
var dust_load := 0.
var surface_pulse := 0.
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
	var shear := 0.
	var hit := Vector3.ZERO
	var previous := Vector3.ZERO
	var roost := Vector3.ZERO
	var sink := 0.
	var loose := 0.
	var moisture := 0.
	var lateral_slip := 0.
	var plow := 0.
	var grit := 0.
	var sidewall := 0.
	var bend := 0.
	var tread_loss := 0.
	var caught := 0.
	var side_force := 0.
	var strike := 0.
	var steer := 0.

	func _init(x: float, y: float, z: float, r: float, w: float):
		anchor = Vector3(x, y, z)
		radius = r
		width = w
		front = z > 0.


# Slots are tyres, motor, power map, suspension and inflation. The first two model IDs
# preserve the legacy bike / quad boolean used by older ride scripts.
func _init(terrain: Sand, model = MX, setup_values: Array = []):
	sand = terrain
	kind = clampi(int(model), MX, TRUCK)
	quad = kind != MX
	var parts := [0, 0, 0, 0, 0]
	for i in mini(parts.size(), setup_values.size()):
		parts[i] = clampi(int(setup_values[i]), 0, PART_COUNTS[i] - 1)
	tire = parts[0]
	motor = parts[1]
	power = parts[2]
	ratios = WIDE_RATIOS if power == Power.UNLIMITED and caged() else RATIOS
	suspension = parts[3]
	pressure = parts[4]
	footprint = [1., 1.14, .91][pressure]
	contact_area = [1., 1.42, .78][pressure]
	engine_inertia = [.016, .031, .063, .018, .094, .206][kind] * [1., 1.27, .82, 1.14, .89][motor]
	mass = [184., 318., 535., 255., 746., 1950.][kind]
	com = [.705, .59, .585, .535, .683, .859][kind]
	inertia = (
		mass
		* [
			Vector3(.37, .36, .186),
			Vector3(.36, .465, .258),
			Vector3(.82, 1.06, .485),
			Vector3(.323, .421, .24),
			Vector3(1.04, 1.22, .61),
			Vector3(1.61, 2.03, .84)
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
		UTV:
			_axle(.813, .391, 1.27, .276)
			_axle(.81, .405, -1.22, .318)
		TRUCK:
			_axle(1.01, .477, 1.53, .352)
			_axle(1.005, .477, -1.6, .365)
	wheelbase = wheels.front().anchor.z - wheels.back().anchor.z
	body_reach = [.705, .515, .94, .535, .775, 1.241][kind]
	body_radius = [.335, .56, .867, .595, .91, 1.109][kind]
	wheel_inertia = [1.42, 2.16, 4.3, 1.37, 5.08, 14.85][kind]
	air_drag = [.295, .422, .586, .369, .691, .957][kind]
	# Big bore has a broad low-end torque curve. The race motor trades
	# some starting thrust for a lighter rotor and taller top gear.
	torque_peak = [645., 578., 726., 545., 687.][motor]
	pull = DRAWBAR[kind] * [1., 1.17, .905, 1.31, 1.16][motor] * [1., .735, 1.18, 1.33, 1.26][power]
	watts = RATED_WATTS[kind] * [1., .89, 1.205, 1.19, 1.42][motor] * [1., .735, 1.24, 1.18, 1.51][power]
	gearing = (
		[1., 1.005, 1.07, .775, 1.12, 1.18][kind]
		* [1., 1.14, .906, 1.033, .947][motor]
		* [1., 1.08, .899, 1.116, .908][power]
	)
	throttle_rate = [7.4, 3.7, 9.2, 13.6, 11.1][power]
	launch_slip = [5.52, 3.44, 4.12, 2.93, 4.57][power]
	# Preserve ride height by changing spring preload with the spring rate.
	var share := mass / wheels.size()
	sag = [.115, .095, .17, .109, .174, .212][kind] * [1., 1.21, .82][suspension]
	travel = [.162, .146, .245, .138, .227, .315][kind] * [1., 1.09, .935][suspension]
	stiffness = share * G / sag
	damping = [1.46, 1.29, 1.64][suspension] * sqrt(stiffness * share)
	# Frame, controls and roll cage in chassis-local metres. The same
	# wheel centres used by the suspension provide the tyre contacts.
	var roof: float = [1.18, 1.10, 1.51, 1.02, 1.835, 2.01][kind]
	for side in [-1., 1.]:
		for end in [-1., 1.]:
			shell.append(Vector3(side * body_radius * .58, .23 - com, end * body_reach * .74))
			shell.append(Vector3(side * body_radius * .69, roof - com, end * body_reach * .5))


# Applied once, before the first spawn. All multipliers are relative to
# this model's five base components. A recovery keeps the selected parts.
func equip(options: Array):
	induction = options[0]
	var scale_power: float = [1., 1.32, 1.21][induction]
	watts *= scale_power
	pull *= sqrt(scale_power)
	gearing *= [1., 1.19, .854][options[1]]
	coupling = [0., 10., 68.][options[2]] if quad else 0.
	bump_rate = [1., .82, 1.21][options[3]]
	rebound_rate = [1., .79, 1.24][options[4]]
	if tire == 1:
		paddle = [1., .82, 1.25][options[5]]
	wear = bool(options[6])
	livery = options[7]


func crank_torque(omega: float) -> float:
	var band := clampf(omega / torque_peak, .0, 1.)
	return watts * (.79 + .21 * band * (2. - band)) / maxf(omega, torque_peak)


func delivery(pressure_ratio: float) -> float:
	if induction == 2:
		return .925 + .075 * pressure_ratio
	if induction == 1:
		return .727 + .273 * pressure_ratio
	return .745 + .255 * pressure_ratio if kind == UTV else 1.


# Predicted steady-state crank output, before clutch, gearing and tire loss.
func dyno(revs: float) -> Vector2:
	var omega := revs / RPM_PER_RAD
	var pressure_ratio := smoothstep(1800., 5100., revs)
	if induction == 2:
		pressure_ratio = smoothstep(800., 3000., revs)
	var torque := crank_torque(omega) * delivery(pressure_ratio) * (1. - smoothstep(9330.,10250.,revs))
	return Vector2(torque * omega / 745.7, torque * .737562)


func service():
	cutout = 0.
	for w in wheels:
		w.bend = 0.
		w.tread_loss = 0.
	temperature = 75.
	damage = 0.


func caged() -> bool:
	return kind == RAIL or kind == UTV or kind == TRUCK


func _axle(track_half: float, radius: float, z: float, width: float):
	wheels.append(Tire.new(track_half, radius - com, z, radius, width))
	if track_half > 0.:
		wheels.append(Tire.new(-track_half, radius - com, z, radius, width))


func spawn(pos: Vector2, yaw := 0.) -> void:
	var n := sand.normal(pos.x, pos.y)
	var left := n.cross(Basis(Vector3.UP, yaw).z).normalized()
	basis = Basis(left, n, left.cross(n))
	p = Vector3(pos.x, sand.height(pos.x, pos.y), pos.y) + n * com
	# A parked machine can straddle a sharp brink. If the centre sample
	# leaves every suspension drooping, seat the chassis across the tires.
	var top := -INF
	var bottom := INF
	for wheel: Tire in wheels:
		var foot := p + basis * (wheel.anchor - Vector3.UP * wheel.radius)
		var rise := sand.height(foot.x, foot.z) - foot.y
		top = maxf(top, rise)
		bottom = minf(bottom, rise)
	if top < -.68 * sag and bottom < -sag:
		p.y += maxf(top - (travel - sag) * .78, maxf((top + bottom) * .5, -com * .39))
	v = Vector3.ZERO
	spin = v
	grounded = true
	rest = p
	breakout = 0.
	digging = false
	rut_depth = 0.
	rut_gauge = 0.
	bogged = false
	bog_level = 0.
	settled_demand = 0.
	spinup = 0.
	climb_load = 0.
	front_hold = 0.
	tow_load = 0.
	clutch_pressed = false
	clutch_held = false
	boost = 0.
	clutch = 0.
	engine_omega = IDLE
	shaft_torque = 0.
	wheel_reaction = 0.
	sand_work = 0.
	surface_pulse = 0.
	parked = true
	air = 0
	peak = 0
	impact = 0
	disabled = 0
	stunt = ""
	stoppie = 0.
	rear_balance = false
	air_hold = Vector2.ZERO
	air_carve = 0.
	touchdown = 0.
	landing_slide = 0.
	side_load = 0.
	body_contact = p
	scrub_velocity = Vector3.ZERO
	crash_spin = Vector3.ZERO
	crash_velocity = Vector3.ZERO
	steer = 0
	bar_input = 0.
	rpm = 1400
	flying = false
	landing_time = 0
	gear = 1
	gear_wait = 0
	throttle = 0.
	brake = 0.
	drift = 0.
	slide_control = 0.
	powerslide = 0.
	power_oversteer = 0.
	slip_angle = 0.
	pivot = 0.
	tuck = 0.
	skid = 0.
	lean_input = 0.
	pitch_input = 0.
	for w in wheels:
		w.contact = false
		w.compression = 0
		w.speed = 0
		w.roost = Vector3.ZERO
		w.slip = 0.
		w.shear = 0.
		w.sink = 0.
		w.loose = 0.
		w.moisture = 0.
		w.plow = 0.
		w.caught = 0.
		w.lateral_slip = 0.
		w.side_force = 0.
		w.strike = 0.
		w.force = 0
		w.sidewall = 0.
		w.steer = 0


# Prepare a rescue exercise without fast-forwarding the other rider. Two
# overlapping cones use their deepest surface. Put their combined volume in
# a tapered bank behind the axle and leave old cuts outside the pit intact.
func bury_for_rescue() -> void:
	if bogged:
		return
	var rear: Tire = wheels.back()
	var track := absf(rear.anchor.x)
	var center := p + basis * Vector3(0., rear.anchor.y, rear.anchor.z)
	var origin := Vector2(center.x, center.z)
	var line := Vector2(basis.z.x, basis.z.z).normalized()
	var side := Vector2(line.y, -line.x)
	var depth := minf(.44, rear.radius * 1.28)
	var fill := 0.
	var amount := 0.
	var bank := {}
	var first := Vector2i((origin / Sand.PITCH).round())
	var extent := ceili((2.55 + track) / Sand.PITCH)
	for iz in range(-extent, extent + 1):
		for ix in range(-extent, extent + 1):
			var key := first + Vector2i(ix, iz)
			var offset := Vector2(key) * Sand.PITCH - origin
			var a := offset.dot(line)
			var b := absf(offset.dot(side)) - track
			var target := -depth + maxf(0., Vector2(a, b).length() - .15) * .59
			if target < 0.:
				var cut := maxf(0., sand.pixel(key.x, key.y) - target)
				sand.add(key, -cut)
				amount += cut
			var weight := 1. - smoothstep(.13, .93, Vector2(a + 1.53, b).length())
			if weight > 0.:
				bank[key] = weight
				fill += weight
	for key in bank:
		sand.add(key, amount * bank[key] / fill)
	basis *= Basis(Vector3.RIGHT, -asin(depth / wheelbase))
	p.y -= depth * wheels.front().anchor.z / wheelbase
	rest = p
	rut_depth = depth
	bog_level = 1.
	bogged = true
	breakout = 1.85
	parked = false


func recover() -> void:
	var yaw := crash_yaw if disabled > 0. else atan2(basis.z.x, basis.z.z)
	spawn(Vector2(p.x, p.z), yaw)


func speed() -> float:
	return v.length() * 3.6


func compression(i: int) -> float:
	return wheels[i].compression


# Shift one ratio at a time, protecting the rotor from a mechanical
# over-rev if a low gear is requested at high road or wheel speed.
func shift(direction: int) -> bool:
	if not manual or disabled > 0. or gear_wait > 0. or absi(direction) != 1:
		return false
	var selected := gear + direction
	if selected < 1 or selected >= ratios.size():
		return false
	var axle := maxf(absf(_axle_rate()), absf(v.dot(basis.z)) / wheels.back().radius)
	if direction < 0 and axle * ratios[selected] * gearing * RPM_PER_RAD > 10250.:
		return false
	gear = selected
	gear_wait = .145 if direction > 0 else .115
	return true


func _axle_rate() -> float:
	var axle: float = wheels.back().speed
	return (axle + wheels[-2].speed) * .5 if quad else axle


# Only filter the display. Replayed prediction ticks must not advance it.
func sample_rut(dt: float):
	rut_gauge = lerpf(rut_gauge, rut_depth, 1. - exp(-dt * 8.))


# Apply combustion torque to the engine rotor, then solve a friction clutch
# between that rotor and the rear axle. Limit the transmitted impulse both by
# the clutch plates and the impulse that would exactly synchronize the shafts.
func _drive(dt: float, forward_speed: float, reverse: bool, corner_load: float) -> float:
	var axle := _axle_rate()
	var radius: float = wheels.back().radius
	var slip := axle * radius - forward_speed
	var ratio: float = ratios[gear] * gearing
	var axle_rpm := absf(axle * ratio) * RPM_PER_RAD
	if not manual and not clutch_pressed and gear_wait <= 0. and grounded:
		# A spinning axle can hit redline at walking speed. Keep the
		# short ratios until the vehicle catches up to its wheels.
		if axle_rpm > 8750. and gear < 6 and (gear < 3 or slip < 13.):
			gear += 1
			gear_wait = .155
		elif axle_rpm < 4620. and gear > 1:
			gear -= 1
			gear_wait = .145
		ratio = ratios[gear] * gearing
	var demand := absf(throttle)
	var launch := smoothstep(.0, .22, demand)
	# Separate the clutch under overrun and ease it during a shift.
	var shift_load := 1. - .36 * smoothstep(.075, .125, gear_wait)
	var overrun := manual and throttle <= .01 and forward_speed > 1. and axle_rpm > 2480.
	if overrun:
		launch = smoothstep(2480., 3900., axle_rpm)
	clutch = 0. if clutch_pressed else move_toward(clutch, launch * shift_load, dt * 15.)
	var reverse_limit := clampf(.76 + forward_speed * .105, 0., .72) if reverse else 1.
	var coupled := axle * (1. if overrun else signf(throttle)) * ratio
	var capacity := crank_torque(engine_omega)
	var torque_limit := mass * pull * radius / ratio
	# Spare full-load output feeds the axle, including the energy lost
	# churning the hill. Never add speed directly to the chassis.
	if grounded and not digging and drift < .05 and brake < .1 and not clutch_pressed:
		var reserve := smoothstep(.67, .99, throttle)
		capacity *= 1. + .14 * reserve + .32 * climb_load
		torque_limit *= 1. + .04 * reserve + .18 * climb_load
	if not quad:
		# Meter the MX's surge when climbing a firm grade or lifting.
		# Holding the bars back can still roll the bike over.
		var grade := smoothstep(.19, .42, basis.z.y) * smoothstep(6., 20., forward_speed)
		var hard := (1. - smoothstep(.15, .61, wheels.back().loose)) * grade
		var load_cut := 1. - .26 * maxf(hard, float(rear_balance))
		capacity *= load_cut
		torque_limit *= load_cut
	if kind == UTV or induction:
		# Normalized manifold pressure builds with exhaust flow under
		# load. A shift retains compressor inertia while a fully lifted
		# throttle vents pressure through the bypass valve.
		var exhaust := demand * smoothstep(1800., 5100., rpm)
		var target_pressure := exhaust * (.18 + .82 * clutch)
		var response := 5.7 if target_pressure > boost else (9.1 if demand < .18 else 3.4)
		if induction == 2:
			target_pressure = demand * smoothstep(800., 3000., rpm)
			response = 28.
		boost = lerpf(boost, target_pressure, 1. - exp(-dt * response))
		var output := delivery(boost)
		capacity *= output
		torque_limit *= output
	if wear:
		var reduce := 0. if cutout>0. else 1. - .36 * smoothstep(113., 142., temperature) - damage * .38
		capacity *= reduce
		torque_limit *= reduce
	var rpm_target := maxf(coupled + 155. * demand, IDLE + demand * 320.)
	if clutch_pressed:
		rpm_target = IDLE + demand * 925.
	var requested := demand * torque_limit * reverse_limit * 1.04
	# Meter combustion against excess driven-wheel slip. Keep enough bite
	# to clear the sand, while avoiding a runaway upshift on the spot.
	# Release the governor for burnout, drifting and wheelie control.
	if throttle > .05 and grounded and not digging and drift < .05 and pitch_input > -.28:
		var loose: float = wheels.back().loose
		var bite := smoothstep(.13, .64, loose)
		var target := launch_slip + .059 * maxf(0., forward_speed)
		# The firmer the bed, the less slip needed to transfer thrust.
		target *= .54 + .46 * bite
		target += maxf(8. * spinup, 1.3 * climb_load) + 14. * front_hold + 7.6 * corner_load
		# Let the tread catch up as the chassis builds climbing speed.
		target -= .36 * climb_load * (1. - spinup) * smoothstep(20., 30., forward_speed)
		var cut := clampf(1. - 4.25 / pull, .63, .89)
		requested *= 1. - cut * smoothstep(target, target + 3.9, slip)
	# The automatic throttle blips on downshifts and closes on upshifts.
	var trim := (rpm_target - engine_omega) * engine_inertia * 14.
	var burn := clampf(requested + trim, 0., capacity * demand)
	burn *= 1. - smoothstep(9330., 10250., rpm)
	var friction := (engine_omega - IDLE) * engine_inertia * (.35 + 3.85 * (1. - demand))
	engine_omega += (burn - friction) * dt / engine_inertia
	var axle_inertia := wheel_inertia * (2. if quad else 1.)
	var inverse := 1. / engine_inertia + ratio * ratio / axle_inertia
	var lock := (engine_omega - coupled) / inverse
	var drag := -.109 * torque_limit if overrun else 0.
	var impulse := clampf(lock, drag * dt * clutch, requested * dt * clutch)
	engine_omega = clampf(engine_omega - impulse / engine_inertia, IDLE, 1080.)
	rpm = engine_omega * RPM_PER_RAD
	shaft_torque = (1. if overrun else signf(throttle)) * impulse * ratio / dt
	return shaft_torque / radius


# Controls are normalized, sampled at fixed ticks. Brake engages reverse near rest.
func step(
	dt: float, gas: float, stopping: float, turn: float, pitch: float, roll: float, slide: bool
) -> void:
	if wear:
		var heat := absf(throttle) * (1.2 + 4.2 * smoothstep(3400.,9000.,rpm) + 1.7 * boost)
		if disabled > 0.:
			heat = 0.
		var cooling := (.027 + .0025 * minf(45., v.length())) * (temperature - 61.)
		temperature = clampf(temperature + dt * (heat - cooling), 61., 149.)
		if temperature>=146.:
			cutout = 4.
		if cutout>0.:
			temperature = maxf(80.,temperature-7.6*dt)
			cutout = maxf(0.,cutout-dt)
	if disabled > 0.:
		_tumble(dt)
		disabled -= dt
		if disabled <= 0.:
			spawn(Vector2(p.x, p.z), crash_yaw)
		return
	gear_wait = maxf(0., gear_wait - dt)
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
	digging = (
		grounded
		and not clutch_pressed
		and not slide
		and gas > .25
		and stopping > .45
		and magnitude < (2.3 if digging else 1.25)
		and tow_load < .05
	)
	var relief := smoothstep(.035, .52, tow_load)
	var buried := smoothstep(.68, .96, bog_level) * (1. - relief)
	rut_depth = 0.
	breakout = 1.85 if digging else maxf(0., breakout - dt)
	var reverse := (
		grounded and not clutch_pressed and stopping > .1 and forward_speed < .49 and gas < .1
	)
	var trigger_rate := throttle_rate if not reverse and gas > throttle else 6.
	throttle = move_toward(throttle, -stopping if reverse else gas, dt * trigger_rate)
	brake = move_toward(brake, 0. if reverse else stopping, dt * 9.)
	# A gradual roll-on lets the contact bed consolidate under rising
	# drawbar load. A fast opening or clutch dump shears it first. Keep
	# this memory in the driveline so shifting gears cannot retrigger it.
	var demand := 0. if clutch_pressed else maxf(throttle, 0.)
	if clutch_held and not clutch_pressed and manual and grounded:
		kick = smoothstep(4800.,8700.,rpm)*demand
	clutch_held = clutch_pressed
	kick = maxf(0.,kick-dt*3.9)
	spinup = smoothstep(.19, .50, demand - settled_demand) * smoothstep(.32, .83, demand)
	# Estimate the load along the actual climb, independent of chassis
	# pitch, rut walls and cross-slope camber. The engine's power limit
	# still applies at high speed, even during a throttle snap.
	climb_load = 0.
	if grounded and not digging and not slide and drift < .05 and brake < .1 and demand > .42:
		var run := Vector2(basis.z.x, basis.z.z).normalized()
		var rise := sand.base(p.x + run.x, p.z + run.y) - sand.base(p.x - run.x, p.z - run.y)
		climb_load = smoothstep(.05, .33, rise * .5) * smoothstep(.42, .98, demand)
	else:
		spinup = 0.
	# Ease the initial take-up when starting on a slope, before the
	# rear has enough travel to clear the material it's throwing.
	var walking := .72 * climb_load * (1. - smoothstep(.5, 8., magnitude))
	# A compacted line resists breakdown under the next set of lugs.
	var yielding := lerpf(.25, 1., smoothstep(.10, .24, wheels.back().loose))
	spinup *= (1. - walking) * yielding
	climb_load *= yielding
	var load_response := 2.15 if demand > settled_demand else 9.
	settled_demand = lerpf(settled_demand, demand, 1. - exp(-dt * load_response))
	# With both triggers squeezed at low speed, transfer braking to
	# the front wheel. The rear brake button always retains priority.
	front_hold = smoothstep(.35, .82, demand) * smoothstep(.22, .86, brake)
	front_hold *= (1. - smoothstep(10., 17., magnitude)) * (1. - relief)
	if not grounded or slide or forward_speed < -1.:
		front_hold = 0.
	var ratio: float = [.59, .53, .57, .555, .526, .493][kind]
	# A fast steering rack near the outside of the stick gives the front
	# tire room to cut across a high-speed approach and scrub speed.
	var ground_speed := Vector2(v.x, v.z).length()
	var pace := smoothstep(15., 32., ground_speed)
	var bar_rate := (12.7 if quad else 11.2) + smoothstep(7., 24., magnitude) * 8.
	if grounded and not slide and turn * bar_input != 0.:
		# Positive turn and positive bar input point in opposite directions.
		bar_rate *= 1.83 if turn * bar_input > 0. else 1.48
	if slide:
		bar_rate = (7.6 if quad else 6.8) + smoothstep(10., 25., magnitude) * 11.
	bar_input = lerpf(bar_input, -turn, 1. - exp(-dt * bar_rate))
	# Take up the rack earlier while retaining fine control near centre.
	var steering := bar_input * (1. + .38 * (1. - absf(bar_input)) * (1. - drift))
	var rack_load := smoothstep(.0, .10, absf(steering))
	var press := smoothstep(.15, 1., absf(steering))
	var turn_in := smoothstep(11., 25., magnitude) * (.42 + .58 * press) * (1. - drift)
	var cornering: float = (8.3 if quad else 9.15) - 1.2 * wheels.front().loose
	var max_lock := minf(.595, ratio * 1.1 / (1. + magnitude * .021))
	var curvature := minf(tan(max_lock) / wheelbase, cornering / maxf(1., magnitude * magnitude))
	curvature *= 1. + turn_in * (.83 + pace * (.64 if quad else .11 + .18 * press * pace))
	curvature *= 1. + (1. - drift) * (.30 - .15 * pace) * (1. if quad else .63)
	var yaw_target := clampf(steering * forward_speed * curvature, -2.13, 2.13)
	var scrub_angle := .021 * smoothstep(4., 13., magnitude) * (1. + drift)
	var cut_angle := turn_in * (.082 + pace * (.053 + .038 * press))
	steer = steering * minf(max_lock, atan(wheelbase * curvature) + scrub_angle + cut_angle)
	pitch_input = move_toward(pitch_input, pitch, dt * 5.)
	lean_input = move_toward(lean_input, roll, dt * 6.)
	tuck = lerpf(tuck, clampf(magnitude / 35. + pitch * .38, 0., 1.), dt * 6.)
	# The rear lever bites quickly and the tire takes longer to re-pack
	# the ground on release. Keep brake taps in wheelies and whips distinct.
	var brake_rate := 6.
	if grounded and not rear_balance:
		brake_rate = 14. if slide else 5.
	drift = move_toward(drift, 1. if slide else 0., dt * brake_rate)
	# A short rear brake pull breaks traction. With throttle and steering
	# held the rider feathers it, keeping the driven tires turning.
	var nose := Vector3(basis.z.x, 0., basis.z.z).normalized()
	var leftward := Vector3.UP.cross(nose)
	slip_angle = atan2(v.dot(leftward), maxf(2., v.dot(nose))) if grounded else 0.
	var engage := smoothstep(.05, .58, absf(bar_input)) * smoothstep(2.5, 6., forward_speed)
	engage *= 1. - smoothstep(.08, .46, brake)
	if digging or rear_balance:
		slide_control = 0.
	elif not grounded:
		# Tire hop on washboard sand briefly unloads both axles. Bleed
		# the rear brake through a hop so it won't snap on again at touchdown.
		slide_control = move_toward(slide_control, 0., dt * (1.7 if slide else 9.))
	else:
		slide_control = move_toward(
			slide_control, (1. if slide else 0.) * engage, dt * (10. if slide else 3.7)
		)
	# Keep the rear brake biting with the throttle closed. A roll-on
	# transitions to a powered slide without giving up steering control.
	powerslide = 0. if clutch_pressed else slide_control * smoothstep(.18, .65, throttle)
	# A loaded turn on the gas can break the rear loose without the lever.
	# Let the motor outrun the ground, then use actual axle overspeed to
	# measure the loss of support. No heading or sideways impulse is imposed.
	var corner_load := 0.
	if grounded and not digging and not rear_balance and demand > .75 and forward_speed >= 0.:
		var bed := smoothstep(.08, .43, wheels.back().loose)
		corner_load = smoothstep(.75, 1., demand) * smoothstep(.07, .92, absf(steering))
		corner_load *= (.68 + .32 * bed) * (1. - smoothstep(.04, .48, brake))
		corner_load *= (1. - drift) * (1. - slide_control) * (1. - .83 * pace)
		corner_load *= .50 + .50 * smoothstep(1., 6., magnitude)
		if tire == 1:
			corner_load *= .84
	var rear_weight: float = wheels.back().force
	if quad:
		rear_weight += wheels[2].force
	corner_load *= smoothstep(.02, .23, rear_weight / (mass * G))
	var overspeed: float = _axle_rate() * wheels.back().radius - forward_speed
	power_oversteer = corner_load * smoothstep(.8, 5., overspeed)
	var sliding := maxf(slide_control, power_oversteer)
	var caster_weight := maxf(slide_control, power_oversteer * smoothstep(3., 9., magnitude))
	# Mechanical trail lets the front wheel caster along its own path.
	# Bar pressure moves the patch to either side of that direction.
	if sliding > 0.:
		var front_v := v + spin.cross(basis.z * float(wheels.front().anchor.z))
		var caster := atan2(front_v.dot(leftward), maxf(2., front_v.dot(nose)))
		var attack := .019 + .044 * press + .01 * smoothstep(2.55, 3.1, wheelbase) * pace * press
		if quad:
			attack += .023 * (1. - pace) * slide_control * press + pace * (.005 + .020 * press)
		steer += caster_weight * (bar_input * attack + caster * (.91 + .106 * pace))
		steer = clampf(steer, -ratio, ratio)
	impact = maxf(0., impact - dt * 2.55)
	landing_time = maxf(0., landing_time - dt)
	var drive := _drive(dt, forward_speed, reverse, corner_load)
	if coupling > 0.:
		# Equal and opposite coupling impulses conserve rear axle momentum.
		var left_rear: Tire = wheels[-2]
		var right_rear: Tire = wheels[-1]
		var exchange := (left_rear.speed - right_rear.speed) * .5 * (1. - exp(-coupling * dt))
		left_rear.speed -= exchange
		right_rear.speed += exchange
	wheel_reaction = 0.
	var force := Vector3.DOWN * mass * G - v * v.length() * air_drag
	var moment := Vector3.ZERO
	var load_per := mass * G / wheels.size()
	var bump_stops := []
	var contacts := 0
	var fronts := 0
	var worst_v := 0.
	var surface := Vector3.ZERO
	var work := 0.
	var caught := 0.
	var pulse := 0.
	var excavation := 0.
	skid = 0.
	for w in wheels:
		var arm: Vector3 = basis * w.anchor
		var center := p + arm
		var floor_y := sand.tire_height(center.x, center.z) if kind == RAIL else sand.height(center.x, center.z)
		# The bike's wider rear tyre follows the narrow groove cut by the
		# front. At speed its shoulders also support the load. Average the
		# displaced layer across the tread, preserving the grade beneath it.
		if not quad and not w.front and magnitude > 1.:
			var shoulder: Vector3 = basis.x * (w.width * footprint * .5)
			var edges := sand.offset(center.x - shoulder.x, center.z - shoulder.z)
			edges += sand.offset(center.x + shoulder.x, center.z + shoulder.z)
			floor_y += (edges * .5 - sand.offset(center.x, center.z)) * .5 * smoothstep(1., 12., magnitude)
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
		var plane := sand.support(center.x, center.z)
		var contact_normal := n
		n = n.lerp(plane, .69).normalized()
		var gap := ((center.y - floor_y) * n.y - float(w.radius)) / maxf(.45, n.dot(basis.y))
		var old: bool = w.contact
		w.contact = gap < sag and basis.y.dot(n) > .18
		w.steer = (steer if w.front else 0.) + (.042*w.bend*signf(w.anchor.x if quad else w.anchor.z) if wear else 0.)
		var load := 0.
		var radius: float = w.radius
		var driven: bool = not w.front
		var engine := drive / (2. if quad else 1.) if driven else 0.
		var iw := wheel_inertia if driven or quad else .85
		var wheel_drive := engine * radius
		var tire_push := 0.
		w.roost = Vector3.ZERO
		w.slip = 0.
		w.shear = 0.
		w.plow = 0.
		w.lateral_slip = 0.
		w.strike = maxf(0., w.strike - dt * 7.)
		if w.contact:
			contacts += 1
			if w.front:
				fronts += 1
			# The tire pushes into a yielding bed in series with its spring.
			# Only the suspension stroke moves the hub relative to the frame.
			var fwd := basis.z.rotated(basis.y, w.steer).slide(n).normalized()
			var left := n.cross(fwd)
			var motion := v + spin.cross(arm)
			var approach := motion.dot(n)
			# Broadside shear shoves a wedge ahead of the sidewall. A tire
			# already leaning against a raised lip builds resistance faster.
			var cross_speed := motion.dot(left)
			var angle := absf(cross_speed) / maxf(1., motion.slide(n).length())
			var cut := smoothstep(.09, .65, angle) * smoothstep(1.25, 6., absf(cross_speed))
			var ridge := 0.
			if cut > .0:
				var edge: Vector3 = (
					center + left * signf(cross_speed) * (w.width * footprint * .5 + .095)
				)
				# Measure the bank relative to the trench floor. Two wheels
				# at the same map height can meet different resistance if
				# one is running at the bottom of a deep cut.
				var lip_height := sand.offset(edge.x, edge.z)
				var floor_depth := minf(.13, maxf(0., -sand.offset(center.x, center.z) - .075))
				var bite_time := 1. - smoothstep(6.,18.,magnitude)
				ridge = smoothstep(.015, .136, lip_height + .84 * floor_depth * bite_time)
			var pressure_side: float = cut * (.64 + .34 * w.loose + .52 * ridge)
			w.caught = lerpf(w.caught, pressure_side, 1. - exp(-dt * (11. if cut > 0. else 7.)))
			var old_sink: float = w.sink
			var layers := sand.strata(center.x, center.z)
			w.loose = layers.x
			w.moisture = layers.y
			# Damp, undisturbed sand supports the tire on a shallower bed.
			# Abrasive wheelspin disrupts the capillary bonds between grains.
			var cohesion := layers.y * layers.z
			var stress: float = maxf(0., (sag - gap - old_sink) / sag - approach * .073)
			stress *= .21 / (w.width * contact_area) * sqrt(.33 / radius) * (load_per / 890.)
			var spin_speed: float = absf(w.speed * radius - forward_speed)
			var floatation := 1. - .61 * smoothstep(2., 20., magnitude)
			if tire == 1 and driven:
				floatation *= .78
			elif tire == 2:
				floatation *= 1.16
			var yield_depth: float = (.012 + .065 * w.loose) * sqrt(minf(2.5, stress))
			yield_depth *= floatation + .38 * smoothstep(1., 12., spin_speed)
			# Loose grains initially give way faster than the spring compresses.
			# The loaded tire floats up again on wet crust or a compacted line.
			var give: float = w.loose * w.loose * (1. - cohesion) * floatation
			yield_depth *= (1. + .31 * give) * (1. - .22 * cohesion)
			# Backfill compacts under the contact patch before the firm
			# layer carries the wheel. A light pass can float across it.
			var surface_cut := sand.offset(center.x,center.z)
			var powder := smoothstep(.67,.97,w.loose)*(1.-cohesion)*(1.-smoothstep(4.,14.,magnitude))
			yield_depth += .029*powder*smoothstep(.32,1.5,stress)*smoothstep(.4,4.8,spin_speed)
			var fill := smoothstep(.048, .13, surface_cut) * (1. - smoothstep(6., 18., magnitude))
			yield_depth += fill * give * smoothstep(.16, 1.14, stress) * .048
			yield_depth += w.caught * (.032 + .058 * w.loose)
			yield_depth += .063 * w.loose * smoothstep(2., 9., -approach)
			yield_depth = minf(yield_depth, minf(radius * .39, maxf(0., sag - gap)))
			var rate := 13. + 6. * give if yield_depth > old_sink else 8. - 3. * give
			rate += minf(21., absf(approach) * 4. + magnitude * .67)
			w.sink = lerpf(old_sink, yield_depth, 1. - exp(-rate * dt))
			gap += w.sink / maxf(.65, n.dot(basis.y))
			w.compression = clampf(-gap, -sag, travel)
			var leg: Vector3 = arm + basis.y * w.compression
			var surface_v := v + spin.cross(leg)
			var norm_speed := surface_v.dot(n)
			var sink_rate: float = (w.sink - old_sink) / dt
			var closing := norm_speed + clampf(sink_rate, -.46, .94) * .64
			var strike := smoothstep(2., 8., -norm_speed)
			w.strike = maxf(w.strike, strike)
			worst_v = maxf(worst_v, -norm_speed)
			var progressive := 1. + .116 * maxf(0., -norm_speed - 2.)
			# The narrow bike tire sinks into its own trench on landing.
			# Sand closing behind the tire damps the first rebound.
			if not quad and closing > 0. and touchdown > 0.:
				progressive += .35 * w.loose * smoothstep(.0, .20, touchdown)
			if wear:
				# A bottomed damper takes permanent set. Only this corner
				# loses support. Grip wears with sustained shear, not speed.
				if gap< -travel and norm_speed< -7.:
					w.bend = minf(1.,w.bend+smoothstep(7.,17.,-norm_speed)*dt*6.)
				progressive *= 1.-.43*w.bend
			load = clampf(
				stiffness * (sag + w.compression) * (1.-.31*w.bend) - damping * closing * progressive * (bump_rate if closing < 0. else rebound_rate),
				0.,
				load_per * 25.
			)
			# The tread wraps small, sharp banks before a shock reaches
			# the hub. Leave the full landing stroke for jumps and holes.
			if grounded and old and ground_speed > 10. and not flying and touchdown <= 0. and not slide:
				var rate_limit: float = w.force + load_per * (1.5 if quad else 1.13)
				if load > rate_limit:
					load = lerpf(load, rate_limit, .85 * rack_load * smoothstep(10., 24., ground_speed))
			if gap < -travel:
				bump_stops.append([leg, n, -travel - gap])
			w.hit = center - n * radius + basis.y * w.compression
			surface += n
			# Friction ellipse combines braking/drive with cornering grip.
			var along := surface_v.dot(fwd)
			var side := surface_v.dot(left)
			var slip: float = w.speed * radius - along
			var depth: float = maxf(0.,-surface_cut)
			var carcass := clampf(side*.22,-1.,1.)*minf(1.,load/load_per)
			w.sidewall = lerpf(w.sidewall,carcass,1.-exp(-dt*19.))
			if wear:
				w.tread_loss = minf(1.,w.tread_loss+dt*.006*smoothstep(3.,28.,absf(slip)+absf(side))*minf(1.,load/load_per))
			var trench := smoothstep(.004, .135, depth)
			# Loose sand builds thrust more gradually. Once up to speed the
			# tire rides higher. Each front wheel cuts its own line in turns.
			var loose: float = w.loose
			var plow: float = w.sink / radius
			var mu := 1.285 - loose * .225 - trench * .12
			if driven:
				mu += [.125, .18, .3, .153, .251, .24][kind] * smoothstep(.1, .9, throttle)
			var bite := .71 - .39 * loose
			# A wheel tracing an existing rut rolls on its packed floor.
			# Only the portion crossing the wall pushes a fresh wedge.
			var cross_rut := smoothstep(.15, 3., absf(side))
			var resistance := .035 + .049 * loose + .45 * plow + (.011 + .023 * cross_rut) * trench
			resistance += loose * .048 * smoothstep(.42, 3., absf(side))
			var side_grip := 1.29 - .31 * loose + .65 * plow
			var bridge := cohesion * (1. - .74 * smoothstep(.7, 7., absf(slip) + absf(side)))
			mu += .11 * bridge
			bite += .14 * bridge
			side_grip += .15 * bridge
			var shear := 1.
			if wear:
				mu *= 1.-.19*w.tread_loss
				side_grip *= 1.-.28*w.tread_loss
			if driven:
				bite *= 1.-.22*kick-.092*powder*smoothstep(2.,14.,absf(slip))
				shear += .27*kick
			# Paddles scoop more loose sand under power but scrub sideways.
			# The round hardpack profile rolls easily and resists a drift.
			if tire == 1:
				if driven:
					mu += .06 + .27 * loose * paddle + .085 * trench
					bite = .81 * sqrt(paddle)
					shear = 1.44 * paddle
					resistance += .019 * paddle * paddle
					side_grip *= .79
				else:
					side_grip *= 1.10
			elif tire == 2:
				mu -= .046 + .17 * loose + .078 * trench
				bite *= .83
				resistance *= .72 + loose * .42
				side_grip *= 1.16
				shear = .81
			# A broad footprint floats on soft ground but costs extra
			# rolling effort on a firm crust.
			resistance += (contact_area - 1.) * (.042 - .083 * loose)
			bite *= 1. + (contact_area - 1.) * loose * .54
			mu += (contact_area - 1.) * loose * .21
			if driven:
				var kneading := (
					smoothstep(3., 18., absf(slip)) * (1. - smoothstep(.25, 1.8, magnitude))
				)
				# A developed sidewall can trap the axle even when the tread
				# has dug through to a less yielding floor beneath it.
				var wall_depth := smoothstep(.22, .54, depth)
				var hole := smoothstep(.085, .23, depth) * maxf(wall_depth, smoothstep(.18, .68, loose))
				excavation = maxf(excavation, kneading * hole / sqrt(contact_area))
				mu *= 1. - .84 * buried
				if (
					slip > 0.
					and not digging
					and (spinup > 0. or climb_load > 0. or front_hold > 0.)
				):
					# A sheared bed needs more tread travel to transmit the
					# same thrust. Paddles retain bite in the broken sand.
					var broken := smoothstep(.065, .27, loose)
					# A sustained climb shears even a packed line, but the
					# tread still pushes a wedge through the loosened layer.
					var sustained := climb_load * (1. - walking) * clampf(1. - .22 / bite, .0, .74)
					var churn := maxf(spinup * (.47 + .43 * loose), sustained)
					churn *= smoothstep(.3, 2., slip) * (.24 + .76 * broken)
					churn *= .75 if tire == 1 else 1. / sqrt(contact_area)
					bite *= 1. - minf(.76, churn)
					mu *= 1. - .12 * churn
					mu = lerpf(mu, .24, front_hold)
			if digging and driven:
				mu = .16
			elif breakout > .7 and driven:
				mu = minf(mu, .85)
			var lateral: float = -side * side_grip * mass * (10.1 if quad else 9.1) / wheels.size()
			if driven:
				# A churned strip transmits less thrust per unit tread travel.
				bite *= 1. - .42 * power_oversteer
				mu *= 1. - .18 * power_oversteer
				lateral *= 1. - .86 * power_oversteer
				if quad:
					# The rear follows a separate line in a tight turn. At speed,
					# a long chassis tracks more of the front tire's packed groove.
					var loss := .32 - .09 * pace * smoothstep(1.95, 2.6, wheelbase)
					lateral *= 1. - loss * turn_in * press * maxf(throttle, 0.)
				# Spinning through a turn leaves less continuous tread in
				# the bed. Recovery grows as the tire planes at speed.
				var breakaway := .08 + .113 * press
				# When the lever bites, a short rear axle can skate over the
				# lip before its two contact patches build fresh support.
				if quad:
					breakaway += .058 * (1. - pace) * (1. - smoothstep(1.35, 1.95, wheelbase))
				breakaway += .024 * smoothstep(.74, 1., throttle) * (1. - pace)
				lateral *= 1. - minf(.96, drift * (.55 + .245 * loose) + powerslide * breakaway)
			# A slipping tire has to build a sidewall of grains. In an old
			# groove the slope difference nudges it toward the bottom.
			var edge := clampf((contact_normal - plane).dot(left), -.37, .37)
			lateral += edge * load * .58 * trench
			var delay := .012 + loose * (.022 if driven else .017)
			w.side_force = lerpf(w.side_force, lateral, 1. - exp(-dt / delay))
			lateral = w.side_force
			var traction := Vector2(slip * load_per * bite, lateral)
			# A sharp rut hit compresses the suspension first. A sideways
			# wedge needs time to form, so a brief vertical shock cannot
			# instantly generate the same multiple of steering torque.
			var grip_load := load
			if ground_speed > 12. and load > load_per * 1.65:
				var impact_slip := rack_load * smoothstep(12., 26., ground_speed) * smoothstep(.2, 3., absf(side))
				grip_load -= (load - load_per * 1.65) * impact_slip * (.72 if driven else .42) * (1. - .94 * drift)
			# When the rear skips over a ridge, a sudden front compression
			# loads the bars before the rider can put weight on both axles.
			if w.front and ground_speed > 10. and not slide:
				var single := rack_load * (1. - smoothstep(.04, .55, rear_weight / load_per))
				if quad:
					single *= .34
				grip_load = lerpf(grip_load, minf(grip_load, load_per * 1.25), single)
			var budget := grip_load * mu
			# The edges of a sinking wheel also push a wedge of sand sideways.
			# A shearing contact can no longer reserve its whole lateral
			# allowance. The buried sidewall still resists a broadside skid.
			var wall: float = w.caught * smoothstep(.4, 3., absf(side))
			caught = maxf(caught, wall * minf(1., load / load_per))
			var wedge := grip_load * (plow * .62 * smoothstep(.16, 2.5, absf(side)) + wall * .91)
			# Sand thrown across the tire pushes on its leading edge. The
			# reaction opposes the cross-flow through each loaded contact.
			var cross_flow := smoothstep(.6, 4.8, absf(side))
			var bite_edge := (.24 if driven else .30) * cross_flow * pace * (1. - .65 * drift)
			wedge += grip_load * bite_edge * (.46 + .54 * loose)
			if not driven:
				# The turned leading edge pushes against a bank of sand.
				wedge += grip_load * (.24 + .42 * pace * press) * press * smoothstep(1., 5., absf(side)) * turn_in
			var side_budget := budget * (.88 if driven else .94)
			if driven:
				wedge += grip_load * .215 * press * press * turn_in * pace * cross_flow
				side_budget *= 1. - .85 * power_oversteer
			traction.y = clampf(lateral, -side_budget, side_budget)
			var spare := sqrt(maxf(0., budget * budget - traction.y * traction.y))
			# The disturbed uphill contact fails in shear before it can
			# carry the entire drive torque. Leave the excess at the wheel.
			if driven and slip > 0. and climb_load > 0. and pitch_input > -.27:
				var tilt := smoothstep(.12, .25, basis.z.dot(plane))
				var yield_force := load * (1.32 - .59 * tilt)
				var wedge_force := .12 * climb_load * load
				spare = minf(
					spare + wedge_force, lerpf(budget, yield_force, smoothstep(.0, .48, climb_load))
				)
			# Under power a loaded lug can push against the packed heel of
			# the rut. Only the forward component benefits. A sideways skate,
			# standing burnout or grade breaking under the tire sheds it.
			if driven and slip > 0. and not digging and throttle > .5 and breakout <= .7:
				var heel := smoothstep(.5, 2.5, slip) * (1. - smoothstep(8., 18., slip))
				heel *= 1. - smoothstep(1.5, 5., absf(side))
				heel *= (1. - drift) * (1. - front_hold) * (1. - power_oversteer)
				heel *= 1. - smoothstep(.14, .34, absf(basis.z.y))
				heel *= 1. - smoothstep(.0, .2, absf(pitch_input))
				var thrust := smoothstep(8., 20., engine / (mass / (2. if quad else 1.)))
				var lug := .115 + .183 * thrust + .072 * loose
				spare += load * lug * heel
				# A loaded climbing tire pushes a mound downslope.
				# Let it reach available traction at less slip.
				traction.x *= 1. + climb_load * .39
			traction.x = clampf(traction.x, -spare, spare)
			# Driven lugs repeatedly breaking the leading edge reduce the
			# side force the newly raised shoulder can support.
			if driven:
				var strip := smoothstep(3., 13., slip) * powerslide
				wedge *= 1. - .12 * strip * loose
			traction.y -= (
				signf(side) * wedge * (1. - drift * .38 - powerslide * .14 - .43 * power_oversteer if driven else 1.)
			)
			# A sideways landing ploughs a sliding furrow before a sidewall
			# can brace against it. Never multiply grip by the full landing
			# impulse on the first few centimetres of loose sand.
			if (flying and air > .32) or touchdown > 0.:
				var settling := 1. if flying else smoothstep(.0, .24, touchdown)
				var scrub := settling * smoothstep(2., 12., absf(side)) * (.47 + .53 * loose)
				var support := minf(load, load_per * (1.25 + .5 * cohesion))
				var edge_limit := support * (2.06 - .71 * scrub)
				traction.y = lerpf(traction.y, clampf(traction.y, -edge_limit, edge_limit), scrub * .52)
			tire_push = traction.x
			var rolling: float = clampf(along * 2., -1., 1.) * load * resistance
			var tire_force := fwd * (tire_push - rolling) + left * traction.y
			force += n * load + tire_force
			# Use the buried edge as the lever as a sideways wheel catches.
			var lever := radius * lerpf(.53, 1., minf(1., wall))
			moment += leg.cross(n * load) + (leg - n * lever).cross(tire_force)
			w.shear = slip
			w.slip = absf(slip) + absf(side) * 1.27
			skid = maxf(skid, absf(side))
			w.lateral_slip = side
			w.plow = clampf((plow * 2.2 + .58 * loose) * load / load_per, 0., 1.6)
			work += w.plow * smoothstep(.1, 3.8, magnitude + w.slip) / wheels.size()
			pulse = maxf(pulse, absf(load - w.force) / load_per * .52 + absf(sink_rate) * .29)
			# Send the same physical contact to the bed on every pass.
			# Power only adds scoop when the driven tread outruns the ground.
			if load > 0.:
				var powered := 0.
				if driven and not clutch_pressed and slip * throttle > 0.:
					# The more the tread slips relative to its travel, the more
					# of the contact patch can carry sand away with the lugs.
					var fraction := absf(slip) / maxf(.1, absf(slip) + absf(along))
					var pickup := .32 + .68 * smoothstep(.08, .8, fraction)
					var transfer := maxf(maxf(spinup, climb_load), maxf(powerslide, power_oversteer))
					powered = absf(throttle) * maxf(pickup, transfer)
				w.roost = sand.imprint(
					w.hit,
					w.previous if old else w.hit,
					w.width * footprint,
					load / load_per * shear / contact_area,
					w.slip,
					dt,
					w.angle,
					radius,
					w.speed,
					Vector2(fwd.x, fwd.z),
					slip,
					side,
					loose,
					strike,
					w.caught,
					w.sink,
					powered,
					3 if tire == 1 and w.front else tire
				)
			# Measure after the cut, at the footprint rather than the hub.
			if driven:
				rut_depth = maxf(rut_depth, -sand.offset(w.hit.x, w.hit.z))
			w.previous = w.hit
		else:
			w.sink = 0.
			w.caught = 0.
			w.compression = -sag
			w.side_force = 0.
			w.loose = 0.
			w.moisture = 0.
			w.strike = 0.
		# Sand lodges between knobs and gets flung clear as the wheel spins.
		# The body accumulates finer dust from work at each contact patch.
		var roll_speed: float = absf(w.speed) * radius
		var shedding := smoothstep(4., 44., roll_speed)
		var pickup := 0.
		if load > 10. and w.contact:
			var pressure_load := clampf(load / load_per, .0, 1.4)
			var stir := smoothstep(.1, 6., roll_speed + w.slip)
			pickup = pressure_load * w.loose * stir * (1.7 + .13 * minf(20., w.slip))
			dust_load += dt * pickup * (.013 + .017 * w.plow) * (1. - dust_load) / wheels.size()
		w.grit += dt * (pickup * (1. - w.grit) - w.grit * shedding * 3.7)
		w.force = load
		var previous_rate: float = w.speed
		w.speed = clampf(w.speed + (wheel_drive - tire_push * radius) * dt / iw, -46., 75. / radius)
		var rear_brake := drift * 580. * (1. - .81 * powerslide)
		var braking := brake * 480. if w.front else brake * 340. * (1. - front_hold) + rear_brake
		braking *= [1., 1., 1.97, .76, 2.88, 8.76][kind]
		if digging and driven:
			braking = 0.
		w.speed = move_toward(
			w.speed, 0., dt * (braking + (.36 if absf(throttle) > .1 else 1.6)) / iw
		)
		w.angle = wrapf(w.angle + w.speed * dt, -PI, PI)
		if driven and not w.contact:
			wheel_reaction -= iw * (w.speed - previous_rate) / dt
	pivot = 0.
	grounded = contacts > 0
	if not predicting:
		sample_rut(dt)
	sand_work = lerpf(sand_work, work, 1. - exp(-dt * 17.))
	surface_pulse = maxf(minf(pulse, 1.), surface_pulse - dt * 4.) if grounded else 0.
	stunt = ""
	touchdown = maxf(0., touchdown - dt)
	landing_slide = maxf(0., landing_slide - dt)
	var local := basis.transposed() * spin
	if grounded:
		if flying and air > .32:
			var up := surface.normalized()
			var tilt := basis.y.dot(up)
			# Yaw alone is recoverable. A hard impact on the roof or flank
			# still crashes, and a buried tire can still roll the chassis.
			# A steep nose-first impact can bury the bike's front wheel
			# before the rear shares the load. Use the local slope so that
			# following a steep landing face or landing yawed stays safe.
			var nose_first := not quad and fronts == contacts and basis.z.dot(up) < -.62
			if (worst_v > 5. and tilt < .56) or (nose_first and worst_v > 8.5):
				_crash(v, spin)
				return
			touchdown = .24
			landing_slide = (.78 if caged() else .94) * smoothstep(2.5, 11., absf(v.dot(basis.x))) * smoothstep(.57, .9, tilt)
			last_air = air
			last_distance = Vector2(p.x - jump_origin.x, p.z - jump_origin.z).length()
			best_air = maxf(best_air, air)
			last_peak = peak
			landing_time = 2.25
			launch_count += 1
			impact = clampf(worst_v / 11., .12, 1.)
			if wear:
				damage = minf(1., damage + .18 * smoothstep(8., 16., worst_v))
		flying = false
		air = 0
		peak = 0
		# Balance assistance fades while a sidewall is buried. The
		# contact torque, not the control inputs, determines a rollover.
		side_load = maxf(caught, side_load - 4.1 * dt)
		var recovery := smoothstep(.0, .46, landing_slide)
		var trip := smoothstep(.24, .83, side_load) * (1. - .87 * recovery)
		# A rider can brace for a deliberately kicked-out rear wheel.
		# Beyond the carve angle a hard sidewall catch can still trip it.
		trip *= 1. - sliding * .85 * (1. - smoothstep(.56, .87, absf(slip_angle)))
		# The rider balances the bike into a bend. The quad gets a softer anti-roll bar.
		var upright := Vector3.UP.lerp(surface.normalized(), .62 if quad else .28).normalized()
		var bank := asin(clampf(basis.x.dot(upright), -1., 1.))
		# When the rear tire brushes a lip during takeoff, a spin command
		# cannot load the airborne front tire and lean us into a turn.
		if fronts == 0:
			yaw_target *= 1. - smoothstep(1., 4., v.y)
		var bank_target := -atan(yaw_target * forward_speed / G)
		var aim: float = (bank_target + lean_input * .16) * (.14 if quad else .92)
		var balance: float = (
			clampf(aim - bank, -.76, .76) * (51. if quad else 76.)
			- local.z * (6.1 if quad else 10.9)
		)
		# The bike rider counters the roll moment at the contact patch.
		# Remain sensitive to big impacts and deliberately crossed controls.
		if not quad:
			var brace := lerpf(32., 113., recovery)
			var correction := clampf(moment.dot(basis.z) / inertia.z, -brace, brace)
			balance -= correction * lerpf(.79, .96, recovery)
		else:
			# The anti-roll bar shares transferred weight over both
			# tires when making a fast cut on loose ground.
			var stabilizer := (.41 + .12 * rack_load) * pace * (.55 + .45 * press)
			balance -= moment.dot(basis.z) / inertia.z * lerpf(stabilizer, .73, recovery)
		moment += basis.z * inertia.z * balance * (1. - .93 * trip)
		# A little trail aligns the front end with actual travel. Allow more
		# rotation under the rear brake. Never rotate the velocity directly.
		var side_speed := v.dot(basis.x)
		var follow := side_speed / maxf(4., ground_speed)
		var trail := follow * smoothstep(2., 9., forward_speed) * (1. - drift * .89)
		trail *= 1. + rack_load * pace * smoothstep(3., 10., absf(side_speed)) * .46 * (1. - drift)
		trail *= 1. + .54 * recovery
		if not quad:
			trail *= 1. + .72 * rack_load * smoothstep(11., 23., magnitude) * (1. - drift)
		var yaw_rate := yaw_target * (1. + drift * .58) + trail * (2.46 if quad else 3.85)
		var authority := lerpf(4.1, 12.5, smoothstep(3., 18., magnitude))
		if not quad:
			authority *= 1. + .65 * rack_load * pace * (1. - drift)
		else:
			authority *= 1. + 2. * turn_in * press
		var steer_accel := (yaw_rate - local.y) * authority
		# A slide follows tire torque. Trail and the sand under an
		# increasingly crosswise tire resist rotation without a target
		# drift angle. Short wheelbases swing around more readily.
		if sliding > 0.:
			var loose: float = wheels.back().loose
			var scrub := smoothstep(6., 14., absf(side_speed))
			var short_axle := 1. - smoothstep(1.4, 1.95, wheelbase)
			var sweep := scrub * smoothstep(22., 32., ground_speed)
			var yaw_damping := 2.63 + 3. * (1. - loose) + pace * 1.13
			yaw_damping += pace * slide_control * short_axle * .63 * press
			yaw_damping *= minf(1., 1.65 / wheelbase)
			yaw_damping += scrub * (2.1 if quad else 1.4) * short_axle
			yaw_damping += sweep * (1.94 if quad else .38)
			if not quad:
				yaw_damping += (1.42 + .7 * smoothstep(.75, .98, throttle)) * slide_control * smoothstep(4., 9., absf(side_speed)) * (1. - pace)
			var caster_torque := follow * (
				.62 + 4.2 * pace + scrub * (11. if quad else 8.8) * short_axle
				+ sweep * (10. if quad else 1.5)
			)
			caster_torque *= minf(1.25, 1.84 / wheelbase)
			# A countersteering rider pushes the contact back across the
			# current path. Recover caster force progressively with speed.
			var crossing := smoothstep(.025, .21, bar_input * follow)
			var align := (8. if quad else 3.4) * crossing
			if not quad:
				align += 3.6 * smoothstep(.75, .98, throttle)
			caster_torque += follow * (1. - pace) * slide_control * align
			yaw_damping += power_oversteer * (.9 * short_axle + .72 * scrub + (1.8 if not quad else .26))
			steer_accel = lerpf(steer_accel, caster_torque - local.y * yaw_damping, sliding)
		moment += basis.y * inertia.y * steer_accel
		# Front brake holds its contact while the spinning rear walks
		# around it. A deeply buried tire loses leverage against the bank.
		if digging and fronts and contacts > fronts:
			var rear: Tire = wheels.back()
			if quad and wheels[2].force > rear.force:
				rear = wheels[2]
			var shove := smoothstep(2., 15., rear.shear) * smoothstep(0., .7, rear.force / load_per)
			var swing := bar_input * shove * (1. - .72 * buried) * smoothstep(.25, .9, throttle)
			pivot = swing * minf(1.37, 1.66 / wheelbase)
			var drive_yaw := clampf((pivot - spin.y) * 14., -10., 10.)
			var drag_yaw := moment.y / inertia.y
			moment.y += inertia.y * clampf(drive_yaw - drag_yaw, -18., 18.)
		moment += basis.x * inertia.x * (pitch_input * 4.2 - local.x * 1.55)
		# On a rear-only touchdown the rider counters the drive torque.
		# Pulling back intentionally releases the correction for wheelies.
		if fronts == 0 and not rear_balance and not digging and breakout <= 0. and v.y < 2.:
			var rise := basis.z.dot(sand.support(p.x, p.z))
			# A hard rear-axle landing under power can pitch the chassis
			# straight over. Move the rider farther forward as it climbs.
			var threat := smoothstep(.19, .46, rise) * smoothstep(10., 22., magnitude)
			# The bike balances on a single rear contact. Catch its rise
			# a little earlier as it climbs the packed groove.
			var neutral := .085 if quad else .066
			var correction := clampf(
				(rise - neutral) * (19. + threat * 19.) - local.x * (3.2 + 3.7 * threat),
				0.,
				12. + threat * 15.
			)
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
		# The rear contact is the pivot. Move weight back to lift the front,
		# then feather the pull to control pitch rate. Past the balance
		# point gravity helps rotate the bike over the rear hub.
		var incline := asin(clampf(basis.z.dot(surface.normalized()), -1., 1.))
		var can_lift := not caged() and not digging and touchdown <= 0.
		var pulling := (
			can_lift
			and contacts > fronts
			and not clutch_pressed
			and throttle > .29
			and brake < .18
			and pitch_input < -.27
			and (forward_speed > .55 or rear_balance)
		)
		if pulling:
			rear_balance = true
		elif fronts or not can_lift:
			rear_balance = false
		if rear_balance:
			var rear: Tire = wheels.back()
			var hub := basis * (rear.anchor + Vector3.UP * rear.compression)
			var line := basis.x.cross(Vector3.UP).normalized()
			var lever := -hub.dot(line)
			var over := 1. - smoothstep(-.09, .13, lever)
			var pull_back := smoothstep(.26, 1., -pitch_input) * smoothstep(.28, .91, throttle)
			# The pair of loaded rear tires digs a stronger foothold.
			# Ease the quad's pitch rate while the rider pulls on the bars.
			var lift := 2.46 if quad else 2.52
			var rate := (
				1.65 - lift * pull_back + 1.5 * maxf(brake, drift) + 1.8 * maxf(0., pitch_input)
			)
			var response := (rate - local.x) * 9.
			var torque := moment.dot(basis.x) / inertia.x
			var rider := clampf(response - torque * .92, -24., 24.)
			moment += (
				basis.x * inertia.x * (rider * (1. - over) + over * (maxf(brake, drift) * 9. - 4.))
			)
			if fronts == 0 and incline > .224 and rear.force > 0.:
				stunt = "Wheelie"
		# Braking nose-down still uses its own short front-axle transfer.
		var target := 0.
		if can_lift and forward_speed > .55 and fronts and brake > .32 and pitch_input > .26:
			var effort := smoothstep(.26, .98, pitch_input) * smoothstep(.32, .93, brake)
			target = -(.425 if quad else .55) * effort * smoothstep(.7, 4.6, forward_speed)
		if absf(target) > .02 or absf(stoppie) > .01:
			stoppie = move_toward(stoppie, target, dt * 1.72)
			var command := clampf((incline - stoppie) * 54. - local.x * 10.5, -10.5, 10.5)
			var correction := command - moment.dot(basis.x) / inertia.x
			moment += basis.x * inertia.x * clampf(correction, -27., 27.)
			if fronts == contacts and incline < -.25:
				stunt = "Stoppie"
		air_hold = Vector2.ZERO
		air_carve = 0.
	else:
		stoppie = 0.
		rear_balance = false
		side_load = 0.
		if not flying:
			jump_origin = p
			# A turn held through an unplanned crest keeps steering the
			# landing. A new stick motion in flight requests rotation.
			if air_assist and turn * bar_input < -.18:
				air_carve = -signf(bar_input)
			launch_direction = Vector3(v.x, 0, v.z).normalized()
			if launch_direction.is_zero_approx():
				launch_direction = Vector3(basis.z.x, 0, basis.z.z).normalized()
			flying = true
		air += dt
		peak = maxf(peak, p.y - sand.height(p.x, p.z) - com)
		# Rider input and reaction torque from accelerating or braking the rear axle.
		var control: float = [1., .82, .545, .94, .512, .464][kind]
		moment += _air_moment(dt, local, turn, roll, control)
		# Snubbing the rear axle only pitches down until it stops.
		moment += basis.x * wheel_reaction * (.44 if air_assist else .88)
		if air_assist:
			# Opt-in game steering changes the trajectory as well as the pose.
			# The launch frame stays horizontal through flips. Never add lift.
			var side := launch_direction.cross(Vector3.UP)
			var side_speed := v.dot(side)
			var desired := turn * (5.85 if quad else 6.72)
			var lateral := clampf((desired - side_speed) * 1.32, -5.9, 5.9)
			force += side * mass * lateral * control
			force += launch_direction * mass * (1.55 * gas - 4.1 * stopping) * control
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
	if buried > 0. and grounded:
		# A trapped axle must shear a wall of material before it moves.
		# Limit the impulse to the momentum required to stop the slide.
		var planar := Vector2(v.x, v.z).move_toward(Vector2.ZERO, dt * G * .69 * buried)
		v.x = planar.x
		v.z = planar.y
	if digging:
		# Cancel drawbar pull at the front axle rather than locking the
		# chassis center. The contact constraint leaves suspension travel free.
		var arm := basis.z * float(wheels.front().anchor.z)
		var lever := smoothstep(.01, .12, absf(pivot)) * spin.y
		v.x = -arm.z * lever
		v.z = arm.x * lever
	# Track shear exposure only while a driven wheel churns its own hole.
	# Freeing the axle requires travel out of the hole. A tensioned rope
	# unloads the buried face but never injects velocity on its own.
	var travel_rate := minf(2.4, Vector2(v.x, v.z).length() * 1.64)
	bog_level = clampf(bog_level + dt * (excavation * .069 - travel_rate), 0., 1.)
	bogged = bog_level > (.53 if bogged else .90)

	p += v * dt
	total += dt * v.length()
	max_speed = maxf(max_speed, speed())
	var ground := sand.height(p.x, p.z)
	var clearance := p.y - ground
	var tipped := side_load > .24 and basis.y.dot(surface.normalized()) < .44
	if clearance < 1.1 and (basis.y.y < .12 or clearance < .16 or tipped):
		_crash(incoming, incoming_spin)
	else:
		# The center of a short quad can sit lower than the stock ride
		# guard while a rear wheel is excavating. Keep its belly supported.
		var belly := .34
		if digging or breakout > 0. or bogged:
			belly = clampf(com - .34, .19, .34)
		if clearance < belly:
			p.y = ground + belly
			v.y = maxf(v.y, 0.)

	# Load can fall to zero while the tyre is still skimming a soft bank.
	# Award a supported stunt only once the lifted axle clears the surface.
	if stunt != "":
		var supported := false
		for wheel: Tire in wheels:
			if wheel.front != (stunt == "Wheelie"):
				supported = supported or (wheel.contact and wheel.force > 0.)
				continue
			var axle := wheel.anchor + Vector3.UP * wheel.compression
			if kind == MX and wheel.front:
				axle.z -= .19 * wheel.compression
			var center := p + basis * axle
			var distance := center.y - sand.height(center.x, center.z)
			if distance * sand.normal(center.x, center.z).y < wheel.radius + .025:
				stunt = ""
				break
		if not supported:
			stunt = ""


# Require real lateral travel and either wheelspin or a rear brake slide.
func drift_angle() -> float:
	if not grounded or absf(slip_angle) < .14:
		return 0.
	if slide_control < .35 and (power_oversteer < .35 or absf(v.dot(basis.x)) < 1.4):
		return 0.
	if wheels.back().force <= 5. and (not quad or wheels[2].force <= 5.):
		return 0.
	return absf(slip_angle)


# Command angular velocity in the chassis frame. Apply torque, never set
# the pose. A short bumper tap trims a landing, a hold carries a full roll.
func _air_moment(dt: float, local: Vector3, turn: float, roll: float, control: float) -> Vector3:
	if turn * air_carve < .15 or drift > .15 or not air_assist:
		air_carve = 0.
	var yaw := 0. if air_carve else turn
	air_hold.x = air_hold.x + dt if absf(yaw) > .6 and yaw * bar_input < 0. else 0.
	air_hold.y = air_hold.y + dt if absf(roll) > .6 and roll * lean_input > 0. else 0.
	var speed := lerpf(.62, 1., smoothstep(.42, .92, control))
	var yaw_rate := lerpf(2.05, 3.94, smoothstep(.29, .81, air_hold.x))
	var roll_rate := lerpf(1.72, 4.41, smoothstep(.48, .88, air_hold.y))
	var rates := Vector3(pitch_input * 4.08, -yaw * yaw_rate, lean_input * roll_rate) * speed
	var gain := Vector3(5.8, 7.7, 7.1) * sqrt(control)
	# A pure spin turns about vertical even on a pitched takeoff.
	# Blending in another axis gives the rider body-relative combinations.
	var tilt_input := maxf(absf(pitch_input), absf(lean_input))
	var pure := (1. - smoothstep(.05, .35, tilt_input)) * smoothstep(.3, .8, basis.y.y)
	var world_yaw := basis.transposed() * Vector3.UP
	var twist := rates.y
	rates += (world_yaw - Vector3.UP) * twist * pure
	var spinning := pure * smoothstep(.10, .72, absf(yaw)) * (1. - drift)
	gain.z = lerpf(gain.z, gain.y, spinning)
	var accel := (rates - local) * gain
	# Avoid horizon corrections during tricks. Near vertical, an inverted
	# pitch is indistinguishable from a bank in an Euler decomposition.
	if air_assist:
		var released := 1. - smoothstep(.02, .28, maxf(tilt_input, absf(yaw)))
		var upright := smoothstep(.12, .64, basis.y.y)
		var settle := upright * released
		var path := Vector3(v.x, 0., v.z).normalized()
		var align := basis.z.cross(path).y
		var forward := smoothstep(.03, .65, basis.z.dot(path))
		var grade := clampf(atan2(v.y, maxf(8., absf(v.dot(basis.z)))) * .55, -.26, .29)
		var pitch := clampf(asin(clampf(basis.z.y, -1., 1.)) - grade, -.58, .58)
		var bank := atan2(basis.x.y, basis.y.y)
		var lean := clampf(bank * 3.65, -1.87, 1.87)
		var neutral := Vector3(
			(pitch * 13. - local.x * 6.62) * control,
			(align * 11.7 * forward - local.y * 4.68) * control,
			(-lean - local.z) * 6.5 * maxf(.76, control)
		)
		if air_carve:
			neutral.y += bar_input * lerpf(4.36, 2.28, smoothstep(12., 32., v.length())) * control
		accel = accel.lerp(neutral, settle)
		# Slide and steer for a bounded whip that can return to the line.
		var whip := drift * pure * smoothstep(.01, .35, absf(yaw))
		accel.y = lerpf(accel.y, (-yaw * 2.72 + align * 3.45 - local.y) * gain.y, whip)
	# Counter the precession of a commanded flat spin. Blended tricks
	# and uncommanded motion keep the full rigid-body coupling.
	return basis * (inertia * accel + local.cross(inertia * local) * spinning)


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


func breach_hit(direction: Vector3):
	if disabled > 0. or predicting:
		return
	var push := direction.slide(Vector3.UP).normalized()
	v = v * .45 + push * 8.5 + Vector3.UP * 9.
	spin = push.cross(Vector3.UP) * (3. if caged() else 5.)
	_crash(v, spin)


func _crash(incoming: Vector3, rotation: Vector3):
	if predicting or disabled > 0.:
		return
	crash_count += 1
	crash_velocity = incoming
	crash_spin = rotation
	if wear:
		damage = minf(1., damage + .24)
	var line := Vector2(incoming.x, incoming.z)
	if line.length() > 3. and incoming.dot(basis.z) < 0.:
		crash_yaw = atan2(incoming.x, incoming.z)
	else:
		crash_yaw = atan2(basis.z.x, basis.z.z)
	disabled = CRASH_TIME
	parked = false
	stunt = ""
	stoppie = 0.
	rear_balance = false
	air_hold = Vector2.ZERO
	air_carve = 0.
	impact = 1.
	spinup = 0.
	climb_load = 0.
	slide_control = 0.
	powerslide = 0.
	power_oversteer = 0.
	slip_angle = 0.
	pivot = 0.
	drift = 0.
	settled_demand = 0.
	front_hold = 0.
	bogged = false
	bog_level = 0.
	tow_load = 0.
	clutch_pressed = false
	boost = 0.
	clutch = 0.
	shaft_torque = 0.
	wheel_reaction = 0.
	sand_work = 0.
	surface_pulse = 0.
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
		w.shear = 0.
		w.sink = 0.
		w.plow = 0.
		w.caught = 0.
		w.strike = 0.
		w.force = 0.


# Continue the loose chassis as a rigid body. Contacts dissipate energy
# at the actual lever arm, so a bar or cage digging in produces a tumble.
func _tumble(dt: float):
	v.y -= G * dt
	v *= 1. - air_drag * v.length() * dt / mass
	rpm = move_toward(rpm, 1100., dt * 9000.)
	engine_omega = rpm / RPM_PER_RAD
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
			# The smooth steel cage skims farther than tire or bodywork.
			var friction := minf(
				(.56 if caged() else .72) * impulse,
				slide.length() / (1. / mass + axis.dot(arm.cross(tangent)))
			)
			v -= tangent * (friction / mass)
			spin -= axis * friction
	# A bar, axle or roof ploughing into loose sand transfers momentum to
	# the bed. Scale rebound loss by the normal impulse, including the
	# rotation that would otherwise launch the opposite end of the frame.
	if not impulses.is_zero_approx():
		# A short wind lip collapses beneath a skidding chassis. Dissipate
		# rebound relative to the supporting dune, including when several
		# contacts turn tangential travel into upward motion.
		var n := impulses.normalized()
		var shock := impulses.length()
		var skid_speed := scrub_velocity.slide(n).length()
		n = n.lerp(sand.support(p.x, p.z), .86 * smoothstep(3., 14., skid_speed)).normalized()
		v -= n * maxf(0., v.dot(n)) * (1. - exp(-.38 * shock))
		spin *= exp(-.087 * shock)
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
		# A sliding frame shears through short crests. At speed resolve
		# against the broader slope as well as the point of first contact.
		var speed := (v + spin.cross(arm)).slide(n).length()
		var spread := .65 * smoothstep(6., 24., speed)
		if spread > 0.:
			n = n.lerp(sand.support(pos.x, pos.z), spread).normalized()
		contacts.append([arm, n, maxf(0., depth * n.y)])
