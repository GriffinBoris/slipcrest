extends SceneTree

static var FriendLinkApi = load("res://src/network/FriendLink.cs")
const Link = preload("res://src/network/FriendLink.cs")
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func _initialize():
	run.call_deferred()


func run():
	for ip in ["100.64.0.1", "100.127.121.192", "192.168.1.128", "10.10.3.10", "172.18.5.2"]:
		expect(FriendLinkApi.unpack(FriendLinkApi.digits(ip) + "000012") == ip, "round trip " + ip)
	for ip in ["0.0.0.0", "255.255.255.255", "172.32.1.1", "100.63.0.1", "100.128.0.1", "8.8.8.8", "::1"]:
		expect(FriendLinkApi.unpack(FriendLinkApi.digits(ip) + "123456").is_empty(), "private addresses only")
	for code in ["", "123", "9999999999999999", "0000000h00000001", "+123456789012345"]:
		expect(FriendLinkApi.unpack(code).is_empty(), "invalid invite rejected")
	var a := Link.new()
	var b := Link.new()
	var mx := PackedByteArray([0, 1, 3, 3, 0, 0, 0, 2, 1, 0])
	var truck := PackedByteArray([5, 2, 4, 4, 1, 2, 1, 4, 3, 2])
	for i in 10:
		var bad := truck.duplicate()
		bad[i] = 255
		expect(not FriendLinkApi.valid_ride(bad), "reject unknown part")
	expect(FriendLinkApi.valid_world(PackedByteArray([1, 0, 0, 0, 7, 0])), "legacy envelope remains readable")
	expect(not FriendLinkApi.valid_world(PackedByteArray([0, 0, 0, 0, 0, 6])), "unknown weather")
	expect(a.prepare_world(mx, 35, 0) and a.world[4] == 35, "a start travels by its ID")
	expect(FriendLinkApi.Sky(a.world) == 0, "an ordinary day")
	expect(a.prepare_world(mx, 35, 6) and a.world == PackedByteArray([1, 0, 0, 0, 35, 0]), "rain travels as a day that the relay knows")
	expect(FriendLinkApi.Sky(a.world) == 6, "and arrives as rain")
	expect(a.host("127.0.0.1", mx, 18, 3), "local listener")
	var bad_guest := Link.new()
	var bad_pin := "%06d" % ((int(a.invite.right(6)) + 1) % 1000000)
	expect(bad_guest.join(a.invite.left(10) + bad_pin, truck), "incorrect PIN presented")
	bad_guest.poll()
	# A headless frame timer can expire before the OS delivers the datagram.
	# Poll only the receiver so this still validates exactly one attempt.
	var deadline := Time.get_ticks_msec() + 1000
	while a.phase == "hosting" and a.attempts == 0 and Time.get_ticks_msec() < deadline:
		a.poll()
		await process_frame
	expect(a.phase == "hosting" and a.attempts == 1, "incorrect PIN ignored")
	bad_guest.stop()
	expect(b.join(a.invite, truck), "guest connects")
	for i in 10:
		b.poll()
		a.poll()
		await create_timer(.01).timeout
	expect(a.phase == "approve" and b.phase == "starting", "both wait for host permission")
	expect(a.theirs == truck and b.theirs.is_empty(), "unapproved guest has no ride")
	a.approve()
	await create_timer(.03).timeout
	b.poll()
	expect(a.phase == "riding" and b.phase == "riding", "host lets one guest in")
	expect(b.theirs == mx and b.world == a.world, "same vehicles, drop and sky")
	if b.phase == "riding":
		var message := PackedByteArray([4, 7, 2])
		message.resize(16)
		b.transmit(message, false)
		b.transmit(message, true)
		a.transmit(message, false)
		await create_timer(.03).timeout
		a.poll()
		b.poll()
		expect(a.received == 2 and a.paused and a.frame == message, "latest state wins")
		expect(b.received == 0 and b.frame.is_empty(), "controls cannot stand in for a host snapshot")
		var prefix := PackedByteArray([255,255,255,255]) + mx
		var heard: int = a.last_heard
		a._handle(3, prefix + message.slice(0,3), heard+1)
		expect(a.received == 2 and a.paused and a.theirs == truck and a.last_heard == heard, "truncated controls cannot swap vehicles or advance sequence")
		b.sent = 0
		b.transmit(message, false)
		await create_timer(.03).timeout
		a.poll()
		expect(a.paused and a.received == 2, "old packets ignored")
		a._handle(3, prefix + message, heard+2)
		a._handle(4, PackedByteArray([5,0,0,0]) + truck + message, heard+3)
		expect(a.received == 4294967295 and not a.paused and a.theirs == mx, "unsigned sequence order")
	b.stop()
	await create_timer(.04).timeout
	a.poll()
	expect(a.phase == "" and a.socket == null, "disconnect closes listener")
	a.stop()
	var stale := Link.new()
	expect(stale.host("127.0.0.1", mx, 1, 1), "socket reusable")
	stale.last_heard = -400000
	stale.poll()
	expect(stale.phase == "" and stale.socket == null, "abandoned invitation expires")
	print("Friend link: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
