extends RefCounted
# Record the final displayed pose after suspension, rider IK, and crash
# overrides. Playback borrows only the visual transforms while physics is paused.
const Keys = preload("res://src/controls.gd")
const WINDOW := 12.
const RATE := 30.
var nodes := []
var frames := []
var index := []
var live := []
var live_spray := []
var spray_frame := -1
var original := []
var focus := 0
var cursor := 0.
var yaw := 0.
var elevation := .25
var radius := 6.8
var playing := true
var pad := Keys.LEFT
var clean := false
var speed := .5
var taking := false
var last_photo := ""


func reset():
	nodes.clear()
	frames.clear()
	index.clear()
	live.clear()
	live_spray.clear()
	spray_frame = -1
	original.clear()


func discontinuity():
	frames.clear()


# A detached pilot stores a world transform while a mounted pilot uses
# chassis space. Record both in parent space so a rewind can cross release
# and reattachment. The exact live transforms are kept separately on open.
func snapshot(relative := true) -> Array:
	var frame := []
	for obj in nodes:
		var pose: Transform3D = obj.transform
		if relative and obj.top_level:
			pose = obj.get_parent().global_transform.affine_inverse() * pose
		frame.append(pose)
	return frame


func display_pose(a: int, b: int, blend: float):
	# The traversal visits parents first, so detached nodes can reconstruct
	# world space from the displayed parent without changing joint ownership.
	for k in nodes.size():
		var pose: Transform3D = frames[a][1][k]
		pose = pose.interpolate_with(frames[b][1][k], blend)
		if nodes[k].top_level:
			pose = nodes[k].get_parent().global_transform * pose
		nodes[k].transform = pose


# Banks and ejecta are one shared world plus one emitter per rider.
# Save render samples only. Playback never advances the terrain or wheels.
func spray_snapshot(game) -> Array:
	var particles := []
	if game.get("slough"):
		particles.append(game.slough.snapshot())
		for plume in game.plumes:
			particles.append(plume.snapshot())
	return particles


func display_spray(game, particles: Array):
	if particles.is_empty():
		return
	game.slough.display(particles[0])
	for i in game.plumes.size():
		game.plumes[i].display(particles[i + 1])


func record(game):
	if nodes.is_empty():
		for rig in game.rigs:
			index.append(nodes.size())
			nodes.append(rig)
			for child in rig.find_children("*", "Node3D", true, false):
				nodes.append(child)
	var time: float = game.sand.clock
	if frames and time - frames.back()[0] < 1. / RATE - .0001:
		return
	frames.append([time, snapshot(), spray_snapshot(game), game.hunt.snapshot() if game.get("hunt") else [],
		game.life.last_frame if game.get("life") else []])
	while frames.size() > 1 and time - frames[0][0] > WINDOW:
		frames.pop_front()


func open(game, id: int):
	if game.views.is_empty():
		return
	if frames.is_empty():
		record(game)
	pad = id
	focus = 0
	live = snapshot(false)
	original.clear()
	for cam in game.cameras:
		original.append([cam.transform, cam.fov, cam.cull_mask])
	live_spray = spray_snapshot(game)
	spray_frame = -1
	game.tow.visible = false
	if game.event.ghost:
		game.event.ghost.visible = false
	game.panels[1].visible = false
	game.views[1].render_target_update_mode = SubViewport.UPDATE_DISABLED
	game.panels[0].size = game.get_viewport().get_visible_rect().size
	game.views[0].size = Vector2i(game.get_window().size)
	game.cameras[0].cull_mask = 1 | 2 | 8 | 16
	playing = frames.size() > 2
	cursor = frames.front()[0]
	yaw = .68
	elevation = .25
	radius = 6.8
	speed = .5
	clean = false
	update(game, 0.)


func close(game):
	if live:
		for k in nodes.size():
			nodes[k].transform = live[k]
		live.clear()
		for i in game.cameras.size():
			var cam = game.cameras[i]
			cam.transform = original[i][0]
			cam.fov = original[i][1]
			cam.cull_mask = original[i][2]
		game.hunt.show(game,game.hunt.snapshot())
		if game.life:
			game.life.display(game.life.last_frame)
		display_spray(game, live_spray)
		live_spray.clear()
		spray_frame = -1
		game.tow.visible = game.tow.attached
		game.fields[0].sync(game.riders[0].p)
		game.fields[0].contact(game.rigs)
		game.resize()
	game.mode = game.Mode.PAUSE
	game.status_time = 0.


func press(game, cmd: String):
	if cmd in ["back", "pause"]:
		close(game)
	elif cmd == "ok":
		if cursor >= frames.back()[0]:
			cursor = frames.front()[0]
		playing = not playing
	elif cmd == "cam":
		focus = (focus + 1) % game.active
	elif cmd == "hud":
		clean = not clean
	elif cmd == "reset" and not taking:
		photo(game)
	elif cmd == "tow":
		speed = 1. if speed < 1. else .5


func photo(game):
	taking = true
	await RenderingServer.frame_post_draw
	if not is_instance_valid(game) or game.mode != game.Mode.REPLAY:
		taking = false
		return
	var directory := ProjectSettings.globalize_path(
		"res://build/060" if game.demo else "user://photos"
	)
	DirAccess.make_dir_recursive_absolute(directory)
	var file: String = directory.path_join(
		"Slipcrest-%d-%d.png" % [Time.get_unix_time_from_system(), Time.get_ticks_msec()]
	)
	var output = game.views[0].get_texture().get_image()
	var result = output.save_png(file)
	last_photo = file if result == OK else ""
	taking = false
	game.notify_user("Photo saved  •  Slipcrest / photos" if result == OK else "Photo unavailable")


func update(game, dt: float):
	if not live or frames.is_empty():
		return
	var orbit := Vector2.ZERO
	var zoom := 0.
	var skip := 0.
	if pad < 0:
		orbit = Vector2(Keys.key(KEY_D) - Keys.key(KEY_A), Keys.key(KEY_W) - Keys.key(KEY_S))
		zoom = Keys.key(KEY_E) - Keys.key(KEY_Q)
		skip = Keys.key(KEY_RIGHT) - Keys.key(KEY_LEFT)
	else:
		orbit = Vector2(
			Keys.axis(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X)),
			-Keys.axis(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		)
		zoom = (
			Keys.axis(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT))
			- Keys.axis(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT))
		)
		skip = Keys.axis(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
	if skip != 0.:
		playing = false
	cursor = clampf(
		cursor + dt * (speed if playing else 4. * skip), frames.front()[0], frames.back()[0]
	)
	if cursor >= frames.back()[0]:
		playing = false
	var b := frames.size() - 1
	while b > 1 and frames[b - 1][0] > cursor:
		b -= 1
	var a := maxi(0, b - 1)
	var blend := inverse_lerp(frames[a][0], frames[b][0], cursor) if a != b else 0.
	display_pose(a, b, blend)
	# A live-list index can be recycled after landing. Use the nearest
	# recorded sample, never blend unrelated grains across the screen.
	var sample := a if blend < .5 else b
	if sample != spray_frame:
		game.hunt.show(game,frames[sample][3])
		if game.life:
			game.life.display(frames[sample][4])
		display_spray(game, frames[sample][2])
		spray_frame = sample
	var body: Node3D = nodes[index[focus]]
	var center := body.position + Vector3.UP * .22
	game.fields[0].sync(center)
	game.fields[0].contact(game.rigs)
	yaw += orbit.x * dt * 2.
	elevation = clampf(elevation + orbit.y * dt, -.21, 1.45)
	radius = clampf(radius * exp(zoom * dt * 1.26), 1.6, 32.)
	var offset := Vector3(sin(yaw) * cos(elevation), sin(elevation), -cos(yaw) * cos(elevation))
	var cam = game.cameras[0]
	cam.position = center + offset * radius
	cam.position.y = maxf(cam.position.y, game.sand.height(cam.position.x, cam.position.z) + .28)
	cam.look_at(center, Vector3.UP)
	cam.fov = 40.
