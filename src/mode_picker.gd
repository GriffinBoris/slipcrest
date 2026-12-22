extends RefCounted

# The first tile is always a one-press free ride. Setup and Workshop
# stay in the same place regardless of which modes the device supports.
const ACTIONS := ["Ride setup", "Workshop", "Back"]
const SOLO := ["Ride", "Valley sprint", "Freestyle", "Hill climb", "Delivery route",
	"Half-mile drag", "Red Basin MX", "Parks & games", "Build a course", "Custom race"] + ACTIONS
const SPLIT := ["Ride", "Valley sprint", "Freestyle", "Hill climb", "Follow the leader",
	"Half-mile drag", "Build a course", "Custom race", "Tow rescue"] + ACTIONS
const SUBTITLE := {
	"Ride": "Open dunes", "Valley sprint": "5 gates", "Freestyle": "60 seconds",
	"Hill climb": "30 seconds", "Delivery route": "Haul cargo", "Half-mile drag": "Standing start",
	"Red Basin MX": "2 laps", "Parks & games": "Tricks and tag", "Build a course": "Place gates",
	"Custom race": "Saved route", "Follow the leader": "Chase the trail",
}


static func move(items: Array, action: String, cmd: String) -> String:
	var count := items.size() - ACTIONS.size()
	var index := items.find(action)
	var footer := index >= count
	var row := 5 if footer else index / 2
	var column := index - count if footer else index % 2
	if cmd == "up" or cmd == "down":
		row = posmod(row + (1 if cmd == "down" else -1), 6)
		if footer:
			column = 1 if column == 2 else 0
	else:
		column = posmod(column + (1 if cmd == "right" else -1), 3 if footer else 2)
	return items[count + column] if row == 5 else items[mini(row * 2 + column, count - 1)]


static func locked(g, id: String) -> bool:
	return id == "Custom race" and not g.world_seed in g.event.worlds


static func activity(g, id: String) -> int:
	return g.Events.FREE if id == "Ride" else g.Events.NAMES.find(id)


static func explain(g, kind: int) -> String:
	if kind == g.Events.FREE and not g.layout:
		return "Explore at your own pace. Set your vehicle and starting point in Ride setup."
	if kind == g.Events.BUILD:
		return "Drive your line and place at least two gates. Pause to save and race your course."
	return g.Events.HELP[kind]


static func icon(ui, p: Vector2, id: String, col: Color):
	match id:
		"Ride", "Hill climb":
			var height := 17 if id == "Hill climb" else 9
			ui.stroke(PackedVector2Array([p+Vector2(-20,10),p+Vector2(-9,-5),
				p+Vector2(-2,2),p+Vector2(8,-height),p+Vector2(20,10)]),col,3.)
			ui.draw_line(p+Vector2(-18,13),p+Vector2(19,13),col,2.,true)
			if id == "Ride":
				ui.disc(p+Vector2(-10,-14),4.,col)
		"Valley sprint", "Custom race", "Red Basin MX":
			ui.draw_line(p+Vector2(-12,17),p+Vector2(-12,-16),col,3.,true)
			for j in 3:
				for k in 4:
					if (j+k)%2 == 0 or id == "Valley sprint":
						ui.box(p.x-12+k*7,p.y-15+j*6,7,6,col)
			if id == "Red Basin MX":
				ui.draw_line(p+Vector2(-5,14),p+Vector2(16,14),col,3.,true)
		"Delivery route":
			var a := p+Vector2(0,-17)
			var b := p+Vector2(16,-9)
			var c := p+Vector2(-16,-9)
			ui.stroke(PackedVector2Array([a,b,b+Vector2(0,18),p+Vector2(0,17),c+Vector2(0,18),c,a]),col,2.8)
			ui.stroke(PackedVector2Array([b,p,c]),col,2.8)
			ui.draw_line(p,p+Vector2(0,17),col,2.8,true)
		"Build a course", "Tow rescue":
			var a := p+Vector2(-14,12)
			var b := p+Vector2(14,-12)
			ui.stroke(PackedVector2Array([a,a+Vector2(0,-12),b+Vector2(0,12),b]),col,3.)
			ui.disc(a,5.,col)
			ui.disc(b,5.,col)
		"Freestyle", "Parks & games":
			var points := PackedVector2Array()
			for k in 11:
				points.append(p+Vector2.from_angle(k*TAU/10.-PI*.5)*(18. if k%2==0 else 8.))
			ui.stroke(points,col,3.)
		_:
			for k in 3 if id == "Half-mile drag" else 2:
				var tip := p+Vector2(12*k-5,0)
				ui.stroke(PackedVector2Array([tip+Vector2(-10,-13),tip,tip+Vector2(-10,13)]),col,3.5)


static func draw(ui, s: Vector2, items: Array, selected: String, hint: String):
	var g = ui.game
	var y := 202. + (s.y - 900.) * .35
	var cols := items.size() - ACTIONS.size()
	var muted := Color("c4d1d7")
	for i in cols:
		var id: String = items[i]
		var active := id == selected
		var unavailable := locked(g, id)
		var x := 79. + 344. * (i % 2)
		var top := y + 94. * (i / 2)
		var wide := id == "Tow rescue"
		var w := 678. if wide else 334.
		var title: String = "Free ride" if id == "Ride" else id
		var description: String = "Save a course first" if unavailable else SUBTITLE.get(id,"")
		ui.slash(x,top,w,85,ui.ORANGE if active else Color("0e1c29e8"))
		if wide:
			description = "Pull your partner free"
			ui.txt(Vector2(x+w-31,top+51),"‹   "+g.value(id)+"   ›",23,ui.PAPER if active else ui.CYAN,ui.body,2)
		icon(ui,Vector2(x+43,top+42),id,ui.PAPER if active else (ui.DIM if unavailable else ui.CYAN))
		ui.txt(Vector2(x+81,top+39),title.to_upper(),31,ui.DIM if unavailable and not active else ui.PAPER,ui.DISPLAY)
		ui.txt(Vector2(x+82,top+66),description,19,ui.PAPER if active else muted)
	y += 480.
	for i in ACTIONS.size():
		var x := 79. + i*230.
		var active: bool = ACTIONS[i] == selected
		ui.slash(x,y,218,54,ui.ORANGE if active else Color("162536da"),8.)
		ui.txt(Vector2(x+109,y+36),ACTIONS[i].to_upper(),26,ui.PAPER,ui.DISPLAY,1)
	var kind := activity(g,selected)
	if kind >= 0:
		hint = explain(g,kind)
		if locked(g,selected):
			hint = "Choose Build a course and save a route on this landscape to unlock the race."
	ui.txt(Vector2(87,s.y-105),hint,21,ui.PAPER,ui.body,0,3)
	var help := "A / Enter    Select" if kind < 0 or locked(g,selected) else "A / Enter    Ride"
	if selected == "Tow rescue":
		help += "         ←  →    Distance"
	elif kind >= 0 and not locked(g,selected):
		help += "         RB / E    Ride setup"
	ui.txt(Vector2(87,s.y-52),help+"         B / Esc    Back",20,muted,ui.body,0,3)
