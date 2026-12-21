extends SceneTree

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


func run():
	g = load("res://src/main.tscn").instantiate()
	g.demo = true
	g.event_profile = "res://build/060/render-test.cfg"
	root.add_child(g)
	g.activity = g.Events.CLIMB
	g.selection = [4, 5]
	g.weather = 4
	act("Ride")
	for n in 1500:
		g.advance(DT, [GO])
		if n % 24 == 0:
			await process_frame
	expect(g.event.ended and g.event.fresh_best, "record first climb")
	var ghost_path: String = g.event.ghost_path(g.event_profile)
	g.press(-2, "reset")
	for n in 924:
		g.advance(DT, [GO if n > 390 else HOLD])
		if n % 4 == 0:
			await process_frame
	await snap("ghost")
	expect(
		g.event.ghost and g.event.ghost.visible and g.event.ghost_samples.size() > 40,
		"ghost appears on second climb"
	)
	g.pause_ride()
	var before: Transform3D = g.rigs[0].transform
	var clock: float = g.sand.clock
	act("Replay / Photo")
	g.replay.playing = false
	g.replay.cursor = 2.12
	await snap("rewind")
	var rewind: Transform3D = g.rigs[0].transform
	g.replay.cursor = 3.10
	await next_frame()
	g.replay.cursor = 2.12
	await next_frame()
	expect(g.rigs[0].transform == rewind and rewind != before, "backward seek")
	g.press(-2, "reset")
	await next_frame()
	expect(FileAccess.file_exists(g.replay.last_photo), "saved a clean PNG")
	g.press(-2, "back")
	expect(g.rigs[0].transform == before and g.sand.clock == clock, "restore live solo pose")
	act("Garage")
	act("Workshop")
	act("Walk around")
	await snap("walk")
	g.press(-2, "back")
	act("Done")
	g.layout = 2
	g.weather = 0
	g.activity = g.Events.DRAG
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
	act("Replay / Photo")
	g.press(-3, "cam")
	g.replay.cursor = g.replay.frames.back()[0] - .4
	await snap("truck-scrub")
	expect(g.replay.focus == 1 and not g.panels[1].visible, "full-screen second rider replay")
	g.press(-2, "back")
	expect(g.panels[1].visible and g.layout == 2, "restore both views")
	var drag_path: String = g.event.ghost_path(g.event_profile)
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ghost_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(drag_path))
	await create_timer(.35).timeout
	print("Replay: %d checks, %d failures" % [checks, fails])
	quit(1 if fails else 0)
