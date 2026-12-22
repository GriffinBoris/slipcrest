extends RefCounted

# Opt-in room events. The marker owner announces the course and the
# countdown. Every rider clocks their own run at physics rate. Scores are
# for friendly competition only and cannot grant credits or edit saves.
const MAGIC := 0x314353fe
const SIZE := 316
const CampCodec := preload('res://src/room_camp.gd').CODEC
const RATE := .235
const TYPES := ["Hill climb", "Drag race", "Long jump", "King of the hill", "Tow rescue", "Tag", "Infection", "Convoy", "Stunt jam", "Gate race", "Red Basin MX"]
enum { CLIMB, DRAG, JUMP, CROWN, RESCUE, TAG, INFECTION, CONVOY, STUNT, COURSE, MOTO }
var copper
var circuit:=preload("res://src/basin_mx.gd").new()
var extra := preload("res://src/room_play.gd").new()
enum { FREE, OPEN, COUNT, LIVE, RESULTS }
var kind := CLIMB
var phase := FREE
var owner := 0
var serial := 0
var start := Vector2.ZERO
var goal := Vector2.ZERO
var marking := false
var playing := false
var delay := 0.
var elapsed := 0.
var score := 0.
var trap_mph := 0.
var trap := {}
var flight_time := 0.
var flight := false
var launch := Vector2.ZERO
var roster := {}
var seen := {}
var sync_age := 0.
var offset_ready := false
var crossed := false
var logged := false
var liveries := {}


func action(me: int) -> String:
	if marking:
		return "Set finish"
	if not owner:
		return "Challenge"
	if owner == me:
		return ["","Start challenge","Cancel challenge","End challenge","Rematch"][phase]
	if phase == OPEN and not playing:
		return "Join challenge"
	if playing and phase != RESULTS:
		return "Withdraw"
	return "View standings"


func status(me: int) -> String:
	if not owner:
		return TYPES[kind] if not marking else ""
	if owner == me and phase == OPEN:
		return "%d ready" % roster.size()
	return TYPES[kind]


func hint(me: int) -> String:
	if marking and kind==COURSE:
		return "Use Place gate along your line. Pause to set the finish."
	if marking:
		return "Ride to the finish   /   Place it here, at least 100 ft from the start."
	if not owner:
		return ["Set start here, then ride to the summit.", "Set start here, then ride to the finish.",
			"Land the longest clean jump in 60 seconds, anywhere.",
			"Hold this hill for 60 seconds. Only uncontested time counts.",
			"Mark start and destination. Tow a teammate across the finish.",
			"Bump another rider to pass it on. Most time free wins.",
			"The starter is infected. Touch to spread. Survive the longest.",
			"Stay within 120 ft of the moving leader. Ride above 10 mph.",
			"Land spins, ride wheelies and link slides for 60 seconds.",
			"Mark a start. Place up to 16 gates as you ride, then mark a finish.",
			"Race two laps through the banked circuit."][kind]
	if phase == OPEN:
		if me == owner:
			return "Start a 4-second countdown when everyone is ready."
		return "Join at the start, or keep riding to spectate." if race() else "Join from here, or keep riding to spectate."
	return "Standings update live. Close the menu to return to the ride."


func race() -> bool:
	return kind in [DRAG, CLIMB, RESCUE, COURSE, MOTO]


func duration() -> float:
	return 150. if race() else 60.


func clear(rematch := false):
	extra.reset(rematch)
	phase = FREE
	owner = 0
	playing = false
	marking = false
	flight = false
	roster.clear()
	trap.clear()
	trap_mph = 0.
	flight_time = 0.
	seen.clear()
	elapsed = 0.
	score = 0.
	crossed = false
	logged = false


func abandon(g):
	if owner == g.session.room.you:
		clear()
	else:
		playing = false
		roster.erase(g.session.room.you)
		flight = false
		marking = false


func interrupted(g):
	if playing and phase in [COUNT, LIVE, OPEN]:
		if phase == LIVE and race() and score > 0.:
			return
		abandon(g)
		g.notify_user("Challenge entry withdrawn")


func place(g):
	var m = g.riders[0]
	var at := Vector2(m.p.x, m.p.z)
	if m.disabled > 0. or not g.inside_area(at):
		g.notify_user("Recover inside the district first")
		return
	if not marking:
		start = at
		if race():
			marking = true
			g.resume()
			g.notify_user("Ride to the finish   /   Pause to set the gate")
			return
	goal = at
	if kind==COURSE and (not extra.flags or extra.flags[-1].distance_to(at)<15.24):
		g.notify_user("Place a gate, then ride 50 ft to the finish")
		return
	if race() and start.distance_to(goal) < 30.48:
		g.notify_user("Place the finish at least 100 ft away")
		return
	open(g)


func open(g):
	clear(kind==COURSE)
	owner = g.session.room.you
	serial = randi_range(1, 2147483647)
	phase = OPEN
	enroll(g)


func enroll(g):
	var room = g.session.room
	if copper and kind in [TAG,MOTO]:
		copper.position(self)
	elif race():
		var unit: Vector2 = ((extra.flags[0] if kind==COURSE and extra.flags else goal) - start).normalized()
		var yaw := atan2(unit.x, unit.y)
		var lane := Vector2(unit.y, -unit.x)
		var seat: int = room.seats[room.you]
		# Alternating slots across a common line, 19.7 ft apart.
		var slot := (seat + 1) / 2 * (1 if seat % 2 else -1)
		var at := start + lane * (slot * 6.)
		if not g.inside_area(at):
			g.notify_user("Start line too close to the district edge")
			if room.you == owner:
				clear()
			return
		g.session.unhook(g)
		g.session.discontinuity(g)
		g.riders[0].spawn(at, yaw)
	playing = true
	score = 0.
	roster[room.you] = 0.
	g.resume()
	g.notify_user("Challenge open   /   Invite riders from the ride menu" if owner == room.you else "Ready for the countdown")


func press(g, cmd: String):
	if cmd != "ok":
		if not owner and not marking:
			kind = posmod(kind + (1 if cmd == "right" else -1), MOTO)
		return
	var me: int = g.session.room.you
	if not owner:
		place(g)
	elif owner != me:
		if phase == OPEN and not playing:
			enroll(g)
		elif playing and phase != RESULTS:
			abandon(g)
			g.resume()
		else:
			g.resume()
	elif phase == OPEN:
		if kind in [RESCUE,TAG,INFECTION,CONVOY] and roster.size() < 2:
			g.notify_user("Wait for a teammate to join")
			return
		phase = COUNT
		g.status_time = 0.
		elapsed = -4.
		g.resume()
	elif phase == RESULTS:
		open(g)
	elif phase == LIVE:
		phase = RESULTS
		elapsed = duration()
		g.resume()
	else:
		clear()
		g.resume()


func held() -> bool:
	return playing and (race() or (copper and kind==TAG)) and phase in [OPEN, COUNT]


# One compact, repeated beacon under the relay's 40 Hz budget with the
# 30 Hz vehicle stream and 4 Hz worm. Non-vehicle frames are never retained
# as sand history. No strings, scene paths or objects come from a peer.
func packet(g) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(SIZE)
	out.encode_u32(0, MAGIC)
	out.encode_float(4, fposmod(g.sand.clock + g.sand.sky_offset, 720.))
	out.encode_u16(8, owner)
	out.encode_u32(10, serial)
	out[14] = kind
	out[15] = phase
	out[16] = int(playing)
	out.encode_float(17, minf(150., elapsed))
	out.encode_float(21, score)
	out.encode_float(25, start.x)
	out.encode_float(29, start.y)
	out.encode_float(33, goal.x)
	out.encode_float(37, goal.y)
	out[41] = g.riders[0].livery
	out[48] = clampi(roundi(trap_mph),0,255)
	extra.write(g,self,out)
	if copper and out.size()==SIZE:copper.write(out,self)
	return out


func receive(g, id: int, data: PackedByteArray):
	var room = g.session.room
	if not id or not room.seats.has(id) or id == room.you or data.size() != SIZE or data.decode_u32(0) != MAGIC:
		return
	if copper and (data[49]==CampCodec or not copper.read(id,data)):return
	extra.rider_info(g,id,data)
	if data[41] < 5:
		liveries[id] = data[41]
	var day := data.decode_float(4)
	if id == room.seats.keys().min() and day >= 0. and day <= 720. and g.weather == 5:
		var delta := wrapf(day - g.sand.clock - g.sand.sky_offset, -360., 360.)
		g.sand.sky_offset += delta if not offset_ready else clampf(delta * .12, -.03, .03)
		offset_ready = true
	var host := data.decode_u16(8)
	var token := data.decode_u32(10)
	var type := data[14]
	var state := data[15]
	var time := data.decode_float(17)
	var result := data.decode_float(21)
	if owner == id and host != id:
		clear()
		return
	if not host or not token or type >= TYPES.size() or state < OPEN or state > RESULTS or data[16] > 1:
		return
	if not (time >= -4.1 and time <= 151. and result >= 0. and result < 4096.):
		return
	if type==MOTO and not copper:return
	if copper and type not in copper.KINDS:return
	if id == host:
		# Concurrent invitations converge on the older seat. A live
		# challenge cannot be displaced by another incoming invitation.
		if owner and owner != host and (owner < host or phase != OPEN):
			return
		var a := Vector2(data.decode_float(25), data.decode_float(29))
		var b := Vector2(data.decode_float(33), data.decode_float(37))
		if not a.is_finite() or not b.is_finite() or not g.inside_area(a) or not g.inside_area(b):
			return
		if type in [DRAG, CLIMB, RESCUE, COURSE] and a.distance_to(b) < 30.47:
			return
		if owner != host or token != serial:
			var flags := extra.course(g,data) if type==COURSE else PackedVector2Array()
			if type==COURSE and flags.is_empty():
				return
			clear()
			extra.flags = flags
			owner = host
			serial = token
			kind = type
			start = a
			goal = b
			if state == OPEN:
				g.notify_user("%s   /   Join from the ride menu" % TYPES[kind])
		if type != kind or state < phase or a != start or b != goal:
			return
		if type in [TAG,INFECTION]:
			extra.tags(room,data)
			if copper and type==TAG:copper.scoreboard(self,data)
		sync_age = 0.
		if phase != state and (state == COUNT or phase < COUNT or state == RESULTS):
			elapsed = time
			if state == COUNT:
				g.status_time = 0.
		phase = state
	if host != owner or token != serial or type != kind:
		return
	if data[16]:
		seen[id] = 0.
		if not (copper and type==TAG and roster.has(id)):
			roster[id] = result
		trap[id] = data[48]
	else:
		roster.erase(id)


func step(g, dt: float):
	var room = g.session.room
	delay -= dt
	if delay <= 0.:
		delay = RATE
		room.send_frame(packet(g))
	if not owner:
		return
	var me: int = room.you
	sync_age += dt
	if not room.seats.has(owner) or (me != owner and sync_age > 4.):
		clear()
		g.notify_user("Challenge closed   /   Free ride continues")
		return
	for id in seen.keys():
		seen[id] += dt
		if not room.seats.has(id) or seen[id] > 4.:
			roster.erase(id)
			seen.erase(id)
	if phase == RESULTS:
		if not logged and playing and (not race() or score > 0.):
			g.pit.book[0].rounds += 1
			logged = true
		elapsed += dt
		if elapsed > duration() + 25.:
			clear()
		return
	if phase == OPEN:
		elapsed += dt
		if elapsed > 120.:
			clear()
		return
	elapsed += dt
	if elapsed < 0.:
		return
	phase = LIVE
	if kind in [TAG,INFECTION]:
		extra.contacts(g,self,dt)
	if copper and kind==TAG:
		copper.score_tag(self,dt)
	elif playing:
		_score(g, dt)
		roster[me] = score
		trap[me] = roundi(trap_mph)
	if owner != me:
		return
	var finished: bool = race() and roster.size() > 0 and roster.values().min() > 0.
	if elapsed >= duration() or finished:
		phase = RESULTS
		elapsed = duration()


func _score(g, dt: float):
	if extra.score(g,self,dt):
		return
	var m = g.riders[0]
	var at := Vector2(m.p.x, m.p.z)
	if m.disabled > 0.:
		flight = false
		return
	if kind==MOTO:
		if not circuit.done:
			circuit.advance(at,dt,m.disabled<=0.)
			if circuit.done:score=circuit.elapsed
		return
	if kind == JUMP:
		if not flight and not m.grounded:
			launch = at
			flight = true
			flight_time = 0.
		if flight and not m.grounded:
			flight_time += dt
		elif flight and m.grounded:
			if flight_time >= .26:
				score = maxf(score, launch.distance_to(at))
			flight = false
		return
	if kind == CROWN:
		if not m.grounded or at.distance_to(goal) > 13.:
			return
		for id in roster:
			if g.session.peers.has(id):
				var other = g.session.peers[id].model
				if other.grounded and Vector2(other.p.x,other.p.z).distance_to(goal) <= 13.:
					return
		score += dt
		return
	if score > 0.:
		return
	var nose: Vector2 = (goal - (extra.flags[-1] if kind==COURSE and extra.flags else start)).normalized()
	var dist := at - goal
	var before := crossed
	crossed = dist.dot(nose) >= 0.
	if before or not crossed or absf(dist.cross(nose)) > (13. if kind==COURSE else 37.):
		return
	if kind == RESCUE and (not g.tow.attached or not roster.has(g.session.partner)):
		return
	trap_mph = m.speed() * .621371192
	score = maxf(.001, elapsed)


func standings() -> Array:
	var ids := roster.keys()
	ids.sort_custom(func(a,b):
		var x: float = roster[a]
		var y: float = roster[b]
		if x == y:
			return a < b
		return x > 0. and (y <= 0. or x < y) if race() else x > y)
	return ids


func label(value: float) -> String:
	if kind==STUNT:
		return "%d PTS" % roundi(value)
	if kind == JUMP:
		return "%d FT" % roundi(value / .3048)
	return "—" if race() and value <= 0. else "%.2f S" % value


func draw(ui, size: Vector2, menu := false):
	var g = ui.game
	var room = g.session.room
	if not owner:
		if marking and not menu:
			var key: String = g.controls.hint(g.controls.slots[0],"gate")
			var undo: String = g.controls.hint(g.controls.slots[0],"undo")
			ui.txt(Vector2(size.x*.5,156.),"%s   FINISH      /      %s   CANCEL" % [key,undo],24,ui.YELLOW,ui.DISPLAY,1,4)
		return
	var x := size.x - 334.
	var y := 244. if menu else 94.
	var ids := standings()
	var count := ids.size() if menu or phase == RESULTS else mini(3, ids.size())
	var title: String = TYPES[kind].to_upper()
	var caption := "%d IN" % ids.size()
	match phase:
		COUNT: caption = "GO" if elapsed >= 0. else str(ceili(-elapsed))
		LIVE: caption = "%.1f S" % (elapsed if race() else maxf(0.,duration()-elapsed))
		RESULTS: caption = "RESULTS"
	ui.box(x, y, 298., 54. + 30. * count, Color("081320db"))
	ui.box(x, y, 5., 54. + 30. * count, ui.ORANGE)
	ui.txt(Vector2(x+16., y+32.), title, 23, ui.PAPER, ui.DISPLAY)
	ui.txt(Vector2(x+278., y+32.), caption, 20, ui.YELLOW, ui.body, 2)
	for i in count:
		var id: int = ids[i]
		var hue: Color = ui.CYAN if id == room.you else ui.PAPER
		var who := extra.name_for(room,id) if id!=room.you else "You"
		if kind==DRAG:
			who = "P%d" % (room.seats.get(id,0)+1)
		var entry := "%02d   %s" % [i+1,who]
		ui.txt(Vector2(x+17., y+62.+30.*i), entry, ui.fit(entry,ui.body,18,151.), hue)
		if kind == DRAG and roster[id] > 0.:
			ui.txt(Vector2(x+103.,y+62.+30.*i),"%d MPH" % trap.get(id,0),16,ui.DIM)
		ui.txt(Vector2(x+278., y+62.+30.*i), label(roster[id]), 20, hue, ui.body, 2)
	if menu:
		return
	if phase == OPEN:
		var text := "PAUSE   /   JOIN" if not playing else ("PAUSE   /   START" if owner == room.you else "WAITING FOR START")
		ui.txt(Vector2(x+148., y+86.+30.*count), text, 23, ui.CYAN, ui.DISPLAY, 1, 4)
	var rider = g.riders[0]
	if rider.disabled > 0.:
		return
	if (rider.bogged or g.tow.attached) and not (kind == RESCUE and phase == LIVE):
		return
	if playing and phase in [COUNT, LIVE] and elapsed <= .75:
		ui.txt(Vector2(size.x*.5, 252.), str(ceili(-elapsed)) if elapsed < 0. else "GO", 108, ui.YELLOW, ui.DISPLAY, 1, 6)
		return
	if playing and phase==LIVE and kind>=TAG:
		ui.txt(Vector2(size.x*.5,151.),extra.cue(g,self),25,ui.YELLOW,ui.DISPLAY,1,4)
	if not playing or kind in [JUMP,TAG,INFECTION,CONVOY,STUNT] or phase == RESULTS or (race() and score > 0.):
		return
	var camera: Camera3D = g.cameras[0]
	var point := extra.target(self)
	var target := Vector3(point.x, g.sand.height(point.x,point.y)+3., point.y)
	var delta := target - camera.position
	var pos := Vector2(85. if delta.dot(camera.basis.x)<0. else size.x-85.,size.y*.49)
	if not camera.is_position_behind(target):
		pos = camera.unproject_position(target) * size / camera.get_viewport().get_visible_rect().size
		pos = pos.clamp(Vector2(92.,215.),size-Vector2(92.,212.))
	if pos.x >= x-69. and pos.y < y+141.+30.*count:
		pos.y = y+141.+30.*count
	var range_ft := roundi(Vector2(g.riders[0].p.x,g.riders[0].p.z).distance_to(point)/.3048)
	ui.txt(pos, "◆", 32, ui.YELLOW, ui.body, 1, 4)
	var distance := "%d FT" % range_ft
	if kind == CLIMB:
		var rise := roundi((target.y - 3. - g.riders[0].p.y + g.riders[0].com)/.3048)
		distance += "   /   %+d FT" % rise
		pos.x = clampf(pos.x,134.,size.x-134.)
	elif kind == RESCUE and not g.tow.attached:
		distance = "ATTACH TOW"
	ui.txt(pos-Vector2(0.,36.),distance,24,ui.PAPER,ui.DISPLAY,1,4)
