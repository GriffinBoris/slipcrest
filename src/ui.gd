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
		slash(x + k * 18 * scale_factor, y, 30 * scale_factor, 25 * scale_factor, ORANGE, 18 * scale_factor)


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
	elif game.mode == game.Mode.GARAGE:
		menu(size, false)
	elif game.mode == game.Mode.PAUSE:
		menu(size, true)
	elif game.mode == game.Mode.HELP:
		help(size)
	else:
		join(size)
	if game.status_time > 0:
		txt(Vector2(size.x * .5, 87), game.status, 28, YELLOW, body, 1, 5)


func menu(s: Vector2, paused: bool):
	var h := s.y
	gradient(0, 0, s.x * .66, h, Color("0a1118fb"), Color("0a111800"))
	gradient(0, 0, s.x * .39, h, Color("0c121ae8"), Color("0c121a00"))
	gradient(0, h - 200, s.x, 200, Color("080b1000"), Color("080b10c1"), false)
	if paused:
		box(0, 0, s.x, h, Color("060b1264"))
		mark(83, 57, 1.)
		txt(Vector2(164, 79), "SLIPCREST    /    FREE RIDE", 21, PAPER)
		txt(Vector2(75, 177), "PAUSED", 100, PAPER, DISPLAY)
	else:
		mark(95, 72, 1.15)
		txt(Vector2(183, 97), "OFF-ROAD    /    FREE RIDE", 20, PAPER)
		txt(Vector2(68, 227), "SLIPCREST", 151, PAPER, DISPLAY)
		slash(83, 253, 64, 5, ORANGE, 3.)
		txt(Vector2(161, 263), "SAND SEA     /     268 KM²", 20, DIM)
		if game.best > 0.:
			txt(
				Vector2(s.x - 74, 74),
				"PERSONAL BEST     %.2f S AIR    /    %d KM/H" % [game.best, roundi(game.best_run)],
				21,
				PAPER,
				body,
				2,
				4
			)
	var list: Array = game.rows()
	var start: float = (211 if paused else 326) + (h - 900.) * .5
	var step := 53. if paused else 63.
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
			txt(Vector2(x, y + 39), label.to_upper(), 29, PAPER if chosen else Color("e1e6ed"), DISPLAY)
		if v:
			txt(Vector2(519, y + 38), v, 24, PAPER, body, 2)
			txt(Vector2(544, y + 38), "‹  ›", 27, PAPER if chosen else DIM)
	var hint := "↑ ↓   Select      ‹ ›   Change      Enter / A   Confirm"
	if paused:
		hint = "Enter / A   Select      Esc / B   Resume"
	txt(Vector2(89, h - 57), hint, 21, Color("d4dde4"))
	if not paused:
		var title: String = "01    /    " + game.RIDES[game.selection[0]]
		if game.layout:
			title += "        02    /    " + game.RIDES[game.selection[1]]
		txt(Vector2(s.x - 72, h - 86), title, 33, PAPER, DISPLAY, 2, 3)
		txt(
			Vector2(s.x - 72, h - 52),
			(
				game.LAYOUTS[game.layout].to_upper()
				if game.layout
				else "4-STROKE     •     " + ("QUAD" if game.selection[0] else "MOTOCROSS")
			),
			18,
			PAPER,
			body,
			2
		)
	if game.controls.reconnect >= 0:
		join(s)


func join(s: Vector2):
	var i: int = game.controls.reconnect
	var lost := i >= 0
	var x := s.x * .5
	var y := s.y * .5
	box(0, 0, s.x, s.y, Color("0a111ad9"))
	mark(x - 33, y - 184, 1.1)
	var title := "RECONNECT RIDER %d" % (i + 1) if lost else "RIDER 2  /  JOIN"
	txt(Vector2(x, y - 55), title, 89, PAPER, DISPLAY, 1)
	var device: String = game.Keys.label(game.controls.slots[0])
	if not lost:
		txt(Vector2(x, y + 6), "Rider 1 ready    •    " + device, 27, CYAN, body, 1)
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
		["Toggle HUD  /  Pause", "View  /  Menu", "H  /  Esc", "H  /  Esc"]
	]
	for i in lines.size():
		for j in 4:
			txt(
				Vector2(x + cols[j], y + 128 + i * 57),
				lines[i][j],
				24,
				ORANGE if i == 0 else PAPER,
				DISPLAY if i == 0 else body
			)
		box(x, y + 142 + i * 57, 1320, 1, Color("ffffff24"))
	txt(
		Vector2(x, y + 659),
		"Dig from rest with throttle + brake. Use the right stick to orbit. Release the stick to level out.",
		25,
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
	txt(Vector2(101, 57), game.RIDES[game.selection[i]], 27, PAPER, DISPLAY, 0, 3)
	var badge: String = "CUSTOM LINE" if game.markers else game.Machine.PLACES[game.site].to_upper()
	txt(Vector2(width - 33, 54), badge, 24, PAPER, DISPLAY, 2, 3)
	var x := width - 78
	txt(Vector2(x, h - 51), "%03d" % roundi(m.speed()), 88, PAPER, DISPLAY, 2, 5)
	txt(Vector2(width - 74, h - 52), "KM/H", 20, PAPER, DISPLAY, 0, 3)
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
	txt(Vector2(34, h - 59), "%.2f KM" % (m.total * .001), 35, PAPER, DISPLAY, 0, 4)
	txt(Vector2(35, h - 28), camera.to_upper() + "    /    BEST %.2f S" % m.best_air, 18, PAPER, body, 0, 3)
	if m.disabled > 0:
		txt(Vector2(width * .5, h * .28), "RECOVERING", 43, PAPER, DISPLAY, 1, 5)
	elif m.digging:
		slash(width * .5 - 129, 71, 258, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), "DIG    %d CM" % roundi(m.rut_depth * 100.), 34, YELLOW, DISPLAY, 1)
	elif m.air > .22:
		slash(width * .5 - 110, 71, 220, 53, Color("121b23d9"))
		txt(Vector2(width * .5, 110), "AIR   %.2f S" % m.air, 36, PAPER, DISPLAY, 1)
	elif m.landing_time > 0 and m.last_air > .49:
		var msg := "%.1f M    /    %.2f S" % [m.last_distance, m.last_air]
		slash(width * .5 - 134, 71, 268, 50, Color("141c25e8"))
		txt(Vector2(width * .5, 107), msg, 32, YELLOW if m.last_air >= m.best_air else PAPER, DISPLAY, 1)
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
		point = point.clamp(Vector2(63, 141), size - Vector2(63, 132))
		var text := "P%d    %d m" % [2 - i, roundi(delta.length())]
		slash(point.x - 54, point.y - 23, 108, 31, CYAN if not i else ORANGE, 6.)
		txt(point + Vector2(0, 0), text, 19, INK if not i else PAPER, DISPLAY, 1)
