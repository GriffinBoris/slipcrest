extends SceneTree

const Sand = preload("res://src/sand.gd")
const DT := 1. / 120.
const CELL := Sand.PITCH
const AREA := CELL * CELL
var checks := 0
var failures := 0


# A level bed makes the comparison independent of engine tuning. Every pass
# has the same load, tire and material. The actual track and all airborne
# material use the production solver at the normal simulation rate.
class Pad:
	extends Sand

	func base(_x: float, _z: float) -> float:
		return .0

	func sheet(_x: float, _z: float) -> Vector2:
		return Vector2(.0, .90)

	func profile(_x: float, _z: float, _fresh_value: float) -> Vector2:
		return Vector2(.18, .54)


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func volume(s: Sand) -> float:
	var net := s.tossed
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
	burnout(s)
	print("Dynamic sand: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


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
			var prior := s.tossed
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
			if s.in_flight.is_empty() and s.avalanches.is_empty():
				break
		expect(s.in_flight.is_empty() and s.avalanches.is_empty(), "the line comes to rest")
		expect(absf(volume(s)) < .000001, "deposition conserves the swept volume")
	var depth := .0
	var bank := .0
	var seam := INF
	for z in range(40, 205):
		var floor_y := .0
		var shoulder := .0
		for x in range(-24, 25):
			var h := s.pixel(x, z)
			floor_y = minf(floor_y, h)
			shoulder = maxf(shoulder, h)
		if absi(z - Sand.TILE) <= 12:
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
	var cut := -s.pixel(0, 0)
	expect(cut > first + .15 and s.shifted > .275, "continued spin deepens the pit under load")
	expect(absf(volume(s)) < .000001 and s.tossed > .0, "burnout accounts for every packet")
	for tick in 720:
		s.settle(DT)
	var floor_y := -s.pixel(0, 0)
	expect(floor_y > .4 and floor_y < cut, "dry lips refill part of the excavation")
	expect(absf(volume(s)) < .000001 and s.in_flight.is_empty(), "burnout volume returns to bed")
	var patch := Vector2i.ZERO
	s.resident_limit = s.tiles.size()
	for index in s.resident_limit:
		s.get_tile(Vector2i(20 + index, 20))
	expect(s.archived.has(patch), "distant riding archives the original pit")
	expect(is_equal_approx(-s.pixel(0, 0), floor_y), "reopening the cold pit preserves its depth")
