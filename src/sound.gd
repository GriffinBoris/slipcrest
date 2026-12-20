extends Node
const SOURCES = [
	preload("res://assets/audio/idle.wav"),
	preload("res://assets/audio/clutch.wav"),
	preload("res://assets/audio/roar.wav"),
	preload("res://assets/audio/wind.wav"),
	preload("res://assets/audio/scrub.wav"),
	preload("res://assets/audio/land.wav")
]
var loops := []
var previous := 0.
var quad := false
var volume := 1.


func setup(is_quad: bool, side: int):
	quad = is_quad
	if DisplayServer.get_name() == "headless":
		return
	for i in SOURCES.size():
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		voice.stream = SOURCES[i].duplicate()
		voice.volume_db = -80.
		voice.bus = ["Main left", "Main right"][side] if side >= 0 else "Master"
		if i != 5:
			voice.stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			voice.stream.loop_end = int(voice.stream.get_length() * voice.stream.mix_rate)
			voice.play(.21 if side == 1 else 0.)
		loops.append(voice)


static func buses() -> void:
	if AudioServer.get_bus_index("Main left") >= 0:
		return
	for k in 2:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, ["Main left", "Main right"][k])
		AudioServer.set_bus_send(i, "Master")
		var pan := AudioEffectPanner.new()
		pan.pan = -.56 if not k else .56
		AudioServer.add_bus_effect(i, pan)
		AudioServer.set_bus_volume_db(i, -3.)


func gain(i: int, level: float, hz: float, dt: float):
	var a: AudioStreamPlayer = loops[i]
	a.volume_linear = lerpf(a.volume_linear, level * volume, 1. - exp(-dt * 19.))
	a.pitch_scale = lerpf(a.pitch_scale, hz, 1. - exp(-dt * 18.))


func mix_engine(m, dt: float, on: bool) -> void:
	if loops.is_empty():
		return
	volume = .78 if on else 0.
	var pitch := .749 if quad else 1.0
	var rpm: float = m.rpm
	var rev := smoothstep(1410, 3900, rpm)
	var high := smoothstep(4020, 6850, rpm)
	var load := 1. if m.grounded else .71
	var power: float = (absf(m.throttle) * .59 + .36) * load
	if m.gear_wait > .11:
		power *= .66
	var speed := clampf(m.v.length() / 32., 0., 1.24)
	gain(0, (1. - rev) * .71, pitch * (.83 + .26 * rpm / 2500), dt)
	gain(1, rev * (1. - high) * power, pitch * (.37 + rpm / 7100.), dt)
	gain(2, high * power, pitch * (.21 + rpm / 9210.), dt)
	gain(3, speed * .41, .69 + speed * .54, dt)
	gain(
		4,
		(
			minf(.64, .19 * speed + m.skid * .067 + .53 * smoothstep(3., 30., m.wheels.back().slip))
			if m.grounded
			else 0.
		),
		.86 + speed * .36,
		dt
	)
	if m.impact > previous and on:
		loops[5].pitch_scale = .78 if quad else 1.0
		loops[5].volume_linear = m.impact * .79
		loops[5].play()
	previous = m.impact
