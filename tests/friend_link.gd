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
	expect(not FriendLinkApi.valid_world(PackedByteArray([1, 0, 0, 0, 7, 0])), "no remote save-specific drops")
	expect(not FriendLinkApi.valid_world(PackedByteArray([0, 0, 0, 0, 0, 6])), "unknown weather")
	expect(FriendLinkApi.valid_world(PackedByteArray([0, 0, 0, 0, 14, 0])), "Heron Wash")
	expect(not FriendLinkApi.valid_world(PackedByteArray([0, 0, 0, 0, 15, 0])), "unknown park")
	expect(not a.prepare_world(mx, 242700, 14, 3), "Heron Wash is only playable offline")
	expect(a.host("127.0.0.1", mx, 242700, 12, 3), "local listener")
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
	expect(b.theirs == mx and b.world == a.world, "same vehicles, seed, drop and sky")
	if b.phase == "riding":
		var message := PackedByteArray([4, 7, 2])
		b.transmit(message, false)
		b.transmit(message + message, true)
		a.transmit(message, false)
		await create_timer(.03).timeout
		a.poll()
		b.poll()
		expect(a.received == 2 and a.paused and a.frame == message + message, "latest state wins")
		expect(b.received == 1 and not b.paused and b.frame == message, "independent riders")
		b.sent = 0
		b.transmit(message, false)
		await create_timer(.03).timeout
		a.poll()
		expect(a.paused and a.received == 2, "old packets ignored")
	b.stop()
	await create_timer(.04).timeout
	a.poll()
	expect(a.phase == "" and a.socket == null, "disconnect closes listener")
	a.stop()
	var stale := Link.new()
	expect(stale.host("127.0.0.1", mx, 1, 1, 1), "socket reusable")
	stale.last_heard = -400000
	stale.poll()
	expect(stale.phase == "" and stale.socket == null, "abandoned invitation expires")
	print("Friend link: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
