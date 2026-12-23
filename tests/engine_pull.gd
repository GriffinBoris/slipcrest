extends SceneTree

static var EngineSoundApi = load("res://src/audio/EngineSound.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# A repeatable throttle sweep for A/B listening. All six stock engines
# see identical input, including two upshifts, sustained load and lift.
const Sound = preload("res://src/audio/EngineSound.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const FPS := 60
const LENGTH := 9
var ticks := 0
var skips := 0
var model: Machine
var motor: Sound


func _initialize():
	root.unfocusable = true
	start.call_deferred()


func start():
	EngineSoundApi.buses()
	process_frame.connect(run)


func run():
	var index := ticks / (FPS * LENGTH)
	var t := float(ticks % (FPS * LENGTH)) / FPS
	if t == 0.:
		if motor:
			skips += motor.skips()
			motor.free()
		if index == 6:
			process_frame.disconnect(run)
			print("Six engine pulls, mixer skips ", skips)
			quit(0 if skips == 0 else 1)
			return
		model = MachineApi.Create(Sand.new(), index)
		model.spawn(Vector2.ZERO)
		model.sand.air = Vector3.ZERO
		motor = Sound.new()
		root.add_child(motor)
		motor.setup(index, -1)

	model.gear = 1 if t < 2.5 else (2 if t < 4. else 3)
	model.gear_wait = maxf(0., (2.65 if t < 4. else 4.15) - t) if t >= 2.5 else 0.
	if model.gear_wait > .16:
		model.gear_wait = 0.
	model.throttle = smoothstep(1., 1.35, t) - smoothstep(6.35, 6.53, t)
	model.throttle += .71 * (smoothstep(7.43, 7.64, t) - smoothstep(8., 8.15, t))
	model.rpm = 1400. + smoothstep(1., 2.62, t) * 7520. - smoothstep(2.5, 2.68, t) * 2980.
	model.rpm += smoothstep(2.66, 4.1, t) * 2890. - smoothstep(4., 4.17, t) * 2610.
	model.rpm += smoothstep(4.17, 4.92, t) * 1490. - smoothstep(6.45, 7.42, t) * 6310.
	model.rpm += (smoothstep(7.43, 7.94, t) - smoothstep(8.03, 8.82, t)) * 4390.
	model.boost = model.throttle * smoothstep(2600., 6010., model.rpm)
	model.v.z = 28. * smoothstep(1., 5.34, t) - 13. * smoothstep(6.4, 8.8, t)
	model.sand_work = .36 * model.throttle
	model.wheels.back().slip = model.throttle * (1. - smoothstep(1.5, 3., t)) * 13.
	motor.mix_engine(model, 1. / FPS, t < 8.8)
	ticks += 1
