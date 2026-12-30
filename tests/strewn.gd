extends SceneTree

# Loose rock, wood, weed and salt: where the rules put them, and what is solid.
var failures := 0
var checks := 0


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	var lab = preload("res://tests/StrewnFixture.cs").new()
	var r: Dictionary = lab.Lie()
	print("  lie ", r)
	expect(r.missing == 0 and r.kinds == r.shapes, "every rule finds its shapes and every shape has a place")
	expect(r.pieces > 500 and r.pieces < 8000, "the land is neither bare nor littered")
	expect(r.same, "two replicas lay out the same pieces")
	expect(r.part > 50 and r.lost == 0, "a part of the map holds the same pieces as the whole")
	expect(r.hollow == 0, "nothing floats above the ground")
	expect(r.taken == 0 and r.tracks == 0, "landmarks and tracks stay clear")
	expect(r.middle == 0, "the middle of a canyon stays clear")
	expect(r.foreign == 0, "lava lies on lava")
	expect(r.weeds > 40 and r.line < .15, "weed lies along the line of the tide")
	r = lab.Follow()
	print("  follow ", r)
	expect(r.before == 0 and r.few == 7, "a frame hangs no more than its budget")
	expect(r.missing == 0 and r.near > 50 and r.both > r.near, "every camera has its surroundings")
	expect(r.left == 0, "what everybody has left is dropped")
	r = lab.Fill()
	print("  fill ", r)
	for name in r:
		expect(r[name].x > -.6 and r[name].y < .2, "%s is as solid as it looks" % name)
	print("Strewn: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
