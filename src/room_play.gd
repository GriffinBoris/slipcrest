extends RefCounted
# Extra challenge data occupies reserved space in short room beacons.
# Tags are decided by the organizer. Race timing stays local at 120 Hz.
const EXT := 0xb8
const MAX_FLAGS := 16
var names := {}
var pins := {}
var flags := PackedVector2Array()
var next := 0
var carrier := 0
var sick := {}
var grace := 0.
var wheelie := 0.
var air := 0.
var rotation := 0.
var alternate := false


func reset(rematch := false):
	if not rematch:
		flags.clear()
	next = 0
	sick.clear()
	carrier = 0
	grace = 0.
	wheelie = 0.
	air = 0.
	rotation = 0.


func name_for(room, id: int) -> String:
	var seat := "P%d" % (room.seats.get(id,0)+1)
	return names[id]+" "+seat if names.has(id) else seat


func write(g, r, packet: PackedByteArray):
	alternate = not alternate
	if alternate and (r.kind<r.TAG or not r.owner):
		g.session.camp.extend(g.session,packet)
		if packet.size()>316:
			return
	packet[49] = EXT
	packet[50] = g.prefs.values[8]
	if g.atlas.has_pin:
		packet[51] = 1
		packet.encode_float(52,g.atlas.pin.x)
		packet.encode_float(56,g.atlas.pin.y)
	if r.owner!=g.session.room.you:
		return
	if r.kind==r.COURSE:
		packet[60] = flags.size()
		for j in flags.size():
			packet.encode_float(61+8*j,flags[j].x)
			packet.encode_float(65+8*j,flags[j].y)
	if r.kind in [r.INFECTION,r.TAG]:
		packet.encode_u16(192,carrier)
		var count := 0
		for id in sick:
			if count==10:
				break
			packet.encode_u16(195+count*2,id)
			count += 1
		packet[194] = count


func rider_info(g,id: int,data: PackedByteArray):
	if data[49]!=EXT:
		return
	if data[50]<g.prefs.NAMES.size():
		names[id] = g.prefs.NAMES[data[50]]
	var p := Vector2(data.decode_float(52),data.decode_float(56))
	if data[51]==1 and p.is_finite() and g.inside_area(p):
		pins[id] = p
	else:
		pins.erase(id)


func course(g,data: PackedByteArray) -> PackedVector2Array:
	var result := PackedVector2Array()
	if data[49]!=EXT or data[60]>MAX_FLAGS:
		return result
	for i in data[60]:
		var p := Vector2(data.decode_float(61+i*8),data.decode_float(65+i*8))
		if not p.is_finite() or not g.inside_area(p):
			return PackedVector2Array()
		result.append(p)
	return result


func tags(room, data: PackedByteArray):
	if data[49]!=EXT or data[194]>10:
		return
	carrier = data.decode_u16(192)
	sick.clear()
	for n in data[194]:
		var id := data.decode_u16(195+2*n)
		if room.seats.has(id):
			sick[id] = true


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
	flags.append(point)
	g.notify_user("Gate %d placed   /   Pause to finish the route" % flags.size())


func target(r) -> Vector2:
	return flags[next] if r.kind==r.COURSE and next<flags.size() else r.goal


func model(g,id: int):
	if id==g.session.room.you:
		return g.riders[0]
	var peer = g.session.peers.get(id)
	if peer and Time.get_ticks_msec()-peer.seen < 450:
		return peer.model
	return null


func contacts(g,r,dt: float):
	if not r.roster or r.owner!=g.session.room.you:
		return
	if not r.roster.has(carrier):
		carrier = r.owner if r.roster.has(r.owner) else r.roster.keys().min()
		sick[carrier] = true
		grace = 2.
	grace = maxf(0.,grace-dt)
	if grace>0.:
		return
	for id in r.roster:
		if not (sick.has(id) if r.kind==r.INFECTION else id==carrier):
			continue
		var source = model(g,id)
		if not source or source.disabled>0.:
			continue
		for other in r.roster:
			if id==other or (r.kind==r.INFECTION and sick.has(other)):
				continue
			var b = model(g,other)
			if b and b.disabled<=0. and source.p.distance_squared_to(b.p)<12.25:
				if r.kind==r.TAG:
					carrier = other
					grace = 2.
				else:
					sick[other] = true
					grace = .55
				return


func score(g,r,dt: float) -> bool:
	var m = g.riders[0]
	var me: int = g.session.room.you
	if m.disabled>0.:
		air = 0.
		rotation = 0.
		wheelie = 0.
		return false
	match r.kind:
		r.COURSE:
			if next>=flags.size():
				return false
			if Vector2(m.p.x,m.p.z).distance_to(flags[next])<13.:
				next += 1
				g.notify_user("Gate %d / %d" % [next,flags.size()])
		r.TAG,r.INFECTION:
			if carrier and not (me==carrier if r.kind==r.TAG else sick.has(me)):
				r.score += dt
		r.CONVOY:
			var lead = model(g,r.owner)
			if lead and lead.v.length()>4.5:
				for id in r.roster:
					if id==r.owner or (me!=r.owner and id!=me):
						continue
					var escort = model(g,id)
					if escort and escort.v.length()>3. and escort.p.distance_to(lead.p)<36.58:
						r.score += dt
						break
		r.STUNT:
			if not m.grounded:
				air += dt
				rotation += dt*m.spin.length()
				wheelie = 0.
			else:
				if air>.22:
					r.score += 45.*air + 75.*floor(rotation/5.7)
				air = 0.
				rotation = 0.
				wheelie = wheelie+dt if m.basis.z.y>.32 and m.v.length()>3. else 0.
				r.score += dt*(15.*minf(1.,absf(m.drift_angle())) + (14. if wheelie>.24 else 0.))
			r.score = minf(4095.,r.score)
		_:
			return false
	return true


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
