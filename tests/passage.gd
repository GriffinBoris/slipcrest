extends SceneTree

# Tunnels, and what a machine runs into at the landmarks.
var failures := 0
var checks := 0


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	run.call_deferred()


func run():
	var lab = preload("res://tests/PassageFixture.cs").new()
	var r: Dictionary = lab.Floors()
	print("  floors ", r)
	expect(r.inside > 20000 and r.step < .02, "the floor has no steps, also where bores bend and meet")
	expect(r.mouth < .02, "both mouths are level with the hill")
	r = lab.Choice()
	print("  choice ", r)
	expect(r.points > 10000 and r.wrong == 0, "height alone tells the hill from the bore")
	expect(r.differ == 0, "two copies agree on every point")
	expect(r.bridge, "a deck carries what is on it and lets others pass beneath")
	expect(r.beside, "beside every bore the hill is the ground")
	r = lab.Walls()
	print("  walls ", r)
	expect(r.hits > 5000 and r.bad == 0, "every contact has a unit normal and a place on the machine")
	expect(r.stuck == 0, "walls and roof push a machine back into the bore")
	expect(r.bytes < 1000, "contact allocates nothing")
	r = lab.Ways()
	print("  ways ", r)
	expect(r.least > 1.4, "the way into a side bore is clear")
	expect(r.wall > .5 and r.wall < 5. and r.roof > 1. and r.roof < 4.2, "a camera stops before wall and roof")
	expect(r.along == 1. and r.above == 1., "a camera moves freely along the bore and above ground")
	expect(r.deck == 1., "and over a deck, which has no walls")
	r = lab.Solids()
	print("  solids ", r)
	expect(r.hits > 2000 and r.bad == 0 and r.missed == 0, "solids find what a dense search finds")
	expect(r.worst < .012, "to the depth it finds")
	expect(r.bytes < 1000, "and allocate nothing")
	expect(lab.Torn == 0, "every level of every model has its vertices")
	if lab.Island():
		for name in lab.Tunnels:
			r = lab.Site(name)
			print("  ", name, " ", r)
			expect(r.cover > .8, "%s: rock covers every roof" % name)
			expect(r.grade < .42, "%s: a machine can climb the floor" % name)
			expect(r.tilt < .6, "%s: and no floor banks to one side" % name)
			expect(r.drawn < .02 and r.points > 500, "%s: wheels meet the floor that is drawn" % name)
			expect(r.sill < .02, "%s: the floor meets the hill at its mouths" % name)
			expect(lab.Thrown(name) == 0, "%s: the camera of a replay stays inside" % name)
		expect(lab.Floating == 0, "nothing stands where the ground is cut away")
		var off: PackedVector2Array = lab.Openings(root)
		print("  openings ", off)
		expect(off.size() > 1 and Array(off).all(func(gap): return gap.length() < .01), "the walls of every landmark know its own openings")
		for name in lab.Models:
			r = lab.Watch(root, name)
			print("  ", name, " ", r)
			expect(r.views < 9 or r.hidden + r.lost <= .005 * r.views, "%s: no wall hides the rider from the camera" % name)
			expect(r.passed <= .02 * r.ticks and r.leap < .5, "%s: and it does not leap when one comes between" % name)
			r = lab.Standing(name)
			print("  ", name, " ", r)
			# The slab below a deck lies deeper than its planks, or heavy machines would rest on it.
			expect(r.lost == 0 and r.far < .5, "%s: solids lie where the model is" % name)
	else:
		print("  no island survey here: the landmarks were not checked on their ground")
	print("Passage: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
