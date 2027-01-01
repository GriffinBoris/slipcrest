extends SceneTree

# The sand around the ship in the dunes: the same for everyone at every time, slow
# enough to lift what stands on it, and never without a way through the ship.
var failures := 0
var checks := 0
var lab = preload("res://tests/DriftFixture.cs").new()

# Ways in metres to her left and toward her bow, with the pace and a ride whose sand lies so.
const LEFT := 1
const RIGHT := 4
const BETWEEN := 10
const LINES := [
	["up her left lee, over the gap and off the bow", LEFT, 14., [[13,-75],[12,-50],[10.8,-30],[9.8,-20],[8.3,-12],[6.3,-3.5],[5,3.5],[4.5,12],[4,24],[4.1,34],[4.5,44],[6,60],[9,95]]],
	["up her right lee, over the gap and off the bow", RIGHT, 14., [[-12.5,-75],[-11.6,-50],[-10.4,-30],[-9.4,-19],[-7.6,-11],[-5.2,-3.5],[-3.4,4],[-.6,14],[2.2,24],[3.7,34],[4.5,44],[6,60],[9,95]]],
	["over her right shoulder onto the foredeck", LEFT, 12., [[-50,-14],[-36,-5],[-22,3],[-11,8.5],[-3,14],[1.8,22],[3.4,31],[4.4,42],[6,60],[9,95]]],
	["between the halves", RIGHT, 12., [[-50,2],[-30,1],[0,0],[30,-1],[50,-1]]],
	["into the hold and out on her right", LEFT, 7., [[-34,-6],[-20,1],[-9,1.5],[-2,-3],[.2,-10],[0,-17],[-3,-21],[-9,-24],[-18,-28],[-32,-36]]],
	["into the hold and out on her left", RIGHT, 7., [[34,-6],[20,1],[9,1.5],[3,-3],[.6,-10],[.5,-17],[3,-21],[9,-23],[18,-27],[32,-36]]],
	["across the hold", BETWEEN, 10., [[-34,-27],[-18,-24],[-7,-22],[.5,-21.7],[8,-21.5],[18,-23],[34,-27]]],
	["between the halves and up onto the foredeck", BETWEEN, 9., [[-50,-3],[-34,-3],[-20,-2.2],[-9,-2.2],[-3.5,-2.2],[.2,0],[1.2,4.5],[2,12],[3,24],[4.3,40],[6,60],[9,95]]],
]


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	run.call_deferred()


func at(x: float, z: float) -> Vector2:
	return lab.At(Vector2(x, z))


# A curve through the corners of a line.
func bent(corners: Array) -> PackedVector2Array:
	var points := corners.map(func(p): return at(p[0], p[1]))
	var line := PackedVector2Array()
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var before: Vector2 = points[i - 1] if i > 0 else 2 * a - b
		var after: Vector2 = points[i + 2] if i + 2 < points.size() else 2 * b - a
		var steps := maxi(1, int(a.distance_to(b) / 2.5))
		for k in steps: line.append(a.cubic_interpolate(b, before, after, float(k) / steps))
	line.append(points[-1])
	return line


func run():
	# A late rider asks for one moment only and gets what the others have seen grow.
	var same := true
	var whole := true
	var moved := 0
	for ride in 12:
		var times := range(0, 7200, 40)
		var seen := times.map(func(t): return lab.Lie(t, ride))
		times.reverse()
		var late := times.map(func(t): return lab.Lie(t, ride))
		late.reverse()
		same = same and seen == late
		for lie: Vector3 in seen: whole = whole and absf(lie.x + lie.y + lie.z - 1.) < 1e-4 and lie[lie.min_axis_index()] >= 0.
		if seen.any(func(lie): return lie.distance_to(seen[0]) > .5): moved += 1
	expect(same, "the sand follows from the clock and the ride alone")
	expect(whole, "and is always a mixture of its three ways")
	expect(moved > 8, "it moves within two hours of nearly every ride")
	expect(lab.Headroom() > 2.4, "it never comes near a deck from below")
	for ride in [4, 27, 13]:
		var storm: Vector2 = lab.Next(60., ride)
		var pace: Vector2 = lab.Pace(storm, ride)
		print("  ride ", ride, " storm ", storm, " metres a second and in all ", pace)
		expect(pace.x < .12 and pace.y > 2., "a storm shifts metres of it, slowly")
		for model in [0, 2, 4] if ride == 27 else [4]:
			for place in [[10., -14.], [-10., -14.], [0., 0.], [0., -3.5], [4.8, -22.], [0., -20.], [11., 6.]]:
				var r: Dictionary = lab.Stand(model, at(place[0], place[1]), 0., ride, storm, true)
				expect(r.crashes == 0 and r.jolt < 1.5 and r.upright > .8, "machine %d stands through it at %s: %s" % [model, place, r])
				expect(r.strayed < .9, "machine %d is neither buried nor left hanging at %s: %s" % [model, place, r])
	var rider = preload("res://tests/IslandFixture.cs").new()
	for line in LINES:
		for model in [0, 3, 4]:
			var r: Dictionary = rider.Drive(bent(line[3]), model, line[2], 40., false, line[1], 0., 0., 120)
			expect(r.done and r.crashes == 0, "machine %d goes %s: %s" % [model, line[0], r])
	print("Drifts: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
