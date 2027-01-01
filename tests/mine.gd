extends SceneTree

# The mine above the geysers: every way over its roofs, through its sheds, down its
# chute and across its trestle, ridden by a light, a small and the heaviest machine.
var failures := 0
var checks := 0

# Where tools/landmarks/mine.py has its middle, and ways in metres toward the hill and
# south along the spur, with the pace.
const MIDDLE := Vector2(-924, 1193)
const TURN := -.25
const LINES := [
	["over all three roofs", 16., [[17,-156],[21,-142],[22,-124],[20.5,-106],[20,-90],[20,-60],[20,-20],[20,20],[20,60],[19,88],[12,103]]],
	["over all three roofs, beside the planks", 14., [[17,-156],[21,-142],[22,-124],[20.5,-106],[20,-90],[19,-60],[17.3,-50],[17.3,-10],[17.3,26],[18,60],[17,88],[10,103]]],
	["on to the first roof, along its eave and back over the ridge", 5., [[29,-60],[26,-55],[19,-51],[16,-47],[15.8,-42],[17,-37.5],[21,-36],[26,-37],[30,-40]]],
	["down the street", 12., [[17,-156],[15,-146],[10,-128],[8,-110],[9,-92],[9.4,-74],[9.4,-50],[10,-20],[10,18],[9,31],[7,45],[7,60],[9,75],[11,90],[8,103],[0,110],[-21,124],[-47,122],[-102,90],[-145,75]]],
	["up the street", 10., [[-145,75],[-102,90],[-47,122],[-21,124],[0,110],[8,103],[11,90],[9,75],[7,60],[7,45],[9,31],[10,18],[10,-20],[9.4,-50],[9.4,-74],[9,-92],[8,-110],[10,-128],[15,-146],[17,-156]]],
	["through the long shed and down the chute", 8., [[8,-100],[9,-80],[7,-69],[2.5,-60],[1,-52],[1,-26],[1,-12],[1.5,2],[.8,7.5],[-3,11],[-44,10],[-70,11],[-98,8],[-118,0],[-142,-6]]],
	["off the barn and over two more roofs", 12., [[38,-118],[54,-98],[64,-72],[65,-54],[58,-44],[50,-43],[0,-43],[-50,-43],[-74,-43]]],
	["under the headframe and over the trestle", 7., [[1,-14],[.5,7],[-1.5,20],[-2,24],[-4,33],[-7,45],[-9.2,57],[-9.4,69],[-7.2,80],[-2.4,90.5],[4,99.5],[8,106]]],
	["through the sheds below the roofs", 7., [[10,-50],[11,-38],[12.5,-32.5],[18,-27],[18.2,-22],[18.2,-6],[18,2],[18,20],[16.5,25],[10.5,30],[7,42]]],
]

# Ways that end on a roof, and how high its tin lies there above the yard.
const YARD := 163.4
const STOPS := [
	["on the ridge of the first roof", 10.35, [[20,-90],[20,-60],[20,-40]]],
	["at the eave of the first roof", 9.9, [[29,-60],[26,-55],[19,-51],[16,-47],[15.6,-40]]],
	["on the barn", 16.2, [[65,-54],[58,-44],[50,-43],[43,-43]]],
	["on the long shed", 6.55, [[9,-80],[9.4,-60],[8,-47],[2,-43]]],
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
		for model in [0, 3, 5]:
			var r: Dictionary = rider.Drive(line(entry[2]), model, entry[1], 90., false, 0, 0., 0., 120)
			expect(r.done and r.crashes == 0, "machine %d goes %s: %s" % [model, entry[0], r])
			expect(r.sunk < .1 and r.jolt < 8., "machine %d is carried without a blow %s: %s" % [model, entry[0], r])
	for entry in STOPS:
		for model in 6:
			var r: Dictionary = rider.Drive(line(entry[2]), model, 4., 60., false, 0, 0., 0., 120)
			var above: float = r.at.y - YARD - entry[1]
			expect(r.done and above > .2 and above < 1.4, "machine %d comes to rest %s, %.2f m above it: %s" % [model, entry[0], above, r])
	print("Mine: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
