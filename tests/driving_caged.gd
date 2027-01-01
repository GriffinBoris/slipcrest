extends "res://tests/driving.gd"
# The same rides in the machines with a cage, and how they turn in the air beside the others.


func _init():
	kinds = [2, 4, 5]


func run():
	heavy()
	await super()


# The heavier a machine, the later it starts to turn in the air and the slower it gets, over,
# round and to a side. The ATV is the slowest that one sits on, and the bike the quickest.
func heavy():
	for axis in 3:
		var rates := []
		for k in [0, 1, 4, 2, 5]:
			kind = k
			var bed = sand(.4)
			var m = tossed(bed, 0.)
			var seen := []
			for i in 204:
				ride(bed, m, 0., 0., float(axis == 1), float(axis == 0), false, float(axis == 2))
				if i in [47, 203]: seen.append(absf(rad_to_deg((m.spin * m.basis)[axis])))
			rates.append(seen)
		for i in range(2, 5):
			kind = [4, 2, 5][i - 2]
			for when in 2:
				expect(rates[i][when] < rates[i - 1][when] and rates[i][when] < .85 * rates[0][when],
					"%s %s it turns by %.0f degrees a second, the next quicker one by %.0f, the bike by %.0f" % [["over", "round", "to a side"][axis],
						["after 0.4 s", "after 1.7 s"][when], rates[i][when], rates[i - 1][when], rates[0][when]])
