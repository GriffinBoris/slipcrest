extends Node
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Voice = preload("res://src/audio/voice.gd")
# In Machine order. Each engine gets its own complete set of moving layers.
const ROAD := [
	preload("res://assets/audio/wind.wav"), preload("res://assets/audio/scrub.wav"),
	preload("res://assets/audio/land.wav")
]
const IDLES := [
	preload("res://assets/audio/mx_idle.wav"), preload("res://assets/audio/atv_idle.wav"),
	preload("res://assets/audio/rail_idle.wav"), preload("res://assets/audio/twin_idle.wav"),
	preload("res://assets/audio/utv_idle.wav"), preload("res://assets/audio/truck_idle.wav")
]
const MIDS := [
	preload("res://assets/audio/mx_mid.wav"), preload("res://assets/audio/atv_mid.wav"),
	preload("res://assets/audio/rail_mid.wav"), preload("res://assets/audio/twin_mid.wav"),
	preload("res://assets/audio/utv_clutch.wav"), preload("res://assets/audio/truck_mid.wav")
]
const HIGHS := [
	preload("res://assets/audio/mx_high.wav"), preload("res://assets/audio/atv_high.wav"),
	preload("res://assets/audio/rail_high.wav"), preload("res://assets/audio/twin_high.wav"),
	preload("res://assets/audio/utv_roar.wav"), preload("res://assets/audio/truck_high.wav")
]
const EXHAUST := [
	preload("res://assets/audio/mx_pipe.wav"), preload("res://assets/audio/atv_pipe.wav"),
	preload("res://assets/audio/rail_pipe.wav"), preload("res://assets/audio/twin_pipe.wav"),
	preload("res://assets/audio/utv_triple.wav"), preload("res://assets/audio/truck_pipe.wav")
]
const ATTACKS := [
	preload("res://assets/audio/mx_attack.wav"), preload("res://assets/audio/atv_attack.wav"),
	preload("res://assets/audio/rail_attack.wav"), preload("res://assets/audio/twin_attack.wav"),
	preload("res://assets/audio/utv_bark.wav"), preload("res://assets/audio/surge_a.wav")
]
const SOIL = preload("res://assets/audio/soil.wav")
const LAND := 5
enum { SHIFT, POP, VALVE, STONES, INTAKE }
const CUES = [
	preload("res://assets/audio/dogbox.wav"), preload("res://assets/audio/overrun.wav"),
	preload("res://assets/audio/utv_bypass.wav"), preload("res://assets/audio/scatter.wav")
]
const TRUCK_SURGES := [
	ATTACKS[Machine.TRUCK], preload("res://assets/audio/surge_b.wav")
]
var next_surge := 0
var cues: Array[AudioStreamPlayer] = []
var last_gear := 0
var manifold := 0.
var throttle_latch := false
var scatter_time := 0.
var takeup := 0.
var previous_boost := 0.
var charge_time := 0.
var doppler := 1.
var lane := 0
var effort := 0.
var cut_time := 0.
var last_land := 0.
var last_bump := 0.
var frozen := false
const IDLE_PERIOD := 2304
const MID_PERIOD := 1764
const HIGH_PERIOD := 980
const EXHAUST_PERIOD := [1960, 1960, 1960, 980, 1960, 1960]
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
	var sources := [IDLES[kind], MIDS[kind], HIGHS[kind]] + ROAD + [EXHAUST[kind], SOIL]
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
	for wav in CUES + [ATTACKS[kind]]:
		var player := AudioStreamPlayer.new()
		add_child(player)
		player.stream = wav
		player.bus = players[0].bus
		cues.append(player)


func skips() -> int:
	var count := 0
	for voice in voices:
		count += voice.playback.get_skips()
	return count


func set_frozen(paused: bool):
	frozen = paused
	for player in players + cues:
		player.stream_paused = paused


func stop():
	# The audio thread needs a chance to retire paused generators when a
	# rider leaves the pause menu for another vehicle or the garage.
	for player in players + cues:
		player.stream_paused = false
		player.stop()


static func buses() -> void:
	# Decode once during loading so joining a second rider and changing
	# vehicles cannot stall the running generator on its first audio block.
	if DisplayServer.get_name() != "headless":
		for wav in IDLES + MIDS + HIGHS + EXHAUST + [ROAD[0], ROAD[1], SOIL]:
			Voice.EngineVoice.Warm(wav, 0)
		for wav in EXHAUST:
			Voice.EngineVoice.Warm(wav, 1)
			Voice.EngineVoice.Warm(wav, 2)
	if AudioServer.get_bus_index("Main left") >= 0:
		return
	# Catch overlapping transients from split screen, crashes and breaches.
	var ceiling := AudioEffectHardLimiter.new()
	ceiling.ceiling_db = -1.2
	AudioServer.add_bus_effect(0,ceiling)
	for channel in [-2,-1,1,2]:
		AudioServer.add_bus()
		var bus := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus,"Nearby %d" % channel)
		AudioServer.set_bus_send(bus,"Master")
		var stereo := AudioEffectPanner.new()
		stereo.pan = channel * .36
		AudioServer.add_bus_effect(bus,stereo)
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
	a.pitch_scale = lerpf(a.pitch_scale, hz * doppler, 1. - exp(-dt * 18.))


func spatial(listener, other, right: Vector3, dt: float):
	var ray: Vector3 = (other.p - listener.p).normalized()
	var speed: float = (other.v - listener.v).dot(ray)
	doppler = lerpf(doppler,clampf(343. / (343. + speed),.85,1.18),1. - exp(-dt*12.))
	var stereo := 2. * right.dot(ray)
	if absf(stereo - lane) > .62:
		lane = roundi(stereo)
		for channel in players + cues:
			channel.bus = "Nearby %d" % lane if lane else "Master"


func play_cue(which: int, amplitude: float, rate: float):
	var player := cues[which]
	player.pitch_scale = rate * rng.randf_range(.924,1.078) * doppler
	player.volume_linear = volume * amplitude
	player.play()


func accents(m, dt: float, on: bool, pitch: float):
	var gas := absf(m.throttle)
	# A short stab of throttle builds less air in the intake than a long pull.
	# Let it discharge between openings so consecutive blips don't all hiss alike.
	if m.kind == m.UTV:
		charge_time = minf(1.4, charge_time + dt) if gas > .23 else maxf(0., charge_time - 4. * dt)
	var previous_load := manifold
	manifold = lerpf(manifold,gas,1. - exp(-dt * (11. if gas > manifold else 6.)))
	takeup = maxf(0.,takeup - dt)
	scatter_time -= dt
	var rate := clampf(.54 + .48*pitch,.79,1.21)
	if not on or m.disabled > 0.:
		for cue in cues:
			if cue.playing:
				cue.stop()
		throttle_latch = false
	elif last_gear:
		if last_gear != m.gear:
			play_cue(SHIFT,.22 + .19 * previous_load,rate)
			takeup = .12
		if gas - previous_load > .31 and not throttle_latch:
			# Reopening at speed should not trigger a second full launch.
			var opening := smoothstep(2100., 5700., m.rpm)
			if m.kind == m.TRUCK and m.rpm < 4200.:
				cues[INTAKE].stream = TRUCK_SURGES[next_surge]
				next_surge = 1 - next_surge
				play_cue(INTAKE, .48 * gas, .94 + .18 * smoothstep(1400.,4200.,m.rpm))
			else:
				var snap := (.22 + .29 * gas) * lerpf(1., .26, opening)
				play_cue(INTAKE, snap, rate * lerpf(.93, 1.22, opening))
			throttle_latch = true
		if throttle_latch and gas < .23:
			if m.rpm > 3600. and previous_load > .25:
				if m.kind == m.UTV and previous_boost > .19:
					var vent := smoothstep(.19, .90, previous_boost)
					var release := smoothstep(.08, 1.20, charge_time)
					var loudness := (.06 + .20 * vent) * lerpf(.35, 1., release)
					play_cue(VALVE, loudness, rate * lerpf(1.35, 1., release))
					charge_time = 0.
				else:
					play_cue(POP,[.17,.28,.21][exhaust],rate)
			throttle_latch = false
		if gas > .72:
			throttle_latch = true
		if m.grounded and scatter_time <= 0.:
			var edge := clampf(.4*m.surface_pulse + .55*m.side_load + .35*m.sand_work,0.,1.)
			if edge > .23 and (m.v.length() > 4. or m.wheels.back().slip > 7.):
				play_cue(STONES,rng.randf_range(.065,.16)*edge,rng.randf_range(.51,1.25))
				scatter_time = rng.randf_range(.49,1.42) * (1.14 - .39 * edge)
	last_gear = m.gear
	previous_boost = maxf(m.boost,previous_boost - dt * 1.4)


# The gain curves place the emphasis on the low exhaust. The two-stroke
# comes on pipe later and the truck retains more body at cruising speed.
const MID_GAIN := [.66, .70, .61, .59, .69, .65]
const TOP_GAIN := [.56, .30, .46, .34, .35, .62]
const PIPE_GAIN := [1.02, 1.04, 1.00, .98, 1.04, 1.01]
const MID_RATE := [31., 27., 24., 37., 22., 23.]
const HIGH_RATE := [54., 45., 39., 57., 45., 37.]
const PIPE_RATE := [48., 44., 40., 48., 45., 40.]


func mix_motor(m, firing: float, idle_speed: float, rpm: float, intake: float, power: float, dt: float):
	var k: int = m.kind
	var engaged := smoothstep(1500., 3200., rpm)
	var running := smoothstep(2350., 5100., rpm)
	var top_end := smoothstep(5300. if k == Machine.TWIN else 4100., 8130., rpm)
	var fill := smoothstep(.12, .71, manifold)
	gain(0, .66 * sqrt(1. - engaged), minf(1.62, idle_speed), dt)
	var middle: float = MID_GAIN[k] * sqrt(engaged * (1. - running * .93)) * (.66 + .36 * fill)
	gain(1, middle, clampf(firing / MID_RATE[k], .7, 2.), dt)
	var upper: float = TOP_GAIN[k] * sqrt(top_end) * intake * (.48 + .52 * fill)
	gain(2, upper, clampf(firing / HIGH_RATE[k], .45, 2.25) * (1. + drift * .004), dt)
	var pressure := power + .12
	if k == Machine.UTV:
		pressure = .79 * power + .13 + .30 * m.boost
	var outlet := lerpf(.27, 1., running) * (1. - .19 * smoothstep(0., .095, takeup))
	var pipe: float = PIPE_GAIN[k] * [1., 1.23, 1.18][exhaust]
	gain(6, pipe * pressure * outlet, clampf(firing / PIPE_RATE[k], .45, 2.25), dt)


func mix_engine(m, dt: float, on: bool, attenuation := 1.) -> void:
	if players.is_empty() or frozen:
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
	volume = .701 * attenuation if on else 0.
	last_land = maxf(0.,last_land-dt)
	var pitch: float = [1., .749, .60, 1.27, .93, .61][m.kind] * [1., .87, 1.115, .82, 1.068][m.motor]
	accents(m,dt,on,pitch)
	var rpm: float = m.rpm if m.disabled <= 0. else 1320.
	# All three recording bands follow one engine speed. A gear change
	# now comes from the drivetrain, with a brief cut in exhaust load.
	var rev := smoothstep(1650., 3820., rpm)
	var high := smoothstep(4190., 6480., rpm)
	var load := .53 if m.clutch_pressed else (1. if m.grounded else .71)
	# Axle torque changes with wheelspin and grade even at constant throttle.
	# Smooth the impulses so contact jitter doesn't become audio crackle.
	var capacity: float = m.mass * m.pull * m.wheels.back().radius
	var torque := clampf(absf(m.shaft_torque) / maxf(1., capacity), 0., 1.)
	effort = lerpf(effort, torque if m.grounded else 0., 1. - exp(-dt * 12.))
	var power: float = (.23 + manifold * (.64 + .17 * effort)) * load
	power *= 1. - .25 * smoothstep(.0,.095,takeup)
	# At the drivetrain's fuel cut, miss short, irregular firing groups.
	cut_time -= dt
	if rpm > 9330. and manifold > .75 and cut_time <= 0.:
		cut_time = rng.randf_range(.09, .17)
	if cut_time > .075:
		power *= 1. - .63 * smoothstep(9330., 10250., rpm)
	if m.gear_wait > .11:
		power *= .57
	var speed := clampf(m.v.length() / 32., 0., 1.24)
	var tuning := pitch
	pitch *= 1. + drift * lerpf(.022,.007,rev)
	var firing := pitch * lerpf((rpm + 1100.) / 136., rpm / 120., high)
	# Idle recordings are already near their natural rate. Keep valve
	# chatter audible on lift while the loaded exhaust falls away.
	var idle_speed := firing * IDLE_PERIOD / 44100. / lerpf(tuning,1.,.42)
	var intake := (.36 + .57 * manifold) * load * (.60 if m.gear_wait > .11 else 1.)
	mix_motor(m, firing, idle_speed, rpm, intake, power, dt)
	var wind_speed := clampf((m.v - m.sand.air).length() / 32., 0., 1.28)
	gain(3, wind_speed * (.14 + .16*wind_speed) * texture_level, .69 + wind_speed * .54, dt)
	gain(
		4,
		(
			minf(.36, .09 * speed + m.skid * .032 + .26 * smoothstep(4., 35., absf(m.wheels.back().slip)))
			if m.grounded
			else 0.
		),
		.86 + speed * .36,
		dt
	)
	# Low, irregular contact noise follows the displaced material. Airborne
	# wheels can still rev, but have no surface to drive this layer.
	var drag: float = 0.
	if m.grounded and m.disabled <= 0.:
		var contact := maxf(smoothstep(.4,8.,m.v.length()),smoothstep(3.,18.,absf(m.wheels.back().slip)))
		drag = minf(.66, m.sand_work * .39 + m.surface_pulse * .24 + m.side_load * .28) * contact
	gain(7, drag * texture_level, .68 + .49 * speed + .13 * minf(1., m.skid * .3), dt)
	var thump := players[LAND]
	if not on and thump.playing:
		thump.stop()
	var crash: bool = m.disabled >= m.CRASH_TIME - .12
	if (m.impact > maxf(.13, previous + .02) or (crash and previous < 1.)) and on and last_land <= 0.:
		last_land = .18
		thump.pitch_scale = (.57 if crash else (.78 if quad else 1.0)) * rng.randf_range(.91,1.08)
		thump.volume_linear = (.81 if crash else m.impact * .69) * attenuation
		thump.play()
	elif on and m.grounded and last_land <= 0. and m.impact < .09:
		# Isolate the attack of a deep bump stop. Shorter and brighter
		# than landing, with a cooldown across the two axles.
		var bump := 0.
		for w in m.wheels:
			if w.contact:
				bump = maxf(bump, w.strike)
		if bump > .58 and last_bump < .32 and m.v.length() > 4.:
			last_land = .26
			thump.pitch_scale = rng.randf_range(1.31,1.63) if quad else rng.randf_range(1.62,1.88)
			thump.volume_linear = .17 * bump * attenuation
			thump.play()
		last_bump = bump
	previous = 1. if crash else m.impact
