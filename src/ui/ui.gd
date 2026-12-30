extends "res://src/ui/overlay_canvas.gd"

static var RideControlsApi = load("res://src/input/RideControls.cs")
static var RoomRideApi = load("res://src/network/RoomRide.cs")
var game


func _draw():
	if game == null:
		return
	on_pad = game.controls.pad
	var screen := get_viewport_rect().size
	var scale_factor := minf(screen.x / 1600., screen.y / 900.)
	var size := screen / scale_factor
	unit = scale_factor
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
	if game.mode == hud_labels.RideGameModeFriend:
		game.lobby.draw(self, size)
	elif game.mode == hud_labels.RideGameModeRide:
		if game.views.is_empty():
			return
		if game.hud:
			for i in game.active:
				var panel: TextureRect = game.panels[i]
				var f := minf(panel.size.x / 820., panel.size.y / 592.) / scale_factor
				f = minf(f, 1.03)
				draw_set_transform(panel.position, 0, Vector2.ONE * f * scale_factor)
				ride_panel(i, panel.size / (scale_factor * f))
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
			game.rear_view.draw(self,size)
		if game.active == 2:
			if game.layout == 1:
				box(size.x * .5 - 2, 0, 4, size.y, INK)
			else:
				box(0, size.y * .5 - 2, size.x, 4, INK)
		game.prefs.diagnostic(self,size)
	elif game.mode == hud_labels.RideGameModeReplay:
		replay_bar(size)
	elif game.mode == hud_labels.RideGameModeWalk:
		gradient(0, size.y - 128, size.x, 128, Color("08111b00"), Color("08111bea"), false)
		txt(
			Vector2(68, size.y - 69),
			"WORKSHOP     /     " + hud_labels.RideGameRides[game.riders[0].kind].to_upper(),
			32,
			PAPER,
			DISPLAY,
			0,
			3
		)
		legend(Vector2(68, size.y - 32), "{move}  Move       {look}  Look       {back}  Return", 21, PAPER, 0, 3)
	elif game.mode in [hud_labels.RideGameModeGarage, hud_labels.RideGameModeShop]:
		menu(size, false)
	elif game.mode == hud_labels.RideGameModePause:
		menu(size, true)
	elif game.mode == hud_labels.RideGameModeHelp:
		help(size)
	else:
		join(size)
	if game.mode == hud_labels.RideGameModeGarage and (game.updates.opened or game.updates.locked()):
		game.updates.draw(self, size)
	elif game.status_time > 0:
		if game.mode == hud_labels.RideGameModePause and (game.atlas.open or game.prefs.open):
			return
		if game.mode == hud_labels.RideGameModeRide:
			# Keep notices out of the room, objective, trick and mirror areas.
			var level := size.y - 160.
			if game.active == 2:
				level = size.y*.5 - 133. if game.layout == 2 else size.y - 225.
			var px := fit(game.status,body,25,size.x-590.)
			txt(Vector2(size.x*.5,level),game.status,px,YELLOW,body,1,5)
			return
		if game.mode == hud_labels.RideGameModePause:
			txt(Vector2(size.x - 80., size.y - 125.),game.status,fit(game.status,body,21,size.x-790.),YELLOW,body,2,4)
		else:
			txt(Vector2(size.x * .5, 87.), game.status, 26, YELLOW, body, 1, 5)


func menu(s: Vector2, paused: bool):
	var h := s.y
	var shop: bool = game.mode == hud_labels.RideGameModeShop
	var online: bool = paused and is_instance_of(game.session, RoomRideApi) and game.session.playing
	if game.atlas.open and game.controls.reconnect<0:
		game.atlas.draw(self,s)
		return
	if online and game.session.picking and game.controls.reconnect < 0:
		riders_panel(s)
		return
	menu_backdrop(s, paused)
	if game.prefs.open:
		box(0,0,s.x,h,Color("08121ccc"))
		mark(87,50,1.)
		txt(Vector2(166,74),"SETUP   /   DEVICE",23,PAPER)
		txt(Vector2(76,175),"PREFERENCES",88,PAPER,DISPLAY)
		if game.cursor < game.prefs.values.size():
			var tip: String = hud_labels.RidePreferencesTips[game.cursor]
			txt(Vector2(710,362),hud_labels.RidePreferencesLabels[game.cursor].to_upper(),54,CYAN,DISPLAY)
			txt(Vector2(712,410),tip,21,PAPER)
			if (game.cursor in [4,5] or game.cursor>=hud_labels.RidePreferencesShadows) and not game.views.is_empty():
				var size := get_window().size
				var scale: float = game.views[0].scaling_3d_scale
				var info := "%d FPS     %d × %d     3D  %d%%" % [
					roundi(1000./game.prefs.smooth),size.x,size.y,roundi(scale*100.)]
				if game.prefs.fallback:
					info += "     AUTO PERFORMANCE"
				txt(Vector2(712,473),info,23,CYAN,DISPLAY)
				txt(Vector2(712,510),RenderingServer.get_video_adapter_name().left(60),19,DIM)
				var perf = game.prefs
				var report := "P99 %.1f ms     /     %d long frames" % [perf.slow_ms,perf.spikes] if perf.slow_ms>0. else "Sampling frame times…"
				if perf.measuring:
					report = "Measuring garage performance…"
				elif perf.baseline_ms>0.:
					report += "     /     Garage %.1f ms" % perf.baseline_ms
				txt(Vector2(712,548),report,19,PAPER)
	elif paused:
		var activity: String = "Tow rescue" if game.training else hud_labels.RideEventsNames[game.event.kind]
		ride_header(activity, game.session.playing)
		if online:
			game.session.rally.draw(self, s, true)
			ride_code(s, game.session.room)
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
			"RIDER  %02d      /      %s" % [pilot + 1, hud_labels.RideGameDescriptions[game.selection[pilot]]],
			21,
			PAPER
		)
		gradient(0, 0, s.x, 219, Color("090f18a1"), Color("090f1800"), false)
		specs(s)
	else:
		game.home.draw(self,s)
		return
	var list: Array = game.rows()
	game.cursor = clampi(game.cursor,0,list.size()-1)
	var start: float = MENU_TOP if paused else (281. if shop else 217.) + (h - 900.) * .38
	var bounds: Vector2i = game.prefs.draw_tabs(self,list,start)
	start += MENU_LIST - MENU_TOP
	# Resume and Map are taller, and a gap keeps the exit away from them.
	var rows := float(bounds.y - bounds.x)
	for i in range(bounds.x,bounds.y):
		rows += menu_weight(list[i], paused) - 1.
		if paused and hud_labels.RideMenuExit(list[i]): rows += .45
	var step := menu_spacing(s, rows, start)
	var y := start
	for i in range(bounds.x,bounds.y):
		var label: String = list[i]
		if paused and hud_labels.RideMenuExit(label): y += .45 * step
		var v: String = game.value(label)
		var title := label
		if label == "Teleport to rider":
			v = "View list   ›"
		elif label == "Desert map":
			title = "Map"
			v = "Course   ›" if game.training or game.event.kind else "Open desert   ›"
		elif label == "Garage":
			title = "Return to garage"
		elif label == "Quit":
			title = "Quit game"
		elif label == "Leave ride":
			v = "Garage   ›"
		elif v and not (online and label != "Challenge" and label == game.session.rally.action(game.session.room.you)):
			v = "‹   " + v + "   ›"
		var tall := step * menu_weight(label, paused)
		menu_choice(MENU_X, y, MENU_W, tall - 4., title, v, i == game.cursor)
		y += tall
	if game.prefs.open:
		legend(Vector2(89,h-57),"{sides}  Change       {back}  Save and return",21,PAPER)
		return
	var hint := "{vertical}  Select       {sides}  Change       {ok}  Confirm"
	if shop:
		hint = "{back}  Workshop" if game.pit.lab or game.pit.log_open else "{sides}  Change       {back}  Save and return"
	elif list[game.cursor] in ["Swap vehicle", "Swap P1", "Swap P2"]:
		hint = "{sides}  Choose a vehicle. Stop before swapping."
	elif list[game.cursor] == "Save camp":
		hint = "Replace your private checkpoint   /   Reopen in Online free ride"
	elif online and list[game.cursor] == game.session.rally.action(game.session.room.you):
		hint = game.session.rally.hint(game.session.room.you)
	elif list[game.cursor] == "Teleport to rider":
		hint = "Choose a rider, then {ok} to travel or {cam} to watch."
	elif list[game.cursor] == "Desert map":
		if game.training or game.event.kind:
			hint = "Inspect the course and your position."
		elif online:
			hint = "Share a pin or fast travel to a named drop."
		else:
			hint = "Set a waypoint for this ride." if game.session.playing else "Pin a stop, find salvage or fast travel to a drop."
	elif list[game.cursor] == "Recovery call":
		hint = "Find a stranded quad and tow it 60 ft for 125 CR."
	elif list[game.cursor] == "Winch":
		hint = "Reel the strap in at low speed. It stops when the line is tight."
	elif list[game.cursor] == "Sandworms":
		var key: String = game.controls.hint(0 if on_pad else hud_labels.RideControlsLeft,"hud")
		hint = "Hold  {%s:%s}  to toggle on a ride. Dodge on orange." % ["pad" if on_pad else "key",key]
	elif list[game.cursor] == "Vibration":
		hint = "Controller feedback   /   Separate from camera shake"
	elif list[game.cursor] == "Map size":
		hint = "Compact    /    5.1 miles across      Open    /    Full desert"
	elif list[game.cursor] == "Replay / Photo":
		hint = "Watch the last 12 seconds or capture a photo."
	elif list[game.cursor] == "Weather":
		hint = (
			"Dusk ride takes three minutes from sunset to full night."
			if game.weather == 4
			else "12-minute day cycle   /   Watch for a dust front after sunrise."
			if game.weather == 5
			else "{sides}  Day, sunset, night, sandstorm, dusk ride or day cycle"
		)
	elif list[game.cursor] == "Mark start":
		hint = "Park both axles on sand. Return via Drop zone → Marked line."
	elif list[game.cursor] in ["Garage", "Leave ride"]:
		hint = "Leave this ride and return to the garage."
	elif paused:
		hint = "The ride stays live while the menu is open." if game.session.playing else "Your ride is paused."
	if paused:
		menu_footer(s, hint)
	else:
		legend(Vector2(89, h - 57), hint, 21, DIM)
	if game.controls.reconnect >= 0:
		join(s)


func menu_weight(label: String, paused: bool) -> float:
	return 1.35 if paused and label in ["Resume", "Desert map"] else 1.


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
	elif chosen in hud_labels.RideGameParts:
		var part: int = hud_labels.RideGameParts.find(chosen)
		var index: int = game.builds[game.mechanic][m.kind][part]
		hint = hud_labels.RideGameNotes[part][index]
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
		hint = "Look at your vehicle from any side."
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
	txt(Vector2(s.x - 70, 105), hud_labels.RideGameRides[m.kind].to_upper(), 56, PAPER, DISPLAY, 2, 4)
	txt(Vector2(s.x - 70, 141), hud_labels.RideGameDescriptions[m.kind], 21, PAPER, body, 2, 3)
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
		metrics[1] = "%+d%%" % roundi((m.pull / hud_labels.MachineDrawbar[m.kind] - 1.) * 100.)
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
	var device: String = RideControlsApi.label(game.controls.slots[0])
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
	var keys := "{key:M}  for Keyboard 2" if hud_labels.RideControlsRight not in game.controls.slots else "{key:Enter}  for Keyboard 1"
	legend(Vector2(x, y + 101), "Press  {pad:A}  on another pad or  " + keys, 30, PAPER, 1)
	legend(Vector2(x, y + 188), ("{pad:B}" if on_pad else "{key:Backspace}") + "  Return to garage", 22, DIM, 1)


func help(s: Vector2):
	var b = game.controls.binds
	var x := s.x * .5 - 659.
	var y := s.y * .5 - 376.
	box(0, 0, s.x, s.y, Color("091018f3"))
	mark(x, y + 18, 1.)
	txt(Vector2(x + 78, y + 52), "RIDER CONTROLS", 55, PAPER, DISPLAY)
	txt(Vector2(x + 1303, y + 47), "DRIVING   /   %02d  OF  %02d" % [b.row + 1, hud_labels.KeyBindingsLabels.size()+1], 23, CYAN, DISPLAY, 2)
	var centers := [589., 864., 1154.]
	for j in 3:
		var name: String = ["KEYBOARD 1", "KEYBOARD 2", "GAMEPAD"][j]
		txt(Vector2(x + centers[j], y + 102), name, 26, ORANGE if j == b.col else DIM, DISPLAY, 1)
	txt(Vector2(x + 15, y + 102), "ACTION", 26, DIM, DISPLAY)
	var count: int = hud_labels.KeyBindingsLabels.size() + 1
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
		var label: String = "Restore all driving defaults" if restore else hud_labels.KeyBindingsLabels[i]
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
	legend(Vector2(x, y + 708), "{arrows}  Select       {ok}  Change       {back}  Back", 23, PAPER)
	legend(Vector2(x, y + 747), "{pause}  Pause       {key:F11}  Fullscreen       {key:Enter}  Join as Keyboard 1       {key:M}  Join as Keyboard 2", 20, DIM)


func ride_panel(i: int, size: Vector2):
	var m = game.riders[i]
	var width := size.x
	var h := size.y
	var minimal: bool = game.prefs.values[6] == 1
	if is_instance_of(game.session, RoomRideApi) and game.session.watching:
		game.session.hud(self, size)
		return
	if minimal:
		txt(Vector2(width-34,h-36),"%03d MPH" % roundi(m.speed()*MPH),38,PAPER,DISPLAY,2,5)
	else:
		if game.prefs.values[6] == 2:
			box(0,h-167,width,167,Color("050a12c9"))
		dashboard(i,size)
	# Objectives, recovery and human players remain visible on Minimal.
	if game.session.playing:
		game.session.hud(self,size)
	game.hunt.warning(self,i,width)
	if game.active == 2:
		partner_marker(i,size)
	if m.disabled > 0:
		if not m.can_rise:
			return
		var key: String = game.controls.hint(game.controls.slots[i], "reset")
		var offer := "GET BACK UP"
		if game.training:
			offer = "RESTART RESCUE"
		elif m.caged():
			offer = "TURN IT OVER"
		offer = "%s    %s" % [key, offer]
		slash(width * .5 - 179, maxf(90., h * .195), 358, 62, Color("141c25ed"))
		txt(
			Vector2(width * .5, maxf(90., h * .195) + 42),
			offer,
			fit(offer, DISPLAY, 33, 318.),
			PAPER,
			DISPLAY,
			1
		)
		return
	if game.event.kind:
		contest(i, size)
	elif game.training or game.tow.attached or m.bogged:
		recovery(i, width)
	if not game.event.kind and not game.training:
		game.atlas.guide(self,size,i)
		if can_attach(i):
			feedback(m,size,tow_key(i)+"    ATTACH STRAP")
			return
	if not minimal and not (game.training or game.tow.attached or m.bogged or game.event.ended):
		feedback(m,size)


func can_attach(i: int) -> bool:
	var m = game.riders[i]
	if game.tow.attached or m.bogged or m.digging or m.disabled > 0.:
		return false
	var other
	if game.active == 2:
		other = game.riders[1-i]
	elif game.session.playing and not is_instance_of(game.session,RoomRideApi) and not game.session.link.paused:
		other = game.session.remote
	return (other != null and other.disabled <= 0.
			and m.p.distance_squared_to(other.p) <= hud_labels.TowMaxDistance * hud_labels.TowMaxDistance
			and maxf(m.v.length_squared(), other.v.length_squared()) < hud_labels.TowMaxSpeed * hud_labels.TowMaxSpeed)


func dashboard(i: int, size: Vector2):
	var m = game.riders[i]
	var hue := ORANGE if i == 0 else CYAN
	var width := size.x
	var number := i + 1
	if game.session.playing and is_instance_of(game.session, RoomRideApi):
		var room = game.session.room
		number = int(room.seats.get(room.you,0)) + 1
	rider_header(size, number, hud_labels.RideGameRides[m.kind], hue)
	if not game.session.playing or (is_instance_of(game.session, RoomRideApi) and not game.session.rally.owner):
		location(m,width,i)
	ride_gauges(m, size, game.cameras[i], hue)
	ride_distance(m, size, game.cameras[i].mode, "BEST %.2f S" % m.best_air)


func location(m, width: float, i: int):
	var badge: String = game.atlas.location(game, i)
	var y := 109. if game.session.playing else 54.
	txt(Vector2(width - 33, y), badge.to_upper(), 24, PAPER, DISPLAY, 2, 3)
	if game.life and not game.training and not game.event.kind:
		var nearby: String = game.life.nearby(m.p)
		if nearby and nearby != badge:
			txt(Vector2(width - 33, y + 28.), nearby.to_upper(), 19, PAPER, DISPLAY, 2, 2)


func partner_marker(i: int, size: Vector2):
	var m = game.riders[i]
	var width := size.x
	var h := size.y
	var cam = game.cameras[i]
	var other = game.riders[1 - i]
	var delta: Vector3 = other.p - m.p
	var target: Vector3 = other.p + Vector3.UP * 1.56
	var point := Vector2(width if delta.dot(cam.basis.x) > 0 else 0., h * .5)
	if not cam.is_position_behind(target):
		point = cam.unproject_position(target) * size / Vector2(game.views[i].size)
	if absf(point.x - width * .5) < 65. and absf(point.y - h * .5) < 125.:
		point.y = h * .5 - 126.
	var low := 195 if game.event.kind or game.training or game.tow.attached or m.bogged else 156
	if game.atlas.trail_id(i) >= 0 and point.x < 430.:
		low = 203
	point = point.clamp(Vector2(79, low), size - Vector2(79, 200 if m.wear else 152))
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


func tow_key(i: int) -> String:
	var slot: int = game.controls.slots[i]
	return game.controls.hint(slot, "tow")


func objective_y() -> float:
	return 126. if game.rear_view.view else 78.


func recovery(i: int, width: float):
	var top := objective_y()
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
		title = "BOGGED    /    %.1f IN" % (game.riders[i].rut_gauge * INCHES)
		caption = (
			"ROCK IT   /   %s   TOW   /   %s   RECOVER" % [tow_key(i), retry]
			if game.active == 2 or game.session.playing
			else "ROCK IT OUT     /     %s   RECOVER" % retry
		)
	else:
		return
	slash(x - 208, top, 416, 81, Color("101922e9"), 14.)
	slash(x - 200, top+1, 6, 79, hue, 14.)
	txt(Vector2(x, top+37), title, fit(title,DISPLAY,32,377.), hue, DISPLAY, 1)
	if meter:
		for j in 15:
			slash(
				x - 168 + 12 * j,
				top+52,
				12,
				12,
				hue if j < game.tow.tension * 15. else Color("ffffff46"),
				4.
			)
		txt(Vector2(x + 91, top+66), caption, fit(caption,DISPLAY,20,160.), PAPER, DISPLAY, 1)
	else:
		txt(Vector2(x, top+66), caption, fit(caption,DISPLAY,19,378.), PAPER, DISPLAY, 1)


func replay_bar(s: Vector2):
	var reel = game.replay
	if reel.clean or reel.history.Count == 0:
		return
	var x := s.x * .5
	gradient(0, s.y - 169, s.x, 169, Color("07121b00"), Color("07121bf0"), false)
	mark(53, 52, .92)
	var title: String = (
		"REPLAY   /   %s" % ("1×" if reel.speed == 1. else "½×") if reel.playing else "PHOTO MODE"
	)
	txt(Vector2(124, 76), title + "    •    P%d" % (reel.focus + 1), 32, PAPER, DISPLAY, 0, 3)
	var elapsed: float = reel.cursor - reel.history.First
	var span: float = reel.history.Last - reel.history.First
	box(63, s.y - 105, s.x - 126, 5, Color("ffffff65"))
	box(63, s.y - 105, (s.x - 126) * elapsed / maxf(.001, span), 5, ORANGE)
	txt(Vector2(s.x - 63, s.y - 123), "%.1f / %.1f S" % [elapsed, span], 24, PAPER, DISPLAY, 2, 3)
	# On the keyboard, WASD orbits the replay and the arrows scrub it.
	legend(
		Vector2(x, s.y - 68),
		"{ok}  Play or pause       {cam}  Rider       {reset}  Save photo       {hud}  Hide UI       {tow}  Speed       {back}  Back",
		21,
		PAPER,
		1,
		3
	)
	legend(
		Vector2(x, s.y - 28),
		("{move}  Scrub       {look}  Orbit" if on_pad else "{sides}  Scrub       {move}  Orbit") + "       {zoom}  Zoom",
		19,
		DIM,
		1,
		3
	)


func fork_marker(cam: Camera3D, size: Vector2, top: float, goal: Vector2, text: String, ink: Color):
	var at := Vector3(goal.x,game.sand.height(goal.x,goal.y)+6.5,goal.y)
	if cam.is_position_behind(at):
		return
	var p := cam.unproject_position(at)*size/cam.get_viewport().get_visible_rect().size
	p = p.clamp(Vector2(65.,top+128.),Vector2(size.x-65.,size.y-155.))
	slash(p.x-52.,p.y-38.,104.,32.,Color("0b1620eb"),6.)
	txt(p+Vector2(0,-14),text,23,ink,DISPLAY,1)
	solid(PackedVector2Array([p+Vector2(-12,-6),p+Vector2(12,-6),p+Vector2(0,5)]),ink)


func contest(i: int, size: Vector2):
	var e = game.event
	var m = game.riders[i]
	var r = e.run[i]
	var x := size.x * .5
	var y := size.y
	var top := objective_y()
	var label := ""
	var detail := ""
	var hue := CYAN
	var cam = game.cameras[i]
	if e.countdown > 0.:
		txt(Vector2(x, maxf(y*.39,top+186.)), str(ceili(e.countdown)), 108, YELLOW, DISPLAY, 1, 6)
		label = hud_labels.RideEventsNames[e.kind].to_upper()
		detail = [
			"",
			"THROUGH ALL FIVE GATES",
			"DRIFT AND LAND TRICKS",
			"LEAD THE WAY" if not i else "FOLLOW P1'S FLAGS",
			"",
			"HIT EVERY GATE",
			"HALF MILE   /   STANDING START",
			"BLUE FORD    /    ORANGE BANK"
		][e.kind]
	elif e.ended:
		label = e.message
		detail = "+%d CR    /    %s   RETRY" % [e.last_score, game.controls.hint(game.controls.slots[i], "reset")]
		if r.Fork and r.finished:
			var result:String = r.Fork.Label
			if r.invalid: result += "  UNRANKED"
			elif r.Fork.LineBest: result += "  PB"
			if game.active==2: result += "  %.2f S"%r.finished
			else: result += "   +%d CR"%e.last_score
			detail = "%s   /   %s RETRY" % [result,game.controls.hint(game.controls.slots[i],"reset")]
	elif e.kind == hud_labels.RideEventsBuild:
		label = "%02d / 24   GATES" % e.course.size()
		detail = "P1   %s   PLACE   •   PAUSE TO SAVE" % game.controls.hint(game.controls.slots[0], "gate")
	elif e.kind == hud_labels.RideEventsStyle:
		label = "%d PTS    /    %02d S" % [roundi(r.score), maxi(0, ceili(e.limit - e.clock))]
		detail = r.tricks if r.flash > 0. else "DRIFT  •  WHEELIE  •  LAND A TRICK"
	elif r.finished:
		label = "FINISH     %.2f S" % r.finished
		detail = "P%d   /   %d S LEFT" % [2 - i, ceili(e.limit - e.clock)]
	elif e.kind == hud_labels.RideEventsFollow and (not i or r.next == e.course.size()):
		label = "%02d / 10     %.1f S" % [r.next, e.limit - e.clock]
		detail = "PICK A LINE   •   KEEP MOVING" if not i else "FOLLOW P1"
	else:
		var goal: Vector2 = r.Fork.Target if r.Fork else e.course[r.next]
		var delta := goal - Vector2(m.p.x, m.p.z)
		var feet := roundi(delta.length() * FEET)
		var facing := Vector2(-cam.basis.z.x, -cam.basis.z.z)
		var angle := facing.angle_to(delta)
		var gates: int = hud_labels.RideEventsFlags if e.kind == hud_labels.RideEventsFollow else e.course.size()
		label = "%02d / %02d    •    %d FT" % [r.next + 1, gates, feet]
		var clock: float = e.clock if e.limit <= 0 else maxf(0., e.limit - e.clock)
		detail = "%.2f S" % clock
		if e.record_id in e.records:
			detail += "    /    BEST  %.2f S" % e.records[e.record_id]
		if r.Fork:
			hue = CYAN if r.Fork.Line==1 else ORANGE if r.Fork.Line==2 else PAPER
			label = r.Fork.Label if not r.Fork.Line else "%s   /   %s   •   %d FT"%[r.Fork.Label,r.Fork.Stage,feet]
			detail = "%.2f S"%e.clock
			if r.Fork.Split:
				detail += "   /   SPLIT  %.2f"%r.Fork.Split
				if r.Fork.HasDelta:
					detail += "   %+.2f"%r.Fork.SplitDelta
			elif e.record_id in e.records:
				detail += "   /   BEST  %.2f S"%e.records[e.record_id]
		if r.invalid:
			detail += "   /   UNRANKED"
		if r.Fork and r.Fork.Missed:
			label = "MISSED GATE"
			detail = "TURN BACK   /   %s RECOVER"%game.controls.hint(game.controls.slots[i],"reset")
			hue = YELLOW
		var choice:bool = r.Fork!=null and not r.Fork.Line and not r.Fork.Missed
		if choice:
			fork_marker(cam,size,top,r.Fork.Target,"FORD",CYAN)
			fork_marker(cam,size,top,r.Fork.Alternate,"BANK",ORANGE)
		var center := Vector2(x - 204, top+39.)
		if not choice:
			box(center.x - 30., center.y - 30., 60., 60., Color("0c1821db"))
		var arrow := PackedVector2Array()
		for p in [Vector2(0, -20), Vector2(17, 16), Vector2(0, 9), Vector2(-17, 16)]:
			arrow.append(center + p.rotated(angle))
		if not choice:
			solid(arrow, hue if r.Fork else YELLOW)
		# Map a world target to the local viewport, even when the next
		# flagged crest is hidden behind the current dune.
		var at := Vector3(goal.x, game.sand.height(goal.x, goal.y) + 6., goal.y)
		if not choice and not cam.is_position_behind(at) and feet > 53:
			var point: Vector2 = cam.unproject_position(at) * size / Vector2(game.views[i].size)
			point.y = clampf(point.y - 25., top+108., y - 198.)
			if point.x > 36 and point.x < size.x - 36:
				solid(
					PackedVector2Array(
						[point + Vector2(-14, -13), point + Vector2(14, -13), point + Vector2(0, 4)]
					),
					hue if r.Fork else YELLOW
				)
	if e.kind == hud_labels.RideEventsDrag and e.countdown <= 0.:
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
	slash(x - 164, top, 328, 79, Color("0f1b26e8"), 12.)
	slash(x - 161, top, 6, 79, hue, 12.)
	txt(Vector2(x, top+36), label, fit(label,DISPLAY,30,294.), hue, DISPLAY, 1)
	txt(Vector2(x, top+63), detail, fit(detail,DISPLAY,19,294.), PAPER, DISPLAY, 1)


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
		txt(Vector2(x + 273, top + 33), hud_labels.RideGameRides[peer.model.kind], 23, PAPER)
		txt(Vector2(x + 792, top + 33), unit, 23, PAPER if active else CYAN, body, 2)
	legend(Vector2(x + 45, y + 751), "{vertical}  Select       {ok}  Teleport       {cam}  Watch       {back}  Back", 22, DIM)
