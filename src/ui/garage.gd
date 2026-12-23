extends RefCounted
# Keep action IDs independent of the visible order. Workshop, lobby and
# device settings can restore focus to the exact item that opened them.
const Picker = preload("res://src/ui/mode_picker.gd")
const SPLIT_SETUP := ["Ride", "Activity", "Screen", "Rider 1", "Rider 2", "Drop zone", "Weather", "Dune seed", "Sandworms", "Back"]
const PAGES := {
	"Single Player": Picker.SOLO,
	"Multiplayer": ["Ride with friend", "Online events", "Split screen", "Back"],
	"Split screen": Picker.SPLIT,
	"Ride setup": ["Ride", "Activity", "Rider 1", "Drop zone", "Weather", "Dune seed", "Sandworms", "Back"],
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
var setup_from := "Ride setup"
var actions := []
var catalog_state := -1


func picking() -> bool:
	return page in ["Single Player","Split screen"]


func catalog(g) -> Array:
	var state := int(g.layout != 0) + 2 * int(g.updates.enabled())
	if state != catalog_state:
		catalog_state = state
		actions = ["Single Player", "Multiplayer", "Split screen", "Settings", "Ride setup",
			"Delivery route", "Red Basin MX", "Parks & games", "Online events",
			"Ride", "Screen", "Ride with friend", "Tow rescue", "Rider 1", "Back",
			"Graphics", "Vibration", "Shake", "Air steering", "Audio"]
		if g.layout:
			actions.append("Rider 2")
		actions += ["Workshop", "Activity", "Drop zone", "Weather", "Dune seed",
			"Sandworms", "Controls", "Preferences"] + g.Events.NAMES.slice(1)
		if g.updates.enabled():
			actions.append("Updates")
		actions.append("Quit")
	return actions


func reset():
	page = ""
	parents.clear()


func items(g) -> Array:
	if page == "Ride setup" and g.layout:
		return SPLIT_SETUP
	if page != "":
		return PAGES[page]
	var main := ["Single Player", "Multiplayer", "Workshop", "Settings"]
	if g.updates.enabled():
		main.append("Updates")
	return main + ["Quit"]


func enter(g, next: String):
	if next == "Ride setup":
		setup_from = g.rows()[g.cursor]
	parents.append(page)
	page = next
	if picking():
		g.layout = 0 if page == "Single Player" else maxi(1,g.layout)
		g.activity = g.Events.FREE
		if g.site == g.MARKED and not g.marked_available():
			g.site = 0
	g.cursor = g.rows().find(items(g)[0])
	if picking():
		if g.riders.size() != (2 if g.layout else 1):
			g.showcase()


func press(g, cmd: String) -> bool:
	var ids: Array = g.rows()
	var action: String = ids[g.cursor]
	var visible := items(g)
	if picking() and action in visible:
		if cmd in ["up","down","left","right"]:
			if action == "Tow rescue" and cmd in ["left","right"]:
				return false
			var target := Picker.move(visible,action,cmd)
			g.cursor = ids.find(target)
			if "Tow rescue" in [action,target]:
				g.showcase()
			var focus := Picker.activity(g,target)
			if focus >= 0 and not Picker.locked(g,target):
				g.activity = focus
			return true
		if cmd in ["ok","next_tab"] and Picker.activity(g,action) >= 0:
			if Picker.locked(g,action):
				g.notify_user("Save a course on this landscape first")
				return true
			g.activity = Picker.activity(g,action)
			if cmd == "next_tab":
				enter(g,"Ride setup")
				return true
	if cmd in ["up","down"]:
		var step := 1 if cmd == "down" else -1
		var index := posmod(visible.find(action) + step,visible.size())
		g.cursor = ids.find(visible[index])
		if "Tow rescue" in [action,visible[index]]:
			g.showcase()
		return true
	if cmd in ["back","pause","prev_tab"] or (cmd == "ok" and action == "Back"):
		g.cursor = ids.find(setup_from if page == "Ride setup" else page) if page != "" else 0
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
	ui.txt(Vector2(77,172 if picking() else 184),header,111 if main else 86,ui.PAPER,ui.DISPLAY)
	if picking():
		Picker.draw(ui,s,visible,selected,HINTS.get(selected,""))
		if Picker.activity(g,selected) >= 0 or selected in ["Tow rescue","Ride setup","Workshop"]:
			vehicle_info(ui,s,selected)
		return
	var setup := page == "Ride setup"
	var y := (209. if setup else 243.) + .26*(s.y-900.)
	for i in visible.size():
		var id: String = visible[i]
		var chosen := selected == id
		var large := main and i < 2
		var online := page == "Multiplayer" and id != "Back"
		var height := 106. if online else (90. if large else (50. if setup and g.layout else 59.))
		if main and i == 2:
			y += 33.
		if chosen:
			ui.slash(73,y,552,height,ui.ORANGE)
			ui.slash(625,y,16,height,ui.ORANGE)
		elif large or online:
			ui.slash(73,y,552,height,Color("142433da"))
		else:
			ui.box(89,y+height-1.,510,1,Color("d3e0f632"))
		var title: String = TITLES.get(id,id)
		var value: String = g.value(id)
		if id == "Ride":
			title = "Start event" if g.activity else "Start ride"
		if id == "Rider 1" and not g.layout:
			title = "Vehicle"
		if online:
			ui.txt(Vector2(107,y+47),title.to_upper(),40,ui.PAPER,ui.DISPLAY)
			ui.txt(Vector2(108,y+81),HINTS[id],20,ui.PAPER if chosen else ui.DIM)
			y += 119.
			continue
		var base := y+height*.5+(15. if large else 9.)
		ui.txt(Vector2(107,base),title.to_upper(),49 if large else 30,ui.PAPER,ui.DISPLAY)
		if value:
			ui.txt(Vector2(586,base-1),value,22,ui.PAPER if chosen else ui.CYAN,ui.body,2)
		elif chosen and id in ["Single Player","Multiplayer","Settings","Workshop","Ride"]:
			ui.txt(Vector2(585,base),"›",53 if large else 33,ui.PAPER,ui.body,2)
		y += height + (10. if large else 5.)
	var hint: String = HINTS.get(selected,"")
	if selected in ["Ride","Activity"]:
		hint = Picker.explain(g,g.activity)
	if page != "Multiplayer":
		ui.txt(Vector2(87,s.y-112.),hint,22,ui.PAPER,ui.body,0,3)
	var help := "A / Enter    Select"
	if g.value(selected) != "" and selected != "Updates":
		help += "        ←  →    Change"
	if not main:
		help += "        B / Esc    Back"
	ui.txt(Vector2(87,s.y-54.),help,21,ui.DIM,ui.body,0,3)
	if page != "Multiplayer":
		vehicle_info(ui,s,selected)


func vehicle_info(ui,s: Vector2,selected: String):
	var g = ui.game
	var title: String = g.RIDES[g.selection[0]]
	var detail := "%d CR" % g.event.credits
	if page == "Split screen" or (page == "Ride setup" and g.layout):
		title += "    /    " + g.RIDES[g.selection[1]]
	if selected == "Drop zone":
		title = g.place_name(g.overview()) if g.overview() >= 0 else g.value(selected)
		detail = "SEED   %06d" % g.world_seed
	elif selected == "Tow rescue":
		detail = "FIRST ATTEMPT" if not g.rescue_best else "%d CLEARED     /     BEST   %.2f S" % [g.rescue_count,g.rescue_best]
	elif selected == "Activity" or Picker.activity(g,selected) >= 0:
		var kind := int(g.activity) if selected == "Activity" or page == "Ride setup" else Picker.activity(g,selected)
		var key: String = g.Events.record_key(kind)
		if key in g.event.records:
			detail = ("BEST   %d PTS" if kind == g.Events.STYLE else "BEST   %.2f S") % g.event.records[key]
	ui.txt(Vector2(s.x-80.,s.y-91.),title.to_upper(),38,ui.PAPER,ui.DISPLAY,2,4)
	ui.txt(Vector2(s.x-80.,s.y-54.),detail,22,ui.CYAN,ui.body,2,3)
