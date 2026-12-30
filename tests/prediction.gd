extends "res://tests/shared_ground.gd"

static var FriendPoseApi = load("res://src/network/FriendPose.cs")

# Deterministic two-way delay with skipped packets, camera-visible frame
# corrections and both sets of tires working a few metres apart.
func run():
	var a = make_player(spec.MachineRail)
	var b = make_player(spec.MachineRail)
	a.session.link.hosting = true
	a.session.link.theirs = b.session.link.mine
	b.session.link.theirs = a.session.link.mine
	a.session.begin(a)
	b.session.begin(b)
	var pred = b.session.prediction
	var stream = b.session.link.soil
	var partner = a.session.remote
	var local = b.riders[0]
	var incoming := []
	var outgoing := []
	var cuts := []
	var sent := 0
	var old := Vector3.ZERO
	var correction := 0.
	var raw := 0.
	var stale := 0
	var valid := true
	var largest := 0
	var gap := 0.
	var separation := Vector3.ZERO
	var relative_move := Vector3.ZERO
	var spacing_error := 0.
	var spacing_jump := 0.
	var reversals := 0
	var covered := 0.
	var max_step := 0.
	var backlog := 0
	var poses := 0
	var predicted := false
	var gauge_error := 0.
	var early := false
	var shown: Vector3 = local.p
	var last_move := Vector3.ZERO
	var worst_change := 0.
	for t in 672:
		# Full throttle would only dig the pit deeper. Half of it pulls them out.
		var input := [1. if t < 100 else .6, 1. if t < 100 else 0., .045 if t >= 240 and t < 339 else 0., 0., 0., false]
		if t < 24:
			input = spec.RideStateRest
		b.advance(DT, [input])
		if t == 28:
			early = local.throttle > 0. and partner.throttle == 0.
		if t % 4 == 0 and t % 68 != 0:
			var p = RideStateApi.request(input, false, 0, 0, stream)
			p = pred.append_history(p)
			outgoing.append([t + [5, 3, 8, 4][(t / 4) % 4], p])
		while outgoing and outgoing[0][0] <= t:
			a.session._request(a, outgoing.pop_front()[1], Time.get_ticks_msec())
		a.advance(DT, [input])
		if t % 2 == 0:
			while cuts and cuts[0][0] <= t:
				var n: int = cuts.pop_front()[1]
				valid = valid and stream.receive(n, a.sand.history[n])
			var start: int = b.sand.ticks
			valid = valid and stream.pump(b.sand, 2. * DT)
			largest = maxi(largest, b.sand.ticks - start)
			backlog = maxi(backlog, a.sand.ticks - b.sand.ticks)
		if a.sand.batches > sent:
			sent += 1
			a.session.link.soil.sent = sent
			cuts.append([t + [6, 13, 3, 5][sent % 4], sent])
		if t % 5 == 0 and t % 85 != 55:
			var packet = RideStateApi.snapshot(a.session.pair(a), a.tow, b.session.link.mine, 0, 0, 0, a.session.prediction.ack, a.sand.ticks)
			valid = valid and packet.size() + spec.FriendLinkHeader + 14 <= spec.FriendLinkMtu
			incoming.append([t + [5, 10, 4, 7, 4][(t / 5) % 5], packet])
		while incoming and incoming[0][0] <= t:
			var before: Vector3 = local.p + pred.timeline.LocalShift
			old = local.p
			var data: PackedByteArray = incoming.pop_front()[1]
			# The delivery schedule advances in fixed ticks. A loaded test
			# runner can take over 250 ms to simulate a much shorter gap,
			# which would incorrectly exercise the reconnect path.
			var delta: float = (data.decode_u32(spec.RideStateClock + 4) - pred.host_tick) * DT
			var depth := data.decode_float(spec.RideStateHeader + FriendPoseApi.byte_count(a.riders[0]) + 4 * spec.FriendPoseRutWord)
			var expected_gauge := lerpf(local.rut_gauge, depth, 1. - exp(-8. * delta))
			b.session._snapshot(b, data, roundi((t + 1) * DT * 1000.))
			if t > 40:
				gauge_error = maxf(gauge_error, absf(local.rut_gauge - expected_gauge))
			valid = valid and pred.host_tick == data.decode_u32(spec.RideStateClock + 4)
			if t > 40:
				correction = maxf(correction, before.distance_to(local.p + pred.timeline.LocalShift))
				raw = maxf(raw, old.distance_to(local.p))
			poses += 1
		if t == 105:
			predicted = b.sand.ticks < a.sand.ticks and b.sand.tiles.size() > 0 and local.rut_depth > 0.
		if t >= 239:
			var exact: Vector3 = local.p
			var pair: Array = b.session.pair(b)
			pred.present(pair)
			gap = maxf(gap, local.p.distance_to(partner.p))
			# Both display poses must stay on the same timeline. Measuring
			# the guest alone misses a frozen or trailing neighbour.
			var expected: Vector3 = a.riders[0].p - partner.p
			var displayed: Vector3 = b.session.remote.p - local.p
			var relative_step := displayed - separation
			var movement: Vector3 = local.p - shown
			if t >= 241:
				spacing_error = maxf(spacing_error, displayed.distance_to(expected))
				spacing_jump = maxf(spacing_jump, relative_step.distance_to(relative_move))
				if movement.dot(partner.v) < 0.:
					reversals += 1
			separation = displayed
			relative_move = relative_step
			if t >= 241:
				worst_change = maxf(worst_change, movement.distance_to(last_move))
			last_move = movement
			if t >= 240 and movement.length() < .0001:
				stale += 1
			covered += movement.length()
			shown = local.p
			if t >= 240:
				max_step = maxf(max_step, movement.length())
			pred.restore(pair)
			valid = valid and exact == local.p
	print("  %d poses, %.3f m max correction before filtering, %.6f m displayed, %.3f m peak step change" % [poses, raw, correction, worst_change])
	print("  %.1f m driven, %.2f m max host gap, %d frozen ticks, peak %d soil steps, %d ticks behind" % [covered, gap, stale, largest, backlog])
	print("  Peak relative error %.3f m, step change %.3f m, backward ticks %d" % [spacing_error, spacing_jump, reversals])
	expect(spacing_error < .40, "close riders stay aligned across delayed snapshots")
	expect(reversals == 0 and spacing_jump < .075, "no backward corrections or sudden relative jumps")
	expect(gauge_error < .00001, "guest readout samples each confirmed cut once")
	expect(early, "guest responds before the host receives throttle")
	expect(predicted, "predict suspension in moving sand before all cuts arrive")
	expect(valid and poses > 100 and pred.ack > 620, "bounded inputs and poses all applied")
	expect(raw > .002 and correction < .0001 and worst_change < .12, "no instantaneous reconciliation jump")
	expect(covered > 25. and gap < 3. and stale == 0 and max_step < .7, "bounded tracking and uninterrupted motion")
	expect(largest <= 4 and backlog < 28, "pace bunched sand traffic across frames")
	for msg in cuts:
		stream.receive(msg[1], a.sand.history[msg[1]])
	for i in 25:
		stream.pump(b.sand, 2. * DT)
	expect(matches(a.sand, b.sand), "predicting on shared ruts never writes speculative soil")
	for i in 42:
		b.advance(DT, [GAS])
	var frozen: Vector3 = local.p
	b.advance(DT, [GAS])
	expect(frozen == local.p and pred.timeline.Stored <= spec.PredictionMaxLead, "stop extrapolation on outage")
	var bad = RideStateApi.request(GAS, false, 0, 0, stream)
	bad = pred.append_history(bad)
	var ack: int = a.session.prediction.ack
	bad[20] = 255
	expect(RideStateApi.controls(bad).is_empty(), "reject invalid throttle inside redundant history")
	bad.resize(21)
	expect(RideStateApi.controls(bad).is_empty() and a.session.prediction.ack == ack, "reject truncated sample")
	a.free()
	b.free()
	print("Prediction: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
