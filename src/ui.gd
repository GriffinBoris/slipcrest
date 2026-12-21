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
	if game.mode == game.Mode.RIDE:
		if game.views.is_empty():
			return
		if game.hud:
			for i in game.active:
				var panel: TextureRect = game.panels[i]
				var f := minf(panel.size.x / 820., panel.size.y / 592.) / scale_factor
				f = minf(f, 1.03)
				draw_set_transform(panel.position, 0, Vector2.ONE * f * scale_factor)
				dashboard(i, panel.size / (scale_factor * f))
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
		if game.active == 2:
			if game.layout == 1:
				box(size.x * .5 - 2, 0, 4, size.y, INK)
			else:
				box(0, size.y * .5 - 2, size.x, 4, INK)
	elif game.mode in [game.Mode.GARAGE, game.Mode.SHOP]:
		menu(size, false)
	elif game.mode == game.Mode.PAUSE:
		menu(size, true)
	elif game.mode == game.Mode.HELP:
		help(size)
	else:
		join(size)
	if game.status_time > 0:
		var level := size.y * .5 - 10. if game.mode == game.Mode.RIDE and game.layout == 2 else 87.
		txt(Vector2(size.x * .5, level), game.status, 26, YELLOW, body, 1, 5)


func menu(s: Vector2, paused: bool):
	var h := s.y
	var shop: bool = game.mode == game.Mode.SHOP
	gradient(0, 0, s.x * .66, h, Color("0a1118fb"), Color("0a111800"))
	gradient(0, 0, s.x * .39, h, Color("0c121ae8"), Color("0c121a00"))
	gradient(0, h - 200, s.x, 200, Color("080b1000"), Color("080b10c1"), false)
	if paused:
		box(0, 0, s.x, h, Color("060b1264"))
		mark(83, 57, 1.)
		txt(
			Vector2(164, 79),
			"SLIPCREST    /    " + ("TOW RESCUE" if game.training else "FREE RIDE"),
			21,
			PAPER
		)
		txt(Vector2(75, 177), "PAUSED", 100, PAPER, DISPLAY)
	elif shop:
		mark(88, 63, 1.1)
		txt(Vector2(177, 86), "SLIPCREST     /     GARAGE", 21, PAPER)
		txt(Vector2(76, 192), "WORKSHOP", 112, PAPER, DISPLAY)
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
		mark(95, 72, 1.15)
		txt(Vector2(183, 97), "OFF-ROAD    /    FREE RIDE", 20, PAPER)
		txt(Vector2(68, 227), "SLIPCREST", 151, PAPER, DISPLAY)
		slash(83, 253, 64, 5, ORANGE, 3.)
		txt(Vector2(161, 263), "SAND SEA     /     104 MI²", 20, DIM)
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
	var start: float = (211 if paused else (281 if shop else 305)) + (h - 900.) * .5
	var step := 53. if paused else (58. if shop else (50. if game.layout else 55.))
	for i in list.size():
		var y := start + step * i
		var chosen: bool = i == game.cursor
		var label: String = list[i]
		var v: String = game.value(label)
		if chosen:
			slash(71, y, 532, step - 5, ORANGE)
			slash(602, y, 18, step - 5, ORANGE)
		else:
			box(90, y + step - 4, 482, 1, Color("ffffff27"))
		var x := 110 if chosen else 96
		if label == "Ride":
			txt(Vector2(x, y + 41), "START RIDE", 37, PAPER, DISPLAY)
			for n in 2:
				draw_polyline(
					PackedVector2Array(
						[
							Vector2(548 + n * 11, y + 18),
							Vector2(557 + n * 11, y + 29),
							Vector2(548 + n * 11, y + 39)
						]
					),
					PAPER,
					3.6,
					true
				)
		else:
			txt(
				Vector2(x, y + 39),
				label.to_upper(),
				29,
				PAPER if chosen else Color("e1e6ed"),
				DISPLAY
			)
		if v:
			txt(Vector2(519, y + 38), v, 24, PAPER, body, 2)
			txt(Vector2(544, y + 38), "‹  ›", 27, PAPER if chosen else DIM)
	var hint := "↑ ↓   Select      ‹ ›   Change      Enter / A   Confirm"
	if shop:
		hint = "‹ ›   Change      Esc / B   Save and return"
	elif list[game.cursor] == "Dune seed":
		hint = "‹ ›   Adjust      Enter / A   New desert     •     Three recent deserts keep tracks"
	elif list[game.cursor] == "Workshop":
		hint = "Enter / A    Tune tires, pressure, power and suspension"
	elif list[game.cursor] == "Tow rescue":
		hint = "Enter / A    Start a two-player rescue"
	elif list[game.cursor] == "Mark start":
		hint = "Park both axles on sand. Return via Drop zone → Marked line."
	elif paused:
		hint = "Enter / A   Select      Esc / B   Resume"
	txt(Vector2(89, h - 57), hint, 21, Color("d4dde4"))
	if not paused and not shop and list[game.cursor] == "Tow rescue":
		var best := (
			"FIRST ATTEMPT"
			if not game.rescue_count
			else "%d CLEARED     /     BEST    %.2f S" % [game.rescue_count, game.rescue_best]
		)
		txt(Vector2(s.x - 74, h - 146), best, 22, YELLOW, DISPLAY, 2, 3)
		txt(Vector2(s.x - 74, h - 92), "PULL THE QUAD FREE", 57, PAPER, DISPLAY, 2, 4)
		txt(
			Vector2(s.x - 74, h - 52),
			"Hook up the rail and tow the quad 30 ft through the flags.",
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
				else game.DESCRIPTIONS[game.selection[0]] + "     /     FREE RIDE"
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
	if chosen in game.PARTS:
		var part: int = game.PARTS.find(chosen)
		var index: int = game.builds[game.mechanic][m.kind][part]
		hint = game.NOTES[part][index]
	elif chosen == "Vehicle":
		hint = [
			"Light on the ground and quick to rotate.",
			"Wide stance and a steady four-wheel landing.",
			"A long wheelbase and a full roll cage.",
			"A light, fast-revving sport quad."
		][m.kind]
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
			"P1    Sand Rail    /    P2    Buried quad"
			if game.joining_rescue
			else "Rider 1 ready    •    " + device
		)
		txt(Vector2(x, y + 6), prompt, 27, CYAN, body, 1)
	slash(x - 386, y + 51, 772, 79, ORANGE)
	var keys := "M for arrows" if game.Keys.RIGHT not in game.controls.slots else "Enter for WASD"
	txt(Vector2(x, y + 101), "Press A on another pad or " + keys, 30, PAPER, body, 1)
	txt(Vector2(x, y + 188), "Backspace / B    Return to garage", 22, DIM, body, 1)


func help(s: Vector2):
	var x := s.x * .5 - 670
	var y := s.y * .5 - 371
	box(0, 0, s.x, s.y, Color("091018f3"))
	mark(x, y + 22, 1.)
	txt(Vector2(x + 86, y + 53), "RIDER CONTROLS", 57, PAPER, DISPLAY)
	var cols := [0, 376, 790, 1080]
	var lines := [
		["INPUT", "GAMEPAD", "KEYBOARD 1", "KEYBOARD 2"],
		["Throttle  /  Brake + reverse", "RT  /  LT", "W  /  S", "↑  /  ↓"],
		["Steer  /  Air steer", "Left stick   ‹   ›", "A  /  D", "←  /  →"],
		["Nose up  /  Nose down", "Left stick down  /  up", "Q  /  E", "I  /  K"],
		["Lean  /  Air roll", "LB  /  RB", "Z  /  X", "J  /  L"],
		["Rear brake  /  Slide", "A", "Shift", "P"],
		["Camera  /  Look back", "X  /  B", "C  /  V", "N  /  B"],
		["Recover", "Y", "R", "O"],
		["Attach  /  Release tow strap", "Click left stick", "T", "U"],
		["Toggle HUD  /  Pause", "View  /  Menu", "H  /  Esc", "H  /  Esc"]
	]
	for i in lines.size():
		for j in 4:
			txt(
				Vector2(x + cols[j], y + 112 + i * 51),
				lines[i][j],
				24,
				ORANGE if i == 0 else PAPER,
				DISPLAY if i == 0 else body
			)
		box(x, y + 124 + i * 51, 1320, 1, Color("ffffff24"))
	txt(
		Vector2(x, y + 614),
		"Tow within 30 ft at under 3 mph. Ease into the pull. Release the strap before the tension gauge turns red.",
		22,
		YELLOW
	)
	txt(
		Vector2(x, y + 659),
		"Dig with both triggers from rest. Pull back while accelerating for a wheelie. Push forward while braking for a stoppie.",
		23,
		DIM
	)
	txt(Vector2(x, y + 731), "ESC / B    BACK           F11    FULLSCREEN", 25, PAPER, DISPLAY)


func dashboard(i: int, size: Vector2):
	var m = game.riders[i]
	var hue := ORANGE if i == 0 else CYAN
	var h := size.y
	var width := size.x
	gradient(0, 0, width, 116, Color("08111b86"), Color("08111b00"), false)
	gradient(0, h - 168, width, 168, Color("080c1200"), Color("080c1297"), false)
	slash(30, 29, 59, 40, hue, 8.)
	txt(Vector2(58, 59), "P%d" % (i + 1), 27, PAPER if not i else INK, DISPLAY, 1)
	txt(Vector2(101, 57), game.RIDES[m.kind], 27, PAPER, DISPLAY, 0, 3)
	var badge: String = "CUSTOM LINE" if game.markers else game.place_name(game.site).to_upper()
	if game.training:
		badge = "TOW RESCUE"
	txt(Vector2(width - 33, 54), badge, 24, PAPER, DISPLAY, 2, 3)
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
	var camera: String = game.CAMS[game.cameras[i].mode]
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
		var key := "Y"
		if game.controls.slots[i] == -3:
			key = "O"
		if game.controls.slots[i] == -2:
			key = "R"
		slash(width * .5 - 179, h * .195, 358, 62, Color("141c25ed"))
		txt(
			Vector2(width * .5, h * .195 + 42),
			"%s   RESPAWN    /    %.1f S" % [key, m.disabled],
			33,
			PAPER,
			DISPLAY,
			1
		)
	elif game.training or game.tow.attached or m.bogged:
		recovery(i, width)
	elif m.stunt:
		slash(width * .5 - 112, 71, 224, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), m.stunt.to_upper(), 35, YELLOW, DISPLAY, 1)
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
	elif m.air > .22:
		slash(width * .5 - 110, 71, 220, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), "AIR   %.2f S" % m.air, 36, PAPER, DISPLAY, 1)
	elif m.landing_time > 0 and m.last_air > .49:
		var msg := "%.0f FT    /    %.2f S" % [m.last_distance * FEET, m.last_air]
		slash(width * .5 - 134, 71, 268, 50, Color("141c25e8"))
		txt(
			Vector2(width * .5, 107),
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
		var low := 190 if game.training or game.tow.attached or m.bogged else 151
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
	return "T" if slot == game.Keys.LEFT else ("U" if slot == game.Keys.RIGHT else "L3")


func recovery(i: int, width: float):
	var event = game.rescue
	var slot: int = game.controls.slots[i]
	var retry := "R" if slot == game.Keys.LEFT else ("O" if slot == game.Keys.RIGHT else "Y")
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
		var remaining := ceili(30. * (1. - event.progress))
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
			if game.active == 2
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
