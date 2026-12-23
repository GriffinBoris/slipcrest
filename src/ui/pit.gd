extends RefCounted

const LABELS := ["Induction", "Final drive", "Differential", "Compression", "Rebound", "Paddle size", "Wear & heat", "Livery", "Front PSI", "Rear PSI"]
const OPTIONS := [
	["Factory", "Turbo kit", "Supercharger"], ["Standard","Short","Tall"],
	["Open", "Limited slip", "Locked"], ["Standard","Soft","Firm"],
	["Standard","Quick","Slow"], ["Standard","Shallow","Deep"],
	["Off","On"], ["Factory","Saffron","Glacier","Ember","Midnight"],
	["0","+1","+2","+3","-3","-2","-1"],["0","+1","+2","+3","-3","-2","-1"]
]
const NOTES := [
	"Turbo builds with revs. A blower pulls from down low.",
	"Short pulls harder. Tall stretches each gear.",
	"Lock the rear axle to share torque on uneven ground.",
	"Resist the spring compressing over a bump.",
	"Control how fast the suspension extends again.",
	"Deeper paddles scoop more sand and add drag.",
	"Heat and hard impacts cost power. Service at a stop.",
	"Find 3 landmarks for Glacier and 10 for Ember.",
	"Adjust front pressure to change flotation and steering bite.",
	"Lower rear pressure spreads the load over softer sand."
]
const SLOTS := ["Build A", "Build B", "Build C"]
const EMPTY := [0,0,0,0,0,0,0,0,0,0]
var dyno_id := 0
var curves := []
var peak := Vector2.ZERO
var peak_at := Vector2.ZERO
var scale_max := Vector2.ZERO
var stroke := PackedFloat32Array()
var preview_time := 0.
var preview_label := ""
var test_id := 0
var lab := false
var log_open := false
var book := [{},{}]
var visit_delay := 0.


func _id(i: int, model: int) -> String:
	return "p%d_v%d" % [i,model]


func slot(g, i: int, model: int) -> int:
	return clampi(int(g.config.get_value("preset",_id(i,model),0)),0,2)


func _key(g, i: int, model: int) -> String:
	return _id(i,model) + "_" + str(slot(g,i,model))


func _read(data, table: Array) -> Array:
	var result := []
	for j in table.size():
		var v: int = data[j] if data is Array and j < data.size() and data[j] is int else 0
		result.append(clampi(v,0,table[j].size()-1))
	return result


func settings(g, i: int, model: int) -> Array:
	return _read(g.config.get_value("tune", _key(g,i,model), EMPTY), OPTIONS)


func reset(g):
	g.config.set_value("tune",_key(g,g.mechanic,g.selection[g.mechanic]),EMPTY.duplicate())


func _change(g, direction: int):
	var i: int = g.mechanic
	var model: int = g.selection[i]
	var current := _key(g,i,model)
	g.config.set_value("parts",current,g.builds[i][model].duplicate())
	g.config.set_value("trim",current,g.trims[i][model].duplicate())
	g.config.set_value("preset",_id(i,model),posmod(slot(g,i,model)+direction,3))
	var next := _key(g,i,model)
	g.builds[i][model] = _read(g.config.get_value("parts",next,[]),g.CHOICES)
	g.trims[i][model] = _read(g.config.get_value("trim",next,[]),g.FINISHES)


func value(g, title: String) -> String:
	var model: int = g.selection[g.mechanic]
	if title == "Build slot":
		return SLOTS[slot(g,g.mechanic,model)]
	var idx := LABELS.find(title)
	if idx < 0:
		return ""
	if idx == 2 and model == 0:
		return "Single wheel"
	if idx == 5 and g.builds[g.mechanic][model][0] != 1:
		return "Fit paddles"
	if idx>=8 and g.riders:
		var tire = g.riders[0].wheels[0 if idx==8 else -1]
		return "%.1f PSI" % tire.psi
	return OPTIONS[idx][settings(g,g.mechanic,model)[idx]]


func edit(g, title: String, direction: int) -> bool:
	var i: int = g.mechanic
	var model: int = g.selection[i]
	if title == "Build slot":
		_change(g, direction)
	elif title in ["Performance lab","Rider log","Back to workshop"]:
		var last := "Performance lab" if lab else "Rider log"
		lab = title == "Performance lab"
		log_open = title == "Rider log"
		g.cursor = 0 if lab or log_open else g.rows().find(last)
	elif title in LABELS:
		var index := LABELS.find(title)
		if index == 2 and model == 0:
			return true
		if index == 5 and g.builds[i][model][0] != 1:
			g.notify_user("Choose Paddle tires in the workshop first")
			return true
		var setup := settings(g,i,model)
		var n: int = OPTIONS[index].size()
		if index in [8,9]:
			var trim := int(OPTIONS[index][setup[index]])
			setup[index] = posmod(clampi(trim+direction,-3,3),7)
		elif index == 7:
			var found: int = book[i].places.size()
			var unlocked := [0,1]
			if found>=3:
				unlocked.append(2)
			if found>=10:
				unlocked.append(3)
			if g.atlas.xp[model]>=8046.72 or g.atlas.parts==63:
				unlocked.append(4)
			setup[index] = unlocked[posmod(unlocked.find(setup[index])+direction,unlocked.size())]
		else:
			setup[index] = posmod(setup[index]+direction,n)
		g.config.set_value("tune",_key(g,i,model),setup)
	else:
		return false
	g.showcase()
	return true


func load_book(config: ConfigFile):
	for i in 2:
		var section := "journal%d"%i
		var places = config.get_value(section,"landmarks",PackedInt32Array())
		book[i] = {
			"places": places if places is PackedInt32Array else PackedInt32Array(),
			"distance": maxf(0.,float(config.get_value(section,"distance",0.))),
			"air": maxf(0.,float(config.get_value(section,"air",0.))),
			"mph": maxf(0.,float(config.get_value(section,"mph",0.))),
			"drift": maxf(0.,float(config.get_value(section,"drift",0.))),
			"drifting": 0., "rounds": maxi(0,int(config.get_value(section,"rounds",0)))
		}


func save_book(config: ConfigFile):
	for i in 2:
		var section := "journal%d"%i
		for key in ["distance","air","mph","drift","rounds"]:
			config.set_value(section,key,book[i][key])
		config.set_value(section,"landmarks",book[i].places)


func track(g, dt: float):
	visit_delay -= dt
	for i in g.active:
		var m = g.riders[i]
		var row: Dictionary = book[i]
		row.distance += dt * m.v.length()
		row.air = maxf(row.air,m.best_air)
		row.mph = maxf(row.mph,m.speed()*.621371192)
		row.drifting = row.drifting+dt if m.drift_angle()>.18 and m.grounded and m.disabled<=0. else 0.
		row.drift = maxf(row.drift,row.drifting)
		if visit_delay > 0. or g.event.kind or m.disabled > 0. or not m.grounded:
			continue
		var at := Vector2(m.p.x,m.p.z)
		for site in g.landscape.active.values():
			if at.distance_squared_to(site.center) > 34.*34.:
				continue
			var key: int = hash(Vector3i(site.key.x,site.key.y,g.world_seed)) & 0x7fffffff
			if key in row.places or row.places.size() >= 8192:
				continue
			row.places.append(key)
			var award: String = {3:"   /   Glacier unlocked",10:"   /   Ember unlocked"}.get(row.places.size(),"")
			g.notify_user("P%d    /    %s    •    %d found%s" % [i+1,site.title,row.places.size(),award])
	if visit_delay <= 0.:
		visit_delay = .23


func draw(ui, s: Vector2):
	var g = ui.game
	var m = g.riders[0]
	var at := Vector2(s.x-742.,s.y-457.)
	var pos := at + Vector2(34.,45.)
	ui.box(at.x,at.y,670.,405.,Color("0a141eee"))
	ui.box(at.x,at.y,6.,388.,ui.ORANGE)
	if log_open:
		var row: Dictionary = book[g.mechanic]
		ui.txt(pos,"RIDER  %02d     /     CAREER"%(g.mechanic+1),34,ui.PAPER,ui.DISPLAY)
		var labels := ["MILES","TOP SPEED","BEST AIR","LONGEST DRIFT","LANDMARKS","ROOM FINISHES"]
		var values := ["%.1f"% (row.distance/1609.344), "%d MPH"%roundi(row.mph), "%.2f S"%row.air,
			"%.2f S"%row.drift, str(row.places.size()), str(row.rounds)]
		for k in labels.size():
			var p := pos + Vector2(206.*(k%3),75.+100.*(k/3))
			ui.txt(p,labels[k],18,ui.DIM)
			ui.txt(p+Vector2(0.,44.),values[k],40,ui.PAPER,ui.DISPLAY)
		ui.txt(pos+Vector2(0.,285.),NOTES[7],21,ui.CYAN)
		return
	if g.rows()[g.cursor] == "Livery":
		ui.txt(pos,"TEAM GRAPHICS",34,ui.PAPER,ui.DISPLAY)
		ui.txt(pos+Vector2(580.,0.),value(g,"Livery").to_upper(),29,ui.CYAN,ui.DISPLAY,2)
		for k in OPTIONS[7].size():
			var p := pos + Vector2(0.,55.+49.*k)
			var unlocked: bool = book[g.mechanic].places.size()>=[0,0,3,10,0][k]
			var requirement := "%d LANDMARKS" % [0,0,3,10,0][k]
			if k==4:
				unlocked = g.atlas.xp[m.kind]>=8046.72 or g.atlas.parts==63
				requirement = "5 MI OR ALL 6 PARTS"
			ui.txt(p,OPTIONS[7][k].to_upper(),26,ui.PAPER,ui.DISPLAY)
			ui.txt(p+Vector2(577.,0.),"AVAILABLE" if unlocked else requirement,18,ui.CYAN if unlocked else ui.DIM,ui.body,2)
		ui.txt(pos+Vector2(0.,318.),"Walk around the workshop for a closer look.",21,ui.PAPER)
		return
	var selection: String = g.rows()[g.cursor]
	if selection in ["Compression","Rebound"]:
		draw_travel(ui,pos,m)
		return
	if selection in ["Front PSI","Rear PSI"]:
		draw_axles(ui,pos,m,selection)
		return
	if dyno_id!=m.get_instance_id():
		sweep(m)
	ui.txt(pos,"ENGINE DYNO",34,ui.PAPER,ui.DISPLAY)
	ui.txt(pos+Vector2(586.,0.),"ESTIMATE    /    GRAY = STOCK",17,ui.DIM,ui.body,2)
	var graph := pos+Vector2(40.,220.)
	for j in 5:
		var y := graph.y-38.*j
		ui.box(graph.x,y,502.,1.,Color("d7ebff35"))
		ui.txt(Vector2(graph.x-6.,y+5.),str(roundi(scale_max.x*j/4.)),15,ui.ORANGE,ui.body,2)
		ui.txt(Vector2(graph.x+512.,y+5.),str(roundi(scale_max.y*j/4.)),15,ui.CYAN)
	for j in 5:
		var x := graph.x+125.5*j
		ui.box(x,graph.y-152.,1.,152.,Color("d7ebff20"))
		ui.txt(Vector2(x,graph.y+22.),str(1400+j*2200)+(" RPM" if j==4 else ""),16,ui.DIM,ui.body,1)
	for i in 4:
		var color: Color = Color("d7ebff6a") if i<2 else (ui.ORANGE if i==2 else ui.CYAN)
		ui.stroke(translated(curves[i],graph),color,1.5 if i<2 else 3.,true)
		if i>=2:
			var tick := roundi((peak_at[i-2]-1400.)/88.)
			ui.disc(graph+curves[i][tick],5.,color)
	ui.txt(pos+Vector2(0.,289.),"%d HP @ %d RPM"%[roundi(peak.x),roundi(peak_at.x)],25,ui.ORANGE,ui.DISPLAY)
	ui.txt(pos+Vector2(590.,289.),"%d LB-FT @ %d RPM"%[roundi(peak.y),roundi(peak_at.y)],25,ui.CYAN,ui.DISPLAY,2)
	var idx := LABELS.find(selection)
	ui.txt(pos+Vector2(0.,335.),NOTES[idx] if idx>=0 else "Curves show full load before clutch and tire loss.",19,ui.PAPER)


static func translated(points: PackedVector2Array, at: Vector2) -> PackedVector2Array:
	return Transform2D(0.,at)*points


func sweep(m):
	dyno_id=m.get_instance_id()
	var stock=preload("res://src/simulation/vehicles/machine.gd").new(m.sand,m.kind)
	curves=[PackedVector2Array(),PackedVector2Array(),PackedVector2Array(),PackedVector2Array()]
	peak=Vector2.ZERO
	scale_max=Vector2.ZERO
	for j in 101:
		var rpm := 1400.+88.*j
		var rated: Vector2=stock.dyno(rpm)
		var tuned: Vector2=m.dyno(rpm)
		for channel in 2:
			if tuned[channel]>peak[channel]:
				peak_at[channel]=rpm
				peak[channel]=tuned[channel]
			curves[channel].append(Vector2(j*5.02,rated[channel]))
			curves[channel+2].append(Vector2(j*5.02,tuned[channel]))
		scale_max=scale_max.max(rated).max(tuned)
	scale_max=(scale_max/20.).ceil()*20.
	for i in 4:
		for j in 101:
			curves[i][j].y*=-152./scale_max[i%2]


# One sprung corner, same spring and bump/rebound rates as the ride. A
# short load pulse compresses the chassis. Tires remain on the bay floor.
func suspension(m):
	stroke.clear()
	test_id=m.get_instance_id()
	var mass: float=m.mass/m.wheels.size()
	var x:=0.
	var v:=0.
	for i in 300:
		var load: float = 1.35*mass*m.G*sin(PI*i/27.) if i<27 else 0.
		var damper: float=m.damping*(m.bump_rate if v>=0. else m.rebound_rate)
		v+=(load-m.stiffness*x-v*damper)/(mass*120.)
		x=clampf(x+v/120.,-m.sag,m.travel)
		if x>=m.travel or x<=-m.sag:
			v=0.
		stroke.append(x)


func preview(g,dt: float):
	if not g.rigs or not g.rigs[0].showroom:
		return
	var rig=g.rigs[0]
	var title: String=g.rows()[g.cursor]
	var active:=title in ["Suspension","Compression","Rebound"]
	var m=g.riders[0]
	if active and (test_id!=m.get_instance_id() or title!=preview_label):
		suspension(m)
		preview_time=0.
	preview_label=title
	preview_time=fposmod(preview_time+dt,2.5) if active and g.shake else 0.
	var target:=stroke[int(preview_time*120.)%300] if active else 0.
	if not is_equal_approx(rig.test_travel,target):
		rig.test_travel=target
		rig.sync()


func draw_travel(ui,pos: Vector2,m):
	if test_id!=m.get_instance_id():
		suspension(m)
	ui.txt(pos,"SUSPENSION TEST",34,ui.PAPER,ui.DISPLAY)
	ui.txt(pos+Vector2(590.,0.),"ONE CORNER   /   2.5 S",17,ui.DIM,ui.body,2)
	var start:=pos+Vector2(0.,206.)
	var points:=PackedVector2Array()
	var high:=0.
	for i in stroke.size():
		points.append(start+Vector2(590.*i/299.,-stroke[i]*148./m.travel))
		high=maxf(high,stroke[i])
	for j in 5:
		ui.box(start.x,start.y-j*37.,590.,1.,Color("d7ebff46"))
	ui.stroke(points,ui.CYAN,3.,true)
	var at:=int(preview_time*120.)%300
	ui.box(points[at].x,start.y-148.,1.,190.,ui.DIM)
	ui.disc(points[at],6.,ui.ORANGE)
	ui.txt(pos+Vector2(0.,293.),"PEAK  %.1f IN    /    TRAVEL  %.1f IN    /    SAG  %.1f IN" % [high*ui.INCHES,m.travel*ui.INCHES,m.sag*ui.INCHES],24,ui.PAPER,ui.DISPLAY)
	ui.txt(pos+Vector2(0.,335.),"Compression resists the bump. Rebound controls the return.",19,ui.DIM)


func draw_axles(ui,pos: Vector2,m,title: String):
	ui.txt(pos,"TIRE PRESSURE",34,ui.PAPER,ui.DISPLAY)
	ui.txt(pos+Vector2(590.,0.),"COLD   /   ±3 PSI",18,ui.DIM,ui.body,2)
	for j in 2:
		var wheel=m.wheels[0 if j==0 else -1]
		var p:=pos+Vector2(0.,78.+j*114.)
		var color: Color=ui.ORANGE if title==LABELS[8+j] else ui.CYAN
		ui.txt(p,"FRONT" if j==0 else "REAR",23,ui.DIM,ui.DISPLAY)
		ui.txt(p+Vector2(0.,48.),"%.1f PSI"%wheel.psi,42,color,ui.DISPLAY)
		ui.txt(p+Vector2(585.,2.),"%.0f%% CONTACT AREA"%[100.*wheel.area],21,color,ui.DISPLAY,2)
		ui.box(p.x+178.,p.y+25.,405.,13.,Color("eef3f539"))
		ui.box(p.x+178.,p.y+25.,minf(405.,205.*wheel.area),13.,color)
		ui.box(p.x+383.,p.y+20.,2.,23.,ui.PAPER)
	ui.txt(pos+Vector2(0.,300.),"White mark is the standard footprint.",19,ui.PAPER)
	ui.txt(pos+Vector2(0.,334.),NOTES[LABELS.find(title)],19,ui.DIM)
