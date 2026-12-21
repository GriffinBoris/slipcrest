extends RefCounted
# Local physics owns one motorcycle or car. The second machine is a remote
# rider with a visual rig and wheel contacts, never a second input device.
const Link = preload("res://src/friend_link.gd")
const Relay = preload("res://src/relay_link.gd")
const Pose = preload("res://src/friend_pose.gd")
const Machine = preload("res://src/machine.gd")
const Sand = preload("res://src/sand.gd")
var link := Link.new()
var playing := false
var remote: Machine
var original := {}
var next_send := 0
var last_pose := 0
var shown := PackedByteArray()
var next_swap := 0
var origin := Vector2.ZERO


func profile(g) -> PackedByteArray:
	var model: int = g.selection[0]
	return PackedByteArray([model] + g.builds[0][model] + g.trims[0][model])


func press(g, action: String):
	var lobby = g.lobby
	match action:
		"host":
			if not lobby.addresses or lobby.address_index >= lobby.addresses.size():
				return
			link = Relay.new() if lobby.online() else Link.new()
			if link.host(lobby.addresses[lobby.address_index], profile(g), g.world_seed,
					0 if g.site == g.MARKED else g.site, g.weather):
				lobby.code = link.invite
				lobby.state = link.phase
			lobby.message = link.reason
		"join":
			link = Relay.new() if lobby.online() else Link.new()
			if link.join(lobby.code, profile(g)):
				lobby.state = link.phase
			lobby.message = link.reason
		"cancel":
			link.stop()
			g.mode = g.Mode.GARAGE
			g.cursor = g.rows().find("Ride with friend")
		"accept":
			link.approve()
		"stop", "decline":
			link.stop()
			lobby.state = "choose"
			lobby.message = ""
			lobby.code = ""


func begin(g):
	# Start from a fresh instance of the same world. The session may never
	# write either player's garage settings, course records or offline ruts.
	g.save_stats()
	g.save_tracks()
	original = {"sand": g.sand, "selection": g.selection.duplicate()}
	for key in ["site", "world_seed", "wild", "weather", "activity", "layout", "best", "best_run", "mileage"]:
		original[key] = g.get(key)
	playing = true
	next_send = 0
	last_pose = 0
	g.world_seed = link.world.decode_u32(0)
	g.site = link.world[4]
	g.weather = link.world[5]
	g.activity = g.Events.FREE
	g.layout = 0
	g.switch_world(Sand.new(g.world_seed))
	g.wild = g.Drops.scout(g.sand)
	g.controls.slots = [g.menu_pad, g.Keys.NONE]
	origin = g.start_at(g.site)
	var offset := Vector2(2.2 if link.hosting else -2.2, 0)
	g.launch()
	g.riders[0].spawn(origin + offset)
	shown = link.theirs
	next_swap = 0
	g.create_player(1, origin - offset, 0., false, shown)
	remote = g.riders.pop_back()
	g.look_inputs.pop_back()
	if g.cameras:
		g.cameras[0].initialized = false
	g.notify_user("Connected   /   " + g.RIDES[remote.kind])


func close(g):
	link.stop()
	if not playing:
		return
	playing = false
	remote = null
	g.switch_world(original.sand)
	original.erase("sand")
	for key in original:
		g.set(key, original[key])
	original.clear()


func tick(g):
	if link.phase.is_empty():
		return
	link.poll()
	if link.phase.is_empty():
		if playing:
			var reason := link.reason
			g.garage()
			g.notify_user(reason)
		else:
			g.lobby.message = link.reason
			g.lobby.state = "choose" if link.hosting else "entry"
		return
	if not playing:
		if link.phase != "riding":
			g.lobby.state = link.phase
			g.lobby.code = link.invite
			if link.phase == "approve" or (link.phase == "starting" and g.lobby.online()):
				g.lobby.message = link.address
			else:
				g.lobby.message = ""
			return
		begin(g)
	var now := Time.get_ticks_msec()
	var idle: bool = g.mode != g.Mode.RIDE
	if now >= next_send:
		link.transmit(Pose.encode(g.riders[0]), idle)
		next_send = now + (250 if idle else 33)
	if not link.frame.is_empty():
		if link.theirs != shown:
			# Bound how often a peer can trigger a full rig and sound rebuild.
			if now < next_swap:
				link.frame = PackedByteArray()
				return
			shown = link.theirs
			next_swap = now + 1250
			remote = g.replace_player(1, remote, shown)
			last_pose = 0
			g.notify_user("Rider switched to " + g.RIDES[remote.kind])
		var stamp := last_pose > 0 and now - last_pose <= 180 and not link.paused and not idle
		if Pose.apply(remote, link.frame, .86 if stamp else 1., stamp):
			last_pose = now
		link.frame = PackedByteArray()


func render(g, dt: float):
	var distance: float = remote.p.distance_to(g.riders[0].p)
	var rig = g.rigs[1]
	rig.visible = distance < 1200.
	if rig.visible:
		rig.sync()
		rig.dust(remote.dust_load)
	var stopped := link.paused or Time.get_ticks_msec() - last_pose > 400
	if stopped:
		for wheel in remote.wheels:
			wheel.contact = false
	if distance < 180.:
		g.plumes[1].sync(remote, dt)
	var motor = g.motors[1]
	if motor.players.is_empty() and Engine.get_frames_drawn() >= g.sound_start_frame:
		motor.setup(remote.kind, -1)
	motor.mix_engine(remote, dt, g.audio_on and not stopped, .55 / (1. + distance * .09))


func hud(ui, size: Vector2):
	var m = ui.game.riders[0]
	var delta: Vector3 = remote.p - m.p
	var feet := roundi(delta.length() * ui.FEET)
	var distance := "%d FT" % feet if feet < 5280 else "%.1f MI" % (feet / 5280.)
	var dir: Vector3 = m.basis.inverse() * delta
	var bearing := Vector2(-dir.x, -dir.z).normalized()
	var label: String = ui.game.RIDES[remote.kind].to_upper() + "    /    " + distance
	if link.paused:
		label = "PAUSED    /    " + distance
	elif Time.get_ticks_msec() - last_pose > 1500:
		label = "WAITING FOR RIDER"
	var x := size.x * .5
	ui.slash(x - 168, 26, 336, 44, Color("08111bca"))
	var p := Vector2(x - 137, 48)
	ui.draw_circle(p, 15., ui.CYAN)
	if feet > 4:
		var cross := bearing.orthogonal() * 7.
		ui.draw_colored_polygon(PackedVector2Array(
			[p + bearing * 11., p - bearing * 7. + cross, p - bearing * 4., p - bearing * 7. - cross]
		), ui.INK)
	ui.txt(Vector2(x + 12, 56), label, 21, ui.CYAN, ui.DISPLAY, 1)
