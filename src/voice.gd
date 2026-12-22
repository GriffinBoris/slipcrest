extends RefCounted
# The mixer reads from small mono sample banks. Give each rider an
# independent sequence, spliced in sample time instead of on frame edges.
static var decoded: Array[Dictionary] = [{}, {}, {}]
# Godot can still mix a final fade after the player leaves the scene. Its
# playback borrows the generator, so keep that resource alive across rides.
# Each play() still creates its own playback and sample buffer.
static var generators: Dictionary[int, AudioStreamGenerator] = {}
var source: PackedVector2Array
var rng := RandomNumberGenerator.new()
var playback: AudioStreamGeneratorPlayback
var period: int
var overlap: int
var maximum: int
var weights := PackedVector2Array()
var last := -1
var tail := -1
var joins := 0


static func prepare(wav: AudioStreamWAV, exhaust := 0) -> PackedVector2Array:
	if not decoded[0].has(wav):
		assert(wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo)
		var data := wav.data
		var samples := PackedVector2Array()
		samples.resize(data.size() >> 1)
		for i in samples.size():
			samples[i] = Vector2.ONE * (data.decode_s16(2 * i) / 32768.)
		decoded[0][wav] = samples
	if not decoded[exhaust].has(wav):
		decoded[exhaust][wav] = _pipe(decoded[0][wav], exhaust)
	return decoded[exhaust][wav]


# Apply the collector response once before splitting the recording into
# passages. Both riders share the processed samples, never the splice state.
static func _pipe(dry: PackedVector2Array, exhaust: int) -> PackedVector2Array:
	var bank := PackedVector2Array()
	bank.resize(dry.size())
	var sport := exhaust == 1
	# Approximate the first reflection at a short or a long open outlet,
	# then shape the direct pulse around a 315 Hz crossover at 44.1 kHz.
	var delay := 38 if sport else 172
	var low := 0.
	for i in range(-200, dry.size()):
		var x := dry[i].x
		low += .04389 * (x - low)
		if i < 0:
			continue
		var echo := dry[i - delay].x
		var level := (
			2.27 * x - 1.46 * low - .22 * echo if sport else .57 * x + 1.08 * low + .22 * echo
		)
		bank[i] = Vector2.ONE * tanh(level)
	return bank


func _init(wav: AudioStreamWAV, cycle: int, seed_value: int, exhaust := 0):
	source = prepare(wav, exhaust)
	rng.seed = seed_value
	period = maxi(cycle, 1)
	overlap = (cycle * 2 if cycle > 0 else 1232)
	maximum = floori(wav.mix_rate * .32 / period) * period
	weights.resize(overlap)
	for i in overlap:
		var f := smoothstep(0., float(overlap - 1), float(i))
		var pair := Vector2(1. - f, f)
		# Recorded firings have only partial correlation. Compensate
		# for the dip in power when the two takes are out of phase.
		weights[i] = pair.lerp(pair.normalized(), .72) if cycle else pair.normalized()


func connect_player(player: AudioStreamPlayer, rate: int):
	if not generators.has(rate):
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = rate
		generator.buffer_length = .8
		generators[rate] = generator
	player.stream = generators[rate]
	# Prepare the first block before locking. The audio thread must not
	# read the empty queue between play() and the first push.
	var first := next_segment()
	AudioServer.lock()
	player.play()
	playback = player.get_stream_playback()
	playback.push_buffer(first)
	AudioServer.unlock()
	refill()


func next_segment() -> PackedVector2Array:
	# Tonal sources advance by whole combustion cycles. Randomly skip
	# through the bank without immediately revisiting the same passage.
	var count := rng.randi_range(ceili(maximum * .5 / period), maximum / period) * period
	var stop := (source.size() - count - overlap) / period
	var start := rng.randi_range(0, stop) * period
	if last >= 0 and absi(last - start) < maximum:
		start = (start + (stop / 2) * period) % ((stop + 1) * period)
	var block := source.slice(start, start + count)
	if tail >= 0:
		for i in overlap:
			block[i] = source[tail + i] * weights[i].x + block[i] * weights[i].y
		joins += 1
	last = start
	tail = start + count
	return block


func refill():
	while playback.can_push_buffer(maximum):
		var block := next_segment()
		if block.is_empty() or not playback.push_buffer(block):
			break
