extends SceneTree
const Game = preload("res://src/main.tscn")
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Parks = preload("res://src/simulation/terrain/parks.gd")
const Sand = preload("res://src/simulation/terrain/sand.gd")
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
	var sand := Sand.new()
	var legacy := Machine.new(sand, 0, [2, 1, 2, 1])
	expect(legacy.power == 2 and legacy.pressure == 0, "legacy four-slot setup")
	var capped := Machine.new(sand, 0, [8, 9, 8, 6, 5])
	expect(capped.tire == 2 and capped.motor == 4 and capped.power == 4, "per-slot limits")
	for kind in Machine.RATED_WATTS.size():
		for motor in Machine.Motor.size():
			for power in Machine.Power.size():
				var m := Machine.new(sand, kind, [0, motor, power, 0, 0])
				expect(
					m.motor == motor and m.power == power and m.watts > 0. and m.pull > 0.,
					"motor + map %d/%d/%d" % [kind, motor, power]
				)
		var wide := Machine.new(sand, kind, [0, Machine.Motor.RACE_BUILD, Machine.Power.UNLIMITED])
		expect(wide.ratios.back() == Machine.RATIOS.back(), "top gear preserved for model %d" % kind)
		expect((wide.ratios[1] > Machine.RATIOS[1]) == wide.caged(), "low gears match chassis for model %d" % kind)
		var stock := sprint(sand, kind, Machine.Motor.STOCK, Machine.Power.STANDARD)
		var quick := sprint(sand, kind, Machine.Motor.BIG_BORE, Machine.Power.HOLESHOT)
		var fast := sprint(sand, kind, Machine.Motor.RACE_BUILD, Machine.Power.UNLIMITED)
		expect(stock <= 210, "stock 0-30 mph within 1.75 s for model %d" % kind)
		expect(quick < stock and fast < stock, "quicker launch on both builds for model %d" % kind)
	print("Tuning: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func sprint(sand: Sand, kind: int, motor: int, power: int) -> int:
	sand.reseed(0)
	var m := Machine.new(sand, kind, [0, motor, power, 0, 0])
	m.spawn(Parks.SITES[5])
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
	for i in g.PARTS.size():
		expect(g.CHOICES[i].size() == Machine.PART_COUNTS[i], "setup width " + g.PARTS[i])
		expect(g.CHOICES[i].size() == g.NOTES[i].size(), "part hint " + g.PARTS[i])
	g.mode = g.Mode.SHOP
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
	g.mode = g.Mode.SHOP
	g.mechanic = 1
	g.customize("Restore stock", 1)
	expect(g.builds[0][0] == [0, 4, 4, 0, 0] and g.builds[1][5] == [0, 0, 0, 0, 0], "local reset")
	g.free()
	DirAccess.remove_absolute(SAVE)
