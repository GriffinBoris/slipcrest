extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	var s := Sand.new()
	for model in [spec.MachineMx, spec.MachineUtility, spec.MachineTwin]:
		wheelie(s, model, false)
		wheelie(s, model, true)
	var air := Dunes.new()
	for axis in 3:
		isolate(air, axis)
	print("Freeride: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# From the level floor of the Glass Lake basin. The Twin has no power to go over,
# it rides on its rear wheels.
func wheelie(s: Sand, model: int, catch_it: bool):
	s.reseed(0)
	var m = MachineApi.Create(s, model)
	m.spawn(Vector2(1100., -400.))
	var peak := 0.
	var supported := 0
	var overturned := false
	var label := "model %d catch %s " % [model, catch_it]
	# Start the same pull as each model reaches rolling speed. Pulling
	# during wheelspin can leave the Twin bouncing on its rear tires.
	var onset := -1
	var returned := false
	for i in 460:
		if onset < 0 and m.v.z >= 3.:
			onset = i
		var elapsed := i - onset
		var back := onset >= 0 and (not catch_it or elapsed < 70)
		var feather := catch_it and onset >= 0 and elapsed >= 70 and elapsed < 96
		m.step(DT, 1., 0., 0., -1. if back else 0., 0., feather)
		s.settle(DT)
		if m.stunt == "Wheelie":
			supported += 1
			peak = maxf(peak, asin(clampf(m.basis.z.y, -1., 1.)))
		if m.disabled > 0. and m.basis.y.y < 0.:
			overturned = true
		# The front comes down by its own weight, however long that takes.
		returned = catch_it and elapsed > 96 and m.wheels.front().contact and m.wheels.back().contact
		if returned:
			break
	expect(supported > 38, label + "rear axle pivot")
	if catch_it:
		expect(peak > .4 and not m.crash_count, label + "feather before loop-out")
		expect(returned, label + "controlled return")
	elif model == spec.MachineTwin:
		expect(peak > .4 and not m.crash_count, label + "holds its front up")
	else:
		expect(peak > 1.13 and m.crash_count == 1, label + "past balance point")
		expect(overturned and m.physics.CrashSpin.x < -.5, label + "tumble continues backwards")
	m.recover()
	expect(m.stunt == "" and m.spin.is_zero_approx(), label + "reset")


# Free fall isolates the controls from takeoff bank and drivetrain reaction. What a
# rider holds turns the machine, either way alike, and leaves its path alone.
func isolate(s: Dunes, axis: int):
	var label: String = ["pitch ", "bars ", "lean "][axis]
	var turned := []
	for way in [-1., 1.]:
		var m = MachineApi.Create(s)
		m.spawn(Vector2.ZERO)
		m.basis = Basis.IDENTITY
		m.p.y += 72.
		for w in m.wheels:
			w.compression = -w.sag
		var takeoff_x = m.p.x
		m.v.z = 23.
		var held := Vector3.ZERO
		held[axis] = way
		var rotation := 0.
		for i in 283:
			m.step(DT, 0., 0., held.y, held.x, held.z, false)
			rotation += (m.spin * m.basis)[axis] * DT
		turned.append(rotation)
		expect(m.physics.Flying and absf(m.basis.determinant() - 1.) < .00001, label + "orthonormal pose")
		expect(absf(m.p.x - takeoff_x) < .001, label + "leaves its path alone")
	print("  In the air the %sturns it by %.1f and %.1f rad in 2.4 s" % [label, turned[0], turned[1]])
	expect(absf(turned[1]) > [TAU, .8, 3.][axis], label + "turns it")
	expect(absf(turned[0] + turned[1]) < .02 * absf(turned[1]), label + "works either way alike")
