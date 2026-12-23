extends "res://src/network/friend_ride.gd"

const Room = preload("res://src/network/room_link.gd")
const Ground = preload("res://src/simulation/multiplayer/room_sand.gd")
const Pose = preload("res://src/network/friend_pose.gd")
const Rig = preload("res://src/rendering/vehicles/rig.gd")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const Motor = preload("res://src/audio/sound.gd")
const Worm = preload("res://src/gameplay/Sandworm.cs")
const Rally = preload("res://src/gameplay/rally.gd")
var rally := Rally.new()
var markers: Node3D
var marked_round := 0
const Camp = preload("res://src/network/room_camp.gd")
var camp := Camp.new()
var worm_delay := 0.
var sent_worm := false
var room := Room.new()
var peers := {}
var riders := preload("res://src/simulation/multiplayer/RiderWorld.cs").new()
var ground: Ground
var epoch := 0
var target := 0
var partner := 0
var picking := false
var watching := 0
var restoring := false
var warned_version := false
var arrival := 0.
var launch_offset := Vector2.ZERO


class Rider:
	var model: Machine
	var build: PackedByteArray
	var epoch := -1
	var seen := 0
	var worm := []
	var worm_seen := 0
	var changed := 0
	var rig: Rig
	var spray: Spray
	var motor: Motor
	var graphics := -1
	var number := 0
	var detail_delay := 0.
	var anchors:=PackedVector3Array()
	var setup_key:=[]
	var expedition:=false

	func clear():
		if rig:
			rig.free()
			rig = null
		if spray:
			spray.free()
			spray = null
		if motor:
			motor.stop()
			motor.queue_free()
			motor = null

	func present(g, dt: float, distance: float, audible: bool, rank:=0):
		if not rig:
			rig = Rig.new()
			g.desert.add_child(rig)
			rig.setup(model, true)
			rig.paint(build[7])
			if expedition and g.session.rally.copper and g.session.rally.copper.works:
				g.session.rally.copper.works.expedition(rig)
			rig.rims(build[8])
			rig.headlights(g.weather > 0 and (g.weather != 5 or g.desert.lamp_needed))
		rig.visible = distance < 1100.
		if rig.visible:
			detail_delay -= dt
			if distance<62. or detail_delay<=0.:
				rig.sync(dt if distance<62. else 0.)
				detail_delay = .055 if distance<205. else .19
			else:
				rig.transform = Transform3D(model.basis,model.p)
			rig.dust(model.dust_load)
			if g.weather == 5:
				rig.headlights(g.desert.lamp_needed)
		if distance < 130.:
			if not spray:
				spray = Spray.new()
				g.desert.add_child(spray)
			spray.DistanceBudget(distance,rank,g.prefs.light_spray)
			spray.Sync(model.physics, model.sand.soil, model.sand.revision, dt, Time.get_ticks_msec()-seen<=220)
		elif spray:
			spray.free()
			spray = null
		if motor and (not audible or not g.audio_on):
			motor.stop()
			motor.queue_free()
			motor = null
		if audible and g.audio_on and not motor:
			motor = Motor.new()
			g.add_child(motor)
			motor.exhaust = build[9]
			motor.setup(model.kind, -1)
		if motor:
			motor.spatial(g.session.focus(g),model,g.cameras[0].basis.x,dt)
			motor.mix_engine(model, dt, audible and g.audio_on, .48 / (1. + distance * .09))


func _init():
	link = room


func press(g, action: String):
	if action in ["host","public","camp","join","browse"]:
		camp = Camp.new()
	if action == "camp":
		var world := Camp.read_world(g)
		if world.is_empty():
			g.lobby.message = "Camp save unavailable"
			return
		camp.reopen = true
		camp.profile = Camp.location(g)
		room.connect_room("RIDE %s code %s" % [Room.GAME,world.hex_encode()])
	elif action == "browse":
		room.connect_room("FIND " + Room.GAME)
	elif action in ["host", "public"]:
		var zone: int = 0 if g.site == g.MARKED else g.site
		if not room.prepare_world(profile(g), g.world_seed, zone, g.weather):
			return
		var kind := "public" if action == "public" else "code"
		room.connect_room("RIDE %s %s %s" % [Room.GAME, kind, room.world.hex_encode()])
	elif action == "join":
		if room.phase == "browse":
			room.enter(g.lobby.code)
		else:
			room.connect_room("ENTER %s %s" % [Room.GAME, g.lobby.code])
	elif action == "stop":
		room.stop()
		g.lobby.state = "choose"
		g.lobby.message = ""
		return
	else:
		super.press(g, action)
		return
	g.lobby.state = room.phase if room.phase else "choose"
	g.lobby.message = room.reason


func new_ground(seed_value: int) -> RideSand:
	ground = Ground.new(seed_value)
	if camp.reopen and not camp.restore(ground):
		camp.reopen = false
		room.stop("Camp save unreadable. Your offline tracks are safe.")
	return ground


func spawn_riders(g):
	warned_version = false
	var seat: int = room.seats[room.you]
	launch_offset = Vector2((seat % 5 - 2) * 6., -(seat / 5) * 8.)
	if camp.reopen and g.inside_area(camp.anchor):
		g.riders[0].spawn(camp.anchor, camp.heading)
	else:
		g.riders[0].spawn(origin + launch_offset)
	room.mine = profile(g)
	if g.cameras:
		g.cameras[0].initialized = false
	g.notify_user("%s    /    Code  %s" % [room.title, room.invite])


func unhook(g):
	if partner or g.tow.attached:
		room.send_text("DROP")
	g.tow.release()
	partner = 0
	remote = null


func close(g):
	for rider in peers.values():
		rider.clear()
	peers.clear()
	riders.Clear()
	if markers:
		markers.free()
		markers = null
	marked_round = 0
	rally.clear()
	picking = false
	partner = 0
	super.close(g)
	ground = null


func tick(g, _dt := 1. / 60.):
	room.poll()
	if room.recovering and not restoring:
		restoring = true
		if ground:
			ground.clear_remote()
		g.tow.release()
		partner = 0
		remote = null
		watching = 0
		picking = false
		for peer in peers.values():
			peer.clear()
		peers.clear()
		riders.Clear()
		rally.extra.pins.clear()
		rally.extra.names.clear()
		rally.liveries.clear()
		rally.clear()
		g.notify_user("Connection lost   /   Rejoining "+room.invite)
	if room.rejoined:
		restoring = false
		room.rejoined = false
		camp.reopen = false
		arrival = 1.
		epoch += 1
		g.notify_user("Reconnected   /   "+room.title)
	if not room.phase:
		if playing:
			var why := room.reason
			g.garage()
			g.notify_user(why)
		elif g.lobby.state != "choose" and room.reason:
			g.lobby.message = room.reason
			g.lobby.state = "choose"
			room.reason = ""
		return
	if room.phase == "browse":
		g.lobby.refresh(room.directory, room.arrived)
		return
	if room.phase != "riding":
		return
	if not playing:
		begin(g)
	if ground:
		ground.repair.check_roster(room.seats)
	for id in peers.keys():
		if not room.seats.has(id):
			if partner == id:
				g.tow.release()
				remote = null
				partner = 0
			peers[id].clear()
			peers.erase(id)
			riders.Remove(id)
			if watching==id:
				watching = 0
				if g.cameras:
					g.cameras[0].initialized = false
			camp.forget(id)
			rally.liveries.erase(id)
			rally.extra.names.erase(id)
			rally.extra.pins.erase(id)
			g.notify_user("Rider left    /    %d online" % room.seats.size())
	for packet in room.incoming:
		if packet is Vector2i:
			_strap(g, packet)
		else:
			_frame(g, packet)
	room.incoming.clear()
	# Never silently change a teleport target when someone disconnects.
	if target and not peers.has(target):
		target = 0


func _frame(g, data: PackedByteArray):
	var id := data.decode_u16(0)
	if id == room.you or (id and not room.seats.has(id)):
		return
	if data.size() in [Rally.SIZE + 2, Camp.SIZE + 2] and data.decode_u32(2) == Rally.MAGIC:
		rally.receive(g, id, data.slice(2, Rally.SIZE + 2))
		if data.size() == Camp.SIZE + 2:
			var beacon := data.slice(2)
			if ground and beacon[49]==ground.repair.CODE and not rally.copper:
				ground.repair.receive(g,id,beacon)
			else:
				camp.receive(g,id,beacon)
		return
	if data.size() >= 6 and Worm.IsFrame(data.size() - 2, data.decode_u32(2)):
		if id and peers.has(id):
			var owner: Rider = peers[id]
			owner.worm = Worm.Decode(data.slice(2),owner.model.p)
			owner.worm_seen = Time.get_ticks_msec()
		return
	var build := data.slice(2, 12)
	if not Link.valid_ride(build):
		return
	var end := 318 if build[0] == 0 else 462
	if data.size() < end or (data.size() - end) % Ground.STRIDE:
		return
	# A historical frame has no rider and bypasses Pose.apply. Never replay
	# its tire strokes through a different version of the sand solver.
	var header := data.decode_u32(18)
	if header != (Pose.MAGIC | build[0]):
		if id and not warned_version and header == (Pose.PREVIOUS_MAGIC | build[0]):
			warned_version = true
			g.notify_user("Rider on a different version    /    Update both games")
		return
	if not id:
		var center := Vector3(data.decode_float(26), 0., data.decode_float(34))
		if center.is_finite() and center.length() < Ground.LIMIT:
			ground.receive(data, end, center)
		return
	var rider: Rider = peers.get(id)
	var now := Time.get_ticks_msec()
	var replace := not rider or build != rider.build
	var machine: Machine
	var spec:Array=[]
	if rally.copper:
		var info:Array=rally.copper.syncs.get(id,[])
		if info and info[0]==data[12] and mini(info[1][0],5)==build[0]:
			spec=info[1]
			if rider and spec!=rider.setup_key:replace=true
		elif rider and not replace:
			spec=rider.setup_key
	# Poses arrive more often than garage settings. Wait for the first
	# matching beacon before building a rig, avoiding a visible stock vehicle
	# and a second allocation. Still process valid tire strokes in order.
	if replace and ((rally.copper and not spec) or (rider and now-rider.changed<(240 if rally.copper else 1000))):
		if data.size()>end:
			var probe:Machine=rider.model if rider else null
			if not probe or probe.kind!=build[0]:
				probe=Machine.new(ground,build[0],Array(build.slice(1,6)))
			if Pose.apply(probe,data.slice(18,end),1.,true):
				ground.receive(data,end,Vector3(data.decode_float(26),0.,data.decode_float(34)))
		return
	if replace:
		machine = Machine.new(ground, build[0], Array(build.slice(1, 6)))
		machine.manual = bool(build[6])
		if spec:
			machine.equip([spec[7],0,0,0,0,0,0,spec[8]])
			rally.copper.Drives.tune(machine,spec)
	else:
		machine = rider.model
	var old := machine.p
	var old_basis := machine.basis
	if not Pose.apply(machine, data.slice(18, end), 1.):
		return
	ground.receive(data, end, machine.p)
	if replace:
		if rider:
			if partner == id:
				unhook(g)
			rider.clear()
		else:
			g.notify_user("Rider %02d joined" % (int(room.seats[id]) + 1))
		rider = Rider.new()
		rider.setup_key=spec
		rider.expedition=not spec.is_empty() and spec[0]==6
		rider.number = id
		rider.build = build
		rider.model = machine
		rider.changed = now
		peers[id] = rider
	machine.disabled = minf(6., data[13] / 30.)
	# Terrain strokes stay at their original world coordinates. Only the
	# visual nozzle follows the smoothed hub between incoming poses.
	if rider.anchors.size()!=machine.wheels.size():
		rider.anchors.resize(machine.wheels.size())
	for i in machine.wheels.size():
		var wheel:Machine.Tire=machine.wheels[i]
		if wheel.contact:rider.anchors[i]=(wheel.hit-machine.p)*machine.basis
	var continuous := rider.epoch == data[12] and old.distance_to(machine.p) < 8.
	riders.Receive(id, now, Transform3D(machine.basis, machine.p), continuous)
	if continuous:
		machine.p = old
		machine.basis = old_basis
	elif partner == id:
		unhook(g)
	rider.epoch = data[12]
	rider.seen = now


func step_peers(g, dt: float):
	var now := Time.get_ticks_msec()
	var local: Machine = g.riders[0]
	rally.step(g, dt)
	ground.peer_count=peers.size()
	ground.drain_contacts(local.p)
	arrival = maxf(0., arrival - dt)
	var active := peers.values()
	for rider: Rider in active:
		var m := rider.model
		riders.Sync(rider.number, Transform3D(m.basis, m.p), m.v, m.spin, not m.grounded and m.disabled <= 0.)
	riders.Step(now, dt)
	for rider: Rider in active:
		var m := rider.model
		var age := (now - rider.seen) * .001
		var pose: Transform3D = riders.Pose(rider.number, Transform3D(m.basis, m.p))
		m.p = pose.origin
		m.basis = pose.basis
		for i in rider.anchors.size():
			var wheel:Machine.Tire=m.wheels[i]
			if wheel.contact:wheel.hit=m.p+m.basis*rider.anchors[i]
		if arrival <= 0. and age < .22 and not rally.held():
			local.collide(m)
	if partner and not g.tow.attached:
		unhook(g)


func freeze_motors(paused: bool):
	for rider: Rider in peers.values():
		if rider.motor:
			rider.motor.set_frozen(paused)


func finish(g):
	var m: Machine = g.riders[0]
	ground.settle(Ground.DT)
	ground.wind_near(g.riders)
	if ground.collect():
		var pose := Pose.encode(m)
		var frame := ground.packet(room.mine, pose, epoch, m.disabled)
		if pose:
			room.send_frame(frame)

	# The relay allows 40 packets/sec. Leave the 30 Hz vehicle stream intact.
	worm_delay -= Ground.DT
	if g.hunt.hunters and g.mode == g.Mode.RIDE and g.hunt.hunters[0].Age >= Worm.TrackingTime():
		if worm_delay <= 0.:
			room.send_frame(g.hunt.hunters[0].Encode())
			worm_delay = .25
			sent_worm = true
	elif sent_worm:
		stop_worm()


func stop_worm():
	if sent_worm:
		room.send_frame(Worm.new().Encode())
	sent_worm = false


func append_worms(g,poses: Array):
	var now := Time.get_ticks_msec()
	var at: Vector3 = focus(g).p
	var nearby := []
	for rider: Rider in peers.values():
		var elapsed := (now - rider.worm_seen)*.001
		if not rider.worm or elapsed > .85 or at.distance_squared_to(rider.worm[2]) > 320.*320.:
			continue
		var pose := rider.worm.duplicate()
		pose[0] += elapsed
		if pose[0] <= Worm.EndTime():
			nearby.append(pose)
	nearby.sort_custom(func(a,b): return at.distance_squared_to(a[2]) < at.distance_squared_to(b[2]))
	poses.append_array(nearby.slice(0,2))


# Reuse the race pylons without touching local event progress or records.
func _course(g):
	if rally.copper:return
	var token := rally.serial if rally.owner and rally.kind != Rally.JUMP else 0
	if marked_round == token:
		return
	marked_round = token
	if markers:
		markers.free()
		markers = null
	if token == 0:
		return
	var flags = g.Events.new()
	markers = flags
	g.desert.add_child(flags)
	flags.origin = rally.start
	if rally.kind==Rally.COURSE:
		for gate in rally.extra.flags:
			flags.course.append(gate)
	flags.course.append(rally.goal)
	if rally.race():
		flags.width = 13. if rally.kind==Rally.COURSE else 37.
		for i in flags.course.size():
			flags.add_gate(i,g.sand,i==flags.course.size()-1)
	else:
		flags.width = 13.
		for j in 4:
			flags.origin = rally.goal + Vector2.from_angle(j * PI / 4.)
			flags.add_gate(0,g.sand,false)


func render(g, dt: float):
	_course(g)
	var at: Vector3 = focus(g).p
	var near := peers.values()
	near.sort_custom(func(a,b): return a.model.p.distance_squared_to(at) < b.model.p.distance_squared_to(at))
	var created := false
	for i in near.size():
		var rider: Rider = near[i]
		var distance := rider.model.p.distance_to(at)
		if not rider.rig:
			if distance > 1100. or created:
				continue
			created = true
		rider.present(g, dt, distance, i < 2 and distance < 90., i)
		var style: int = rally.liveries.get(rider.number,0)
		if rider.rig and rider.graphics != style:
			rider.graphics = style
			rider.rig.graphics(style)


func _strap(g, ends: Vector2i):
	if not ends.y:
		if ends.x == room.you or ends.x == partner:
			g.tow.release()
			partner = 0
			remote = null
		return
	if room.you not in [ends.x, ends.y]:
		return
	var id := ends.y if ends.x == room.you else ends.x
	if not peers.has(id):
		room.send_text("DROP")
		return
	remote = peers[id].model
	partner = id
	if not g.tow.attached:
		var msg: String = g.tow.toggle(pair(g), 0)
		if not g.tow.attached:
			unhook(g)
		g.notify_user(msg)


func command(g, cmd: String):
	var m: Machine = g.riders[0]
	match cmd:
		"shift_up", "shift_down":
			m.shift(1 if cmd == "shift_up" else -1)
		"restart", "reset":
			unhook(g)
			if cmd == "restart":
				m.spawn(origin + launch_offset)
			else:
				m.recover()
			discontinuity(g)
		"tow":
			if partner:
				unhook(g)
				g.notify_user("Tow strap released")
				return
			var best := INF
			var id := 0
			for key in peers:
				var distance := m.p.distance_to(peers[key].model.p)
				if distance < best:
					best = distance
					id = key
			if not id or best > g.tow.MAX_DISTANCE:
				g.notify_user("Move within 30 ft of a rider")
				return
			var msg: String = g.tow.toggle([m, peers[id].model], 0)
			if g.tow.attached:
				g.tow.release()
				room.send_text("TOW " + str(id))
			else:
				g.notify_user(msg)


func discontinuity(g):
	rally.interrupted(g)
	g.hunt.reset(0)
	epoch += 1
	arrival = .65
	g.clear_fall(0)
	if g.cameras:
		g.cameras[0].initialized = false


func focus(g):
	return peers[watching].model if watching and peers.has(watching) else g.riders[0]


func pick(g, cmd: String):
	var ids := peers.keys()
	ids.sort()
	if cmd in ["pause", "back"]:
		picking = false
	elif ids and cmd in ["up", "down"]:
		if target == 0:
			target = ids.front() if cmd == "down" else ids.back()
		else:
			target = ids[posmod(ids.find(target) + (1 if cmd == "down" else -1), ids.size())]
	elif cmd=="cam" and target and peers.has(target):
		if rally.playing or partner:
			g.notify_user("Leave the challenge or tow to spectate")
			return
		watching = target
		picking = false
		if g.cameras:
			g.cameras[0].initialized = false
		g.resume()
	elif cmd == "ok" and target and peers.has(target):
		teleport(g, target)


func teleport(g, id: int) -> bool:
	if not peers.has(id) or Time.get_ticks_msec() - peers[id].seen > 1400:
		g.notify_user("Waiting for a rider position")
		return false
	var other: Machine = peers[id].model
	var yaw := atan2(other.basis.z.x, other.basis.z.z)
	for i in 24:
		var angle := yaw + (i % 8) * PI * .25
		var p := Vector2(other.p.x, other.p.z) - Vector2(sin(angle), cos(angle)) * (8. + 5. * (i / 8))
		if ground.normal(p.x, p.y, 1.).y < .85 or not g.inside_area(p):
			continue
		var clear := true
		for rider in peers.values():
			if p.distance_to(Vector2(rider.model.p.x,rider.model.p.z)) < 6.:
				clear = false
				break
		if clear:
			unhook(g)
			g.riders[0].spawn(p, yaw)
			discontinuity(g)
			picking = false
			g.resume()
			return true
	g.notify_user("No clear ground nearby. Try again.")
	return false


func hud(ui, size: Vector2):
	if watching:
		ui.txt(Vector2(size.x*.5,size.y-63.),"WATCHING   /   "+rally.extra.name_for(room,watching)+"      •      PAUSE TO RETURN",28,ui.YELLOW,ui.DISPLAY,1,4)
	rally.draw(ui,size)
	ui.room_plate(size,room)
	var camera: Camera3D = ui.game.cameras[0]
	# Keep rider labels clear of objectives and the standings, even in a full room.
	var occupied: Array[Rect2] = []
	if rally.owner:
		var rows := rally.roster.size() if rally.phase == rally.RESULTS else mini(3,rally.roster.size())
		occupied.append(Rect2(size.x-345,88,345,110+30*rows))
		occupied.append(Rect2(size.x*.5-268,80,536,190))
	for id in peers:
		var m: Machine = peers[id].model
		var point := m.p + Vector3.UP * 2.2
		if not camera.is_position_in_frustum(point) or point.distance_to(camera.global_position) > 190.:
			continue
		var at := camera.unproject_position(point) * size / camera.get_viewport().get_visible_rect().size
		var rect := Rect2(at - Vector2(61., 15.), Vector2(122., 30.))
		if at.y < 190. or at.y > size.y - 205. or at.x < 64. or at.x > size.x - 64.:
			continue
		if occupied.any(func(r): return rect.intersects(r)):
			continue
		occupied.append(rect)
		ui.box(rect.position.x, rect.position.y, 122., 30., Color("0b121bd4"))
		var name := rally.extra.name_for(room,id)
		ui.txt(at + Vector2(0., 8.), name, ui.fit(name,ui.DISPLAY,19,114.), ui.CYAN, ui.DISPLAY, 1)
