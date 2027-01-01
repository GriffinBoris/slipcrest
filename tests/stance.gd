extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Rider contact and articulation in the shipped meshes at real steering limits.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Tumble = preload("res://src/rendering/vehicles/Tumble.cs")
const Replay = preload("res://src/camera/RideReplay.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, description: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", description)


func run():
	var sand := Sand.new()
	for kind in 6:
		test_rig(sand, kind)
	test_race_kit(sand)
	test_flight()
	test_history()
	print("Rider: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func test_race_kit(sand: Sand):
	# Verify what came through the GLB importer. A missing UV layer or a
	# flipped V axis can silently put helmet graphics on the jersey.
	var riders: Array[Rig] = []
	for slot in 2:
		var m = MachineApi.Create(sand, spec.MachineMx)
		m.spawn(Vector2.ZERO)
		var r := Rig.new()
		root.add_child(r)
		r.setup(m, slot == 1)
		riders.append(r)
	riders[0].dust(.85)
	var atlas := preload("res://assets/rides/racing_kit.png")
	var panels := {
		"Jacket": Rect2(0, 0, 2048, 840),
		"Helmet": Rect2(0, 840, 2048, 690)
	}
	for side in ["L", "R"]:
		panels["Sleeve" + side] = Rect2(0, 1530, 721, 518)
		panels["GloveSleeve" + side] = Rect2(721, 1530, 636, 518)
		panels["Pants" + side] = Rect2(1357, 1530, 691, 518)
	for label in panels:
		var first: MeshInstance3D = riders[0].joints[label]
		var second: MeshInstance3D = riders[1].joints[label]
		var fitted := false
		var independent := false
		for k in first.mesh.get_surface_count():
			var red := first.get_surface_override_material(k) as ShaderMaterial
			if not red.get_shader_parameter("printed"):
				continue
			var blue := second.get_surface_override_material(k) as ShaderMaterial
			var uv = first.mesh.surface_get_arrays(k)[Mesh.ARRAY_TEX_UV]
			if not uv is PackedVector2Array or uv.is_empty():
				continue
			var bounds := Rect2(uv[0] * atlas.get_size(), Vector2.ZERO)
			for point in uv:
				bounds = bounds.expand(point * atlas.get_size())
			var pattern: Rect2 = panels[label]
			fitted = pattern.encloses(bounds) and bounds.get_area() > .8 * pattern.get_area()
			fitted = fitted and red.get_shader_parameter("ink_map") == atlas
			independent = (
				red.get_shader_parameter("tint") != blue.get_shader_parameter("tint")
				and red.get_shader_parameter("buildup") > .8
				and not blue.get_shader_parameter("buildup")
			)
		expect(fitted, label + " fabric and helmet UVs land in their allotted print area")
		expect(independent, label + " team dye and accumulated dust stay local to each rider")
	for rig in riders:
		for side in ["L", "R"]:
			var palm: AABB = rig.joints["Grip" + side].get_aabb()
			var sole: AABB = rig.joints["Sole" + side].get_aabb()
			expect(
				palm.has_point(Vector3.ZERO) and palm.position.y < -.02 and palm.end.y > .02,
				"glove shell straddles the rubber grip"
			)
			expect(
				sole.has_point(Vector3.ZERO) and absf(sole.position.y + .075) < .004,
				"tread retains the original peg offset"
			)
		rig.free()


func test_rig(sand: Sand, kind: int):
	var m = MachineApi.Create(sand, kind)
	m.spawn(Vector2(88., -57.), .55)
	var r := Rig.new()
	root.add_child(r)
	r.setup(m, kind % 2 == 1)
	var j = r.joints
	var rest: Transform3D = j.Jacket.transform
	var mount: Vector3 = j.SoleL.position
	var stretch := 0.
	var contact := 0.
	var inner_arm := 1.
	var travel := 0.
	var would_repeat := true
	var power := 0.
	var brake := 0.
	m.parked = false
	for sign_x in [-1., 1.]:
		for lean in [-1., 1.]:
			for drive in [1., -1.]:
				m.physics.BarInput = sign_x
				m.physics.LeanInput = lean
				m.physics.PitchInput = -.44 * lean
				m.brake = maxf(0., -drive)
				m.throttle = maxf(0., drive)
				m.v = m.basis.z * 14.
				m.spin = m.basis.y * sign_x * .6
				for i in 15:
					m.physics.RideTime += DT * 4.
					m.v += m.basis.z * drive * .28
					r.sync()
					var pose: Transform3D = j.Helmet.transform
					r.sync()
					would_repeat = would_repeat and pose == j.Helmet.transform
					travel = maxf(travel, rest.origin.distance_to(j.Jacket.position))
					for k in 2:
						var side := "L" if k == 0 else "R"
						for tag in ["Sleeve", "GloveSleeve", "Pants", "Boot"]:
							var basis: Basis = j[tag + side].basis
							stretch = maxf(stretch, absf(1. - basis.determinant()))
						var palm: Vector3 = r.bar.transform * r.grip_targets[k]
						var sole := mount if k == 0 else mount - 2. * mount.x * Vector3.RIGHT
						if m.caged():
							sole.x = r.cab_shift.x + (.113 if k == 0 else -.113)
						var arm: Transform3D = j["GloveSleeve" + side].transform
						var boot: Transform3D = j["Boot" + side].transform
						var upper: Vector3 = j["Sleeve" + side].position - arm.origin
						inner_arm = minf(inner_arm, arm.basis.z.dot(upper))
						contact = maxf(contact, (arm * (Vector3.DOWN * .263)).distance_to(palm))
						contact = maxf(contact, (boot * (Vector3.DOWN * .392)).distance_to(sole))
						contact = maxf(contact, palm.distance_to(j["Grip" + side].position))
						contact = maxf(contact, sole.distance_to(j["Sole" + side].position))
				# A passenger braces through the torso in a fixed shell. A rider
				# can translate the entire pelvis along the saddle.
				var body: Vector3 = j.Helmet.position if m.caged() else j.Jacket.position
				if drive > 0.:
					power = body.z
				else:
					brake = body.z
	var label := "vehicle %d " % kind
	expect(
		stretch < .0001 and inner_arm > .01,
		label + "rigid limbs and outward-facing elbow armor through opposite locks"
	)
	expect(contact < .0001, label + "planted palms and soles under lean and steering")
	expect(would_repeat, label + "repeated sync cannot advance an inertial response")
	if m.caged():
		expect(travel < .0001 and brake > power + .02, label + "body loads against the harness")
	else:
		expect(travel > .08 and power > brake + .1, label + "weight forward on gas and aft on brake")
	m.spawn(Vector2.ZERO)
	r.sync()
	expect(j.Jacket.transform.is_equal_approx(rest), label + "replant after a reset")
	r.free()


func test_flight():
	var sand := Dunes.new()
	sand.Tall = 2.2
	var m = MachineApi.Create(sand, spec.MachineMx)
	m.spawn(Vector2.ZERO)
	var r := Rig.new()
	root.add_child(r)
	r.setup(m, false)
	var j = r.joints
	var start: float = j.Jacket.position.y
	var prepare := 0.
	var high := start
	var absorb := INF
	var recovery := start
	var last: Vector3 = j.Jacket.position
	var leap := 0.
	var float_h := 0.
	for i in 720:
		m.step(DT, 1., 0., 0., 0., 0., false)
		sand.settle(DT)
		if i % 2 != 1:
			continue
		r.sync()
		var hip: Vector3 = j.Jacket.position
		leap = maxf(leap, hip.distance_to(last))
		last = hip
		if m.grounded and m.physics.LaunchCount == 0:
			prepare = maxf(prepare, r.stance.Prepare)
		if m.air > .24 and m.v.y > -2.5:
			float_h = maxf(float_h, hip.y)
		if m.air > .34 and m.v.y < -3.:
			high = maxf(high, hip.y)
		if m.physics.Touchdown > .1:
			absorb = minf(absorb, hip.y)
		if m.physics.LaunchCount > 0 and m.physics.Touchdown <= 0.:
			recovery = maxf(recovery, hip.y)
	print("  Ready %.2f, flight %.3f, reach %.3f, catch %.3f, settle %.3f, step %.3f" % [
		prepare, float_h, high, absorb, recovery, leap
	])
	expect(m.physics.LaunchCount == 1 and m.crash_count == 0, "first valley jump at full throttle")
	expect(prepare > .25, "rider reads the face before leaving the ground")
	expect(high > float_h + .01 and float_h > start + .045, "leg extension precedes contact")
	expect(high - absorb > .06 and recovery > absorb + .018, "knees absorb and recover")
	expect(leap < .045, "no hip snap within a sixtieth of a second")
	r.sync()
	var replay := Replay.new()
	replay.history.Record(sand.clock, [r], null, [], null)
	var hand: Vector3 = j.GripL.global_position
	var head: Vector3 = j.Helmet.global_position
	m.physics.Crash(m.v, m.spin)
	r.sync()
	var tumble := Tumble.new()
	tumble.Launch(r.stance, m.physics, m.sand.soil)
	tumble.Pose(r.stance)
	expect(
		hand.distance_to(j.GripL.global_position) < .001
		and head.distance_to(j.Helmet.global_position) < .001,
		"tumble starts from the live hand and helmet positions"
	)
	for tick in 32:
		m.step(DT, 0., 0., 0., 0., 0., false)
		tumble.Advance(DT)
		sand.settle(DT)
	r.sync()
	tumble.Pose(r.stance)
	var fallen: Vector3 = j.Helmet.global_position
	replay.history.Record(sand.clock, [r], null, [], null)
	replay.history.DisplayPose(0, 1, 0.)
	expect(
		r.pilot.top_level and head.distance_to(j.Helmet.global_position) < .001,
		"rewind to riding while paused mid-crash"
	)
	m.spawn(Vector2.ZERO)
	r.stance.Reattach()
	r.sync()
	expect(not r.pilot.top_level and j.Jacket.position.y == start, "reacquire the pilot")
	replay.history.DisplayPose(0, 1, 1.)
	expect(
		not r.pilot.top_level and fallen.distance_to(j.Helmet.global_position) < .001,
		"revisit a fall with the pilot reattached"
	)
	r.free()


func test_history():
	var history := preload("res://src/camera/ReplayHistory.cs").new()
	var model := Node3D.new()
	root.add_child(model)
	var rigs := [model]
	for i in 801:
		model.position.x = i
		history.Record(i / 30., rigs, null, [i], null)
	expect(history.Count in [360, 361], "rolling replay reuses a bounded window")
	expect(history.Last - history.First <= 12.0001, "discard expired poses")
	expect(not history.Due(history.Last + DT), "skip frames above the sample rate")
	model.position.x = 900.
	history.CaptureLive()
	var near: int = history.Seek(780.75 / 30.)
	expect(is_equal_approx(model.position.x, 780.75), "interpolate across a wrapped history")
	expect(history.Hunt(near)[0] == 781, "effect frame uses the nearest pose")
	history.RestoreLive()
	expect(model.position.x == 900. and not history.Open, "restore the unsampled live pose")
	history.Record(0., rigs, null, [0], null)
	expect(history.Count == 1 and history.First == 0., "reset on a backwards world clock")
	history.Cut()
	expect(history.Count == 0 and history.Seek(0.) == -1, "a ride cut leaves no prior frames")
	history.Reset()
	model.free()
