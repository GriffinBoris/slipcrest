extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var EngineSoundApi = load("res://src/audio/EngineSound.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Capture long steady conditions through the production audio mixer. Pin
# wheel and engine telemetry so changes in terrain cannot hide repetition.
const Sound = preload("res://src/audio/EngineSound.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 60.
var frame := 0
var bike = MachineApi.Create(Sand.new())
var engines: Array[Sound] = []
var skips := 0


func _initialize():
	start.call_deferred()


func start():
	EngineSoundApi.buses()
	bike.spawn(Vector2.ZERO)
	bike.sand.air = Vector3.ZERO
	setup(false)
	process_frame.connect(run)


func setup(pair: bool):
	for engine in engines:
		skips += engine.skips()
		engine.free()
	engines.clear()
	for i in (2 if pair else 1):
		var engine := Sound.new()
		root.add_child(engine)
		engine.setup(spec.MachineMx, i if pair else -1)
		engines.append(engine)


func run():
	var t := frame * DT
	if frame == 31 * 60:
		setup(true)
	bike.rpm = 1400. if t < 6. else (3530. if t < 12. else 7620.)
	bike.throttle = 0. if t < 6. else (.56 if t < 12. else 1.)
	bike.v.z = 27. if t > 31. else 0.
	bike.sand_work = 1.1 if t >= 22. and t < 31. else 0.
	bike.wheels.back().slip = 28. if bike.sand_work else 0.
	for engine in engines:
		engine.mix_engine(bike, DT, t < 40.)
	frame += 1
	if frame == 42 * 60:
		process_frame.disconnect(run)
		for engine in engines:
			skips += engine.skips()
			engine.free()
		print("Sound capture complete, mixer skips ", skips)
		quit(0 if skips == 0 else 1)
