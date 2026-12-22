extends RefCounted
# Device-local choices. Neither the room creator nor a downloaded world
# changes the player's input curve, audio mix or rendering budget.
const LABELS := ["Steering", "Throttle", "Air response", "Countersteer", "Frame target", "Telemetry", "HUD", "Master volume", "Ride name", "Mirrors", "Back"]
const NAMES := ["Scout","Sierra","Raven","Strider","Flint","Arrow","Atlas","Comet","Echo","Tango","Nova","Duster","Mesa","Bandit","Luna","Delta"]
const LEVELS := [
	["Precise","Linear","Quick","Sharp"], ["Progressive","Linear","Quick","Instant"],
	["Smooth","Standard","Fast"], ["Manual","Light","Strong"],
	["Native","60 FPS","45 FPS","30 FPS"], ["Off","On"], ["Full","Minimal","Contrast"],
	["Mute","10%","20%","30%","40%","50%","60%","70%","80%","90%","100%"], NAMES,
	["Off","On"]
]
const TIPS := [
	"Adjust the steering curve. Full stick still reaches full lock.",
	"Shape trigger response. Instant delivers full power sooner.",
	"Scale pitch, roll and yaw authority during a jump.",
	"Help catch a slide as you release the steering stick.",
	"Adaptive resolution keeps menus sharp. Native locks the 3D scale.",
	"Show FPS, frame time, render scale and the incoming sand queue.",
	"Select the full dash, a small speed readout or high contrast.",
	"The volume of all game sounds on this device.",
	"Share a callsign with your room. Your number identifies your seat.",
	"Cockpit mirror in a rail, truck or UTV. Single screen only."
]
var values := [1,1,1,0,1,0,0,10,0,0]
var open := false
var previous := 0
const BALANCED := .85
const SPLIT_FLOOR := .80
const FULL := .94
var scale := 1.
var period := 0.
var frames := 0
var smooth := 16.66
var slow := 0
var fast := 0
var recovery_delay := 0.
var physics_us := 0.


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
		if k==4:
			scale = 1.
			fast = 0
			slow = 0
			recovery_delay = 0.
			apply_scale(g)
		if k==7:
			mix()


func control(input: Array, m) -> Array:
	if values[0]==1 and values[1]==1 and values[2]==1 and values[3]==0:
		return input
	var a := input.duplicate()
	a[0] = minf(1.,pow(maxf(a[0],0.),[1.65,1.,.72,.45][values[1]])*(1.18 if values[1]==3 else 1.))
	a[2] = signf(a[2])*pow(absf(a[2]),[1.53,1.,.73,.52][values[0]])
	if not m.grounded:
		for i in [2,3,4]:
			a[i] = clampf(a[i]*[.65,1.,1.42][values[2]],-1.,1.)
	elif values[3] and m.v.dot(m.basis.z)>4.:
		var slip := atan2(m.v.dot(m.basis.x),m.v.dot(m.basis.z))
		a[2] = clampf(a[2]+clampf(slip,-.8,.8)*(1.-absf(a[2]))*values[3]*.44,-1.,1.)
	return a


func apply_scale(g):
	# A split ride may have ended below the solo minimum.
	if g.mode == g.Mode.RIDE:
		scale = maxf(scale,SPLIT_FLOOR if g.active==2 else BALANCED)
	var active_scale := scale if g.mode==g.Mode.RIDE else 1.
	for view in g.views:
		view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if active_scale < 1. else Viewport.SCALING_3D_MODE_BILINEAR
		view.fsr_sharpness = 1.35
		view.scaling_3d_scale = active_scale
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if active_scale < 1. or not g.high else Viewport.SCREEN_SPACE_AA_DISABLED
		view.msaa_3d = Viewport.MSAA_2X if g.high and active_scale >= 1. else Viewport.MSAA_DISABLED
		view.mesh_lod_threshold = (1. if g.high else 1.65) / (view.scaling_3d_scale*view.scaling_3d_scale)
	var full_detail: bool = g.high and active_scale >= FULL
	for field in g.fields:
		field.detail(not full_detail)
	g.desert.budget = active_scale
	g.desert.quality(g.high, full_detail)


func tick(g, dt: float):
	if dt<=0. or dt>.15 or g.views.is_empty():
		return
	frames += 1
	period += dt
	if period < .8:
		return
	smooth = 1000.*period/frames
	var elapsed := period
	period = 0.
	frames = 0
	if not values[4] or g.demo:
		return
	recovery_delay = maxf(0., recovery_delay - elapsed)
	var target := 1000./float([60,60,45,30][values[4]])
	slow = slow+1 if smooth>target*1.10 else 0
	fast = fast+1 if smooth<=target*1.025 else 0
	var next := scale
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
		return [["HANDLING","DISPLAY","PROFILE"],[0,4,8]]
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
		var queue: int = g.sand.strokes.size() if is_instance_of(g.session,g.GroupRide) else 0
		var report := "%d FPS     %.1f MS     PHYS %.1f MS     %d%%     SOIL %d" % [roundi(1000./smooth),smooth,physics_us*.001,roundi(scale*100.),queue]
		ui.box(size.x*.5-249.,size.y-48.,498.,38.,Color("07111cea"))
		ui.txt(Vector2(size.x*.5,size.y-22.),report,20,ui.CYAN,ui.DISPLAY,1)
