extends SceneTree

const Game = preload("res://src/main.tscn")
const Group = preload("res://src/room_ride.gd")
const Pose = preload("res://src/friend_pose.gd")
const Machine = preload("res://src/machine.gd")
const Lobby = preload("res://src/friend_lobby.gd")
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


func browser():
	var lobby := Lobby.new()
	lobby.addresses = [Lobby.INTERNET, Lobby.DIRECT]
	expect(lobby.press("ok") == "host", "code-only by default")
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
	var m := Machine.new(group.ground, model)
	m.spawn(position)
	var data := PackedByteArray([id,0,model,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
	data.append_array(Pose.encode(m))
	return data


class ContactProbe extends "res://src/room_sand.gd":
	var hits := []

	func _cut(data: PackedByteArray, offset: int) -> Vector3:
		hits.append(data.decode_float(offset))
		return Vector3.ZERO


func full_room_sand():
	var sand := ContactProbe.new(0)
	var frame := PackedByteArray()
	frame.resize(18 + 16 * sand.STRIDE)
	frame.fill(0)
	for tick in 4:
		frame[14 + tick] = 4
		for wheel in 4:
			var i := 18 + (tick * 4 + wheel) * sand.STRIDE
			frame.encode_float(i, 2. * tick + wheel)
			frame[i + 12] = 70
			frame[i + 13] = 125
	for step in 120:
		if step % 4 == 0:
			for peer in 9:
				sand.receive(frame, 18, Vector3.ZERO)
		sand.drain_contacts(Vector3.ZERO)
	expect(sand.strokes.size() <= 12, "nine fully loaded vehicles cannot create a growing backlog")
	var complete := sand.hits.size() > 0
	for index in range(0, sand.hits.size(), 4):
		var first: float = sand.hits[index]
		complete = complete and sand.hits.slice(index, index + 4) == [first, first + 1., first + 2., first + 3.]
	expect(complete and sand.hits.count(9.) > sand.hits.count(0.), "busy room keeps all four tracks of the latest sweep")


func restored_cuts(g):
	var host := Group.Camp.new()
	var guest := Group.Camp.new()
	var source := Group.Ground.new(0)
	var key := Vector2i(3, 2)
	var cell := key * source.TILE + Vector2i(10, 25)
	source.add(cell, -16., .72, false)
	source.add(cell + Vector2i.RIGHT, 3.5, 0., false)
	source.add(cell + Vector2i.DOWN, -.025, 0., false)
	host.saved[key] = [source.encoded_patch(key), source.patch_bytes(key)]
	host.reopen = true
	g.riders[0].spawn(Vector2.ZERO)
	var session := {"peers": {2: {"model": g.riders[0]}}}
	var room = g.session.room
	room.you = 2
	var packet := PackedByteArray()
	for chunk in Group.Camp.LIMIT:
		host.extend(session, packet)
		if packet.size() != Group.Camp.SIZE:
			break
		guest.receive(g, 1, packet)
		if not host.outgoing:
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
	packet.resize(Group.Camp.SIZE)
	packet.encode_u16(42, 2)
	packet.encode_s16(44, key.x + 1)
	packet.encode_s16(46, key.y)
	packet[49] = Group.Camp.CODEC
	packet[50] = 24
	packet[51] = Group.Camp.WIDE
	packet.encode_u16(52, bad.size())
	for i in bad.size():
		packet[56+i] = bad[i]
	guest.receive(g, 1, packet)
	expect(not g.sand.tiles.has(key + Vector2i.RIGHT), "reject non-finite camp data before installing a patch")
	room.you = 1


func run():
	full_room_sand()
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
	room.tick(g)
	expect(g.mode == g.Mode.RIDE and room.playing and room.ground != offline, "solo creator rides immediately")
	expect(g.inside_area(Vector2(4000., 300.)) and not g.inside_area(Vector2(4200.,0.)), "half-width district")
	var local: Machine = g.riders[0]
	local.p.x = 4100.
	local.v.x = 25.
	g.boundary(local)
	expect(local.p.x <= 4096. and local.v.x < 0., "edge contains a moving rider")
	local.spawn(Vector2.ZERO)
	for i in range(2,12):
		if i < 11:
			room.room.seats[i] = i-1
		var frame := packet(room,i,Vector2(i * 9.,0.), i%6)
		expect(frame.size() == (318 if i%6 == 0 else 462), "fixed frame length")
		room.room.incoming.append(frame)
	room.tick(g)
	expect(room.peers.size() == 9 and not room.peers.has(11), "ten total, reject unknown sender")
	var first: Machine = room.peers[2].model
	var original := first.p
	var bad := packet(room,2,Vector2(19.,0.),2)
	bad.encode_float(26,NAN)
	room.room.incoming.append(bad)
	room.tick(g)
	expect(first.p == original, "reject invalid pose before applying")
	var old := packet(room, 2, Vector2(19., 0.), 2)
	old.encode_u32(18, Pose.PREVIOUS_MAGIC | 2)
	room._frame(g, old)
	expect(room.warned_version and first.p == original, "warn once and ignore incompatible riders")
	# The relay replays recent terrain with sender zero, including after a
	# rider has left. Reuse a valid sweep so the header is the only difference.
	var bed = room.ground
	bed.imprint(Vector3(19., 0., .08), Vector3(19., 0., 0.), .23, 1., 0., DT)
	old[0] = 0
	old[14] = 1
	old.append_array(bed.pending)
	bed.pending.clear()
	room._frame(g, old)
	expect(bed.strokes.is_empty(), "previous sand solver cannot replay into this room")
	old.encode_u32(18, Pose.MAGIC | 2)
	room._frame(g, old)
	expect(bed.strokes.size() == 1, "current sweep accepted from room history")
	expect(room.teleport(g,2) and local.p.distance_to(first.p) >= 6., "clear arrival")
	room.room.seats.erase(2)
	room.room.seats[12] = 1
	room.target = 2
	room.room.incoming.append(packet(room,12,Vector2(34.,25.),5))
	room.room.incoming.append(packet(room,2,Vector2(31.,21.),1))
	room.tick(g)
	expect(room.target == 0 and not room.teleport(g,2), "disconnect invalidates target")
	expect(room.peers.size() == 9 and room.peers.has(12) and not room.peers.has(2), "seat reuse cannot revive old rider")
	for i in 8:
		g.advance(DT, [[1.,0.,0.,0.,0.,false]])
	expect(room.ground.cuts.is_empty() and room.ground.ticks == 8, "one frame per four local ticks")
	room.room.seats = {1:0}
	room.tick(g)
	expect(room.peers.is_empty() and room.playing, "keep riding when everyone leaves")
	restored_cuts(g)
	g.garage()
	expect(g.sand == offline and not g.session.playing, "offline terrain restored")
	g.free()
	print("Room state: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
