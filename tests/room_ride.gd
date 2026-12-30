extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Optional integration run against a real directory. Default to localhost.
const Game = preload("res://src/main.tscn")
const Room = preload("res://src/network/RoomLink.cs")
var checks := 0
var failures := 0
var clients := []
var endpoint := "ws://127.0.0.1:18765/game-relay/v1"
var public_test := false
var coast := false


func _initialize():
	public_test = "--internet" in OS.get_cmdline_user_args()
	coast = not public_test and OS.get_environment("SLIPCREST_TEST_COAST") == "1"
	if public_test:
		endpoint = spec.RoomLinkEndpoint
	run.call_deferred()


func expect(value: bool, detail: String):
	checks += 1
	if not value:
		printerr("FAIL ", detail)
		failures += 1


func player(n: int):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.selection[0] = n % 6
	g.room_endpoint = endpoint
	if n == 0 and not public_test: g.site = 23 if coast else 35
	g.cursor = g.rows().find("Ride with friend")
	g.press(-2, "ok")
	clients.append(g)
	return g


func join_room(g, digits: String):
	g.press(-2, "down")
	g.press(-2, "ok")
	for digit in digits:
		g.lobby.digit(int(digit))
	g.press(-2, "ok")


func near(who, site: int) -> bool:
	var p: Vector3 = who.model.p if "model" in who else who.riders[0].p
	return Vector2(p.x, p.z).distance_to(spec.PlaceAt(site)) < 60.


func until(condition: Callable, seconds := 8.):
	var end := Time.get_ticks_msec() + int(seconds * 1000.)
	while not condition.call() and Time.get_ticks_msec() < end:
		# Demo mode has no automatic 120 Hz physics. Keep the usual
		# departure beacon running while a new rider loads the room.
		if clients.any(func(g): return not g.session.playing) and clients[0].session.playing:
			clients[0].session.rally.step(clients[0], 1./120.)
		await process_frame
	return condition.call()


func leave_ride(g):
	g.garage()
	clients.erase(g)
	g.free()


# Exercise the request and reply over the same connection as the poses.
func reconcile(a,b):
	var guest:Vector3=b.riders[0].p
	var center:=Vector2(guest.x+16.,guest.z)
	var square:=Vector2i((center/spec.RoomRepairStep).floor())
	var cell:Vector2i=square*spec.RoomRepairBlock
	a.sand.add(cell,-.09,.55,false)
	var before:int=b.sand.repair.Received
	var limit:=Time.get_ticks_msec()+8000
	while Time.get_ticks_msec()<limit and b.sand.pixel(cell.x,cell.y)==0.:
		for g in [a,b]:
			g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
	expect(b.sand.repair.Received>before,"relay delivers requested block")
	expect(absf(b.sand.pixel(cell.x,cell.y)+.09)<.02 and absf(b.sand._packed(cell.x,cell.y)-.55)<.1,"replica restores surface and pressure")


func travel(g, name:String):
	var origin:Vector2 = g.area_center
	var epoch:int = g.session.epoch
	g.pause_ride()
	g.cursor = g.rows().find("Island map")
	g.press(-2,"ok")
	for i in g.atlas.rows.size():
		if g.atlas.rows[g.atlas.index][0] == name: break
		g.press(-2,"down")
	var row:Array = g.atlas.rows[g.atlas.index]
	expect(row[0]==name and g.atlas.rows[1][0]=="Long Beach", "first page and destination "+name)
	g.press(-2,"cam")
	expect(g.mode==spec.RideGameModeRide and g.area_center==origin and g.session.epoch==epoch+1, "travel in the same room to "+name)
	var p:Vector3 = g.riders[0].p
	expect(Vector2(p.x,p.z).distance_to(row[1])<42., "land near "+name)


# The deepest mark in the first rider's sand, and how far the second one's is off it.
func trace(own, other, at: Vector3) -> Vector2:
	var worst := Vector2.ZERO
	for z in range(-20, 21):
		for x in range(-20, 21):
			var cut: float = own.offset(at.x+.1*x, at.z+.1*z)
			worst = worst.max(Vector2(absf(cut), absf(cut-other.offset(at.x+.1*x, at.z+.1*z))))
	return worst


func run():
	var a = player(0)
	var previous = a.sand
	if coast:
		a.press(-2, "up")
		a.press(-2, "right")
		a.press(-2, "ok") # map
		a.press(-2, "ok")
		expect(a.lobby.zone == 24 and a.overview()==24 and a.site == 23, "choose The Blow from Online free ride only")
	if not public_test:
		a.press(-2, "up") # drop zone
		a.press(-2, "up") # public
	a.press(-2, "ok")
	if not await until(func(): return a.session.playing):
		printerr("FAIL create ", a.lobby.message)
		quit(1)
		return
	var code: String = a.session.room.invite
	expect(code.length() == 4 and code.is_valid_int(), "4 digits")
	var b = player(1)
	if public_test:
		join_room(b, code)
	else:
		b.press(-2, "down")
		b.press(-2, "down")
		b.press(-2, "ok")
		await until(func(): return b.lobby.loaded)
		expect(b.lobby.rides.any(func(r): return r[0] == code and int(r[2]) == 1), "browser has name and rider count")
		b.lobby.selected_code = code
		b.press(-2, "ok")
	if not await until(func(): return b.session.playing):
		printerr("FAIL join ", b.lobby.message)
		quit(1)
		return
	if coast:
		expect(a.site == 24 and b.site == 24 and a.session.room.world[4] == 2, "departure through the original relay")
		expect(near(a, 24) and near(b, 24), "both arrive in the dunes")
	elif not public_test:
		expect(a.site == 35 and b.site == 35 and near(a, 35) and near(b, 35), "both riders launch at Ash Dunes")
	for i in 16:
		a.advance(1./120.,[[1.,0.,0.,0.,0.,false]])
		b.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
	await until(func(): return b.session.peers.size() == 1 and b.sand.backlog > 0)
	for i in 4:
		b.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
	# The marks under the other machine, seven metres from the own one, arrive in steps.
	# Ride at the pace of the clock, since the relay drops a rider who talks faster.
	var under: Vector3 = a.riders[0].p
	var marks := Vector2.ZERO
	var began := Time.get_ticks_msec()
	for tick in 480:
		marks = trace(a.sand, b.sand, under)
		if marks.x > .03 and marks.y < .02:
			break
		for g in [a,b]:
			g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
		while Time.get_ticks_msec() < began + tick*1000/120:
			await process_frame
	expect(marks.x > .03 and marks.y < .02, "marks %.1f mm deep arrive within %.1f mm" % [marks.x*1000., marks.y*1000.])
	if coast:
		# Sail past the old riding-area limit, then return to the region
		# with generated inland landmarks. Leave the original drop intact.
		for g in [a,b]:
			travel(g,"Kite Field")
			travel(g,"Glass Lake")
		for i in 12:
			for g in [a,b]: g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
			await process_frame
		expect(await until(func(): return b.session.peers[1].epoch == 2 and a.session.peers[2].epoch == 2), "remote riders receive both relocations")
	# Each seat streams a 510 m radius. Sites beyond the other rider's
	# range may be absent from that view.
	for pair in [[a,b],[b,a]]:
		var local=pair[0]
		var other=pair[1]
		var eye:=Vector2(other.riders[0].p.x,other.riders[0].p.z)
		var same := 0
		var outside := 0
		for key in local.landscape.active:
			var here = local.landscape.active[key]
			var there = other.landscape.active.get(key)
			if there and here.landmarks==there.landmarks and here.rocks==there.rocks and here.title==there.title:
				same += 1
			elif not there and here.center.distance_to(eye)>spec.DesertMapRange:
				outside += 1
		expect(same>(0 if coast else 8) and same+outside==local.landscape.active.size(), "all shared landmarks and rock boundaries agree")
	if not public_test:
		await reconcile(a,b)
	b.pause_ride()
	b.press(-2, "down")
	b.press(-2, "down")
	expect(b.rows()[b.cursor]=="Teleport to rider","rider list follows the map")
	b.press(-2, "ok")
	expect(b.session.picking and b.session.target == 1, "target chosen by ID")
	b.press(-2, "ok")
	expect(b.mode == spec.RideGameModeRide and b.riders[0].p.distance_to(a.riders[0].p) > 5., "safe adjacent arrival")
	# Connect the new visual-only frame without touching vehicle authority.
	for g in clients:
		g.pause_ride()
		g.cursor = g.rows().find("Sandworms")
		g.press(-2,"right")
		g.resume()
		g.hunt.hunters[0].Age = -1.65
	for _tick in 8:
		for g in clients:
			g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
	expect(await until(func(): return a.session.peers[2].worm and b.session.peers[1].worm), "both receive warning poses")
	var shown := []
	a.session.append_worms(a,shown)
	expect(shown.size() == 1 and shown[0][2].distance_to(b.hunt.hunters[0].Strike) < .3, "same strike point")
	a.pause_ride()
	a.cursor = a.rows().find("Sandworms")
	a.press(-2,"left")
	a.resume()
	expect(await until(func(): return not b.session.peers[1].worm), "live disable clears remote warning")
	# Leave a known, level gap and confirm both peers see a single strap.
	var strap:Vector2 = spec.PlaceAt(24) if coast else Vector2(1376.,-740.)
	a.riders[0].spawn(strap)
	b.riders[0].spawn(strap-Vector2(0.,6.))
	for g in clients:
		g.session.discontinuity(g)
	for _step in 16:
		for g in clients:
			g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
	expect(await until(func(): return a.session.peers[2].epoch == (4 if coast else 2) and b.session.peers[1].epoch == (3 if coast else 1)), "both riders see restart positions")
	a.session.command(a,"tow")
	expect(await until(func(): return a.tow.attached and b.tow.attached), "strap attached on both peers")
	for n in range(2,10):
		var c = player(n)
		join_room(c, code)
	if not await until(func(): return clients.all(func(g): return g.session.playing and g.session.room.seats.size() == 10)):
		printerr("FAIL reach ten")
		quit(1)
		return
	if coast:
		for i in range(2,10):
			var other = clients[i]
			expect(other.site == 24 and near(other, 24), "late rider %d spawns in the dunes" % i)
	for i in 12:
		for g in clients:
			g.advance(1./120.,[[.6,0.,.1,0.,0.,false]])
		await process_frame
	expect(await until(func(): return clients.all(func(g): return g.session.peers.size() == 9)), "each rider sees nine others")
	if coast:
		var together := func():
			for g in clients:
				for peer in g.session.peers.values():
					if not near(peer, 24): return false
			return true
		expect(await until(together), "all ten clients see nine riders in the dunes")
	print("Ten players attached")
	# An invitation and a score travel through the live protocol alongside
	# all nine other peers. Keep one active tow and eight spectators.
	a.session.rally.kind = spec.RallyJump
	a.session.rally.place(a)
	a.session.rally.delay = 0.
	a.session.rally.step(a,1./120.)
	expect(await until(func(): return clients.all(func(g): return g.session.rally.owner==1)), "room-wide invitation")
	b.session.rally.press(b,"ok")
	b.session.rally.delay = 0.
	b.session.rally.step(b,1./120.)
	expect(await until(func(): return a.session.rally.roster.size()==2), "join is opt-in")
	a.session.rally.press(a,"ok")
	a.session.rally.delay = 0.
	a.session.rally.step(a,1./120.)
	expect(await until(func(): return b.session.rally.phase==2), "room countdown")
	for g in [a,b]:
		g.session.rally.elapsed = -.001
		g.session.rally.step(g,1./120.)
	a.session.rally.score = 23.4
	a.session.rally.delay = 0.
	a.session.rally.step(a,1./120.)
	expect(await until(func(): return absf(b.session.rally.roster.get(1,0.)-23.4)<.01), "room score")
	expect(not clients[5].session.rally.playing and b.tow.attached,"spectator free, tow unaffected")
	var extra = player(2)
	join_room(extra, code)
	expect(await until(func(): return extra.lobby.message.contains("full")), "room full")
	leave_ride(extra)
	b.pause_ride()
	b.press(-2, "down")
	b.press(-2, "down")
	expect(b.rows()[b.cursor]=="Teleport to rider","rider list follows the map")
	b.press(-2, "ok")
	b.session.target = 1
	a.garage()
	expect(a.sand == previous, "restore offline world")
	if coast:
		expect(a.site == 23, "online drop leaves the solo selection alone")
	elif not public_test:
		expect(a.site == 35, "local drop survives room exit")
	leave_ride(a)
	expect(await until(func(): return b.session.peers.size() == 8), "creator can quit while rider menu is open")
	b.session.rally.step(b,1./120.)
	expect(not b.session.rally.owner, "owner departure ends event only")
	expect(not b.tow.attached and not b.session.partner, "strap released on departure")
	b.press(-2, "ok")
	expect(b.session.target == 0 and b.mode == spec.RideGameModePause, "target gone cannot teleport to wrong rider")
	b.press(-2, "back")
	b.cursor = b.rows().find("Swap vehicle")
	b.press(-2, "right")
	b.press(-2, "ok")
	var replacement = player(4)
	join_room(replacement,code)
	expect(await until(func(): return replacement.session.playing and b.session.room.seats.size() == 10), "new rider can take freed seat")
	if coast: expect(replacement.site == 24, "the oldest remaining rider advertises the departure")
	for i in 8:
		for g in clients:
			g.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		await process_frame
	expect(await until(func(): return replacement.session.peers.has(2) and replacement.session.peers[2].model.kind == 2), "late joiner sees replacement vehicle")
	for g in clients.duplicate():
		leave_ride(g)
	# Allow queued frees from the last client to drain before engine teardown.
	await create_timer(.3).timeout
	print("Room ride: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
