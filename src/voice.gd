extends RefCounted
# The mixer reads from small mono sample banks. Give each rider an
# independent sequence, spliced in sample time instead of on frame edges.
static var decoded := {}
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


static func prepare(wav: AudioStreamWAV) -> PackedVector2Array:
	if not decoded.has(wav):
		assert(wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo)
		var data := wav.data
		var samples := PackedVector2Array()
		samples.resize(data.size() >> 1)
		for i in samples.size():
			samples[i] = Vector2.ONE * (data.decode_s16(2 * i) / 32768.)
		decoded[wav] = samples
	return decoded[wav]


func _init(wav: AudioStreamWAV, cycle: int, seed_value: int):
	source = prepare(wav)
	rng.seed = seed_value
	period = maxi(cycle, 1)
	overlap = (cycle if cycle > 0 else 1232)
	maximum = floori(wav.mix_rate * .32 / period) * period
	weights.resize(overlap)
	for i in overlap:
		var f := smoothstep(0., float(overlap - 1), float(i))
		var pair := Vector2(1. - f, f)
		# Correlated engine cycles add in phase. Wind and grit are noise,
		# so use equal power for those transitions.
		weights[i] = pair if cycle else pair.normalized()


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
		if not playback.push_buffer(next_segment()):
			break
