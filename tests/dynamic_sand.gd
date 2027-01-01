extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
static var CELL: float = spec.SandPitch
static var AREA := CELL * CELL
var checks := 0
var failures := 0


# A level bed makes the comparison independent of engine tuning. Every pass
# has the same load, tire and material. The actual track and all airborne
# material use the production solver at the normal simulation rate.
const Pad = preload("res://tests/fixtures/DynamicSandPad.cs")


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func volume(s: Sand) -> float:
	var net = s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			net += h
	return net * AREA


func _initialize():
	var s := Pad.new()
	var roll := sweep(s, 16., .2, .0, .0)
	var fast := sweep(s, 45., .2, .0, .0)
	expect(fast.x > 7.5 and absf(fast.x - roll.x) < .18 * roll.x, "continuous high-speed cut")
	expect(fast.z > .042 and fast.w > .034, "rolling banks stay raised after settling")
	var driven := sweep(s, 45., 12., .0, 1.)
	expect(driven.x > fast.x * 2.5 and driven.y > 17., "wheelspin lifts a larger slice")
	expect(driven.z > .09 and driven.z > 1.75 * fast.z, "powered groove stays deep")
	var skid := sweep(s, 22., 8., 8., .75)
	var opposite := sweep(s, 22., 8., -8., .75)
	expect(skid.x > 53. and skid.w > .08 and skid.z > .16, "sidewall throws a deep bow")
	expect(absf(skid.x - opposite.x) < .05 * skid.x, "both slide directions move similar volume")
	var first := sweep(s, 45., 6., .0, .60)
	var repeated := sweep(s, 45., 6., .0, .60, 3)
	expect(repeated.z > first.z * 1.3, "another pass digs through the refill")
	expect(repeated.w > first.w * 1.1, "old banks receive fresh sand")
	everyday_tracks(s)
	deep_tracks(s)
	burnout(s)
	print("Dynamic sand: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# Use real suspension and drivetrain input. A rolling tire should move sand
# even without a throttle snap, brake hold or steering input.
func everyday_tracks(s: Pad):
	var depths: Array[float] = []
	for gas in [0., .45, 1., -1.]:
		s.reseed(0)
		depths.append(rail_pass(s, gas, PackedVector3Array()))
	print("  Settled rail depth, coast / roll-on / full / reverse (m) ", depths)
	expect(minf(depths[0], depths[1]) > .065, "coasting and part throttle cut loose sand")
	expect(depths[2] > depths[1] * 1.2, "wheelspin deepens the rolling line")
	expect(depths[3] > .035, "reverse cuts a track")

	# Sample the same ground each time, including when the wheels start
	# following a bank to one side of their original track.
	s.reseed(0)
	var path := PackedVector3Array()
	var laps: Array[float] = []
	for lap in 8:
		laps.append(rail_pass(s, 1., path))
	print("  Settled depth at the first pass footprints (m) ", laps)
	expect(laps.back() > laps.front() * 1.3, "ordinary laps deepen the same rut")
	# Late laps leave the first line by a hand's width now and then.
	expect(laps.slice(4).max() > laps[3], "the settled line keeps yielding after four passes")


func rail_pass(s: Pad, gas: float, path: PackedVector3Array) -> float:
	var m = MachineApi.Create(s, spec.MachineRail)
	m.spawn(Vector2.ZERO)
	m.v.z = 15. if gas >= 0. else -1.
	m.gear = 2 if gas >= 0. else 1
	for wheel in m.wheels:
		wheel.speed = m.v.z / wheel.radius
	var first := path.is_empty()
	var ordinary := true
	var error := 0.
	for tick in 156:
		m.step(DT, maxf(0., gas), maxf(0., -gas), 0., 0., 0., false)
		var cut := 0.
		for wheel in m.wheels:
			if not wheel.front and wheel.contact:
				cut = maxf(cut, -s.offset(wheel.hit.x, wheel.hit.z))
		error = maxf(error, absf(m.physics.RutDepth - cut))
		var rear: Tire = m.wheels.back()
		ordinary = ordinary and not m.digging and not m.bogged and m.disabled <= 0.
		if first and rear.contact and tick > 14 and tick < 135:
			path.append(rear.hit)
		s.settle(DT)
	expect(error < .00001 and m.rut_gauge > .01, "live depth follows the rear contact")
	expect(path.size() > 70 and ordinary, "ordinary driving leaves a line")
	# The walls of a rut several laps deep keep crumbling for up to 11 seconds.
	for tick in 1500:
		if s.in_flight.is_empty() and s.pending_slopes == 0 and s.slides.is_empty():
			break
		s.settle(DT)
	var depth := 0.
	for point in path:
		depth -= s.offset(point.x, point.z)
	expect(s.pending_slopes == 0 and s.in_flight.is_empty() and s.slides.is_empty(), "driving debris settles")
	expect(absf(volume(s)) < .00001, "driving conserves sand at throttle %.2f" % gas)
	return depth / maxi(1, path.size())


# Give the same slow, unpowered tread a level floor at different depths.
# Inspect the fresh cut before material can fall in from outside the fixture.
func deep_tracks(s: Pad):
	var cuts: Array[float] = []
	for depth: float in [.5, 2., 5., 10.]:
		s.reseed(0)
		for z in range(-10, 11):
			for x in range(-10, 11):
				s.add(Vector2i(x, z), -depth, 0., false)
		var initial := volume(s)
		var last := Vector3.ZERO
		for tick in 24:
			var pos := last + Vector3.BACK * .10 * DT
			s.imprint(pos, last, .23, 1., 0., DT, 0., .34, .1 / .34, Vector2.DOWN)
			last = pos
		cuts.append(-s.pixel(0, 0) - depth)
		expect(absf(volume(s) - initial) < .000001, "deep rolling cut moves the same volume into banks")
	print("  Slow rolling cut at 0.5, 2, 5 and 10 m (m) ", cuts)
	expect(cuts.min() > .001 and cuts.back() > cuts.front() * .5, "fresh floors keep yielding at depth")
	s.reseed(0)
	s.imprint(Vector3.ZERO, Vector3.ZERO, .23, 1., 0., DT)
	s.imprint(Vector3.RIGHT * 3., Vector3.ZERO, .23, 1., 12., DT)
	s.imprint(Vector3.BACK * .08, Vector3.ZERO, .23, 0., 12., DT)
	expect(s.touched == 0 and not s.tiles, "idle, teleports and unloaded wheels leave no cut")


# Return excavated and lifted litres per metre, mean depth and bank height.
# Average 165 cross sections through the interior, excluding both endpoints.
func sweep(s: Pad, speed: float, shear: float, slip: float, drive: float, passes := 1) -> Vector4:
	s.reseed(0)
	var radius := .34
	var along := sqrt(speed * speed - slip * slip)
	var omega := (along + shear) / radius
	var heading := Vector2(-slip, along) / speed
	var caught := smoothstep(.09, .65, absf(slip) / speed)
	var lifted := .0
	var ticks := ceili(9. / (speed * DT))
	var shallowest := INF
	for lap in passes:
		var last := Vector3.ZERO
		for tick in ticks:
			var pos := last + Vector3.BACK * speed * DT
			var prior = s.tossed
			s.imprint(
				pos, last, .23, 1., absf(shear) + absf(slip) * 1.27, DT, omega * tick * DT,
				radius, omega, heading, shear, slip, .90, .0, caught, .062 + .055 * caught, drive
			)
			lifted += s.tossed - prior
			s.settle(DT)
			last = pos
		expect(absf(volume(s)) < .000001, "the cut includes the airborne share")
		# Check continuity before the roost falls back into the groove.
		for z in range(40, 205):
			shallowest = minf(shallowest, -s.pixel(0, z))
		for tick in 540:
			s.settle(DT)
			if s.in_flight.is_empty() and s.pending_slopes == 0:
				break
		expect(s.in_flight.is_empty() and s.pending_slopes == 0, "the line comes to rest")
		expect(absf(volume(s)) < .000001, "deposition conserves the swept volume")
	var depth := .0
	var bank := .0
	var seam := INF
	for z in range(40, 205):
		var floor_y := .0
		var shoulder := .0
		for x in range(-24, 25):
			var h = s.pixel(x, z)
			floor_y = minf(floor_y, h)
			shoulder = maxf(shoulder, h)
		if absi(z - spec.SandTile) <= 12:
			seam = minf(seam, -floor_y)
		depth -= floor_y
		bank += shoulder
	expect(shallowest > .015, "the swept contact has no gaps along its length")
	expect(seam > .015, "the settled groove crosses the five-metre patch seam")
	var scale := 1000. / (ticks * speed * DT)
	var result := Vector4(s.shifted * scale, lifted * AREA * scale, depth / 165., bank / 165.)
	print("  Speed %.0f shear %.1f side %.0f passes %d " % [speed, shear, slip, passes], result)
	return result


func burnout(s: Pad):
	s.reseed(0)
	var first := .0
	for tick in 960:
		s.imprint(
			Vector3.ZERO, Vector3.ZERO, .20, 1., 33., DT, .0, .33, 100.,
			Vector2.DOWN, 33., .0, .9, .0, .0, .12, 1.
		)
		s.settle(DT)
		if tick == 239:
			first = -s.pixel(0, 0)
	var cut = -s.pixel(0, 0)
	expect(cut > first + .15 and s.shifted > .275, "continued spin deepens the pit under load")
	expect(absf(volume(s)) < .000001 and s.tossed > .0, "burnout accounts for every packet")
	for tick in 720:
		s.settle(DT)
	var floor_y = -s.pixel(0, 0)
	expect(floor_y > .4 and floor_y < cut, "dry lips refill part of the excavation")
	expect(absf(volume(s)) < .000001 and s.in_flight.is_empty(), "burnout volume returns to bed")
	var patch := Vector2i.ZERO
	s.resident_limit = s.tiles.size()
	for index in s.resident_limit:
		s.get_tile(Vector2i(20 + index, 20))
	expect(s.archived.has(patch), "distant riding archives the original pit")
	expect(is_equal_approx(-s.pixel(0, 0), floor_y), "reopening the cold pit preserves its depth")
