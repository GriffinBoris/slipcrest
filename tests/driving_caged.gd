extends "res://tests/driving.gd"
# The same rides in the machines with a cage, and how they turn in the air beside the others.


func _init():
	kinds = [2, 4, 5]


func run():
	heavy()
	for k in kinds:
		kind = k
		for way in [-1., 1.]: crest(way)
	await super()


# It leaves a crest in the middle of a turn, and the stick stays over for the whole of a long
# jump. That leans it a little further and does not lay it on its side.
func crest(way: float):
	var bed = sand(.4)
	var m = rolling(bed, 29.)
	m.basis = Basis(Vector3.BACK, deg_to_rad(23. * way)) * m.basis
	m.v.y = 12.
	var over := 0.
	var down := 0
	for i in 720:
		if i > 12 and m.grounded: down += 1
		if down > 240: break
		if down == 0: over = absf(bank(m))
		ride(bed, m, .5, 0., way * float(down == 0))
	expect(over < 58. and m.crash_count == 0 and down > 240 and m.basis.y.y > .75,
		"off a crest in a turn with the stick held it comes down leaning by %.0f degrees and rides on, %.2f" % [over, m.basis.y.y])


# The heavier a machine, the later it starts to turn in the air and the slower it gets, over,
# round, to a side and to the side that the bars point to. The ATV is the slowest that one sits
# on, and the bike the quickest.
func heavy():
	for axis in 4:
		var rates := []
		for k in [0, 1, 4, 2, 5]:
			kind = k
			var bed = sand(.4)
			var m = tossed(bed, 0.)
			var seen := []
			for i in 204:
				ride(bed, m, 0., 0., float(axis in [1, 3]), float(axis == 0), false, float(axis == 2))
				if i in [47, 203]: seen.append(absf(rad_to_deg((m.spin * m.basis)[mini(axis, 2)])))
			rates.append(seen)
		for i in range(2, 5):
			kind = [4, 2, 5][i - 2]
			for when in 2:
				expect(rates[i][when] < rates[i - 1][when] and rates[i][when] < .85 * rates[0][when],
					"%s %s it turns by %.0f degrees a second, the next quicker one by %.0f, the bike by %.0f" % [["over", "round", "to a side", "to the side of the bars"][axis],
						["after 0.4 s", "after 1.7 s"][when], rates[i][when], rates[i - 1][when], rates[0][when]])
