extends RefCounted
# Record the final displayed pose after suspension, rider IK, and crash
# overrides. Playback borrows only the visual transforms while physics is paused.
const Keys = preload("res://src/input/controls.gd")
var history := preload("res://src/camera/ReplayHistory.cs").new()
var live: bool:
	get: return history.Open
const Particles = preload("res://src/rendering/effects/ReplayParticles.cs")
var live_spray: Particles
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
	history.Reset()
	live_spray = null
	spray_frame = -1
	original.clear()


func discontinuity():
	history.Cut()


# Banks and ejecta are one shared world plus one emitter per rider.
# Save render samples only. Playback never advances the terrain or wheels.
func spray_snapshot(game, particles: Particles = null) -> Particles:
	if not game.get("slough"):
		return null
	if not particles:
		particles = Particles.new()
	var bank = game.slough
	particles.Capture(bank.core_frame, bank.dust_frame, bank.grit_frame, game.plumes)
	return particles


func display_spray(game, particles: Particles):
	if particles:
		var bank = game.slough
		particles.Display(bank.core, bank.dust, bank.grit, game.plumes)


func record(game):
	var time: float = game.sand.clock
	if history.Due(time):
		history.Record(time, game.rigs, spray_snapshot(game, history.ParticleBuffer()),
			game.hunt.snapshot() if game.get("hunt") else [],
			game.life.last_frame if game.get("life") else [])


func open(game, id: int):
	if game.views.is_empty():
		return
	if history.Count == 0:
		record(game)
	pad = id
	focus = 0
	history.CaptureLive()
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
	playing = history.Count > 2
	cursor = history.First
	yaw = .68
	elevation = .25
	radius = 6.8
	speed = .5
	clean = false
	update(game, 0.)


func close(game):
	if live:
		history.RestoreLive()
		for i in game.cameras.size():
			var cam = game.cameras[i]
			cam.transform = original[i][0]
			cam.fov = original[i][1]
			cam.cull_mask = original[i][2]
		game.hunt.show(game,game.hunt.snapshot())
		if game.life:
			game.life.display(game.life.last_frame)
		display_spray(game, live_spray)
		live_spray = null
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
		if cursor >= history.Last:
			cursor = history.First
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
	if not live or history.Count == 0:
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
		cursor + dt * (speed if playing else 4. * skip), history.First, history.Last
	)
	if cursor >= history.Last:
		playing = false
	var sample: int = history.Seek(cursor)
	if sample != spray_frame:
		game.hunt.show(game, history.Hunt(sample))
		if game.life:
			game.life.display(history.Life(sample))
		display_spray(game, history.Spray(sample))
		spray_frame = sample
	var center: Vector3 = history.Focus(focus) + Vector3.UP * .22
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
