extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# Boundaries where the fixed-step simulation exchanges data with Godot.
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Timeline = preload("res://src/simulation/multiplayer/InputTimeline.cs")
const Riders = preload("res://src/simulation/multiplayer/RiderWorld.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _initialize():
	contacts()
	tile_ownership()
	working_set()
	interrupted_landing()
	replay()
	roster()
	print("Simulation: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func contacts():
	var s := Sand.new()
	# Reference from the pre-migration solver. Cross a corner with a
	# powered, slipping tread and then let its thrown bank fall back.
	for i in 45:
		var p := Vector3(4.96 + i*.009, 0, -.08 + i*.005)
		s.imprint(p, p - Vector3(.01, 0, .03), .28, 1.05, 17., DT, .5, .34, 84.,
				Vector2.DOWN, 13., 3., .72, .15, .21, .05, .82, 0)
		s.settle(DT)
	for i in 120:
		s.settle(DT)
	expect(s.tiles.size() == 4, "corner crosses four tiles")
	expect(absf(s.shifted - .06822736) < .0001, "matched displaced volume")
	expect(absf(s.offset(5.2, 0.) + .21912755) < .004, "matched groove depth")
	var original := s.pending_cells()
	expect(original.size() == s.pending_slopes, "save includes every outstanding slope")
	s.reseed(10)
	expect(not s.pending_slopes and s.soil.Samples == 0, "no work carried across seeds")
	var a = s.folds
	s.reseed(10)
	expect(a == s.folds, "parallel terrain generation reproduces the seed")


func tile_ownership():
	var s := Sand.new()
	# Cross the resident limit with a partially filled hot cache and negative
	# coordinates. The exact pressure and buried channels must survive.
	s.resident_limit = 67
	var cell := Vector2i(-128, -1)
	var key := Vector2i(-1, -1)
	s.add(cell, -.125, .75, false)
	s.add(cell, .025, 0., false)
	var before := s.encoded_patch(key)
	for i in 72:
		s.add(Vector2i(i * 128, 1), .016, .0, false)
	expect(s.archived.has(key) and before == s.encoded_patch(key), "eviction publishes all three layers")
	s.add(cell, -.01, .0, false)
	expect(absf(s.pixel(cell.x, cell.y) + .11) < .00001, "write after a cold reload")
	s.get_tile(key).set_pixel(0, 127, Color(.21, 0, 0))
	s.packing[key].set_pixel(0, 127, Color(.72, 0, 0))
	s.dirty.clear()
	s.add(cell, -.01, .0, false)
	expect(absf(s.pixel(cell.x, cell.y) - .20) < .00001, "correction replaces cached height")
	expect(absf(s.packed(cell.x * spec.SandPitch, cell.y * spec.SandPitch) - .72) < .005, "correction preserves density")
	expect(s.dirty[key] == spec.SandEdgeX, "only the edited seam is scheduled")


func working_set():
	var s := Sand.new()
	# A sequence of repeated rail slides spans about 140 modified patches.
	for i in 150:
		s.add(Vector2i(i * spec.SandTile, 0), -.125, .75, false)
	var loaded: int = s.soil.PageLoads
	for i in 500:
		s.pixel(i * spec.SandTile, -spec.SandTile)
	for i in 150:
		s.pixel(i * spec.SandTile, 0)
	expect(s.soil.PageLoads == loaded, "unmodified terrain leaves the working set intact")
	var original := s.encoded_patch(Vector2i.ZERO)
	for i in range(150, 220):
		s.add(Vector2i(i * spec.SandTile, 0), .016, 0., false)
	loaded = s.soil.PageLoads
	expect(is_equal_approx(s.pixel(0, 0), -.125) and s.soil.PageLoads == loaded + 1, "bounded cache reloads an evicted patch")
	expect(s.encoded_patch(Vector2i.ZERO) == original, "cache turnover preserves every soil channel")


func interrupted_landing():
	# A crash can abort a step after the wheels bottom out but before
	# integration. Its suspension impulses must not kick a fresh spawn.
	var crashed = MachineApi.Create(Sand.new(), spec.MachineRail)
	var fresh = MachineApi.Create(Sand.new(), spec.MachineRail)
	crashed.physics.BumpStop(Vector3.ZERO, Vector3.UP, .1)
	for m in [crashed, fresh]:
		m.spawn(Vector2.ZERO)
		m.step(DT, 1., 0., 0., 0., 0., false)
	expect(crashed.v == fresh.v and crashed.spin == fresh.spin, "respawn discards unfinished wheel impulses")


func replay():
	var guest = Timeline.new()
	var host = Timeline.new()
	for i in 55:
		guest.Record(PackedByteArray([i, 0, 0, 0, 0, 0]))
	expect(guest.Stored == 24 and guest.Recent(23)[0] == 31, "bounded history after wrapping")
	var frame := PackedByteArray()
	frame.resize(16)
	frame.append_array(guest.Tail())
	host.Receive(frame)
	expect(host.Consume(false)[0] == 43 and host.Ack == 44, "oldest retained input plays first")
	host.Receive(frame)
	expect(host.Consume(false)[0] == 44, "duplicates never rewind the timeline")
	host.Consume(true)
	expect(host.Ack == 55 and host.Consume(false).is_empty(), "pause discards held controls")
	guest.ResetBody()
	expect(guest.Stored == 0 and guest.Sequence == 55 and guest.Tail().is_empty(), "reset preserves the wire clock")


func roster():
	var world = Riders.new()
	var empty := Transform3D.IDENTITY
	for i in 9:
		var pose := Transform3D(Basis.IDENTITY, Vector3.RIGHT * i)
		world.Receive(i + 40, 100, pose, false)
		world.Sync(i + 40, pose, Vector3.BACK * 12, Vector3.UP, true)
	world.Step(130, DT)
	expect(world.Count == 9 and world.Pose(44, empty).origin.z > 0., "all peers advance together")
	var left: Transform3D = world.Pose(45, empty)
	world.Remove(44)
	expect(world.Count == 8 and world.Pose(45, empty) == left, "removal preserves adjacent components")
	world.Receive(44, 140, empty, false)
	world.Step(180, DT)
	expect(world.Pose(44, empty) == empty, "returning rider inherits no velocity or spin")
	for i in 240:
		world.Step(200 + i * 10, DT)
	expect(world.Pose(45, empty).origin.z < 2., "stale poses stop coasting")
	world.Clear()
	expect(world.Count == 0 and world.Pose(45, empty) == empty, "disconnect clears the roster")
