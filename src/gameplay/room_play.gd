extends RefCounted
# Extra challenge data occupies reserved space in short room beacons.
# Tags are decided by the organizer. Race timing stays local at 120 Hz.
const EXT := 0xb8
const MAX_FLAGS := 16
var names := {}
const Challenge = preload("res://src/gameplay/ChallengeSession.cs")
var run := Challenge.new()
var pins: Dictionary = run.Pins
var flags: PackedVector2Array:
	get: return run.Gates
	set(value): run.Gates = value
var next: int:
	get: return run.Next
var carrier: int:
	get: return run.Carrier
	set(value): run.Carrier = value
var sick: Dictionary = run.Sick
var grace: float:
	get: return run.Grace
	set(value): run.Grace = value
var alternate := false


func name_for(room, id: int) -> String:
	var seat := "P%d" % (room.seats.get(id,0)+1)
	return names[id]+" "+seat if names.has(id) else seat


func extend(g, r, packet: PackedByteArray):
	alternate = not alternate
	if alternate and (r.kind < r.TAG or not r.owner):
		g.session.camp.extend(g.session, packet)
		if packet.size() == r.SIZE and not r.copper and g.session.ground:
			g.session.ground.repair.extend(g.session, packet)


func course(g, data: PackedByteArray) -> PackedVector2Array:
	return Challenge.Course(data, g.area_center, g.HALF_WIDTH - 4.)


func mark(g,r):
	if flags.size()>=MAX_FLAGS:
		g.notify_user("16 gates placed   /   Pause to set finish")
		return
	var m = g.riders[0]
	var point := Vector2(m.p.x,m.p.z)
	var last: Vector2 = flags[-1] if flags else r.start
	if m.disabled>0. or not g.inside_area(point) or point.distance_to(last)<15.24:
		g.notify_user("Drive at least 50 ft to the next gate")
		return
	run.AddGate(point)
	g.notify_user("Gate %d placed   /   Pause to finish the route" % flags.size())


func target(r) -> Vector2:
	return flags[next] if r.kind==r.COURSE and next<flags.size() else r.goal


func sample(g, r):
	run.BeginSample()
	var now := Time.get_ticks_msec()
	for id in r.roster:
		if id == g.session.room.you:
			run.Sample(id, g.riders[0].physics)
		else:
			var peer = g.session.peers.get(id)
			if peer and (r.kind == r.CROWN or now - peer.seen < 450):
				run.Sample(id, peer.model.physics)


func contacts(g, r, dt: float):
	if r.owner == g.session.room.you:
		sample(g, r)
		run.Contacts(r.owner, dt)


func cue(g,r) -> String:
	match r.kind:
		r.COURSE:
			return "GATE %d / %d"%[next+1,flags.size()] if next<flags.size() else "FINISH"
		r.CONVOY:
			return "LEAD THE PACK" if r.owner==g.session.room.you else "FOLLOW  /  120 FT"
		r.TAG:
			return "YOU'RE IT" if carrier==g.session.room.you else "EVADE  /  "+name_for(g.session.room,carrier)
		r.INFECTION:
			return "INFECTED   /   CHASE" if sick.has(g.session.room.you) else "SURVIVE"
		r.STUNT:
			return "LINK DRIFTS, AIR & WHEELIES"
	return ""
