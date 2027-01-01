extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const CAGED := [2, 4, 5]
var checks := 0
var failures := 0


# Hold the grade and the initial sand constant. The front wheel still
# leaves a compacted rut for the rear to shear on every pass.
const Patch = preload("res://tests/fixtures/TractionPatch.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var patch := Patch.new()
	for kind in 6:
		launch(patch, kind)
		burnout(patch, kind, false)
		burnout(patch, kind, true)
	response(patch)
	brake_and_clutch(patch)
	print("Traction: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func new_run(s: Patch, kind: int, rolling := false, tire := 0) -> Machine:
	s.reseed(0)
	var m = MachineApi.Create(s, kind, [tire])
	m.spawn(Vector2.ZERO)
	if rolling:
		m.v.z = 11.
		m.gear = 2
		for w in m.wheels:
			w.speed = m.v.z / w.radius
	return m


# Use wheel angular speed and actual forward progress, not the solver's
# reported slip, which also contains sideways scrub.
func advance(m: Machine, gas: float, brake := 0.) -> float:
	m.step(DT, gas, brake, 0., 0., 0., false)
	m.sand.settle(DT)
	var w: Tire = m.wheels.back()
	return w.speed * w.radius - m.v.z


func launch(s: Patch, kind: int):
	var m := new_run(s, kind)
	var label := "model %d " % kind
	var peak := 0.
	var pulling := 0
	for i in 90:
		var prior = m.v.z
		var slip := advance(m, 1.)
		peak = maxf(peak, slip)
		if slip > .3 and m.v.z > prior + DT and m.wheels.back().contact:
			pulling += 1
	expect(pulling > 30, label + "spins while accelerating under load")
	expect(peak > 2. and peak < 15. and m.v.z > 4., label + "bounded launch slip")
	var late := 0.
	for i in 300:
		var slip := advance(m, 1.)
		if i >= 240:
			late += slip / 60.
	expect(late < peak * 1.3 and m.v.z > 21., label + "the tread does not run away on a sustained run")
	print("  Model %d launch peak %.2f m/s, settled %.2f m/s at %.0f m/s" % [kind, peak, late, m.v.z])


func burnout(s: Patch, kind: int, rolling: bool):
	var m := new_run(s, kind, rolling)
	var label := "model %d " % kind
	var slip := 0.
	for i in 90:
		slip = advance(m, 1., 1.)
	if not rolling:
		expect(m.digging and absf(m.p.z) < .3 and m.physics.RutDepth > .065, label + "dig in place")
		expect(slip > 9. and m.gear <= 3, label + "no shift into highway gears at rest")
	elif kind in CAGED:
		# Nobody in a cage holds the gas open against the brake at speed.
		expect(not m.digging and m.v.z > 2. and m.v.z < 6. and slip < 3., label + "slows down with its gas shut")
	else:
		expect(not m.digging and m.v.z > 2. and slip > 4.5, label + "rolling burnout")
	var z = m.p.z
	for i in 300:
		slip = advance(m, 1.)
	expect(m.p.z - z > 8. and m.crash_count == 0, label + "drives out on brake release")
	expect(not m.digging and absf(slip) < 12., label + "regains grip after burnout")


func opening(s: Patch, gradual: bool, rolling: bool, tire := 0) -> float:
	var m := new_run(s, spec.MachineMx, rolling, tire)
	if rolling:
		for i in 60:
			advance(m, .12)
	var peak := 0.
	for i in 100:
		peak = maxf(peak, advance(m, i / 240. if gradual else 1.))
	return peak


func response(s: Patch):
	var snap := opening(s, false, true)
	var easy := opening(s, true, true)
	expect(snap > 6. and easy < 3., "rolling throttle snap breaks loose, gentle opening grips")
	s.soft = .15
	var firm := opening(s, false, false)
	s.soft = .95
	var soft := opening(s, false, false)
	var paddle := opening(s, false, false, 1)
	expect(soft > firm * 1.1, "loose sand gives way earlier than crust")
	expect(paddle < soft * .8, "paddles hold better in loose sand")
	print(
		(
			"  MX rolling snap %.2f m/s, easy %.2f, crust %.2f, soft %.2f, paddle %.2f"
			% [snap, easy, firm, soft, paddle]
		)
	)


func brake_and_clutch(s: Patch):
	s.soft = .56
	var m := new_run(s, spec.MachineMx, true)
	for i in 80:
		m.step(DT, 0., 0., 0., 0., 0., true)
		s.settle(DT)
	expect(m.v.z > 3. and absf(m.wheels.back().speed) < 1. and m.wheels[0].speed > 5., "rear brake holds the axle")
	for i in 90:
		m.step(DT, 1., 1., 0., 0., 0., true)
		s.settle(DT)
	m.recover()
	expect(m.physics.Drift == 0. and m.front_hold == 0., "release on reset")
	m = new_run(s, spec.MachineMx)
	m.manual = true
	m.clutch_pressed = true
	for i in 90:
		advance(m, 1.)
	expect(absf(m.v.z) < .05 and m.rpm > 6000., "free rev under clutch")
	m.clutch_pressed = false
	var peak := 0.
	for i in 90:
		peak = maxf(peak, advance(m, 1.))
	expect(m.gear == 1 and peak > 6. and m.v.z > 2., "manual clutch dump launches in first")
