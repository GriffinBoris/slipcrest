extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var island = load("res://tests/IslandFixture.cs").new()
static var Sound = load("res://src/audio/EngineSound.cs")
static var Machine = load("res://src/simulation/vehicles/Machine.cs")
static var Sand = load("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0
var retiring: Array[WeakRef] = []


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	test.call_deferred()


func test():
	Sound.buses()
	var count := AudioServer.bus_count
	Sound.buses()
	expect(AudioServer.bus_count == count, "loading twice does not duplicate buses")
	expect(AudioServer.get_bus_effect(0, 1) is AudioEffectHardLimiter, "master limiter")
	for bus in ["Engine", "Ground", "Body", "World", "Interface"]:
		expect(AudioServer.get_bus_index(bus) > 0, bus + " bus")
	expect(Sound.LibraryCount() == 92, "complete sound library")
	for index in Sound.LibraryCount():
		expect(Sound.SampleCount(index) > 1000, "decoded clip %d" % index)
	for band in 3:
		var banks := {}
		for kind in 6:
			var wav: AudioStreamWAV = Sound.Source(kind, band)
			banks[wav.data] = true
			expect(wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo and wav.mix_rate == 44100, wav.resource_path)
		expect(banks.size() == 6, "six distinct sources in band %d" % band)
	var ground = Sand.Create(275251)
	for kind in 6:
		await motor_test(ground, kind)
	await surroundings(ground)
	await nightfall()
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		retiring = retiring.filter(func(playback): return playback.get_ref() != null)
		if retiring.is_empty():
			break
		await create_timer(.05, true, false, true).timeout
	expect(retiring.is_empty(), "%d playbacks still live after shutdown" % retiring.size())
	print("Audio: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func motor_test(ground, kind: int):
	var machine = Machine.Create(ground, kind)
	machine.spawn(Vector2.ZERO)
	var motor = Sound.new()
	root.add_child(motor)
	motor.exhaust = kind % 3
	motor.setup(kind, kind % 2)
	var ids := {}
	for i in 4:
		var player: AudioStreamPlayer = motor.players[i]
		expect(player.bus == ["Engine", "Ground", "Body", "World"][i], "one stream per bus")
		ids[player.get_stream_playback().get_instance_id()] = true
		retiring.append(weakref(player.get_stream_playback()))
	expect(ids.size() == 4, "independent buffers")
	var seed_state = ground.grains.state
	machine.rpm = 1400.
	motor.mix_engine(machine, .1, true)
	expect(motor.Start() > 0. and motor.Idle() == 0. and motor.Pulling() == 0., "the starter turns first")
	motor.mix_engine(machine, 1.5, true)
	expect(motor.Idle() > 0. and motor.Pulling() == 0., "then the engine idles")
	machine.throttle = 1.
	machine.rpm = 2600.
	motor.mix_engine(machine, .5, true)
	expect(motor.Idle() > 0. and motor.Pulling() > 0., "idle hands over to the pull")
	machine.rpm = 7650.
	motor.mix_engine(machine, .5, true)
	expect(motor.Idle() == 0. and motor.Pulling() > .3, "the pull carries the revs alone")
	var unloaded = motor.Pulling()
	machine.shaft_torque = machine.mass * machine.pull * machine.wheels.back().radius
	motor.mix_engine(machine, .5, true)
	var power = motor.Pulling()
	expect(power > unloaded * 1.08, "load changes exhaust at fixed RPM")
	var beat = motor.Beat()
	machine.gear_wait = .15
	motor.mix_engine(machine, .5, true)
	expect(motor.Pulling() < power * .75, "shifting softens exhaust")
	machine.rpm = 6240.
	motor.mix_engine(machine, .5, true)
	expect(motor.Beat() < beat * .90, "pitch follows engine speed")
	machine.gear_wait = 0.
	machine.boost = .93
	motor.mix_engine(machine, .7, true)
	if kind == spec.MachineUtv:
		expect(motor.Level("spool") > .01 and motor.Level("spool") < .1 * motor.Pulling(), "a faint compressor follows boost")
	if kind in [spec.MachineRail, spec.MachineTruck]:
		var whine: float = motor.Level("blower") / motor.Pulling()
		var most := .55 if kind == spec.MachineRail else .2
		expect(whine > .03 and whine < most, "a supercharger under the motor of machine %d: %.2f" % [kind, whine])
	else:
		expect(motor.Level("blower") == 0., "no supercharger on machine %d" % kind)
	machine.throttle = 0.
	motor.mix_engine(machine, .3, true)
	expect(motor.Pulling() < power * .75, "a shut throttle quiets the exhaust")
	if kind == spec.MachineUtv:
		expect(motor.Level("valve") > .02 and motor.Level("valve") < .2, "turbo vents softly on lift")
	machine.impact = .93
	motor.mix_engine(machine, .016, true)
	expect(motor.Level("light") + motor.Level("medium") + motor.Level("heavy") > .25, "weighted landing")
	motor.set_frozen(true)
	var live = motor.ActiveVoices()
	motor.mix_engine(machine, .1, false)
	expect(live == motor.ActiveVoices() and motor.players.all(func(p): return p.stream_paused), "pause freezes the mix")
	motor.set_frozen(false)
	motor.mix_engine(machine, .1, false)
	expect(motor.ActiveVoices() == 0 and motor.players.all(func(p): return p.volume_linear < .0001), "mute clears effects")
	expect(ground.grains.state == seed_state, "audio never advances the terrain random stream")
	motor.Allocated(machine)
	expect(motor.Allocated(machine) == 0, "no steady frame allocations")
	var samples: PackedVector2Array = motor.Render(machine, 44100, false)
	var energy := Vector2.ZERO
	for sample in samples:
		energy += sample * sample
	expect(energy.is_finite() and minf(energy.x, energy.y) > 1., "both stereo channels have energy")
	expect(energy[kind % 2] > 1.5 * energy[1 - kind % 2], "split screen favours the rider's side")
	motor.set_frozen(true)
	var replay: AudioStreamPlayer = motor.ReplaySample()
	var history: AudioStreamWAV = replay.stream
	expect(history.stereo and history.data.size() == 4096, "replay keeps the last two stereo blocks")
	expect(replay.playing and replay.pitch_scale == .5 and motor.players[0].stream_paused, "slow replay leaves live mix paused")
	retiring.append(weakref(replay.get_stream_playback()))
	motor.PauseSample()
	expect(not replay.playing, "scrubbing silences replay")
	motor.set_frozen(false)
	motor.mix_engine(machine, .1, false)
	motor.mix_engine(machine, .1, true, .32)
	expect(motor.ActiveVoices() <= 6 and motor.Level("breeze") == 0., "nearby rider voice budget")
	pitch_test(motor, machine, kind)
	motor.stop()
	await process_frame
	motor.free()


# The strongest repeat in the rendered engine must be the one its revs ask for.
# A lumpy V8 varies from cycle to cycle, so listen to a hundred of them.
func pitch_test(motor, machine, kind: int):
	machine.throttle = 1.
	machine.gear_wait = 0.
	machine.impact = 0.
	for rpm in [4200., 8900.]:
		machine.rpm = rpm
		motor.Render(machine, 22050, false)
		var beat: float = motor.Beat()
		var samples: PackedVector2Array = motor.Render(machine, 352800, false)
		var match_at := func(lag: float) -> float:
			var sum := 0.
			var a := 0.
			var b := 0.
			for i in range(0, 344000, 67):
				var x := samples[i].x + samples[i].y
				var y := samples[i + int(lag)].x + samples[i + int(lag)].y
				sum += x * y
				a += x * x
				b += y * y
			return sum / sqrt(a * b)
		var cycle: float = [1, 1, 4, 2, 2, 4][kind] * 44100. / beat
		var on := -1.
		var off := -1.
		for i in range(-8, 9):
			on = maxf(on, match_at.call(cycle * (1. + i * .0025)))
			off = maxf(off, match_at.call(cycle * (1.5 + i * .0025) / [1, 1, 4, 2, 2, 4][kind]))
		expect(on > .25 and on > off + .15, "machine %d repeats with its revs at %d: %.2f against %.2f" % [kind, rpm, on, off])


# The sky says when it is night, whichever weather brought it.
func nightfall():
	var g = preload("res://src/main.tscn").instantiate()
	g.demo = true
	root.add_child(g)
	g.launch()
	var m = g.riders[0]
	m.spawn(spec.PlaceAt(spec.PlaceIds[11]))
	var motor = Sound.new()
	g.add_child(motor)
	motor.setup(0, -1)
	for player in motor.players:
		retiring.append(weakref(player.get_stream_playback()))
	for step in [[0, 0., false], [2, 0., true], [4, 0., false], [4, 180., true]]:
		g.weather = step[0]
		g.desert.conditions(step[0], step[1], [])
		motor.mix_engine(m, .1, true)
		expect((motor.Level("night") > 0.) == step[2] and (motor.Level("day") > 0.) != step[2],
			"weather %d after %d s sounds like %s" % [step[0], step[1], "night" if step[2] else "day"])
	motor.stop()
	await process_frame
	g.free()


func surroundings(ground):
	var m = Machine.Create(ground, 0)
	var motor = Sound.new()
	root.add_child(motor)
	motor.setup(0, -1)
	for player in motor.players:
		retiring.append(weakref(player.get_stream_playback()))
	m.spawn(island.Strand(134., 20.))
	motor.mix_engine(m, .1, true)
	expect(motor.Level("surf") > .01, "shoreline surf")
	m.spawn(spec.PlaceAt(spec.PlaceIds[11]))
	motor.mix_engine(m, .1, true)
	expect(motor.Level("generator") > .01 and motor.Level("surf") == 0, "camp inland")
	m.spawn(Vector2(-400., -700.))
	motor.mix_engine(m, .1, true)
	expect(motor.Level("leaves") > .005, "leaves in the woods")
	m.spawn(island.Pool(Vector2(-528., -532.), .35, .4))
	motor.mix_engine(m, .1, true)
	expect(motor.Level("creek") > .01, "running stream")
	# The river drops into its gorge, and nowhere else.
	expect(motor.Level("falls") == 0, "no waterfall by the stream")
	m.spawn(Vector2(-790., -220.))
	motor.mix_engine(m, .1, true)
	expect(motor.Level("falls") > .1, "a waterfall in the gorge")
	# The great geyser: pools bubble all the time, the roar comes with the water and dies away again.
	var vent: Array = island.Vents()[0]
	m.spawn(vent[0] + Vector2(40., 0.))
	var heard := []
	for since in [-60., 6., 60.]:
		ground.clock = vent[3] + since - ground.sky_offset
		motor.mix_engine(m, .1, true)
		heard.append(motor.Level("geyser"))
		expect(motor.Level("boil") > .01, "the pools bubble %.0f s from the outbreak" % since)
	expect(heard[0] < .1 and heard[1] > .3 and heard[2] < .1, "the geyser roars while it throws: %s" % [heard])
	# In the gun battery the engine rings on after it stops, and the world falls quiet.
	var rings := []
	for spot in [[Vector2(-2304.4, -812.6), INF], [Vector2(-2239.3, -926.6), 69.]]:
		m.spawn(spot[0], 0., spot[1])
		m.rpm = 7000.
		m.throttle = 1.
		rings.append(motor.Rings(m))
	var open: float = rings[0]
	var closed: float = rings[1]
	expect(open < .02 and closed > .05 and closed < .5, "a tunnel rings on, the open does not: %.3f and %.3f" % [closed, open])
	# The blowhole blasts once with every wave, not once a frame.
	m.spawn(Vector2(-2270., 1588.))
	var blasts := 0
	for i in 200:
		ground.clock = 100. + i * .1 - ground.sky_offset
		var before: float = motor.Level("spout")
		motor.Render(m, 4410, true)
		blasts += int(motor.Level("spout") > 0. and before == 0.)
	expect(blasts == 2, "two waves blast twice, heard %d times" % blasts)
	ground.clock = 0.
	m.spawn(spec.PlaceAt(spec.PlaceIds[9]))
	m.v.z = 14.
	for tick in 15:
		m.step(1./120., .65, 0., 0., 0., 0., false)
	motor.mix_engine(m, .1, true)
	expect(motor.Level("salt") > .01, "salt crust contact")
	# The shallows of Glass Lake.
	m.spawn(Vector2(1272., -548.))
	m.v.z = 12.
	for tick in 10:
		m.step(1./120., .65, 0., 0., 0., 0., false)
	motor.mix_engine(m, .2, true)
	expect(motor.Level("deep") + motor.Level("shallow") > .01 and motor.Level("entry") > .01, "submerged wheels")
	m.v.z = 28.
	motor.mix_engine(m, .1, true)
	expect(motor.Level("plane") > .01, "high-speed water spray")
	m.spawn(spec.PlaceAt(spec.PlaceIds[2]))
	m.v.z = 12.
	for tick in 10:
		m.step(1./120., .65, 0., 0., 0., 0., false)
	motor.mix_engine(m, .1, true)
	expect(motor.Level("deep") == 0 and motor.Level("plane") == 0 and motor.Level("exit") > .01, "dry bank retires water")
	# A storm is heard from the second it forms, long before its wall has come far.
	ground.fronts = true
	var progress: Vector2 = ground.storm_progress(0.)
	var began := (1. - progress.x) * 480. - progress.y / 23.
	var roar := []
	for age in [.1, 5., 12., 25.]:
		ground.clock = began + age
		ground.sample_air()
		var wall: Vector2 = ground.storm_point(ground.clock, 0., -150.)
		m.p = Vector3(wall.x, 0., wall.y)
		motor.mix_engine(m, .1, true)
		roar.append(motor.Level("gale"))
	expect(roar[1] > roar[0] and roar[2] > roar[1] and roar[3] > roar[2], "a storm grows louder from its first second: %s" % [roar])
	ground.fronts = false
	# Under "Rain" the first drop falls after 15 seconds, and it pours two minutes in.
	ground.monsoon = true
	var drops := {}
	for second in [5., 32., 110.]:
		ground.sky_offset = second - ground.clock
		ground.sample_air()
		motor.mix_engine(m, .1, true)
		drops[second] = [motor.Level("rain"), motor.Level("downpour")]
	expect(drops[5.] == [0., 0.] and drops[32.][0] > .05 and drops[32.][1] < .05 and drops[110.][1] > .2, "drops, then a downpour: %s" % [drops])
	ground.monsoon = false
	ground.sky_offset = 0.
	motor.stop()
	await process_frame
	motor.free()
