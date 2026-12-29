extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
const Game = preload("res://src/main.tscn")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const DT := 1. / 120.
const SAVE := "res://build/test-workshop.cfg"
var checks := 0
var errors := 0


func _initialize():
	check.call_deferred()


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		errors += 1
		printerr("FAIL ", label)


func check():
	var managed = preload("res://tests/ManagedMetrics.cs").new()
	var children = root.get_child_count()
	test_garage()
	await process_frame
	for id in [0, 1, 3]:
		test_handoff(id)
		await process_frame
	test_split()
	# Six complete games are created and freed in one headless run. Flush
	# queued frees, then drain wrappers while the native bindings still exist.
	# A second pass releases children formerly owned by those wrappers.
	for pass_index in 2:
		await process_frame
		managed.DrainFinalizers()
	await process_frame
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Integration: %d checks, %d failures" % [checks, errors])
	quit(1 if errors else 0)


func change(g, title: String, cmd := "right"):
	g.cursor = g.rows().find(title)
	assert(g.cursor >= 0)
	g.press(-2, cmd)


func test_garage():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.store_path = SAVE
	change(g, "Screen")
	change(g, "Dune seed")
	var peak := Vector2(5310., -4536.)
	var ridge: Vector2 = g.wild
	var original: float = g.sand.height(peak.x, peak.y)
	g.sand.add(Vector2i(2, 4), .244)
	change(g, "Dune seed")
	expect(g.wild != ridge and g.site == spec.DropsWild, "changing seed selects a new starting ridge")
	expect(g.world_seed == 2 and g.sand.world_seed == 2, "seed selector")
	expect(g.sand.tiles.is_empty() and g.sand.pending_slopes == 0, "clean terrain on reseed")
	expect(
		absf(original - g.sand.height(peak.x, peak.y)) > .01, "seed changes the visible landscape"
	)
	change(g, "Dune seed", "left")
	expect(g.start_at(g.site) == ridge, "same seed restores the same ridge")
	expect(g.sand.height(peak.x, peak.y) == original, "same seed reproduces terrain")
	for n in 3:
		change(g, "Rider 1", "left")
	change(g, "Rider 2")
	change(g, "Workshop", "ok")
	expect(g.mode == spec.RideGameModeShop and g.selection == [3, 2], "shop at selected vehicles")
	for item in ["Tires", "Motor", "Power", "Suspension", "Pressure"]:
		change(g, item)
	var quad = g.riders[0]
	expect(
		(
			quad.tire == 1
			and quad.motor == 1
			and quad.power == 1
			and quad.suspension == 1
			and quad.pressure == 1
		),
		"parts refresh"
	)
	for n in 3:
		change(g, "Vehicle")
	expect(g.selection[0] == 0 and g.riders[0].motor == 0, "parts tied to model")
	for n in 3:
		change(g, "Vehicle", "left")
	change(g, "Rider")
	expect(g.riders[0].kind == 2 and g.riders[0].motor == 0, "workshop player two")
	change(g, "Motor", "left")
	change(g, "Power")
	change(g, "Restore stock", "ok")
	expect(
		g.builds[1][2] == [0, 0, 0, 0, 0] and g.builds[0][3] == [1, 1, 1, 1, 1],
		"restore is local to setup"
	)
	change(g, "Tires", "left")
	change(g, "Suspension", "left")
	change(g, "Done", "ok")
	g.demo = false
	g.save_stats()
	g.demo = true
	g.free()
	g = Game.instantiate()
	g.store_path = SAVE
	root.add_child(g)
	g.demo = true
	expect(g.world_seed == 1 and g.selection == [3, 2] and g.layout == 1, "garage save loaded")
	expect(
		g.builds[1][2] == [2, 0, 0, 2, 0] and g.builds[0][3] == [1, 1, 1, 1, 1], "separate saves"
	)
	g.home.enter(g,"Multiplayer")
	g.home.enter(g,"Split screen")
	g.press(-2, "ok")
	g.press(-3, "ok")
	expect(
		g.riders[0].kind == 3 and g.riders[1].kind == 2 and g.riders[1].tire == 2,
		"ride uses builds"
	)
	expect(
		g.riders[0].sand == g.riders[1].sand and g.riders[0].sand.world_seed == 1,
		"same seeded world"
	)
	var ok := true
	for n in 280:
		g.advance(DT, [[1., 0., 0., 0., 0., false], [1., 0., 0., 0., 0., false]])
		if n % 4 == 0:
			for rig in g.rigs:
				rig.sync()
				ok = ok and rig.grip_error < .0001 and rig.peg_error < .0001
	expect(ok, "custom vehicle grips and boots follow suspension")
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))


func test_handoff(id: int):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.selection[0] = id
	g.shake = false
	g.launch()
	var rider = g.riders[0]
	for n in 850:
		g.advance(DT, [[1., 0., 0., 1. if n > 485 else 0., 0., false]])
		if g.falls[0] != null:
			break
	var fall = g.falls[0]
	expect(fall != null, "release rider on hard landing %d" % id)
	if fall == null:
		g.free()
		return
	expect(fall.Points.size() == 17 and fall.Links.size() == 28, "complete released skeleton")
	var first: Vector3 = fall.Center()
	var rig = g.rigs[0]
	var stretch := 0.
	var buried := 0.
	var up := false
	for n in 378:
		g.advance(DT, [[0., 0., 0., 0., 0., false]])
		if n % 4:
			continue
		fall.Pose(rig.stance)
		for edge in fall.Links:
			var a: Vector3 = fall.Points[int(edge.x)]
			var b: Vector3 = fall.Points[int(edge.y)]
			stretch = maxf(stretch, absf(a.distance_to(b) - edge.z))
		for k in fall.Points.size():
			var p: Vector3 = fall.Origin + fall.Points[k]
			buried = maxf(buried, g.sand.height(p.x, p.z) - p.y)
		if n == 100:
			g.pause_ride()
			var frozen: Vector3 = fall.Center()
			var t: float = rider.disabled
			g._physics_process(.25)
			fall.Pose(rig.stance)
			var head: Transform3D = rig.joints.Helmet.global_transform
			fall.Pose(rig.stance)
			expect(
				(
					fall.Center() == frozen
					and rider.disabled == t
					and rig.joints.Helmet.global_transform == head
				),
				"paused ragdoll"
			)
			var other = Rig.new()
			root.add_child(other)
			other.setup(rider, false)
			fall.Pose(other.stance)
			expect(other.joints.Helmet.global_transform == head, "new rig can join mid-fall")
			other.free()
			g.resume()
		up = up or rig.pilot.top_level
	expect(
		up and fall.Contacts > 10 and fall.Center().distance_to(first) > 2.,
		"unseated rider travels into sand"
	)
	expect(buried < .015 and stretch < .055, "ground and bone limits")
	print(
		"  Rider ",
		id,
		" max length error ",
		snappedf(stretch, .0001),
		" penetration ",
		buried,
		" slide ",
		snappedf(fall.Center().distance_to(first), .01)
	)
	if id == 1:
		g.press(-2, "reset")
	else:
		for n in 96:
			g.advance(DT, [[0., 0., 0., 0., 0., false]])
	rig.sync()
	expect(
		g.falls[0] == null and rider.disabled <= 0. and not rig.pilot.top_level, "reacquire rider"
	)
	expect(
		(
			rig.grip_error < .0001
			and rig.peg_error < .0001
			and rig.joints.SoleL.basis.is_equal_approx(Basis.IDENTITY)
		),
		"anchors restored on recovery"
	)
	g.free()


func test_split():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.layout = 2
	g.selection = [2, 3]
	g.home.enter(g,"Multiplayer")
	g.home.enter(g,"Split screen")
	g.press(-2, "ok")
	g.press(-3, "ok")
	for m in g.riders:
		m.parked = false
		m.basis = Basis(Vector3.RIGHT, PI)
		m.p.y += 1.7
		m.v = Vector3(0., -7., 13.)
	for n in 140:
		g.advance(DT, [[0., 0., 0., 0., 0., false], [0., 0., 0., 0., 0., false]])
	expect(g.riders[0].disabled > 0. and g.falls[0] == null, "driver remains belted")
	expect(g.riders[1].disabled > 0. and g.falls[1] != null, "simultaneous ejection")
	g.press(-3, "reset")
	expect(
		g.riders[0].disabled > 0. and g.riders[1].disabled <= 0. and g.falls[1] == null,
		"independent recovery"
	)
	g.garage()
	expect(g.falls == [null, null], "garage clears the crash")
	g.free()
