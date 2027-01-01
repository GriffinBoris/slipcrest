extends SceneTree

const Game = preload("res://src/main.tscn")
const Atlas = preload("res://src/ui/RideAtlas.cs")
const Group = preload("res://src/network/RoomRide.cs")
const Fixture = preload("res://tests/IslandFixture.cs")
var lab := Fixture.new()
var last: int = lab.Count - 1
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func game():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.menu_pad = -2
	g.controls.slots[0] = -2
	return g


func open(g):
	g.pause_ride()
	g.cursor = g.rows().find("Island map")
	expect(g.cursor >= 0, "map in pause menu")
	g.press(-2, "ok")
	g.press(-2, "next_tab")
	expect(g.atlas.open and g.atlas.trails, "trail tab")


func pose(m, id: int, reverse: bool, distance: float, speed := 40.):
	var at: float = lab.Length(id) - distance if reverse else distance
	var p := lab.Point(id, at)
	var v := lab.Point(id, at + (-.5 if reverse else .5)) - lab.Point(id, at - (-.5 if reverse else .5))
	v = v.normalized() * speed
	m.p = Vector3(p.x, lab.Height(p) + 1., p.y)
	m.v = Vector3(v.x, 0., v.y)


func ride(g, id: int, reverse := false, speed := 40.):
	for i in ceili(lab.Length(id) / (speed * .05)) + 1:
		pose(g.riders[0], id, reverse, i * speed * .05, speed)
		g.atlas.step(g, .05)


func solo():
	var g = game()
	g.launch()
	var a = g.atlas
	var m = g.riders[0]
	open(g)
	g.press(-2, "up")
	expect(a.road == last, "wrap to last trail")
	g.press(-2, "reset")
	g.press(-2, "right")
	g.press(-2, "prev_tab")
	expect(not a.trails and a.index == 0 and a.zoom == 0, "places retain selection")
	g.press(-2, "next_tab")
	expect(a.road == last and a.returning and a.zoom == 1, "return end and zoom retained")
	g.press(-2, "ok")
	expect(a.has_pin and a.pin == lab.Point(last, lab.Length(last)), "pin return end")
	open(g)
	g.press(-2, "cam")
	expect(not a.open and not a.has_pin and g.area_center == a.pin, "fast travel")
	var v: Vector2 = lab.Point(last, lab.Length(last) - 4.) - g.area_center
	expect(Vector2(m.basis.z.x, m.basis.z.z).normalized().dot(v.normalized()) > .997, "aligned return drop")
	for i in 21:
		pose(m, last, true, i * 2.)
		a.step(g, .05)
	# Several tracks can leave a place along one road, so any of them may count.
	expect(a.trail_id(0) >= 0, "automatic countdown from chosen gate")
	g.recover(0, true)
	expect(a.trail_id(0) == -1 and Atlas.flat(m).distance_to(g.area_center) < .5, "cancel and retry")
	for i in 101:
		pose(m, 0, false, i * 2.)
		a.step(g, .05)
	expect(a.trail_id(0) == 0, "automatic start in free ride")
	pose(m, 0, false, lab.Length(0) - 14.)
	a.step(g, .05)
	pose(m, 0, false, lab.Length(0) - 10.)
	a.step(g, .05)
	expect(a.trail_id(0) < 0 and a.trail_count == 0, "cannot jump to finish")
	for id in lab.Count:
		# The return of 21 covers all of 13 first, which stops the clock there.
		var back: bool = id % 2 == 1 and id != 21
		ride(g, id, back)
		var time: int = a.trail_best(id, back, m.kind)
		var due := roundi((lab.Length(id) - 24) * 25)
		expect(absi(time - due) < 12, "interpolated time %d, %d for %d ms" % [id, time, due])
		expect(a.trail_count == id + 1 and a.crew_count == id + 1, "collected %d, %d %d" % [id, a.trail_count, a.crew_count])
		expect(a.every_track == (id == last), "unlock only on full collection")
	var original: int = a.trail_best(0, false, m.kind)
	ride(g, 0, false, 28.)
	expect(a.trail_best(0, false, m.kind) == original, "slower run keeps record")
	ride(g, 0, false, 53.)
	expect(a.trail_best(0, false, m.kind) < original, "quicker run sets record")
	ride(g, 0, true)
	expect(a.trail_best(0, true, m.kind) > 0 and a.trail_count == lab.Count, "return clock is independent")
	expect(a.trail_best(0, true, (m.kind + 1) % 6) == 0, "records isolated by machine")
	var cfg := ConfigFile.new()
	a.save(cfg)
	var copy := Atlas.new()
	copy.load_data(cfg)
	expect(copy.every_track and copy.crew_count == 0 and copy.trail_best(0, true, m.kind) > 0, "personal journal only")
	cfg.set_value("atlas", "island_times", PackedInt32Array([-5, 77777]))
	copy.load_data(cfg)
	expect(copy.trail_count == 0, "incomplete save")
	# A save from before the last tracks has shorter rows of the same ones.
	var short := PackedInt32Array()
	short.resize(12 * (lab.Count - 3))
	short[(2 * 4 + 1) * (lab.Count - 3) + 7] = 61000
	cfg.set_value("atlas", "island_times", short)
	copy.load_data(cfg)
	expect(copy.trail_best(7, true, 4) == 61000 and copy.trail_count == 1, "an older save keeps its times")
	g.garage()
	expect(a.trail_count == lab.Count and a.crew_count == 0, "crew checklist restarts on a fresh ride")
	g.free()


func split():
	var g = game()
	g.layout = 1
	g.controls.slots[1] = -3
	g.launch()
	open(g)
	g.press(-2, "cam")
	var p := Atlas.flat(g.riders[0])
	var q := Atlas.flat(g.riders[1])
	expect(absf(p.distance_to(q) - 4.2) < .2 and p.lerp(q, .5).distance_to(lab.Point(0, 0)) < .4, "stagger split drops")
	for i in ceili(maxf(lab.Length(0), lab.Length(1)) / 2.):
		pose(g.riders[0], 0, false, i * 2.)
		pose(g.riders[1], 1, true, i * 2.)
		g.atlas.step(g, .05)
		if i == 40:
			expect(g.atlas.trail_id(0) == 0 and g.atlas.trail_id(1) == 1, "independent runs")
	expect(g.atlas.trail_count == 2 and g.atlas.crew_count == 2, "cooperative split collection")
	g.garage()
	g.free()


func participant(id: int, leader = null):
	var g = game()
	g.session = Group.new()
	var link = g.session.room
	link.hosting = true
	link._notice('{"you":%d,"world":"000000000005","code":"0050","name":"Quiet Valley","public":false}' % id)
	link._notice('{"roster":[[1,0],[2,1],[3,2]]}')
	# Whoever joins waits for the leader's start before the ride begins.
	if leader: link.incoming.append(PackedByteArray([1, 0]) + beacon(leader))
	g.session.tick(g)
	return g


func beacon(g) -> PackedByteArray:
	g.session.rally.extra.alternate = true
	return g.session.rally.packet(g)


func crew():
	var a = participant(1)
	var b = participant(2, a)
	var late = participant(3, a)
	ride(a, 5)
	ride(b, 4, true)
	var data := beacon(a)
	expect(data.size() == 316 and data[218] == 32, "same beacon size")
	expect(lab.Stamps() == 30, "a beacon has room for thirty tracks")
	var r = b.session.rally
	r.receive(b, 9, data)
	r.receive(b, 2, data)
	r.receive(b, 1, data.slice(0, 200))
	var bad := data.duplicate()
	bad[49] = 0xd2
	r.receive(b, 1, bad)
	expect(b.atlas.crew_count == 1, "ignore observers, own, truncated and camp packets")
	r.receive(b, 1, data)
	r.receive(b, 1, data)
	expect(b.atlas.crew_count == 2 and b.atlas.trail_count == 1, "idempotent team progress only")
	late.session.rally.receive(late, 2, beacon(b))
	expect(late.atlas.crew_count == 2 and late.atlas.trail_count == 0, "late join receives union, no unlock")
	open(b)
	var before := Atlas.flat(b.riders[0])
	b.press(-2, "cam")
	expect(b.atlas.open and before == Atlas.flat(b.riders[0]), "no online fast travel")
	b.press(-2, "ok")
	expect(b.atlas.has_pin, "share a trailhead")
	for g in [a, b, late]:
		g.session.close(g)
		g.garage()
		g.free()


func run():
	var children := root.get_child_count()
	solo()
	split()
	crew()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Expedition: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
