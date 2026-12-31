extends "res://tests/driving.gd"
# Whatever the player does with the controls, a little more of it may only change the
# forces a little. A state, a timer or a rule for two buttons at once shows up here.
enum { GAS, BRAKE, LEVER, STICK, LEAN }
const NAMES := ["gas", "brake", "lever", "stick", "lean"]


func run():
	for k in 6:
		if not MachineApi.renewed(k): continue
		kind = k
		smooth()
		await process_frame
	finish("Forces")


# What a machine does with these controls held: the push ahead and to the side in g,
# and how fast it turns.
func answer(bed, speed: float, c: Array) -> Vector3:
	var m = rolling(bed, speed)
	var before := Vector3.ZERO
	for i in 48:
		var on := float(i >= 12)
		ride(bed, m, on * c[GAS], on * c[BRAKE], on * c[STICK], on * c[LEAN])
		# Part of the lever's travel. The next tick lets go of a little.
		if i >= 11: m.drift = c[LEVER] + 9. * DT if c[LEVER] > 0. else 0.
		if i == 29: before = m.v
	var push: Vector3 = (m.v - before) / (18. * DT * 9.81)
	return Vector3(push.z, push.x, m.spin.y)


# Every control goes through its travel in steps, alone and with every other one
# held. Then the steepest step is cut into eight. Where the forces jump, one of the
# pieces keeps the size of the whole. The bike does it at three speeds in small steps,
# the others share the speeds out.
func smooth():
	var bed = sand(.4)
	var steps := 40 if kind == 0 else 20
	for n in 3:
		var speed: float = [3., 10., 25.][n]
		for a in NAMES.size():
			var low := -1. if a >= STICK else 0.
			for b in range(-1, NAMES.size()):
				if a == b or kind > 0 and (a + b + n + kind) % 3 > 0: continue
				var c := [0., 0., 0., 0., 0.]
				if b >= 0: c[b] = 1.
				var values := []
				var steep := 0
				for i in steps + 1:
					c[a] = lerpf(low, 1., i / float(steps))
					values.append(answer(bed, speed, c))
					if i > 1 and values[i].distance_to(values[i - 1]) > values[steep + 1].distance_to(values[steep]):
						steep = i - 1
				var step: float = values[steep + 1].distance_to(values[steep])
				var last: Vector3 = values[steep]
				var piece := 0.
				for i in 8:
					c[a] = lerpf(low, 1., (steep + (i + 1) / 8.) / steps)
					var next := answer(bed, speed, c)
					piece = maxf(piece, next.distance_to(last))
					last = next
				var name := "%s%s at %.0f m/s" % [NAMES[a], "" if b < 0 else " with " + NAMES[b], speed]
				expect(piece < maxf(.03, .5 * step), "%s: a jump of %.2f" % [name, piece])
				var lowest: Vector3 = values.reduce(func(x, y): return x.min(y))
				var highest: Vector3 = values.reduce(func(x, y): return x.max(y))
				expect(step < maxf(4. / steps, (.25 if steps == 40 else .4) * lowest.distance_to(highest)), "%s: a step of %.2f" % [name, step])
