extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
const Game = preload("res://src/main.tscn")
var internet := "--internet" in OS.get_cmdline_user_args()
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		print("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func player(kind: int):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.selection[0] = kind
	g.builds[0][kind] = [1, 3, 3, 1, 2]
	g.trims[0][kind] = [0, 2, 1, 2]
	g.site = 5
	g.layout = 1
	g.activity = spec.RideEventsStyle
	g.cursor = g.rows().find("Ride with friend")
	g.press(-2, "ok")
	if internet:
		g.lobby.addresses = [spec.FriendLobbyDirect]
	else:
		g.lobby.addresses = ["127.0.0.1"]
	return g


func run():
	var a = player(0)
	var b = player(4)
	var original = [a.sand, b.sand]
	a.classic = false
	a.site = 0
	a.weather = 1
	a.press(-2, "ok")
	if internet:
		for i in 1500:
			await process_frame
			if a.lobby.state != "opening":
				break
		expect(a.lobby.code.length() == 8, "relay issues a short code")
	expect(a.mode == spec.RideGameModeFriend and a.lobby.state == "hosting", "invite from garage")
	b.press(-2, "down")
	b.press(-2, "ok")
	for digit in a.lobby.code:
		b.lobby.digit(int(digit))
	b.press(-2, "ok")
	for i in (1500 if internet else 40):
		await process_frame
		if a.lobby.state == "approve" and b.lobby.state == "starting":
			break
	expect(a.lobby.state == "approve" and b.lobby.state == "starting", "lobby handshake")
	if internet:
		expect(a.session.link.address == b.session.link.address and a.session.link.address.length() == 4, "match number agrees")
	if not failures:
		a.press(-2, "ok")
	for i in (1500 if internet else 80):
		await process_frame
		if a.session.playing and b.session.playing:
			break
	for g in [a, b]:
		expect(g.mode == spec.RideGameModeRide and g.active == 1 and g.riders.size() == 1, "one local camera")
		expect(g.site == spec.PlaceIds[0] and g.sand.world_seed == 0 and g.weather == 1, "same drop, survey and sky")
		expect(g.layout == 0 and g.activity == spec.RideEventsFree, "free ride on full screen")
		expect(g.sand not in original, "fresh session ground")
		expect(g.riders[0].classic and g.session.remote.classic, "everyone online rides the classic way")
	expect(a.value("Driving") == "New, not online" and b.value("Driving") == "Classic", "whatever each of them has chosen")
	if not failures:
		expect(a.session.remote.kind == 4 and b.session.remote.kind == 0, "independent vehicles")
		expect(a.session.remote.power == 3 and b.session.remote.motor == 3, "workshop choices")
		var gas := [1., 0., .05, 0., 0., false]
		var rest := [0., 0., 0., 0., 0., false]
		for step in 60:
			for tick in 4:
				a.advance(1. / 120., [gas])
				b.advance(1. / 120., [rest])
			if internet:
				await create_timer(.032).timeout
			else:
				for g in [a, b]:
					g.session.next_send = 0
				await process_frame
		if internet:
			await create_timer(.4).timeout
		for i in 5:
			await process_frame
		expect(b.riders[0].v.length() < .1 and a.riders[0].v.length() > 9., "independent driving")
		expect(b.session.remote.p.distance_to(a.riders[0].p) < 2., "guest follows host pose")
		expect(b.session.last_pose > 0 and a.session.last_pose > 0, "bidirectional traffic")
		var mismatch = preload("res://src/network/FriendLink.cs").new()
		mismatch.phase = "starting"
		mismatch.release = "0.0.0"
		mismatch._handle(spec.FriendLinkStart, a.session.link.world + a.session.link.mine + a.session.link.revisions(), 1)
		expect(mismatch.phase == "" and "Update both" in mismatch.reason, "different releases cannot start a pair")
		expect(not b.sand.tiles.is_empty(), "guest sees tire changes")
		a.press(-2, "pause")
		expect(a.mode == spec.RideGameModePause and b.mode == spec.RideGameModeRide, "local pause")
		for choice in ["Classic", "New, not online"]:
			a.cursor = a.rows().find("Driving")
			a.press(-2, "right")
			expect(a.value("Driving") == choice and a.riders[0].classic, "a new choice waits for the end of the ride")
		var shared = a.sand
		a.cursor = a.rows().find("Swap vehicle")
		a.press(-2, "right")
		a.press(-2, "right")
		a.press(-2, "ok")
		for i in (400 if internet else 24):
			await process_frame
			if b.session.remote.kind == 2:
				break
		expect(a.riders[0].kind == 2 and b.session.remote.kind == 2, "peer receives the rail")
		expect(a.sand == shared and b.riders[0].kind == 4, "no session restart")
		expect(a.rigs.size() == 2 and b.rigs.size() == 2, "swap replaces a single rig")
		expect(b.session.remote.power == a.riders[0].power, "new setup follows the remote player")
		a.pause_ride()
		a.cursor = a.rows().find("Leave ride")
		a.press(-2, "ok")
		for i in (500 if internet else 12):
			await process_frame
			if not b.session.playing:
				break
		for i in 2:
			var g = [a, b][i]
			expect(g.mode == spec.RideGameModeGarage and g.sand == original[i], "restore garage and world")
			expect(g.activity == spec.RideEventsStyle and g.layout == 1, "restore layout and activity")
			expect(g.selection[0] == (0 if i == 0 else 4), "garage selection restored")
			expect(g.session.link.socket == null and g.mileage == 0., "no lingering session or stats")
			expect(g.riders[0].classic == (g == b), "each has their own driving back")
	for g in [a, b]:
		g.free()
	print("Friend ride: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
