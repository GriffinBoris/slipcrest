extends SceneTree

static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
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


# The vertical distance down to bedrock comes from the earthworks survey.
# Check every route at independent stations including shoulders and seams.
func earthworks():
	var low:=INF
	var high:=0.
	for i in lab.Count:
		var lo:=INF
		var hi:=0.
		for j in range(0,int(lab.Length(i)),3):
			var at:Vector2=lab.Point(i,float(j))
			var h:float=lab.Depth(at)
			lo=minf(lo,h)
			hi=maxf(hi,h)
		expect(lo>=.25 and hi<1.25 and hi-lo>.04,"continuous cut and fill on "+lab.Label(i))
		low=minf(low,lo)
		high=maxf(high,hi)
	print("  Surveyed trail beds %.3f to %.3f m"%[low,high])
	expect(high-low>.6,"deep fills and shallow bench cuts both represented")


func burnout(model:int):
	var s:=Sand.new()
	s.reseed(412)
	var m=MachineApi.Create(s,model)
	var origin:Vector2=lab.Point(0,0.)
	var nose:Vector2=lab.Point(0,2.)-origin
	m.spawn(origin,atan2(nose.x,nose.y))
	var first:=0.
	for tick in 960:
		m.step(DT,1.,1.,0.,0.,0.,false)
		s.settle(DT)
		if tick==119: first=m.rut_depth
	var rear:Vector3=m.wheels[-1].hit
	var at:=Vector2(rear.x,rear.z)
	var cut:float=-s.offset(at.x,at.y)
	var bank:=0.
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			bank=maxf(bank,h)
	print("  Gate %d after 1s %.3f and 8s %.3f m, gauge %.3f m, shoulder %.3f m"%[model,first,cut,m.rut_gauge,bank])
	expect(first>.10 and cut>first+.12 and cut>.30 and cut<=lab.Depth(at)+.003, "sustained wheelspin excavates the graded trail")
	expect(absf(m.rut_gauge-cut)<.06 and bank>.07, "gauge follows the rear contact and the banks rise")
	expect(absf(volume(s))<.00001, "conserved mass including airborne trail gravel")
	for tick in 480: s.settle(DT)
	expect(-s.offset(at.x,at.y)>.19 and absf(volume(s))<.00001, "depression and banks survive the rider")


# Put successive vehicles back on the same line at 8 m/s. Leave the soil
# and banks intact between passes and let loose material settle each time.
func traffic(id:int, model:int):
	var s:=Sand.new()
	s.reseed(412)
	var m=MachineApi.Create(s,model)
	var origin:Vector2=lab.Point(id,0.)
	var nose:Vector2=lab.Point(id,3.)-origin
	var first:=0.
	var depth:=0.
	var crashes:=0
	for lap in 12:
		m.spawn(origin,atan2(nose.x,nose.y))
		m.v=m.basis.z*8.
		for wheel in m.wheels:
			wheel.speed=8./wheel.radius
		for tick in 94:
			m.step(DT,.49,0.,0.,0.,0.,false)
			s.settle(DT)
		crashes+=m.crash_count
		for tick in 40: s.settle(DT)
		if lap==0 or lap==11:
			for tile in s.tiles.values():
				for h in tile.get_data().to_float32_array():
					depth=maxf(depth,-h)
			if lap==0: first=depth
	print("  Traffic %d model %d first %.3f m, twelfth %.3f m"%[id+1,model,first,depth])
	expect(crashes==0 and first<.09 and depth>first+.01,"traffic deepens the existing trail without a crash")
	if id==5 and model==5: expect(depth>.14,"continued rolling wear reaches below the old uniform layer")
	expect(absf(volume(s))<.00002,"repeated passes conserve soil")


func run():
	var args := OS.get_cmdline_user_args()
	var stress := "--stress" in args
	var reverse := "--reverse" in args
	expect(lab.Count == 13 and lab.Metres > 13600, "complete canyon network")
	var s := Sand.new()
	expect(s.playa(-910., -545.) == 1. and s.playa(-910., -835.) == 0., "dry lake shoreline")
	expect(s.playa(1330., -1180.) == 1. and s.playa(1330., 260.) == 0. and s.playa(960., -560.) == 0., "salt pan shoreline")
	expect(lab.Depth(Vector2(-127., 576.)) < lab.Depth(Vector2(-344., 642.)), "thin regolith on rock")
	expect(absf(lab.Depth(Vector2(-344., 642.))-.4225)<.01, "finite deposit at the graded junction")
	earthworks()
	for model in (range(6) if stress else [0,5]):
		burnout(model)
		traffic(5,model)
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
