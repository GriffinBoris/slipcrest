extends RefCounted
const Sand = preload("res://src/simulation/terrain/sand.gd")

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
# Typed scene, save and HUD interface. The simulation owns all mutable
# physics state, including the wheel objects referenced by this view.
var physics := preload("res://src/simulation/vehicles/VehicleDynamics.cs").new()
var sand: Sand
var kind: int
var quad: bool
var tire: int
var motor: int
var power: int
var suspension: int
var pressure: int
var footprint: float:
	get: return physics.Footprint
var contact_area: float:
	get: return physics.ContactArea
var bogged: bool:
	get: return physics.Bogged
	set(value): physics.Bogged = value
var bog_level: float:
	get: return physics.BogLevel
	set(value): physics.BogLevel = value
var settled_demand: float:
	get: return physics.SettledDemand
	set(value): physics.SettledDemand = value
var spinup: float:
	get: return physics.Spinup
	set(value): physics.Spinup = value
var climb_load: float:
	get: return physics.ClimbLoad
	set(value): physics.ClimbLoad = value
var front_hold: float:
	get: return physics.FrontHold
	set(value): physics.FrontHold = value
var tow_load: float:
	get: return physics.TowLoad
	set(value): physics.TowLoad = value
var engine_omega: float:
	get: return physics.Omega
	set(value): physics.Omega = value
var boost: float:
	get: return physics.Boost
	set(value): physics.Boost = value
var induction: int:
	get: return physics.Induction
	set(value): physics.Induction = value
var paddle: float:
	get: return physics.Paddle
	set(value): physics.Paddle = value
var coupling: float:
	get: return physics.Coupling
	set(value): physics.Coupling = value
var bump_rate: float:
	get: return physics.BumpRate
	set(value): physics.BumpRate = value
var rebound_rate: float:
	get: return physics.ReboundRate
	set(value): physics.ReboundRate = value
var livery := 0
var wear: bool:
	get: return physics.Wear
	set(value): physics.Wear = value
var cutout: float:
	get: return physics.Cutout
	set(value): physics.Cutout = value
var kick: float:
	get: return physics.Kick
	set(value): physics.Kick = value
var clutch_held: bool:
	get: return physics.ClutchHeld
	set(value): physics.ClutchHeld = value
var damage: float:
	get: return physics.Damage
	set(value): physics.Damage = value
# Cold pressures are per chassis. Keep the original three inflation presets
# in the network build, then trim each axle in the local performance lab.
var clutch_heat: float:
	get: return physics.Heat
	set(value): physics.Heat = value
var limp: bool:
	get: return physics.Limp
	set(value): physics.Limp = value
var temperature: float:
	get: return physics.Temperature
	set(value): physics.Temperature = value
var manual: bool:
	get: return physics.Manual
	set(value): physics.Manual = value
var clutch_pressed: bool:
	get: return physics.ClutchPressed
	set(value): physics.ClutchPressed = value
var clutch: float:
	get: return physics.Clutch
	set(value): physics.Clutch = value
var engine_inertia: float:
	get: return physics.EngineInertia
	set(value): physics.EngineInertia = value
var shaft_torque: float:
	get: return physics.Shaft
	set(value): physics.Shaft = value
var wheel_reaction: float:
	get: return physics.Reaction
	set(value): physics.Reaction = value
var wheelbase: float:
	get: return physics.Wheelbase
var pull: float:
	get: return physics.Pull
	set(value): physics.Pull = value
var watts: float:
	get: return physics.Watts
	set(value): physics.Watts = value
var ratios := RATIOS
var gearing: float:
	get: return physics.Gearing
	set(value): physics.Gearing = value
var throttle_rate: float:
	get: return physics.ThrottleRate
var torque_peak: float:
	get: return physics.TorquePeak
	set(value): physics.TorquePeak = value
var launch_slip: float:
	get: return physics.LaunchSlip
	set(value): physics.LaunchSlip = value
var air_drag: float:
	get: return physics.AirDrag
var sag: float:
	get: return physics.Sag
var travel: float:
	get: return physics.Travel
var stiffness: float:
	get: return physics.Stiffness
var damping: float:
	get: return physics.Damping
var wheel_inertia: float:
	get: return physics.WheelInertia
	set(value): physics.WheelInertia = value
var body_reach: float:
	get: return physics.BodyReach
var body_radius: float:
	get: return physics.BodyRadius
var stunt: String:
	get: return physics.Stunt
	set(value): physics.Stunt = value
var stoppie: float:
	get: return physics.Stoppie
	set(value): physics.Stoppie = value
var rear_balance: bool:
	get: return physics.RearBalance
	set(value): physics.RearBalance = value
var air_hold: Vector2:
	get: return physics.AirHold
	set(value): physics.AirHold = value
var air_carve: float:
	get: return physics.Carve
	set(value): physics.Carve = value
var touchdown: float:
	get: return physics.Touchdown
	set(value): physics.Touchdown = value
var landing_slide: float:
	get: return physics.LandingSlide
	set(value): physics.LandingSlide = value
var crash_velocity: Vector3:
	get: return physics.CrashVelocity
	set(value): physics.CrashVelocity = value
var crash_spin: Vector3:
	get: return physics.CrashSpin
	set(value): physics.CrashSpin = value
var crash_yaw: float:
	get: return physics.CrashYaw
	set(value): physics.CrashYaw = value
var body_contact: Vector3:
	get: return physics.BodyContact
	set(value): physics.BodyContact = value
var scrub_velocity: Vector3:
	get: return physics.Scrub
	set(value): physics.Scrub = value
var side_load: float:
	get: return physics.SideLoad
	set(value): physics.SideLoad = value
var mass: float:
	get: return physics.Mass
var com: float:
	get: return physics.Com
var inertia: Vector3:
	get: return physics.Inertia
var p: Vector3:
	get: return physics.Position
	set(value): physics.Position = value
var basis: Basis:
	get: return physics.Orientation
	set(value): physics.Orientation = value
var v: Vector3:
	get: return physics.Velocity
	set(value): physics.Velocity = value
var spin: Vector3:
	get: return physics.Spin
	set(value): physics.Spin = value
var wheels := []
var grounded: bool:
	get: return physics.Grounded
	set(value): physics.Grounded = value
var parked: bool:
	get: return physics.Parked
	set(value): physics.Parked = value
var rest: Vector3:
	get: return physics.Rest
	set(value): physics.Rest = value
var steer: float:
	get: return physics.Steer
	set(value): physics.Steer = value
var bar_input: float:
	get: return physics.BarInput
	set(value): physics.BarInput = value
var throttle: float:
	get: return physics.Throttle
	set(value): physics.Throttle = value
var brake: float:
	get: return physics.Brake
	set(value): physics.Brake = value
var tuck: float:
	get: return physics.Tuck
	set(value): physics.Tuck = value
var drift: float:
	get: return physics.Drift
	set(value): physics.Drift = value
var slide_control: float:
	get: return physics.SlideControl
	set(value): physics.SlideControl = value
var powerslide: float:
	get: return physics.Powerslide
	set(value): physics.Powerslide = value
var power_oversteer: float:
	get: return physics.PowerOversteer
	set(value): physics.PowerOversteer = value
var slip_angle: float:
	get: return physics.SlipAngle
	set(value): physics.SlipAngle = value
var pivot: float:
	get: return physics.Pivot
	set(value): physics.Pivot = value
var rpm: float:
	get: return physics.Rpm
	set(value): physics.Rpm = value
var gear: int:
	get: return physics.Gear
	set(value): physics.Gear = value
var air: float:
	get: return physics.Air
	set(value): physics.Air = value
var peak: float:
	get: return physics.Peak
	set(value): physics.Peak = value
var best_air: float:
	get: return physics.BestAir
	set(value): physics.BestAir = value
var last_air: float:
	get: return physics.LastAir
	set(value): physics.LastAir = value
var last_distance: float:
	get: return physics.LastDistance
	set(value): physics.LastDistance = value
var jump_origin: Vector3:
	get: return physics.JumpOrigin
	set(value): physics.JumpOrigin = value
var impact: float:
	get: return physics.Impact
	set(value): physics.Impact = value
var total: float:
	get: return physics.Total
	set(value): physics.Total = value
var disabled: float:
	get: return physics.Disabled
	set(value): physics.Disabled = value
var predicting: bool:
	get: return physics.Predicting
	set(value): physics.Predicting = value
var flying: bool:
	get: return physics.Flying
	set(value): physics.Flying = value
var landing_time: float:
	get: return physics.LandingTime
	set(value): physics.LandingTime = value
var last_peak: float:
	get: return physics.LastPeak
	set(value): physics.LastPeak = value
var max_speed: float:
	get: return physics.MaxSpeed
	set(value): physics.MaxSpeed = value
var crash_count: int:
	get: return physics.CrashCount
	set(value): physics.CrashCount = value
var launch_count: int:
	get: return physics.LaunchCount
	set(value): physics.LaunchCount = value
var skid: float:
	get: return physics.Skid
	set(value): physics.Skid = value
var ride_time: float:
	get: return physics.RideTime
	set(value): physics.RideTime = value
var gear_wait: float:
	get: return physics.ShiftDelay
	set(value): physics.ShiftDelay = value
var pitch_input: float:
	get: return physics.PitchInput
	set(value): physics.PitchInput = value
var lean_input: float:
	get: return physics.LeanInput
	set(value): physics.LeanInput = value
var air_assist: bool:
	get: return physics.AirAssist
	set(value): physics.AirAssist = value
# Front brake anchor for a standing burnout. Kept in the shared rider pose.
# This constrains the chassis only. Every wheel uses the same sand solver.
var digging: bool:
	get: return physics.Digging
	set(value): physics.Digging = value
var rut_depth: float:
	get: return physics.RutDepth
	set(value): physics.RutDepth = value
var rut_gauge: float:
	get: return physics.RutGauge
	set(value): physics.RutGauge = value
var sand_work: float:
	get: return physics.Work
	set(value): physics.Work = value
var dust_load: float:
	get: return physics.Dust
	set(value): physics.Dust = value
var surface_pulse: float:
	get: return physics.SurfacePulse
	set(value): physics.SurfacePulse = value
var breakout: float:
	get: return physics.Breakout
	set(value): physics.Breakout = value
var launch_direction: Vector3:
	get: return physics.LaunchDirection
	set(value): physics.LaunchDirection = value


const Tire = preload("res://src/simulation/vehicles/Tire.cs")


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
	wheels = physics.Setup(kind, tire, motor, power, suspension, pressure,
			RATED_WATTS[kind], DRAWBAR[kind], PackedFloat64Array(ratios))


func equip(options: Array):
	physics.Equip(options[0], options[1], options[2], options[3], options[4], options[5], bool(options[6]))
	livery = options[7]
	if options.size() >= 10:
		inflate(options[8], options[9])


func inflate(front: int, rear: int):
	physics.Inflate(front, rear)


func fault() -> String:
	if not wear:
		return ""
	if cutout>0.:
		return "COOLING   %.1f S" % cutout
	if limp:
		return "LIMP MODE   /   SERVICE"
	for w: Tire in wheels:
		if w.failure:
			return ("FRONT" if w.front else "REAR")+" DAMPER   /   SERVICE"
	if clutch_heat>.72:
		return "CLUTCH HOT   /   LIFT"
	return ""


func dyno(revs: float) -> Vector2:
	return physics.Dyno(revs, watts, induction, kind == UTV)


func service():
	physics.Service()


func caged() -> bool:
	return kind == RAIL or kind == UTV or kind == TRUCK


func spawn(pos: Vector2, yaw := 0.) -> void:
	physics.Spawn(sand.soil, pos, yaw)


func bury_for_rescue() -> void:
	physics.Bury(sand.soil)


func recover() -> void:
	physics.Recover(sand.soil)


func speed() -> float:
	return v.length() * 3.6


func compression(i: int) -> float:
	return wheels[i].compression


func shift(direction: int) -> bool:
	return physics.Shift(direction)


func _axle_rate() -> float:
	return physics.AxleRate


func sample_rut(dt: float):
	physics.SampleRut(dt)


func _drive(dt: float, forward_speed: float, reverse: bool, corner_load: float) -> float:
	return physics.DriveAxle(dt, forward_speed, reverse, corner_load)


func step(
	dt: float, gas: float, stopping: float, turn: float, pitch: float, roll: float, slide: bool
) -> void:
	physics.Tick(sand.soil, dt, gas, stopping, turn, pitch, roll, slide)


func drift_angle() -> float:
	return physics.DriftAngle()


func collide(other) -> void:
	physics.Resolve(other.physics)


func breach_hit(direction: Vector3):
	physics.Breach(direction)


func _crash(incoming: Vector3, rotation: Vector3):
	physics.Crash(incoming, rotation)
