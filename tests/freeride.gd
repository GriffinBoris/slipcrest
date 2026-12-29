extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RaceRunApi = load("res://src/gameplay/RaceRun.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Events = preload("res://src/gameplay/RideEvents.cs")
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
	for assisted in [false, true]:
		for sign_value in [-1., 1.]:
			for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				isolate(s, assisted, axis * sign_value)
	# One unmodified approach with four different airborne inputs.
	for axis in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		wall_run(s, axis)
	print("Freeride: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func wheelie(s: Sand, model: int, catch_it: bool):
	s.reseed(0)
	var m = MachineApi.Create(s, model)
	m.spawn(Vector2.ZERO)
	var peak := 0.
	var supported := 0
	var overturned := false
	var label := "model %d catch %s " % [model, catch_it]
	# Start the same pull as each model reaches rolling speed. Pulling
	# during wheelspin can leave the Twin bouncing on its rear tires.
	var onset := -1
	for i in 380:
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
	expect(supported > 38, label + "rear axle pivot")
	if catch_it:
		expect(peak > .43 and not m.crash_count, label + "feather before loop-out")
		expect(m.wheels.front().contact and m.wheels.back().contact, label + "controlled return")
	else:
		expect(peak > 1.13 and m.crash_count == 1, label + "past balance point")
		expect(overturned and m.crash_spin.x < -.5, label + "tumble continues backwards")
	m.recover()
	expect(not m.rear_balance and m.air_hold.is_zero_approx(), label + "reset")


# Free fall isolates the controls from takeoff bank and drivetrain reaction.
func isolate(s: Sand, assisted: bool, input: Vector3):
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	m.air_assist = assisted
	m.basis = Basis.IDENTITY
	m.p.y += 72.
	var takeoff_x = m.p.x
	m.v.z = 23.
	var rotation := Vector3.ZERO
	var cross_rate := 0.
	for i in 283:
		m.step(DT, 0., 0., input.y, input.x, input.z, false)
		var local = m.basis.transposed() * m.spin
		rotation += local * DT
		cross_rate = maxf(cross_rate, local.cross(input).length())
	var label := "assisted %s input %s " % [assisted, input]
	expect(m.flying and rotation.length() > TAU, label + "full turn")
	expect(cross_rate < .002, label + "independent angular rates")
	expect(absf(m.basis.determinant() - 1.) < .00001, label + "orthonormal pose")
	if not assisted:
		expect(absf(m.p.x - takeoff_x) < .001, label + "manual motion leaves trajectory alone")


func wall_run(s: Sand, input: Vector3):
	s.reseed(0)
	var m = MachineApi.Create(s)
	m.spawn(spec.ParksSites[0])
	var event := Events.new()
	var run = RaceRunApi.new()
	var onset := -1
	var bank := 0.
	var duration := 1.58 if input.x else 1.92
	for i in 1450:
		# Ignore suspension skips on the climb. Commit only once the
		# bike clears the finish gate and stays airborne for 17 ticks.
		if onset < 0 and m.p.z >= spec.ParksSites[0].y + 108. and m.air >= .14:
			onset = i
		var pressing := onset >= 0 and (i - onset) * DT < duration
		var stick := input if pressing else Vector3.ZERO
		m.step(DT, 1., 0., stick.y, stick.x, stick.z, false)
		s.settle(DT)
		event.style(run, m, DT)
		if m.flying:
			bank = maxf(bank, absf(m.basis.x.y))
		if m.disabled > 0. or run.score > 0.:
			break
	var label := "ROLL"
	if input.x:
		label = "BACKFLIP" if input.x < 0. else "FRONT FLIP"
	elif input.y:
		label = "360° SPIN"
	print("  Wall Run ", label, " result ", run.tricks, " peak bank ", rad_to_deg(asin(bank)))
	expect(m.launch_count == 1 and m.crash_count == 0, label + " lands")
	expect(run.tricks.begins_with(label) and run.score > 900., label + " counted after landing")
	if input.x:
		expect(bank < .04 and absf(run.rotation.z) < .05, label + " no side roll past vertical")
	if input.y:
		expect(bank < .1, "spin stays upright")
	event.free()
