extends Node2D

static var hud_labels = preload("res://src/ui/HudLabels.cs").new()

var body := FontVariation.new()
const DISPLAY = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
const PAPER = Color("f7f4ec")
const INK = Color("101820")
const DIM = Color("b6bec5")
const ORANGE = Color("ff561d")
const CYAN = Color("4ad9ff")
const YELLOW = Color("ffcf50")
const SHADOW = Color("100c12ab")
const MPH := .621371192
const MILES := 1. / 1609.344
const FEET := 1. / .3048
const INCHES := 1. / .0254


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
func fitted(s: String, face: Font, px: int, limit: float) -> int:
	var width := face.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return px if width <= limit else maxi(14, floori(px * limit / width))


func menu_choice(x: float, y: float, w: float, h: float, label: String, value: String, active: bool, selector := false):
	box(x, y, w, h, ORANGE if active else Color("142432"))
	if selector and not active:
		box(x, y, 4., h, CYAN)
	var space := minf(w * .52, body.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x)
	var cap := label.to_upper()
	var px := fitted(cap, DISPLAY, mini(32, roundi(h * .6)), w - 58 - space)
	txt(Vector2(x + 21, y + h * .5 + px * .34), cap, px, INK if active else PAPER, DISPLAY)
	if not value.is_empty():
		px = fitted(value, body, 23, space)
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
func feedback(m, size: Vector2, message := ""):
	var color := YELLOW
	if not message:
		var drift: float = m.drift_angle()
		if m.air > .22:
			message = "AIR   %.2f S" % m.air
			color = PAPER
		elif m.landing_time > 0. and m.last_air > .49:
			message = "%.0f FT    /    %.2f S" % [m.last_distance * FEET, m.last_air]
			color = YELLOW if m.last_air >= m.best_air else PAPER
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
