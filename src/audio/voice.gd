extends RefCounted

# Keep generator ownership with Godot through the audio thread's final fade.
# The numerical bank and sample cursor are independent of player lifetime.
const EngineVoice = preload("res://src/audio/EngineVoice.cs")
static var generators: Dictionary[int, AudioStreamGenerator] = {}
var playback: AudioStreamGeneratorPlayback
var bank := EngineVoice.new()
var source: AudioStreamWAV
var collector: int
var joins: int:
	get: return bank.Joins


func _init(wav: AudioStreamWAV, cycle: int, seed_value: int, exhaust := 0):
	source = wav
	collector = exhaust
	bank.Configure(wav, cycle, seed_value, exhaust)


func connect_player(player: AudioStreamPlayer, rate: int):
	if not generators.has(rate):
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = rate
		generator.buffer_length = .8
		generators[rate] = generator
	player.stream = generators[rate]
	# Prepare the first block before locking. The audio thread must not
	# read the empty queue between play() and the first push.
	var first: PackedVector2Array = bank.Next()
	AudioServer.lock()
	player.play()
	playback = player.get_stream_playback()
	playback.push_buffer(first)
	AudioServer.unlock()
	refill()


func refill():
	while playback.can_push_buffer(bank.Maximum):
		var block: PackedVector2Array = bank.Next()
		if block.is_empty() or not playback.push_buffer(block):
			break
