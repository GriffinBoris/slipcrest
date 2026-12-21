extends SceneTree

const Sand = preload("res://src/sand.gd")
const Machine = preload("res://src/machine.gd")
const DT := 1. / 120.
var checks := 0
var failures := 0


# Keep suspension and tire contact intact. Isolate the new relief by
# removing large dunes and existing long waves from this test lane.
class Lane extends Sand:
	func base(_x: float, _z: float) -> float:
		return 0.

	func sheet(x: float, z: float) -> Vector2:
		return Vector2(wind_bed(x, z), .7)


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var s := Sand.new(644)
	expect(Sand.relief.size() == 1024 * 1024 * 4, "one packed height, slope and shelter field")
	var twin := Sand.new(644)
	var other := Sand.new(805)
	var agreement := true
	var wrap := true
	var delta := 0.
	var bottom := 0.
	var top := 0.
	var steps := 0.
	var last := 0.
	for i in 2000:
		var x := -24.72 + i * Sand.PITCH
		var z := 781.6 + i * Sand.PITCH
		var h := s.wind_bed(x, z)
		agreement = agreement and h == twin.wind_bed(x, z)
		wrap = wrap and absf(h - s.wind_bed(x + Sand.PERIOD, z - Sand.PERIOD)) < .000001
		delta += absf(other.wind_bed(x, z) - h)
		bottom = minf(h, bottom)
		top = maxf(h, top)
		if i > 0:
			steps += absf(h - last)
		last = h
	print("  Across 2,000 samples: %.2f inches low to high, %.2f mm mean step" % [(top-bottom)/.0254, steps*.5])
	expect(agreement and delta/2000. > .025, "seeded variation and deterministic joins")
	expect(wrap, "integer wind transforms wrap in both directions")
	expect(bottom < -.064 and top > .064 and steps > 5., "distinct crests and hollows at wheel scale")
	expect(s.wind_bed(11469., 100.) == 0. and s.wind_bed(12288., 0.) == 0., "graded flats and riding park")
	var cell := Vector2i(993, -373)
	var p := Vector2(cell) * Sand.PITCH
	var h := s.height(p.x, p.y)
	expect(is_equal_approx(s.rock(cell), h), "the bank solver rests on the same bed")
	s.add(cell, -.18, .85, false)
	expect(absf(s.height(p.x, p.y) - h + .18) < .00001 and s.rock(cell) == h, "ruts subtract from actual ridge height")
	s.reseed(805)
	expect(is_equal_approx(s.rock(cell), other.height(p.x, p.y)), "no cached bed from another seed")
	var lane := Lane.new()
	for model in 6:
		cross_ridges(lane, model)
	print("Wind relief: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func cross_ridges(s: Lane, model: int):
	s.reseed(644)
	var m := Machine.new(s, model)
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
