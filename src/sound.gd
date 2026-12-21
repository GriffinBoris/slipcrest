extends Node
const SOURCES = [
	preload("res://assets/audio/idle.wav"),
	preload("res://assets/audio/clutch.wav"),
	preload("res://assets/audio/roar.wav"),
	preload("res://assets/audio/wind.wav"),
	preload("res://assets/audio/scrub.wav"),
	preload("res://assets/audio/land.wav")
]
const EXHAUST := [
	preload("res://assets/audio/single.wav"),
	preload("res://assets/audio/single.wav"),
	preload("res://assets/audio/flatfour.wav"),
	preload("res://assets/audio/twin.wav")
]
var loops := []
var previous := 0.
var quad := false
var volume := 1.


func setup(kind: int, side: int):
	quad = kind != 0
	if DisplayServer.get_name() == "headless":
		return
	var sources := SOURCES + [EXHAUST[kind], preload("res://assets/audio/soil.wav")]
	for i in sources.size():
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		voice.stream = sources[i].duplicate()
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
	volume = .735 if on else 0.
	var pitch: float = [1., .749, .60, 1.27][m.kind] * [1., .87, 1.115][m.motor]
	var rpm: float = m.rpm if m.disabled <= 0. else 1320.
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
	var wind_speed := clampf((m.v - m.sand.air).length() / 32., 0., 1.28)
	gain(3, wind_speed * .41, .69 + wind_speed * .54, dt)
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
	var pipe: float = [.24, .30, .48, .32][m.kind]
	gain(6, pipe * (power + .09), rpm / 5400., dt)
	# Low, irregular contact noise follows the displaced material. Airborne
	# wheels can still rev, but have no surface to drive this layer.
	var drag: float = 0.
	if m.grounded and m.disabled <= 0.:
		drag = minf(.76, m.sand_work * .58 + m.surface_pulse * .16 + m.side_load * .27)
	gain(7, drag, .68 + .49 * speed + .13 * minf(1., m.skid * .3), dt)
	var crash: bool = m.disabled >= m.CRASH_TIME - .12
	if (m.impact > previous or (crash and previous < 1.)) and on:
		loops[5].pitch_scale = .57 if crash else (.78 if quad else 1.0)
		loops[5].volume_linear = .86 if crash else m.impact * .79
		loops[5].play()
	previous = 1. if crash else m.impact
