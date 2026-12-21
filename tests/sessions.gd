extends SceneTree
const Game = preload("res://src/main.tscn")
const Sand = preload("res://src/sand.gd")
const Trails = preload("res://src/trails.gd")
const DT := 1. / 120.
const HOLD := [0., 0., 0., 0., 0., false]
const GO := [1., 0., 0., 0., 0., false]
const DIG := [1., 1., 0., 0., 0., false]
var checks := 0
var failures := 0
var profile := "res://build/check-session-%d.cfg" % OS.get_process_id()


func _initialize():
	run.call_deferred()


func expect(ok: bool, name: String):
	checks += 1
	if not ok:
		printerr("FAIL ", name)
		failures += 1


func select_item(game, name: String, action := "ok"):
	game.cursor = game.rows().find(name)
	assert(game.cursor >= 0)
	game.press(-2, action)


func load_game():
	var game = Game.instantiate()
	game.store_path = profile
	root.add_child(game)
	return game


func run():
	var old := ConfigFile.new()
	old.set_value("game", "seed", 12345)
	old.set_value("game", "vehicle0", 1)
	old.set_value("workshop", "r0_model1", [1, 2, 0, 1])
	old.set_value("stats", "distance", 745.)
	old.save(profile)
	var g = load_game()
	expect(g.mileage == 745. and g.builds[0][1] == [1, 2, 0, 1, 0], "upgrade old four-part profile")
	select_item(g, "Workshop")
	select_item(g, "Pressure", "left")
	select_item(g, "Done")
	select_item(g, "Ride")
	expect(g.riders[0].pressure == 2, "fitted pressure")
	for tick in 60:
		g.advance(DT, [HOLD])
	g.pause_ride()
	select_item(g, "Mark start")
	expect(g.saved_marks.size() == 1, "durable mark")
	var spot: Vector2 = g.saved_marks[0][0]
	for tick in 451:
		g.advance(DT, [DIG])
	var s = g.sand
	var key: Vector2i = s.tiles.keys()[0]
	var heights: PackedByteArray = s.tiles[key].get_data()
	var packed: PackedByteArray = s.packing[key].get_data()
	var cells: int = s.tiles.size()
	var air: int = s.in_flight.size()
	var pending: int = s.avalanches.size()
	var t: float = s.clock
	expect(air > 0 and cells > 0, "airborne grit and cut terrain during dig")
	g.free()
	g = load_game()
	s = g.sand
	expect(s.tiles.size() == cells and s.clock == t, "dunes restored")
	expect(s.in_flight.size() == air and s.avalanches.size() == pending, "active sand restored")
	expect(s.tiles.has(key) and s.tiles[key].get_data() == heights, "exact signed heights")
	expect(s.packing.has(key) and s.packing[key].get_data() == packed, "exact tire compaction")
	expect(g.saved_marks.size() == 1 and g.builds[0][1][4] == 2, "marker and pressure")
	select_item(g, "Drop zone", "left")
	expect(g.site == g.MARKED, "select previous marked start")
	if g.site == g.MARKED:
		select_item(g, "Ride")
		var vehicle = g.riders[0]
		var foot: Vector3 = vehicle.p - vehicle.basis.y * vehicle.com
		expect(
			g.markers == g.saved_marks and Vector2(foot.x, foot.z).distance_to(spot) < .0001,
			"return to marked position"
		)
		g.pause_ride()
		select_item(g, "Garage")
	select_item(g, "Dune seed", "right")
	expect(g.sand.tiles.is_empty() and g.saved_marks.is_empty(), "independent new seed")
	select_item(g, "Dune seed", "left")
	expect(g.sand.tiles.size() == cells and g.saved_marks.size() == 1, "revisiting a modified seed")
	rescue(g)
	expect(
		g.sand == s and s.clock == t and s.tiles.size() == cells,
		"practice never overwrites free ride"
	)
	g.free()
	g = load_game()
	expect(g.rescue_count == 2 and g.rescue_best > 0., "rescue record persists")
	expect(g.layout == 0 and g.selection[0] == 1, "preserve solo preference and tuned model")
	var store = g.trails
	g.free()
	damage_check(store)
	remove_test_files(store)
	print("Sessions: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func rescue(g):
	select_item(g, "Tow rescue")
	g.press(-2, "ok")
	expect(g.mode == g.Mode.JOIN and g.joining_rescue, "rescue needs a second player")
	g.press(-3, "ok")
	expect(g.training and g.riders[1].bogged and g.riders[0].kind == 2, "buried practice setup")
	var left := InputEventJoypadButton.new()
	left.device = 7
	left.button_index = JOY_BUTTON_LEFT_STICK
	left.pressed = true
	expect(g.controls.event(left) == [7, "tow"], "controller attachment")
	var kb := InputEventKey.new()
	kb.pressed = true
	kb.physical_keycode = KEY_U
	expect(g.controls.event(kb) == [-3, "tow"], "second keyboard attachment")
	g.press(8, "tow")
	expect(not g.tow.attached, "ignore idle controllers")
	g.press(-3, "tow")
	expect(g.tow.attached, "either player can connect")
	g.press(-2, "reset")
	expect(not g.tow.attached and not g.rescue.started and g.riders[1].bogged, "retry cannot score")
	for driver in 2:
		for tick in 90:
			g.advance(DT, [HOLD, HOLD])
		g.press(-2 if driver else -3, "tow")
		var inputs := [HOLD, HOLD]
		inputs[driver] = GO
		for tick in 500:
			g.advance(DT, inputs)
			if tick == 61:
				g.pause_ride()
				var elapsed: float = g.rescue.elapsed
				var tension: float = g.tow.tension
				g._physics_process(.25)
				expect(
					g.rescue.elapsed == elapsed and g.tow.tension == tension,
					"pause freezes live strap"
				)
				g.resume()
		expect(g.rescue.finished and g.rescue_count == driver + 1, "both roles can finish once")
		expect(
			g.rescue.elapsed > 1. and not g.riders[1 - driver].bogged, "trailer cleared under load"
		)
		g.pause_ride()
		if driver == 0:
			select_item(g, "Split")
			select_item(g, "Swap roles")
			expect(
				g.rescue.driver == 1 and g.riders[0].bogged and not g.tow.attached,
				"clean role reversal"
			)
		else:
			select_item(g, "Garage")
	expect(
		not g.training and not g.tow.attached and not g.rescue.visible, "garage releases everything"
	)


func damage_check(store):
	var path: String = store.path_for(12345)
	var bytes := FileAccess.get_file_as_bytes(path)
	expect(bytes.size() > 100, "nonempty compressed file")
	if bytes.size() > 100:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes.slice(0, bytes.size() - 3))
		f.close()
		var blank := Sand.new(12345)
		expect(
			not store.restore(blank) and blank.tiles.is_empty(),
			"corrupt tail cannot restore partial terrain"
		)
		for seed_id in [11, 12, 13, 14]:
			blank.reseed(seed_id)
			blank.add(Vector2i(-3, 130), -.04, .6)
			expect(store.save(blank, []), "new save")
		expect(DirAccess.get_files_at(store.directory).size() == Trails.KEEP, "bounded storage")
		blank.reseed(14)
		expect(
			store.restore(blank) and is_equal_approx(blank.pixel(-3, 130), -.04), "negative tiles"
		)


func remove_test_files(store):
	for name in DirAccess.get_files_at(store.directory):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory.path_join(name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile))
