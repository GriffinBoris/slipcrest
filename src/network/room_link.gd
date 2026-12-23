extends "res://src/network/friend_link.gd"

# The relay owns admission, rider IDs and disconnects. Each client drives
# its own vehicle. No single connection must stay alive to keep a ride open.
const ENDPOINT = preload("res://src/network/relay_link.gd").ENDPOINT
const GAME := "slipcrest-2"
const CAP := 10
var ws: WebSocketPeer
var endpoint := ENDPOINT
var request := ""
var you := 0
var title := ""
var listed := false
var seats := {}
var directory := []
var incoming := []
var arrived := false
var retry_at := 0
var retries := 0
var recovering := false
var rejoined := false


func interrupt() -> bool:
	if not you or not invite or retries>=3:
		return false
	if ws:
		ws.close(-1)
		ws = null
	incoming.clear()
	recovering = true
	phase = "retry"
	retry_at = Time.get_ticks_msec() + 650*(1<<retries)
	retries += 1
	return true


func connect_room(opening: String):
	request = opening
	hosting = true # This client always owns its local physics.
	phase = "opening" if opening.begins_with("RIDE") else "connecting"
	if opening.begins_with("FIND"):
		phase = "browse"
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1048576
	ws.outbound_buffer_size = 65536
	ws.max_queued_packets = 1024
	last_heard = Time.get_ticks_msec()
	if ws.connect_to_url(endpoint) != OK and not interrupt():
		stop("Could not contact the ride server.")


func enter(code: String):
	phase = "connecting"
	last_heard = Time.get_ticks_msec()
	send_text("ENTER " + GAME + " " + code)


func send_text(message: String):
	if recovering and not ws:
		return
	if (not ws or ws.send_text(message) != OK) and not interrupt():
		stop("Ride connection interrupted.")


func send_frame(data: PackedByteArray):
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_current_outbound_buffered_amount() < 24576:
		if not recovering and ws.put_packet(data) != OK and not interrupt():
			stop("Ride connection interrupted.")


func stop(why := ""):
	recovering = false
	retry_at = 0
	if ws:
		ws.close(-1)
		ws = null
	phase = ""
	reason = why
	incoming.clear()


func _notice(text: String):
	var data = JSON.parse_string(text)
	if not data is Dictionary:
		return
	if data.has("rides") and phase == "browse":
		directory = data.rides
		arrived = true
	elif data.has("you") and (not you or (recovering and phase=="connecting")):
		var raw: PackedByteArray = str(data.world).hex_decode()
		if not valid_world(raw):
			stop("Incompatible ride settings.")
			return
		if recovering and (data.code!=invite or raw!=world or data.name!=title):
			stop("The original room has closed.")
			return
		world = raw
		you = int(data.you)
		invite = data.code
		title = data.name
		listed = data.public
	elif data.has("roster") and you:
		var members := {}
		for row in data.roster:
			members[int(row[0])] = int(row[1])
		if not members.has(you) or members.size() > CAP:
			stop("Ride closed.")
			return
		seats = members
		if recovering:
			rejoined = true
			recovering = false
			retries = 0
		phase = "riding"
	elif data.has("strap") and you:
		incoming.append(Vector2i(int(data.strap[0]), int(data.strap[1])))


func poll():
	if phase=="retry" and Time.get_ticks_msec()>=retry_at:
		connect_room("ENTER %s %s" % [GAME,invite])
	if not ws:
		return
	ws.poll()
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		if ws.get_close_code()<4000 and (recovering or phase=="riding") and interrupt():
			return
		var why: String = {
			4001:"Ride not found. Check the code.", 4002:"Session expired. Please reconnect.",
			4004:"Server busy. Try again in a moment.", 4005:"This ride needs a compatible game version.",
			4006:"Ride full. Choose another ride."
		}.get(ws.get_close_code(), "Disconnected. Rejoin with the ride code.")
		stop(why)
		return
	if phase != "riding" and Time.get_ticks_msec() - last_heard > 16000:
		if not interrupt():
			stop("Ride server did not respond.")
		return
	if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	if request:
		ws.set_no_delay(true)
		send_text(request)
		request = ""
		return
	for _i in mini(96, ws.get_available_packet_count()):
		var packet := ws.get_packet()
		last_heard = Time.get_ticks_msec()
		if ws.was_string_packet():
			_notice(packet.get_string_from_utf8())
			if not ws:
				return
		elif phase == "riding" and packet.size() >= 318 and packet.size() <= 942:
			incoming.append(packet)
