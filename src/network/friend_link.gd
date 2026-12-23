extends RefCounted
# One guest on a trusted LAN or an encrypted Tailscale link. No discovery,
# directory, port mapping or listener until the player explicitly creates a ride.
# The invitation identifies a host. It is not encryption. The host must approve.
const PORT := 42963
const VERSION := 7
const MTU := 1024
const HEADER := 20
const MACHINE = preload("res://src/simulation/vehicles/machine.gd")
const PARKS = preload("res://src/simulation/terrain/parks.gd")
const DROPS = preload("res://src/gameplay/drops.gd")
enum { HELLO, WAIT, START, FRAME, IDLE, LEAVE, SOIL, BUILD }
var release: String = ProjectSettings.get_setting("application/config/version", "")
var peer_release := ""
var soil := preload("res://src/simulation/multiplayer/sand_stream.gd").new()
var socket: PacketPeerUDP
var hosting := false
var phase := ""
var address := ""
var port := PORT
var invite := ""
var secret := PackedByteArray()
var ticket := PackedByteArray()
var mine := PackedByteArray()
var theirs := PackedByteArray()
var world := PackedByteArray()
var frame := PackedByteArray()
var paused := false
var reason := ""
var sent := 0
var received := 0
var retry := 0
var last_heard := 0
var attempts := 0


static func scope(ip: String) -> String:
	if not ip.is_valid_ip_address() or ":" in ip:
		return ""
	var o := ip.split(".")
	if o.size() != 4:
		return ""
	var a := int(o[0])
	var b := int(o[1])
	if a == 100 and b >= 64 and b <= 127:
		return "mesh"
	if int(o[3]) == 255:
		return ""
	if a == 10 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168):
		return "lan"
	return "test" if ip == "127.0.0.1" else ""


static func addresses() -> Array:
	var options := []
	for ip in IP.get_local_addresses():
		match scope(ip):
			"mesh":
				options.push_front(ip)
			"lan":
				options.append(ip)
	return options


static func digits(ip: String) -> String:
	var number := 0
	for part in ip.split("."):
		number = number * 256 + int(part)
	return "%010d" % number


static func unpack(code: String) -> String:
	if code.length() != 16 or not code.is_valid_int() or code.begins_with("+") or code.begins_with("-"):
		return ""
	var n := int(code.left(10))
	var ip := "%d.%d.%d.%d" % [n >> 24, (n >> 16) & 255, (n >> 8) & 255, n & 255]
	return ip if not scope(ip).is_empty() else ""


# Model, five workshop selections and four trim choices. Wire values index
# local tables only. No engine objects or executable variants are decoded.
static func valid_ride(loadout: PackedByteArray) -> bool:
	if loadout.size() != 10 or loadout[0] >= MACHINE.RATED_WATTS.size():
		return false
	for i in 5:
		if loadout[1 + i] >= MACHINE.PART_COUNTS[i]:
			return false
	for i in 4:
		if loadout[6 + i] >= [2, 5, 4, 3][i]:
			return false
	return true


static func valid_world(data: PackedByteArray) -> bool:
	return (
		data.size() == 6 and data.decode_u32(0) <= 999999 and data[5] < 6
		and data[4] != DROPS.WILD + 1 and data[4] < DROPS.WILD + 2 + PARKS.SITES.size()
	)


func prepare_world(profile: PackedByteArray, seed_number: int, zone: int, sky: int) -> bool:
	world.resize(6)
	world.encode_u32(0, seed_number)
	world[4] = zone
	world[5] = sky
	return valid_world(world) and valid_ride(profile)


func host(ip: String, profile: PackedByteArray, seed_number: int, zone: int, sky: int) -> bool:
	if scope(ip).is_empty() or not prepare_world(profile, seed_number, zone, sky):
		return false
	socket = PacketPeerUDP.new()
	if socket.bind(PORT, ip) != OK:
		stop("Can't open that address. Try another connection.")
		return false
	hosting = true
	mine = profile
	secret = Crypto.new().generate_random_bytes(4)
	var pin := secret.decode_u32(0) % 1000000
	secret.encode_u32(0, pin)
	invite = digits(ip) + "%06d" % pin
	phase = "hosting"
	last_heard = Time.get_ticks_msec()
	return true


func join(code: String, profile: PackedByteArray) -> bool:
	address = unpack(code)
	if address.is_empty() or not valid_ride(profile):
		stop("Check all four groups of digits.")
		return false
	socket = PacketPeerUDP.new()
	if socket.connect_to_host(address, PORT) != OK:
		stop("Can't reach that network.")
		return false
	invite = code
	mine = profile
	secret.resize(4)
	secret.encode_u32(0, int(code.right(6)))
	ticket = Crypto.new().generate_random_bytes(16)
	last_heard = Time.get_ticks_msec()
	phase = "connecting"
	return true


func can_send_soil() -> bool:
	return socket != null


func send(kind: int, payload := PackedByteArray()):
	var data := PackedByteArray([83, 67, VERSION, kind])
	data.append_array(ticket)
	data.append_array(payload)
	socket.put_packet(data)


func approve():
	if phase == "approve":
		phase = "riding"
		retry = 0
		last_heard = Time.get_ticks_msec()
		send(START, world + mine)


func stop(why := ""):
	if socket:
		if phase in ["riding", "approve", "starting"]:
			send(LEAVE)
		socket.close()
		socket = null
	phase = ""
	reason = why


func _receive(data: PackedByteArray, now: int):
	if data.size() < HEADER or data.size() > MTU:
		return
	if data[0] != 83 or data[1] != 67:
		return
	if data[2] != VERSION:
		if phase in ["connecting", "starting"] and data.slice(4, HEADER) == ticket:
			stop("Version mismatch. Update both games.")
		return
	var kind := data[3]
	var payload := data.slice(HEADER)
	if phase == "hosting":
		if kind != HELLO or payload.size() != 14:
			return
		var sender := socket.get_packet_ip()
		if scope(sender) != scope(unpack(invite)):
			return
		if payload.slice(0, 4) != secret:
			attempts += 1
			if attempts >= 12:
				stop("Too many incorrect codes. Create a new ride.")
			return
		if not valid_ride(payload.slice(4)):
			return
		address = sender
		port = socket.get_packet_port()
		if socket.connect_to_host(address, port) != OK:
			stop("Guest connection failed.")
			return
		ticket = data.slice(4, HEADER)
		theirs = payload.slice(4)
		last_heard = now
		phase = "approve"
		send(WAIT)
		return
	if data.slice(4, HEADER) != ticket or socket.get_packet_ip() != address or socket.get_packet_port() != port:
		return
	_handle(kind, payload, now)


func _handle(kind: int, payload: PackedByteArray, now: int):
	match kind:
		HELLO:
			if hosting and phase in ["approve", "riding"] and payload == secret + theirs:
				send(WAIT if phase == "approve" else START, PackedByteArray() if phase == "approve" else world + mine)
				last_heard = now
		WAIT:
			if not hosting and phase in ["connecting", "starting"]:
				phase = "starting"
				last_heard = now
		START:
			if hosting or phase not in ["connecting", "starting"] or payload.size() != 16:
				return
			if not valid_world(payload.slice(0, 6)) or not valid_ride(payload.slice(6)):
				return
			world = payload.slice(0, 6)
			theirs = payload.slice(6)
			phase = "riding"
			last_heard = now
			retry = 0
		FRAME, IDLE:
			if phase != "riding" or payload.size() < 15:
				return
			var number := payload.decode_u32(0)
			if number <= received or not valid_ride(payload.slice(4, 14)):
				return
			received = number
			last_heard = now
			theirs = payload.slice(4, 14)
			frame = payload.slice(14)
			paused = kind == IDLE
		BUILD:
			if phase != "riding" or payload.size() < 5 or payload.size() > 17:
				return
			var text := payload.get_string_from_ascii()
			var parts := text.split(".")
			if parts.size() != 3:
				return
			for part in parts:
				if not part.is_valid_int() or part.length() > 5 or part != str(int(part)) or int(part) < 0:
					return
			peer_release = text
		SOIL:
			if phase == "riding" and not hosting and payload.size() > 4:
				if not soil.receive(payload.decode_u32(0), payload.slice(4)):
					stop("Terrain sync interrupted. Create a new ride.")
		LEAVE:
			stop("Rider left the session.")


func poll():
	if not socket:
		return
	var now := Time.get_ticks_msec()
	# Limit per-frame work and coalesce old poses on a busy connection.
	for i in mini(socket.get_available_packet_count(), 48):
		var packet := socket.get_packet()
		if socket.get_packet_error() == OK:
			_receive(packet, now)
		if not socket:
			return
	if now - last_heard > (300000 if phase == "hosting" else 15000):
		stop("Invite expired." if phase == "hosting" else "No reply. Check the code, network and game versions.")
	elif phase in ["connecting", "starting"] and now >= retry:
		send(HELLO, secret + mine)
		retry = now + 500


func transmit(pose: PackedByteArray, idle: bool):
	# Optional metadata keeps compatible older releases playable. Repeat
	# briefly on UDP. The release string never selects an update source.
	if sent == 0 or (socket and sent in [10, 25]):
		send(BUILD, release.to_ascii_buffer())
		if phase.is_empty():
			return
	var packet := PackedByteArray()
	packet.resize(4)
	sent += 1
	packet.encode_u32(0, sent)
	# Repeat the loadout so a dropped swap packet cannot strand a LAN guest.
	packet.append_array(mine)
	packet.append_array(pose)
	send(IDLE if idle else FRAME, packet)
