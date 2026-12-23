extends Node
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Rig = preload("res://src/rendering/vehicles/rig.gd")
const Field = preload("res://src/rendering/terrain/field.gd")
const SkyWorld = preload("res://src/rendering/terrain/desert.gd")
const Chase = preload("res://src/camera/ChaseCamera.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const Slough = preload("res://src/rendering/effects/slough.gd")
const EngineSound = preload("res://src/audio/sound.gd")
const Keys = preload("res://src/input/controls.gd")
const Interface = preload("res://src/ui/ui.gd")
const LAYOUTS = ["Solo", "Side by side", "Top & bottom"]
const Drops = preload("res://src/gameplay/drops.gd")
const Tumble = preload("res://src/rendering/vehicles/Tumble.cs")
const Tow = preload("res://src/simulation/vehicles/tow.gd")
const Rescue = preload("res://src/gameplay/RescueTrial.cs")
const Trails = preload("res://src/storage/trails.gd")
const Events = preload("res://src/gameplay/events.gd")
const Parks = preload("res://src/simulation/terrain/parks.gd")
const Replay = preload("res://src/camera/replay.gd")
const Bay = preload("res://src/rendering/vehicles/bay.gd")
const WEATHER := ["Day", "Sunset", "Night", "Sandstorm", "Dusk ride", "Day cycle"]
const TRIM := ["Gearbox", "Paint", "Wheels", "Exhaust"]
const FINISHES := [
	["Automatic", "Manual"],
	["Stock", "Ember", "Glacier", "Volt", "Graphite"],
	["Stock", "Black", "Bronze", "White"],
	["Stock", "Sport", "Deep"]
]
const MARKED := Drops.WILD + 1
const PARK_START := MARKED + 1
const RIDES = ["MX 450", "ATV 700", "Sand Rail 1600", "Dune Twin 350", "Turbo UTV", "Trophy Truck"]
const DESCRIPTIONS = [
	"MOTOCROSS", "UTILITY QUAD", "SAND RAIL", "SPORT QUAD", "TURBO SIDE-BY-SIDE", "DESERT TRUCK"
]
const PARTS = ["Tires", "Motor", "Power", "Suspension", "Pressure"]
const CHOICES = [
	["All terrain", "Paddle", "Hardpack"],
	["Stock", "Torque", "High rev", "Big bore", "Race build"],
	["Standard", "Mellow", "Race", "Holeshot", "Unlimited"],
	["Standard", "Plush", "Firm"],
	["Standard", "Low", "High"]
]
const NOTES = [
	[
		"A balanced tire for mixed terrain.",
		"Deep scoops bite into soft sand.",
		"Faster rolling on firm ground."
	],
	[
		"Factory gearing and power band.",
		"Pull harder at low speed.",
		"Trade low-end pull for top speed.",
		"More low-end torque for deep sand and steep climbs.",
		"A lighter flywheel and more power at high RPM."
	],
	[
		"A smooth, linear throttle.",
		"Ease into the power on loose slopes.",
		"More power and longer gears for fast runs.",
		"Quickest throttle response and short launch gears.",
		"Maximum power for long straights. Expect wheelspin."
	],
	[
		"Balanced for jumps and turns.",
		"More travel for rough crossings.",
		"Less body movement under load."
	],
	[
		"Balanced footprint for mixed sand.",
		"A wider footprint helps you float over deep sand.",
		"A smaller contact patch digs deeper into loose sand."
	]
]
const CAMS = ["Chase", "Wide", "Helmet"]
const Lobby = preload("res://src/ui/friend_lobby.gd")
const FriendRide = preload("res://src/network/friend_ride.gd")
enum Mode { GARAGE, JOIN, RIDE, PAUSE, HELP, SHOP, REPLAY, WALK, FRIEND }
var lobby := Lobby.new()
const GroupRide = preload("res://src/network/room_ride.gd")
var session := FriendRide.new()
var room_endpoint := GroupRide.Room.ENDPOINT
const HALF_WIDTH := 4096.
var area_center := Vector2.ZERO
var compact := true
var mode := Mode.GARAGE
var from_mode := Mode.GARAGE
var layout := 0
var selection := [0, 1]
var swap_choices := [0, 1]
var builds := [[], []]
var mechanic := 0
var trims := [[], []]
var activity := Events.FREE
var event := Events.new()
var weather := 0
var replay := Replay.new()
var bay := Bay.new()
var pit := preload("res://src/ui/pit.gd").new()
var menu_pad := Keys.LEFT
var trophies := 0
var rescue_times := [0., 0., 0.]
var event_profile := ""
var rescue_length := 0
var world_seed := 0
var wild := Vector2.ZERO
var lookout := -1
var falls := [null, null]
var site := 0
var cursor := 0
var sand := Sand.new()
var free_world: Sand
var trails: Trails
var saved_marks := []
var tow := Tow.new()
var rescue := Rescue.new()
var slough: Slough
var training := false
var joining_rescue := false
var return_layout := 0
var rescue_best := 0.
var rescue_count := 0
var desert := SkyWorld.new()
var controls := Keys.new()
var ui := Interface.new()
var updates := preload("res://src/storage/updates.gd").new()
var views := []
var panels := []
var riders := []
var fields := []
var outposts: Node3D
var life
var landscape := preload("res://src/world/desert_map.gd").new()
var cameras := []
var rear_view := preload("res://src/camera/rear_view.gd").new()
var look_inputs := []
var plumes := []
var motors := []
var sound_start_frame := 0
var rigs := []
var active := 1
var markers := []
var high := true
var audio_on := true
var shake := true
const Feedback = preload("res://src/input/ControllerFeedback.cs")
const VIBRATION_LABELS := ["Off", "Light", "Adaptive", "Strong"]
var feedback := [Feedback.new(), Feedback.new()]
var vibration := 2
var worms := false
var hunt := preload("res://src/gameplay/hunt.gd").new()
var air_assist := true
var hud := true
var hud_owner := Keys.NONE
var hud_seconds := 0.
var best := 0.
var best_run := 0.
var mileage := 0.
var menu_time := 0.
var status := ""
var status_time := 0.
var store_path := "user://riders.cfg"
var demo := false
var closing := false
var atlas := preload("res://src/ui/atlas.gd").new()
var home := preload("res://src/ui/garage.gd").new()
var prefs := preload("res://src/storage/preferences.gd").new()
var config := ConfigFile.new()


# Compile first-use vehicle and terrain methods during loading. Keep the
# throwaway contact patch out of saves, shared worlds and the ride clock.
static var simulation_warm := false


static func _warm_simulation():
	if simulation_warm:
		return
	var patch := Sand.new()
	var bike := Machine.new(patch)
	bike.spawn(Vector2.ZERO)
	const DT := 1. / 120.
	for i in 18:
		bike.step(DT, .9, 0., .12, 0., 0., false)
		patch.settle(DT)
	simulation_warm = true


func _ready():
	var verify := "--verify" in OS.get_cmdline_user_args()
	if verify:
		demo = true
	for i in 2:
		for model in RIDES.size():
			builds[i].append([0, 0, 0, 0, 0])
			trims[i].append([0, 0, 0, 0])
	if not demo:
		updates.connect_launcher(self)
		controls.binds.read(controls.Keys.FILE)
		trails = Trails.new(store_path)
		event_profile = store_path
		get_tree().auto_accept_quit = false
		world_seed = randi_range(1, 999999)
	if not demo and config.load(store_path) == OK:
		layout = clampi(int(config.get_value("game", "layout", 0)), 0, 2)
		for k in 2:
			selection[k] = clampi(
				int(config.get_value("game", "vehicle" + str(k), k)), 0, RIDES.size() - 1
			)
			for model in RIDES.size():
				var saved = config.get_value("workshop", "r%d_model%d" % [k, model], [])
				if saved is Array and saved.size() in [4, PARTS.size()]:
					for slot in saved.size():
						builds[k][model][slot] = clampi(int(saved[slot]), 0, CHOICES[slot].size() - 1)
				var trim = config.get_value("custom", "r%d_model%d" % [k, model], [])
				if trim is Array and trim.size() == TRIM.size():
					for part in TRIM.size():
						trims[k][model][part] = clampi(
							int(trim[part]), 0, FINISHES[part].size() - 1
						)
		event.restore(config)
		weather = clampi(int(config.get_value("game", "weather", 0)), 0, WEATHER.size() - 1)
		trophies = clampi(int(config.get_value("playground", "badges", 0)), 0, 3)
		world_seed = clampi(int(config.get_value("game", "seed", world_seed)), 0, 999999)
		site = clampi(
			int(config.get_value("game", "site", 0)), 0, PARK_START + Parks.SITES.size() - 1
		)
		high = config.get_value("game", "high", true)
		compact = config.get_value("game", "compact", true)
		air_assist = config.get_value("game", "air_assist", true)
		shake = config.get_value("game", "shake", true)
		vibration = clampi(int(config.get_value("game","vibration",2 if shake else 0)),0,3)
		worms = config.get_value("game","worms",false)
		audio_on = config.get_value("game", "audio", true)
		best = config.get_value("stats", "air", 0.)
		best_run = config.get_value("stats", "speed", 0.)
		mileage = config.get_value("stats", "distance", 0.)
		rescue_best = config.get_value("stats", "rescue_best", 0.)
		rescue_count = config.get_value("stats", "rescues", 0)
		rescue_times[0] = rescue_best
		for k in [1, 2]:
			rescue_times[k] = config.get_value("stats", "rescue%d" % k, 0.)
	pit.load_book(config)
	atlas.load_data(config)
	if world_seed:
		sand.reseed(world_seed)
	restore_tracks()
	wild = Drops.scout(sand)
	add_child(desert)
	if DisplayServer.get_name() != "headless":
		_warm_simulation()
		outposts = preload("res://src/world/outposts.gd").new()
		desert.add_child(outposts)
		outposts.sync(sand)
		life = preload("res://src/world/living_desert.gd").new()
		desert.add_child(life)
	desert.add_child(tow)
	desert.add_child(rescue)
	desert.add_child(event)
	desert.add_child(bay)
	rescue.visible = false
	desert.quality(high)
	EngineSound.buses()
	if not demo:
		prefs.read(config)
		prefs.prepare(self)
	if DisplayServer.get_name() != "headless":
		slough = Slough.new()
		desert.add_child(slough)
		for i in 2:
			var view := SubViewport.new()
			view.world_3d = get_viewport().world_3d
			view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			add_child(view)
			views.append(view)
			var cam := Chase.new()
			cam.slot = i
			view.add_child(cam)
			cam.current = true
			cameras.append(cam)
			var panel := TextureRect.new()
			panel.texture = view.get_texture()
			panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(panel)
			panels.append(panel)
	ui.game = self
	add_child(ui)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Input.joy_connection_changed.connect(device_changed)
	get_viewport().size_changed.connect(resize)
	garage()
	if verify:
		preload("res://src/probe.gd").verify.call_deferred(self)


func save_stats() -> bool:
	if demo:
		return true
	prefs.store(config)
	atlas.save(config)
	pit.save_book(config)
	if session.playing:
		# Only the local journal changes during an online ride. All garage
		# and world values still come from the pre-session snapshot.
		return config.save(store_path) == OK
	config.set_value("game", "layout", return_layout if training else layout)
	config.set_value("game", "site", site)
	config.set_value("game", "seed", world_seed)
	for k in 2:
		config.set_value("game", "vehicle" + str(k), selection[k])
		for model in RIDES.size():
			config.set_value("workshop", "r%d_model%d" % [k, model], builds[k][model])
			config.set_value("custom", "r%d_model%d" % [k, model], trims[k][model])
	config.set_value("game", "weather", weather)
	config.set_value("playground", "badges", trophies)
	event.store(config)
	config.set_value("game","vibration",vibration)
	config.set_value("game","worms",worms)
	config.set_value("game", "audio", audio_on)
	config.set_value("game", "high", high)
	config.set_value("game", "compact", compact)
	config.set_value("game", "shake", shake)
	config.set_value("game", "air_assist", air_assist)
	config.set_value("stats", "air", best)
	config.set_value("stats", "speed", best_run)
	config.set_value("stats", "distance", mileage)
	config.set_value("stats", "rescue_best", rescue_times[0])
	for k in [1, 2]:
		config.set_value("stats", "rescue%d" % k, rescue_times[k])
	config.set_value("stats", "rescues", rescue_count)
	if config.save(store_path) != OK:
		notify_user("Could not save records")
		return false
	return true


func _exit_tree():
	session.link.stop()
	save_tracks()
	save_stats()


func save_tracks() -> bool:
	if trails and not demo and not training and not session.playing and not trails.save(sand, saved_marks):
		notify_user("Could not save tracks")
		return false
	return true


func restore_tracks():
	saved_marks = []
	if trails and not demo:
		if trails.restore(sand):
			saved_marks = trails.marks.duplicate(true)
		else:
			notify_user("Track file unreadable  •  Starting on fresh sand")
	if site == MARKED and not marked_available():
		site = Drops.WILD


func marked_available() -> bool:
	return saved_marks.size() == (2 if layout else 1)


func switch_world(world: Sand):
	sand = world
	for field in fields:
		field.model = sand
		field.revision = -1


# Online play can use the second camera slot with a single visible view.
# Terrain buffers, on the other hand, belong only to active local views.
func sync_terrain_views():
	while fields.size() > active:
		var terrain = fields.pop_back()
		desert.receivers.erase(terrain)
		terrain.free()
	while fields.size() < active:
		var terrain := Field.new()
		desert.add_child(terrain)
		terrain.setup(sand, 2 << fields.size(), fields[0].tracks if fields else null)
		fields.append(terrain)
		if desert.climate >= 0:
			terrain.atmosphere(desert.climate)
			desert.receivers.append(terrain)


func resize():
	if not panels.is_empty():
		sync_terrain_views()
	prefs.apply_scale(self)
	var full := get_viewport().get_visible_rect().size
	if mode == Mode.REPLAY and replay.live and not views.is_empty():
		panels[0].size = full
		views[0].size = Vector2i(get_window().size)
		return
	var sz := full
	if active == 2:
		if layout == 1:
			sz.x = floorf(sz.x * .5)
		else:
			sz.y = floorf(sz.y * .5)
	for i in views.size():
		var visible: bool = i < active
		views[i].render_target_update_mode = (
			SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
		)
		panels[i].visible = visible
		if not visible:
			views[i].size = Vector2i(2, 2)
			continue
		# Match the actual panel pixels. Scaling twice made a 1080p Performance
		# ride fall as low as 805 x 453 even though telemetry said 68%.
		var pixels := Vector2(get_window().size) * sz / full
		views[i].size = Vector2i(pixels.ceil())
		panels[i].position = Vector2(sz.x * i, 0) if layout == 1 else Vector2(0, sz.y * i)
		panels[i].size = sz
		cameras[i].slot_aspect = sz.aspect()


func clear():
	prefs.open = false
	rear_view.reset()
	atlas.clear()
	for row in pit.book:
		row.drifting = 0.
	hud_owner = Keys.NONE
	hunt.clear()
	landscape = preload("res://src/world/desert_map.gd").new()
	if life:
		life.clear()
	replay.reset()
	event.stop()
	bay.visible = false
	tow.release()
	if slough:
		slough.clear()
	stop_rumble()
	for engine in motors:
		engine.stop()
	for list in [motors, rigs, plumes]:
		for item in list:
			item.free()
		list.clear()
	falls = [null, null]
	riders.clear()
	markers.clear()
	look_inputs.clear()


func create_player(i: int, where: Vector2, yaw: float, preview := false, guest := PackedByteArray()):
	var slot := mechanic if mode == Mode.SHOP else i
	var model: int = selection[slot] if guest.is_empty() else guest[0]
	var preview_pair: bool = preview and mode == Mode.GARAGE and rows()[cursor] == "Tow rescue"
	if training or preview_pair:
		var lead: int = rescue.driver if training else 0
		model = (
			[Machine.RAIL, Machine.UTV, Machine.TRUCK][rescue_length]
			if slot == lead
			else Machine.UTILITY
		)
	var parts: Array = builds[slot][model] if guest.is_empty() else Array(guest.slice(1, 6))
	var m := Machine.new(sand, model, [] if training or preview_pair else parts)
	if guest.is_empty() and not training and not preview_pair and (not session.playing or session is GroupRide):
		m.equip(pit.settings(self, slot, model))
	m.air_assist = air_assist
	m.spawn(where, yaw)
	var trim: Array = [0, 0, 0, 0] if training or preview_pair else trims[slot][model]
	if not guest.is_empty():
		trim = Array(guest.slice(6))
	m.manual = bool(trim[0])
	if mode == Mode.SHOP:
		# The workshop floor is level. Physics resumes on the real dunes at launch.
		m.basis = Basis.IDENTITY
		m.p = bay.position + Vector3.UP * m.com
	riders.append(m)
	look_inputs.append([Vector2.ZERO, false])
	var rig := Rig.new()
	desert.add_child(rig)
	rig.showroom = mode == Mode.SHOP
	rig.setup(m, slot == 1)
	rig.paint(trim[1])
	rig.graphics(m.livery)
	rig.rims(trim[2])
	rig.headlights(weather > 0 and mode != Mode.SHOP and (weather != SkyWorld.CYCLE or desert.lamp_needed))
	rig.sync()
	for key in ["Helmet", "Jacket", "SleeveL", "SleeveR"]:
		rig.joints[key].layers = 8 << i
	rigs.append(rig)
	if preview or views.is_empty():
		return
	var plume := Spray.new()
	desert.add_child(plume)
	plumes.append(plume)
	var engine := EngineSound.new()
	add_child(engine)
	engine.exhaust = trim[3]
	motors.append(engine)
	cameras[i].initialized = false
	cameras[i].mode = 0
	cameras[i].shake = shake


# Build one replacement in the existing world. The remote guest owns a rig
# and audio at index 1, but never occupies a local input or simulation slot.
func replace_player(i: int, old: Machine, guest := PackedByteArray()) -> Machine:
	var where := Vector2(old.p.x, old.p.z)
	var yaw := atan2(old.basis.z.x, old.basis.z.z)
	var camera_mode: int = cameras[i].mode if cameras else 0
	clear_fall(i)
	create_player(i, where, yaw, false, guest)
	var replacement: Machine = riders.pop_back()
	look_inputs.pop_back()
	if motors:
		motors[i].stop()
		cameras[i].mode = camera_mode
	for list in [motors, rigs, plumes]:
		if list:
			list[i].free()
			list[i] = list.pop_back()
	return replacement


func swap_vehicle(i: int):
	if swap_choices[i] == selection[i]:
		resume()
		return
	if session is GroupRide:
		session.unhook(self)
		session.discontinuity(self)
	hunt.reset(i)
	selection[i] = swap_choices[i]
	tow.release()
	replay.reset()
	riders[i] = replace_player(i, riders[i])
	look_inputs[i] = [Vector2.ZERO, false]
	if session.playing:
		session.link.mine = session.profile(self)
		if not session.link.hosting:
			session.prediction.reset_body()
			session.last_pose = 0
		session.next_send = 0
	save_stats()
	resume()
	notify_user("Rider %d    /    %s" % [i + 1, RIDES[selection[i]]])


func garage():
	home.reset()
	prefs.open = false
	clear()
	session.close(self)
	if session is GroupRide:
		session = FriendRide.new()
	if training:
		switch_world(free_world)
		free_world = null
		rescue.visible = false
		training = false
		layout = return_layout
	joining_rescue = false
	mode = Mode.GARAGE
	cursor = 0
	active = 1
	controls.reconnect = -1
	controls.slots = [Keys.LEFT, Keys.NONE]
	resize()
	showcase()


func showcase():
	clear()
	lookout = -1
	var overlook := Vector2(6340, -1496)
	if mode == Mode.SHOP:
		bay.show_vehicle(sand, overlook)
		bay.award(trophies)
	create_player(0, overlook, -.94, true)
	desert.conditions(0 if mode == Mode.SHOP else weather, 0., riders)
	rigs[0].headlights(desert.lamp_needed)
	var pair_preview: bool = mode == Mode.GARAGE and rows()[cursor] == "Tow rescue"
	if pair_preview or (layout > 0 and mode != Mode.SHOP):
		var pair := (
			Vector2(-2.9, 2.10)
			if riders[0].caged() or selection[1] in [2, 4, 5] or pair_preview
			else Vector2(-2.16, 1.65)
		)
		if (5 in selection and not pair_preview) or (pair_preview and rescue_length == 2):
			pair *= 1.32
		create_player(1, overlook + pair, -.70, true)
	if views.is_empty():
		return
	fields[0].sync(riders[0].p)
	fields[0].contact(rigs)
	cameras[0].cull_mask = 1 | 2 | 8 | 16
	orbit_menu()


func place_name(zone: int) -> String:
	if zone >= PARK_START:
		return Parks.PLACES[zone - PARK_START]
	if zone == MARKED:
		return "Marked line"
	return "Wild Dunes" if zone == Drops.WILD else Machine.PLACES[zone]


func start_at(zone: int) -> Vector2:
	if zone >= PARK_START:
		return Parks.SITES[zone - PARK_START]
	if zone == MARKED:
		return saved_marks[0][0]
	return wild if zone == Drops.WILD else Machine.SITES[zone]


func overview() -> int:
	if mode != Mode.GARAGE:
		return -1
	var labels := rows()
	if cursor >= labels.size():
		return -1
	if labels[cursor] in ["Activity","Drop zone"]:
		if activity == Events.DRAG:
			return PARK_START + 5
		if activity == Events.CLIMB:
			return PARK_START
		if activity == Events.SPRINT:
			return 0
		if activity == Events.CUSTOM or labels[cursor] == "Activity":
			return -1
		return site
	if labels[cursor] == "Dune seed":
		return Drops.WILD
	return -1


# A long two-vehicle orbit can put the camera behind the ridge. Clear
# the near plane and the intervening crest without moving either vehicle.
func garage_eye(at: Vector3, ray: Vector3, radius: float) -> Vector3:
	var rise := .68 + .22 * sin(menu_time * .22)
	for i in range(2, 9):
		var t := i * .125
		var point := at + ray * (radius * t)
		var surface := sand.height(point.x,point.z)
		rise = maxf(rise,(surface - at.y + .12) / t + .58)
	return at + ray * radius + Vector3.UP * rise


func orbit_menu():
	if cameras.is_empty():
		return
	var cam = cameras[0]
	if mode == Mode.SHOP:
		bay.orbit(cam, menu_time, riders[0],pit.lab or pit.log_open)
		return
	var zone := overview()
	var changed := zone != lookout
	if changed:
		lookout = zone
		for rig in rigs:
			rig.visible = zone < 0
		if zone < 0:
			fields[0].sync(riders[0].p)
	if zone >= 0:
		var xz := start_at(zone)
		var ground := Vector3(xz.x, sand.base(xz.x, xz.y), xz.y)
		if changed:
			fields[0].sync(ground)
		fields[0].wind_at(sand.airflow(menu_time))
		var ray := Vector3(.22 * sin(menu_time * .155), 0., 1.).normalized()
		var look := ground + ray * 96.
		cam.far = 5400.
		cam.fov = 51.
		cam.position = ground + Vector3.UP * 14. - ray * 9.
		look.y = lerpf(ground.y, sand.base(look.x, look.z), .53) - 4.
		cam.look_at(look, Vector3.UP)
		return
	fields[0].wind_at(sand.airflow(menu_time))
	var at: Vector3 = riders[0].p + Vector3.UP * .26
	var solo := riders.size() == 1
	var rail: bool = riders[0].caged() or (not solo and riders[1].caged())
	var orbit := .21 * sin(menu_time * .18) if mode != Mode.SHOP else .72 * sin(menu_time * .28)
	var ray := Basis(Vector3.UP, 1.31 + orbit).z
	var radius := (6.7 if rail else 4.98) if solo else (9.6 if rail else 7.53)
	if riders[0].kind == 5 or (not solo and riders[1].kind == 5):
		radius *= 1.29
	var eye := garage_eye(at,ray,radius)
	var target := at + Vector3.UP * .01
	cam.position = eye
	cam.fov = 32. if solo else 36.
	cam.look_at(target, Vector3.UP)
	cam.rotate_y(.194 if solo else .302)
	cam.far = 5400.


func launch(driver := 0):
	clear()
	atlas.generate(world_seed)
	if joining_rescue:
		joining_rescue = false
		return_layout = layout
		layout = maxi(layout, 1)
		training = true
		free_world = sand
		switch_world(Sand.new())
	if training:
		# Each attempt has its own fresh pit. Never cut into a free ride.
		if sand.clock > 0. or not sand.tiles.is_empty():
			sand.reseed(0)
		var start: Vector2 = [Vector2.ZERO, Parks.SITES[1], Parks.SITES[4]][rescue_length]
		rescue.Reset(driver, sand.soil, start, rescue_length)
	elif site == MARKED:
		markers = saved_marks.duplicate(true)
	mode = Mode.RIDE
	# Cold shaders can block the first draw for seconds. Let the new views
	# render before starting buffers that need refilling on the main thread.
	sound_start_frame = Engine.get_frames_drawn() + 2
	active = 1 if layout == 0 else 2
	if not training:
		var at := start_at(site)
		area_center = at
		var angle: float = markers[0][1] if markers else 0.
		if activity == Events.CUSTOM and not world_seed in event.worlds:
			activity = Events.BUILD
		if activity == Events.FOLLOW and active < 2:
			activity = Events.FREE
		event.prepare(activity, at, angle, sand, active)
		event.load_ghost(event_profile, sand)
	desert.begin_dusk()
	resize()
	for i in active:
		if training:
			create_player(i, rescue.Spawn(i), 0.)
			if i != driver:
				riders[i].bury_for_rescue()
		elif event.kind in [Events.SPRINT, Events.CLIMB, Events.CUSTOM, Events.BUILD, Events.DRAG]:
			var offset := (2.25 if i == 0 else -2.25) if active == 2 else 0.
			var angle := event.direction
			create_player(i, event.origin + Vector2(cos(angle), -sin(angle)) * offset, angle)
		elif markers:
			create_player(i, markers[i][0], markers[i][1])
		else:
			var across := (1 if not i else -1) * 1.86 if active == 2 else 0.
			create_player(i, start_at(site) + Vector2(across, 0.), 0.)
	desert.conditions(weather, 0., riders)
	if outposts:
		outposts.salvage(self)
	status_time = 0.
	hunt.begin(self)
	update_scene(1. / 60.)
	save_stats()


func recover(i: int, start := false):
	hunt.reset(i)
	if session.playing:
		session.command(self, "restart" if start else "reset")
		return
	tow.release()
	if event.timed() and event.ended:
		launch()
		return
	if training:
		launch(rescue.driver)
		return
	if start and session.playing:
		riders[i].spawn(session.origin + Vector2(2.2 if session.link.hosting else -2.2, 0))
	elif start and markers:
		riders[i].spawn(markers[i][0], markers[i][1])
	elif start and atlas.drop!=null:
		riders[i].spawn(atlas.drop + Vector2(4*i,0.))
	elif start:
		riders[i].spawn(
			start_at(site) + Vector2((1 if not i else -1) * 1.86 if active == 2 else 0., 0)
		)
	else:
		riders[i].recover()
	var p: Vector3 = riders[i].p
	event.recover(i, Vector2(p.x, p.z))
	replay.discontinuity()
	clear_fall(i)
	if not cameras.is_empty():
		cameras[i].initialized = false


func notify_user(msg: String):
	status = msg
	status_time = 1.8


func device_changed(id: int, connected: bool):
	if not connected and id == hud_owner:
		hud_owner = Keys.NONE
	if not connected and mode == Mode.WALK and id == menu_pad:
		mode = Mode.SHOP
		orbit_menu()
		return
	if not connected and mode == Mode.FRIEND and id == menu_pad:
		garage()
		return
	if connected or mode in [Mode.GARAGE, Mode.SHOP, Mode.WALK]:
		return
	if mode == Mode.JOIN or (mode == Mode.HELP and from_mode == Mode.GARAGE):
		if mode == Mode.JOIN and id == controls.slots[0]:
			joining_rescue = false
			garage()
		return
	if id in controls.slots:
		controls.reconnect = controls.slots.find(id)
		controls.slots[controls.reconnect] = Keys.NONE
		pause_ride()


func stop_rumble():
	for i in active:
		feedback[i].Reset()
		if not demo and controls.slots[i] >= 0:
			Input.stop_joy_vibration(controls.slots[i])


func pause_ride():
	if session is GroupRide and session.watching:
		session.watching = 0
		if cameras:
			cameras[0].initialized = false
	hud_owner = Keys.NONE
	if mode == Mode.REPLAY:
		replay.close(self)
	stop_rumble()
	hunt.freeze(true)
	if life:
		life.wings.stream_paused = true
	if session is GroupRide:
		session.freeze_motors(true)
	mode = Mode.PAUSE
	swap_choices = selection.duplicate()
	cursor = 0
	for engine in motors:
		engine.set_frozen(true)
	save_stats()
	save_tracks()


func resume():
	if controls.reconnect >= 0:
		return
	prefs.open = false
	atlas.open = false
	mode = Mode.RIDE
	prefs.apply_scale(self)
	hunt.freeze(false)
	if life:
		life.wings.stream_paused = false
	if session is GroupRide:
		session.freeze_motors(false)
	for engine in motors:
		engine.set_frozen(false)


func rows() -> Array:
	return preload("res://src/ui/ride_menu.gd").rows(self)


func value(label: String) -> String:
	if prefs.open:
		var idx := prefs.LABELS.find(label)
		return prefs.LEVELS[idx][prefs.values[idx]] if idx>=0 and idx<prefs.values.size() else ""
	if session is GroupRide and label == session.rally.action(session.room.you):
		return session.rally.status(session.room.you)
	if label=="Winch":
		return "Reeling" if tow.winding else "Off"
	if label == "Build slot" or label in pit.LABELS:
		return pit.value(self,label)
	if label in TRIM:
		var slot := TRIM.find(label)
		return FINISHES[slot][trims[mechanic][selection[mechanic]][slot]]
	if label in PARTS:
		var p := PARTS.find(label)
		return CHOICES[p][builds[mechanic][selection[mechanic]][p]]
	match label:
		"Sandworms":
			return "On" if worms else "Off"
		"Vibration":
			return VIBRATION_LABELS[vibration]
		"Map size":
			return "Compact" if compact else "Open"
		"Updates":
			return updates.badge()
		"Swap vehicle", "Swap P1", "Swap P2":
			return RIDES[swap_choices[1 if label == "Swap P2" else 0]]
		"Tow rescue":
			return ["Pit • 30 ft", "Dunes • 90 ft", "Camp • 180 ft"][rescue_length]
		"Activity":
			return Events.NAMES[activity]
		"Weather":
			return WEATHER[weather]
		"Ghost":
			return "On" if event.visible_ghost else "Off"
		"Dune seed":
			return "%06d" % world_seed
		"Rider":
			return "Player %d" % (mechanic + 1)
		"Vehicle":
			return RIDES[selection[mechanic]]
		"Screen", "Split":
			return LAYOUTS[layout]
		"Rider 1":
			return RIDES[selection[0]]
		"Rider 2":
			return RIDES[selection[1]]
		"Drop zone":
			if activity == Events.DRAG:
				return "Salt Flats"
			if activity == Events.CLIMB:
				return "Wall Run"
			if activity == Events.SPRINT:
				return "Launch Valley"
			if activity == Events.CUSTOM:
				return "Saved course"
			return place_name(site)
		"Air steering":
			return "Assisted" if air_assist else "Ballistic"
		"Graphics":
			return "High" if high else "Performance"
		"Shake":
			return "On" if shake else "Off"
		"Audio":
			return "On" if audio_on else "Off"
	return ""


func close_shop():
	if pit.lab or pit.log_open:
		pit.edit(self,"Back to workshop",0)
		return
	mode = Mode.GARAGE
	cursor = rows().find("Workshop")
	showcase()
	save_stats()


func customize(label: String, direction: int):
	if pit.edit(self,label,direction):
		return
	if label == "Done":
		close_shop()
		return
	if label == "Rider":
		mechanic = 1 - mechanic
	elif label == "Vehicle":
		selection[mechanic] = posmod(selection[mechanic] + direction, RIDES.size())
	elif label == "Restore stock":
		pit.reset(self)
		builds[mechanic][selection[mechanic]] = [0, 0, 0, 0, 0]
		trims[mechanic][selection[mechanic]] = [0, 0, 0, 0]
	elif label == "Walk around":
		mode = Mode.WALK
		if rigs:
			rigs[0].test_travel=0.
			rigs[0].sync()
		bay.walk_start()
		return
	elif label == "Badges":
		var cost := (trophies + 1) * 300
		if trophies == 3:
			notify_user("All three workshop trophies earned")
		elif event.credits >= cost:
			event.credits -= cost
			trophies += 1
			bay.award(trophies)
			save_stats()
			notify_user("New trophy on the workshop shelf")
		else:
			notify_user("Earn %d more credits from events" % (cost - event.credits))
		return
	elif label in TRIM:
		var slot := TRIM.find(label)
		var trim: Array = trims[mechanic][selection[mechanic]]
		trim[slot] = posmod(trim[slot] + direction, FINISHES[slot].size())
	else:
		var p := PARTS.find(label)
		var build: Array = builds[mechanic][selection[mechanic]]
		build[p] = posmod(build[p] + direction, CHOICES[p].size())
	showcase()


func press(id: int, cmd: String):
	if not cmd:
		return
	if cmd == "fullscreen":
		get_window().mode = (
			Window.MODE_FULLSCREEN
			if get_window().mode == Window.MODE_WINDOWED
			else Window.MODE_WINDOWED
		)
		return
	if mode == Mode.GARAGE and (updates.opened or updates.locked()):
		match updates.press("back" if id<0 and cmd=="pause" else cmd):
			"quit":
				shutdown()
			"restart":
				if save_stats() and save_tracks():
					shutdown(updates.RESTART)
				else:
					updates.error = "Couldn’t save your ride. Free some space and try again."
		return
	if mode == Mode.FRIEND:
		if id == menu_pad or id < 0 or cmd in ["back", "pause"]:
			var action := lobby.press(cmd)
			if action in ["join","host","public","browse","camp"] and lobby.online() and updates.online_check_due():
				garage()
				updates.check(true)
				return
			if action in ["join", "host", "public", "browse", "camp"] and lobby.state != "browse":
				session.link.stop()
				session = GroupRide.new() if lobby.group() else FriendRide.new()
				if session is GroupRide:
					session.room.endpoint = room_endpoint
			session.press(self, action)
			if action == "cancel":
				session = FriendRide.new()
		return
	if mode == Mode.REPLAY:
		replay.press(self, cmd)
		return
	if mode == Mode.WALK:
		if cmd in ["pause", "back", "ok"]:
			mode = Mode.SHOP
			orbit_menu()
		return
	if mode == Mode.RIDE:
		var idx := controls.slots.find(id)
		if cmd == "pause":
			pause_ride()
		elif session is GroupRide and session.watching:
			return
		elif cmd == "hud":
			hud = not hud
		elif idx >= 0 and idx < active:
			if session is GroupRide and session.playing and cmd in ["gate","undo"]:
				if session.rally.marking and session.rally.kind==session.rally.COURSE and cmd=="gate":
					session.rally.extra.mark(self,session.rally)
				elif session.rally.marking and cmd=="undo" and session.rally.extra.flags:
					session.rally.run.UndoGate()
					notify_user("Last gate removed")
				elif session.rally.marking and cmd == "gate":
					session.rally.place(self)
				elif session.rally.marking:
					session.rally.clear()
					notify_user("Start removed")
				return
			if session.playing and cmd in ["tow", "shift_up", "shift_down"]:
				session.command(self, cmd)
				return
			if cmd in ["shift_up", "shift_down"] and event.countdown <= 0.:
				riders[idx].shift(1 if cmd == "shift_up" else -1)
			if event.kind == Events.BUILD and idx == 0:
				if cmd == "gate" and riders[0].disabled <= 0.:
					var p: Vector3 = riders[0].p
					notify_user(event.place(Vector2(p.x, p.z), sand))
				elif cmd == "undo" or cmd == "back":
					notify_user(event.undo())
			if cmd == "tow" and not event.timed():
				var msg := tow.toggle([riders[0],atlas.stranded] if atlas.stranded else riders, idx)
				if not training or not tow.attached:
					notify_user(msg)
				else:
					status_time = 0.
			if cmd == "reset" and event.countdown <= 0.:
				recover(idx)
			if cmd == "cam" and not cameras.is_empty():
				cameras[idx].mode = (cameras[idx].mode + 1) % 3
		return
	if mode == Mode.JOIN:
		if cmd in ["back", "pause"]:
			joining_rescue = false
			mode = Mode.GARAGE
		elif cmd == "ok" and id != controls.slots[0]:
			controls.slots[1] = id
			launch()
		return
	if mode == Mode.HELP:
		if cmd in ["pause", "back"]:
			mode = from_mode
		else:
			controls.binds.navigate(cmd)
		return
	if mode == Mode.PAUSE and controls.reconnect >= 0:
		if cmd == "ok" and not id in controls.slots:
			controls.slots[controls.reconnect] = id
			controls.reconnect = controls.slots.find(Keys.NONE) if active == 2 else -1
			resume()
		elif cmd == "back":
			garage()
		return
	if mode==Mode.PAUSE and atlas.open:
		atlas.press(self,cmd)
		return
	if mode == Mode.PAUSE and session is GroupRide and session.picking:
		session.pick(self, cmd)
		return
	cursor = clampi(cursor,0,rows().size()-1)
	if mode == Mode.GARAGE and not prefs.open and home.press(self,cmd):
		return
	if cmd in ["prev_tab","next_tab"]:
		prefs.tab(self,cmd)
		return
	if prefs.open:
		prefs.press(self,cmd)
		return
	var list := rows()
	if cmd == "up" or cmd == "down":
		var previous_label: String = list[cursor]
		cursor = posmod(cursor + (1 if cmd == "down" else -1), list.size())
		if mode == Mode.GARAGE and "Tow rescue" in [previous_label, list[cursor]]:
			showcase()
		return
	if cmd == "pause" or cmd == "back":
		if mode == Mode.SHOP:
			close_shop()
		elif mode == Mode.PAUSE:
			resume()
		else:
			var preview_pair: bool = list[cursor] == "Tow rescue"
			cursor = 0
			if preview_pair:
				showcase()
		return
	var d := -1 if cmd == "left" else 1
	var label: String = list[cursor]
	if mode == Mode.GARAGE and home.picking() and label in Events.NAMES:
		label = "Ride"
	if not cmd in ["left", "right", "ok"]:
		return
	if value(label) == "" and cmd != "ok":
		return
	if mode == Mode.PAUSE and session is GroupRide and label == session.rally.action(session.room.you):
		session.rally.press(self, cmd)
		return
	if mode == Mode.SHOP:
		menu_pad = id
		customize(label, d)
		return
	match label:
		"Delivery route", "Red Basin MX", "Parks & games", "Online events":
			# Always enter through the garage update check. The district has
			# its own workshop and never replaces a free-ride terrain save.
			if mode != Mode.GARAGE or demo or cmd != "ok" or get_tree().current_scene != self:
				return
			if not save_stats():
				notify_user("Could not save the garage")
				return
			var tree := get_tree()
			tree.set_meta("copper_input",id)
			tree.set_meta("copper_start",label)
			if tree.change_scene_to_file("res://src/dune_light.tscn") != OK:
				tree.remove_meta("copper_input")
				tree.remove_meta("copper_start")
				notify_user("Could not open the ride")
		"Desert map":
			atlas.show(self)
		"Recovery call", "Cancel call":
			atlas.dispatch(self)
		"Winch":
			tow.winding = not tow.winding
			resume()
		"Preferences":
			prefs.open = true
			prefs.previous = cursor
			cursor = 0
		"Save camp":
			notify_user("Camp saved   /   Reopen in Online free ride" if session.camp.save(self) else "Could not save camp")
		"Service vehicle":
			if riders.any(func(m): return m.wear and (m.v.length() > 1.3 or m.disabled > 0.)):
				notify_user("Stop below 3 mph to service")
			else:
				for m in riders:
					m.service()
				notify_user("Service complete")
		"Swap vehicle", "Swap P1", "Swap P2":
			var slot := 1 if label == "Swap P2" else 0
			if cmd == "ok":
				swap_vehicle(slot)
			else:
				swap_choices[slot] = posmod(swap_choices[slot] + d, RIDES.size())
		"Updates":
			if cmd == "ok":
				updates.show()
		"Ride with friend":
			lobby = Lobby.new()
			lobby.has_camp = not GroupRide.Camp.read_world(self).is_empty()
			lobby.addresses = [Lobby.INTERNET, Lobby.DIRECT] + FriendRide.Link.addresses()
			menu_pad = id
			mode = Mode.FRIEND
		"Replay / Photo":
			mode = Mode.REPLAY
			replay.open(self, id)
		"Activity":
			activity = posmod(activity + d, Events.NAMES.size())
			while ((activity == Events.CUSTOM and not world_seed in event.worlds)
					or (activity == Events.FOLLOW and not layout)):
				activity = posmod(activity + d, Events.NAMES.size())
		"Weather":
			weather = posmod(weather + d, WEATHER.size())
			desert.begin_dusk()
			desert.conditions(weather, 0., riders)
			for rig in rigs:
				rig.headlights(desert.lamp_needed)
		"Ghost":
			event.visible_ghost = not event.visible_ghost
			if event.ghost:
				event.ghost.visible = false
			notify_user("Change applies on retry")
		"Save and race":
			if not event.save_course():
				notify_user("Place at least two gates before saving")
				return
			activity = Events.CUSTOM
			launch()
		"Retry event", "Reset course":
			launch()
		"Workshop":
			pit.lab = false
			pit.log_open = false
			mode = Mode.SHOP
			mechanic = 0
			cursor = 0 if layout else 1
			showcase()
		"Dune seed":
			save_tracks()
			world_seed = posmod(world_seed + d, 1000000) if cmd != "ok" else randi_range(1, 999999)
			sand.reseed(world_seed)
			if activity == Events.CUSTOM:
				activity = Events.FREE
			restore_tracks()
			wild = Drops.scout(sand)
			site = Drops.WILD
			showcase()
			save_stats()
		"Ride", "Tow rescue":
			if label == "Tow rescue" and cmd != "ok":
				rescue_length = posmod(rescue_length + d, 3)
				rescue_best = rescue_times[rescue_length]
				showcase()
				return
			joining_rescue = label == "Tow rescue"
			controls.slots[0] = id
			if layout or joining_rescue:
				mode = Mode.JOIN
			else:
				launch()
		"Screen":
			layout = 3 - layout if home.page in ["Split screen","Ride setup"] and layout else posmod(layout + d, 3)
			if not layout and activity == Events.FOLLOW:
				activity = Events.FREE
			if site == MARKED and not marked_available():
				site = 0
			showcase()
		"Rider 1", "Rider 2":
			var n := int(label.right(1)) - 1
			selection[n] = posmod(selection[n] + d, RIDES.size())
			showcase()
		"Drop zone":
			if activity in [Events.DRAG, Events.CLIMB, Events.SPRINT, Events.CUSTOM]:
				notify_user("Fixed course   •   Choose Free ride to change the drop zone")
				return
			var choices := range(PARK_START + Parks.SITES.size())
			if not marked_available():
				choices.erase(MARKED)
			else:
				choices.erase(MARKED)
				choices.append(MARKED)
			site = choices[posmod(choices.find(site) + d, choices.size())]
		"Controls":
			controls.binds.begin(id)
			from_mode = mode
			mode = Mode.HELP
		"Sandworms":
			toggle_hunt()
		"Vibration":
			stop_rumble()
			vibration = posmod(vibration+d, VIBRATION_LABELS.size())
			save_stats()
		"Map size":
			compact = not compact
			if compact:
				area_center = Vector2(riders[0].p.x, riders[0].p.z)
		"Teleport to rider":
			if session is GroupRide:
				session.picking = true
				session.target = session.peers.keys().front() if session.peers else 0

		"Resume":
			resume()
		"Mark start":
			for m in riders:
				if (
					not m.grounded
					or m.disabled > 0
					or (not m.parked and m.wheels.any(func(w): return not w.contact))
				):
					notify_user(
						(
							"Land both wheels before marking the start"
							if active == 1
							else "Both riders must be on the ground"
						)
					)
					return
			markers.clear()
			for m in riders:
				# spawn() takes the ground contact below the center of mass.
				# Saving the center itself shifts the start downhill on each retry.
				var foot: Vector3 = m.p - m.basis.y * m.com
				markers.append([Vector2(foot.x, foot.z), atan2(m.basis.z.x, m.basis.z.z)])
			saved_marks = markers.duplicate(true)
			save_tracks()
			notify_user("Start marked  •  Find it under Drop zone")
			resume()
		"Retry rescue", "Swap roles":
			launch(1 - rescue.driver if label == "Swap roles" else rescue.driver)
		"Restart line":
			for i in active:
				recover(i, true)
			resume()
		"Garage", "Leave ride":
			garage()
		"Split":
			layout = 3 - layout
			resize()
		"Air steering":
			air_assist = not air_assist
			for m in riders:
				m.air_assist = air_assist
		"Graphics":
			high = not high
			desert.quality(high)
			resize()
		"Audio":
			audio_on = not audio_on
		"Shake":
			shake = not shake
			for c in cameras:
				c.shake = shake
		"Quit":
			shutdown()


func shutdown(code := 0):
	if closing:
		return
	closing = true
	set_process(false)
	set_physics_process(false)
	set_process_input(false)
	# Give the mixer time to release its paused audio streams before the tree exits.
	if life:
		life.wings.stream_paused = false
		life.wings.stop()
	for engine in motors:
		engine.stop()
	if motors:
		await get_tree().create_timer(.23).timeout
	get_tree().quit(code)


func _input(event: InputEvent):
	if demo:
		return
	dispatch_input(event)


func event_can_hunt() -> bool:
	return not training and event.kind == Events.FREE and (not session.playing or session is GroupRide)


func toggle_hunt():
	worms = not worms
	if mode in [Mode.RIDE, Mode.PAUSE]:
		hunt.begin(self)
		if session is GroupRide and not worms:
			session.stop_worm()
		if mode == Mode.RIDE:
			notify_user("Sandworms    /    " + ("On" if worms else "Off"))
	save_stats()


func hold_hud(dt: float):
	if hud_owner == Keys.NONE:
		return
	hud_seconds += dt
	if hud_seconds >= .85:
		hud_owner = Keys.NONE
		toggle_hunt()


func dispatch_input(event: InputEvent):
	if mode == Mode.HELP and controls.binds.capturing:
		controls.binds.capture(event)
		return
	if mode == Mode.FRIEND and event is InputEventKey and event.pressed and not event.echo:
		if event.unicode >= 48 and event.unicode <= 57:
			lobby.digit(event.unicode - 48)
			return
		if event.keycode >= KEY_KP_0 and event.keycode <= KEY_KP_9:
			lobby.digit(event.keycode - KEY_KP_0)
			return
	if mode == Mode.RIDE and hud_owner != Keys.NONE and controls.released_hud(event,hud_owner):
		hud_owner = Keys.NONE
		hud = not hud
		return
	var e := controls.ride_event(event, active == 1) if mode == Mode.RIDE else controls.event(event)
	if mode == Mode.RIDE and e[1] == "hud" and event_can_hunt():
		if hud_owner == Keys.NONE and (active == 1 or e[0] in controls.slots):
			hud_owner = e[0]
			hud_seconds = 0.
		return
	press(e[0], e[1])


func _notification(what):
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST] and not demo:
		shutdown()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode in [Mode.RIDE, Mode.REPLAY] and not demo:
		pause_ride()


func _physics_process(dt: float):
	if demo:
		return
	if mode != Mode.RIDE or (session is GroupRide and session.watching):
		if session.playing:
			advance(dt, [session.parked_input(riders[0])])
		return
	hold_hud(dt)
	var inputs := []
	for i in active:
		inputs.append(prefs.control(controls.poll(i, riders[i].manual, event.kind == Events.BUILD),riders[i]))
	var stamp := Time.get_ticks_usec()
	advance(dt, inputs)
	prefs.physics_us = lerpf(prefs.physics_us,Time.get_ticks_usec()-stamp,.04)


func advance(dt: float, inputs: Array):
	if event.countdown > 0.:
		event.countdown = maxf(0., event.countdown - dt)
		return
	var group := session is GroupRide and session.playing
	if group:
		session.step_peers(self, dt)
	var pair := session.pair(self) if session.playing and not group else riders
	var free := not training and event.kind == Events.FREE
	if free:
		landscape.follow(sand,wild,pair)
	if session.playing and not session.link.hosting:
		session.controls = inputs[0]
		if inputs[0].size() >= 8:
			look_inputs[0] = [inputs[0][6], inputs[0][7]]
		session.prediction.landscape = landscape.obstacles if free else null
		session.prediction.step(pair, inputs[0], air_assist, session.last_pose > 0)
		_rumble(0, riders[0], session.last_impact, dt)
		session.last_impact = riders[0].impact
		_falls(pair, dt)
		return
	if tow.attached:
		tow.step([riders[0],atlas.stranded] if atlas.stranded else (session.pair(self) if group else pair), dt)
		if not tow.attached and tow.reason:
			if session.playing and not group:
				session.announce(self, tow.reason)
			else:
				notify_user(tow.reason)
	for i in pair.size():
		var a: Array = inputs[i] if i < active else session.partner_input()
		var m: Machine = pair[i]
		if i < active and a.size() >= 8:
			look_inputs[i][0] = a[6]
			look_inputs[i][1] = a[7]
		m.clutch_pressed = a.size() >= 9 and a[8] and m.manual
		var previous_impact := m.impact
		if group and session.rally.held():
			continue
		m.step(dt, a[0], a[1], a[2], a[3], a[4], a[5])
		if free:
			landscape.contact(m)
		if free and (compact or group) and (group or not session.playing):
			boundary(m)
		if i >= active:
			continue
		_rumble(i, m, previous_impact, dt)
		if not training:
			mileage += m.v.length() * dt
			best_run = maxf(best_run, m.max_speed)
			best = maxf(best, m.best_air)
	if not training:
		pit.track(self,dt)
		if free:
			atlas.step(self,dt)
	if pair.size() == 2:
		pair[0].collide(pair[1])
	hunt.step(self,dt)
	if event.tick(dt, riders, sand, event_profile):
		save_stats()
	if training and rescue.Tick(dt, riders[0].physics, riders[1].physics, tow.attached, tow.tension):
		event.credits += 100 * (rescue_length + 1)
		rescue_count += 1
		if rescue_best == 0. or rescue.elapsed < rescue_best:
			rescue_best = rescue.elapsed
			rescue_times[rescue_length] = rescue_best
		save_stats()
	_falls(pair, dt)
	if group:
		session.finish(self)
	elif session.playing:
		sand.finish(pair)
	else:
		sand.settle(dt)
		sand.wind_near(riders)


func _rumble(i: int, m: Machine, previous_impact: float, dt: float):
	var slot: int = controls.slots[i]
	if mode == Mode.RIDE and not demo and slot >= 0:
		var pulse: Vector3 = feedback[i].Pulse(m.physics, previous_impact, dt, vibration)
		if pulse.z > 0.:
			Input.start_joy_vibration(slot,pulse.x,pulse.y,pulse.z)


func _falls(pair: Array, dt: float):
	for i in pair.size():
		var m: Machine = pair[i]
		if m.disabled <= 0.:
			clear_fall(i)
		elif not m.caged():
			if falls[i] == null:
				rigs[i].sync()
				falls[i] = Tumble.new()
				falls[i].Launch(rigs[i].stance, m.physics, m.sand.soil)
			falls[i].Advance(dt)
			if i < plumes.size() and falls[i].DustVelocity.length_squared() > 1.:
				plumes[i].RiderContact(falls[i].DustAt, falls[i].DustVelocity, dt)


func clear_fall(i: int):
	if falls[i] != null:
		rigs[i].stance.Reattach()
		rigs[i].sync()
		falls[i] = null
		if not cameras.is_empty():
			cameras[i].initialized = false


func update_scene(dt: float):
	if views.is_empty():
		return
	# Launch draws the first local frame before FriendRide adds the partner.
	var guest := session.playing and not session.link.hosting and session.remote != null
	if guest:
		session.prediction.present(session.pair(self))
	desert.shimmer = shake
	desert.conditions(weather, dt, riders)
	if weather == SkyWorld.CYCLE:
		for rig in rigs:
			rig.headlights(desert.lamp_needed)
	event.sync(riders[0].p)
	if training:
		rescue.Sync(sand.clock)
	if tow.attached:
		tow.sync([riders[0],atlas.stranded] if atlas.stranded else (session.pair(self) if session.playing else riders))
	if atlas.harness:
		atlas.harness.sync()
	var watching: bool = session is GroupRide and session.watching!=0 and session.peers.has(session.watching)
	slough.sync(sand, riders, dt)
	hunt.render(self)
	if life and not training and event.kind == Events.FREE:
		life.sync(self)
	for i in active:
		var m: Machine = riders[i]
		rigs[i].sync(dt)
		rigs[i].dust(m.dust_load)
		if falls[i] != null:
			falls[i].Pose(rigs[i].stance)
		plumes[i].Detail(prefs.light_spray or watching)
		plumes[i].Sync(m.physics, m.sand.soil, m.sand.revision, dt, true)
		if motors[i].players.is_empty() and Engine.get_frames_drawn() >= sound_start_frame:
			motors[i].setup(m.kind, i if active == 2 else -1)
		motors[i].mix_engine(m, dt, audio_on)
		if watching:
			var remote = session.focus(self)
			fields[i].sync(remote.p)
			cameras[i].Follow(remote.physics, remote.sand.soil, dt, Vector2.ZERO, false, null, null)
			continue
		fields[i].sync(falls[i].Center() if falls[i] != null else m.p)
		var partner = atlas.stranded if atlas.stranded and tow.attached else ((session.remote if session.playing else riders[1 - i]) if training or tow.attached else null)
		cameras[i].Follow(m.physics, m.sand.soil, dt, look_inputs[i][0], look_inputs[i][1], falls[i], partner.physics if partner else null)
	rear_view.sync(self, dt, watching)
	if session.playing and (session.remote or session is GroupRide):
		session.render(self, dt)
	# Update only after both front ends and wheel carriers have moved.
	var scenery=landscape if life and not training and event.kind == Events.FREE else null
	for i in active:
		var field=fields[i]
		field.contact(rigs)
		field.outcrops.update(scenery, field.position, field.material, field.gravel)
	sand.dirty.clear()
	if guest:
		session.prediction.restore(session.pair(self))
	if not session.playing:
		replay.record(self)


func _process(dt: float):
	if not is_node_ready():
		return
	if outposts:
		outposts.sync(sand)
	if mode == Mode.GARAGE:
		updates.poll(dt, mode == Mode.GARAGE)
	if mode == Mode.FRIEND or session.playing:
		session.tick(self, dt)
	if mode == Mode.WALK and cameras:
		bay.walk(cameras[0], menu_pad, minf(dt, .06), riders[0])
	elif mode == Mode.REPLAY:
		replay.update(self, minf(dt, .06))
	elif mode == Mode.RIDE:
		prefs.present(self)
		update_scene(minf(dt, .08))
	elif (
		mode in [Mode.GARAGE, Mode.SHOP, Mode.JOIN]
		or (mode == Mode.HELP and from_mode == Mode.GARAGE)
	):
		prefs.present(self)
		menu_time += dt
		if mode==Mode.SHOP:
			pit.preview(self,dt)
		orbit_menu()
	status_time = maxf(0, status_time - dt)
	ui.queue_redraw()

# Bound the playable district around the selected drop. Leave the underlying
# world coordinates alone so older trails, saved lines and events still fit.
func inside_area(p: Vector2) -> bool:
	var d := (p - area_center).abs()
	return maxf(d.x, d.y) < HALF_WIDTH - 4.


func boundary(m: Machine):
	var relative := m.p - Vector3(area_center.x, 0., area_center.y)
	if maxf(absf(relative.x), absf(relative.z)) < HALF_WIDTH - 120.:
		return
	if status_time < .3:
		notify_user("Edge of riding area    /    Turn back")
	for axis in [0, 2]:
		var direction := signf(relative[axis])
		var gap := HALF_WIDTH - absf(relative[axis])
		if gap < 0.:
			m.p[axis] += direction * gap
			m.v[axis] = direction * minf(-1., m.v[axis] * direction)
		elif gap < 85. and m.v[axis] * direction > 0.:
			m.v[axis] = direction * minf(m.v[axis] * direction, sqrt(34. * gap))
