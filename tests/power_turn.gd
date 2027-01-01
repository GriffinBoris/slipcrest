extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RaceRunApi = load("res://src/gameplay/RaceRun.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Events = preload("res://src/gameplay/RideEvents.cs")
const DT := 1. / 120.
var failures := 0
var checks := 0


const Basin = preload("res://tests/fixtures/PowerTurnBasin.cs")


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func corner(ground: Basin, kind: int, gas: float, speed := 11., lever := false) -> Dictionary:
	ground.reseed(0)
	var m = MachineApi.Create(ground, kind)
	var events := Events.new()
	var run = RaceRunApi.new()
	m.spawn(Vector2.ZERO)
	m.v.z = speed
	m.gear = 1 + int(speed / 10.)
	for w in m.wheels:
		w.speed = speed / w.radius
	var tread_slip := 0.
	var yaw := 0.
	var duration := 0.
	var soil := 0.
	var end_speed := 0.
	for i in range(-42, 408):
		var drive := (.15 if speed < 30. else gas) if i < 0 else (gas if i < 216 else .18)
		var turn := (.8 if speed < 30. else 1.) if i >= 0 and i < 216 else 0.
		m.step(DT, drive, 0., turn, 0., 0., lever and turn > 0.)
		ground.settle(DT)
		events.style(run, m, DT)
		if i == 0:
			soil = ground.shifted
		if i >= 36 and i < 216:
			var tread: float = m.physics.AxleRate * m.wheels.back().radius
			tread_slip += (tread - m.v.dot(m.basis.z)) / 180.
			yaw = maxf(yaw, rad_to_deg(m.physics.SlipAngle))
			if rad_to_deg(m.physics.SlipAngle) > 8.:
				duration += DT
		if i == 215:
			end_speed = m.v.length()
			soil = ground.shifted - soil
	expect(m.crash_count == 0 and absf(m.physics.SlipAngle) < .12, "recover on lift %d at %.1f" % [kind, speed])
	events.free()
	return {"slip": tread_slip, "angle": yaw, "duration": duration, "score": run.score, "soil": soil, "speed": end_speed}


# Same swept path, angle and load. Change only the drive stress. The shoulder
# must grow on the moving side, settle and remain physical after spray falls.
func carve(ground: Basin, load: float, direction: float) -> Dictionary:
	ground.reseed(0)
	var velocity := Vector3(4. * direction, 0., 10.)
	var left := Vector2(velocity.z, -velocity.x).normalized()
	for i in range(-40, 41):
		var p := velocity * i * DT
		ground.imprint(p, p - velocity * DT, .26, 1.25, 21.08, DT, .2 * i,
			.34, 26. / .34, Vector2.DOWN, 16., velocity.x, .86, 0., .42, .072, load)
		ground.settle(DT)
	var out := 0.
	var inside := 0.
	var sunk := 0.
	var before := 0.
	for tick in 540:
		if tick == 0 or tick == 539:
			for i in range(-24, 25):
				var at = left * float(i) * direction * spec.SandPitch
				var d = ground.height(at.x, at.y)
				if tick == 0:
					before = maxf(before, d)
				else:
					if i > 0:
						out = maxf(out, d)
					else:
						inside = maxf(inside, d)
					sunk = maxf(sunk, -d)
		ground.settle(DT)
	var mass = ground.tossed
	for image in ground.tiles.values():
		for value in image.get_data().to_float32_array():
			mass += value
	expect(absf(mass * spec.SandPitch * spec.SandPitch) < .00001, "all displaced sand accounted for")
	return {"bank": out, "inside": inside, "depth": sunk, "slump": before - out, "volume": ground.shifted}


func _initialize():
	var ground := Basin.new()
	# Drop a heavy clump on an existing shoulder before any relaxation
	# pass. The lip cannot hold the entire clump on a single grid cell.
	ground.add(Vector2i.ZERO, .15)
	ground.pour(Vector2.ZERO, 1.2, true)
	var sum := 0.
	var top := 0.
	for tile in ground.tiles.values():
		for sample in tile.get_data().to_float32_array():
			sum += sample
			top = maxf(top, sample)
	expect(top < .24 and absf(sum - 1.35) < .00001, "clumps roll off a fresh lip without spikes or lost volume")
	for k in 6:
		var gentle := corner(ground, k, .55)
		var hard := corner(ground, k, 1.)
		var fast := corner(ground, k, 1., 33.)
		var kicked := corner(ground, k, 1., 11., true)
		print("  %d gentle/full rear slip %.1f/%.1f m/s, %.1f/%.1f deg, %.2fs, soil %.3f/%.3f, with the rear brake %.1f deg, %.0f/%.0f points" % [
			k, gentle.slip, hard.slip, gentle.angle, hard.angle, hard.duration, gentle.soil, hard.soil, kicked.angle, hard.score, kicked.score])
		expect(hard.slip > gentle.slip + 4., "axle outruns chassis %d" % k)
		expect(hard.angle > gentle.angle + 2. and hard.duration > .3, "sustained throttle slide %d" % k)
		expect(kicked.angle > hard.angle + 5. and kicked.score > 0. and gentle.score == 0., "the rear brake makes it a drift with points %d" % k)
		expect(hard.soil > 1.45 * gentle.soil, "powered tires displace more sand %d" % k)
		expect(fast.speed > 17. and fast.angle < 42., "full lock at speed %d" % k)
	var passive := carve(ground, 0., 1.)
	for side in [-1., 1.]:
		var cut := carve(ground, 1., side)
		print("  Carve ", side, " ", cut, " passive ", passive)
		expect(cut.volume > 1.5 * passive.volume and cut.bank > 1.24 * passive.bank, "shearing tread peels off a thicker strip")
		expect(cut.bank > cut.inside and cut.bank > .04, "raised outside bank under the next tire")
		expect(cut.slump > .004 and cut.depth > .045, "loose bank slumps into a persistent rut")
	print("Power turn: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
