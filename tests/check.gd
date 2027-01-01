extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RideControlsApi = load("res://src/input/RideControls.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Rocking = preload("res://tests/fixtures/rocking.gd")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const Game = preload("res://src/main.tscn")
const DT = 1. / 120.
var checks := 0
var failures := 0


func _initialize():
	call_deferred("run")


func expect(ok: bool, description: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", description)


func run():
	var t = Time.get_ticks_msec()
	var s = Dunes.new()
	test_surface(s)
	test_ridge_parking(Sand.new())
	for quad in [false, true]:
		test_flight(s, quad)
		test_controls(s, quad)
		test_earthworks(quad)
		test_airline(quad)
		test_jumps(quad)
		test_rest(quad)
	test_impact()
	test_grains()
	test_menus()
	print(
		"Slipcrest: %d checks, %d failures, %d ms" % [checks, failures, Time.get_ticks_msec() - t]
	)
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func test_surface(s):
	for x in [-10., 0., 10.]:
		var before: float = s.height(x, 10.)
		var contact := Vector3(x, before, 10.)
		var other = MachineApi.Create(s, true)
		for i in 6:
			s.imprint(contact + Vector3.BACK * .11, contact - Vector3.BACK * .11, .23, 1., 7., DT)
		expect(other.sand.height(x, 10.) < before - .025, "shared displacement across tile edge")
		expect(
			s.offset(x, 9.94) < -.015 and s.offset(x, 10.06) < -.015, "continuous rut across seam"
		)
		expect(s.offset(x + .15625, 10.) > .004, "displaced sand creates a shoulder")
		expect(s.offset(x + .7, 10.) == 0, "ground clears to original profile")
		expect(s.normal(x + .1, 10.).is_normalized(), "normal follows deformation")
	s.imprint(Vector3(2, 0, 2), Vector3(2, 0, 1.8), .24, 1., .1, DT)
	s.imprint(Vector3(4, 0, 2), Vector3(4, 0, 1.8), .24, 1., 19., DT)
	expect(s.offset(4, 1.95) < s.offset(2, 1.95), "wheelspin cuts deeper")
	expect(s.tiles.has(Vector2i(-1, -1)) == false, "sparse allocation")


func test_ridge_parking(s: Sand):
	for model in 6:
		var m = MachineApi.Create(s, model)
		var lifted := 0.
		for id in spec.PlaceIds:
			var start = spec.PlaceAt(id)
			m.spawn(start)
			for w in m.wheels:
				var foot: Vector3 = m.p + m.basis * (w.anchor - Vector3.UP * w.radius)
				lifted = maxf(lifted, foot.y - s.height(foot.x, foot.z) - w.sag * m.basis.y.y)
		# On the lava of Blackreach a tire can hang over a gap between two blocks.
		expect(lifted < .04, "stock vehicle %d reaches the ground at every start" % model)


func test_flight(s, quad):
	var m = MachineApi.Create(s, quad)
	var count = s.touched
	m.spawn(Vector2.ZERO)
	m.p.y += 40
	m.basis = Basis.IDENTITY
	# In the air the wheels hang. Legs still folded would push off nothing.
	for w in m.wheels:
		w.compression = -w.sag
	m.step(DT, 0., 0., 0., 0., 0., false)
	expect(absf(m.v.y + spec.MachineG * DT) < .00001, "free fall")
	for i in 45:
		m.step(DT, .4, 0., .7, .8, .67, false)
	expect(m.air > .37 and not m.grounded, "in flight")
	expect(m.basis.z.y < -.12 and m.basis.z.x < -.02 and m.basis.x.y > .09, "pitch, yaw and roll")
	expect(s.touched == count, "no cuts in air")
	expect(m.wheels[0].compression < -.07, "unloaded suspension extends")
	expect(absf(m.basis.determinant() - 1.) < .00001, "orientation remains orthonormal")
	m.spawn(Vector2.ZERO)
	m.basis = Basis(Vector3.RIGHT, PI)
	m.step(DT, 0., 0., 0., 0., 0., false)
	expect(m.disabled > 0, "inverted landing triggers crash")
	for i in ceili(spec.MachineCrashTime / DT) + 2:
		m.step(DT, 0., 0., 0., 0., 0., false)
	expect(m.disabled <= 0 and m.basis.y.y > .92, "auto recovery")


func test_controls(s, quad):
	var m = MachineApi.Create(s, quad)
	m.spawn(Vector2(-4., 0.))
	for i in 218:
		m.step(DT, 1., 0., 0., 0., 0., false)
	var speed = m.speed()
	for i in 90:
		m.step(DT, 0., 1., 0., 0., 0., false)
	expect(speed > 25. and m.speed() < speed * .75, "braking")
	m.spawn(Vector2(-10., 0.))
	for i in 180:
		m.step(DT, 0., 1., 0., 0., 0., false)
	expect(m.v.dot(m.basis.z) < -1., "reverse")
	m.spawn(Vector2(12., -10.))
	for i in 285:
		m.step(DT, 1., 0., .53 if i > 140 else 0., 0., 0., false)
	expect(m.basis.z.x < -.2, "turn right")
	var then = m.wheels.back().speed
	for i in 43:
		m.step(DT, 0., 0., .52, 0., 0., true)
	expect(m.physics.Drift > .82 and absf(m.wheels.back().speed) < absf(then), "handbrake")


func test_jumps(quad):
	var s = Dunes.new()
	s.Tall = 2.1
	var m = MachineApi.Create(s, quad)
	m.spawn(Vector2.ZERO)
	var rig = Rig.new()
	root.add_child(rig)
	rig.setup(m, quad)
	var max_error := 0.
	var max_compression := 0.
	var axle_error := 0.
	var brake_error := 0.
	var chain_error := 0.
	var last := 0
	var flights := 0
	for i in 120 * 20:
		# Loose sand no longer holds a heading, so a light hand keeps the line.
		m.step(DT, 1., 0., clampf(m.p.x * .03 + m.v.x * .1, -.3, .3), 0., 0., false)
		s.settle(DT)
		if i % 4:
			continue
		rig.sync()
		max_error = maxf(max_error, maxf(rig.grip_error, rig.peg_error))
		for k in m.wheels.size():
			var w = m.wheels[k]
			max_compression = maxf(max_compression, w.compression)
			var axle: Vector3 = rig.to_local(rig.tires[k][0].global_position)
			axle_error = maxf(axle_error, absf(axle.y - w.anchor.y - w.compression))
			if not quad:
				var mount: Transform3D = rig.calipers[k].transform
				brake_error = maxf(brake_error, mount.origin.distance_to(rig.tires[k][0].position))
				brake_error = maxf(brake_error, mount.basis.x.distance_to(rig.tires[k][1].x))
				brake_error = maxf(brake_error, mount.basis.y.distance_to(rig.tires[k][1].y))
		if not quad:
			var center: Vector3 = rig.tires[1][0].position + Vector3.RIGHT * .098
			for span in rig.chain:
				var tip: Vector3 = span.transform * (Vector3.DOWN * .576)
				chain_error = maxf(chain_error, absf(span.position.distance_to(center) - .122))
				chain_error = maxf(
					chain_error, absf(tip.distance_to(Vector3(.098, .414, -.156)) - .04)
				)
		if m.physics.LaunchCount > last:
			last = m.physics.LaunchCount
			# An ATV can bounce once more off its springs.
			if m.last_distance < 20.:
				continue
			expect(
				absf(m.physics.JumpOrigin.z - (66. + 100. * flights)) < 5. and m.last_distance < 50. and m.physics.LastPeak < 3.5,
				"one flight from each of the four brinks"
			)
			flights += 1
			print(
				"  ",
				"ATV" if quad else "MX",
				" jump ",
				m.physics.LaunchCount,
				"  %.1f m / %.2f s, %.1f m up from %.0f" % [m.last_distance, m.last_air, m.physics.LastPeak, m.physics.JumpOrigin.z]
			)
		if m.p.z > 425.:
			break
	if not quad:
		expect(brake_error < .001, "caliper stays on the moving hub without spinning")
		expect(chain_error < .001, "both chain runs follow the sprockets throughout suspension travel")
	expect(m.physics.Dust > 0. and m.physics.Dust < 1., "wheel work leaves dust on the chassis")
	expect(axle_error < .001 and max_error < .0001, "wheel centre, grip and peg constraints")
	expect(max_compression > .085, "suspension compresses on touchdown")
	expect(
		m.max_speed > 76 and flights == 4 and m.best_air > .82 and m.best_air < 1.3,
		"starter line"
	)
	expect(m.crash_count == 0, "starter landings")
	expect(s.tiles.size() > 20 and s.touched > 500, "grounded cuts remain along route")
	rig.free()


func test_rest(quad):
	for id in spec.PlaceIds:
		var pos = spec.PlaceAt(id)
		var m = MachineApi.Create(Sand.new(), quad)
		m.spawn(pos)
		var start = m.p
		for i in 360:
			m.step(DT, 0., 0., 0., 0., 0., false)
		expect(
			m.grounded and m.p.distance_to(start) < 1.5,
			"idling at " + str(pos) + " motion " + str(m.p - start)
		)


func test_earthworks(quad):
	var s := Dunes.new()
	var m = MachineApi.Create(s, quad)
	m.spawn(Vector2.ZERO)
	var depth := 0.
	var deep := 0.
	for i in 960:
		m.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		if i == 119:
			depth = m.physics.RutDepth
		if i == 239:
			expect(m.digging and absf(m.p.z) < .45 and absf(m.p.x) < .1, "front brake holds while digging")
		# Sand runs back under a wheel in its hole, so one tick says little. Once it is
		# deep enough the tread climbs out of it against the brake.
		deep = maxf(deep, m.physics.RutDepth)
	expect(deep > depth + .075 and deep > .30, "continued excavation beyond old range")
	expect(s.tossed > .0 and s.shifted > .08, "wheel throws excavated sand")
	# Let the disturbed slope settle when the source of shear stops.
	for i in 840:
		s.settle(DT)
	var balance := 0.
	var peak := 0.
	var depth_after := 0.
	for img in s.tiles.values():
		for value in img.get_data().to_float32_array():
			balance += value * spec.SandPitch * spec.SandPitch
			peak = maxf(peak, value)
			depth_after = maxf(depth_after, -value)
	print(
		"  ",
		"ATV" if quad else "MX",
		(
			" spin %.3f m, settled %.3f m, bank %.3f m, volume error %.9f m³"
			% [deep, depth_after, peak, balance]
		)
	)
	expect(peak > .10 and depth_after > .22, "bank and pit remain")
	expect(s.in_flight.is_empty() and s.pending_slopes == 0, "settles to rest")
	expect(absf(balance) < .00001 and absf(s.tossed) < .00001, "excavation equals deposited volume")
	# Rocking works a way out of a pit.
	var driver := Rocking.new()
	var out := 0
	m.spawn(Vector2.ZERO)
	m.bury_for_rescue()
	while out < 960 and absf(m.p.z) < 2.5:
		var way := driver.input(m, DT)
		m.step(DT, way.x, way.y, 0., 0., 0., false)
		s.settle(DT)
		out += 1
	print("    rocked out of a pit in %.1f s" % (out * DT))
	expect(out > 60 and out < 960 and m.crash_count == 0, "rock out of a pit")


func test_airline(quad):
	var s := Dunes.new()
	var m = MachineApi.Create(s, quad)
	m.spawn(Vector2.ZERO)
	m.p += Vector3.UP * 30.
	m.v = Vector3(0., 0., 17.)
	m.basis = Basis.IDENTITY
	for k in 120:
		m.step(DT, .75, 0., .8, 0., 0., false)
	expect(m.air > .95 and m.v.y < -9., "steering in the air does not generate lift")
	expect(absf(m.p.x) < .15, "nor does it push a machine through the air")
	expect(s.touched == 0, "no midair marks while steering")


func test_impact():
	var s = Dunes.new()
	var a = MachineApi.Create(s)
	var b = MachineApi.Create(s, true)
	a.p = Vector3.ZERO
	b.p = Vector3(.34, 0, 0)
	a.v = Vector3(2., 0, 0)
	var p = a.mass * a.v
	a.collide(b)
	expect(
		(a.v * a.mass + b.v * b.mass).distance_to(p) < .01, "collision preserves linear momentum"
	)
	expect(b.v.x > a.v.x and a.p.distance_to(b.p) > .7, "collision separates riders")

	a.p = Vector3.ZERO
	b.p = Vector3(.2, 0, 2.04)
	a.v = Vector3(0, 0, 7)
	b.v = Vector3.ZERO
	a.collide(b)
	expect(b.v.z > 0 and a.v.z < 7., "nose to tail collision before chassis overlap")
	expect(absf(a.spin.y) > .01, "glancing wheel contact generates yaw")
	b.p = a.p + Vector3.UP * 1.2
	var previous = b.v
	a.collide(b)
	expect(b.v == previous, "jumping over a rider clears their chassis")


func test_grains():
	var m = MachineApi.Create(Dunes.new())
	m.spawn(Vector2.ZERO)
	var spray = preload("res://src/rendering/effects/WheelSpray.cs").new()
	root.add_child(spray)
	spray.Sync(m.physics, m.sand.soil, m.sand.revision, 1. / 30., true)
	expect(spray.Sheets.Count == 0, "no spray at rest")
	for i in 168:
		m.step(DT, 1., 0., 0., 0., 0., false)
		if i % 4 == 0:
			spray.Sync(m.physics, m.sand.soil, m.sand.revision, 1. / 30., true)
	expect(spray.Sheets.Count > 0 and spray.LiveClods <= spray.ClodLimit, "bounded spray under power")
	m.p.y += 14.
	for i in 84:
		m.step(DT, 1., 0., 0., 0., 0., false)
		if i % 4 == 0:
			spray.Sync(m.physics, m.sand.soil, m.sand.revision, 1. / 30., true)
	expect(
		spray.Amount(1) == 0. and spray.StripAge(1, 0) > .5, "nothing new leaves a tire in the air"
	)
	spray.free()


func test_menus():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	var event = InputEventJoypadButton.new()
	event.pressed = true
	event.device = 6
	event.button_index = JOY_BUTTON_A
	expect(g.controls.event(event) == [6, "ok"], "pad event retains controller ID")
	var key = InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_M
	expect(g.controls.event(key) == [spec.RideControlsRight, "ok"], "second keyboard join")
	expect(RideControlsApi.axis(.11) == 0 and RideControlsApi.axis(1.) > .99, "analog dead zone")
	g.press(3, "ok")
	expect(g.home.page == "Single Player","solo options")
	g.press(3, "ok")
	expect(g.mode == spec.RideGameModeRide and g.active == 1 and g.controls.slots[0] == 3, "solo")
	g.device_changed(3, false)
	expect(g.mode == spec.RideGameModePause and g.controls.reconnect == 0, "device loss pauses")
	g.press(4, "ok")
	expect(g.mode == spec.RideGameModeRide and g.controls.slots[0] == 4, "device reassigned")
	g._fade = 1.
	g.device_changed(4, false)
	expect(g.mode == spec.RideGameModeRide and g.controls.reconnect == -1, "no pause under the loading cover")
	g._fade = 0.
	g.ReportLost()
	expect(g.mode == spec.RideGameModePause and g.controls.reconnect == 0, "device loss pauses once the cover lifts")
	g.press(4, "ok")
	expect(g.mode == spec.RideGameModeRide and g.controls.slots[0] == 4, "the same device returns")
	g._fade = 1.
	g.device_changed(4, false)
	g.device_changed(4, true)
	g._fade = 0.
	g.ReportLost()
	expect(g.mode == spec.RideGameModeRide, "back before the cover lifts")
	g.controls.reconnect = 0
	g.mode = spec.RideGameModePause
	g.press(4, "ok")
	expect(g.mode == spec.RideGameModeRide and g.controls.reconnect == -1, "a device that still holds its slot can confirm")
	g.garage()
	g.press(-2, "down")
	expect(g.rows()[g.cursor]=="Multiplayer", "multiplayer below single player")
	g.press(-2, "ok")
	g.press(-2, "up")
	g.press(-2, "up")
	g.press(-2, "ok")
	expect(g.home.page == "Split screen" and g.layout == 1,"split screen setup")
	g.press(1, "ok")
	g.press(1, "ok")
	expect(g.mode == spec.RideGameModeJoin, "same pad cannot join twice")
	g.device_changed(1, false)
	expect(g.mode == spec.RideGameModeGarage, "lost player during join")
	if g.home.page == "":
		g.home.enter(g,"Multiplayer")
		g.home.enter(g,"Split screen")
	g.press(3, "ok")
	g.press(6, "ok")
	expect(g.mode == spec.RideGameModeRide and g.layout == 1 and g.active == 2, "side by side")
	expect(g.riders[0].sand == g.riders[1].sand, "one terrain per game")
	for i in 154:
		g.advance(DT, [[.8, 0., 0., 0., 0., false], [0., 0., 0., 0., 0., false]])
	expect(g.riders[0].v.length() > 3 and g.riders[1].v.length() < .5, "independent inputs")
	var p = g.riders[0].p
	g.press(6, "pause")
	g.cursor = g.rows().find("Split")
	g.press(3, "right")
	expect(g.layout == 2 and g.riders[0].p == p, "hot switch stacked without reset")
	g.cursor = g.rows().find("Mark start")
	g.press(3, "ok")
	for i in 190:
		g.advance(DT, [[1., 0., 0., 0., 0., false], [1., 0., 0., 0., 0., false]])
	g.pause_ride()
	g.cursor = g.rows().find("Restart line")
	g.press(3, "ok")
	expect(
		g.mode == spec.RideGameModeRide and g.riders[0].p.distance_to(p) < .3 and g.riders[0].speed() == 0,
		"restart at mark"
	)
	g.device_changed(3, false)
	g.device_changed(6, false)
	g.press(spec.RideControlsLeft, "ok")
	expect(g.mode == spec.RideGameModePause, "wait for both riders to return")
	g.press(spec.RideControlsRight, "ok")
	expect(g.mode == spec.RideGameModeRide, "both pads replaced")
	g.store_path = "res://build/testing-riders.cfg"
	g.demo = false
	g.best = 2.54
	g.save_stats()
	g.free()
	g = Game.instantiate()
	g.store_path = "res://build/testing-riders.cfg"
	root.add_child(g)
	expect(g.layout == 2 and g.best == 2.54, "preferences and personal record persist")
	g.demo = true
	g.free()
	DirAccess.remove_absolute("res://build/testing-riders.cfg")
	DirAccess.remove_absolute("res://build/testing-riders.cfg.bak")
