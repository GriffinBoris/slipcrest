extends SceneTree

const Machine = preload("res://src/machine.gd")
const Sand = preload("res://src/sand.gd")
const Spray = preload("res://src/spray.gd")
const Chase = preload("res://src/chase.gd")
const Parks = preload("res://src/parks.gd")
const DT := 1. / 120.
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var s := Sand.new()
	for stride in [6, 2]:
		climb(s, stride)
	for side in [-1., 1.]:
		powerslide(s, side)
	s.reseed(0)
	isolated_wheel(s)
	one_sided(s)
	print("Hill spray: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


# Measure the arc inside the actual chase frustum, even with a slow frame
# advancing the bike over a metre at once. Exclude airborne coasting.
func climb(s: Sand, stride: int):
	s.reseed(0)
	var m := Machine.new(s)
	m.spawn(Parks.SITES[0])
	var camera := Chase.new()
	var spray := Spray.new()
	root.add_child(camera)
	root.add_child(spray)
	var samples := 0
	var continuous := 0
	var height := 0.
	var total := 0
	var bounded := true
	for tick in 840:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
		if (tick + 1) % stride:
			continue
		spray.sync(m, DT * stride)
		camera.follow(m, DT * stride, Vector2.ZERO, false)
		var rear = m.wheels.back()
		if m.v.length() < 20. or rear.force < m.mass * 3. or rear.shear < 3.:
			continue
		samples += 1
		var nearby := 0
		var first := INF
		var top := 0.
		for puff in spray.seeds:
			if puff == null or not puff[8]:
				continue
			var pos := Spray.arc_point(puff)
			var view := camera.to_local(pos)
			var half := -view.z * tan(deg_to_rad(camera.fov * .5))
			if view.z > -1.2 or absf(view.x) > half * .88 or absf(view.y) > half:
				continue
			var gap: float = rear.hit.distance_to(pos)
			if gap < 3.:
				first = minf(first, gap)
				top = maxf(top, pos.y - s.height(pos.x, pos.z))
				nearby += 1
		total += nearby
		height += top
		if nearby >= 3 and first < .71:
			continuous += 1
		bounded = bounded and spray.active <= Spray.MAX_GRIT and spray.seeds.size() == Spray.COUNT
	var count := float(maxi(1, samples))
	print(
		(
			"  %d fps, %d/%d frames with fan, %.1f clusters, %.2f m high"
			% [120 / stride, continuous, samples, total / count, height / count]
		)
	)
	expect(samples * stride >= 300, "sustained climb above 20 m/s")
	expect(continuous / count > .9, "a fresh visible jet stays at the contact")
	expect(height / count > .46, "grains visibly rise behind the uphill bike")
	expect(total / count < 28. and bounded, "limited coverage and fixed render budget")
	spray.free()
	camera.free()


# Hold A and steer both directions at speed. Measure only the newly
# released grains so old dust on the approach cannot affect the result.
func powerslide(s: Sand, side: float):
	s.reseed(0)
	var m := Machine.new(s)
	m.spawn(Parks.SITES[5])
	m.v = m.basis.z * 20.
	for tire in m.wheels:
		tire.speed = 20. / tire.radius
	var spray := Spray.new()
	root.add_child(spray)
	var outward := 0.
	var samples := 0
	for tick in 200:
		m.step(DT, 1., 0., side if tick > 24 else 0., 0., 0., tick > 72)
		s.settle(DT)
		if tick % 4 != 3:
			continue
		spray.sync(m, DT * 4.)
		if m.powerslide < .8 or absf(m.wheels.back().lateral_slip) < 2.:
			continue
		var left := m.basis.x.slide(Vector3.UP).normalized()
		for puff in spray.seeds:
			if puff != null and puff[8] and puff[2] < 4. * DT:
				outward += left.dot(puff[1]) * side
				samples += 1
	print("  Slide ", side, " fresh jets ", samples, " outward speed ", outward / maxi(1, samples))
	expect(samples >= 20 and outward > 3. * samples, "powered slide casts grains outside the turn")
	spray.free()


# Reproduce one loaded rear wheel and vary only the signs of the shear,
# wheel motion and sidewall catch, independently of throttle-map tuning.
func isolated_wheel(s: Sand):
	var m := Machine.new(s)
	m.spawn(Vector2.ZERO)
	var rear = m.wheels.back()
	rear.contact = true
	rear.hit = Vector3(0., s.height(0., -.74), -.74)
	rear.force = m.mass * Machine.G
	rear.speed = 55.
	rear.roost = Vector3(0., 4., -5.)
	rear.shear = 11.
	m.throttle = 1.
	var spray := Spray.new()
	root.add_child(spray)
	expect(spray.loaded_wheels(m) > .5, "rear-only wheelie can throw sand")
	rear.shear = -11.
	expect(spray.loaded_wheels(m) == 0., "no powered arc from braking slip")
	rear.shear = 11.
	m.throttle = 0.
	expect(spray.loaded_wheels(m) == 0., "no powered arc while coasting")
	m.throttle = 1.
	rear.force = 0.
	expect(spray.loaded_wheels(m) == 0., "no arc after liftoff")
	rear.force = m.mass * Machine.G
	rear.roost = Vector3.ZERO
	expect(spray.loaded_wheels(m) == 0., "a wheel over a void throws no sand")
	m.powerslide = 1.
	for side: float in [-1., 1.]:
		rear.lateral_slip = side * 5.
		rear.roost = Vector3(side * 2., 3., -2.)
		spray.loaded_wheels(m)
		var kick := spray.impulse(m, 1, 1., 0.)
		expect(kick.x * side > 5. and kick.z < 0., "powered sidewall throws outward and back")
	m.powerslide = 0.
	m.rut_depth = .65
	rear.hit.y -= .65
	rear.roost = Vector3(0., 4., -5.)
	spray.loaded_wheels(m)
	var mouth := spray.source(m, 1, 0., 0.)
	expect(mouth.y >= s.height(mouth.x, mouth.z), "buried tread clears the upper lip")
	expect(s.touched == 0 and s.in_flight.is_empty(), "presentation creates no extra mass")
	spray.free()


# Only the loaded wheel on an uneven crest can feed the dense arc.
func one_sided(s: Sand):
	var m := Machine.new(s, Machine.TWIN)
	m.spawn(Vector2.ZERO)
	var spray := Spray.new()
	root.add_child(spray)
	m.throttle = 1.
	for i in [2, 3]:
		var axle = m.wheels[i]
		axle.contact = true
		axle.force = m.mass * Machine.G * .5
		axle.shear = 7.
		axle.speed = 30.
		axle.roost = Vector3(0., 4., -5.)
		m.wheels[i ^ 1].force = 0.
		var correct := spray.loaded_wheels(m) > .4
		for n in 24:
			correct = correct and spray.wheel(m, true) == i
		expect(correct, "all jets follow the loaded side of a quad")
	spray.free()
