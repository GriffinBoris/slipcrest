extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var FriendPoseApi = load("res://src/network/FriendPose.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


# Keep both sand solvers live and independent. Only the local machine
# gets stepped. Its unmodified wheel outputs drive the remote rig and bed.
const Lane = preload("res://tests/fixtures/FriendPoseLane.cs")
const Park = preload("res://tests/fixtures/RidePark.cs")
const Ford = preload("res://tests/fixtures/FordPatch.cs")
const Probe = preload("res://tests/PoseFixture.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var a := Lane.new()
	var b := Lane.new()
	for kind in 6:
		a.reseed(0)
		b.reseed(0)
		var parts := [kind % 3, 1, 2, kind % 3, (kind + 1) % 3]
		var local = MachineApi.Create(a, kind, parts)
		var remote = MachineApi.Create(b, kind, parts)
		local.gear = 5
		local.physics.Flying = true
		expect(FriendPoseApi.apply(remote, FriendPoseApi.encode(local), 1.) and remote.gear == 5 and remote.physics.Flying,
			"gear and flight share a byte for model %d" % kind)
		ride(local, remote)
		hostile(local, remote)
		relocate(local, remote)
		spin_in_place(local, remote)
		ride_on(kind)
	deep_floor()
	landscapes()
	print("Friend pose: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func ride(local: Machine, remote: Machine):
	var label := "model %d " % local.kind
	local.spawn(spec.PlaceAt(18))
	remote.spawn(Vector2.ZERO)
	var packet = FriendPoseApi.encode(local)
	expect(packet.size() > 0 and packet.size() <= 800, label + "bounded packet")
	expect(FriendPoseApi.apply(remote, packet, 1.) and remote.parked, label + "parked")
	expect(remote.p == local.p and remote.sand.touched == 0, label + "no join scar")
	var spray := Spray.new()
	var peak := 0.
	var speed := 75. * .44704
	local.v = Vector3.BACK * speed
	for w in local.wheels:
		w.speed = speed / w.radius
	var ok := true
	var matched := true
	for i in 96:
		local.step(DT, 1., 0., .4 if i >= 48 else 0., .1, -.15, i >= 60)
		local.sand.settle(DT)
		remote.sand.settle(DT)
		if i % 4 != 3:
			continue
		packet = FriendPoseApi.encode(local)
		ok = FriendPoseApi.apply(remote, packet, 1.) and ok
		if i == 3:
			expect(remote.sand.touched == 0, label + "first moving sample is visual only")
		matched = matched and remote.p.is_equal_approx(local.p) and remote.v == local.v
		matched = matched and remote.basis.is_equal_approx(local.basis)
		matched = matched and is_equal_approx(remote.physics.Steer, local.physics.Steer)
		matched = matched and is_equal_approx(remote.throttle, local.throttle)
		for j in local.wheels.size():
			var src: Tire = local.wheels[j]
			var dst: Tire = remote.wheels[j]
			matched = matched and src.contact == dst.contact
			matched = matched and is_equal_approx(src.compression, dst.compression) and is_equal_approx(src.hop, dst.hop)
			matched = matched and absf(src.grit - dst.grit) < .0002 and absf(src.strike - dst.strike) < .0002
			matched = matched and absf(angle_difference(src.angle, dst.angle)) < .0001
			if src.contact:
				matched = matched and src.hit == dst.hit and src.roost.distance_to(dst.roost) <= maxf(.000001, .002 * src.roost.length())
				matched = matched and src.stand.distance_to(dst.stand) <= maxf(.000001, .002 * src.stand.length())
				matched = matched and is_equal_approx(src.slip, dst.slip)
		peak = maxf(peak, spray.LoadedWheels(remote.physics, remote.sand.soil))
	spray.free()
	expect(ok and matched, label + "30 Hz chassis, steering, suspension and wheel state")
	expect(remote.sand.shifted == 0. and remote.sand.touched == 0, label + "no duplicate tracks at 75 mph")
	expect(peak > .02 and remote.sand.tossed == 0., label + "moving spray without extra sand")
	var touched = remote.sand.touched
	expect(FriendPoseApi.apply(remote, packet, .4) and remote.sand.touched == touched,
		label + "visual refresh does not deepen a cut")
	print("  Model %d, %d bytes, %d cuts, peak jet %.2f" % [local.kind, packet.size(), touched, peak])


func hostile(local: Machine, remote: Machine):
	var label := "model %d " % local.kind
	var packet = FriendPoseApi.encode(local)
	# A late rejection would otherwise overwrite a visibly different pose
	# before finding an invalid rear contact.
	remote.p.x += .5
	remote.throttle = .05
	var before = FriendPoseApi.encode(remote)
	var previous: Vector3 = remote.wheels.back().previous
	var touched = remote.sand.touched
	var ok := true
	for length in [0, 4, packet.size() - 1, packet.size() + 1, 801, 1000000]:
		var bad = packet.duplicate()
		bad.resize(length)
		ok = not FriendPoseApi.apply(remote, bad, 1.) and ok
	expect(ok, label + "strict byte count")
	for at in [0, 4]:
		var bad = packet.duplicate()
		bad.encode_u32(at, 0xffffffff)
		ok = not FriendPoseApi.apply(remote, bad, 1.) and ok
	var other = packet.duplicate()
	other.encode_u32(0, spec.FriendPoseMagic | ((local.kind + 1) % 6))
	expect(ok and not FriendPoseApi.apply(remote, other, 1.), label + "schema, flags, matching build")
	ok = true
	for at in range(8, packet.size(), 4):
		for value in [NAN, INF, -INF, 1e28, -1e28]:
			var bad = packet.duplicate()
			bad.encode_float(at, value)
			ok = not FriendPoseApi.apply(remote, bad, 1.) and ok
	expect(ok, label + "every payload word finite and bounded")
	var zero = packet.duplicate()
	for word in range(5, 9):
		zero.encode_float(word * 4, 0.)
	expect(not FriendPoseApi.apply(remote, zero, 1.), label + "degenerate orientation")
	for value in [NAN, -1., 1.1]:
		ok = not FriendPoseApi.apply(remote, packet, value) and ok
	var last = packet.size() - spec.FriendPoseWheelWords * 4
	for change in [[8, spec.FriendPoseLimit + 1.], [32, 1.8], [last, local.p.x + 6.],
			[last + 24, local.wheels.back().travel + .02], [last + 36, -1.], [last + 64, 41.], [last + 68, 16777216.]]:
		var bad = packet.duplicate()
		bad.encode_float(change[0], change[1])
		ok = not FriendPoseApi.apply(remote, bad, 1.) and ok
	expect(ok, label + "invalid blend, location, rotation, contact, travel, load, hop and looks")
	expect(before == FriendPoseApi.encode(remote) and previous == remote.wheels.back().previous
		and touched == remote.sand.touched, label + "rejection is atomic")


func relocate(local: Machine, remote: Machine):
	var label := "model %d " % local.kind
	var touched = remote.sand.touched
	local.spawn(spec.PlaceAt(4))
	for i in 4:
		local.step(DT, 1., 1., 0., 0., 0., false)
	var ok = FriendPoseApi.apply(remote, FriendPoseApi.encode(local), .25)
	expect(ok and remote.p == local.p and touched == remote.sand.touched, label + "no teleport scar")
	local.spawn(Vector2.ZERO)
	FriendPoseApi.apply(remote, FriendPoseApi.encode(local), 1.)
	local.p.x += 2.
	local.basis = Basis(Vector3.UP, PI / 2.)
	local.wheels[0].angle = -PI + .1
	remote.wheels[0].angle = PI - .1
	ok = FriendPoseApi.apply(remote, FriendPoseApi.encode(local), .5)
	expect(ok and is_equal_approx(remote.p.x, 1.) and remote.basis.z.x > .69
		and absf(remote.wheels[0].angle) > 3.13, label + "interpolate through wheel wrap")


func spin_in_place(local: Machine, remote: Machine):
	var label := "model %d " % local.kind
	local.spawn(Vector2.ZERO)
	var before = remote.sand.shifted
	var ok = FriendPoseApi.apply(remote, FriendPoseApi.encode(local), 1.)
	var spin := 0.
	for i in 64:
		local.step(DT, 1., 1., 0., 0., 0., false)
		local.sand.settle(DT)
		remote.sand.settle(DT)
		if i % 4 == 3:
			ok = FriendPoseApi.apply(remote, FriendPoseApi.encode(local), .86) and ok
			if remote.digging:
				spin = maxf(spin, remote.wheels.back().shear)
	expect(ok and spin > 2. and remote.sand.shifted == before, label + "burnout pose leaves terrain to contact replay")
	# Drop enough packets for the last patch to be too far away to
	# reconstruct. Accept the new rider pose, never carve across the gap.
	var touched = remote.sand.touched
	local.p.x += 6.
	for w in local.wheels:
		w.hit.x += 6.
	ok = FriendPoseApi.apply(remote, FriendPoseApi.encode(local), .86)
	expect(ok and touched == remote.sand.touched and remote.p.x > 4., label + "bounded catch-up")


# A guest starts from the packet after every correction and rides on alone until the host has
# caught up, at most this long. What the packet leaves out would pull the two apart.
func ride_on(kind: int):
	for wet in [false, true]:
		var bed = Ford.new() if wet else Park.new()
		if wet:
			bed.Depth = .35
		else:
			bed.Tall = .9
			bed.Spacing = 17.
			bed.Aside = .12
		bed.reseed(0)
		var m = MachineApi.Create(bed, kind)
		m.manual = wet
		m.spawn(Vector2(0., -8.))
		var probe := Probe.new()
		var lost := ""
		var off := 0.
		for i in 600:
			var input := [.6 + .4 * sin(i * .021), maxf(0., sin(i * .013) - .6), sin(i * .017),
				.6 * cos(i * .031), .5 * sin(i * .007), i % 200 > 150]
			if i % 300 > 250:
				input = [0., 1., .3, 0., 0., false]
			m.clutch_pressed = wet and i % 90 > 80
			if wet and i % 90 == 80:
				m.shift(1)
			if i % 15 == 14 and m.disabled <= 0. and not lost:
				lost = probe.Lost(m, input, spec.PredictionMaxLead, .0005)
				off = maxf(off, probe.Last)
			if i == 180:
				probe.Without = "stand"
				expect("stand" in probe.Lost(m, input, spec.PredictionMaxLead, .0005), "model %d misses what is left out" % kind)
				probe.Without = ""
			m.step(DT, input[0], input[1], input[2], input[3], input[4], input[5])
			bed.settle(DT)
		expect(lost == "", "model %d rides on from a packet %s, %.3f mm off %s" % [kind, "in water" if wet else "on waves of sand", 1000. * off, lost])


func deep_floor():
	var a := Lane.new()
	var b := Lane.new()
	var local = MachineApi.Create(a)
	var remote = MachineApi.Create(b)
	for z in range(-45, 46):
		for x in range(-23, 24):
			a.add(Vector2i(x, z), -16., 0., false)
			b.add(Vector2i(x, z), -16., 0., false)
	local.spawn(Vector2.ZERO)
	local.step(DT, .3, 0., 0., 0., 0., false)
	var frame = FriendPoseApi.encode(local)
	expect(local.physics.RutDepth > 15. and FriendPoseApi.apply(remote, frame, 1.), "rider visible in a shared deep trench")
	expect(remote.p == local.p and remote.physics.RutDepth == local.physics.RutDepth, "shared depth survives pose encoding")
	local.physics.RutDepth = 60.
	expect(not FriendPoseApi.apply(remote, FriendPoseApi.encode(local), 1.), "reject invented depth on a real floor")
	b.reseed(0)
	expect(not FriendPoseApi.apply(remote, frame, 1.), "reject a buried chassis on uncut sand")


func landscapes():
	# Real launch sites and graded surfaces have different elevations.
	# A receiver interpolating the rig still records exact track endpoints.
	var terrain = SandApi.Create(704)
	for kind in 6:
		var m = MachineApi.Create(terrain, kind)
		var other = MachineApi.Create(terrain, kind)
		var ok := true
		for id in spec.PlaceIds:
			var place = spec.PlaceAt(id)
			m.spawn(place)
			ok = FriendPoseApi.apply(other, FriendPoseApi.encode(m), 1.) and ok
			for i in 24:
				m.step(DT, 1., 1., 0., 0., 0., false)
				terrain.settle(DT)
				if i % 4 != 3:
					continue
				ok = FriendPoseApi.apply(other, FriendPoseApi.encode(m), .86) and ok
				for j in m.wheels.size():
					if m.wheels[j].contact:
						ok = ok and m.wheels[j].hit == other.wheels[j].previous
		expect(ok, "model %d every start" % kind)
		var touched = terrain.touched
		m.p.y += 6.
		for i in 4:
			m.step(DT, 1., 0., .4, .3, .4, false)
		ok = FriendPoseApi.apply(other, FriendPoseApi.encode(m), .86)
		expect(ok and not other.grounded and terrain.touched == touched,
			"model %d no airborne prints" % kind)
