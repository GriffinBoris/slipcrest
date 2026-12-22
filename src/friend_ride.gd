extends RefCounted
# Host physics always owns both vehicles. Local rider, camera and controls
# remain slot zero on either screen. The partner takes render slot one.
const Link = preload("res://src/friend_link.gd")
const Relay = preload("res://src/relay_link.gd")
const State = preload("res://src/ride_state.gd")
const Machine = preload("res://src/machine.gd")
const RideSand = preload("res://src/ride_sand.gd")
var link := Link.new()
var playing := false
var checked_version := false
var remote: Machine
var original := {}
var next_send := 0
var last_pose := 0
var shown := PackedByteArray()
var next_swap := 0
var origin := Vector2.ZERO
var controls: Array = State.REST
var commands: Array[int] = []
var serial := 0
var notice := 0
var message := 0
const Prediction = preload("res://src/prediction.gd")
var prediction := Prediction.new()
var last_impact := 0.
var last_send := -1000
var last_reset := -1000
var last_tow := -1000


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
	checked_version = false
	controls = State.REST
	commands.clear()
	serial = 0
	notice = 0
	message = 0
	prediction = Prediction.new()
	last_impact = 0.
	last_send = -1000
	last_reset = -1000
	last_tow = -1000
	next_send = 0
	last_pose = 0
	g.world_seed = link.world.decode_u32(0)
	g.site = link.world[4]
	g.weather = link.world[5]
	g.activity = g.Events.FREE
	g.layout = 0
	var terrain := new_ground(g.world_seed)
	terrain.authority = link.hosting
	g.switch_world(terrain)
	g.wild = g.Drops.scout(g.sand)
	g.controls.slots = [g.menu_pad, g.Keys.NONE]
	origin = g.start_at(g.site)
	g.launch()
	spawn_riders(g)


func new_ground(seed_value: int) -> RideSand:
	return RideSand.new(seed_value)


func spawn_riders(g):
	var offset := Vector2(2.2 if link.hosting else -2.2, 0)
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


func tick(g, dt := 1. / 60.):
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
	if not checked_version and (link.peer_release or link.received >= 65):
		checked_version = true
		if link.peer_release != link.release:
			var other := link.peer_release if link.peer_release else "older build"
			g.notify_user("You  " + link.release + "     /     Friend  " + other + "     •     Update both games")
			g.status_time = 6.
	var now := Time.get_ticks_msec()
	var idle: bool = g.mode != g.Mode.RIDE
	if link.hosting:
		if g.sand.overflow:
			link.stop("Terrain connection fell behind. Create a new ride.")
		else:
			link.soil.flush(link, g.sand, now)
	elif not link.soil.pump(g.sand, dt):
		link.stop("Terrain data interrupted. Create a new ride.")
	if link.phase.is_empty():
		_lost(g)
		return
	if not link.frame.is_empty():
		if link.theirs != shown and now >= next_swap:
			g.tow.release()
			shown = link.theirs
			next_swap = now + 1250
			remote = g.replace_player(1, remote, shown)
			prediction.reset_body()
			last_pose = 0
			g.notify_user("Rider switched to " + g.RIDES[remote.kind])
		if link.theirs == shown:
			if link.hosting:
				_request(g, link.frame, now)
			else:
				_snapshot(g, link.frame, now)
		link.frame = PackedByteArray()
	if now < next_send:
		return
	# Reserve 32 packets/s for ordered soil, 26 for poses. Guest traffic
	# goes in the opposite direction. Rate limits include menu actions.
	if not link.socket and now - last_send < (38 if link.hosting else 18):
		return
	if link.hosting:
		link.transmit(State.snapshot(pair(g), g.tow, shown, serial, notice, message, prediction.ack, g.sand.ticks), idle)
	else:
		var action: int = commands.front() if commands else 0
		var request := State.request(State.REST if idle else controls, g.air_assist, action,
			serial + int(action > 0), link.soil)
		prediction.append_history(request)
		link.transmit(request, idle)
	last_send = now
	next_send = now + (38 if link.hosting else 18)
	if link.phase.is_empty():
		_lost(g)


func _lost(g):
	var reason := link.reason
	g.garage()
	g.notify_user(reason)


func pair(g) -> Array:
	return [g.riders[0], remote]


func command(g, cmd: String):
	if cmd == "tow":
		cmd = "release" if g.tow.attached else "attach"
	if link.hosting:
		_act(g, cmd, 0)
	elif commands.size() < 8 and cmd in State.ACTIONS:
		commands.append(State.ACTIONS.find(cmd))
	next_send = 0


func announce(g, text: String):
	g.notify_user(text)
	message = maxi(0, State.MESSAGES.find(text))
	notice = (notice + 1) & 255
	next_send = 0


func _act(g, cmd: String, slot: int):
	var racers := pair(g)
	var m: Machine = racers[slot]
	match cmd:
		"attach", "release":
			if (cmd == "attach") == g.tow.attached:
				return
			if cmd == "attach" and (link.paused or g.mode != g.Mode.RIDE):
				announce(g, "Wait for the other rider to resume")
				return
			announce(g, g.tow.toggle(racers, slot))
		"reset", "restart":
			g.tow.release()
			if cmd == "restart":
				m.spawn(origin + Vector2(2.2 if slot == 0 else -2.2, 0))
			else:
				m.recover()
			g.clear_fall(slot)
			if g.cameras:
				g.cameras[slot].initialized = false
		"shift_up", "shift_down":
			m.shift(1 if cmd == "shift_up" else -1)


func _request(g, data: PackedByteArray, now: int):
	var parsed := State.controls(data)
	if not parsed:
		return
	prediction.receive(data)
	if data.size() == 16:
		controls = parsed
		remote.air_assist = bool(data[5] & 2)
	last_pose = now
	link.soil.acknowledge(g.sand, data.decode_u32(12), bool(data[7]))
	if data[6] == 0 or data.decode_u32(8) != serial + 1:
		return
	var cmd: String = State.ACTIONS[data[6]]
	serial += 1
	# A repeated input packet can only perform its one-shot action once.
	if cmd in ["reset", "restart"]:
		if now - last_reset < 250:
			return
		last_reset = now
	if cmd in ["attach", "release"]:
		if now - last_tow < 100:
			return
		last_tow = now
	_act(g, cmd, 1)
	next_send = 0


func _snapshot(g, data: PackedByteArray, now: int):
	# Ignore the old body while the host installs a requested swap.
	if data.size() < State.HEADER or data.slice(0, 10) != link.mine:
		return
	var m: Machine = g.riders[0]
	var before := m.p
	if not prediction.reconcile(pair(g), g.tow, data, last_pose > 0 and now - last_pose < 250):
		return
	if commands and data.decode_u32(10) == serial + 1:
		commands.pop_front()
		serial += 1
		if commands:
			next_send = 0
	if notice != data[14]:
		notice = data[14]
		if data[15]:
			g.notify_user(State.MESSAGES[data[15]])
	if m.p.distance_to(before) > 8. and g.cameras:
		g.cameras[0].initialized = false
	last_pose = now


func partner_input() -> Array:
	var idle := not last_pose or link.paused or Time.get_ticks_msec() - last_pose > 300
	controls = prediction.consume(remote, controls, idle)
	if idle:
		return parked_input(remote)
	return controls


func parked_input(m: Machine) -> Array:
	return State.REST if m.parked or m.v.length() < .3 else [0., 1., 0., 0., 0., false]


func render(g, dt: float):
	var distance: float = remote.p.distance_to(g.riders[0].p)
	var rig = g.rigs[1]
	rig.visible = distance < 1200.
	if rig.visible:
		rig.sync(dt)
		if g.falls[1] != null:
			g.falls[1].pose(rig)
		rig.dust(remote.dust_load)
	var stopped := link.paused or Time.get_ticks_msec() - last_pose > 400
	if stopped and not link.hosting:
		for wheel in remote.wheels:
			wheel.contact = false
	if distance < 180.:
		g.plumes[1].sync(remote, dt)
	var motor = g.motors[1]
	if motor.players.is_empty() and Engine.get_frames_drawn() >= g.sound_start_frame:
		motor.setup(remote.kind, -1)
	motor.spatial(g.riders[0],remote,g.cameras[0].basis.x,dt)
	motor.mix_engine(remote, dt, g.audio_on and not stopped, .55 / (1. + distance * .09))


func hud(ui, size: Vector2):
	var m = ui.game.riders[0]
	var delta: Vector3 = remote.p - m.p
	var feet := roundi(delta.length() * ui.FEET)
	var distance := "%d FT" % feet if feet < 5280 else "%.1f MI" % (feet / 5280.)
	var dir: Vector3 = m.basis.inverse() * delta
	var bearing := Vector2(-dir.x, -dir.z).normalized()
	var label: String = ui.game.RIDES[remote.kind].to_upper() + "    /    " + distance
	if remote.bogged and not ui.game.tow.attached:
		label = "STUCK    /    " + distance
	if link.paused:
		label = "PAUSED    /    " + distance
	elif Time.get_ticks_msec() - last_pose > 1500:
		label = "WAITING FOR RIDER"
	var game = ui.game
	if (not game.tow.attached and not m.bogged and not link.paused and not m.digging
			and m.disabled <= 0. and remote.disabled <= 0. and delta.length() <= game.tow.MAX_DISTANCE
			and maxf(m.v.length(), remote.v.length()) < game.tow.MAX_SPEED):
		ui.slash(size.x * .5 - 100, size.y - 117, 200, 42, Color("121b23d9"))
		ui.txt(Vector2(size.x * .5, size.y - 88), ui.tow_key(0) + "    ATTACH STRAP", 22, ui.PAPER, ui.DISPLAY, 1)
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
