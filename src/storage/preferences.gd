extends RefCounted
# Device-local choices. Neither the room creator nor a downloaded world
# changes the player's input curve, audio mix or rendering budget.
const LABELS := ["Steering", "Throttle", "Air response", "Countersteer", "Frame target", "Telemetry", "HUD", "Master volume", "Ride name", "Mirrors", "Shadows", "Terrain", "Vegetation", "Particles", "Anti-aliasing", "Back"]
const NAMES := ["Scout","Sierra","Raven","Strider","Flint","Arrow","Atlas","Comet","Echo","Tango","Nova","Duster","Mesa","Bandit","Luna","Delta"]
const LEVELS := [
	["Precise","Linear","Quick","Sharp"], ["Progressive","Linear","Quick","Instant"],
	["Smooth","Standard","Fast"], ["Manual","Light","Strong"],
	["Native","60 FPS","45 FPS","30 FPS","Performance"], ["Off","On"], ["Full","Minimal","Contrast"],
	["Mute","10%","20%","30%","40%","50%","60%","70%","80%","90%","100%"], NAMES,
	["Off","On"],
	["Auto","Short","Full","Off"], ["Auto","Light","Full"],
	["Auto","Near","Full"], ["Auto","Light","Full"], ["Auto","FXAA","MSAA 2x","Off"]
]
const TIPS := [
	"Adjust the steering curve. Full stick still reaches full lock.",
	"Shape trigger response. Instant delivers full power sooner.",
	"Scale pitch, roll and yaw authority during a jump.",
	"Help catch a slide as you release the steering stick.",
	"Native locks resolution. Performance cuts 3D load and keeps text sharp.",
	"Show FPS, frame time, render scale and the incoming sand queue.",
	"Select the full dash, a small speed readout or high contrast.",
	"The volume of all game sounds on this device.",
	"Share a callsign with your room. Your number identifies your seat.",
	"Cockpit mirror in a rail, truck or UTV. Single screen only.",
	"Short keeps nearby shadows. Off keeps the baked dune shading.",
	"Light draws fewer triangles. Tire contact stays at full detail.",
	"Near limits distant grass and scrub while keeping landmarks.",
	"Light reduces visible grit. Displaced sand stays in the simulation.",
	"FXAA smooths edges. MSAA 2x keeps fine silhouettes sharp."
]
var values := [1,1,1,0,1,0,0,10,0,0,0,0,0,0,0]
var open := false
var previous := 0
const BALANCED := .85
const SPLIT_FLOOR := .80
const FULL := .94
const PERFORMANCE := 4
var fallback := false
var district_view := false
var stalled := 0
var last_frame_us := 0
var scale := 1.
var period := 0.
var frames := 0
var smooth := 16.66
var slow := 0
var fast := 0
var recovery_delay := 0.
var physics_us := 0.
const SHADOWS := 10
const TERRAIN := 11
const VEGETATION := 12
const PARTICLES := 13
const AA := 14
var device := ""
var baseline_ms := 0.
var measuring := false
var warmup := 0
var samples := PackedFloat32Array()
var tail := PackedFloat32Array()
var slow_ms := 0.
var spikes := 0
var history_time := 0.
var light_spray := false
var calibrated_light := false


# The live garage doubles as a short hardware probe. Ignore initial pipeline
# compilation and any time spent unfocused. Keep explicit settings intact.
func prepare(g):
	if g.demo or DisplayServer.get_name()=="headless":
		return
	device = "%s / %s / %s" % [RenderingServer.get_video_adapter_name(),
		RenderingServer.get_current_rendering_driver_name(),g.get_window().size]
	if g.config.get_value("render_test","device","")==device:
		baseline_ms = float(g.config.get_value("render_test","ms",0.))
	measuring = baseline_ms<=0. and values[4] in [1,2,3]
	calibrated_light = baseline_ms>37.
	if values[4] in [1,2,3]:
		scale = BALANCED if measuring or baseline_ms>18. else 1.
		fallback = calibrated_light


func observe(g, dt: float):
	var ms := dt*1000.
	tail.append(ms)
	history_time += dt
	if history_time>=3. or tail.size()>=360:
		tail.sort()
		slow_ms = tail[mini(tail.size()-1,floori(.99*tail.size()))]
		spikes = 0
		for duration in tail:
			if duration>maxf(33.34,tail[tail.size()/2]*1.75):
				spikes += 1
		tail.clear()
		history_time = 0.
	if not measuring or g.mode!=g.Mode.GARAGE or g.updates.opened:
		return
	# Six consecutive slow presents trigger fallback in tick(). Measure
	# before that switch, never save a cheaper frame as the original cost.
	warmup += 1
	if warmup>10 and not fallback:
		samples.append(ms)
	if dt>.060 and stalled>=5 and not fallback:
		baseline_ms = ms
	elif samples.size()>=48 and not fallback:
		samples.sort()
		baseline_ms = samples[samples.size()/2]
	else:
		return
	measuring = false
	calibrated_light = baseline_ms>37.
	if calibrated_light:
		fallback = true
		apply_scale(g)
	elif baseline_ms<=17.1:
		scale = 1.
	g.config.set_value("render_test","device",device)
	g.config.set_value("render_test","ms",baseline_ms)
	g.save_stats()
	print("Garage benchmark ",device,"  ",snappedf(baseline_ms,.1)," ms")



func read(cfg: ConfigFile):
	for i in values.size():
		var v = cfg.get_value("preferences",LABELS[i],values[i])
		if v is int:
			values[i] = clampi(v,0,LEVELS[i].size()-1)
	mix()


func store(cfg: ConfigFile):
	for i in values.size():
		cfg.set_value("preferences",LABELS[i],values[i])


func mix():
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(.00001,values[7]*.1)))
	AudioServer.set_bus_mute(0,values[7]==0)


func press(g, cmd: String):
	if cmd in ["up","down"]:
		g.cursor = posmod(g.cursor + (1 if cmd=="down" else -1),LABELS.size())
	elif cmd in ["back","pause"] or (cmd=="ok" and g.cursor==values.size()):
		open = false
		g.cursor = previous
		g.save_stats()
	elif cmd in ["ok","left","right"] and g.cursor<values.size():
		var k: int = g.cursor
		values[k] = posmod(values[k]+(-1 if cmd=="left" else 1),LEVELS[k].size())
		if k>=SHADOWS or k==4:
			measuring = false
		if k>=SHADOWS:
			apply_scale(g)
		if k==4:
			scale = 1.
			fallback = false
			stalled = 0
			frames = 0
			period = 0.
			fast = 0
			slow = 0
			recovery_delay = 0.
			apply_scale(g)
		if k==7:
			mix()


const Driver = preload("res://src/input/DriverInput.cs")


func control(input: Array, m) -> Array:
	if values[0] == 1 and values[1] == 1 and values[2] == 1 and values[3] == 0:
		return input
	return Driver.Shape(input, m.physics, values[0], values[1], values[2], values[3])


func apply_scale(g):
	var light: bool = fallback or (values[4]==PERFORMANCE and (not district_view or scale<1.))
	if light:
		# Keep the 2D canvas native. Limit the 3D cost on large TVs as well.
		scale = clampf(810. / maxf(1.,g.get_window().size.y),.5,.70)
	else:
		scale = maxf(scale,SPLIT_FLOOR if g.active==2 else BALANCED)
	# Limit the orbit scene independently. Panel pixels and vehicle meshes
	# stay unchanged. The ride restores its own budget when launched.
	var orbit: bool = g.mode in [g.Mode.GARAGE,g.Mode.SHOP,g.Mode.JOIN] and not district_view
	var draw_scale := minf(scale,BALANCED) if orbit and values[4] in [1,2,3] else scale
	var aa: int = values[AA]
	var multi: bool = aa==2 or (aa==0 and g.high and draw_scale>=1.)
	var fast_aa: bool = aa==1 or (aa==0 and not multi)
	for view in g.views:
		view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if draw_scale < 1. else Viewport.SCALING_3D_MODE_BILINEAR
		view.fsr_sharpness = 1.35
		view.scaling_3d_scale = draw_scale
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if fast_aa else Viewport.SCREEN_SPACE_AA_DISABLED
		view.msaa_3d = Viewport.MSAA_2X if multi else Viewport.MSAA_DISABLED
		view.mesh_lod_threshold = (1. if g.high else 1.65) / (view.scaling_3d_scale*view.scaling_3d_scale)
	var full_detail: bool = g.high and draw_scale >= FULL
	var lean: bool = values[TERRAIN]==1 or (values[TERRAIN]==0 and not full_detail)
	light_spray = values[PARTICLES]==1 or (values[PARTICLES]==0 and not full_detail)
	for field in g.fields:
		field.detail(lean)
		field.material.set_shader_parameter("balanced", lean)
		field.material.set_shader_parameter("economy",values[TERRAIN]==1 or (light and values[TERRAIN]==0))
		field.material.set_shader_parameter("pixel_filter",1. if draw_scale>=1. else 1.18)
		field.plants.reduced = values[VEGETATION]==1 or (values[VEGETATION]==0 and (light or not g.high))
	g.desert.budget = draw_scale
	g.desert.quality(g.high,full_detail,light,district_view and scale<1.)
	var sun=g.desert.key
	sun.shadow_enabled = values[SHADOWS]!=3
	var short: bool = values[SHADOWS]==1 or (values[SHADOWS]==0 and not full_detail)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW if short else RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	if short:
		sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1=.195
		sun.directional_shadow_max_distance=42.
	elif values[SHADOWS]==2:
		sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1=.066
		sun.directional_shadow_max_distance=94.


# Physics catch-up can cap delta on a very slow GPU. Measure actual time
# between presented frames, ignoring a focus change or a long load.
func present(g):
	var now := Time.get_ticks_usec()
	var dt := (now - last_frame_us) * .000001
	last_frame_us = now
	if dt>1. or not g.get_window().has_focus():
		stalled = 0
		return
	if dt>0.:
		observe(g,dt)
	tick(g,dt)


func tick(g, dt: float):
	if dt<=0. or g.views.is_empty():
		return
	var adaptive: bool = values[4]>0 and values[4]<PERFORMANCE and (district_view or not g.demo)
	if adaptive and not fallback:
		# One expensive shader compilation should never force this tier.
		stalled = stalled+1 if dt>.060 else 0
		if stalled>=6:
			fallback = true
			fast = 0
			slow = 0
			stalled = 0
			apply_scale(g)
			print("Slipcrest performance fallback ",g.get_window().size," scale ",scale," GPU ",RenderingServer.get_video_adapter_name())
	frames += 1
	period += dt
	if period < .8:
		return
	smooth = 1000.*period/frames
	var elapsed := period
	period = 0.
	frames = 0
	if not adaptive:
		return
	if fallback:
		# Recover only with sustained headroom. Return through Balanced
		# so the next frame does not have to rebuild all effects at once.
		fast = fast+1 if smooth<20. else 0
		if fast>=10 and (not calibrated_light or smooth < 14.):
			fallback = false
			fast = 0
			scale = BALANCED
			recovery_delay = 30.
			apply_scale(g)
		return
	if district_view or (measuring and g.mode==g.Mode.GARAGE):
		return
	recovery_delay = maxf(0., recovery_delay - elapsed)
	var target := 1000./float([60,60,45,30][values[4]])
	slow = slow+1 if smooth>target*1.10 else 0
	fast = fast+1 if smooth<=target*1.025 else 0
	var next := scale
	if slow>=3 and smooth>maxf(35.,target*1.60) and scale<=BALANCED and baseline_ms>0.:
		fallback = true
		fast = 0
		slow = 0
		apply_scale(g)
		return
	if slow >= 2:
		next = maxf(SPLIT_FLOOR if g.active==2 else BALANCED,scale-.08)
		# Crossing a tier reconfigures render targets. Avoid switching back
		# every few seconds when the cheaper tier just meets the target.
		if (scale >= FULL and next < FULL) or scale >= 1.:
			recovery_delay = 30.
	elif fast >= 7:
		next = minf(1.,scale+.04)
		if recovery_delay > 0. and smooth > target * .80:
			if (scale < FULL and next >= FULL) or next >= 1.:
				return
	else:
		return
	fast = 0
	slow = 0
	if not is_equal_approx(scale,next):
		scale = next
		apply_scale(g)


func tabs(g, rows: Array) -> Array:
	if open:
		return [["HANDLING","DISPLAY","PROFILE","DETAIL"],[0,4,8,10]]
	if g.mode==g.Mode.SHOP:
		if g.pit.lab or g.pit.log_open:
			return [["WORKSHOP"],[0]]
		return [["PARTS","STYLE","GARAGE"],[0,rows.find("Gearbox"),rows.find("Build slot")]]
	if g.mode==g.Mode.PAUSE:
		return [["RIDE","SETTINGS"],[0,rows.find("Air steering")]]
	return [["GARAGE"],[0]]


func tab(g, cmd: String):
	var list: Array = g.rows()
	var stops: Array = tabs(g,list)[1]
	var page := stops.bsearch(g.cursor,false)-1
	g.cursor = stops[posmod(page + (1 if cmd=="next_tab" else -1), stops.size())]


func draw_tabs(ui, list: Array, y: float) -> Vector2i:
	var g = ui.game
	var data := tabs(g,list)
	var stops: Array = data[1]
	var page := stops.bsearch(g.cursor,false)-1
	var w := 519./stops.size()
	for i in stops.size():
		var x := 83.+i*w
		var active := page==i
		ui.box(x,y,w-3.,40.,Color("152330e8") if active else Color("101822ca"))
		ui.box(x,y+38.,w-3.,3.,ui.CYAN if active else Color("384853"))
		ui.txt(Vector2(x+w*.5,y+27.),data[0][i],21,ui.CYAN if active else ui.DIM,ui.DISPLAY,1)
	if stops.size()>1:
		ui.txt(Vector2(86.,y+67.),"LB   /   RB      Switch tabs      •      Q   /   E",18,ui.DIM,ui.body,0,3)
	return Vector2i(stops[page],stops[page+1] if page+1<stops.size() else list.size())


func diagnostic(ui, size: Vector2):
	if values[5]:
		var g = ui.game
		var queue: int = g.sand.backlog if is_instance_of(g.session,g.GroupRide) else 0
		var report := "%d FPS   %.1f MS   P99 %.1f   PHYS %.1f   %d%%   SOIL %d" % [roundi(1000./smooth),smooth,slow_ms,physics_us*.001,roundi(scale*100.),queue]
		var top := size.y - 48.
		if g.active == 2:
			# Centre the shared readout on the divider, clear of both riders.
			top = size.y-303. if g.layout == 1 else size.y*.5-19.
		ui.box(size.x*.5-284.,top,568.,38.,Color("07111cea"))
		ui.txt(Vector2(size.x*.5,top+26.),report,18,ui.CYAN,ui.DISPLAY,1)
