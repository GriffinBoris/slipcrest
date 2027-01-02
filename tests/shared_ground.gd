extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RideSandApi = load("res://src/simulation/multiplayer/RideSand.cs")
static var RideStateApi = load("res://src/network/RideState.cs")
static var Rain = load("res://tests/RainFixture.cs")
const Game = preload("res://src/main.tscn")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Terrain = preload("res://src/simulation/multiplayer/RideSand.cs")
const Stream = preload("res://src/simulation/multiplayer/SandStream.cs")
# Level, loose sand above Glass Lake.
const SAND := Vector2(1376.,-740.)
const DT := 1. / 120.
const GAS := [1., 0., 0., 0., 0., false]
const DIG := [1., 1., 0., 0., 0., false]
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func make_player(model: int):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	g.selection[0] = model
	g.menu_pad = -2
	g.session.link.mine = g.session.profile(g)
	g.session.link.phase = "riding"
	g.session.link.prepare_world(g.session.link.mine, 0, 0)
	return g


# Drive the actual packet handlers with an in-memory transport. Check UDP
# reordering separately and run the public relay in the opt-in friend test.
func request(a, b, controls: Array):
	var commands: Array = b.session.commands
	var action: int = commands.front() if commands else 0
	var packet = RideStateApi.request(controls, action, b.session.serial + int(action > 0), b.session.link.soil)
	a.session._request(a, packet, Time.get_ticks_msec())


func sync_pair(a, b):
	var stream: Stream = b.session.link.soil
	a.session.link.soil.sent = a.sand.batches
	for n in a.sand.history:
		if not stream.receive(n, a.sand.history[n]):
			return false
	if not stream.drain(b.sand):
		return false
	var packet = RideStateApi.snapshot(a.session.pair(a), a.tow, b.session.link.mine,
		a.session.serial, a.session.notice, a.session.message)
	if packet.size() + spec.FriendLinkHeader + 14 > spec.FriendLinkMtu:
		return false
	b.session.last_pose = 0
	b.session._snapshot(b, packet, Time.get_ticks_msec())
	return b.session.last_pose > 0


func step(a, b, left: Array, right: Array) -> bool:
	request(a, b, right)
	for i in 4:
		a.advance(DT, [left])
		b.advance(DT, [right])
	return sync_pair(a, b)


# A host and its guest on the same ground.
func make_pair(hosts: int, guests: int) -> Array:
	var a = make_player(hosts)
	var b = make_player(guests)
	a.session.link.hosting = true
	a.session.link.theirs = b.session.link.mine
	b.session.link.theirs = a.session.link.mine
	a.session.begin(a)
	b.session.begin(b)
	return [a, b]


func cruise(m, speed: float) -> Array:
	return [clampf(.3 + (speed - m.v.length()) * .35, 0., 1.), 0., 0., 0., 0., false]


# The guest plays ahead of its host, over wires that deliver late and by turns. Both are asked at
# every tick what they do. Returns whether all of it arrived, and how far the guest was set right.
func ride_ahead(a, b, ticks: int, host: Callable, guest: Callable) -> Dictionary:
	var stream = b.session.link.soil
	var poses := []
	var inputs := []
	var ground := []
	var sent := 0
	var worst := 0.
	var valid := true
	for t in ticks:
		var input: Array = guest.call(t)
		b.advance(DT, [input])
		if t % 4 == 0 and t % 68 != 0:
			inputs.append([t + [5, 3, 8, 4][(t / 4) % 4], b.session.prediction.append_history(RideStateApi.request(input, 0, 0, stream))])
		while inputs and inputs[0][0] <= t:
			a.session._request(a, inputs.pop_front()[1], Time.get_ticks_msec())
		a.advance(DT, [host.call(t)])
		if t % 2 == 0:
			while ground and ground[0][0] <= t:
				var n: int = ground.pop_front()[1]
				valid = valid and stream.receive(n, a.sand.history[n])
			valid = valid and stream.pump(b.sand, 2. * DT)
		if a.sand.batches > sent:
			sent += 1
			a.session.link.soil.sent = sent
			ground.append([t + [6, 13, 3, 5][sent % 4], sent])
		if t % 5 == 0 and t % 85 != 55:
			poses.append([t + [5, 10, 4, 7, 4][(t / 5) % 5], RideStateApi.snapshot(a.session.pair(a), a.tow, b.session.link.mine, 0, 0, 0, a.session.prediction.ack, a.sand.ticks)])
		while poses and poses[0][0] <= t:
			var old: Vector3 = b.riders[0].p
			b.session._snapshot(b, poses.pop_front()[1], roundi((t + 1) * DT * 1000.))
			if t > 40: worst = maxf(worst, old.distance_to(b.riders[0].p))
	return {"worst": worst, "valid": valid}


func matches(a: Terrain, b: Terrain) -> bool:
	if a.ticks != b.ticks or a.tiles.size() != b.tiles.size() or a.grains.state != b.grains.state:
		return false
	for k in a.tiles:
		if a.encoded_patch(k) != b.encoded_patch(k):
			return false
	return true


# The remote peer reads these fields using Godot's half-float codec.
# Use values between representable steps and test both signs.
func contact_wire():
	var host := Terrain.new()
	host.authority = true
	var delta := Vector3(-.12346, 0., .20859)
	host.imprint(Vector3.ZERO, delta, .26, 1.2349, 6., DT, 0., .34, 7., Vector2.UP, -3.2478, 2.6789)
	var payload: PackedByteArray = host.stream.Drain(8)
	var expected := payload.duplicate()
	expected.encode_half(8, delta.x)
	expected.encode_half(10, delta.z)
	expected.encode_half(14, 1.2349)
	expected.encode_half(20, -3.2478)
	expected.encode_half(22, 2.6789)
	expect(payload.size() == spec.RideSandStride and payload == expected, "native and Godot contact encoding match")
	var batch := PackedByteArray([1, 0, 0, 0, 0])
	batch.append_array(payload)
	batch.resize(batch.size() + 15)
	expect(RideSandApi.valid(batch) and not RideSandApi.valid(batch.slice(0,-1)), "only complete batches are accepted")
	batch.encode_half(5 + 20, NAN)
	expect(not RideSandApi.valid(batch), "reject non-finite shear before applying any cut")


func run():
	contact_wire()
	var a = make_player(spec.MachineMx)
	var b = make_player(spec.MachineRail)
	a.session.link.hosting = true
	a.session.link.theirs = b.session.link.mine
	b.session.link.theirs = a.session.link.mine
	a.session.begin(a)
	b.session.begin(b)
	var host: Machine = a.riders[0]
	var guest: Machine = a.session.remote
	host.spawn(SAND)
	guest.spawn(SAND + Vector2(0., -6.))
	var invalid: PackedByteArray = PackedByteArray([9,0,0,0]) + b.session.link.mine + a.session.snapshot(a)
	invalid.encode_float(invalid.size() - 4, NAN)
	var before: int = b.session.link.last_heard
	b.session.link._handle(4, invalid, before + 1)
	expect(b.session.link.last_heard == before and b.session.link.received == 0 and not b.session.link.paused and b.session.link.theirs == a.session.link.mine, "invalid snapshot cannot replace the host vehicle")
	var frames := true
	for i in 210:
		if not step(a, b, DIG, spec.RideStateRest):
			frames = false
	expect(frames, "all digging frames decode")
	expect(matches(a.sand, b.sand), "identical height, pressure, buried floor and generator state after digging")
	var at: Vector3 = host.wheels.back().hit
	var depth: float = -b.sand.offset(at.x, at.z)
	print("  Shared dig %.1f inches, %d terrain batches" % [depth / .0254, b.sand.applied])
	expect(depth > .28, "guest sees deep hole at the host rear wheel, %.2f m" % depth)
	host.spawn(SAND + Vector2(7., 0.))
	# The rail straddles the centre line. Put the left tire on the hole.
	guest.spawn(Vector2(at.x - guest.wheels[0].anchor.x, at.z - 3.65))
	var lowest := 0.
	for i in 55:
		if not step(a, b, spec.RideStateRest, GAS):
			frames = false
		for wheel in guest.wheels:
			if wheel.contact:
				lowest = maxf(lowest, -a.sand.offset(wheel.hit.x, wheel.hit.z))
	print("  Deepest cut under moving guest %.1f inches" % [lowest / .0254])
	expect(lowest > .16 and guest.total > 3., "guest tire crosses the host excavation")
	expect(guest.p.distance_to(b.riders[0].p) < .001, "guest follows physical chassis")
	expect(matches(a.sand, b.sand), "guest's tire cuts reach both screens")
	expect(frames, "moving guest frames decode")
	var journal := ConfigFile.new()
	b.pit.save_book(journal)
	expect(journal.get_value("journal0", "distance", 0.) > 1., "guest keeps local journal distance")
	host.spawn(SAND + Vector2(15., 6.))
	guest.spawn(SAND + Vector2(15., 0.))
	sync_pair(a, b)
	b.press(-2, "tow")
	request(a, b, spec.RideStateRest)
	request(a, b, spec.RideStateRest)
	expect(a.tow.attached, "one guest hook request despite repeated datagrams")
	expect(sync_pair(a, b) and b.tow.attached, "guest sees attachment")
	expect(b.tow.pins[0].distance_to(a.tow.pins[1]) < .002 and b.tow.pair[0] == b.riders[0], "local ends of strap match")
	host.p.z += .58
	host.v.z = .88
	step(a, b, GAS, spec.RideStateRest)
	expect(a.tow.pull > 0. and guest.v.z > 0., "tension accelerates guest")
	expect(absf(a.tow.pull - b.tow.pull) < 5. and b.tow.tension > 0., "both see force")
	a.press(-2, "tow")
	sync_pair(a, b)
	expect(not a.tow.attached and not b.tow.attached, "host detaches both")
	host.spawn(SAND + Vector2(22., 0.))
	guest.spawn(SAND + Vector2(22.75, 0.))
	host.v.x = 4.
	guest.v.x = -1.
	expect(step(a, b, spec.RideStateRest, spec.RideStateRest), "impact frame decodes")
	expect(guest.v.x > -.6 and host.impact > 0., "glancing contact transfers momentum")
	expect(guest.v.distance_to(b.riders[0].v) < .001, "one collision impulse on each screen")
	guest.v = Vector3(0., 0., 6.)
	guest.physics.Crash(guest.v, Vector3.ZERO)
	expect(sync_pair(a, b) and b.riders[0].disabled > 3., "crash and respawn clock")
	b.press(-2, "reset")
	step(a, b, spec.RideStateRest, spec.RideStateRest)
	expect(guest.disabled > 0. and not guest.can_rise, "the throw is seen out first")
	for i in ceili(spec.MachineThrowTime * 120.):
		step(a, b, spec.RideStateRest, spec.RideStateRest)
	expect(guest.disabled <= 0. and b.riders[0].disabled <= 0., "guest gets up on both")
	# Side by side down a stream in the woods, then along the wet beach.
	for line in [[Vector2(-498.,-578.), .72], [Vector2(2986.,102.5), PI]]:
		var across := Vector2(cos(line[1]), -sin(line[1])) * 1.6
		host.spawn(line[0] - across, line[1])
		guest.spawn(line[0] + across, line[1])
		var wet := false
		var cut := 0.
		for i in 180:
			if not step(a, b, GAS, GAS):
				frames = false
			for wheel in guest.wheels:
				if wheel.contact and wheel.moisture > .5:
					wet = true
					cut = maxf(cut, -b.sand.offset(wheel.hit.x, wheel.hit.z))
		expect(frames and wet and cut > .01, "guest feels and cuts wet ground")
		expect(matches(a.sand, b.sand), "identical wet floor, pressure and ruts")
		expect(guest.p.distance_to(b.riders[0].p) < .001, "guest tracks the wet chassis")
	# Side by side along a worn track, from the first drops until it is mud. The clock of the host
	# is the sky of both.
	var track: Vector3 = Rain.Muddiest()
	a.sand.monsoon = true
	b.sand.monsoon = true
	var dry: float = a.sand.soil.Rained(track.x, track.y)
	for lap in 20:
		host.spawn(Vector2(track.x - 2.2, track.y), track.z)
		guest.spawn(Vector2(track.x + 2.2, track.y), track.z)
		for i in 105:
			if not step(a, b, GAS if i % 40 < 30 else spec.RideStateRest, GAS if i % 30 < 20 else spec.RideStateRest):
				frames = false
	var wet: float = a.sand.soil.Rained(track.x, track.y)
	expect(frames and dry < .1 and wet > .8 and is_equal_approx(wet, b.sand.soil.Rained(track.x, track.y)), "it pours on both, %.2f to %.2f wet" % [dry, wet])
	expect(matches(a.sand, b.sand) and guest.p.distance_to(b.riders[0].p) < .001, "identical ruts in the mud")
	a.pause_ride()
	var travel = guest.total
	for i in 26:
		step(a, b, spec.RideStateRest, GAS)
	expect(guest.total > travel + .4 and matches(a.sand, b.sand), "guest keeps driving while host menu open")
	a.garage()
	b.garage()
	a.free()
	b.free()
	ordering()
	powered_banks()
	revisit()
	print("Shared ground: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func ordering():
	var a := Terrain.new()
	a.authority = true
	var b := Terrain.new()
	var stream := Stream.new()
	var pair := [MachineApi.Create(a, spec.MachineTruck), MachineApi.Create(a, spec.MachineTruck)]
	for tick in 12:
		for i in 8:
			a.imprint(Vector3(i, 0., .1 * tick), Vector3(i, 0., .1 * (tick-1)), .31, 1., 9., DT)
		a.finish(pair)
	expect(a.history[1].size() + spec.FriendLinkHeader + 4 <= spec.FriendLinkMtu, "eight wheel batch fits a datagram")
	expect(stream.receive(3, a.history[3]) and stream.drain(b) and stream.missing and b.ticks == 0, "wait for missing batch")
	expect(stream.receive(1, a.history[1]), "receive the delayed prefix")
	var ack := PackedByteArray(RideStateApi.request(GAS, 0, 0, stream))
	expect(ack[7] == 1 and ack.decode_u32(12) == 1 and stream.played == 0, "report the next gap before playing the prefix")
	expect(stream.drain(b) and b.ticks == 4, "drain contiguous prefix only")
	var broken: PackedByteArray = a.history[2].duplicate()
	broken.encode_float(5, NAN)
	expect(not stream.receive(2, broken) and not stream.receive(2, a.history[2].slice(0, -1)), "reject malformed contact")
	expect(not stream.receive(9999, a.history[2]), "bounded replay window")
	expect(stream.receive(2, a.history[2]) and stream.drain(b) and matches(a, b), "retransmission repairs lost batch")
	expect(stream.receive(2, a.history[2]) and stream.drain(b) and matches(a, b), "duplicate cannot dig twice")
	var tx := Recorder.new()
	tx.socket = PacketPeerUDP.new()
	tx.phase = "riding"
	tx.soil.flush(tx, a, 100)
	expect(tx.sent_batches == [1, 2, 3], "send ordered soil")
	tx.soil.acknowledge(a, 1, true)
	tx.soil.flush(tx, a, 133)
	expect(tx.sent_batches == [1, 2, 3, 2], "promptly repair a reported UDP gap")
	tx.soil.acknowledge(a, 2, false)
	tx.soil.flush(tx, a, 150)
	tx.soil.flush(tx, a, 360)
	expect(tx.sent_batches == [1, 2, 3, 2, 3], "a lost final batch retries without a later packet")
	tx.soil.acknowledge(a, 3, false)
	tx.soil.flush(tx, a, 690)
	expect(tx.sent_batches.size() == 5 and a.history.is_empty(), "acknowledged batches retire")
	tx.soil.sent = 34
	expect(tx.soil.channel.BeginSend(true,700)==19 and tx.soil.channel.BeginSend(true,701)==0,
		"cover later holes once while waiting for the old gap")
	expect(tx.soil.channel.BeginSend(false,950)==0, "the ordered relay never sends UDP repairs")


const Recorder = preload("res://tests/fixtures/SharedGroundRecorder.cs")


func revisit():
	var a := Terrain.new()
	var b := Terrain.new()
	for world: Terrain in [a, b]:
		world.resident_limit = 2
		for i in 4:
			world.add(Vector2i(128 * i, 0), -.26, .9, false)
			world.add(Vector2i(128 * i, 0), .01, 0., false)
	var point := Vector2i.ZERO
	expect(a.archived.has(point) and is_equal_approx(a.offset(0., 0.), -.25), "read an old pit")
	expect(a.packed(0., 0.) > .0 and a.buried_floor(0., 0.) > .1, "read old compaction and substrate")
	expect(a.tiles.keys() == b.tiles.keys() and a.archived.keys() == b.archived.keys(),
		"only one rider inspected an old patch, neither wind schedule changed")
	for world: Terrain in [a, b]:
		world.add(point, .1, 0., false)
		world.add(Vector2i(512, 0), -.2, .8, false)
		world.add(Vector2i(640, 0), -.1, .8, false)
	expect(a.archived.has(point) and is_equal_approx(a.offset(0., 0.), -.15), "fresh cuts invalidate old samples")
	expect(a.archived == b.archived and a.tiles.keys() == b.tiles.keys(), "same archived and active ground after returning")


func powered_banks():
	var host := Terrain.new()
	host.authority = true
	var guest := Terrain.new()
	var pair := [MachineApi.Create(host), MachineApi.Create(host)]
	var velocity := Vector3(4., 0., 10.)
	var replayed := true
	for i in range(-40, 200):
		if i < 40:
			var p := velocity * i * DT
			host.imprint(p, p - velocity * DT, .26, 1.25, 21.08, DT, .2 * i,
				.34, 26. / .34, Vector2.DOWN, 16., velocity.x, .86, 0., .42, .072, 1.)
		host.finish(pair)
		if host.ticks % spec.RideSandSteps == 0:
			replayed = replayed and guest.replay_batch(host.batches, host.history[host.batches])
	expect(replayed and host.shifted > 0. and matches(host, guest), "powered slide banks settle identically on the guest")
