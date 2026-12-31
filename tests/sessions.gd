extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
const Archive = preload("res://src/storage/TrailArchive.cs")
static var SloughApi = load("res://src/simulation/terrain/Slough.cs")
const Game = preload("res://src/main.tscn")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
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


func recovery():
	var g = load_game()
	g.mileage = 123.
	expect(g.save_stats(), "write profile")
	g.mileage = 456.
	var stage := ProjectSettings.globalize_path(profile + ".part")
	DirAccess.make_dir_absolute(stage)
	expect(not g.save_stats(), "report a blocked settings write")
	var prior := ConfigFile.new()
	expect(prior.load(profile) == OK and prior.get_value("stats", "distance") == 123., "blocked write preserves last good profile")
	DirAccess.remove_absolute(stage)
	g.free()
	FileAccess.open(profile, FileAccess.WRITE).close()
	g = load_game()
	expect(g.mileage == 123. and "backup" in g.status, "empty profile restores previous complete settings")
	g.updates.folder = ProjectSettings.globalize_path("res://build")
	g.updates.opened = true
	g._process(2.)
	expect(g.status_time > 0., "recovery notice waits for the update screen")
	g.updates.folder = ""
	g.updates.opened = false
	g.free()
	var path := ProjectSettings.globalize_path(profile)
	DirAccess.remove_absolute(path + ".broken")
	DirAccess.remove_absolute(path + ".bak")
	var f := FileAccess.open(profile, FileAccess.WRITE)
	f.store_string("  ")
	f.close()
	g = load_game()
	expect("unreadable" in g.status and g.mileage == 0., "unreadable profile warns before starting fresh")
	g.free()
	expect(FileAccess.get_file_as_string(profile + ".broken") == "  ", "preserve damaged original after quit")
	DirAccess.remove_absolute(path + ".broken")
	g = load_game()
	g.weather = 2
	g.save_stats()
	g.session.playing = true
	g.audio_on = false
	g.shake = false
	g.vibration = 1
	g.weather = 3
	g.free()
	g = load_game()
	expect(not g.audio_on and not g.shake and g.vibration == 1 and g.weather == 2, "online quit keeps local controls and offline weather")
	var store = g.trails
	g.sand.clock = 112.
	g.free()
	var world := Sand.new()
	expect(store.restore(world) and world.clock == 112., "time persists without tracks or markers")
	world.clock = 555.
	expect(Archive.Save(store.path_for(12), spec.TrailStoreMagic, 12, world.soil, [[Vector2.ZERO, 0.]], spec.TrailStoreKeep), "create older island slot")
	var cfg := ConfigFile.new()
	cfg.set_value("game", "seed", 12)
	cfg.save(profile)
	g = load_game()
	g.save_stats()
	cfg.load(profile)
	expect(cfg.get_value("game", "seed", 0) == 12, "stats alone preserve slot selector")
	var blocked := ProjectSettings.globalize_path(store.path_for(0) + ".tmp")
	DirAccess.make_dir_absolute(blocked)
	expect(not g.save_tracks() and g.config.get_value("game", "seed", 0) == 12, "failed migration keeps the old island slot")
	DirAccess.remove_absolute(blocked)
	g.free()
	g = load_game()
	expect(g.sand.clock == 555. and g.saved_marks.size() == 1 and not g.config.has_section_key("game","seed"), "successful migration to zero keeps island and start")
	g.free()
	remove_test_files(store)


func run():
	recovery()
	var old := ConfigFile.new()
	old.set_value("game", "seed", 12345)
	old.set_value("game", "site", 8)
	old.set_value("playground", "routes", {12345: PackedVector2Array([Vector2.ZERO, Vector2(0, 24), Vector2(0, 80)])})
	old.set_value("game", "vehicle0", 1)
	old.set_value("workshop", "r0_model1", [1, 2, 0, 1])
	old.set_value("stats", "distance", 745.)
	old.save(profile)
	var g = load_game()
	expect(g.site == spec.PlaceIds[0] and g.event.saved_course.is_empty(), "a retired drop and a desert course are left behind")
	expect(g.mileage == 745. and g.builds[0][1] == [1, 2, 0, 1, 0], "upgrade old four-part profile")
	select_item(g, "Workshop")
	select_item(g, "Pressure", "left")
	select_item(g, "Done")
	select_item(g, "Ride")
	expect(g.riders[0].pressure == 2, "fitted pressure")
	for tick in 60:
		g.advance(DT, [HOLD])
	g.pause_ride()
	# A folder in the place of the file, so nothing can be written.
	var taken: String = ProjectSettings.globalize_path(g.trails.path_for(0)) + ".tmp"
	DirAccess.make_dir_recursive_absolute(taken)
	select_item(g, "Mark start")
	expect(g.mode == spec.RideGameModePause and "Could not save" in g.status, "a mark that was not written says so and can be tried again")
	DirAccess.remove_absolute(taken)
	select_item(g, "Mark start")
	expect(g.saved_marks.size() == 1 and g.status.begins_with("Start marked"), "durable mark")
	var spot: Vector2 = g.saved_marks[0][0]
	for tick in 451:
		g.advance(DT, [DIG])
	var s = g.sand
	var key: Vector2i = s.tiles.keys()[0]
	var heights: PackedByteArray = s.tiles[key].get_data()
	var packed: PackedByteArray = s.packing[key].get_data()
	var cells: int = s.tiles.size()
	var air: int = s.in_flight.size()
	var pending: int = s.pending_slopes
	var t: float = s.clock
	expect(air > 0 and cells > 0, "airborne grit and cut terrain during dig")
	g.free()
	g = load_game()
	s = g.sand
	expect(s.tiles.size() == cells and s.clock == t, "dunes restored")
	expect(s.in_flight.size() == air and s.pending_slopes == pending, "active sand restored")
	expect(s.tiles.has(key) and s.tiles[key].get_data() == heights, "exact signed heights")
	expect(s.packing.has(key) and s.packing[key].get_data() == packed, "exact tire compaction")
	expect(g.saved_marks.size() == 1 and g.builds[0][1][4] == 2, "marker and pressure")
	select_item(g, "Drop zone", "left")
	expect(g.site == spec.RideGameMarked, "select previous marked start")
	if g.site == spec.RideGameMarked:
		select_item(g, "Ride")
		var vehicle = g.riders[0]
		var foot: Vector3 = vehicle.p - vehicle.basis.y * vehicle.com
		expect(
			g.markers == g.saved_marks and Vector2(foot.x, foot.z).distance_to(spot) < .0001,
			"return to marked position"
		)
		g.pause_ride()
		select_item(g, "Garage")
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
	long_ride(store)
	short_pause(store)
	remove_test_files(store)
	print("Sessions: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func rescue(g):
	select_item(g, "Tow rescue")
	g.press(-2, "ok")
	expect(g.mode == spec.RideGameModeJoin and g.joining_rescue, "rescue needs a second player")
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
	var path: String = store.path_for(0)
	var bytes := FileAccess.get_file_as_bytes(path)
	expect(bytes.size() > 100, "nonempty compressed file")
	if bytes.size() > 100:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes.slice(0, bytes.size() - 3))
		f.close()
		var blank = Sand.new()
		expect(
			not store.restore(blank) and blank.tiles.is_empty(),
			"corrupt tail cannot restore partial terrain"
		)
		for slot in range(14 - spec.TrailStoreKeep, 15):
			blank.Reset()
			blank.add(Vector2i(-3, 130), -.04, .6)
			expect(Archive.Save(store.path_for(slot), spec.TrailStoreMagic, slot, blank.soil, [], spec.TrailStoreKeep), "legacy slot")
		expect(DirAccess.get_files_at(store.directory).size() == spec.TrailStoreKeep, "bounded storage")
		blank.Reset()
		expect(
			store.restore(blank, 14) and is_equal_approx(blank.pixel(-3, 130), -.04), "negative tiles"
		)


func remove_test_files(store):
	for name in DirAccess.get_files_at(store.directory):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory.path_join(name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile + ".bak"))


func short_pause(store):
	var world := Sand.new()
	for i in 24:
		world.add(Vector2i(i * spec.SandTile, 0), -.1, 0., false)
	# Dense tracks can exceed 16 KiB compressed even on a short ride.
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	for i in 8:
		var tile: Image = world.tiles[Vector2i(i, 0)]
		for y in tile.get_height():
			for x in tile.get_width():
				tile.set_pixel(x, y, Color(rng.randf() * -.1, 0., 0.))
	var steps := preload("res://tests/LoadingFixture.cs").new()
	expect(steps.PartialSave(store, world), "one menu frame only prepares part of a long ride")
	expect(store.save(world, []), "an immediate resume finishes the pending save")
	world.sky_offset += .1
	world.dirty.clear()
	var metrics := preload("res://tests/ManagedMetrics.cs").new()
	var allocated: int = metrics.AllocatedMiB
	expect(store.save(world, []) and metrics.AllocatedMiB - allocated <= 1, "reuse dense trail blocks")
	var restored := Sand.new()
	expect(store.restore(restored) and restored.tiles.size() == 24, "a short pause preserves every tile")


func long_ride(store):
	var world := Sand.new()
	world.resident_limit = 8
	var cell := Vector2i(-138, 52)
	world.add(cell, -.122, .73, false)
	var key := Vector2i(-2, 0)
	var original := world.tiles[key] as Image
	var packing := world.packing[key] as Image
	var first := original.get_data()
	var compact := packing.get_data()
	for i in 40:
		world.add(Vector2i(i * spec.SandTile + 72, 84), .00305, 0., false)
	expect(world.tiles.size() == 8 and world.archived.size() == 33, "bounded active sand")
	expect(world.read_patch(key)[0].get_data() == first and world.archived.has(key),
		"camera can view distant tracks without changing physics")
	world.soil.RestoreWind([[Vector2i(39, 0), world.clock + 20., 56]], 0, 0)
	var front = SloughApi.new()
	front.direction = Vector2.DOWN
	front.position = Vector2(5., 8.)
	front.duration = .82
	front.age = .18
	front.transport = .7
	front.undercut = true
	world.slides.append(front)
	world.grains.randf()
	expect(store.save(world, []), "save both hot and cold sand")
	# A second pause should only encode changed pages, even after the
	# renderer has consumed the preceding batch of edits.
	world.dirty.clear()
	world.sky_offset += .1
	var metrics := preload("res://tests/ManagedMetrics.cs").new()
	var allocated: int = metrics.AllocatedMiB
	expect(store.save(world, []) and metrics.AllocatedMiB - allocated <= 1, "reuse clean track blocks")
	var last := Vector2i(39 * spec.SandTile + 72, 84)
	world.add(last, -.04, .5, false)
	expect(store.save(world, []), "save a new cut before the next draw")
	var next := Sand.new()
	next.resident_limit = 8
	expect(store.restore(next), "restore compressed route")
	expect(is_equal_approx(next.pixel(last.x,last.y),world.pixel(last.x,last.y)), "edited block replaces clean copy")
	expect(next.slides.size() == 1 and next.slides[0].undercut and next.slides[0].age == .18,
		"resume slide in progress")
	expect(next.grains.randf() == world.grains.randf() and next.soil.WindState().back() == [Vector2i(39, 0), world.clock + 20., 56],
		"resume grain sequence and wind progress")
	expect(next.archived.has(key) and is_equal_approx(next.pixel(cell.x, cell.y), -.122),
		"revisit cold rut through physics")
	var cold := next.read_patch(key)
	expect(next.archived.has(key) and cold[0].get_data() == first and cold[1].get_data() == compact,
		"exact cold depth and packing without changing the wind order")
	next.add(cell, -.04, .31, false)
	expect(next.tiles.has(key) and not next.archived.has(key), "a fresh cut reactivates the archived tile")
	expect(store.save(next, []), "second pass saved at same timestamp")
	world.Reset()
	expect(store.restore(world) and is_equal_approx(world.pixel(cell.x, cell.y), -.162),
		"second pass digs into older saved terrain")
	expect(world.cold_bytes > 0 and world.packed(cell.x * spec.SandPitch, cell.y * spec.SandPitch) > .79,
		"second pass hardens the existing floor")
	world.Reset()
	expect(world.cold_bytes == 0 and world.archived.is_empty(), "reset clears cold cache")
