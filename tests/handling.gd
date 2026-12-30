extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RaceRunApi = load("res://src/gameplay/RaceRun.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Controls = preload("res://src/input/RideControls.cs")
const Events = preload("res://src/gameplay/RideEvents.cs")
const DT := 1. / 120.
var failures := 0
var checks := 0


# Use the production wheel, displacement, packing and avalanche solvers.
# Remove the dune grade here so gravity cannot disguise tire resistance.
const Patch = preload("res://tests/fixtures/HandlingPatch.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var patch := Patch.new()
	for kind in 6:
		compaction(patch, kind)
		fast_turn(patch, kind)
		test_spin(patch, kind)
		roll(patch, kind)
		braked_corner(patch, kind)
	for kind in [spec.MachineMx, spec.MachineUtility]:
		slide_transition(patch, kind)
	pad_tap(patch)
	variable_slide(patch)
	high_speed(patch)
	landing(patch)
	for direction in [-1., 1.]:
		skid(patch, direction, 4.)
		skid(patch, direction, 14.)
		skid(patch, direction, 10., .10)
	crest(.75, 1)
	crest(1., 1)
	paired_descent()
	print("Handling: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func rolling(s: Sand, kind: int, speed: float) -> Machine:
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO)
	m.v.z = speed
	for w in m.wheels:
		w.speed = speed / w.radius
	return m


func coast(s: Sand, kind: int) -> Vector3:
	var m := rolling(s, kind, 12.)
	var start = s.shifted
	var sink := 0.
	for i in 300:
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
		if i >= 60:
			sink += m.wheels[0].sink / 240.
	return Vector3(sink, m.v.z, s.shifted - start)


func compaction(s: Patch, kind: int):
	s.reseed(0)
	s.soft = .09
	var hard := coast(s, kind)
	s.reseed(0)
	s.soft = .94
	var fresh := coast(s, kind)
	var used := coast(s, kind)
	print("  Model ", kind, " coast (sink, speed, volume) ", hard, " fresh ", fresh, " used ", used)
	expect(fresh.x > hard.x * 2. and fresh.x > .025, "soft support sinks under the same load")
	expect(fresh.y < hard.y - .64, "loose ground dissipates momentum")
	expect(fresh.z > hard.z * 1.30, "a softer bed cuts deeper")
	expect(
		used.x < fresh.x * .78 and used.y > fresh.y + .19, "a second vehicle feels the packed line"
	)
	expect(used.z < fresh.z * .86, "the packed line moves less material")
	s.reseed(0)
	expect(s.packing.is_empty() and s.packed(0., 10.) == 0., "no previous density after reseed")


func fast_turn(s: Patch, kind: int):
	s.reseed(0)
	s.soft = .78
	var m := rolling(s, kind, 24.)
	var slip := 0.
	var turn := 0.
	for tick in 540:
		m.step(DT, .84, 0., 1. if tick > 34 and tick < 396 else 0., 0., 0., false)
		s.settle(DT)
		slip = maxf(slip, absf(sideslip(m)))
		turn = maxf(turn, -atan2(m.v.x, m.v.z))
	# A deliberate turn can pass ninety degrees. Compare the tire heading
	# to the actual path instead of requiring a positive world Z speed.
	expect(turn > .72 and turn < 2., "full steering changes the travel direction")
	expect(slip > .17 and slip < .61, "loose sand slides under power without spinning around")
	expect(m.v.dot(m.basis.z) > 14., "fast corner maintains forward traction")
	expect(m.basis.y.y > .94 and m.crash_count == 0, "recover upright on release")


func test_spin(s: Patch, kind: int):
	s.reseed(0)
	s.soft = .89
	var m := rolling(s, kind, 0.)
	var speed_delta := 0.
	for tick in 170:
		m.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
		var w = m.wheels.back()
		speed_delta = maxf(speed_delta, w.speed * w.radius - m.v.dot(m.basis.z))
	expect(speed_delta > 2. and m.v.z > 3., "driven wheel slips while vehicle moves forward")
	expect(m.sand_work > .1 and s.shifted > .012, "under power the tires displace material")
	m.recover()
	expect(m.sand_work == 0. and m.wheels.back().sink == 0., "reset releases soil load")


func roll(s: Patch, kind: int):
	var m := rolling(s, kind, 24.)
	m.p.y += 35.
	var peak := 0.
	var speed := 0.
	for tick in 198:
		m.step(DT, 0., 0., 0., 0., 1. if tick < 56 else 0., false)
		peak = maxf(peak, absf(atan2(m.basis.x.y, m.basis.y.y)))
		speed = maxf(speed, absf(m.spin.dot(m.basis.z)))
	expect(peak > .07 and peak < .5 and speed < 1.2, "in the air a rider tilts the machine only as far as the body reaches")
	var bank := absf(atan2(m.basis.x.y, m.basis.y.y))
	print("  Air roll degrees, peak ", rad_to_deg(peak), " after release ", rad_to_deg(bank))
	# The machine comes back as the rider does, without swinging past.
	var rate := absf(m.spin.dot(m.basis.z))
	expect(bank < peak * .25 and rate < .3 and m.flying, "a released roll comes back on its own")


# Start straight and create slip with the same throttle, steering and rear
# brake inputs a player can give. The handling must also work outside a
# controlled broadside launch.
func braked_corner(s: Patch, kind: int):
	s.soft = .78
	var ordinary := 0.
	var plain := 0.
	for braking in [false, true]:
		s.reseed(0)
		var m := rolling(s, kind, 20.)
		var held := 0
		var peak := 0.
		var exit_speed := 0.
		for i in 408:
			var turn := 1. if i > 24 and i < 300 else 0.
			var slide: bool = braking and i > 90 and i < 240
			m.step(DT, .72, 0., turn, 0., 0., slide)
			s.settle(DT)
			if i > 90 and i < 240:
				peak = maxf(peak, absf(sideslip(m)))
			if slide:
				var angle := sideslip(m)
				if angle > deg_to_rad(12.) and m.powerslide > .7:
					held += 1
				exit_speed = m.v.length()
		if not braking:
			ordinary = s.shifted
			plain = peak
			expect(m.crash_count == 0, "clean turn under power")
		else:
			var label := "model %d " % kind
			print(
				"  ",
				label,
				(
					"peak slide %.1f degrees, held %.2f s, exit %.1f mph"
					% [rad_to_deg(peak), held * DT, exit_speed * 2.237]
				)
			)
			expect(s.shifted > ordinary * .8, label + "rear brake slide digs in")
			expect(peak > plain + .05, label + "the rear brake opens the slide")
			expect(held > 75 and peak < deg_to_rad(46.), label + "controlled slide under power")
			expect(
				m.crash_count == 0 and exit_speed > 11., label + "carries speed through the bend"
			)
			expect(
				absf(sideslip(m)) < .15 and m.drift_angle() == 0., label + "straightens on release"
			)


# Measure actual travel independently of the contact model and HUD.
func sideslip(m: Machine) -> float:
	return wrapf(atan2(m.v.x, m.v.z) - atan2(m.basis.z.x, m.basis.z.z), -PI, PI)


func slide_transition(s: Patch, kind: int):
	s.soft = .78
	s.reseed(0)
	var m := rolling(s, kind, 20.)
	var event := Events.new()
	var run = RaceRunApi.new()
	var label := "model %d " % kind
	var opposite := 0
	var rolling_on := 0.
	var seen := []
	for i in 720:
		# Hold a partial throttle on entry. Full throttle alone can now score.
		var gas := .73 if i < 90 else (0. if i < 120 else 1.)
		# Nothing catches the slide for the rider any more. They let go of the
		# bars and steer against it as it runs away, .15 s after they see it.
		var way := 1. if i < 330 else -1.
		seen.append(rad_to_deg(sideslip(m)) * way)
		var at: float = seen[maxi(0, i - 18)] if i < 330 or i > 348 else 0.
		var ahead: float = at + (at - seen[maxi(0, i - 30)]) * 1.5 if i < 330 or i > 360 else at
		var turn := way if ahead < 28. else 0. if ahead < 42. else -way
		m.step(DT, gas, 0., turn if i > 24 and i < 600 else 0., 0., 0., i > 90 and i < 600)
		s.settle(DT)
		event.style(run, m, DT)
		if i == 90:
			expect(run.score == 0., label + "no points for ordinary cornering")
		if i == 119:
			expect(
				m.powerslide == 0. and sideslip(m) > .17 and m.v.length() < 20.,
				label + "rear brake slides and slows without power"
			)
		if i > 119 and i < 330 and sideslip(m) > .15:
			rolling_on = maxf(rolling_on, m.powerslide)
		if i == 280:
			expect(rolling_on > .8, label + "roll back on throttle")
			expect(
				run.score > 60. and run.tricks.begins_with("DRIFT"),
				label + "freestyle rewards sideways travel"
			)
		if i >= 398 and i < 600 and sideslip(m) < -.2:
			opposite += 1
	expect(opposite >= 75, label + "sustains opposite slide after reversing with A held")
	expect(m.crash_count == 0 and absf(sideslip(m)) < .06, label + "recovers after countersteering")
	m.recover()
	expect(
		m.slide_control == 0. and m.powerslide == 0. and m.drift_angle() == 0.,
		label + "recover clears slide"
	)
	event.free()


# Exercise the pad binding as well as the physics. Two devices take the
# same corner. Only rider two taps A, then both straighten up.
func pad_tap(s: Patch):
	var controls := Controls.new()
	controls.slots = [6, 7]
	var riders := []
	s.reseed(0)
	s.soft = .78
	for id in controls.slots:
		var m := rolling(s, spec.MachineMx, 20.)
		m.p.x += 12. if id == 6 else -12.
		riders.append(m)
		pad_axis(id, JOY_AXIS_TRIGGER_RIGHT, .76)  # Leave the rear brake as the only slide input.
	var peak := [0., 0.]
	for i in 282:
		if i in [24, 174]:
			for id in controls.slots:
				pad_axis(id, JOY_AXIS_LEFT_X, 1. if i == 24 else 0.)
		if i in [90, 116]:
			var tap := InputEventJoypadButton.new()
			tap.device = 7
			tap.button_index = JOY_BUTTON_A
			tap.pressed = i == 90
			Input.parse_input_event(tap)
		Input.flush_buffered_events()
		for slot in 2:
			var m: Machine = riders[slot]
			var a = controls.poll(slot)
			m.step(DT, a[0], a[1], a[2], a[3], a[4], a[5])
			peak[slot] = maxf(peak[slot], absf(sideslip(m)))
		s.settle(DT)
	for id in controls.slots:
		pad_axis(id, JOY_AXIS_TRIGGER_RIGHT, 0.)
	Input.flush_buffered_events()
	print("  Pad turn peak %.1f deg, A tap %.1f deg" % [rad_to_deg(peak[0]), rad_to_deg(peak[1])])
	expect(
		peak[0] < .52 and peak[1] > peak[0] + .05, "short A press kicks out only the second rider"
	)
	for m in riders:
		expect(m.crash_count == 0 and absf(sideslip(m)) < .04, "pad recovers after release")


func pad_axis(id: int, axis: JoyAxis, value: float):
	var ev := InputEventJoypadMotion.new()
	ev.device = id
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)


func variable_slide(s: Patch):
	var pulls := []
	for soft in [.14, .78]:
		s.reseed(0)
		s.soft = soft
		var m := rolling(s, spec.MachineMx, 20.)
		var peak := 0.
		for i in 241:
			m.step(DT, .72, 0., 1. if i > 24 else 0., 0., 0., i > 90)
			s.settle(DT)
			peak = maxf(peak, sideslip(m))
		pulls.append(absf(atan2(m.v.x, m.v.z)) * m.v.length())
		print(
			(
				"  Surface %.2f, peak %.1f degrees, exit %.1f"
				% [soft, rad_to_deg(peak), rad_to_deg(sideslip(m))]
			)
		)
		if soft > .5:
			expect(sideslip(m) > peak * .8, "a slide lasts as long as A is held")
	expect(
		pulls[0] > 1.2 * pulls[1],
		"equal controls turn harder on firm ground than on loose"
	)


func high_speed(s: Patch):
	s.soft = .78
	var partial := 0.
	for stick in [.5, 1.]:
		s.reseed(0)
		var m := rolling(s, spec.MachineMx, 33.)
		var lock := 0.
		for tick in 275:
			m.step(DT, .84, 0., stick if tick > 34 else 0., 0., 0., false)
			s.settle(DT)
			lock = maxf(lock, -m.steer)
		var change := -atan2(m.v.x, m.v.z)
		print(
			(
				"  74 mph, stick %.1f, travel turns %.1f degrees, speed %.1f mph"
				% [stick, rad_to_deg(change), m.v.length() * 2.237]
			)
		)
		if stick == .5:
			partial = change
		else:
			# The harder it pulls through, the more speed it keeps and the
			# wider the same side force bends its path.
			expect(
				change * m.v.length() > 11.5 and change > 1.2 * partial, "outer stick tightens the turn at speed"
			)
			expect(lock > .24 and not m.crash_count, "front tire has usable lock at speed")


func landing(s: Patch):
	s.reseed(0)
	s.pour(Vector2(-.06, .18), 2.8)
	var peak := 0.
	var total := 0.
	for im in s.tiles.values():
		for h in im.get_data().to_float32_array():
			peak = maxf(peak, h)
			total += h
	expect(absf(total - 2.8) < .00001, "a large clump spreads across tiles without volume loss")
	expect(peak < .18, "a large clump disperses on impact")


func skid(s: Patch, direction: float, speed: float, soft := .86):
	s.reseed(0)
	s.soft = soft
	var m := rolling(s, spec.MachineMx, 1.)
	m.v.x = direction * speed
	var grabbed := 0.
	for i in 120:
		m.step(DT, 0., 0., 0., 0., 0., false)
		s.settle(DT)
		grabbed = maxf(grabbed, m.side_load)
		if m.disabled > 0.:
			break
	var cut := 0.
	var bank := 0.
	var net = s.tossed
	for im in s.tiles.values():
		for h in im.get_data().to_float32_array():
			cut = maxf(cut, -h)
			bank = maxf(bank, h)
			net += h
	print(
		"  Soil ",
		soft,
		" cross speed ",
		direction * speed,
		" cut ",
		cut,
		" bank ",
		bank,
		" falls ",
		m.crash_count
	)
	expect(
		absf(net * spec.SandPitch * spec.SandPitch) < .00001,
		"side push conserves sand in flight and on ground"
	)
	if soft < .2:
		expect(m.crash_count == 0, "firm surface lets the sidewall slide clear")
		expect(cut < .124 and grabbed < .63, "less sidewall burial on firm ground")
	elif speed > 8.:
		expect(
			cut > .12 and bank > .07 and grabbed > .55, "broadside catch piles up loose material"
		)
		expect(m.crash_count == 1 and m.basis.x.y * direction < -.5, "tips toward leading tire")
	else:
		expect(cut > .03 and m.crash_count == 0, "slower skid deforms sand and recovers")
		expect(absf(m.v.x) < .65, "shallow side slip stops")


# Open dunes with room ahead. A single landing can meet the face of a dune.
const DROPS := [Vector2(1720., -900.), Vector2(-2050., -420.), Vector2(1980., -1300.),
	Vector2(-2110., 330.), Vector2(940., 2140.), Vector2(-420., 2230.)]


func crest(demand: float, allowed: int):
	var falls := 0
	var metres := 0.
	for start: Vector2 in DROPS:
		var s = SandApi.new()
		var m = MachineApi.Create(s)
		m.spawn(start)
		m.v = m.basis.z * 24.
		for w in m.wheels:
			w.speed = 24. / w.radius
		for k in 540:
			m.step(DT, .84, 0., demand if k > 34 and k < 396 else 0., 0., 0., false)
			s.settle(DT)
		falls += 1 if m.crash_count > 0 else 0
		metres += m.total / 6.
	print("  Open dunes turn ", demand, " falls ", falls, " of 6, mean ", metres, " m")
	expect(falls <= allowed and metres > 85., "Open dunes powered turn and landing")


func paired_descent():
	var s = SandApi.new()
	var start: Vector2 = DROPS[2]
	var rail = MachineApi.Create(s, spec.MachineRail, [1, 0, 0, 0])
	var twin = MachineApi.Create(s, spec.MachineTwin)
	rail.spawn(start + Vector2(1.86, 0.))
	twin.spawn(start - Vector2(1.86, 0.))
	var peak := 0
	for i in 1200:
		rail.step(DT, 1., 0., 0., 0., 0., false)
		twin.step(DT, 1., 0., 0., 0., 0., false)
		rail.collide(twin)
		s.settle(DT)
		peak = maxi(peak, s.pending_slopes)
	print("  Split descent peak pending ", peak, " final ", s.pending_slopes)
	expect(minf(rail.total, twin.total) > 175., "both riders complete the descent")
	expect(peak > 1280 and peak < 26000, "busy tracks share slope checks")
	var net = s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			net += h
	expect(absf(net * spec.SandPitch * spec.SandPitch) < .00001, "grouped transfers conserve material")
	for i in 1500:
		s.settle(DT)
		if s.in_flight.is_empty() and s.pending_slopes == 0:
			break
	expect(s.in_flight.is_empty() and s.pending_slopes == 0, "both trails settle to rest")
