extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")

const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


# Keep suspension and tire contact intact. Isolate the new relief by
# removing large dunes and existing long waves from this test lane.
const Lane = preload("res://tests/fixtures/ReliefLane.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	check_variation()
	var s = SandApi.Create(644)
	expect(s.field.ReliefBytes == 1024 * 1024 * 4, "one packed height, slope and shelter field")
	var twin = SandApi.new()
	var agreement := true
	var wrap := true
	var bottom := 0.
	var top := 0.
	var steps := 0.
	var last := 0.
	for i in 2000:
		var x = -24.72 + i * spec.SandPitch
		var z = 781.6 + i * spec.SandPitch
		var h = s.wind_bed(x, z)
		agreement = agreement and h == twin.wind_bed(x, z)
		wrap = wrap and absf(h - s.wind_bed(x + spec.SandPeriod, z + spec.SandPeriod)) < .000001
		bottom = minf(h, bottom)
		top = maxf(h, top)
		if i > 0:
			steps += absf(h - last)
		last = h
	print("  Across 2,000 samples: %.2f inches low to high, %.2f mm mean step" % [(top-bottom)/.0254, steps*.5])
	expect(agreement, "two worlds agree on the relief")
	expect(wrap, "integer wind transforms wrap in both directions")
	expect(s.wind_bed(333., -3348.) == 0., "open sea has no wind-shaped sand relief")
	expect(bottom < -.064 and top > .064 and steps > 5., "distinct crests and hollows at wheel scale")
	expect(s.wind_bed(1330., -600.) == 0. and s.wind_bed(0., 0.) == 0., "salt pan and start pad")
	var cell := Vector2i(993, -373)
	var p = Vector2(cell) * spec.SandPitch
	var h = s.height(p.x, p.y)
	expect(is_equal_approx(s.rock(cell), h), "the bank solver rests on the same bed")
	s.add(cell, -.18, .85, false)
	expect(absf(s.height(p.x, p.y) - h + .18) < .00001 and s.rock(cell) == h, "ruts subtract from actual ridge height")
	var lane := Lane.new()
	for model in 6:
		cross_ridges(lane, model)
	print("Wind relief: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func cross_ridges(s: Lane, model: int):
	s.reseed(644)
	var m = MachineApi.Create(s, model)
	m.spawn(Vector2(78., 21.))
	m.v.z = 23.
	m.parked = false
	for wheel in m.wheels:
		wheel.speed = 23. / wheel.radius
	var low := 1.
	var high := -1.
	var air := 0
	var peak := 0.
	for i in 420:
		m.step(DT, .83, 0., 0., 0., 0., false)
		s.settle(DT)
		low = minf(low, m.wheels[0].compression)
		high = maxf(high, m.wheels[0].compression)
		peak = maxf(peak, absf(m.v.y))
		if not m.grounded:
			air += 1
	expect(high - low > .024 and peak > .09, "model %d suspension follows relief" % model)
	expect(air < 64 and m.total > 73. and m.crash_count == 0 and peak < 2.4, "model %d crosses at speed" % model)


# Invert the two former world-to-texture transforms. A repeated crest
# pattern produces a high correlation one period away in either axis.
func check_variation():
	var shifts := [
		Vector2(479., 181.) * (16384. / (479.*479. + 181.*181.)),
		Vector2(-181., 479.) * (16384. / (479.*479. + 181.*181.)),
		Vector2(219., 151.) * (16384. / (191.*219. + 151.*147.)),
		Vector2(-147., 191.) * (16384. / (191.*219. + 151.*147.))
	]
	var sand = SandApi.new()
	for origin: Vector2 in [Vector2(372.12, -918.77), Vector2(2210., 640.), Vector2(-2300., 300.)]:
		var worst := 0.
		for delta: Vector2 in shifts:
			var xx := 0.
			var yy := 0.
			var xy := 0.
			for j in 1500:
				var x := origin.x + 5.48 * (j % 43)
				var z := origin.y + 6.31 * floori(j / 43.)
				var a = sand.wind_bed(x, z)
				var b = sand.wind_bed(x + delta.x, z + delta.y)
				xx += a*a
				yy += b*b
				xy += a*b
			worst = maxf(worst, absf(xy / sqrt(xx * yy)))
		print("  Peak correlation at old tile offsets near ", origin, " %.3f" % worst)
		expect(worst < .22, "crests vary across old tile offsets")
