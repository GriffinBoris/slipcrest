extends SceneTree

# The plane in the north woods: up its lane over the logs, through the hull, around it
# and off the wing, ridden by a light, a small and the heaviest machine.
var failures := 0
var checks := 0

# Where tools/landmarks/plane.py has its middle, and ways in metres toward its left and ahead.
const MIDDLE := Vector2(-1013, -1109)
const TURN := -2.094
const LANE := [[-4,-124],[-4.2,-100],[-4,-60],[-4,-42]]
const BEHIND := [[10,31],[15,31],[18.5,25],[18,15],[14,6],[10.5,-4],[8.8,-17],[8,-30]]
const DOWN := [[6.7,-46],[6.7,-58],[7,-70],[7.3,-82],[7.2,-90],[5.5,-99],[1,-107],[-2.5,-117],[-4,-126]]
const LINES := [
	["up the lane over the logs", [8., 16.], LANE],
	["through the hull and back to the wing", [5., 11.], LANE + [[-2.8,-28],[-.8,-17],[0,-9],[0,0],[0,9],[.8,15],[4,25]] + BEHIND],
	["around the hull", [10.], LANE + [[-2,-32],[4,-21],[9.4,-10],[11,0]]],
	["off the wing and down the lane", [5., 11., 17.], [[4,25]] + BEHIND + DOWN],
]


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	run.call_deferred()


# Straight from corner to corner, with a point every few metres.
func line(corners: Array) -> PackedVector2Array:
	var points := corners.map(func(p): return MIDDLE + Vector2(p[0], p[1]).rotated(-TURN))
	var way := PackedVector2Array()
	for i in points.size() - 1:
		var steps := maxi(1, roundi(points[i].distance_to(points[i + 1]) / 4.))
		for k in steps: way.append(points[i].lerp(points[i + 1], float(k) / steps))
	way.append(points[-1])
	return way


func run():
	var rider = preload("res://tests/IslandFixture.cs").new()
	for entry in LINES:
		for pace in entry[1]:
			for model in [0, 3, 5]:
				var r: Dictionary = rider.Drive(line(entry[2]), model, pace, 90., false, 0, 0., 0., 120)
				expect(r.done and r.crashes == 0, "machine %d goes %s at %d m/s: %s" % [model, entry[0], pace, r])
				expect(r.sunk < .1 and r.jolt < 8., "machine %d is carried without a blow %s at %d m/s: %s" % [model, entry[0], pace, r])
	print("Plane: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
