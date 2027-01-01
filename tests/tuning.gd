extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Game = preload("res://src/main.tscn")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const SAVE := "res://build/test-tuning.cfg"
const DT := 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	check.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func check():
	test_shop()
	var sand := Dunes.new()
	var legacy = MachineApi.Create(sand, 0, [2, 1, 2, 1])
	expect(legacy.power == 2 and legacy.pressure == 0, "legacy four-slot setup")
	var capped = MachineApi.Create(sand, 0, [8, 9, 8, 6, 5])
	expect(capped.tire == 2 and capped.motor == 4 and capped.power == 4, "per-slot limits")
	for kind in spec.MachineRatedWatts.size():
		for motor in spec.MachinePartCounts[1]:
			for power in spec.MachinePartCounts[2]:
				var m = MachineApi.Create(sand, kind, [0, motor, power, 0, 0])
				expect(
					m.motor == motor and m.power == power and m.watts > 0. and m.pull > 0.,
					"motor + map %d/%d/%d" % [kind, motor, power]
				)
		var wide = MachineApi.Create(sand, kind, [0, spec.MachineMotorRaceBuild, spec.MachinePowerUnlimited])
		expect(wide.ratios.back() == spec.MachineRatios.back(), "top gear preserved for model %d" % kind)
		expect((wide.ratios[1] > spec.MachineRatios[1]) == wide.caged(), "low gears match chassis for model %d" % kind)
		var stock := sprint(sand, kind, spec.MachineMotorStock, spec.MachinePowerStandard)
		var quick := sprint(sand, kind, spec.MachineMotorBigBore, spec.MachinePowerHoleshot)
		var fast := sprint(sand, kind, spec.MachineMotorRaceBuild, spec.MachinePowerUnlimited)
		print("  Model %d 0-30 mph in %.2f s, big bore %.2f, race build %.2f" % [kind, stock * DT, quick * DT, fast * DT])
		# What keeps the front of the long ones down on the gas takes weight off the driven wheels.
		var limit := 2. if kind in [spec.MachineRail, spec.MachineTruck] else 1.85
		expect(stock * DT <= limit, "stock 0-30 mph within %.2f s for model %d" % [limit, kind])
		# The heavy machines already spin their tires on stock power, so there the sand sets the time.
		var spare := 2 if kind in [spec.MachineRail, spec.MachineUtv, spec.MachineTruck] else -1
		expect(quick <= stock + spare and fast <= stock + spare, "quicker launch on both builds for model %d" % kind)
	print("Tuning: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func sprint(sand: Sand, kind: int, motor: int, power: int) -> int:
	sand.reseed(0)
	var m = MachineApi.Create(sand, kind, [0, motor, power, 0, 0])
	# Firm, wind-packed sand, so the engine sets the time and not the wheelspin.
	m.spawn(Vector2(-100., 0.))
	for i in 240:
		m.step(DT, 1., 0., 0., 0., 0., false)
		sand.settle(DT)
		if Vector2(m.v.x, m.v.z).length() >= 13.4112:
			return i + 1
	return 241


func test_shop():
	var g = Game.instantiate()
	g.store_path = SAVE
	g.demo = true
	root.add_child(g)
	for i in spec.RideGameParts.size():
		expect(spec.RideGameChoices[i].size() == spec.MachinePartCounts[i], "setup width " + spec.RideGameParts[i])
		expect(spec.RideGameChoices[i].size() == spec.RideGameNotes[i].size(), "part hint " + spec.RideGameParts[i])
	g.mode = spec.RideGameModeShop
	g.layout = 1
	g.selection[0] = 0
	g.selection[1] = 5
	g.customize("Motor", -1)
	g.customize("Power", -1)
	expect(g.value("Motor") == "Race build" and g.value("Power") == "Unlimited", "wrap left")
	g.customize("Rider", 1)
	for i in 2:
		g.customize("Motor", -1)
		g.customize("Power", -1)
	expect(g.value("Motor") == "Big bore" and g.value("Power") == "Holeshot", "second rider")
	g.demo = false
	g.save_stats()
	g.demo = true
	g.free()
	g = Game.instantiate()
	g.store_path = SAVE
	root.add_child(g)
	g.demo = true
	expect(g.builds[0][0] == [0, 4, 4, 0, 0] and g.builds[1][5] == [0, 3, 3, 0, 0], "saved tunes")
	g.mode = spec.RideGameModeShop
	g.mechanic = 1
	g.customize("Restore stock", 1)
	expect(g.builds[0][0] == [0, 4, 4, 0, 0] and g.builds[1][5] == [0, 0, 0, 0, 0], "local reset")
	g.free()
	DirAccess.remove_absolute(SAVE)
