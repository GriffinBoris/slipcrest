extends SceneTree

# Run with tools/garage-frames. Time from one process_frame to the next,
# including input, the scene tree, rendering and the next physics ticks.
class EndProcess extends Node:
	var usec: int
	func _process(_dt):
		usec = Time.get_ticks_usec()


const Sources = [
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION,
]
var game
var last: EndProcess
var spec = preload("res://tests/RideFixtures.cs").new()
var failures := 0
var managed = preload("res://tests/ManagedMetrics.cs").new()


func _initialize():
	var home := OS.get_environment("SLIPCREST_COLD_HOME")
	if home.is_empty() or not OS.get_user_data_dir().begins_with(home + "/"):
		printerr("Run with tools/garage-frames in a private home")
		quit(2)
		return
	run.call_deferred()


func counters() -> PackedInt64Array:
	var values := PackedInt64Array()
	for source in Sources:
		values.append(RenderingServer.get_rendering_info(source))
	return values


func memory(label: String):
	print("MEM %s native %.1f GPU %.1f managed %d MiB" % [label, OS.get_static_memory_usage() / 1048576.,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576., managed.HeapMiB])


var physics_us := 0
var ticks := 0


func step(label: String, cmd := "", row := "", frames := 10, action := Callable(), seconds := 0.):
	var until: float = game.sand.clock + seconds
	var worst := 0
	var detail := ""
	var counts := counters()
	print("BEGIN ", label)
	for i in frames:
		physics_us = 0
		ticks = 0
		var before := counters()
		var collections: int = managed.FullCollections
		var start := Time.get_ticks_usec()
		if i == 0:
			if action.is_valid():
				action.call()
			if row:
				game.cursor = game.rows().find(row)
				assert(game.cursor >= 0, row)
			if cmd:
				game.press(-2, cmd)
		var input := Time.get_ticks_usec() - start
		await process_frame
		var elapsed := Time.get_ticks_usec() - start
		var after := counters()
		for j in Sources.size():
			after[j] -= before[j]
		if elapsed > 50000 or after[3] > 0 or after[4] > 0:
			print("TRACE ", label, " ", i, " ", elapsed, " ", game.sand.clock, " ", after)
		if elapsed > worst:
			worst = elapsed
			detail = "frame %d input %.2f process %.2f physics %.2f/%d collections %d pipelines %s" % [
				i, input / 1000., (last.usec - start - input) / 1000., physics_us / 1000., ticks, managed.FullCollections - collections, str(after)]
		if seconds > 0 and game.sand.clock >= until:
			break
	var total := counters()
	for j in Sources.size():
		total[j] -= counts[j]
	print("FRAME %s %.2f ms %s total %s" % [label, worst / 1000., detail, str(total)])
	if worst > 50000:
		failures += 1
	if label.begins_with("Swap/") and total[3] > 0:
		printerr("FAIL draw pipelines compiled during ", label)
		failures += 1


func page():
	var name: String = game.home.page
	for row in game.home.items(game):
		if row == "Tow rescue":
			await step(name + "/" + row, "down", "Custom race")
			for i in 3:
				await step("Rescue/%d" % i, "right")
			await step("Leave rescue", "down")
		else:
			await step(name + "/" + row, "", row)


func setup():
	await step("Ride setup", "ok", "Ride setup")
	game.activity = spec.RideEventsFree
	await page()
	if not game.layout:
		for i in 6:
			await step("Weather/%d" % i, "right", "Weather")
		for i in 16:
			await step("Activity/%d" % i, "right", "Activity")
			if game.activity == 0:
				break
	for slot in game.riders.size():
		var row := "Rider %d" % [slot + 1]
		for i in spec.RideGameRides.size():
			await step(row + "/" + spec.RideGameRides[(game.selection[slot]+1)%spec.RideGameRides.size()], "right", row)
			assert(game.riders[slot].kind == game.selection[slot])
	if game.layout:
		for i in 2:
			await step("Layout/%d" % i, "right", "Screen")
	await step("Return to picker", "back")


func start_game():
	last = EndProcess.new()
	last.process_priority = 1000
	root.add_child(last)
	var start := Time.get_ticks_usec()
	game = load("res://src/main.tscn").instantiate()
	root.add_child(game)
	while game.loading:
		await process_frame
	print("LOAD garage %.3f s" % ((Time.get_ticks_usec() - start) / 1e6))
	memory("garage")


func run():
	await start_game()
	await step("Garage")
	await step("Single Player", "ok")
	await step("Drop zone", "up", "", 20)
	assert(game.overview() == game.site and game.lookout == game.site)
	for i in spec.PlaceIds.size():
		var id = spec.PlaceIds[(i+1)%spec.PlaceIds.size()]
		await step("Place/" + spec.PlaceName(id), "right", "", 18)
		assert(game.site == id and game.lookout == id)
	await step("Start map", "ok", "", 30)
	for i in spec.PlaceIds.size():
		var id = spec.PlaceIds[(i+1)%spec.PlaceIds.size()]
		await step("Map/" + spec.PlaceName(id), "next_tab")
		assert(game.site == id and game.lookout == id)
	assert(game.atlas.chart != null)
	await step("Close map", "back")
	await page()
	await setup()
	await step("Home", "back")
	await page()
	await step("Settings", "ok", "Settings")
	await page()
	for row in ["Controls", "Preferences"]:
		await step("Open " + row, "ok", row)
		if game.prefs.open:
			for choice in game.rows():
				await step("Preferences/" + choice, "", choice)
		await step("Close " + row, "back")
	await step("Home", "back")
	await step("Workshop", "ok", "Workshop")
	for row in game.rows():
		await step("Workshop/" + row, "", row)
	for model in spec.RideGameRides.size():
		await step("Workshop vehicle/" + spec.RideGameRides[(model+1)%spec.RideGameRides.size()], "right", "Vehicle")
	for row in ["Performance lab", "Rider log", "Walk around"]:
		await step("Open " + row, "ok", row)
		if game.pit.lab:
			for choice in game.rows():
				await step("Lab/" + choice, "", choice)
		await step("Close " + row, "back")
	await step("Close workshop", "back")
	await step("Multiplayer", "ok", "Multiplayer")
	await page()
	await step("Friends", "ok", "Ride with friend")
	await step("Close friends", "back")
	await step("Split screen", "ok", "Split screen")
	await page()
	await setup()
	await step("Multiplayer", "back")
	await step("Home", "back")
	await step("Solo", "ok", "Single Player")
	memory("menu")
	if "--native" in OS.get_cmdline_user_args():
		# Simulate the adaptive calibration on a fast machine even without focus.
		game.prefs.scale = 1.
	var start := Time.get_ticks_usec()
	game.press(-2, "ok")
	while game.loading:
		await process_frame
	print("LOAD ride %.3f s" % ((Time.get_ticks_usec() - start) / 1e6))
	print("Render scale ", game.views[0].scaling_3d_scale)
	await step("Riding")
	for model in spec.RideGameRides.size():
		await step("Pause", "pause")
		await step("Choose swap", "right", "Swap vehicle")
		await step("Swap/" + game.value("Swap vehicle"), "ok", "", 20)
		assert(game.mode == spec.RideGameModeRide and game.riders[0].kind == (model+1)%spec.RideGameRides.size())
	memory("ride")
	finish("Garage")


func finish(label: String):
	game.clear()
	game.free()
	game = null
	last.free()
	spec = null
	managed = null
	# Leave time for the dummy mixer to release pending sounds after Free.
	await create_timer(.25).timeout
	print("%s frames: %d failures" % [label, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures > 0))
