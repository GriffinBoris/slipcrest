extends Node
const Voice = preload("res://src/voice.gd")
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
	preload("res://assets/audio/twin.wav"),
	preload("res://assets/audio/triple.wav"),
	preload("res://assets/audio/v8.wav")
]
const SOIL = preload("res://assets/audio/soil.wav")
const LAND := 5
const IDLE_PERIOD := 2304
const MID_PERIOD := 1378
const HIGH_PERIOD := 700
const EXHAUST_PERIOD := [1960, 1960, 980, 490, 980, 980]
var players: Array[AudioStreamPlayer] = []
var voices: Array[Voice] = []
var rng := RandomNumberGenerator.new()
var drift := 0.
var target := 0.
var hold := 0.
var texture_level := 1.
var texture_target := 1.
var previous := 0.
var quad := false
var volume := 1.
var exhaust := 0


func setup(kind: int, side: int):
	quad = kind != 0
	exhaust = clampi(exhaust, 0, 2)
	var sources := SOURCES + [EXHAUST[kind], SOIL]
	# Cycle lengths match tools/sound.py and tools/exhaust.py. An exhaust group is two
	# single-cylinder firings or one complete multi-cylinder pattern.
	var periods := [IDLE_PERIOD, MID_PERIOD, HIGH_PERIOD, 0, 0, 0, EXHAUST_PERIOD[kind], 0]
	rng.randomize()
	for i in sources.size():
		var player := AudioStreamPlayer.new()
		add_child(player)
		player.volume_db = -80.
		player.bus = ["Main left", "Main right"][side] if side >= 0 else "Master"
		players.append(player)
		if i == LAND:
			player.stream = sources[i]
		else:
			var voice := Voice.new(sources[i], periods[i], rng.randi(), exhaust if i == 6 else 0)
			voices.append(voice)
			voice.connect_player(player, sources[i].mix_rate)


func skips() -> int:
	var count := 0
	for voice in voices:
		count += voice.playback.get_skips()
	return count


func set_frozen(frozen: bool):
	for player in players:
		player.stream_paused = frozen


func stop():
	for player in players:
		player.stop()


static func buses() -> void:
	# Decode once during loading so joining a second rider and changing
	# vehicles cannot stall the running generator on its first audio block.
	if DisplayServer.get_name() != "headless":
		for wav in SOURCES + EXHAUST + [SOIL]:
			if wav != SOURCES[LAND]:
				Voice.prepare(wav)
		for wav in EXHAUST:
			Voice.prepare(wav, 1)
			Voice.prepare(wav, 2)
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
	var a: AudioStreamPlayer = players[i]
	a.volume_linear = lerpf(a.volume_linear, level * volume, 1. - exp(-dt * 19.))
	a.pitch_scale = lerpf(a.pitch_scale, hz, 1. - exp(-dt * 18.))


func mix_engine(m, dt: float, on: bool, attenuation := 1.) -> void:
	if players.is_empty():
		return
	for voice in voices:
		voice.refill()
	hold -= dt
	if hold <= 0.:
		hold = rng.randf_range(.17, .69)
		target = rng.randf_range(-1., 1.)
		texture_target = rng.randf_range(.87, 1.13)
	drift = lerpf(drift, target, 1. - exp(-dt * 7.))
	texture_level = lerpf(texture_level, texture_target, 1. - exp(-dt * 5.))
	volume = .735 * attenuation if on else 0.
	var pitch: float = [1., .749, .60, 1.27, .93, .61][m.kind] * [1., .87, 1.115, .82, 1.068][m.motor]
	var rpm: float = m.rpm if m.disabled <= 0. else 1320.
	# All three recording bands follow one engine speed. A gear change
	# now comes from the drivetrain, with a brief cut in exhaust load.
	var rev := smoothstep(1650., 3820., rpm)
	var high := smoothstep(4190., 6480., rpm)
	var load := .53 if m.clutch_pressed else (1. if m.grounded else .71)
	var power: float = (absf(m.throttle) * .59 + .36) * load
	if m.gear_wait > .11:
		power *= .66
	var speed := clampf(m.v.length() / 32., 0., 1.24)
	pitch *= 1. + drift * lerpf(.022, .006, rev)
	var firing := pitch * lerpf((rpm + 1100.) / 136., rpm / 120., high)
	# The larger engines emphasize the pressure pulses over the common
	# mechanical recording. A quieter intake leaves room for the long pipe.
	var mechanical: float = [1., .94, .86, 1., .78, .61][m.kind] * [1., .93, .83][exhaust]
	gain(0, mechanical * sqrt(1. - rev) * .71, minf(firing * IDLE_PERIOD / 44100., 2.), dt)
	gain(
		1,
		mechanical * sqrt(rev * (1. - high)) * power,
		clampf(firing * MID_PERIOD / 44100., .34, 2.),
		dt
	)
	gain(2, mechanical * sqrt(high) * power, maxf(firing * HIGH_PERIOD / 44100., .35), dt)
	var wind_speed := clampf((m.v - m.sand.air).length() / 32., 0., 1.28)
	gain(3, wind_speed * .41 * texture_level, .69 + wind_speed * .54, dt)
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
	var pipe: float = [.24, .30, .48, .32, .58, .73][m.kind] * [1., 1.23, 1.18][exhaust]
	var pressure := power + (.29 if m.kind == m.TRUCK else .09)
	if m.kind == m.UTV:
		# The intake hiss in this bank follows manifold pressure,
		# including the pressure retained across a quick shift.
		pressure = .77 * power + .12 + .34 * m.boost
	gain(6, pipe * pressure, firing / 45., dt)
	# Low, irregular contact noise follows the displaced material. Airborne
	# wheels can still rev, but have no surface to drive this layer.
	var drag: float = 0.
	if m.grounded and m.disabled <= 0.:
		drag = minf(.76, m.sand_work * .58 + m.surface_pulse * .16 + m.side_load * .27)
	gain(7, drag * texture_level, .68 + .49 * speed + .13 * minf(1., m.skid * .3), dt)
	var thump := players[LAND]
	if not on and thump.playing:
		thump.stop()
	var crash: bool = m.disabled >= m.CRASH_TIME - .12
	if (m.impact > previous or (crash and previous < 1.)) and on:
		thump.pitch_scale = .57 if crash else (.78 if quad else 1.0)
		thump.volume_linear = .86 if crash else m.impact * .79
		thump.play()
	previous = 1. if crash else m.impact
