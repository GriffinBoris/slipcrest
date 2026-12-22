extends "res://src/sand.gd"

# Each four-tick batch contains the actual sweeps in solver order. A contact
# occupies 30 bytes, so even two four-wheel machines fit in a 1 KiB datagram.
# The host uses the same decoded values as the replica, including for roost.
const DT := 1. / 120.
const STRIDE := 30
const STEPS := 4
const MAX_HITS := 8
const WINDOW := 128
const LIMIT := 2. * PERIOD
var authority := false
var pending := PackedByteArray()
var partial := PackedByteArray()
var ticks := 0
var batches := 0
var applied := 0
var history := {}
var overflow := false
var samples := {}


# A host wheel can query the ground before it cuts. The guest may have
# a camera there instead. Only replayed writes may change the wind list
# or evict a patch, so both solvers keep the same order on long rides.
func _cold_channel(key: Vector2i, channel: int) -> Image:
	if not samples.has(key):
		if samples.size() >= 16:
			samples.clear()
		samples[key] = read_patch(key)
	return samples[key][channel]


func get_tile(key: Vector2i, edges := ALL_EDGES) -> Image:
	if samples:
		samples.erase(key)
	return super.get_tile(key, edges)


func imprint(
	pos: Vector3, last: Vector3, width: float, load_ratio: float, slip: float, _dt: float,
	rotation := 0., radius := .34, omega := 0., heading := Vector2.UP, shear := 0.,
	lateral_slip := 0., loose := .5, plunge := 0., caught := 0., sink := 0.,
	drive_load := 0., tread_type := 0
) -> Vector3:
	# Visual ragdolls on the guest cannot edit the authoritative surface.
	if not authority:
		return Vector3.ZERO
	var delta := Vector2(last.x - pos.x, last.z - pos.z)
	var length := delta.length() / PITCH
	if length > 22. or (length < .025 and slip < 1.) or load_ratio <= 0.:
		return Vector3.ZERO
	var i := pending.size()
	if i >= STRIDE * MAX_HITS:
		overflow = true
		return Vector3.ZERO
	pending.resize(i + STRIDE)
	pending.encode_float(i, pos.x)
	pending.encode_float(i + 4, pos.z)
	pending.encode_half(i + 8, delta.x)
	pending.encode_half(i + 10, delta.y)
	pending[i + 12] = clampi(roundi(width * 500.), 1, 255)
	pending[i + 13] = clampi(roundi(radius * 500.), 1, 255)
	pending.encode_half(i + 14, minf(load_ratio, 64.))
	pending.encode_s16(i + 16, roundi(wrapf(rotation, -PI, PI) * (32767. / PI)))
	# Tread speed in half metres per second. Keep the sign even at a crawl.
	pending[i + 18] = 128 + int(signf(omega)) * clampi(roundi(absf(omega) * radius * 2.), 1, 127)
	pending[i + 19] = roundi(heading.angle() * (128. / PI)) & 255
	var body := shear == 0. and lateral_slip == 0. and slip > 0.
	pending.encode_half(i + 20, slip if body else shear)
	pending.encode_half(i + 22, lateral_slip)
	pending[i + 24] = clampi(roundi(loose * 255.), 0, 255)
	pending[i + 25] = clampi(roundi(plunge * 255.), 0, 255)
	pending[i + 26] = clampi(roundi(caught * 170.), 0, 255)
	pending[i + 27] = clampi(roundi(sink * 1000.), 0, 255)
	pending[i + 28] = clampi(roundi(drive_load * 255.), 0, 255)
	pending[i + 29] = 4 if body else tread_type
	return _cut(pending, i)


func _cut(data_in: PackedByteArray, i: int) -> Vector3:
	var point := Vector3(data_in.decode_float(i), 0., data_in.decode_float(i + 4))
	var before := point + Vector3(data_in.decode_half(i + 8), .0, data_in.decode_half(i + 10))
	var radius := data_in[i + 13] / 500.
	var kind := data_in[i + 29]
	var shear := data_in.decode_half(i + 20)
	var side := data_in.decode_half(i + 22)
	return super.imprint(
		point, before, data_in[i + 12] / 500., data_in.decode_half(i + 14),
		absf(shear) + 1.27 * absf(side), DT, data_in.decode_s16(i + 16) * (PI / 32767.),
		radius, (data_in[i + 18] - 128) / (2. * radius),
		Vector2.from_angle(data_in[i + 19] * (PI / 128.)), .0 if kind == 4 else shear,
		side, data_in[i + 24] / 255., data_in[i + 25] / 255., data_in[i + 26] / 170.,
		data_in[i + 27] / 1000., data_in[i + 28] / 255., kind & 3
	)


# Wind erosion chooses a different patch on alternate riders. Record that
# rider's tile, so the replica never follows an interpolated camera position.
func finish(pair: Array):
	settle(DT)
	var focus: Vector3 = pair[(local_lane + 1) % 2].p
	var key := Vector2i(floori(focus.x / SPAN), floori(focus.z / SPAN))
	wind_at(key, 2)
	var start := partial.size()
	partial.resize(start + 5)
	partial[start] = pending.size() / STRIDE
	partial.encode_s16(start + 1, key.x)
	partial.encode_s16(start + 3, key.y)
	partial.append_array(pending)
	pending.clear()
	ticks += 1
	if ticks % STEPS == 0:
		if history.size() >= WINDOW:
			overflow = true
			return
		batches += 1
		history[batches] = partial
		partial = PackedByteArray()


static func valid_cut(batch: PackedByteArray, at: int) -> bool:
	var h := batch.decode_half(at + 14)
	var dx := batch.decode_half(at + 8)
	var dz := batch.decode_half(at + 10)
	return (
		absf(batch.decode_float(at)) <= LIMIT and absf(batch.decode_float(at + 4)) <= LIMIT
		and dx * dx + dz * dz < .75 and h >= 0. and h <= 64.
		and absf(batch.decode_half(at + 20)) <= 320. and absf(batch.decode_half(at + 22)) <= 200.
		and batch[at + 12] >= 20 and batch[at + 13] >= 80 and batch[at + 29] <= 4
	)


static func valid(batch: PackedByteArray) -> bool:
	var at := 0
	for tick in STEPS:
		if at + 5 > batch.size() or batch[at] > MAX_HITS:
			return false
		var count := batch[at]
		at += 5
		if at + count * STRIDE > batch.size():
			return false
		for j in count:
			if not valid_cut(batch, at):
				return false
			at += STRIDE
	return at == batch.size()


func replay_batch(number: int, batch: PackedByteArray) -> bool:
	if authority or number != applied + 1 or not valid(batch):
		return false
	if ticks % STEPS:
		return false
	var at := 0
	for tick in STEPS:
		at = replay_step(batch, at)
	return true


# The stream validates the entire batch before advancing its byte cursor.
func replay_step(batch: PackedByteArray, at: int) -> int:
	var count := batch[at]
	var focus := Vector2i(batch.decode_s16(at + 1), batch.decode_s16(at + 3))
	at += 5
	for j in count:
		_cut(batch, at)
		at += STRIDE
	settle(DT)
	wind_at(focus, 2)
	ticks += 1
	if ticks % STEPS == 0:
		applied += 1
	return at
