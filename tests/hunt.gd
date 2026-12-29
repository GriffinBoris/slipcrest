extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var EngineSoundApi = load("res://src/audio/EngineSound.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Game = preload("res://src/main.tscn")
const Worm = preload("res://src/gameplay/Sandworm.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Pad = preload("res://src/input/ControllerFeedback.cs")
const Sound = preload("res://src/audio/EngineSound.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, detail: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", detail)


func encounter(sand, kind: int):
	var m = MachineApi.Create(sand,kind)
	m.spawn(Vector2.ZERO)
	var w := Worm.new()
	w.Rng.seed = kind + 7
	w.Reset(.2)
	var target := Vector3.ZERO
	for i in 940:
		w.Tick(m.physics, sand.soil, DT)
		if i == 570:
			target = w.Strike
	expect(w.Caught and m.disabled > 0. and m.crash_count == 1, "one landed attack, model %d" % kind)
	expect(m.v.y > 5. and m.spin.length() > 1., "physical knockback")
	expect(w.Strike == target and w.Age > Worm.BiteTime(),"strike stays committed")
	m.recover()
	expect(m.disabled == 0., "reset works after a breach")
	w.Reset(.1)
	for i in 630:
		w.Tick(m.physics, sand.soil, DT)
	var locked: Vector3 = w.Strike
	m.spawn(Vector2(20.,0.))
	for i in 650:
		w.Tick(m.physics, sand.soil, DT)
	expect(w.Strike == locked and m.disabled == 0. and not w.Caught,"swerve escapes")
	expect(w.Age < Worm.TrackingTime() and not w.Snapshot(), "attack ends and cools down")


func haptics(sand):
	var m = MachineApi.Create(sand)
	m.spawn(Vector2.ZERO)
	m.sand_work = 1.
	m.surface_pulse = 1.
	m.side_load = 1.
	var pad := Pad.new()
	var peak := Vector3.ZERO
	for i in 120:
		m.v.z = i * .015
		peak = peak.max(pad.Pulse(m.physics,0.,DT,2))
	expect(peak.is_zero_approx(),"no buzz during idle or crawling")
	m.wheels.back().force = m.mass * 9.
	m.wheels.back().slip = 22.
	m.wheels.back().contact = true
	m.throttle = 1.
	for i in 60:
		peak = peak.max(pad.Pulse(m.physics,0.,DT,2))
	expect(peak.x > .06 and peak.y < .04,"stationary burnout is a light high-frequency effect")
	var fast := Vector3.ZERO
	m.v.z = 24.
	for i in 60:
		fast = fast.max(pad.Pulse(m.physics,0.,DT,2))
	expect(fast.x > peak.x and fast.y > peak.y,"speed and roughness increase texture")
	m.grounded = false
	expect(pad.Pulse(m.physics,0.,.3,2).is_zero_approx(),"no airborne throttle rumble")
	m.impact = .98
	var hit: Vector3 = pad.Pulse(m.physics,0.,DT,2)
	expect(hit.y > .5 and hit.z > .1,"heavy landing has distinct weight")
	expect(pad.Pulse(m.physics,.98,DT,2).is_zero_approx(),"held impact cannot retrigger")
	expect(pad.Pulse(m.physics,0.,DT,0).is_zero_approx(),"Off suppresses all vibration")
	expect(pad.Pulse(m.physics,0.,DT,1).y < hit.y and pad.Pulse(m.physics,0.,DT,3).y > hit.y,"scale selection")


func audio(sand):
	var motor := Sound.new()
	root.add_child(motor)
	motor.setup(spec.MachineUtv,-1)
	var m = MachineApi.Create(sand,spec.MachineUtv)
	m.spawn(Vector2.ZERO)
	motor.mix_engine(m,.1,true)
	m.throttle = 1.
	m.boost = .9
	m.rpm = 6800.
	m.sand_work = 1.4
	m.v.z = 18.
	motor.mix_engine(m,.21,true)
	expect(motor.cues[spec.EngineSoundIntake].playing and motor.cues[spec.EngineSoundStones].playing,"throttle onset and grit")
	m.throttle = 0.
	m.gear += 1
	motor.mix_engine(m,.02,true)
	expect(motor.cues[spec.EngineSoundValve].playing and motor.cues[spec.EngineSoundShift].playing,"boost dump and gear click")
	var playbacks := []
	for player in motor.players + motor.cues:
		if player.playing:
			playbacks.append(weakref(player.get_stream_playback()))
	motor.set_frozen(true)
	expect(motor.cues[spec.EngineSoundShift].stream_paused,"cues pause")
	motor.set_frozen(false)
	motor.mix_engine(m,.2,false)
	expect(motor.cues.all(func(c):return not c.playing),"cues obey mute")
	var other = MachineApi.Create(sand,spec.MachineTruck)
	other.spawn(Vector2(10.,0.))
	other.v.x = -26.
	motor.spatial(m,other,Vector3.RIGHT,.4)
	expect(motor.lane == 2 and motor.doppler > 1.05,"approaching rider on right")
	other.v.x = 28.
	motor.spatial(m,other,Vector3.RIGHT,.4)
	expect(motor.doppler < .96,"departing rider pitch")
	motor.stop()
	await process_frame
	motor.free()
	# Audio callbacks finish fades in real time even under headless simulation.
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		playbacks = playbacks.filter(func(p): return p.get_ref() != null)
		if playbacks.is_empty():
			break
		await create_timer(.05,true,false,true).timeout
	expect(playbacks.is_empty(),"effect playback retired")


func run():
	var sand = SandApi.Create(92)
	for i in 6:
		encounter(sand,i)
	haptics(sand)
	EngineSoundApi.buses()
	await audio(sand)
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	expect(not g.worms and "Sandworms" in g.rows(),"optional in garage")
	g.cursor = g.rows().find("Sandworms")
	g.press(-2,"right")
	g.layout = 1
	g.launch()
	expect(g.hunt.hunters.size() == 2,"one hunter per split camera")
	var w: Worm = g.hunt.hunters[0]
	expect(w.Age > g.hunt.hunters[1].Age,"staggered attacks")
	w.Age = -1.75
	g.hunt.step(g,DT)
	var data: PackedByteArray = w.Encode()
	var pose: Array = Worm.Decode(data,g.riders[0].p)
	expect(pose.size() == 4 and pose[1].is_equal_approx(w.Start),"observer sees matching path")
	data.encode_float(12,NAN)
	expect(Worm.Decode(data,g.riders[0].p).is_empty(),"non-finite path rejected")
	expect(Worm.Decode(w.Encode(),Vector3(2000.,0.,0.)).is_empty(),"unrelated distant path rejected")
	g.pause_ride()
	var before: float = w.Age
	g.hunt.step(g,DT)
	expect(before == w.Age,"paused encounter does not advance")
	g.cursor = g.rows().find("Sandworms")
	g.press(-2,"ok")
	expect(not g.worms and g.hunt.hunters.is_empty(),"live disable cancels both attacks")
	g.press(-2,"left")
	expect(g.hunt.hunters.size() == 2 and g.hunt.hunters[0].Age < Worm.TrackingTime(),"fresh grace period on enable")
	g.cursor = g.rows().find("Vibration")
	g.press(-2,"left")
	expect(g.vibration == 1 and g.shake,"feedback independent of camera")
	g.resume()
	g.garage()
	expect(g.hunt.hunters.is_empty(),"hunters cleaned up")
	g.activity = spec.RideEventsSprint
	g.launch()
	expect(g.hunt.hunters.is_empty(),"timed event remains fair")
	g.free()
	print("Hunt: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
