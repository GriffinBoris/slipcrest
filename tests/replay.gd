extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

# Renderer-only tests. Production inputs and recorded transforms, no profile writes.
const DT := 1. / 120.
const GO := [1., 0., 0., 0., 0., false]
const HOLD := [0., 0., 0., 0., 0., false]
var g
var fails := 0
var checks := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		fails += 1


func act(label: String, cmd := "ok"):
	g.cursor = g.rows().find(label)
	assert(g.cursor >= 0)
	g.press(-2, cmd)


func next_frame():
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw


func snap(label: String):
	await next_frame()
	root.get_texture().get_image().save_png("res://build/060/" + label + ".png")


# GPU transforms are read only by this integration test. Check both the
# shared physical stream and each player's coarse and fine emissions.
func spray_state() -> Array:
	var meshes := [g.slough.dust.multimesh, g.slough.grit.multimesh]
	for plume in g.plumes:
		for batch in [plume.Sheets, plume.Water, plume.Falls, plume.Clods, plume.Dust]:
			meshes.append(batch.multimesh)
	var sample := []
	for mesh: MultiMesh in meshes:
		var n := mesh.visible_instance_count
		sample.append(n)
		if n < 1:
			continue
		for i in [0, n / 2, n - 1]:
			sample.append(mesh.get_instance_transform(i))
			if mesh.use_colors:
				sample.append(mesh.get_instance_color(i))
			if mesh.use_custom_data:
				sample.append(mesh.get_instance_custom_data(i))
	return sample


func run():
	if DisplayServer.get_name() == "headless":
		push_error("Replay requires a graphics device")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/060")) != OK:
		push_error("Could not prepare the replay test output directory")
		quit(1)
		return
	g = load("res://src/main.tscn").instantiate()
	g.demo = true
	g.event_profile = "res://build/060/render-test-%d.cfg" % OS.get_process_id()
	root.add_child(g)
	g.activity = spec.RideEventsSprint
	g.selection = [4, 5]
	g.weather = 4
	act("Ride")
	for n in 7200:
		if g.event.ended: break
		var rider = g.riders[0]
		var gate: Vector2 = g.event.course[g.event.run[0].next]
		var nose := Vector2(rider.basis.z.x, rider.basis.z.z)
		var turn := nose.angle_to(gate - Vector2(rider.p.x, rider.p.z))
		var speed: float = rider.v.dot(rider.basis.z)
		g.advance(DT, [[clampf(.3 * (16. - speed) + .22, 0., 1.), 0., clampf(2.2 * turn, -1., 1.), 0., 0., false]])
		if n % 24 == 0:
			await process_frame
	expect(g.event.ended and g.event.fresh_best, "record first sprint")
	var ghost_path: String = g.event.ghost_path(g.event_profile)
	g.press(-2, "reset")
	expect(g.event.ghost and not g.event.ghost.visible, "hide the ghost at the shared start")
	# Start a second behind the best run. A quarter-second delay can put
	# both vehicles inside the overlap guard when racing through the same ruts.
	var delay := ceili((g.event.countdown + 1.) / DT)
	for n in 924:
		g.advance(DT, [GO if n > delay else HOLD])
		if n % 4 == 0:
			await process_frame
	await snap("ghost")
	expect(
		g.event.ghost and g.event.ghost.visible and g.event.ghost_samples.size() > 40,
		"ghost appears on second sprint"
	)
	g.pause_ride()
	var live_contacts = g.fields[0].material.get_shader_parameter("footprints")
	var before: Transform3D = g.rigs[0].transform
	var clock: float = g.sand.clock
	var spray := spray_state()
	act("Replay / Photo")
	g.replay.playing = false
	g.replay.cursor = 2.12
	await snap("rewind")
	var early_contacts = g.fields[0].material.get_shader_parameter("footprints")
	var rewind: Transform3D = g.rigs[0].transform
	g.replay.cursor = 3.10
	await next_frame()
	g.replay.cursor = 2.12
	await next_frame()
	expect(g.rigs[0].transform == rewind and rewind != before, "backward seek")
	expect(
		early_contacts != live_contacts and g.fields[0].material.get_shader_parameter("footprints") == early_contacts,
		"recorded contact shadows follow the hubs on rewind"
	)
	# Hold the vehicle pose test above fixed. Inspect the launch using the
	# same recorded clock as the player's attempt, independent of its seed.
	var peak := 0
	var when := 0.
	for i in g.replay.history.Count:
		var count: int = g.replay.history.Spray(i).Count(0)
		if count > peak:
			peak = count
			when = g.replay.history.TimeAt(i)
	g.replay.cursor = when
	await next_frame()
	var fan := spray_state()
	expect(peak > 0 and g.plumes[0].Sheets.multimesh.visible_instance_count == peak, "recorded launch")
	g.replay.cursor = g.replay.history.First
	await next_frame()
	expect(spray_state() != fan, "earlier frame releases launch particles")
	g.replay.cursor = when
	await next_frame()
	expect(spray_state() == fan, "scrub restores exact spray transforms and shading")
	g.replay.cursor = 2.12
	await next_frame()
	g.press(-2, "reset")
	await next_frame()
	expect(FileAccess.file_exists(g.replay.last_photo), "saved a clean PNG")
	g.press(-2, "back")
	expect(g.rigs[0].transform == before and g.sand.clock == clock, "restore live solo pose")
	expect(spray_state() == spray, "restore the live fan on exit")
	expect(
		g.fields[0].material.get_shader_parameter("footprints") == live_contacts,
		"restore live shadows on exit"
	)
	act("Garage")
	act("Workshop")
	act("Walk around")
	await snap("walk")
	g.press(-2, "back")
	act("Done")
	g.layout = 2
	g.weather = 0
	g.activity = spec.RideEventsDrag
	act("Ride")
	g.press(-3, "ok")
	for n in 2820:
		g.advance(DT, [GO, GO])
		if n % 32 == 0:
			await process_frame
		if n == 2050:
			await snap("drag")
	await snap("trap")
	expect(g.event.ended and g.event.run[1].trap > 120., "finish line speeds")
	g.pause_ride()
	await snap("pause60")
	spray = spray_state()
	act("Replay / Photo")
	g.press(-3, "cam")
	g.replay.cursor = g.replay.history.Last - .4
	await snap("truck-scrub")
	expect(g.replay.focus == 1 and not g.panels[1].visible, "full-screen second rider replay")
	g.press(-2, "back")
	expect(g.panels[1].visible and g.layout == 2, "restore both views")
	expect(spray_state() == spray, "restore two independent fans")
	var drag_path: String = g.event.ghost_path(g.event_profile)
	# Match normal shutdown. The audio thread needs real time to release
	# both riders' generators even if the test runs at a fixed frame rate.
	g.set_process(false)
	for engine in g.motors:
		engine.stop()
	var stopped := Time.get_ticks_msec()
	while Time.get_ticks_msec() - stopped < 250:
		await process_frame
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ghost_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(drag_path))
	await create_timer(.35).timeout
	print("Replay: %d checks, %d failures" % [checks, fails])
	quit(1 if fails else 0)
