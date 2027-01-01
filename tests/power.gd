extends SceneTree

static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const DT := 1. / 120.
const MPH := 2.2369363
var checks := 0
var failures := 0


# Keep the full deformable surface and wheel feedback, flattening only
# the underlying hills and initial soil variation for comparable runs.
const Patch = preload("res://tests/fixtures/PowerPatch.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	# Copy this script to a v0.5.0 checkout to reproduce the four original
	# builds. Run tools/godot --headless -s tests/power.gd -- --benchmark.
	if OS.get_cmdline_user_args().has("--benchmark"):
		var count := 6 if (Machine as Script).get_script_constant_map().has("TRUCK") else 4
		for track in [Patch.new(), dunes()]:
			for k in count:
				for setting in [0, 2]:
					measure(track, k, setting, 3000 if track is Patch else 2400, true)
		preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 0)
		return
	run_checks()
	print("Power: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# Horizontal speed avoids counting falling speed on a jump. The final
# three-second average smooths individual tyre and gearshift transients.
func measure(track: Sand, k: int, setting: int, ticks: int, report: bool) -> Dictionary:
	track.reseed(0)
	var m = MachineApi.Create(track, k, [0, 0, setting, 0, 0])
	m.spawn(Vector2.ZERO)
	var t30 := 0.
	var t60 := 0.
	var mean := 0.
	var peak := 0.
	var x0 := 0.
	var speed := 0.
	for i in ticks:
		m.step(DT, 1., 0., 0., 0., 0., false)
		track.settle(DT)
		speed = Vector2(m.v.x, m.v.z).length() * MPH
		if speed >= 30. and t30 == 0.:
			t30 = (i + 1) * DT
		if speed >= 60. and t60 == 0.:
			t60 = (i + 1) * DT
		peak = maxf(speed, peak)
		if i >= ticks - 360:
			mean += speed / 360.
			if i == ticks - 360:
				x0 = speed
	if report:
		print(
			(
				"%s %d %s 0–30 %.2fs 0–60 %.2fs, final 3s mean %.1f mph, change %.1f, peak %.1f mph, flights %d, crashes %d"
				% [
					"flat" if track is Patch else "dune",
					k,
					"Race" if setting == 2 else "Stock",
					t30,
					t60,
					mean,
					speed - x0,
					peak,
					m.physics.LaunchCount,
					m.crash_count
				]
			)
		)
	return {
		"sixty": t60,
		"peak": peak,
		"gear": m.gear,
		"crashes": m.crash_count,
		"flights": m.physics.LaunchCount
	}


func dunes() -> Dunes:
	var lane := Dunes.new()
	lane.Tall = 2.2
	return lane


func run_checks():
	for k in 6:
		var label := "model %d " % k
		var stock := measure(Patch.new(), k, 0, 558, false)
		var race := measure(Patch.new(), k, 2, 558, false)
		expect(stock.sixty > 0. and stock.sixty <= 4.45, label + "stock 0–60")
		expect(race.sixty > 0. and race.sixty <= 3.95, label + "Race 0–60")
		expect(stock.gear >= 3 and race.gear >= 3, label + "automatic gears")
		expect(stock.crashes + race.crashes == 0, label + "stable launches")
		if k == 3:
			# Full power after a long rear-first landing used to flip the Twin.
			var attempt := measure(dunes(), k, 2, 2400, false)
			expect(attempt.flights >= 4 and not attempt.crashes, label + "rear landing on Race")
		if k >= 4:
			var valley := measure(dunes(), k, 0, 1200, false)
			expect(valley.flights >= 1 and not valley.crashes, label + "jump and land")
		var track := Patch.new()
		track.reseed(0)
		var m = MachineApi.Create(track, k)
		m.spawn(Vector2.ZERO)
		expect(m.caged() == (k in [2, 4, 5]), label + "cage")
		expect(not m.manual and not m.shift(1), label + "automatic by default")
		m.manual = true
		expect(not m.shift(-1) and not m.shift(2), label + "lower limit and no gear skip")
		for g in range(2, 7):
			expect(m.shift(1) and m.gear == g and not m.shift(1), label + "select gear %d once" % g)
			for tick in 21:
				m.step(DT, 0., 0., 0., 0., 0., false)
		expect(not m.shift(1) and m.shift(-1) and m.gear == 5, label + "upper limit")
		m.spawn(Vector2.ZERO)
		m.clutch_pressed = true
		for tick in 102:
			m.step(DT, 1., 0., 0., 0., 0., false)
			track.settle(DT)
		expect(m.rpm > 6500. and m.physics.Clutch == 0. and m.shaft_torque == 0., label + "free rev")
		expect(m.v.length() < .1, label + "no clutch creep")
		if k == 4:
			expect(m.boost < .2, "light load while free revving")
		m.step(DT, 1., 1., 0., 0., 0., false)
		expect(not m.digging, label + "no burnout with clutch disengaged")
		m.clutch_pressed = false
		for tick in 287:
			m.step(DT, 1., 0., 0., 0., 0., false)
			track.settle(DT)
		expect(m.gear == 1 and m.v.z > 8. and m.rpm < 10400., label + "hold first under load")
		expect(m.shift(1), label + "quick shift under load")
		for tick in 220:
			m.step(DT, 1., 0., 0., 0., 0., false)
			track.settle(DT)
		expect(m.gear == 2 and not m.shift(-1), label + "downshift rev protection")
		if k == 4:
			var pressure: float = m.boost
			expect(pressure > .82, "boost builds under sustained load")
			for tick in 54:
				m.step(DT, 0., 0., 0., 0., 0., false)
				track.settle(DT)
			expect(m.boost < pressure * .13, "throttle lift vents the manifold")
		m.recover()
		expect(
			m.manual and m.gear == 1 and m.gear_wait == 0. and not m.clutch_pressed,
			label + "recover in manual"
		)
