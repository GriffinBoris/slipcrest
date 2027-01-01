extends SceneTree

# The sandbars of the north bay and the two toward Lantern Key, met by a light, a small and the heaviest machine:
# flat out from bar to bar, too slow for the water, and back to the shore by the shallows.
var failures := 0
var checks := 0
var rider = preload("res://tests/IslandFixture.cs").new()

# The middle of each bar, as in BARS and FAR_BARS of tools/island/places.py, with the run to the first and from the last.
const WEST := [[-796,-1420],[-735,-1429],[-668,-1440],[-606,-1450],[-500,-1467],[-382,-1460],[-250,-1471]]
const EAST := [[520,-1516],[450,-1514],[390,-1511],[326,-1508],[264,-1505],[156,-1500],[38,-1485],[-94,-1489]]
const KEY := [[2010,-1963],[2060,-2014],[2137,-2093],[2232,-2191],[2340,-2301],[2430,-2393],[2508,-2470],[2570,-2532]]
# From the third bar of each row, slowly, behind the other two.
const OUT := [
	[[-382,-1460],[-378,-1438],[-420,-1419],[-500,-1409],[-560,-1414],[-612,-1422],[-650,-1426],[-676,-1434],[-730,-1431]],
	[[38,-1485],[44,-1464],[84,-1450],[156,-1458],[212,-1466],[264,-1478],[312,-1494],[336,-1508],[390,-1511]],
]
# Seconds on the clock of a ride when the sea stands highest and lowest. It begins at the mean.
const HIGH := 180.
const LOW := 540.


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	run.call_deferred()


# Rounded at the corners, with a point every three metres.
func line(corners: Array) -> PackedVector2Array:
	var curve := Curve2D.new()
	for i in corners.size():
		var at := Vector2(corners[i][0], corners[i][1])
		var along := Vector2(corners[mini(i + 1, corners.size() - 1)][0], corners[mini(i + 1, corners.size() - 1)][1]) - Vector2(corners[maxi(i - 1, 0)][0], corners[maxi(i - 1, 0)][1])
		var reach := along.normalized() * minf(12., along.length() / 6.)
		curve.add_point(at, -reach, reach)
	curve.bake_interval = 3.
	return curve.get_baked_points()


func turned(way: Array) -> Array:
	var other := way.duplicate()
	other.reverse()
	return other


func run():
	var there: PackedVector2Array = line(WEST + turned(EAST))
	var back: PackedVector2Array = line(EAST + turned(WEST))
	var across := 0
	var ashore := 0
	for model in [0, 3, 5]:
		# The four bars of a row have to work on any wave, the channel after them and the strait only as a rule.
		for entry in [[there, WEST, 0.], [back, EAST, 4.]]:
			var r: Dictionary = rider.Drive(entry[0], model, 60., 75., false, 7, entry[2], 0., 120)
			expect(r.goal > line(entry[1]).size() - 12, "machine %d skims from the shore to the channel at %d s: %s" % [model, entry[2], r])
			across += int(r.done and r.crashes == 0)
		for row in [WEST, EAST]:
			var r: Dictionary = rider.Drive(line(row), model, 60., 40., false, 7, LOW, 0., 120)
			expect(r.done and r.crashes == 0, "machine %d skims to the channel at low water: %s" % [model, r])
		for way in [KEY, turned(KEY)]:
			var r: Dictionary = rider.Drive(line(way), model, 60., 60., false, 7, 0., 0., 120)
			ashore += int(r.done and r.crashes == 0)
		var out: Dictionary = rider.Drive(line(OUT[int(model == 3)]), model, 8., 100., false, 7, HIGH, 0., 120)
		expect(out.done and out.crashes == 0, "machine %d gets back to the shore slowly at high water: %s" % [model, out])
		var slow: Dictionary = rider.Drive(line(WEST.slice(4)), model, 7., 30., false, 7, 0., 0., 120)
		expect(not slow.done or slow.wet > 2.5, "machine %d does not roll over the third gap: %s" % [model, slow])
	expect(across >= 4, "most machines skim the channel flat out, %d of 6" % across)
	expect(ashore >= 3, "half of them or more reach Lantern Key and come back, %d of 6" % ashore)
	print("Bars: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
