extends "res://src/network/friend_link.gd"

# Only lobby control uses text. Peers exchange bounded binary game packets
# after the relay has paired them and the host has confirmed the request.
const ENDPOINT := "wss://home.griffinboris.com/game-relay/v1"
const GAME := "slipcrest-1"
const DEADLINES := {
	"opening": 12000, "connecting": 12000, "hosting": 300000,
	"approve": 60000, "starting": 60000, "syncing": 15000, "riding": 15000
}
const ERRORS := {
	4000: "The other rider left or declined the request.",
	4001: "Invite unavailable. Check the code or ask for a new one.",
	4002: "Invite or connection timed out. Try a new ride.",
	4004: "Relay busy. Wait a minute and try again.",
	4005: "Update both copies of Slipcrest and try again."
}
var ws: WebSocketPeer
var requested := false
var endpoint := ENDPOINT
var tls: TLSOptions


func host(_ip: String, profile: PackedByteArray, seed_number: int, zone: int, sky: int) -> bool:
	if not prepare_world(profile, seed_number, zone, sky):
		stop("Invalid ride settings.")
		return false
	hosting = true
	return _connect(profile)


func join(code: String, profile: PackedByteArray) -> bool:
	if code.length() != 8 or not code.is_valid_int() or code.left(1) in ["+", "-"] or not valid_ride(profile):
		stop("Check all eight digits.")
		return false
	invite = code
	return _connect(profile)


func _connect(profile: PackedByteArray) -> bool:
	mine = profile
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 131072
	ws.outbound_buffer_size = 16384
	ws.max_queued_packets = 96
	if ws.connect_to_url(endpoint, tls) != OK:
		stop("Can't contact the ride server. Check your connection.")
		return false
	phase = "opening" if hosting else "connecting"
	last_heard = Time.get_ticks_msec()
	return true


func _control(text: String):
	if ws.send_text(text) != OK:
		stop("Connection lost. Please try again.")


func approve():
	if phase == "approve":
		phase = "syncing"
		last_heard = Time.get_ticks_msec()
		_control("ACCEPT " + address)


func _notice(text: String):
	var value := text.get_slice(" ", 1)
	var numeric := value.is_valid_int() and not value.left(1) in ["+", "-"]
	if phase == "opening" and text == "CODE " + value and numeric and value.length() == 8:
		invite = value
		phase = "hosting"
	elif phase == "hosting" and text == "REQUEST " + value and numeric and value.length() == 4:
		address = value
		phase = "approve"
	elif phase == "connecting" and text == "WAIT " + value and numeric and value.length() == 4:
		address = value
		phase = "starting"
	elif text == "READY" and phase in ["starting", "syncing"]:
		phase = "syncing"
		if hosting:
			send(START, world + mine)
		else:
			send(HELLO, mine)
	else:
		stop("Unexpected reply. Update both games and retry.")
	last_heard = Time.get_ticks_msec()


func _binary(data: PackedByteArray):
	if data.size() < 4 or data.size() > MTU or data[0] != 83 or data[1] != 67:
		return
	if data[2] != VERSION:
		if phase == "syncing":
			stop("Version mismatch. Update both games.")
		return
	var kind := data[3]
	var payload := data.slice(4)
	if phase == "syncing":
		if hosting and kind == HELLO and valid_ride(payload):
			theirs = payload
			phase = "riding"
			last_heard = Time.get_ticks_msec()
		elif not hosting and kind == START:
			phase = "starting"
			_handle(kind, payload, Time.get_ticks_msec())
			if phase != "riding":
				stop("Incompatible ride. Update both games.")
	elif phase == "riding" and kind in [FRAME, IDLE, LEAVE, SOIL, BUILD]:
		_handle(kind, payload, Time.get_ticks_msec())


func can_send_soil() -> bool:
	return ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_current_outbound_buffered_amount() < 12000


func send(kind: int, payload := PackedByteArray()):
	if not ws or ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	# Drop stale snapshots locally if the uplink stalls.
	if kind in [FRAME, IDLE] and ws.get_current_outbound_buffered_amount() > 2048:
		return
	if ws.put_packet(PackedByteArray([83, 67, VERSION, kind]) + payload) != OK:
		stop("Ride connection interrupted.")


func poll():
	if not ws:
		return
	ws.poll()
	var state := ws.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED:
		var fallback := "Connection lost." if phase == "riding" else "Can't reach the ride server. Try again later or use LAN."
		stop(ERRORS.get(ws.get_close_code(), fallback))
		return
	if Time.get_ticks_msec() - last_heard > DEADLINES[phase]:
		stop("Ride timed out. Update both games." if phase == "syncing" else "Ride timed out. Create a new invite.")
		return
	if state != WebSocketPeer.STATE_OPEN:
		return
	if not requested:
		requested = true
		ws.set_no_delay(true)
		_control("HOST " + GAME if hosting else "JOIN " + GAME + " " + invite)
		return
	for i in mini(48, ws.get_available_packet_count()):
		var packet := ws.get_packet()
		if ws.was_string_packet():
			_notice(packet.get_string_from_ascii())
		else:
			_binary(packet)
		if not ws:
			return


func stop(why := ""):
	if ws:
		ws.close()
		ws = null
	phase = ""
	reason = why
