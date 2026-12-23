extends "res://src/simulation/terrain/sand.gd"

# Each four-tick batch contains the actual sweeps in solver order. A contact
# occupies 30 bytes, so even two four-wheel machines fit in a 1 KiB datagram.
# The host uses the same decoded values as the replica, including for roost.
const DT := 1. / 120.
const STRIDE := 30
const STEPS := 4
const MAX_HITS := 8
const WINDOW := 128
const LIMIT := 2. * PERIOD
const SweepStream = preload("res://src/simulation/multiplayer/SweepStream.cs")
var stream := SweepStream.new()
var authority: bool:
	get: return stream.Authority
	set(value): stream.Authority = value
var ticks: int:
	get: return stream.Ticks
	set(value): stream.Ticks = value
var batches: int:
	get: return stream.Batches
var applied: int:
	get: return stream.Applied
var history: Dictionary = stream.History
var overflow: bool:
	get: return stream.Overflow
	set(value): stream.Overflow = value


func _init(seed_value: int = 0):
	super(seed_value)
	soil.Stream = stream


func finish(pair: Array):
	stream.Finish(soil, pair[0].p, pair[1].p, storm, fronts, sky_offset, world_seed)


static func valid(batch: PackedByteArray) -> bool:
	return SweepStream.ValidBatch(batch)


func replay_batch(number: int, batch: PackedByteArray) -> bool:
	return stream.ReplayBatch(soil, number, batch, storm, fronts, sky_offset, world_seed)
