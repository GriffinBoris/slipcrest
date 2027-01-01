extends SceneTree

# Machines on the ground of the landmarks: through every tunnel in both
# directions, and into the rooms beside it. Name a landmark to ride only there.
const DT := 1. / 120.
var failures := 0
var checks := 0


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	var lab = preload("res://tests/PassageFixture.cs").new()
	var island = preload("res://tests/IslandFixture.cs").new()
	var only := OS.get_cmdline_user_args()
	for name in lab.Tunnels:
		if not only.is_empty() and not only.has(name):
			continue
		var bores: Array = lab.Bores(name)
		for bore in bores.size():
			var room: bool = bores[bore].begins_with("room")
			for model in [0, 3, 5]:
				for back in [false] if room else [false, true]:
					var r: Dictionary = island.Ride(lab.Way(name, bore, 0., back), model, 9., 90., lab.Deep(name, bore, back))
					print("  ", name, " ", bores[bore], " ", model, " ", back, " ", r)
					expect(r.done and r.crashes == 0, "%s %s: model %d gets through, back %s" % [name, bores[bore], model, back])
					expect(r.under > .5 * r.seconds - 6. and r.sunk < .3, "%s %s: model %d stays on the floor, back %s" % [name, bores[bore], model, back])
	# From the shelf above the bank every car gets into the battery, slowly and fast.
	if only.is_empty() or only.has("battery"):
		for model in [4, 5]:
			for pace in [12., 15.]:
				var r: Dictionary = island.Ride(lab.Way("battery", 0, 0., false).slice(0, 24), model, pace, 20., false)
				print("  battery mouth ", model, " at ", pace, " ", r)
				expect(r.done and r.crashes == 0 and r.under > .5, "battery: model %d finds the mouth at %.0f m/s" % [model, pace])
	if only.is_empty() or only.has("saltworks"): hang(lab)
	print("Landmark rides: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


# What hangs over the edge of the jetty with its nose in under the planks falls down. Planks
# are thin, so nothing throws it up that is not in them.
func hang(lab):
	var way: PackedVector2Array = lab.Way("saltworks", 0, 0., false)
	var along := (way[7] - way[5]).normalized()
	var out := Vector2(along.y, -along.x)
	var sand = load("res://src/simulation/terrain/Sand.cs").new()
	sand.settle(DT)
	var at: Vector2 = way[6]
	var deck: float = sand.height(at.x, at.y)
	while sand.height(at.x, at.y) > deck - .3: at += .02 * out
	expect(deck - sand.height(at.x, at.y) > 1.5, "the jetty stands high enough for that")
	for model in 6:
		var fast := 0.
		for tip in [50., 65.]:
			for past in [.1, .3]:
				for over in [.1, .3]:
					var m = load("res://src/simulation/vehicles/Machine.cs").Create(sand, model)
					m.spawn(at + past * out, atan2(-out.x, -out.y))
					m.parked = false
					m.basis = Basis(Vector3.UP, atan2(-out.x, -out.y)) * Basis(Vector3.RIGHT, deg_to_rad(tip))
					m.p = Vector3(at.x + past * out.x, deck + over, at.y + past * out.y)
					for i in 60:
						m.step(DT, 0., 0., 0., 0., 0., false)
						fast = maxf(fast, m.v.y)
		expect(fast < 9., "model %d falls off the jetty and does not fly up, %.1f m/s" % [model, fast])
