extends Node2D

static var hud_labels = preload("res://src/ui/HudLabels.cs").new()

var body := FontVariation.new()
const DISPLAY = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
const PAPER = Color("f7f4ec")
const INK = Color("0a141e")
const SLATE = Color("142432")
const EDGE = Color("2a3b47")
const DIM = Color("acbdc4")
const ORANGE = Color("ff6228")
const CYAN = Color("54dcf6")
const YELLOW = Color("ffd880")
const SHADOW = Color("100c12ab")
const MPH := .621371192
const MILES := 1. / 1609.344
const FEET := 1. / .3048
const INCHES := 1. / .0254


func _ready():
	# The variable font starts at weight 100. 480 holds up at couch distance.
	body.base_font = preload("res://assets/fonts/Outfit.ttf")
	body.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): 480}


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


# Both game scenes use the same 1600 × 900 design space. Wider views
# preserve the left rail and move the secondary panel to the right.
const MENU_X := 79.
const MENU_W := 540.
const MENU_TOP := 208.
const MENU_LIST := MENU_TOP + 76.


func menu_backdrop(s: Vector2, darken := false):
	gradient(0, 0, s.x * .66, s.y, Color("0a1118fb"), Color("0a111800"))
	gradient(0, 0, s.x * .39, s.y, Color("0c121ae8"), Color("0c121a00"))
	gradient(0, s.y - 200, s.x, 200, Color("080b1000"), Color("080b10c1"), false)
	if darken:
		box(0, 0, s.x, s.y, Color("060b1264"))


func ride_header(context: String, live: bool):
	mark(83, 56, 1.)
	var stamp := "SLIPCREST    /    " + context.to_upper()
	txt(Vector2(166, 78), stamp, fit(stamp, body, 21, 495.), PAPER)
	txt(Vector2(75, 174), "RIDE MENU", 93, PAPER, DISPLAY)
	if live:
		txt(Vector2(616, 171), "LIVE", 21, CYAN, DISPLAY, 2)


func ride_code(s: Vector2, room):
	box(s.x - 540., 48., 465., 174., Color("0c141ff2"))
	box(s.x - 540., 48., 6., 174., ORANGE)
	var name: String = room.title.to_upper()
	txt(Vector2(s.x - 508., 93.), name, fit(name,DISPLAY,37,303.), PAPER, DISPLAY)
	txt(Vector2(s.x - 103., 91.), "%d / 10" % room.seats.size(), 24, CYAN, body, 2)
	txt(Vector2(s.x - 508., 150.), "RIDE CODE", 23, DIM)
	txt(Vector2(s.x - 103., 162.), room.invite, 56, PAPER, DISPLAY, 2)
	txt(Vector2(s.x - 508., 199.), ("PUBLIC" if room.listed else "UNLISTED") + "    /    Ride stays live", 20, DIM)


func rider_header(size: Vector2, number: int, vehicle: String, hue: Color):
	var width := size.x
	var h := size.y
	gradient(0, 0, width, 116, Color("08111b86"), Color("08111b00"), false)
	gradient(0, h - 168, width, 168, Color("080c1200"), Color("080c1297"), false)
	slash(30, 29, 59, 40, hue, 8.)
	txt(Vector2(58, 59), "P%d" % number, 27, INK, DISPLAY, 1)
	txt(Vector2(101, 57), vehicle.to_upper(), 27, PAPER, DISPLAY, 0, 3)


func ride_gauges(m, size: Vector2, camera, hue: Color):
	if camera.mode == 2 and not camera.rear and m.disabled <= 0.:
		cockpit(m, size, hue)
	else:
		speedometer(m, size, hue)


func ride_distance(m, size: Vector2, mode: int, jump: float):
	var camera: String = hud_labels.RideGameCams[mode]
	if mode == 2 and m.caged(): camera = "Cockpit"
	txt(Vector2(34, size.y - 59), "%.2f MI" % (m.total * MILES), 35, PAPER, DISPLAY, 0, 4)
	txt(Vector2(35, size.y - 28), camera.to_upper() + ("    /    BEST JUMP %d FT" % roundi(jump * FEET) if jump > 0. else ""), 18, PAPER, body, 0, 3)


func menu_tabs(labels: Array, page: int, y: float):
	var w := MENU_W / labels.size()
	for i in labels.size():
		var x := MENU_X + w * i
		var shade := CYAN if i == page else DIM
		box(x, y, w - 3., 38., SLATE if i == page else INK)
		box(x, y + 36., w - 3., 3., CYAN if i == page else EDGE)
		var px := fit(labels[i], DISPLAY, 22, w - 15.)
		txt(Vector2(x + w * .5, y + 26.), labels[i], px, shade, DISPLAY, 1)
	if labels.size() > 1:
		legend(Vector2(MENU_X + 1., y + 64.), "{tabs}   Switch tabs", 18, DIM, 0, 3)


func menu_spacing(s: Vector2, rows: float, top := MENU_LIST) -> float:
	return minf(62., floorf((s.y - top - 105.) / maxf(1., rows)))


func menu_footer(s: Vector2, message: String, controls := "{ok}  Select       {back}  Resume"):
	var w := s.x - 2. * MENU_X
	box(MENU_X, s.y - 93., w, 1., Color("aecbd33f"))
	var room := w - legend(Vector2(s.x - MENU_X, s.y - 49.), controls, 20, DIM, 2, 3) - 50.
	legend(Vector2(MENU_X, s.y - 49.), message, squeeze(message, 21, room), PAPER, 0, 3)


func map_header(size: Vector2, region: String, title: String, has_trails: bool, trails: bool):
	box(0, 0, size.x, size.y, Color("080f19fc"))
	mark(75, 53, .92)
	txt(Vector2(153, 75), "FIELD GUIDE     /     " + region, 20, CYAN)
	txt(Vector2(70, 149), title, fit(title, DISPLAY, 74, 475.), PAPER, DISPLAY)
	txt(Vector2(75, 195), "PLACES", 27, DIM if trails else PAPER, DISPLAY)
	if has_trails:
		txt(Vector2(192, 195), "TRAILS", 27, PAPER if trails else DIM, DISPLAY)
		legend(Vector2(538, 194), "{tabs}", 18, DIM, 2)
	box(75, 206, 463, 2, EDGE)
	box(193 if trails else 75, 204, 79, 5, ORANGE)


func map_footer(message: String):
	box(74, 821, 1436, 2, EDGE)
	legend(Vector2(74, 864), message, squeeze(message, 22, 1230.), PAPER)
	legend(Vector2(1510, 864), "{back}  Back", 22, DIM, 2)


# The HUD redraws every frame. Canvas primitives batch without uploading and
# retiring a triangulated polygon buffer for every plate, tick and arrow.
static var unit_disc: ArrayMesh


func solid(points: PackedVector2Array, color: Color):
	draw_primitive(points, PackedColorArray([color]), PackedVector2Array())


func disc(center: Vector2, radius: float, color: Color):
	if not unit_disc:
		var vertices := PackedVector2Array()
		var indices := PackedInt32Array()
		for i in 32:
			vertices.append(Vector2.from_angle(i * TAU / 32.))
			if i >= 2:
				indices.append(0)
				indices.append(i - 1)
				indices.append(i)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		unit_disc = ArrayMesh.new()
		unit_disc.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	draw_mesh(unit_disc, null, Transform2D(0., Vector2.ONE * radius, 0., center), color)


func stroke(points: PackedVector2Array, color: Color, width: float, aa := true):
	for i in range(1, points.size()):
		draw_line(points[i - 1], points[i], color, width, aa)


func slash(x: float, y: float, w: float, h: float, c: Color, cut := 11.):
	solid(
		PackedVector2Array(
			[Vector2(x + cut, y), Vector2(x + w, y), Vector2(x + w - cut, y + h), Vector2(x, y + h)]
		),
		c
	)


func gradient(x: float, y: float, w: float, h: float, a: Color, b: Color, horizontal := true):
	var p := PackedVector2Array(
		[Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]
	)
	draw_primitive(p, PackedColorArray([a, b, b, a] if horizontal else [a, a, b, b]), PackedVector2Array())


func txt(p: Vector2, s: String, px: int, c := PAPER, f: Font = body, align := 0, out := 0):
	if align:
		p.x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * align * .5
	if out:
		draw_string_outline(f, p.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, out, SHADOW)
	draw_string(f, p.round(), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)


func box(x: float, y: float, w: float, h: float, c: Color):
	draw_rect(Rect2(x, y, w, h), c)


# Use the same focus, spacing and drop selector in the garage and on a ride.
func menu_choice(x: float, y: float, w: float, h: float, label: String, value: String, active: bool, selector := false):
	box(x, y, w, h, ORANGE if active else SLATE)
	if selector and not active:
		box(x, y, 4., h, CYAN)
	var space := minf(w * .52, body.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x)
	var cap := label.to_upper()
	var px := fit(cap, DISPLAY, mini(39, roundi(h * (.52 if h > 62. else .6))), w - 58 - space)
	txt(Vector2(x + 21, y + h * .5 + px * .34), cap, px, INK if active else PAPER, DISPLAY)
	if not value.is_empty():
		px = fit(value, body, 23, space)
		var shade := INK if active else (CYAN if selector else DIM)
		txt(Vector2(x + w - 22, y + h * .5 + px * .34), value, px, shade, body, 2)


# A compact first-person display occupies the existing right instrument
# area, including narrow split-screen panels. Read the live chassis only.
func cockpit(m, size: Vector2, hue: Color):
	var x:=size.x-281.
	var y:=size.y-148.
	box(x,y,252.,128.,Color("06131bef"))
	box(x,y,252.,3.,hue)
	var warning: bool = m.rpm>=9100.
	var shade: Color = YELLOW if warning else hue
	txt(Vector2(x+17.,y+28.),"%d RPM"%roundi(m.rpm),19,shade,DISPLAY)
	txt(Vector2(x+235.,y+28.),"SHIFT" if warning else ("MANUAL" if m.manual else "AUTO"),17,shade,DISPLAY,2)
	for i in 22:
		box(x+17.+10.*i,y+36.,8.,8.,(YELLOW if i>=19 else hue) if m.rpm>i*467. else Color("334655"))
	txt(Vector2(x+113.,y+110.),"%03d"%roundi(m.speed()*MPH),74,PAPER,DISPLAY,2)
	txt(Vector2(x+121.,y+108.),"MPH",21,DIM,DISPLAY)
	box(x+181.,y+57.,53.,56.,hue)
	var gear: String = "R" if m.throttle<-.12 else ("N" if m.clutch_pressed else str(m.gear))
	txt(Vector2(x+207.,y+101.),gear,46,INK,DISPLAY,1)
	if m.grounded and m.disabled<=0. and not m.bogged:
		txt(Vector2(35,size.y-100),"RUT   %.1f IN"%(m.rut_gauge*INCHES),23,CYAN,DISPLAY,0,3)
	if m.wear:
		var issue: String=m.fault()
		var status: String=issue if issue else "%d°F     /     %d%% HEALTH" % [roundi(m.temperature*1.8+32.),roundi((1.-m.damage)*100.)]
		txt(Vector2(x+249.,y-9.),status,20,YELLOW if issue else PAPER,DISPLAY,2,3)
	elif m.kind==hud_labels.MachineUtv or m.induction:
		box(x+113.,y-18.,139.,9.,Color("ffffff54"))
		box(x+113.,y-18.,139.*clampf(m.boost,0.,1.),9.,CYAN)
		txt(Vector2(x+101.,y-8.),"BOOST",16,CYAN,DISPLAY,2,3)


func speedometer(m, size: Vector2, hue := ORANGE):
	var width := size.x
	var h := size.y
	var x := width - 78
	if m.grounded and m.disabled <= 0. and not m.bogged:
		txt(Vector2(35, h - 100), "RUT   %.1f IN" % (m.rut_gauge * INCHES), 23, CYAN, DISPLAY, 0, 3)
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
		PAPER if hue == ORANGE else INK,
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
		var issue: String = m.fault()
		txt(Vector2(width-36,h-183),issue if issue else "TIRES   "+tyres,19,YELLOW if issue else DIM,DISPLAY,2,3)
	if m.kind == hud_labels.MachineUtv or m.induction == 1:
		var turbo := clampf(m.boost, 0., 1.)
		txt(Vector2(width - 181, h - 119), "BOOST", 16, CYAN, DISPLAY, 0, 3)
		box(width - 127, h - 130, 92, 9, Color("ffffff54"))
		if turbo > .001:
			box(width - 127, h - 130, 92 * turbo, 9, CYAN)

# Reserved strip between the odometer and speedometer in every viewport.
# Even the narrowest split view has 300 canvas units here. Leave the last
# 50 units below it free for the optional performance readout.
func feedback(m, size: Vector2, message := "", best := 0.):
	var color := YELLOW
	if not message:
		var drift: float = m.drift_angle()
		if m.air > .22:
			message = "%d FT    /    %.1f S" % [roundi(m.jump_distance * FEET), m.air]
			color = PAPER
		elif m.landing_time > 0. and m.last_air > .49:
			var record: bool = m.last_distance >= best
			message = "%d FT    /    %s" % [roundi(m.last_distance * FEET), "NEW BEST" if record else "BEST %d" % roundi(best * FEET)]
			color = YELLOW if record else PAPER
		elif m.stunt:
			message = m.stunt.to_upper()
		elif drift > 0.:
			message = "DRIFT   %d°" % roundi(rad_to_deg(drift))
		elif m.front_hold > .44 and m.wheels.back().contact and m.wheels.back().slip > 4.:
			message = "BURNOUT"
	if not message:
		return
	var x := size.x * .5
	var y := size.y - 110.
	var half := clampf(x-293.,96.,137.)
	var px := fit(message, DISPLAY, 34, 2.*half-24.)
	slash(x-half, y, 2.*half, 52, Color("101b25e6"))
	txt(Vector2(x, y+26.+px*.34), message, px, color, DISPLAY, 1)


# Draw something laid out elsewhere in the design space at another size.
func inset(from: Vector2, to: Vector2, factor: float):
	draw_set_transform((to - from * factor) * unit, 0, Vector2.ONE * unit * factor)


# Name a command in braces to draw its button or key, as in "{ok} Select".
# Show the device that sent the last command. {pad:A} and {key:M} name one.
const PADS := {
	"ok": ["A"], "back": ["B"], "cam": ["X"], "reset": ["Y"], "pause": ["Menu"], "hud": ["View"],
	"tow": ["L3"], "tabs": ["LB", "RB"], "next": ["RB"], "zoom": ["LT", "RT"],
	"move": ["Left stick"], "look": ["Right stick"],
	"vertical": ["+v"], "sides": ["+h"], "arrows": ["+"], "up": ["+u"]
}
const KEYS := {
	"ok": ["Enter"], "back": ["Esc"], "cam": ["C"], "reset": ["R"], "pause": ["Esc"], "hud": ["H"],
	"tow": ["T"], "tabs": ["Q", "E"], "next": ["E"], "zoom": ["Q", "E"],
	"move": ["W", "A", "S", "D"], "look": ["<", "^", "v", ">"],
	"vertical": ["^", "v"], "sides": ["<", ">"], "arrows": ["<", "^", "v", ">"], "up": ["^"]
}
static var plate: StyleBoxFlat
var on_pad := false
var unit := 1.


func legend_width(s: String, px: int) -> float:
	return legend(Vector2.ZERO, s, px, PAPER, 0, 0, false)


func squeeze(s: String, px: int, width: float) -> int:
	return mini(px, floori(px * width / maxf(1., legend_width(s, px))))


# Return the width drawn.
func legend(p: Vector2, s: String, px: int, c := PAPER, align := 0, out := 0, ink := true) -> float:
	if align:
		p.x -= legend_width(s, px) * align * .5
	var x := p.x
	var first := true
	for part in s.split("{"):
		var words := part
		if not first:
			var stop := part.find("}")
			x += prompt(Vector2(x, p.y), part.left(stop), px, ink)
			words = part.substr(stop + 1)
		first = false
		if words.is_empty():
			continue
		if ink:
			txt(Vector2(x, p.y), words, px, c, body, 0, out)
		x += body.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return x - p.x


func prompt(p: Vector2, id: String, px: int, ink: bool) -> float:
	var pad := on_pad
	var caps: Array
	if id.contains(":"):
		pad = id.begins_with("pad:")
		caps = [id.get_slice(":", 1)]
	else:
		caps = (PADS if pad else KEYS)[id]
	var h := roundf(px * 1.36)
	var y := roundf(p.y - px * .36 - h * .5)
	var x := p.x
	for cap: String in caps:
		var w := h
		if cap.length() > 1 and not cap.begins_with("+"):
			w = maxf(h, body.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(px * .78)).x + px * .66)
		if ink:
			keycap(Rect2(roundf(x), y, w, h), cap, pad, px)
		x += w + px * .2
	return x - p.x - px * .2


func keycap(r: Rect2, cap: String, pad: bool, px: int):
	var mid := r.get_center()
	if cap.begins_with("+"):
		# Light the arms of the D-pad that apply.
		var arm := r.size.y * .32
		var reach := r.size.y * .5
		for side in 4:
			var lit: bool = cap.length() == 1 or [["u", "v"], ["h"], ["v"], ["h"]][side].has(cap[1])
			var way := Vector2.UP.rotated(side * PI * .5)
			var tip := mid + way * (reach + arm * .5) * .5
			var size := Vector2(arm, reach - arm * .5) if side % 2 == 0 else Vector2(reach - arm * .5, arm)
			box(tip.x - size.x * .5, tip.y - size.y * .5, size.x, size.y, PAPER if lit else Color(DIM, .42))
		box(mid.x - arm * .5, mid.y - arm * .5, arm, arm, Color(DIM, .42) if cap.length() > 1 else PAPER)
		return
	if not plate:
		plate = StyleBoxFlat.new()
		plate.bg_color = PAPER
	plate.set_corner_radius_all(int(r.size.y * .5) if pad and cap.length() < 3 else int(px * .26))
	draw_style_box(plate, r)
	var way := "^>v<".find(cap)
	if way >= 0:
		var points := PackedVector2Array()
		for q in [Vector2(0, -.29), Vector2(.29, .2), Vector2(-.29, .2)]:
			points.append(mid + (q * px * .92).rotated(way * PI * .5))
		solid(points, INK)
		return
	var small := roundi(px * (.78 if cap.length() > 1 else .92))
	txt(Vector2(mid.x, mid.y + small * .355), cap, small, INK, body, 1)


func fit(message: String, font: Font, px: int, width: float) -> int:
	var measured := font.get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	return px if measured <= width else maxi(1,floori(px*width/measured))


func room_plate(size: Vector2, room):
	var x := size.x - 470.
	var title: String = room.title.to_upper()
	box(x, 26, 436, 54, Color("101b25e6"))
	box(x, 26, 5, 54, CYAN)
	txt(Vector2(x+19,62),title,fit(title,DISPLAY,25,201.),PAPER,DISPLAY)
	txt(Vector2(x+279,61),"%d/10" % room.seats.size(),21,CYAN,DISPLAY,2)
	box(x+295,37,1,32,Color("ffffff45"))
	txt(Vector2(x+309,59),"CODE",17,DIM,DISPLAY)
	txt(Vector2(x+418,63),room.invite,30,PAPER,DISPLAY,2)
