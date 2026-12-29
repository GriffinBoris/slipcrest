extends SceneTree

const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Fixture = preload("res://tests/SundialFixture.cs")
const DT := 1. / 120.
var lab := Fixture.new()
var pitch: float = preload("res://tests/RideFixtures.cs").new().SandPitch
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func volume(sand) -> float:
	var balance: float = sand.tossed
	for tile in sand.tiles.values():
		for value in tile.get_data().to_float32_array():
			balance += value
	return balance * pitch * pitch


func dig(p: Vector2, label: String, bank: bool):
	var s := Sand.new()
	s.bank_only = bank
	var cell := Vector2i((p / pitch).round())
	p = Vector2(cell) * pitch
	var limit: float = lab.Depth(p)
	var at := Vector3(p.x, s.height(p.x, p.y), p.y)
	var run := Vector3.BACK * pitch * 2. if bank else Vector3.ZERO
	for step in 165:
		s.imprint(at + run, at - run, .29, 1.16, 32., DT, step * .84, .34, 92., Vector2.DOWN, 30.)
	var cut: float = -s.offset(p.x, p.y)
	print("  ", label, " bank ", bank, " cut mm %.2f" % (cut * 1000.), " cover mm %.2f" % (limit * 1000.))
	expect(cut > .01 and cut <= limit + .000002, label + " stops at rock")
	expect(absf(volume(s)) < .000001, label + " conserves soil before settling")
	if is_finite(limit):
		expect(absf(cut - limit) < .0001, label + " reaches bed")
		s.add(cell, .045, .0, false)
		var deposit := volume(s)
		for step in 25:
			s.imprint(at + run, at - run, .29, 1.16, 32., DT, step * .84, .34, 92., Vector2.DOWN, 30.)
		expect(absf(s.offset(p.x, p.y) + limit) < .0001, label + " dislodges fresh fill")
		for step in 100:
			s.settle(DT)
		expect(s.offset(p.x, p.y) >= -limit - .000002, label + " collapse respects bed")
		expect(absf(volume(s) - deposit) < .000001, label + " total unchanged with fill")
	else:
		expect(cut > .16, "unbounded dune excavation preserved")


func run():
	var args := OS.get_cmdline_user_args()
	var stress := "--stress" in args
	var reverse := "--reverse" in args
	expect(lab.Count == 13 and lab.Metres > 13600, "complete canyon network")
	var s := Sand.new()
	expect(s.playa(-910., -545.) == 1. and s.playa(-910., -835.) == 0., "dry lake shoreline")
	expect(lab.Depth(Vector2(-127., 576.)) < lab.Depth(Vector2(-344., 642.)), "thin regolith on rock")
	expect(lab.Depth(Vector2(-344., 642.)) < .15, "graded line has firm base")
	for bank in [false, true]:
		dig(Vector2(-127., 576.), "sandstone", bank)
		dig(Vector2(-910., -545.), "salt", bank)
		dig(Vector2(-344., 642.), "road", bank)
		dig(Vector2.ZERO, "dune", bank)
	for world in ([0, 1, 412, 941, 37965, 59212] if stress else [0, 412]):
		var issue: String = lab.Clearance(world)
		expect(issue.is_empty(), "seed %d " % world + issue)
		await process_frame
	for trail in lab.Count:
		if not stress and trail != 0 and trail != 2:
			continue
		for vehicle in (range(6) if stress else [0 if trail == 0 else 4]):
			var issue: String = lab.Drive(trail, vehicle, reverse if stress else trail == 2)
			expect(issue.is_empty(), issue)
			await process_frame
	print("Sundial: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures > 0))
