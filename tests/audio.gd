extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var EngineSoundApi = load("res://src/audio/EngineSound.cs")
static var EngineVoiceApi = load("res://src/audio/EngineVoice.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var MotorVoiceApi = load("res://src/audio/MotorVoice.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")

const Sound = preload("res://src/audio/EngineSound.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var checks := 0
var failures := 0
var generator: WeakRef
var retiring: Array[WeakRef] = []


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	test.call_deferred()


func test():
	for bank in [spec.EngineSoundRoad[0], spec.EngineSoundRoad[1], spec.EngineSoundSoil]:
		check_bank(bank, 0)
	for group in [spec.EngineSoundIdles, spec.EngineSoundMids, spec.EngineSoundHighs, spec.EngineSoundExhaust, spec.EngineSoundAttacks]:
		var banks_used := {}
		for bank in group:
			banks_used[bank.data] = true
		expect(banks_used.size() == 6, "six distinct waveforms per engine layer")
	for kind in 6:
		check_bank(spec.EngineSoundIdles[kind], spec.EngineSoundIdlePeriod)
		check_bank(spec.EngineSoundMids[kind], spec.EngineSoundMidPeriod)
		check_bank(spec.EngineSoundHighs[kind], spec.EngineSoundHighPeriod)
		check_bank(spec.EngineSoundExhaust[kind], spec.EngineSoundExhaustPeriod[kind])
	var ground = SandApi.Create(275251)
	EngineSoundApi.buses()
	for kind in 6:
		await check_motor(ground, kind)
	# The mixer retires playbacks asynchronously, especially on shared CI
	# machines. Observe all 48 playback lifetimes without retaining them.
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		retiring = retiring.filter(func(playback): return playback.get_ref() != null)
		if retiring.is_empty():
			break
		await create_timer(.05, true, false, true).timeout
	expect(retiring.is_empty(), "%d mixer playbacks still live after shutdown" % retiring.size())
	await process_frame
	expect(generator.get_ref() != null, "the generator outlives players during their final fade")
	print("Audio: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func check_motor(ground: Sand, kind: int):
	var machine = MachineApi.Create(ground, kind)
	machine.spawn(Vector2.ZERO)
	var dry: PackedVector2Array = EngineVoiceApi.Inspect(spec.EngineSoundExhaust[kind], 0)
	var sport: PackedVector2Array = EngineVoiceApi.Inspect(spec.EngineSoundExhaust[kind], 1)
	var deep: PackedVector2Array = EngineVoiceApi.Inspect(spec.EngineSoundExhaust[kind], 2)
	expect(
		sport.size() == dry.size() and deep.size() == dry.size(),
		"exhaust maintains cycle length"
	)
	expect(edge_energy(sport) > edge_energy(dry) * 1.1, "Sport adds bright harmonics")
	expect(edge_energy(deep) < edge_energy(dry) * .9, "Deep rolls off high frequencies")
	var motor := Sound.new()
	motor.exhaust = kind % 3
	root.add_child(motor)
	motor.setup(kind, kind % 2)
	expect(motor.voices[0].source == spec.EngineSoundIdles[kind], "correct idle")
	expect(motor.voices[1].source == spec.EngineSoundMids[kind], "midrange")
	expect(motor.voices[2].source == spec.EngineSoundHighs[kind], "top end")
	expect(motor.cues[spec.EngineSoundIntake].stream == spec.EngineSoundAttacks[kind], "intake")
	expect(motor.voices[5].source == spec.EngineSoundExhaust[kind] and motor.voices[5].collector == kind % 3, "fitted collector")
	expect(
		motor.voices.size() == 7 and motor.players.size() == 8, "seven streams and one impact"
	)
	expect(motor.players[0].bus == ["Main left", "Main right"][kind % 2], "rider channel")
	if not generator:
		generator = weakref(motor.players[0].stream)
	var playbacks := {}
	for voice in motor.voices:
		playbacks[voice.playback.get_instance_id()] = true
		retiring.append(weakref(voice.playback))
	expect(playbacks.size() == 7, "separate playback buffers for every generator voice")
	machine.throttle = 1.
	machine.rpm = 7650.
	motor.mix_engine(machine, .5, true)
	var power = motor.players[2].volume_linear
	var pitch = motor.players[2].pitch_scale
	if kind == spec.MachineUtv:
		var pressure = motor.players[6].volume_linear
		machine.boost = 1.
		motor.mix_engine(machine, .5, true)
		expect(
			motor.players[6].volume_linear > pressure * 1.3, "turbo pressure drives the intake"
		)
	var unloaded = motor.players[6].volume_linear
	machine.shaft_torque = machine.mass * machine.pull * machine.wheels.back().radius
	motor.mix_engine(machine, .5, true)
	expect(motor.players[6].volume_linear > unloaded * 1.08, "load changes the exhaust at fixed RPM")
	machine.gear_wait = .15
	motor.mix_engine(machine, .5, true)
	expect(motor.players[2].volume_linear < power * .75, "shifting softens exhaust")
	machine.rpm = 6240.
	motor.mix_engine(machine, .5, true)
	expect(motor.players[2].pitch_scale < pitch * .90, "pitch follows engine speed")
	if kind == spec.MachineUtv:
		check_turbo(motor, machine)
	if kind == spec.MachineTruck:
		machine.rpm = 1400.
		for i in 2:
			machine.throttle = 0.
			motor.mix_engine(machine, .5, true)
			machine.throttle = 1.
			motor.mix_engine(machine, .05, true)
			expect(motor.cues[spec.EngineSoundIntake].stream == spec.EngineSoundTruckSurges[i], "alternate V8 attacks")
			motor.mix_engine(machine, .5, true)
			expect(motor.next_surge == 1 - i, "steady throttle cannot trigger a new attack")
	machine.impact = .86
	motor.mix_engine(machine, .016, true)
	expect(motor.players[spec.EngineSoundLand].playing, "landing triggers its own sound")
	retiring.append(weakref(motor.players[spec.EngineSoundLand].get_stream_playback()))
	motor.set_frozen(true)
	expect(motor.players.all(func(item): return item.stream_paused), "all streams pause")
	motor.set_frozen(false)
	motor.mix_engine(machine, 1., false)
	expect(motor.players[2].volume_linear < .0001, "mute silences the engine")
	expect(not motor.players[spec.EngineSoundLand].playing, "mute silences impacts")
	var dry_cues:int = motor.cues.size()
	machine.spawn(Vector2(12868.,228.))
	machine.v.z = 12.
	for tick in 10:
		machine.step(1./120.,.65,0.,0.,0.,0.,false)
	motor.mix_engine(machine,.2,true)
	var water = motor.cues.back()
	expect(motor.cues.size()==dry_cues+1 and water.playing and water.volume_linear>.01, "crossing produces spray audio")
	motor.set_frozen(true)
	expect(water.stream_paused and water.bus == motor.players[0].bus,"spray follows pause and rider bus")
	motor.set_frozen(false)
	machine.spawn(Vector2.ZERO)
	motor.mix_engine(machine,1.,true)
	expect(not water.playing, "water bed retires on dry ground")
	motor.stop()
	# Let the mixer see the stop before its players are unregistered.
	await process_frame
	motor.free()


func check_turbo(motor: Sound, machine: Machine):
	var attacks := []
	var vents := []
	for high in [false, true]:
		machine.rpm = 6500. if high else 1500.
		machine.throttle = 0.
		machine.boost = 0.
		motor.mix_engine(machine, .8, true)
		machine.throttle = 1.
		machine.boost = .95 if high else .32
		motor.mix_engine(machine, .1, true)
		attacks.append(motor.cues[spec.EngineSoundIntake].volume_linear)
		machine.rpm = 6500.
		motor.mix_engine(machine, .3, true)
		machine.throttle = 0.
		motor.mix_engine(machine, .03, true)
		expect(motor.cues[spec.EngineSoundValve].playing, "turbo vents on lift")
		vents.append(motor.cues[spec.EngineSoundValve].volume_linear)
	expect(attacks[1] < attacks[0] * .4, "reopening at high RPM softens the intake")
	expect(vents[1] > 2. * vents[0], "release level follows retained boost")
	machine.throttle = 1.
	motor.mix_engine(machine, 1.3, true)
	machine.throttle = 0.
	motor.mix_engine(machine, .03, true)
	expect(motor.cues[spec.EngineSoundValve].volume_linear > 1.5 * vents[1], "short bursts vent more quietly")


func check_bank(wav: AudioStreamWAV, period: int):
	expect(
		wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo and wav.mix_rate == 44100,
		"uncompressed mono source " + wav.resource_path
	)
	var a = MotorVoiceApi.Create(wav, period, 731).bank
	var source: PackedVector2Array = EngineVoiceApi.Inspect(wav, 0)
	var b = MotorVoiceApi.Create(wav, period, 129).bank
	var seamless := true
	var different := 0
	var starts := {}
	var lengths := {}
	var aligned := true
	for i in 48:
		var previous: int = a.Tail
		var segment: PackedVector2Array = a.Next()
		var other: PackedVector2Array = b.Next()
		if segment != other:
			different += 1
		starts[a.Last] = true
		lengths[segment.size()] = true
		aligned = aligned and a.Last % a.Period == 0 and segment.size() % a.Period == 0
		if i:
			# Both sides of the splice must retain their exact source
			# samples and continue into the next sample without a jump.
			seamless = seamless and segment[0] == source[previous]
			seamless = seamless and segment[a.Overlap - 1] == source[a.Last + a.Overlap - 1]
			seamless = seamless and segment[-1] == source[a.Tail - 1]
	expect(seamless and a.Joins == 47, "continuous source across each splice")
	expect(aligned, "whole firing cycles")
	expect(different > 40, "riders use independent sequences")
	expect(starts.size() > 16 and lengths.size() > 2, "irregular starts and durations")


# Derivative energy relative to the signal is sensitive to spectral
# changes while ignoring volume differences between collectors.
func edge_energy(samples: PackedVector2Array) -> float:
	var delta := 0.
	var energy := 0.
	for i in range(1, samples.size(), 7):
		var edge := samples[i].x - samples[i - 1].x
		delta += edge * edge
		energy += samples[i].x * samples[i].x
	return delta / energy
