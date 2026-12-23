extends RefCounted

# Opt-in room events. The marker owner announces the course and the
# countdown. Every rider clocks their own run at physics rate. Scores are
# for friendly competition only and cannot grant credits or edit saves.
const MAGIC := 0x314353fe
const SIZE := 316
const CampCodec := preload('res://src/network/room_camp.gd').CODEC
const RATE := .235
const TYPES := ["Hill climb", "Drag race", "Long jump", "King of the hill", "Tow rescue", "Tag", "Infection", "Convoy", "Stunt jam", "Gate race", "Red Basin MX"]
enum { CLIMB, DRAG, JUMP, CROWN, RESCUE, TAG, INFECTION, CONVOY, STUNT, COURSE, MOTO }
var copper
var extra := preload("res://src/gameplay/room_play.gd").new()
var run = extra.run
var circuit = run.Circuit
enum { FREE, OPEN, COUNT, LIVE, RESULTS }
var kind: int:
	get: return run.Kind
	set(value): run.Kind = value
var phase: int:
	get: return run.Phase
	set(value): run.Phase = value
var owner: int:
	get: return run.Owner
	set(value): run.Owner = value
var serial: int:
	get: return run.Serial
	set(value): run.Serial = value
var start: Vector2:
	get: return run.Start
	set(value): run.Start = value
var goal: Vector2:
	get: return run.Goal
	set(value): run.Goal = value
var marking: bool:
	get: return run.Marking
	set(value): run.Marking = value
var playing: bool:
	get: return run.Playing
	set(value): run.Playing = value
var delay := 0.
var elapsed: float:
	get: return run.Elapsed
	set(value): run.Elapsed = value
var score: float:
	get: return run.Score
	set(value): run.Score = value
var trap: Dictionary = run.Trap
var roster: Dictionary = run.Roster
var offset_ready := false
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
	return run.Race


func duration() -> float:
	return run.Duration


func clear(rematch := false):
	run.Reset(rematch)


func abandon(g):
	if owner == g.session.room.you:
		clear()
	else:
		playing = false
		run.Withdraw(g.session.room.you)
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
	var out: PackedByteArray = run.Beacon(MAGIC, g.sand.clock + g.sand.sky_offset, g.riders[0].livery,
			g.session.room.you, g.prefs.values[8], g.atlas.has_pin, g.atlas.pin)
	extra.extend(g, self, out)
	if copper and out.size()==SIZE:copper.write(out,self)
	return out


func receive(g, id: int, data: PackedByteArray):
	var room = g.session.room
	if not id or not room.seats.has(id) or id == room.you or data.size() != SIZE or data.decode_u32(0) != MAGIC:
		return
	if copper and (data[49]==CampCodec or not copper.read(id,data)):return
	if data[49] == extra.EXT and data[50] < g.prefs.NAMES.size():
		extra.names[id] = g.prefs.NAMES[data[50]]
	if data[41] < 5:
		liveries[id] = data[41]
	var day := data.decode_float(4)
	if id == room.seats.keys().min() and day >= 0. and day <= 720. and g.weather == 5:
		var delta := wrapf(day - g.sand.clock - g.sand.sky_offset, -360., 360.)
		g.sand.sky_offset += delta if not offset_ready else clampf(delta * .12, -.03, .03)
		offset_ready = true
	run.Receive(data, id, room.seats, copper != null, g.area_center, g.HALF_WIDTH - 4.)
	if run.Invitation:
		g.notify_user("%s   /   Join from the ride menu" % TYPES[kind])
	if run.Countdown:
		g.status_time = 0.
	if run.RingScores:
		copper.scoreboard(self, data)


func step(g, dt: float):
	var room = g.session.room
	delay -= dt
	if delay <= 0.:
		delay = RATE
		room.send_frame(packet(g))
	if not owner:
		return
	var me: int = room.you
	if not run.Advance(dt, owner, me, playing, room.seats):
		if run.Credit:
			g.pit.book[0].rounds += 1
		if run.LostOwner:
			g.notify_user("Challenge closed   /   Free ride continues")
		if run.Closed:
			clear()
		return
	if kind in [TAG, INFECTION]:
		extra.contacts(g, self, dt)
	var ring: bool = copper != null and kind == TAG
	if ring:
		copper.score_tag(self, dt)
	elif playing:
		_score(g, dt)
	run.CompleteTick(me, owner, playing and not ring)


func _score(g, dt: float):
	if kind in [CONVOY, CROWN]:
		extra.sample(g, self)
	var before: int = run.Next
	var towing: bool = kind == RESCUE and g.tow.attached and roster.has(g.session.partner)
	run.ScoreTick(g.riders[0].physics, g.session.room.you, owner, dt, start, goal, towing)
	if run.Next != before:
		g.notify_user("Gate %d / %d" % [run.Next, extra.flags.size()])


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
