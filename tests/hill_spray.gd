extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const Chase = preload("res://src/camera/ChaseCamera.cs")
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
	over_speed(s)
	print("Hill spray: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# Measure the arc inside the actual chase frustum, even with a slow frame
# advancing the bike over a metre at once. Exclude airborne coasting.
func climb(s: Sand, stride: int):
	s.reseed(0)
	var m = MachineApi.Create(s)
	m.spawn(Vector2(1736., 440.))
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
		spray.Sync(m.physics, m.sand.soil, m.sand.revision, DT * stride, true)
		camera.Follow(m.physics, m.sand.soil, DT * stride, Vector2.ZERO, false, null, null)
		var rear = m.wheels.back()
		if m.v.length() < 20. or rear.force < m.mass * 3. or rear.shear < 3.:
			continue
		samples += 1
		var nearby := 0
		var first := INF
		var top := 0.
		for strip in mini(40, spray.Strips(1)):
			var pos: Vector3 = spray.Flown(1, strip, 1.)
			if pos.y < s.height(pos.x, pos.z) - .1:
				continue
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
		if nearby >= (2 if stride < 4 else 1) and first < .9:
			continuous += 1
		bounded = bounded and spray.LiveClods <= spray.ClodLimit and spray.LiveDust <= spray.DustLimit
	var count := float(maxi(1, samples))
	print(
		(
			"  %d fps, %d/%d frames with fan, %.1f strips, %.2f m high"
			% [120 / stride, continuous, samples, total / count, height / count]
		)
	)
	expect(samples * stride >= 300, "sustained climb above 20 m/s")
	expect(continuous / count > .9, "the sheet starts at the contact")
	expect(height / count > .46, "grains visibly rise behind the uphill bike")
	expect(bounded, "fixed render budget")
	spray.free()
	camera.free()


# Hold A and steer both directions at speed. Measure only the newly
# released grains so old dust on the approach cannot affect the result.
func powerslide(s: Sand, side: float):
	s.reseed(0)
	var m = MachineApi.Create(s)
	m.spawn(spec.PlaceAt(18))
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
		spray.Sync(m.physics, m.sand.soil, m.sand.revision, DT * 4., true)
		if m.physics.Powerslide < .8 or absf(m.wheels.back().lateral_slip) < 2.:
			continue
		var left = m.basis.x.slide(Vector3.UP).normalized()
		outward += left.dot(spray.Throw(1)) * side
		samples += 1
	print("  Slide ", side, " fresh throws ", samples, " outward speed ", outward / maxi(1, samples))
	expect(samples >= 20 and outward > 3. * samples, "powered slide casts grains outside the turn")
	spray.free()


# Reproduce one loaded rear wheel and vary only the signs of the shear,
# wheel motion and sidewall catch, independently of throttle-map tuning.
func isolated_wheel(s: Sand):
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	var rear = m.wheels.back()
	rear.contact = true
	rear.hit = Vector3(0., s.height(0., -.74), -.74)
	rear.force = m.mass * spec.MachineG
	rear.speed = 55.
	rear.roost = Vector3(0., 4., -5.)
	rear.shear = 11.
	rear.sink = .05
	rear.loose = .6
	var spray := Spray.new()
	root.add_child(spray)
	expect(spray.LoadedWheels(m.physics, m.sand.soil) > .5, "rear-only wheelie can throw sand")
	rear.speed = 10.
	rear.shear = -11.
	spray.LoadedWheels(m.physics, m.sand.soil)
	var shove: Vector3 = spray.Side(1)
	expect(shove.z > 2. and shove.y < shove.z, "a braked tire shoves sand ahead and low")
	rear.speed = 55.
	rear.shear = 0.
	expect(spray.LoadedWheels(m.physics, m.sand.soil) == 0., "no powered arc while coasting")
	rear.shear = 11.
	rear.force = 0.
	expect(spray.LoadedWheels(m.physics, m.sand.soil) == 0., "no arc after liftoff")
	rear.force = m.mass * spec.MachineG
	rear.roost = Vector3.ZERO
	expect(spray.LoadedWheels(m.physics, m.sand.soil) == 0., "a wheel over a void throws no sand")
	for side: float in [-1., 1.]:
		rear.lateral_slip = side * 5.
		rear.roost = Vector3(side * 2., 3., -2.)
		spray.LoadedWheels(m.physics, m.sand.soil)
		var kick: Vector3 = spray.Side(1)
		expect(kick.x * side > 3. and kick.z < 0., "powered sidewall throws outward and back")
	m.physics.RutDepth = .65
	rear.hit.y -= .65
	rear.roost = Vector3(0., 4., -5.)
	spray.LoadedWheels(m.physics, m.sand.soil)
	var mouth: Vector3 = spray.Source(m.physics, 1, 0., 0.)
	expect(mouth.y >= s.height(mouth.x, mouth.z), "buried tread clears the upper lip")
	expect(s.touched == 0 and s.in_flight.is_empty(), "presentation creates no extra mass")
	spray.free()


# Only the loaded wheel on an uneven crest can feed the dense arc.
func one_sided(s: Sand):
	var m = MachineApi.Create(s, spec.MachineTwin)
	m.spawn(Vector2.ZERO)
	var spray := Spray.new()
	root.add_child(spray)
	m.throttle = 1.
	for i in [2, 3]:
		var axle = m.wheels[i]
		axle.contact = true
		axle.force = m.mass * spec.MachineG * .5
		axle.shear = 7.
		axle.sink = .05
		axle.speed = 30.
		axle.roost = Vector3(0., 4., -5.)
		m.wheels[i ^ 1].force = 0.
		var correct: bool = spray.LoadedWheels(m.physics, m.sand.soil) > .4
		correct = correct and spray.Thrust(i) > .4 and spray.Thrust(i ^ 1) == 0.
		expect(correct, "only the loaded side of a quad throws")
	spray.free()


# The same slip at every speed: more ground a second, so a fuller and higher throw, with no
# step on the way, and it always begins at the tire as it is drawn.
func over_speed(s: Sand):
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	var spray := Spray.new()
	root.add_child(spray)
	var rear = m.wheels.back()
	var up := 0.
	var most := 0.
	var smooth := true
	var close := true
	for going in range(1, 37):
		var hub: Vector3 = m.p + m.basis * (rear.anchor + Vector3.UP * rear.compression)
		m.v = m.basis.z * going
		rear.contact = true
		rear.force = m.mass * spec.MachineG
		rear.speed = (going + 6.) / rear.radius
		rear.shear = 6.
		rear.sink = .05
		rear.loose = .6
		rear.roost = Vector3(0., 4., -5.)
		# The tire felt the ground a sixtieth of a second ago.
		rear.hit = hub - Vector3.UP * rear.radius - m.v / 60.
		spray.LoadedWheels(m.physics, m.sand.soil)
		var kick: Vector3 = spray.Side(1)
		var amount: float = spray.Amount(1)
		if going > 1:
			smooth = smooth and kick.y > up and kick.y < up + 1. and amount > most and amount < most * 1.5
		up = kick.y
		most = amount
		var behind: float = (hub - spray.Source(m.physics, 1, 0., 0.)).dot(m.basis.z)
		close = close and behind > 0. and behind < rear.radius
	print("  At 36 m/s: thrown up at %.1f m/s, amount %.1f" % [up, most])
	expect(smooth, "the throw grows with speed and has no step")
	expect(close, "the throw begins at the tire at any speed")
	spray.free()
