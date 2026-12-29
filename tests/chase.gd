extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Chase = preload("res://src/camera/ChaseCamera.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


const Ramp = preload("res://tests/fixtures/ChaseRamp.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	for site in [0, 2]:
		ride(site)
	for mode in [0, 1]:
		steep_ramp(mode)
		flip(mode)
	tow_and_crash()
	print("Chase: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func camera(mode: int, aspect := 16. / 9.) -> Chase:
	var c := Chase.new()
	c.mode = mode
	c.slot_aspect = aspect
	c.shake = false
	root.add_child(c)
	return c


# A single MX run per site drives both boom lengths and all three layouts.
# Measure through the launch, flight and landing in a 30 fps render loop.
func ride(site: int):
	var s := Sand.new()
	var m = MachineApi.Create(s)
	m.spawn(spec.ParksSites[site])
	var views := []
	for aspect in [16. / 9., 8. / 9., 32. / 9.]:
		for mode in [0, 1]:
			views.append(camera(mode, aspect))
	var samples := 0
	var slope_sum := 0.
	var aim := [0., 0., 0., 0., 0., 0.]
	var worst_step := 0.
	var clearance := INF
	var bottom := 0.
	for tick in 1380:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
		if tick % 4:
			continue
		var angle := rad_to_deg(atan2(m.v.y, Vector2(m.v.x, m.v.z).length()))
		var climbing = m.grounded and m.v.length() > 8. and angle > (17. if site == 0 else 8.)
		if climbing:
			samples += 1
			slope_sum += angle
		for i in views.size():
			var cam: Chase = views[i]
			var previous := cam.basis.z
			cam.Follow(m.physics, m.sand.soil, 4. * DT, Vector2.ZERO, false, null, null)
			if climbing:
				aim[i] += rad_to_deg(asin(-cam.basis.z.y))
			if tick:
				worst_step = maxf(worst_step, rad_to_deg(previous.angle_to(cam.basis.z)))
			var eye := cam.position
			clearance = minf(clearance, eye.y - s.height(eye.x, eye.z))
			for w in m.wheels:
				var hub: Vector3 = m.p + m.basis * (w.anchor + Vector3.UP * w.compression)
				var p := cam.to_local(hub - Vector3.UP * w.radius)
				var y := .5 + .5 * p.y / p.z / tan(deg_to_rad(cam.fov * .5))
				bottom = maxf(bottom, y if p.z < -cam.near else INF)
	var place: String = spec.ParksPlaces[site]
	expect(m.launch_count > 0 and not m.crash_count and samples > 20, place + " climb and land")
	for i in views.size():
		aim[i] /= maxi(1, samples)
		expect(aim[i] > (4. if site == 0 else -3.5), place + " looks uphill in view %d" % i)
		views[i].free()
	expect(worst_step < 4., place + " bounded aim change at 30 fps")
	expect(clearance > .35 and bottom < .99, place + " terrain and lower screen clearance")
	print(
		(
			"  %s climb %.1f° chase %.1f° wide %.1f° max step %.2f° low tire %.3f"
			% [place, slope_sum / maxi(1, samples), aim[0], aim[1], worst_step, bottom]
		)
	)


func steep_ramp(mode: int):
	var s := Ramp.new()
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	var cam := camera(mode)
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, false, null, null)
	var forward := -cam.basis.z
	expect(forward.y > .26, "steep launch looks uphill from rest")
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, true, null, null)
	expect(cam.basis.z.z > .72 and cam.basis.z.y > .25, "rear view faces downhill immediately")
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, false, null, null)
	expect((-cam.basis.z).distance_to(forward) < .001, "rear view release restores aim")
	var clearance := INF
	for tick in 60:
		cam.Follow(m.physics, m.sand.soil, 2. * DT, Vector2(.58, -1.), false, null, null)
		var eye := cam.position
		clearance = minf(clearance, eye.y - s.height(eye.x, eye.z))
	expect(absf(cam.basis.z.x) > .9 and clearance > .39, "manual orbit clears sand")
	m.spawn(Vector2.ZERO, PI)
	cam.initialized = false
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, false, null, null)
	expect(cam.basis.z.z > .72 and cam.basis.z.y > .25, "respawn drops prior incline and orbit")
	cam.free()


# Isolate camera response by posing a full revolution, including the
# vertical singularity at low speed and the sustained speed of a real jump.
func flip(mode: int):
	var m = MachineApi.Create(Sand.new())
	var cam := camera(mode)
	for speed in [1., 25.]:
		m.spawn(Vector2.ZERO)
		m.p.y += 20.
		m.grounded = false
		m.v.z = speed
		var locked := true
		for tick in 121:
			m.basis = Basis(Vector3.RIGHT, -TAU * tick / 120.)
			m.p += m.v * DT
			cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, false, null, null)
			locked = locked and -cam.basis.z.z > .94 and absf(cam.basis.x.y) < .001
		expect(locked, "flip does not reverse heading or bank the horizon")
	cam.free()


func tow_and_crash():
	var s := Sand.new()
	var m = MachineApi.Create(s, spec.MachineRail)
	var partner = MachineApi.Create(s, spec.MachineUtility)
	m.spawn(Vector2(0., 6.))
	partner.spawn(Vector2.ZERO)
	var cam := camera(0, 8. / 9.)
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, false, null, partner.physics)
	for rider in [m, partner]:
		var p := cam.to_local(rider.p)
		var half_height := -p.z * tan(deg_to_rad(cam.fov * .5))
		expect(absf(p.x) < half_height * cam.slot_aspect and absf(p.y) < half_height, "tow framing")
	for tick in 60:
		cam.Follow(m.physics, m.sand.soil, 2. * DT, Vector2(.5, 0.), false, null, partner.physics)
	expect(cam.pull_view < .01, "orbit returns control during a tow")
	var heading: float = cam.heading
	m.disabled = 2.
	m.basis = Basis(Vector3.UP, PI)
	cam.Follow(m.physics, m.sand.soil, DT, Vector2.ZERO, true, null, null)
	expect(not cam.rear and is_equal_approx(heading, cam.heading), "wreck keeps its heading")
	cam.free()
