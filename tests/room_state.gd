extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var FriendPoseApi = load("res://src/network/FriendPose.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RoomCampApi = load("res://src/network/RoomCamp.cs")
static var RoomSandApi = load("res://src/simulation/multiplayer/RoomSand.cs")

const Game = preload("res://src/main.tscn")
const Group = preload("res://src/network/RoomRide.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Lobby = preload("res://src/ui/FriendLobby.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


func expect(value: bool, label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ", label)


func _initialize():
	run.call_deferred()


func notices():
	for text in ['{"you":1}', '{"you":1,"world":"not-hex!!!!!","name":"One","code":"0001","public":false}', '{"roster":[[1]]}', '{"roster":[[1,0],[2,0]]}', '{"strap":[1]}', '{"rides":[["0001"]]}', '{"rides":[["0001","Title",11]]}']:
		var link = preload("res://src/network/RoomLink.cs").new()
		link.phase = "browse" if "rides" in text else "connecting"
		if "strap" in text or "roster" in text: link.you = 1
		link._notice(text)
		expect(link.phase == "" and link.reason != "" and link.directory.is_empty() and link.seats.is_empty(), "reject malformed room message " + text)
	var entering = preload("res://src/network/RoomLink.cs").new()
	entering.phase = "connecting"
	entering._notice('{"rides":[["0001","Title",1]]}')
	expect(entering.phase == "connecting" and entering.reason == "", "a list that arrives late does not end the ride")


func paused_edits():
	var sand = RoomSandApi.new()
	sand.soil.Limits(2,5,1000000)
	var revision: int = sand.revision
	for n in 40:
		sand.add(Vector2i(n * spec.SandTile,0),-.1,.4,false)
	expect(sand.dirty.size() <= 5 and sand.revision > revision, "eviction bounds paused invalidations and forces a full refresh")


func browser():
	var lobby := Lobby.new()
	lobby.addresses = [spec.FriendLobbyInternet, spec.FriendLobbyDirect]
	expect(lobby.press("ok") == "host", "code-only by default")
	lobby.press("up")
	lobby.press("right")
	expect(lobby.zone == spec.PlaceIds[1] and lobby.press("ok") == "start", "drop zone opens the map without hosting")
	lobby.press("up")
	expect(lobby.press("ok") == "public", "public is opt-in")
	lobby.press("up")
	expect(lobby.press("ok") == "browse", "browse from controller")
	lobby.state = "browse"
	lobby.refresh([["0302","Cloud Fox",1],["1222","Red Gulch",10]],true)
	lobby.press("down")
	expect(lobby.press("ok") == "" and lobby.message.contains("full"), "full ride blocked")
	lobby.refresh([["0302","Cloud Fox",1]],true)
	expect(lobby.press("ok") == "", "closed selection does not open another ride")
	lobby.press("down")
	expect(lobby.press("ok") == "join" and lobby.code == "0302", "browser preserves zero")
	expect(lobby.press("back") == "stop", "back closes subscription")


func packet(group, id: int, position: Vector2, model: int) -> PackedByteArray:
	var m = MachineApi.Create(group.ground, model)
	m.spawn(position)
	var data := PackedByteArray([id,0,model,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
	data.append_array(FriendPoseApi.encode(m))
	data.append_array(group.room.revisions())
	data.resize(data.size()+22)
	return data


func full_room_sand():
	var sand = RoomSandApi.new()
	var hits := []
	var frame := PackedByteArray()
	frame.resize(18 + 16 * spec.RideSandStride)
	frame.fill(0)
	for tick in 4:
		frame[14 + tick] = 4
		for wheel in 4:
			var i = 18 + (tick * 4 + wheel) * spec.RideSandStride
			frame.encode_float(i, 2. * tick + wheel)
			frame[i + 12] = 70
			frame[i + 13] = 125
	for step in 120:
		if step % 4 == 0:
			for peer in 9:
				sand.receive(frame, 18, Vector3.ZERO)
		sand.drain_contacts(Vector3.ZERO)
		hits.append_array(Array(sand.contacts.AppliedX()))
	expect(sand.backlog <= 12, "nine fully loaded vehicles cannot create a growing backlog")
	var complete := hits.size() > 0
	for index in range(0, hits.size(), 4):
		var first: float = hits[index]
		complete = complete and hits.slice(index, index + 4) == [first, first + 1., first + 2., first + 3.]
	expect(complete and hits.count(9.) > hits.count(0.), "busy room keeps all four tracks of the latest sweep")


func save_camp(g):
	g.store_path = "res://build/camp-%d.cfg" % OS.get_process_id()
	var path := ProjectSettings.globalize_path(RoomCampApi.location(g))
	var store = preload("res://src/storage/TrailStore.cs").Create(path)
	var camp = g.session.camp
	var before: float = g.sand.clock
	g.sand.clock = 100.
	expect(camp.save(g), "first camp saved")
	DirAccess.make_dir_absolute(path + ".part")
	g.sand.clock = 200.
	expect(not camp.save(g), "failed camp settings publication")
	DirAccess.remove_absolute(path + ".part")
	var check = RoomSandApi.new()
	expect(store.restore(check) and check.clock == 100., "camp keeps matching ground after failed save")
	expect(absf(store.marks[0][2] - g.riders[0].p.y) < .01, "and the height of its start")
	expect(camp.save(g), "publish second camp")
	var original: PackedByteArray = g.session.room.world
	var changed := original.duplicate()
	changed[5] = 3
	g.session.room.world = changed
	g.sand.clock = 300.
	expect(camp.save(g) and RoomCampApi.read_world(g) == changed, "publish new world and archive together")
	g.session.room.world = original
	FileAccess.open(path, FileAccess.WRITE).close()
	var backup := ConfigFile.new()
	backup.load(path + ".bak")
	var slot: int = backup.get_value("camp","world").decode_u32(0)
	expect(RoomCampApi.read_world(g) == original and store.restore(check, slot) and check.clock == 200., "backup has matching settings and terrain")
	expect(DirAccess.get_files_at(store.directory).size() == 2, "keep only live and backup camps")
	for name in DirAccess.get_files_at(store.directory):
		DirAccess.remove_absolute(store.directory.path_join(name))
	DirAccess.remove_absolute(store.directory)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".bak")
	g.sand.clock = before


func restored_cuts(g):
	var host = RoomCampApi.new()
	var guest = RoomCampApi.new()
	var source = RoomSandApi.new()
	# Deep dune sand near the ride.
	var key := Vector2i(278, -146)
	var cell = key * spec.SandTile + Vector2i(10, 25)
	source.add(cell, -16., .72, false)
	source.add(cell + Vector2i.RIGHT, 3.5, 0., false)
	host.saved[key] = true
	source.add(cell + Vector2i.DOWN, -.025, 0., false)
	host.reopen = true
	g.riders[0].spawn(Vector2(1375., -740.))
	var session := Group.new()
	session.ground = source
	var peer := preload("res://src/network/RoomRider.cs").new()
	peer.model = g.riders[0]
	session.peers[2] = peer
	var room = g.session.room
	room.you = 2
	var packet: PackedByteArray = host.extend(session, PackedByteArray())
	expect(packet == host.extend(session, PackedByteArray()), "full queue cannot skip an unsent chunk")
	host.queued(packet) # Lose this chunk in transit.
	for chunk in 2 * spec.RoomCampLimit:
		packet = host.extend(session, PackedByteArray())
		if packet.size() != spec.RoomCampSize:
			break
		host.queued(packet)
		guest.receive(g, 1, packet)
		if guest.saved.has(key):
			break
	expect(guest.saved.has(key), "deep camp patch fits the existing room budget")
	expect(absf(g.sand.pixel(cell.x, cell.y) + 16.) < .01, "reopened camp keeps deep floor")
	expect(absf(g.sand.pixel(cell.x + 1, cell.y) - 3.5) < .01, "reopened camp keeps high bank")
	expect(absf(g.sand.pixel(cell.x, cell.y + 1) + .025) < .001, "small ruts next to deep cuts retain precision")
	if guest.saved.has(key):
		expect(g.sand.packing[key].get_pixel(10, 25).r > .65, "reopened floor retains compaction")
	# A non-finite height cannot change any of the recipient's terrain.
	var raw := PackedByteArray()
	raw.resize(24 * 24 * 3)
	raw.encode_half(0, NAN)
	var bad := raw.compress(FileAccess.COMPRESSION_ZSTD)
	packet.resize(spec.RoomCampSize)
	packet.encode_u16(42, 2)
	packet.encode_s16(44, key.x + 1)
	packet.encode_s16(46, key.y)
	packet[49] = spec.RoomCampCodec
	packet[50] = 24
	packet[51] = spec.RoomCampWide
	packet.encode_u16(52, bad.size())
	for i in bad.size():
		packet[56+i] = bad[i]
	guest.receive(g, 1, packet)
	expect(not g.sand.tiles.has(key + Vector2i.RIGHT), "reject non-finite camp data before installing a patch")
	room.you = 1


func rider_marks(g):
	var m = g.riders[0]
	var clean := true
	for far in [false, true]:
		m.spawn(Vector2.ZERO)
		m.physics.Crash(Vector3(11.,0.,0.),Vector3.ZERO)
		g._falls(g.riders, DT)
		if far:
			m.p.x += 30.
		for tick in 150:
			if not far:
				for i in 4:
					var p := Vector3(i,0.,1.)
					g.sand.imprint(p,p+Vector3.BACK*.05,.22,.5,1.,DT)
			g._falls(g.riders,DT)
			var bytes: int = g.sand.stream.Drain(8).size()
			clean = clean and bytes == (0 if far else 4*spec.RideSandStride)
		expect(g.falls[0].Contacts > 0 and clean, "thrown rider respects room sweep count and range")
		g.clear_fall(0)
	m.spawn(Vector2.ZERO)


func thrown(g, room):
	for id in [3, 4]:
		var peer = room.peers[id]
		var frame := packet(room, id, Vector2(id * 9., 0.), id)
		frame.encode_u32(frame.size() - 22, 4)
		frame[13] = 114
		frame.resize(frame.size()+30)
		frame.encode_half(frame.size()-32,9.)
		frame.encode_float(54, 1.)
		room._frame(g, frame)
		expect(peer.model.physics.CrashVelocity.x==9. and peer.model.v.x==1.,"owner launch differs from the rolling machine")
		peer.present(g, DT, 30., false, 0)
		var before: Vector3 = peer.rig.joints.Helmet.global_position
		for tick in 90:
			room.step_peers(g, DT)
			peer.present(g, DT, 30., false, 0)
		expect(peer.rig.pilot.top_level == (id == 3), "only an uncaged room rider is thrown")
		if id == 3:
			expect(peer.rig.joints.Helmet.global_position.x > before.x + 2., "rider carries incoming motion")
		expect(room.ground.stream.Drain(8).is_empty(), "a remote fall never writes local contacts")
		var stale := frame.duplicate()
		frame[13] = 0
		frame[12] += 1
		frame.encode_u32(frame.size() - 52, 8)
		room._frame(g, frame)
		room._frame(g, stale)
		expect(peer.epoch == 1 and peer.model.disabled == 0., "late pose cannot undo a respawn")
		room.step_peers(g, DT)
		peer.present(g, DT, 30., false, 0)
		expect(not peer.rig.pilot.top_level, "reset takes the rider back to the machine")


func run():
	full_room_sand()
	notices()
	paused_edits()
	browser()
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	var offline = g.sand
	var room := Group.new()
	g.session = room
	g.menu_pad = -2
	room.room.hosting = true
	room.room._notice('{"you":1,"world":"000000000000","code":"0032","name":"Red Gulch","public":false}')
	room.room._notice('{"roster":[[1,0]]}')
	room.tick(g, 1.0 / 60.0)
	expect(g.mode == spec.RideGameModeRide and room.playing and room.ground != offline, "solo creator rides immediately")
	expect(g.inside_area(Vector2(3000.,0.)) and g.inside_area(Vector2(-2165.,1514.)) and g.inside_area(Vector2(1999.,-2202.)), "the whole island shares a room")
	expect(not g.inside_area(Vector2(30720.,0.)) and not g.inside_area(Vector2(NAN,0.)), "reject points beyond the riding area")
	save_camp(g)
	var local: Machine = g.riders[0]
	local.p.x = 4100.
	local.v.x = 25.
	g.boundary(local)
	expect(local.p.x == 4100. and local.v.x == 25., "old compact edge is open online")
	local.p.x = 30725.
	g.boundary(local)
	expect(local.p.x <= 30720. and local.v.x < 0., "far edge contains a moving rider")
	# Put the edge on a high dune and come from the low ground beyond it.
	var dune: Vector2 = spec.PlaceAt(spec.PlaceIds[1])
	var middle: Vector2 = g.area_center
	g.area_center = dune - Vector2(30720., 0.)
	local.p = Vector3(dune.x + 400., -20., dune.y)
	g.boundary(local)
	expect(absf(local.p.x - dune.x) < .01 and local.p.y >= g.sand.height(local.p.x, local.p.z), "a machine moved to the edge stands on the ground")
	g.area_center = middle
	local.spawn(Vector2.ZERO)
	for i in range(2,12):
		if i < 11:
			room.room.seats[i] = i-1
		var frame := packet(room,i,Vector2(i * 9.,0.), i%6)
		expect(frame.size() == (348 if i%6 == 0 else 492), "fixed frame length")
		room.room.incoming.append(frame)
	room.tick(g, 1.0 / 60.0)
	expect(room.peers.size() == 9 and not room.peers.has(11), "ten total, reject unknown sender")
	g.cameras.append(preload("res://src/camera/ChaseCamera.cs").new())
	var speaker = room.peers[3]
	speaker.seen = Time.get_ticks_msec()
	speaker.present(g, DT, 30., true, 0)
	expect(speaker.motor != null, "fresh room pose sounds nearby")
	speaker.seen -= 401
	speaker.present(g, DT, 30., true, 0)
	expect(speaker.motor == null, "stalled room pose stops its engine")
	g.cameras.pop_back().free()
	thrown(g, room)
	rider_marks(g)
	var first: Machine = room.peers[2].model
	var original = first.p
	var bad := packet(room,2,Vector2(19.,0.),2)
	bad.encode_float(26,NAN)
	room.room.incoming.append(bad)
	room.tick(g, 1.0 / 60.0)
	expect(first.p == original, "reject invalid pose before applying")
	var old := packet(room, 2, Vector2(19., 0.), 2)
	old.encode_u32(18, spec.FriendPosePreviousMagic | 2)
	room._frame(g, old)
	expect(room.warned_version and first.p == original, "warn once and ignore incompatible riders")
	# The relay replays recent terrain with sender zero, including after a
	# rider has left. Reuse a valid sweep so the header is the only difference.
	var bed = room.ground
	bed.imprint(Vector3(19., 0., .08), Vector3(19., 0., 0.), .23, 1., 0., DT)
	old[0] = 0
	old[14] = 1
	old.append_array(bed.stream.Drain(4))
	room._frame(g, old)
	expect(bed.backlog == 0, "previous sand solver cannot replay into this room")
	old.encode_u32(18, spec.FriendPoseMagic | 2)
	room._frame(g, old)
	expect(bed.backlog == 1, "current sweep accepted from room history")
	# A slow machine takes longer to get here than a position stays fresh.
	room.peers[2].seen = Time.get_ticks_msec()
	expect(room.teleport(g,2) and local.p.distance_to(first.p) >= 6., "clear arrival")
	# A hill lies over the tunnel. Whoever is below is joined below.
	var way: PackedVector2Array = preload("res://tests/PassageFixture.cs").new().Way("lava", 0, 0., false)
	var pose: Vector3 = first.p
	var bore := way[way.size() / 2]
	var on := way[way.size() / 2 + 1] - bore
	first.spawn(bore, atan2(on.x, on.y), -100.)
	expect(room.teleport(g,2) and absf(local.p.y - first.p.y) < 3. and g.sand.height(local.p.x, local.p.z) > local.p.y + 5., "arrival in a tunnel")
	first.p = pose
	room.room.seats.erase(2)
	room.room.seats[12] = 1
	room.target = 2
	room.room.incoming.append(packet(room,12,Vector2(34.,25.),5))
	room.room.incoming.append(packet(room,2,Vector2(31.,21.),1))
	room.tick(g, 1.0 / 60.0)
	expect(room.target == 0 and not room.teleport(g,2), "disconnect invalidates target")
	expect(room.peers.size() == 9 and room.peers.has(12) and not room.peers.has(2), "seat reuse cannot revive old rider")
	for i in 8:
		g.advance(DT, [[1.,0.,0.,0.,0.,false]])
	expect(room.ground.contacts.CutBytes == 0 and room.ground.ticks == 8, "one frame per four local ticks")
	room.rally.extra.names[15] = "Scout"
	room.rally.extra.pins[15] = Vector2.ZERO
	room.rally.liveries[15] = 1
	room.room.seats = {1:0}
	room.tick(g, 1.0 / 60.0)
	expect(room.rally.extra.names.is_empty() and room.rally.extra.pins.is_empty() and room.rally.liveries.is_empty(), "departure clears beacon-only entries")
	expect(room.peers.is_empty() and room.playing, "keep riding when everyone leaves")
	restored_cuts(g)
	g.garage()
	expect(g.sand == offline and not g.session.playing, "offline terrain restored")
	g.free()
	print("Room state: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
