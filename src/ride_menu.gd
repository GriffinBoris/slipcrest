extends RefCounted
# Menu order is shared by keyboard, controller navigation and the overlay.
const RIDE_SETTINGS := ["Air steering", "Graphics", "Shake", "Vibration",
		"Audio", "Controls", "Preferences", "Quit"]


static func rows(g) -> Array:
	if g.prefs.open:
		return g.prefs.LABELS
	if g.mode == g.Mode.SHOP:
		if g.pit.lab:
			return g.pit.LABELS + ["Back to workshop"]
		if g.pit.log_open:
			return ["Back to workshop"]
		var parts := ["Rider"] if g.layout else []
		return parts + ["Vehicle"] + g.PARTS + g.TRIM + ["Build slot", "Performance lab",
				"Rider log", "Walk around", "Badges", "Restore stock", "Done"]
	if g.mode == g.Mode.PAUSE:
		return paused(g) + RIDE_SETTINGS
	var garage := ["Single Player", "Multiplayer", "Split screen", "Settings", "Ride setup",
			"Delivery route", "Red Basin MX", "Parks & games", "Online events",
			"Ride", "Screen", "Ride with friend", "Tow rescue", "Rider 1", "Back",
			"Graphics", "Vibration", "Shake", "Air steering", "Audio"]
	if g.layout:
		garage.append("Rider 2")
	garage += ["Workshop", "Activity", "Drop zone", "Weather", "Dune seed",
			"Sandworms", "Controls", "Preferences"]
	if g.updates.enabled():
		garage.append("Updates")
	return garage + ["Quit"]


static func paused(g) -> Array:
	var list := ["Resume"]
	var service := ["Service vehicle"] if g.riders.any(func(m): return m.wear) else []
	if g.session.playing:
		if is_instance_of(g.session,g.GroupRide):
			var room = g.session.room
			list += ["Teleport to rider", g.session.rally.action(room.you), "Desert map", "Sandworms"]
			if room.you == 1 and not room.listed:
				service.append("Save camp")
		return list + service + ["Swap vehicle", "Restart line", "Leave ride"]
	if not g.training and g.event.kind == g.Events.FREE:
		list += ["Swap P1", "Swap P2"] if g.active == 2 else ["Swap vehicle"]
	list += ["Restart line", "Garage"] + service
	if g.active == 2:
		list.append("Split")
	if g.training:
		list[1] = "Retry rescue"
		list.append("Swap roles")
	elif g.event.kind == g.Events.BUILD:
		list[1] = "Reset course"
		list.append("Save and race")
	elif g.event.timed():
		list[1] = "Retry event"
		if g.event.is_race() and g.active == 1:
			list.append("Ghost")
	else:
		list.append("Mark start")
		if g.event.kind == g.Events.FREE:
			list += ["Map size", "Sandworms", "Desert map"]
			if g.active==1:
				list.append("Cancel call" if g.atlas.stranded else "Recovery call")
			if g.tow.attached:
				list.append("Winch")
	return list + ["Replay / Photo", "Weather"]
