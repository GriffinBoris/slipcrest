extends RefCounted

const LABELS := ["Induction", "Final drive", "Differential", "Compression", "Rebound", "Paddle size", "Wear & heat", "Livery"]
const OPTIONS := [
	["Factory", "Turbo kit", "Supercharger"], ["Standard","Short","Tall"],
	["Open", "Limited slip", "Locked"], ["Standard","Soft","Firm"],
	["Standard","Quick","Slow"], ["Standard","Shallow","Deep"],
	["Off","On"], ["Factory","Saffron","Glacier","Ember","Midnight"]
]
const NOTES := [
	"Turbo builds with revs. A blower pulls from down low.",
	"Short pulls harder. Tall stretches each gear.",
	"Lock the rear axle to share torque on uneven ground.",
	"Resist the spring compressing over a bump.",
	"Control how fast the suspension extends again.",
	"Deeper paddles scoop more sand and add drag.",
	"Heat and hard impacts cost power. Service at a stop.",
	"Find 3 landmarks for Glacier and 10 for Ember."
]
const SLOTS := ["Build A", "Build B", "Build C"]
const EMPTY := [0,0,0,0,0,0,0,0]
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
		if index == 7:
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
	var hp := PackedVector2Array()
	var torque := PackedVector2Array()
	var peak := Vector2.ZERO
	for k in 97:
		var v: Vector2 = m.dyno(1400.+k*90.)
		peak = peak.max(v)
		hp.append(Vector2(k,v.x))
		torque.append(Vector2(k,v.y))
	ui.txt(pos,"ENGINE DYNO",34,ui.PAPER,ui.DISPLAY)
	ui.txt(pos+Vector2(586.,0.),"FULL LOAD   /   ESTIMATE",18,ui.DIM,ui.body,2)
	var graph := pos + Vector2(0.,235.)
	for j in 5:
		ui.box(graph.x,graph.y-40.*j,592.,1.,Color("d7ebff35"))
	for k in hp.size():
		hp[k] = graph + hp[k]*Vector2(592./96.,-160./peak.x)
		torque[k] = graph + torque[k]*Vector2(592./96.,-160./peak.y)
	ui.draw_polyline(hp,ui.ORANGE,3.,true)
	ui.draw_polyline(torque,ui.CYAN,3.,true)
	ui.txt(graph+Vector2(0.,26.),"1,400",17,ui.DIM)
	ui.txt(graph+Vector2(592.,26.),"10,040 RPM",17,ui.DIM,ui.body,2)
	ui.txt(graph+Vector2(0.,61.),"%d HP"%roundi(peak.x),28,ui.ORANGE,ui.DISPLAY)
	ui.txt(graph+Vector2(165.,61.),"%d LB-FT"%roundi(peak.y),28,ui.CYAN,ui.DISPLAY)
	var idx := LABELS.find(g.rows()[g.cursor])
	ui.txt(graph+Vector2(0.,100.),NOTES[idx] if idx>=0 else "Both curves scale to their own peak.",20,ui.PAPER)
