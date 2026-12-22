extends Node2D
const DISPLAY = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
var body := FontVariation.new()
const PAPER = Color("f7f4ec")
const INK = Color("101820")
const DIM = Color("b6bec5")
const ORANGE = Color("ff561d")
const CYAN = Color("4ad9ff")
const YELLOW = Color("ffcf50")
const SHADOW = Color("100c12ab")
var game
const MPH := .621371192
const MILES := 1. / 1609.344
const FEET := 1. / .3048
const INCHES := 1. / .0254


func _ready():
	# The variable font starts at weight 100. 480 holds up at couch distance.
	body.base_font = preload("res://assets/fonts/Outfit.ttf")
	body.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): 480}


func txt(p: Vector2, s: String, px: int, c := PAPER, f: Font = body, align := 0, out := 0):
	if align:
		p.x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * align * .5
	if out:
		draw_string_outline(f, p.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, out, SHADOW)
	draw_string(f, p.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)


func box(x: float, y: float, w: float, h: float, c: Color):
	draw_rect(Rect2(x, y, w, h), c)


func slash(x: float, y: float, w: float, h: float, c: Color, cut := 11.):
	draw_colored_polygon(
		PackedVector2Array(
			[Vector2(x + cut, y), Vector2(x + w, y), Vector2(x + w - cut, y + h), Vector2(x, y + h)]
		),
		c
	)


func gradient(x: float, y: float, w: float, h: float, a: Color, b: Color, horizontal := true):
	var p := PackedVector2Array(
		[Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]
	)
	draw_polygon(p, PackedColorArray([a, b, b, a] if horizontal else [a, a, b, b]))


func mark(x: float, y: float, scale_factor: float):
	for k in 3:
		slash(
			x + k * 18 * scale_factor,
			y,
			30 * scale_factor,
			25 * scale_factor,
			ORANGE,
			18 * scale_factor
		)


func _draw():
	if game == null:
		return
	var screen := get_viewport_rect().size
	var scale_factor := minf(screen.x / 1600., screen.y / 900.)
	var size := screen / scale_factor
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
	if game.mode == game.Mode.FRIEND:
		game.lobby.draw(self, size)
	elif game.mode == game.Mode.RIDE:
		if game.views.is_empty():
			return
		if game.hud:
			for i in game.active:
				var panel: TextureRect = game.panels[i]
				var f := minf(panel.size.x / 820., panel.size.y / 592.) / scale_factor
				f = minf(f, 1.03)
				draw_set_transform(panel.position, 0, Vector2.ONE * f * scale_factor)
				if is_instance_of(game.session,game.GroupRide) and game.session.watching:
					game.session.hud(self,panel.size/(scale_factor*f))
				elif game.prefs.values[6]==1:
					txt(Vector2(36.,panel.size.y/(scale_factor*f)-36.),"%03d MPH" % roundi(game.riders[i].speed()*MPH),38,PAPER,DISPLAY,0,5)
					if i==0 and is_instance_of(game.session,game.GroupRide):
						game.session.hud(self,panel.size/(scale_factor*f))
				else:
					if game.prefs.values[6]==2:
						box(0,panel.size.y/(scale_factor*f)-167.,panel.size.x/(scale_factor*f),167.,Color("050a12c9"))
					dashboard(i, panel.size / (scale_factor * f))
				if not (is_instance_of(game.session,game.GroupRide) and game.session.watching):
					game.atlas.guide(self,panel.size/(scale_factor*f),i)
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
			game.rear_view.draw(self,size)
		game.prefs.diagnostic(self,size)
		if game.active == 2:
			if game.layout == 1:
				box(size.x * .5 - 2, 0, 4, size.y, INK)
			else:
				box(0, size.y * .5 - 2, size.x, 4, INK)
	elif game.mode == game.Mode.REPLAY:
		replay_bar(size)
	elif game.mode == game.Mode.WALK:
		gradient(0, size.y - 128, size.x, 128, Color("08111b00"), Color("08111bea"), false)
		txt(
			Vector2(68, size.y - 69),
			"WORKSHOP     /     " + game.RIDES[game.riders[0].kind].to_upper(),
			32,
			PAPER,
			DISPLAY,
			0,
			3
		)
		txt(
			Vector2(68, size.y - 32),
			"Left stick / WASD    Move       Right stick / Arrows    Look       B / Esc    Return",
			21,
			PAPER,
			body,
			0,
			3
		)
	elif game.mode in [game.Mode.GARAGE, game.Mode.SHOP]:
		menu(size, false)
	elif game.mode == game.Mode.PAUSE:
		menu(size, true)
	elif game.mode == game.Mode.HELP:
		help(size)
	else:
		join(size)
	if game.mode == game.Mode.GARAGE and (game.updates.opened or game.updates.locked()):
		game.updates.draw(self, size)
	elif game.status_time > 0:
		var level := size.y * .5 - 10. if game.mode == game.Mode.RIDE and game.layout == 2 else 87.
		if game.mode == game.Mode.RIDE and game.session.playing:
			level = 200. if game.tow.attached or game.riders[0].bogged else 111.
		if game.mode == game.Mode.RIDE and (game.rear_view.view or (game.active==1 and (game.riders[0].air>.12 or game.riders[0].landing_time>0.))):
			level = size.y-181.
		if game.mode == game.Mode.PAUSE and is_instance_of(game.session, game.GroupRide):
			txt(Vector2(88., size.y-21.),game.status,21,YELLOW,body,0,3)
		else:
			txt(Vector2(size.x * .5, level), game.status, 26, YELLOW, body, 1, 5)


func menu(s: Vector2, paused: bool):
	var h := s.y
	var shop: bool = game.mode == game.Mode.SHOP
	var online: bool = paused and is_instance_of(game.session, game.GroupRide) and game.session.playing
	if game.atlas.open and game.controls.reconnect<0:
		game.atlas.draw(self,s)
		return
	if online and game.session.picking and game.controls.reconnect < 0:
		riders_panel(s)
		return
	gradient(0, 0, s.x * .66, h, Color("0a1118fb"), Color("0a111800"))
	gradient(0, 0, s.x * .39, h, Color("0c121ae8"), Color("0c121a00"))
	gradient(0, h - 200, s.x, 200, Color("080b1000"), Color("080b10c1"), false)
	if game.prefs.open:
		box(0,0,s.x,h,Color("08121ccc"))
		mark(87,50,1.)
		txt(Vector2(166,74),"SETUP   /   DEVICE",23,PAPER)
		txt(Vector2(76,175),"PREFERENCES",88,PAPER,DISPLAY)
		if game.cursor < game.prefs.values.size():
			var tip: String = game.prefs.TIPS[game.cursor]
			txt(Vector2(710,362),game.prefs.LABELS[game.cursor].to_upper(),54,CYAN,DISPLAY)
			txt(Vector2(712,410),tip,21,PAPER)
	elif paused:
		box(0, 0, s.x, h, Color("060b1264"))
		mark(83, 57, 1.)
		txt(
			Vector2(164, 79),
			(
				"SLIPCREST    /    "
				+ ("TOW RESCUE" if game.training else game.Events.NAMES[game.event.kind].to_upper())
			),
			21,
			PAPER
		)
		txt(Vector2(75, 177), "RIDE MENU" if online else "PAUSED", 94, PAPER, DISPLAY)
		if online:
			game.session.rally.draw(self, s, true)
			var room = game.session.room
			box(s.x - 540., 48., 465., 174., Color("0c141ff2"))
			box(s.x - 540., 48., 6., 174., ORANGE)
			txt(Vector2(s.x - 508., 93.), room.title.to_upper(), 37, PAPER, DISPLAY)
			txt(Vector2(s.x - 103., 91.), "%d / 10" % room.seats.size(), 24, CYAN, body, 2)
			txt(Vector2(s.x - 508., 150.), "RIDE CODE", 23, DIM)
			txt(Vector2(s.x - 103., 162.), room.invite, 56, PAPER, DISPLAY, 2)
			txt(Vector2(s.x - 508., 199.), ("PUBLIC" if room.listed else "UNLISTED") + "    /    Ride stays live", 20, DIM)
	elif shop:
		mark(88, 63, 1.1)
		txt(Vector2(177, 86), "SLIPCREST     /     GARAGE", 21, PAPER)
		var page := "PERFORMANCE" if game.pit.lab else ("RIDER LOG" if game.pit.log_open else "WORKSHOP")
		txt(Vector2(76, 192), page, 104, PAPER, DISPLAY)
		var pilot: int = game.mechanic
		var hue := ORANGE if pilot == 0 else CYAN
		slash(88, 224, 74, 6, hue, 3.)
		txt(
			Vector2(177, 235),
			"RIDER  %02d      /      %s" % [pilot + 1, game.DESCRIPTIONS[game.selection[pilot]]],
			21,
			PAPER
		)
		gradient(0, 0, s.x, 219, Color("090f18a1"), Color("090f1800"), false)
		specs(s)
	else:
		mark(87, 50, 1.)
		txt(Vector2(168, 74), "GARAGE", 23, PAPER)
		txt(Vector2(595, 74), "%d CR" % game.event.credits, 22, CYAN, body, 2)
		txt(Vector2(73, 178), "SLIPCREST", 116, PAPER, DISPLAY)
		if game.best > 0.:
			txt(
				Vector2(s.x - 74, 74),
				(
					"PERSONAL BEST     %.2f S AIR    /    %d MPH"
					% [game.best, roundi(game.best_run * MPH)]
				),
				21,
				PAPER,
				body,
				2,
				4
			)
	var list: Array = game.rows()
	game.cursor = clampi(game.cursor,0,list.size()-1)
	var start: float = (211 if paused else (281 if shop else 217)) + (h - 900.) * .38
	var bounds: Vector2i = game.prefs.draw_tabs(self,list,start)
	start += 87.
	var step := minf(62., floorf((h - start - 103.) / maxi(1,bounds.y-bounds.x)))
	var base := step * .5 + 7.
	var small := step < 42.
	for i in range(bounds.x,bounds.y):
		var y := start + step * (i-bounds.x)
		var chosen: bool = i == game.cursor
		var label: String = list[i]
		var v: String = game.value(label)
		if chosen:
			slash(71, y, 532, step - 5, ORANGE)
			slash(602, y, 18, step - 5, ORANGE)
		else:
			box(83, y, 518, step - 4., Color("131e29af"))
		var x := 110 if chosen else 96
		if label == "Ride":
			txt(
				Vector2(x, y + base + 1),
				"START RIDE" if not game.activity else "START EVENT",
				32,
				PAPER,
				DISPLAY
			)
			for n in 2:
				draw_polyline(
					PackedVector2Array(
						[
							Vector2(548 + n * 11, y + base - 19),
							Vector2(557 + n * 11, y + base - 8),
							Vector2(548 + n * 11, y + base + 2)
						]
					),
					PAPER,
					3.6,
					true
				)
		else:
			txt(
				Vector2(x, y + base),
				"PLAY ONLINE" if label == "Ride with friend" else label.to_upper(),
				25 if small else 28,
				PAPER if chosen else Color("e1e6ed"),
				DISPLAY
			)
		if label == "Copper Run":
			txt(Vector2(576, y + base - 1), "Solo + online", 21, PAPER if chosen else CYAN, body, 2)
		elif label == "Ride with friend":
			txt(Vector2(576, y + base - 1), "1 – 10 riders", 21, PAPER if chosen else CYAN, body, 2)
		elif label == "Teleport to rider":
			txt(Vector2(576, y + base - 1), "View list   ›", 20, PAPER if chosen else CYAN, body, 2)
		elif label == "Updates":
			var highlight: bool = game.updates.phase in ["available", "ready"]
			txt(Vector2(562, y + base - 1), v, 21, CYAN if highlight and not chosen else PAPER, body, 2)
		elif online and label != "Challenge" and label == game.session.rally.action(game.session.room.you):
			txt(Vector2(576, y+base-1),v,20,PAPER if chosen else CYAN,body,2)
		elif v:
			txt(Vector2(519, y + base - 1), v, 21 if small else 23, PAPER, body, 2)
			txt(Vector2(544, y + base - 1), "‹  ›", 23, PAPER if chosen else DIM)
	if game.prefs.open:
		txt(Vector2(89,h-57),"‹  ›    Change        B / Esc    Save and return",21,PAPER)
		return
	var hint := "↑ ↓   Select      ‹ ›   Change      Enter / A   Confirm"
	if shop:
		hint = "Esc / B   Workshop" if game.pit.lab or game.pit.log_open else "‹ ›   Change      Esc / B   Save and return"
	elif list[game.cursor] in ["Swap vehicle", "Swap P1", "Swap P2"]:
		hint = "‹ ›   Choose      A / Enter   Swap here at a stop      B / Esc   Cancel"
	elif list[game.cursor] == "Save camp":
		hint = "Replace your private checkpoint   /   Reopen later in Play Online"
	elif list[game.cursor] == "Updates":
		hint = "A / Enter   Check for updates and manage downloads"
	elif list[game.cursor] == "Ride with friend":
		hint = "A / Enter   Create, browse or join a ride"
	elif online and list[game.cursor] == game.session.rally.action(game.session.room.you):
		hint = game.session.rally.hint(game.session.room.you)
	elif list[game.cursor] == "Teleport to rider":
		hint = "Choose a rider, then A / Enter to travel or X / C to watch."
	elif list[game.cursor] == "Copper Run":
		hint = "Enter / A   Ride the route, race Red Basin MX or tune a 4×4."
	elif list[game.cursor] == "Desert map":
		hint = "Pick a rider’s pin or share your own." if online else "Pin a stop, find salvage or fast travel to a drop."
	elif list[game.cursor] == "Recovery call":
		hint = "Find a stranded quad and tow it 60 ft for 125 CR."
	elif list[game.cursor] == "Winch":
		hint = "Reel the strap in at low speed. It stops when the line is tight."
	elif list[game.cursor] == "Sandworms":
		var pad: String = game.controls.hint(0,"hud")
		var key: String = game.controls.hint(game.Keys.LEFT,"hud")
		hint = "Free ride   /   Hold %s or %s to toggle. Dodge on orange." % [pad,key]
	elif list[game.cursor] == "Vibration":
		hint = "Controller feedback   /   Separate from camera shake"
	elif list[game.cursor] == "Map size":
		hint = "Compact    /    5.1 miles across      Open    /    Full desert"
	elif list[game.cursor] == "Activity" or (list[game.cursor] == "Ride" and game.activity):
		hint = (
			"‹ ›   Choose an activity      ↑   Back to Start"
			if list[game.cursor] == "Activity"
			else "Enter / A   Start"
		)
	elif list[game.cursor] == "Replay / Photo":
		hint = "Watch the last 12 seconds or capture a photo."
	elif list[game.cursor] == "Weather":
		hint = (
			"Dusk ride takes three minutes from sunset to full night."
			if game.weather == 4
			else "12-minute day cycle   /   Watch for a dust front after sunrise."
			if game.weather == 5
			else "‹ ›   Day, sunset, night, sandstorm, dusk ride or day cycle"
		)
	elif list[game.cursor] == "Dune seed":
		hint = "‹ ›   Adjust      A / Enter   New desert"
	elif list[game.cursor] == "Workshop":
		hint = "Enter / A    Tune tires, pressure, power and suspension"
	elif list[game.cursor] == "Tow rescue":
		hint = "‹ ›   Choose distance     Enter / A   Start rescue"
	elif list[game.cursor] == "Mark start":
		hint = "Park both axles on sand. Return via Drop zone → Marked line."
	elif list[game.cursor]=="Desert map":
		hint = "Share a waypoint with the room" if online else "Plan a route, fast travel or find salvage"
	elif list[game.cursor]=="Recovery call":
		hint = "Tow a buried quad 60 ft for 125 CR"
	elif list[game.cursor]=="Winch":
		hint = "Reel in slowly under tension. Stops when loaded."
	elif paused:
		hint = "Enter / A   Select      Esc / B   Resume"
	txt(Vector2(89, h - 57), hint, 21, Color("d4dde4"))
	if (
		not paused
		and not shop
		and (list[game.cursor] == "Activity" or (list[game.cursor] == "Ride" and game.activity))
	):
		var k: int = game.activity
		var best: String = ""
		var key: String = game.Events.record_key(k)
		if key in game.event.records:
			best = (
				("BEST    %d PTS" if k == game.Events.STYLE else "BEST    %.2f S")
				% game.event.records[key]
			)
		elif k == game.Events.FOLLOW:
			best = "TWO RIDERS    /    10 FLAGS"
		txt(Vector2(s.x - 74, h - 148), best, 23, YELLOW, DISPLAY, 2, 4)
		txt(Vector2(s.x - 74, h - 92), game.Events.NAMES[k].to_upper(), 56, PAPER, DISPLAY, 2, 4)
		txt(Vector2(s.x - 74, h - 52), game.Events.HELP[k], 21, PAPER, body, 2, 4)
	elif not paused and not shop and list[game.cursor] == "Tow rescue":
		var best := (
			"FIRST ATTEMPT"
			if not game.rescue_best
			else "%d CLEARED     /     BEST    %.2f S" % [game.rescue_count, game.rescue_best]
		)
		txt(Vector2(s.x - 74, h - 146), best, 22, YELLOW, DISPLAY, 2, 3)
		txt(Vector2(s.x - 74, h - 92), "PULL THE QUAD FREE", 57, PAPER, DISPLAY, 2, 4)
		txt(
			Vector2(s.x - 74, h - 52),
			"Hook up and tow the quad %d ft through the flags." % [30, 90, 180][game.rescue_length],
			22,
			PAPER,
			body,
			2,
			3
		)
	elif not paused and not shop and game.overview() >= 0:
		var zone: int = game.overview()
		var xz: Vector2 = game.start_at(zone)
		var rise: float = game.sand.base(xz.x, xz.y) - game.sand.base(xz.x, xz.y + 180.)
		txt(Vector2(s.x - 74, h - 102), game.place_name(zone).to_upper(), 59, PAPER, DISPLAY, 2, 4)
		txt(
			Vector2(s.x - 74, h - 64),
			(
				"SEED   %06d      /      %d FT   %s   IN   590 FT"
				% [game.world_seed, roundi(absf(rise) * FEET), "DROP" if rise > 0 else "CLIMB"]
			),
			21,
			PAPER,
			body,
			2,
			3
		)
	elif not paused and not shop:
		var title: String = "01    /    " + game.RIDES[game.selection[0]]
		if game.layout:
			title += "        02    /    " + game.RIDES[game.selection[1]]
		txt(Vector2(s.x - 72, h - 86), title, 33, PAPER, DISPLAY, 2, 3)
		txt(
			Vector2(s.x - 72, h - 52),
			(
				game.LAYOUTS[game.layout].to_upper()
				if game.layout
				else (
					game.DESCRIPTIONS[game.selection[0]]
					+ "     /     "
					+ game.Events.NAMES[game.activity].to_upper()
				)
			),
			18,
			PAPER,
			body,
			2
		)
	if game.controls.reconnect >= 0:
		join(s)


func specs(s: Vector2):
	var m = game.riders[0]
	var x := s.x - 734.
	var y := s.y - 172.
	var chosen: String = game.rows()[game.cursor]
	var hint := "Changes are saved for this rider and vehicle."
	if game.pit.lab or game.pit.log_open:
		game.pit.draw(self,s)
		return
	if chosen == "Build slot":
		hint = "Three saved setups per rider and vehicle."
	elif chosen == "Performance lab":
		hint = "Tune this build and preview estimated output."
	elif chosen == "Rider log":
		hint = "Records, landmarks and livery unlocks."
	elif chosen in game.PARTS:
		var part: int = game.PARTS.find(chosen)
		var index: int = game.builds[game.mechanic][m.kind][part]
		hint = game.NOTES[part][index]
	elif chosen == "Vehicle":
		hint = [
			"Light on the ground and quick to rotate.",
			"Wide stance and a steady four-wheel landing.",
			"A long wheelbase and a full roll cage.",
			"A light, fast-revving sport quad.",
			"Boost builds as the turbo spools up.",
			"Long travel for high-speed desert runs."
		][m.kind]
	elif chosen == "Gearbox":
		hint = "Manual   •   D-pad up / down to shift, hold R3 for clutch."
	elif chosen == "Walk around":
		hint = "Press A to walk around the workshop."
	elif chosen == "Badges":
		hint = (
			"Workshop collection complete."
			if game.trophies >= 3
			else (
				"Buy trophy %d for %d CR   •   %d CR available"
				% [game.trophies + 1, 300 * (game.trophies + 1), game.event.credits]
			)
		)
	elif chosen == "Exhaust":
		hint = "Choose the exhaust note for this machine."
	elif chosen == "Restore stock":
		hint = "Reset this vehicle for rider %d." % (game.mechanic + 1)
	gradient(0, y - 36, s.x, 208, Color("09162200"), Color("091622cc"), false)
	txt(Vector2(s.x - 70, 105), game.RIDES[m.kind].to_upper(), 56, PAPER, DISPLAY, 2, 4)
	txt(Vector2(s.x - 70, 141), game.DESCRIPTIONS[m.kind], 21, PAPER, body, 2, 3)
	box(x, y, 660, 2, Color("ffffff80"))
	var headings := ["ENGINE", "WEIGHT + RIDER", "BUMP TRAVEL"]
	var metrics := [
		"%d HP" % roundi(m.watts / 745.7),
		"%d LB" % roundi(m.mass * 2.20462),
		"%.1f IN" % (m.travel * INCHES)
	]
	if chosen in ["Motor", "Power"]:
		# Chassis acceleration varies with grade, wheelspin and sand.
		# Compare the requested thrust ceiling and trigger ramp separately.
		headings[1] = "PULL VS STOCK"
		headings[2] = "FULL THROTTLE"
		metrics[1] = "%+d%%" % roundi((m.pull / m.DRAWBAR[m.kind] - 1.) * 100.)
		metrics[2] = "%d MS" % roundi(ceilf(120. / m.throttle_rate) * 1000. / 120.)
	for k in 3:
		txt(Vector2(x + k * 225, y + 33), headings[k], 17, PAPER, body, 0, 3)
		txt(Vector2(x + k * 225, y + 80), metrics[k], 41, PAPER, DISPLAY, 0, 3)
	txt(Vector2(x, y + 124), hint, 22, PAPER, body, 0, 3)


func join(s: Vector2):
	var i: int = game.controls.reconnect
	var lost := i >= 0
	var x := s.x * .5
	var y := s.y * .5
	box(0, 0, s.x, s.y, Color("0a111ad9"))
	mark(x - 33, y - 184, 1.1)
	var title := "RECONNECT RIDER %d" % (i + 1) if lost else "RIDER 2  /  JOIN"
	if game.joining_rescue and not lost:
		title = "TOW RESCUE   /   JOIN"
	txt(Vector2(x, y - 55), title, 89, PAPER, DISPLAY, 1)
	var device: String = game.Keys.label(game.controls.slots[0])
	if not lost:
		var prompt := (
			(
				"P1    %s    /    P2    Buried quad"
				% ["Sand Rail", "Turbo UTV", "Trophy Truck"][game.rescue_length]
			)
			if game.joining_rescue
			else "Rider 1 ready    •    " + device
		)
		txt(Vector2(x, y + 6), prompt, 27, CYAN, body, 1)
	slash(x - 446, y + 51, 892, 79, ORANGE)
	var keys := "M for Keyboard 2" if game.Keys.RIGHT not in game.controls.slots else "Enter for Keyboard 1"
	txt(Vector2(x, y + 101), "Press A on another pad or " + keys, 30, PAPER, body, 1)
	txt(Vector2(x, y + 188), "Backspace / B    Return to garage", 22, DIM, body, 1)


func help(s: Vector2):
	var b = game.controls.binds
	var x := s.x * .5 - 659.
	var y := s.y * .5 - 376.
	box(0, 0, s.x, s.y, Color("091018f3"))
	mark(x, y + 18, 1.)
	txt(Vector2(x + 78, y + 52), "RIDER CONTROLS", 55, PAPER, DISPLAY)
	txt(Vector2(x + 1303, y + 47), "DRIVING   /   %02d  OF  %02d" % [b.row + 1, b.LABELS.size()+1], 23, CYAN, DISPLAY, 2)
	var centers := [589., 864., 1154.]
	for j in 3:
		var name: String = ["KEYBOARD 1", "KEYBOARD 2", "GAMEPAD"][j]
		txt(Vector2(x + centers[j], y + 102), name, 26, ORANGE if j == b.col else DIM, DISPLAY, 1)
	txt(Vector2(x + 15, y + 102), "ACTION", 26, DIM, DISPLAY)
	var count: int = b.LABELS.size() + 1
	var first := clampi(b.row - 6, 0, count - 13)
	for i in range(first, first + 13):
		var top := y + 117. + (i - first) * 39.
		var chosen: bool = b.row == i
		var restore := i == count - 1
		if chosen:
			slash(x, top, 1290, 37, Color("243845"))
			slash(x if restore else x + centers[b.col] - 133., top, 1290 if restore else 266, 37, ORANGE)
		else:
			box(x, top + 37, 1290, 1, Color("ffffff22"))
		var label: String = "Restore all driving defaults" if restore else b.LABELS[i]
		txt(Vector2(x + 16, top + 27), label, 23, PAPER if chosen else DIM)
		if restore:
			continue
		for j in 3:
			var active: bool = chosen and b.col == j
			var value: String = b.label(j, i)
			if active and b.capturing:
				value = "PRESS BUTTON" if b.col == 2 else "PRESS KEY"
			var width := body.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x
			txt(Vector2(x + centers[j], top + 27), value, mini(23, int(23. * 229. / maxf(1., width))),
				PAPER if active or b.mapping[j][i] >= 0 else DIM, body, 1)
	box(x + 1307., y + 117., 4., 504., Color("ffffff27"))
	box(x + 1307., y + 117. + first * 504. / count, 4., 13. * 504. / count, ORANGE)
	var footer: String = b.message
	if b.capturing:
		footer = "Esc or Menu cancels. Choosing a control already in use swaps the two assignments."
	elif footer.is_empty():
		footer = "Bindings apply in solo, split screen and friend rides. Menu navigation stays the same."
	txt(Vector2(x, y + 666), footer, 22, YELLOW)
	txt(Vector2(x, y + 709), "ARROWS / D-PAD    SELECT          ENTER / A    CHANGE          ESC / B    BACK", 26, PAPER, DISPLAY)
	txt(Vector2(x, y + 747), "Esc / Menu    Pause       F11    Fullscreen       Enter    Join as Keyboard 1       M    Join as Keyboard 2", 21, DIM)


func dashboard(i: int, size: Vector2):
	var m = game.riders[i]
	var hue := ORANGE if i == 0 else CYAN
	var h := size.y
	var width := size.x
	gradient(0, 0, width, 116, Color("08111b86"), Color("08111b00"), false)
	gradient(0, h - 168, width, 168, Color("080c1200"), Color("080c1297"), false)
	slash(30, 29, 59, 40, hue, 8.)
	var number := i + 1
	if game.session.playing and is_instance_of(game.session, game.GroupRide):
		var room = game.session.room
		number = int(room.seats.get(room.you,0)) + 1
	txt(Vector2(58, 59), "P%d" % number, 27, PAPER if not i else INK, DISPLAY, 1)
	txt(Vector2(101, 57), game.RIDES[m.kind], 27, PAPER, DISPLAY, 0, 3)
	if game.session.playing:
		game.session.hud(self, size)
	game.hunt.warning(self,i,width)
	var badge: String = "CUSTOM LINE" if game.markers else game.place_name(game.site).to_upper()
	if game.event.kind==game.Events.FREE:
		for j in game.atlas.Points.SITES.size():
			var dist := Vector2(m.p.x,m.p.z)-Vector2(game.atlas.Points.SITES[j])
			if dist.length()<107. or (j==2 and absf(dist.x)<52. and dist.y>=0. and dist.y<408.):
				badge = game.atlas.Points.NAMES[j].to_upper()
	if game.training:
		badge = "TOW RESCUE"
	elif game.event.kind:
		badge = game.Events.NAMES[game.event.kind].to_upper()
	txt(Vector2(width - 33, 54), badge, 24, PAPER, DISPLAY, 2, 3)
	if game.life:
		var nearby: String = game.life.nearby(m.p)
		if nearby:
			txt(Vector2(width - 33, 82), nearby.to_upper(), 19, PAPER, DISPLAY, 2, 2)
	var x := width - 78
	txt(Vector2(x, h - 51), "%03d" % roundi(m.speed() * MPH), 88, PAPER, DISPLAY, 2, 5)
	txt(Vector2(width - 74, h - 52), "MPH", 20, PAPER, DISPLAY, 0, 3)
	for k in 21:
		var col: Color = (hue if k < 17 else YELLOW) if k * 490 < m.rpm else Color("ffffff54")
		slash(width - 234 + k * 9.65, h - 38, 12, 11, col, 5.)
	slash(width - 252, h - 102, 49, 46, hue)
	txt(
		Vector2(width - 228, h - 69),
		"R" if m.throttle < -.12 else str(m.gear),
		31,
		PAPER if not i else INK,
		DISPLAY,
		1
	)
	if m.manual:
		txt(
			Vector2(width - 226, h - 108),
			"CLUTCH" if m.clutch_pressed else "MAN",
			17,
			YELLOW,
			DISPLAY,
			1,
			3
		)
	if m.wear:
		var color := YELLOW if m.temperature >= 113. or m.damage > .28 else PAPER
		var state := "%d°F   /   %d%% HEALTH" % [roundi(m.temperature * 1.8 + 32.), roundi((1.-m.damage)*100.)]
		txt(Vector2(width-36,h-155),state,20,color,DISPLAY,2,3)
		var tyres := ""
		for w in m.wheels:
			tyres += "%02d  " % roundi(100.*(1.-maxf(w.bend,w.tread_loss)))
		txt(Vector2(width-36,h-183),"COOLING   /   %.1f S"%m.cutout if m.cutout>0. else "TIRES   "+tyres,19,YELLOW if m.cutout>0. else DIM,DISPLAY,2,3)
	if m.kind == m.UTV or m.induction == 1:
		var turbo := clampf(m.boost, 0., 1.)
		txt(Vector2(width - 181, h - 119), "BOOST", 16, CYAN, DISPLAY, 0, 3)
		box(width - 127, h - 130, 92, 9, Color("ffffff54"))
		if turbo > .001:
			box(width - 127, h - 130, 92 * turbo, 9, CYAN)
	var camera: String = game.CAMS[game.cameras[i].mode]
	if game.cameras[i].mode == 2 and m.caged():
		camera = "Cockpit"
	txt(Vector2(34, h - 59), "%.2f MI" % (m.total * MILES), 35, PAPER, DISPLAY, 0, 4)
	txt(
		Vector2(35, h - 28),
		camera.to_upper() + "    /    BEST %.2f S" % m.best_air,
		18,
		PAPER,
		body,
		0,
		3
	)
	if m.disabled > 0:
		var key: String = game.controls.hint(game.controls.slots[i], "reset")
		slash(width * .5 - 179, h * .195, 358, 62, Color("141c25ed"))
		txt(
			Vector2(width * .5, h * .195 + 42),
			"%s   RESPAWN    /    %.1f S" % [key, m.disabled],
			33,
			PAPER,
			DISPLAY,
			1
		)
	elif game.event.kind:
		contest(i, size)
	elif game.training or game.tow.attached or m.bogged:
		recovery(i, width)
	elif m.stunt:
		slash(width * .5 - 112, 71, 224, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), m.stunt.to_upper(), 35, YELLOW, DISPLAY, 1)
	elif m.drift_angle() > 0.:
		slash(width * .5 - 112, 71, 224, 53, Color("121b23d9"))
		txt(
			Vector2(width * .5, 110),
			"DRIFT   %d°" % roundi(rad_to_deg(m.drift_angle())),
			35,
			YELLOW,
			DISPLAY,
			1
		)
	elif m.digging:
		slash(width * .5 - 129, 71, 258, 53, Color("121b23d9"))
		txt(
			Vector2(width * .5, 110),
			"DIG    %.1f IN" % (m.rut_depth * INCHES),
			34,
			YELLOW,
			DISPLAY,
			1
		)
	elif m.front_hold > .44 and m.wheels.back().contact and m.wheels.back().slip > 4.:
		slash(width * .5 - 112, 71, 224, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), "BURNOUT", 35, YELLOW, DISPLAY, 1)
	elif m.air > .22:
		var rise := 60. if game.rear_view.view else 0.
		slash(width * .5 - 110, 71+rise, 220, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110+rise), "AIR   %.2f S" % m.air, 36, PAPER, DISPLAY, 1)
	elif m.landing_time > 0 and m.last_air > .49:
		var msg := "%.0f FT    /    %.2f S" % [m.last_distance * FEET, m.last_air]
		var rise := 60. if game.rear_view.view else 0.
		slash(width * .5 - 134, 71+rise, 268, 50, Color("141c25e8"))
		txt(
			Vector2(width * .5, 107+rise),
			msg,
			32,
			YELLOW if m.last_air >= m.best_air else PAPER,
			DISPLAY,
			1
		)
	if game.active == 2:
		var cam = game.cameras[i]
		var other = game.riders[1 - i]
		var delta: Vector3 = other.p - m.p
		var target: Vector3 = other.p + Vector3.UP * 1.56
		var point := Vector2(width if delta.dot(cam.basis.x) > 0 else 0., h * .5)
		if not cam.is_position_behind(target):
			point = cam.unproject_position(target) * size / Vector2(game.views[i].size)
		if absf(point.x - width * .5) < 65. and absf(point.y - h * .5) < 125.:
			point.y = h * .5 - 126.
		var low := 190 if game.event.kind or game.training or game.tow.attached or m.bogged else 151
		point = point.clamp(Vector2(79, low), size - Vector2(79, 132))
		var distance := (
			("%d FT" % roundi(delta.length() * FEET))
			if delta.length() < 304.8
			else ("%.1f MI" % (delta.length() * MILES))
		)
		var text := "P%d   %s" % [2 - i, distance]
		var buried: bool = other.bogged and not game.tow.attached
		if buried:
			text = "STUCK   " + distance
		var color := YELLOW if buried else (CYAN if not i else ORANGE)
		slash(point.x - 69, point.y - 23, 138, 31, color, 6.)
		txt(point, text, 19, INK if not i or buried else PAPER, DISPLAY, 1)
		if (
			not game.training
			and not game.event.kind
			and not game.tow.attached
			and not m.bogged
			and not m.digging
			and m.disabled <= 0.
			and other.disabled <= 0.
			and delta.length() <= game.tow.MAX_DISTANCE
			and maxf(m.v.length(), other.v.length()) < game.tow.MAX_SPEED
		):
			var hint := tow_key(i) + "    ATTACH STRAP"
			slash(width * .5 - 100, h - 117, 200, 42, Color("121b23d9"))
			txt(Vector2(width * .5, h - 88), hint, 22, PAPER, DISPLAY, 1)


func tow_key(i: int) -> String:
	var slot: int = game.controls.slots[i]
	return game.controls.hint(slot, "tow")


func recovery(i: int, width: float):
	var event = game.rescue
	var slot: int = game.controls.slots[i]
	var retry: String = game.controls.hint(slot, "reset")
	var x := width * .5
	var title := ""
	var caption := ""
	var meter := false
	var hue := YELLOW
	if game.training and event.finished and event.time_left > 0.:
		title = "RESCUED    /    %.2f S" % event.elapsed
		caption = "BEST  %.2f S     •     %s   RETRY" % [game.rescue_best, retry]
		hue = CYAN
	elif game.training and event.invalid:
		title = "TRY AGAIN"
		caption = "%s   RESTART RESCUE" % retry
	elif game.tow.attached:
		meter = true
		var remaining := ceili(event.distance * FEET * (1. - event.progress))
		if game.training and not event.finished:
			title = "%.2f S    /    %d FT TO GO" % [event.elapsed, remaining]
		else:
			title = "TOW    /    %d LBF" % roundi(game.tow.pull * .224809)
		var force: float = game.tow.tension
		hue = ORANGE if force > .75 else (YELLOW if force > .48 else CYAN)
		caption = "EASE OFF" if force > .75 else tow_key(i) + "   RELEASE"
	elif game.training and not event.finished:
		title = tow_key(i) + "    ATTACH STRAP"
		caption = (
			"PULL THROUGH THE FLAGS"
			if i == event.driver
			else "RELEASE BRAKES   •   HELP WITH THROTTLE"
		)
	elif game.riders[i].bogged:
		title = "BOGGED    /    %.1f IN" % (game.riders[i].rut_depth * INCHES)
		caption = (
			"%s   TOW     /     %s   RECOVER" % [tow_key(i), retry]
			if game.active == 2 or game.session.playing
			else "%s    RECOVER VEHICLE" % retry
		)
	else:
		return
	slash(x - 208, 74, 416, 81, Color("101922e9"), 14.)
	slash(x - 200, 75, 6, 79, hue, 14.)
	txt(Vector2(x, 111), title, 32, hue, DISPLAY, 1)
	if meter:
		for j in 15:
			slash(
				x - 168 + 12 * j,
				126,
				12,
				12,
				hue if j < game.tow.tension * 15. else Color("ffffff46"),
				4.
			)
		txt(Vector2(x + 91, 140), caption, 20, PAPER, DISPLAY, 1)
	else:
		txt(Vector2(x, 140), caption, 19, PAPER, DISPLAY, 1)


func replay_bar(s: Vector2):
	var reel = game.replay
	if reel.clean or reel.frames.is_empty():
		return
	var x := s.x * .5
	gradient(0, s.y - 169, s.x, 169, Color("07121b00"), Color("07121bf0"), false)
	mark(53, 52, .92)
	var title: String = (
		"REPLAY   /   %s" % ("1×" if reel.speed == 1. else "½×") if reel.playing else "PHOTO MODE"
	)
	txt(Vector2(124, 76), title + "    •    P%d" % (reel.focus + 1), 32, PAPER, DISPLAY, 0, 3)
	var elapsed: float = reel.cursor - reel.frames.front()[0]
	var span: float = reel.frames.back()[0] - reel.frames.front()[0]
	box(63, s.y - 105, s.x - 126, 5, Color("ffffff65"))
	box(63, s.y - 105, (s.x - 126) * elapsed / maxf(.001, span), 5, ORANGE)
	txt(Vector2(s.x - 63, s.y - 123), "%.1f / %.1f S" % [elapsed, span], 24, PAPER, DISPLAY, 2, 3)
	txt(
		Vector2(x, s.y - 66),
		"A / Space   Play or pause      X / C   Rider      Y / R   Save photo      View / H   Hide UI      L3 / T   Speed      B / Esc   Back",
		22,
		PAPER,
		body,
		1,
		3
	)
	txt(
		Vector2(x, s.y - 30),
		"Left stick / Arrows    Scrub          Right stick / WASD    Orbit          LT RT / Q E    Zoom",
		20,
		DIM,
		body,
		1,
		3
	)


func contest(i: int, size: Vector2):
	var e = game.event
	var m = game.riders[i]
	var r = e.run[i]
	var x := size.x * .5
	var y := size.y
	var label := ""
	var detail := ""
	var hue := CYAN
	var cam = game.cameras[i]
	if e.countdown > 0.:
		txt(Vector2(x, y * .39), str(ceili(e.countdown)), 116, YELLOW, DISPLAY, 1, 6)
		label = game.Events.NAMES[e.kind].to_upper()
		detail = [
			"",
			"THROUGH ALL FIVE GATES",
			"CLIMB TO THE CREST",
			"DRIFT AND LAND TRICKS",
			"LEAD THE WAY" if not i else "FOLLOW P1'S FLAGS",
			"",
			"HIT EVERY GATE",
			"HALF MILE   /   STANDING START"
		][e.kind]
	elif e.ended:
		label = e.message
		detail = "+%d CR    /    %s   RETRY" % [e.last_score, game.controls.hint(game.controls.slots[i], "reset")]
	elif e.kind == e.BUILD:
		label = "%02d / 24   GATES" % e.course.size()
		detail = "P1   %s   PLACE   •   PAUSE TO SAVE" % game.controls.hint(game.controls.slots[0], "gate")
	elif e.kind == e.STYLE:
		label = "%d PTS    /    %02d S" % [roundi(r.score), maxi(0, ceili(e.limit - e.clock))]
		detail = (
			r.tricks
			if r.flash > 0.
			else ("AIR   %.2f S" % m.air if m.air > .15 else "DRIFT  •  WHEELIE  •  LAND A TRICK")
		)
	elif r.finished:
		label = "FINISH     %.2f S" % r.finished
		detail = "P%d   /   %d S LEFT" % [2 - i, ceili(e.limit - e.clock)]
	elif e.kind == e.FOLLOW and (not i or r.next == e.course.size()):
		label = "%02d / 10     %.1f S" % [r.next, e.limit - e.clock]
		detail = "PICK A LINE   •   KEEP MOVING" if not i else "FOLLOW P1"
	else:
		var goal: Vector2 = e.course[r.next]
		var delta := goal - Vector2(m.p.x, m.p.z)
		var feet := roundi(delta.length() * FEET)
		var facing := Vector2(-cam.basis.z.x, -cam.basis.z.z)
		var angle := facing.angle_to(delta)
		var gates: int = e.FLAGS if e.kind == e.FOLLOW else e.course.size()
		label = "%02d / %02d    •    %d FT" % [r.next + 1, gates, feet]
		var clock: float = e.clock if e.limit <= 0 else maxf(0., e.limit - e.clock)
		detail = "%.2f S" % clock
		if e.kind == e.CLIMB:
			detail += "    /    %d FT UP" % roundi(r.rise * FEET)
		elif e.record_id in e.records:
			detail += "    /    BEST  %.2f S" % e.records[e.record_id]
		if r.invalid:
			detail += "   /   UNRANKED"
		var center := Vector2(x - 204, 112.)
		box(center.x - 30., center.y - 30., 60., 60., Color("0c1821db"))
		var arrow := PackedVector2Array()
		for p in [Vector2(0, -20), Vector2(17, 16), Vector2(0, 9), Vector2(-17, 16)]:
			arrow.append(center + p.rotated(angle))
		draw_colored_polygon(arrow, YELLOW)
		# Map a world target to the local viewport, even when the next
		# flagged crest is hidden behind the current dune.
		var at := Vector3(goal.x, game.sand.height(goal.x, goal.y) + 6., goal.y)
		if not cam.is_position_behind(at) and feet > 53:
			var point: Vector2 = cam.unproject_position(at) * size / Vector2(game.views[i].size)
			point.y = clampf(point.y - 25., 175., y - 174.)
			if point.x > 36 and point.x < size.x - 36:
				draw_colored_polygon(
					PackedVector2Array(
						[point + Vector2(-14, -13), point + Vector2(14, -13), point + Vector2(0, 4)]
					),
					YELLOW
				)
	if e.kind == e.DRAG and e.countdown <= 0.:
		if not e.ended and not r.finished:
			label = (
				"%.2f S     •     %d FT"
				% [e.clock, maxi(0, roundi((e.origin.y + 804.672 - m.p.z) * FEET))]
			)
			detail = "0–60   %.2f S" % r.sixty if r.sixty else "0–60 MPH    /    LAUNCH"
		elif r.finished:
			var result := "0–60   %.2f S     /     TRAP   %d MPH" % [r.sixty, roundi(r.trap)]
			txt(Vector2(x, y - 126), result, 25, YELLOW, DISPLAY, 1, 4)
	if e.ended:
		hue = YELLOW
	slash(x - 164, 73, 328, 79, Color("0f1b26e8"), 12.)
	slash(x - 161, 73, 6, 79, hue, 12.)
	txt(Vector2(x, 109), label, 30, hue, DISPLAY, 1)
	txt(Vector2(x, 136), detail, 17, PAPER, DISPLAY, 1)


func riders_panel(size: Vector2):
	var group = game.session
	var room = group.room
	var x := (size.x - 866.) * .5
	var y := (size.y - 790.) * .5
	box(0, 0, size.x, size.y, Color("03090ec7"))
	box(x, y, 866, 790, Color("101b25fc"))
	box(x, y, 7, 790, ORANGE)
	txt(Vector2(x + 45, y + 60), room.title.to_upper() + "    /    " + room.invite, 23, CYAN)
	txt(Vector2(x + 818, y + 60), "%d / 10" % room.seats.size(), 23, PAPER, body, 2)
	txt(Vector2(x + 42, y + 137), "RIDERS", 67, PAPER, DISPLAY)
	txt(Vector2(x + 46, y + 180), "Teleport to open sand or follow a rider with the camera.", 23, DIM)
	var ids: Array = group.peers.keys()
	ids.sort()
	if not ids:
		txt(Vector2(x + 46, y + 318), "No other riders yet", 43, PAPER, DISPLAY)
		txt(Vector2(x + 46, y + 367), "Share your ride code to bring someone in.", 24, DIM)
	for i in ids.size():
		var id: int = ids[i]
		var peer = group.peers[id]
		var top := y + 214. + 54. * i
		var active: bool = group.target == id
		var distance: float = peer.model.p.distance_to(game.riders[0].p) * FEET
		var unit := "%d ft" % roundi(distance) if distance < 5280. else "%.1f mi" % (distance / 5280.)
		if Time.get_ticks_msec() - peer.seen > 1400:
			unit = "Waiting"
		box(x + 45, top, 773., 49., ORANGE if active else Color("1c2a38"))
		txt(Vector2(x + 67, top + 35), group.rally.extra.name_for(room,id).to_upper(), 25, PAPER, DISPLAY)
		txt(Vector2(x + 273, top + 33), game.RIDES[peer.model.kind], 23, PAPER)
		txt(Vector2(x + 792, top + 33), unit, 23, PAPER if active else CYAN, body, 2)
	txt(Vector2(x + 45, y + 751), "↑ ↓   Select       A   Teleport       X / C   Watch       B   Back", 22, DIM)
