extends RefCounted
# Keep action IDs independent of the visible order. Workshop, lobby and
# device settings can restore focus to the exact item that opened them.
const PAGES := {
	"Single Player": ["Ride", "Rider 1", "Ride setup", "Delivery route", "Red Basin MX", "Parks & games", "Workshop", "Back"],
	"Multiplayer": ["Ride with friend", "Online events", "Split screen", "Back"],
	"Split screen": ["Ride", "Screen", "Rider 1", "Rider 2", "Tow rescue", "Ride setup", "Workshop", "Back"],
	"Ride setup": ["Ride", "Activity", "Drop zone", "Weather", "Dune seed", "Sandworms", "Back"],
	"Settings": ["Controls", "Preferences", "Graphics", "Vibration", "Shake", "Air steering", "Audio", "Back"],
}
const HINTS := {
	"Single Player": "Explore the dunes, race or take on a delivery.",
	"Multiplayer": "Host a ride, join friends or share this screen.",
	"Ride with friend": "Create a room, enter a code or browse public rides.",
	"Online events": "Host or join a private race or game of tag.",
	"Split screen": "Two riders on this device. Choose a layout and vehicles.",
	"Tow rescue": "Choose a distance, then pull your partner out of the sand.",
	"Delivery route": "Drive between the depot, pump house and mine.",
	"Red Basin MX": "Race the motocross circuit against the clock.",
	"Parks & games": "Pick a jump line, practice tricks or play tag.",
	"Ride setup": "Choose an activity, starting point and conditions.",
	"Workshop": "Change parts, paint and performance.",
	"Preferences": "Adjust handling, frame target, HUD and sound.",
	"Updates": "Check for a new version of Slipcrest.",
	"Settings": "Controls, display, handling and sound.",
	"Dune seed": "Choose a landscape or select to generate a new one.",
	"Sandworms": "Toggle sandworms in free ride.",
	"Graphics": "Select High or Performance. Set resolution in Preferences.",
}
const TITLES := {"Rider 1":"Player 1", "Rider 2":"Player 2", "Screen":"Layout",
	"Ride with friend":"Online free ride", "Online events":"Online races & tag", "Shake":"Camera shake"}
var page := ""
var parents: Array[String] = []


func reset():
	page = ""
	parents.clear()


func items(g) -> Array:
	if page != "":
		return PAGES[page]
	var main := ["Single Player", "Multiplayer", "Workshop", "Settings"]
	if g.updates.enabled():
		main.append("Updates")
	return main + ["Quit"]


func enter(g, next: String):
	parents.append(page)
	page = next
	if page == "Single Player" or page == "Split screen":
		g.layout = 0 if page == "Single Player" else maxi(1,g.layout)
		if g.activity == g.Events.FOLLOW and not g.layout:
			g.activity = g.Events.FREE
		if g.site == g.MARKED and not g.marked_available():
			g.site = 0
	g.cursor = g.rows().find(items(g)[0])
	if page == "Single Player" or page == "Split screen":
		if g.riders.size() != (2 if g.layout else 1):
			g.showcase()


func press(g, cmd: String) -> bool:
	var catalog: Array = g.rows()
	var action: String = catalog[g.cursor]
	var visible := items(g)
	if cmd in ["up","down"]:
		var step := 1 if cmd == "down" else -1
		var index := posmod(visible.find(action) + step,visible.size())
		g.cursor = catalog.find(visible[index])
		if "Tow rescue" in [action,visible[index]]:
			g.showcase()
		return true
	if cmd in ["back","pause","prev_tab"] or (cmd == "ok" and action == "Back"):
		g.cursor = catalog.find(page) if page != "" else 0
		page = parents.pop_back() if parents else ""
		if action == "Tow rescue":
			g.showcase()
		return true
	if cmd == "next_tab":
		if page == "":
			enter(g,"Settings")
		return true
	if cmd == "ok" and PAGES.has(action):
		enter(g,action)
		return true
	return false


func draw(ui, s: Vector2):
	var g = ui.game
	var main := page == ""
	var selected: String = g.rows()[g.cursor]
	var visible := items(g)
	var header := "SLIPCREST" if main else page.to_upper()
	var context := "GARAGE" if main else "SLIPCREST"
	if parents and parents.back() != "":
		context += "     /     " + parents.back().to_upper()
	ui.mark(86,56,1.)
	ui.txt(Vector2(173,79),context,22,ui.PAPER)
	ui.txt(Vector2(77,184),header,111 if main else 86,ui.PAPER,ui.DISPLAY)
	var y := 243. + .26*(s.y-900.)
	for i in visible.size():
		var id: String = visible[i]
		var chosen := selected == id
		var large := main and i < 2
		var height := 90. if large else 59.
		if main and i == 2:
			y += 33.
		if chosen:
			ui.slash(73,y,552,height,ui.ORANGE)
			ui.slash(625,y,16,height,ui.ORANGE)
		elif large:
			ui.slash(73,y,552,height,Color("142433da"))
		else:
			ui.box(89,y+height-1.,510,1,Color("d3e0f632"))
		var title: String = TITLES.get(id,id)
		var value: String = g.value(id)
		if id == "Ride":
			title = "Start ride"
			value = g.Events.NAMES[g.activity]
		if id == "Rider 1" and not g.layout:
			title = "Vehicle"
		if id == "Ride with friend":
			value = "1 – 10 riders"
		var base := y+height*.5+(15. if large else 9.)
		ui.txt(Vector2(107,base),title.to_upper(),49 if large else 30,ui.PAPER,ui.DISPLAY)
		if value:
			ui.txt(Vector2(586,base-1),value,22,ui.PAPER if chosen else ui.CYAN,ui.body,2)
		elif chosen and id in ["Single Player","Multiplayer","Settings","Workshop","Split screen","Ride setup"]:
			ui.txt(Vector2(585,base),"›",53 if large else 33,ui.PAPER,ui.body,2)
		y += height + (10. if large else 5.)
	var hint: String = HINTS.get(selected,"")
	if selected in ["Ride","Activity"]:
		hint = g.Events.HELP[g.activity]
	ui.txt(Vector2(87,s.y-112.),hint,22,ui.PAPER,ui.body,0,3)
	var help := "A / Enter    Select"
	if g.value(selected) != "" and selected != "Updates":
		help += "        ←  →    Change"
	if not main:
		help += "        B / Esc    Back"
	ui.txt(Vector2(87,s.y-54.),help,21,ui.DIM,ui.body,0,3)
	var title: String = g.RIDES[g.selection[0]]
	var detail := "%d CR" % g.event.credits
	if page == "Split screen" or (page == "Ride setup" and g.layout):
		title += "    /    " + g.RIDES[g.selection[1]]
	if selected == "Drop zone":
		title = g.place_name(g.overview()) if g.overview() >= 0 else g.value(selected)
		detail = "SEED   %06d" % g.world_seed
	elif selected == "Tow rescue":
		detail = "FIRST ATTEMPT" if not g.rescue_best else "%d CLEARED     /     BEST   %.2f S" % [g.rescue_count,g.rescue_best]
	elif selected in ["Activity","Ride"]:
		var key: String = g.Events.record_key(g.activity)
		if key in g.event.records:
			detail = ("BEST   %d PTS" if g.activity == g.Events.STYLE else "BEST   %.2f S") % g.event.records[key]
	ui.txt(Vector2(s.x-80.,s.y-91.),title.to_upper(),38,ui.PAPER,ui.DISPLAY,2,4)
	ui.txt(Vector2(s.x-80.,s.y-54.),detail,22,ui.CYAN,ui.body,2,3)
