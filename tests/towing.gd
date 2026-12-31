extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Machine := preload("res://src/simulation/vehicles/Machine.cs")
const Strap := preload("res://src/simulation/vehicles/RecoveryStrap.cs")
const Tow := preload("res://src/simulation/vehicles/Tow.cs")
const TowLine := preload("res://src/rendering/vehicles/TowLine.cs")
const Sand := preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func run():
	var children := root.get_child_count()
	attachment()
	await process_frame
	for kind in [spec.MachineMx, spec.MachineUtility, spec.MachineRail, spec.MachineTwin]:
		recover_with_rail(kind)
		await process_frame
	check(root.get_child_count() == children, "all test tow lines were freed")
	print("Towing: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 0 if failures == 0 else 1)


func attachment():
	var sand := Sand.new()
	var a = MachineApi.Create(sand, spec.MachineRail)
	var b = MachineApi.Create(sand, spec.MachineUtility)
	var pair := [a, b]
	var line := Tow.new()
	var webbing := TowLine.new()
	root.add_child(webbing)
	b.spawn(Vector2.ZERO)
	a.spawn(Vector2(0., 10.))
	check(line.toggle([a], 0) != "" and not line.attached, "two vehicles required")
	line.toggle(pair, 0)
	check(not line.attached, "30 ft maximum separation")
	a.spawn(Vector2(0., 6.5))
	a.v.z = 2.
	line.toggle(pair, 1)
	check(not line.attached, "cannot hook under speed")
	a.v.z = 0.
	b.grounded = false
	line.toggle(pair, 0)
	check(not line.attached, "cannot hook in flight")
	b.grounded = true
	line.toggle(pair, 1)
	webbing.Sync(line)
	check(line.attached and webbing.visible and line.resting > line.span, "slack on first attachment")
	check(webbing.Faces == 4, "webbing with four faces")
	for i in 2:
		var intended: Vector3 = pair[i].p + pair[i].basis * line.pins[i]
		check(webbing.Eye(i).distance_to(intended) < .001, "eye stays on chassis")
	var metrics := preload("res://tests/ManagedMetrics.cs").new()
	var bytes: int = metrics.ThreadBytes
	for i in 100:
		webbing.Sync(line)
	bytes = (metrics.ThreadBytes - bytes) / 100
	print("  Strap: %d bytes per frame" % bytes)
	check(bytes < 600, "drawing the strap makes %d bytes of garbage" % bytes)
	var start = a.p
	line.step(pair, DT)
	check(a.p == start and a.v == Vector3.ZERO and b.v == Vector3.ZERO, "no kick from slack")
	line.toggle(pair, 0)
	webbing.Sync(line)
	check(not line.attached and not webbing.visible, "other rider can detach")
	# A straight, taut span in free space cannot change total linear momentum.
	a.p.y += 3.
	b.p.y += 3.
	line.toggle(pair, 0)
	a.p.z += .66
	a.v.z = 1.
	var before = a.v * a.mass + b.v * b.mass
	start = a.p
	var end = b.p
	line.step(pair, DT)
	check(a.p == start and b.p == end, "line applies impulses without moving either body")
	check(a.tow_load > 0. and b.tow_load > 0. and b.v.z > 0., "both drawbars loaded")
	check(absf(b.v.length() * b.mass - line.pull * DT) < .001, "one tow impulse per fixed step")
	check(a.spin.length() > .0001, "off-center drawbar creates a reaction torque")
	var after = a.v * a.mass + b.v * b.mass
	check(after.distance_to(before) < .001, "equal and opposite momentum")
	check(line.tension > 0. and line.tension <= 1., "normalized load")
	a.v.z = -15.
	line.step(pair, DT)
	check(line.pull == 0., "damping never pushes the vehicles apart")
	a.p.z += 2.9
	line.step(pair, DT)
	check(not line.attached and not line.reason.is_empty(), "overstretch breaks the line")
	check(a.tow_load == 0. and b.tow_load == 0. and line.tension == 0., "release clears both loads")
	a.spawn(Vector2(1.86, 0.))
	b.spawn(Vector2(-1.86, 0.))
	line.toggle(pair, 0)
	check(line.attached and line.reason == "", "lateral reattachment clears old failure")
	b._crash(Vector3.BACK * 8., Vector3.ZERO)
	line.step(pair, DT)
	check(not line.attached and "crash" in line.reason, "automatic crash release")
	webbing.free()


func recover_with_rail(kind: int):
	var sand := Sand.new()
	var a = MachineApi.Create(sand, spec.MachineRail)
	var b = MachineApi.Create(sand, kind)
	# Loose sand between the dunes.
	a.spawn(Vector2(1376., -733.5))
	b.spawn(Vector2(1376., -740.))
	b.bury_for_rescue()
	var origin = b.p
	var pair := [a, b]
	var line := Tow.new()
	var webbing := TowLine.new()
	root.add_child(webbing)
	check(is_instance_of(line.strap, Strap), "the rail owns a fresh strap for model %d" % kind)
	# Settle the buried vehicle without any help. Then only the rail accelerates.
	for tick in 90:
		b.step(DT, 0., 0., 0., 0., 0., false)
		sand.settle(DT)
	check(b.bogged and absf(b.p.z - origin.z) < .1, "immobilized at rest")
	line.toggle(pair, kind % 2)
	var stable = line.attached
	var peak := 0.
	var highest := 0.
	var freed := -1
	for tick in 360:
		line.step(pair, DT)
		a.step(DT, 1., 0., 0., 0., 0., false)
		b.step(DT, 0., 0., 0., 0., 0., false)
		a.collide(b)
		sand.settle(DT)
		stable = stable and a.p.is_finite() and b.p.is_finite() and line.attached
		highest = maxf(highest, b.tow_load)
		peak = maxf(peak, line.pull)
		if freed < 0 and not b.bogged:
			freed = tick
		if tick % 40 == 0:
			webbing.Sync(line)
	check(stable and a.crash_count + b.crash_count == 0, "stable under load")
	check(highest >= .52 and peak <= spec.TowMaxForce, "enough load to extract but force limited")
	check(freed > 0 and not b.bogged and b.p.z > origin.z + 2., "real tow out of the pit")
	line.release()
	check(a.tow_load == 0. and b.tow_load == 0., "manual release clears assistance")
	print(
		(
			"  Pulled model %d free at tick %d, %.0f N peak, %.2f m traveled"
			% [kind, freed, peak, b.p.z - origin.z]
		)
	)
	webbing.free()
