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
	for assisted in [false, true]:
		for sign_value in [-1., 1.]:
			for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				isolate(air, assisted, axis * sign_value, true)
				isolate(air, assisted, axis * sign_value, false)
	print("Freeride: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# From the level floor of the Glass Lake basin. In the very loosest sand between
# the high dunes the Twin only lifts its front to 18 degrees.
func wheelie(s: Sand, model: int, catch_it: bool):
	s.reseed(0)
	var m = MachineApi.Create(s, model)
	m.spawn(Vector2(1128., -420.))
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
		var back := onset >= 0 and (not catch_it or elapsed < 106)
		var feather := catch_it and onset >= 0 and elapsed >= 106 and elapsed < 132
		m.step(DT, 1., 0., 0., -1. if back else 0., 0., feather)
		s.settle(DT)
		if m.stunt == "Wheelie":
			supported += 1
			peak = maxf(peak, asin(clampf(m.basis.z.y, -1., 1.)))
		if m.disabled > 0. and m.basis.y.y < 0.:
			overturned = true
		# The front comes down by its own weight, however long that takes.
		returned = catch_it and elapsed > 132 and m.wheels.front().contact and m.wheels.back().contact
		if returned:
			break
	expect(supported > 38, label + "rear axle pivot")
	if catch_it:
		expect(peak > .4 and not m.crash_count, label + "feather before loop-out")
		expect(returned, label + "controlled return")
	else:
		expect(peak > 1.13 and m.crash_count == 1, label + "past balance point")
		expect(overturned and m.crash_spin.x < -.5, label + "tumble continues backwards")
	m.recover()
	expect(not m.rear_balance and m.twist.is_zero_approx(), label + "reset")


# Free fall isolates the controls from takeoff bank and drivetrain reaction.
# With the rear brake held a rider throws the machine right round. Otherwise
# the body only tilts it as far as it can reach, and lets it come back.
func isolate(s: Dunes, assisted: bool, input: Vector3, thrown: bool):
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	m.air_assist = assisted
	m.basis = Basis.IDENTITY
	m.p.y += 72.
	for w in m.wheels:
		w.compression = -w.sag
	var takeoff_x = m.p.x
	m.v.z = 23.
	var rotation := Vector3.ZERO
	var cross_rate := 0.
	var furthest := 0.
	for i in 283:
		var held := 1. if thrown or i < 150 else 0.
		m.step(DT, 0., 0., input.y * held, input.x * held, input.z * held, thrown)
		var local = m.basis.transposed() * m.spin
		rotation += local * DT
		furthest = maxf(furthest, rotation.length())
		cross_rate = maxf(cross_rate, local.cross(input).length())
	var label := "assisted %s input %s thrown %s " % [assisted, input, thrown]
	if thrown:
		expect(m.flying and rotation.length() > TAU, label + "full turn")
	else:
		expect(m.flying and furthest > .2 and furthest < .8, label + "tilts as far as the body reaches: %.2f" % furthest)
		# The assist also lowers the nose along the falling path.
		if assisted:
			rotation.x -= clampf(-atan2(m.v.y, 23.) * .55, -.29, .26)
		expect(rotation.length() < .14, label + "comes back: %s" % rotation)
	if not assisted:
		expect(cross_rate < .002, label + "independent angular rates")
	expect(absf(m.basis.determinant() - 1.) < .00001, label + "orthonormal pose")
	if not assisted:
		expect(absf(m.p.x - takeoff_x) < .001, label + "manual motion leaves trajectory alone")
