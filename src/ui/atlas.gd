extends RefCounted
# The atlas samples the actual seeded ground and keeps only one chart.
const Points = preload("res://src/simulation/terrain/district.gd")
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Rig = preload("res://src/rendering/vehicles/rig.gd")
const Gear = ["Pump impeller","Fuel rail","Oil cooler","Shock reservoir","Forged hub","Radiator core"]
var pin := Vector2.ZERO
var has_pin := false
var open := false
var rows := []
var index := 0
var center := Vector2.ZERO
var zoom := 0
var span := 1800.
var chart: ImageTexture
var origin := Vector2.ZERO
var calls := 0
var stranded: Machine
var harness: Rig
var timer := 0.
var parts := 0
var xp := PackedFloat32Array([0.,0.,0.,0.,0.,0.])
var daily := -1
var day := 0
var daily_air := 0.
var sample := 0.
var visits := {}
var drop: Variant = null
var record := 0.
var caches := PackedVector2Array()
var world := -1


func load_data(cfg: ConfigFile):
	day = int(Time.get_unix_time_from_system()/86400.)
	daily_air = .7+.1*posmod(day,6)
	daily = int(cfg.get_value("atlas","day",-1))
	record = clampf(float(cfg.get_value("atlas","recovery",0.)),0.,86400.)
	calls = clampi(int(cfg.get_value("atlas","calls",0)),0,99999)
	parts = int(cfg.get_value("atlas","parts",0))&63
	var earned = cfg.get_value("atlas","mileage",PackedFloat32Array())
	if earned is PackedFloat32Array and earned.size()==6:
		xp = earned
	var known = cfg.get_value("atlas","visited",{})
	if known is Dictionary and known.size()<=512:
		visits = known


func save(cfg: ConfigFile):
	cfg.set_value("atlas","day",daily)
	cfg.set_value("atlas","calls",calls)
	cfg.set_value("atlas","recovery",record)
	cfg.set_value("atlas","parts",parts)
	cfg.set_value("atlas","mileage",xp)
	cfg.set_value("atlas","visited",visits)


func clear():
	drop = null
	if harness:
		harness.free()
		harness = null
	stranded = null
	has_pin = false
	open = false
	rows.clear()
	chart = null
	sample = 0.


func generate(seed_value: int):
	if world==seed_value:
		return
	world = seed_value
	caches.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x375b7a
	for i in 6:
		caches.append(Machine.SITES[i]+Vector2.from_angle(rng.randf_range(.68,2.5))*rng.randf_range(145.,350.))


static func flat(m) -> Vector2:
	return Vector2(m.p.x,m.p.z)


func local(g) -> bool:
	return not g.session.playing and not g.training and g.event.kind==g.Events.FREE


func step(g,dt: float):
	var m = g.riders[0]
	if stranded:
		stranded.step(dt,0.,0.,0.,0.,0.,false)
		m.collide(stranded)
		timer += dt
		if g.tow.attached and flat(stranded).distance_to(origin)>=18.3 and not stranded.bogged:
			g.tow.release()
			calls += 1
			record = timer if record==0. else minf(record,timer)
			g.event.credits += 125
			g.notify_user("Recovery complete    /    +125 CR    /    %.1f s" % timer)
			if harness:
				harness.free()
				harness = null
			stranded = null
			has_pin = false
			g.save_stats()
	for rider in g.riders:
		if rider.disabled>0.:
			continue
		var previous := xp[rider.kind]
		xp[rider.kind] += dt*minf(95.,rider.v.length())
		if previous<8046.72 and xp[rider.kind]>=8046.72:
			g.notify_user("Five miles   /   Midnight livery unlocked")
		if local(g) and daily!=day and rider.landing_time>1.9 and rider.last_air>=daily_air and rider.grounded:
			daily = day
			g.event.credits += 75
			g.notify_user("Daily flight complete    /    +75 CR")
			g.save_stats()
	sample -= dt
	if sample>0.:
		return
	sample = .2
	var p := flat(m)
	if has_pin and p.distance_to(pin)<9.:
		has_pin = false
	if not local(g):
		return
	for i in caches.size():
		if parts & (1<<i):
			continue
		var found := false
		for rider in g.riders:
			if rider.grounded and rider.disabled<=0. and flat(rider).distance_squared_to(caches[i])<36.:
				found = true
		if found:
			parts |= 1<<i
			if g.outposts:
				g.outposts.salvage(g)
			g.event.credits += 60
			g.notify_user(Gear[i]+" recovered    /    +60 CR")
			g.save_stats()
	for site in g.landscape.active.values():
		if p.distance_squared_to(site.center)<1156.:
			var key := str(g.world_seed)+"_"+str(site.seed_id)
			if visits.size()<512:
				visits[key] = [site.title,site.center]
	if p.distance_to(Points.GARAGE)<8. and m.v.length()<1.3 and (m.damage>0. or m.temperature>85.):
		m.service()
		g.notify_user("Copper Wells    /    Vehicle serviced")


func dispatch(g):
	if stranded:
		g.tow.release()
		if harness:
			harness.free()
			harness = null
		stranded = null
		g.notify_user("Recovery cancelled")
		return
	var m = g.riders[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = g.world_seed ^ (calls*37+day)
	for i in 48:
		var at := flat(m) + Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(80.,225.)
		if not g.inside_area(at) or g.sand.normal(at.x,at.y,1.).y<.986 or g.landscape.obstacles.Obstacle(at).length_squared()>0.:
			continue
		origin = at
		stranded = Machine.new(g.sand,Machine.UTILITY)
		stranded.spawn(at)
		stranded.bury_for_rescue()
		if g.views:
			harness = Rig.new()
			g.desert.add_child(harness)
			harness.setup(stranded,true)
			harness.sync()
		timer = 0.
		g.resume()
		g.notify_user("Recovery   /   Hook up and tow the quad 60 ft")
		return
	g.notify_user("No safe recovery site   /   Move and retry")


func show(g):
	open = true
	index = 0
	zoom = 0
	rows = [["Current position",flat(g.riders[0]),false]]
	if is_instance_of(g.session,g.GroupRide):
		for id in g.session.rally.extra.pins:
			rows.append([g.session.rally.extra.name_for(g.session.room,id)+" pin",g.session.rally.extra.pins[id],false])
	for j in Points.NAMES.size():
		if local(g) or g.inside_area(Points.SITES[j]):
			rows.append([Points.NAMES[j],Points.SITES[j],true])
	for i in range(g.PARK_START+g.Parks.PLACES.size()):
		if i==g.MARKED:
			continue
		var at: Vector2 = g.start_at(i)
		if local(g) or g.inside_area(at):
			rows.append([g.place_name(i),at,true])
	if local(g):
		for i in caches.size():
			if not (parts & (1<<i)):
				rows.append(["Salvage   /   "+Gear[i],caches[i],false])
		for key in visits:
			var v = visits[key]
			if str(key).begins_with(str(g.world_seed)+"_") and v is Array and v.size()==2 and v[0] is String and v[1] is Vector2:
				rows.append([v[0],v[1],false])
	if g.views:
		redraw(g)


func redraw(g):
	span = [2400.,650.,17000.][zoom]
	center = rows[index][1]
	var map := Image.create(184,144,false,Image.FORMAT_RGB8)
	# Hillshade uses marching rows. Keep the cursor anchored at chart centre.
	var prev := PackedFloat32Array()
	prev.resize(184)
	var cell := span/184.
	for y in 144:
		var last := 0.
		for x in 184:
			var at := center+Vector2(x-92,y-72)*cell
			var h: float = g.sand.base(at.x,at.y)
			var slope := clampf((h-last+.65*(h-prev[x]))/cell,-.55,.55)
			var ink := Color("233938").lerp(Color("d3a464"),smoothstep(-35.,83.,h))
			var line := 1. if fposmod(h,10.)>1.1 else .76
			map.set_pixel(x,y,ink*(1.+slope)*line)
			last = h
			prev[x] = h
	chart = ImageTexture.create_from_image(map)


func press(g,cmd: String):
	if cmd in ["back","pause"]:
		open = false
	elif cmd in ["up","down","left","right"]:
		if cmd in ["left","right"]:
			zoom = posmod(zoom+(1 if cmd=="right" else -1),3)
		else:
			index = posmod(index+(1 if cmd=="down" else -1),rows.size())
		if g.views:
			redraw(g)
	elif cmd=="ok":
		has_pin = index!=0
		pin = rows[index][1]
		open = false
		g.resume()
		g.notify_user(("Shared pin   /   " if g.session.playing else "Route   /   ")+rows[index][0] if has_pin else "Waypoint cleared")
	elif cmd=="cam" and rows[index][2] and local(g) and not stranded:
		g.tow.release()
		g.replay.reset()
		g.area_center = rows[index][1]
		g.markers.clear()
		drop = g.area_center
		for i in g.active:
			var p: Vector2 = g.area_center+Vector2(4*i,0)
			g.riders[i].spawn(p)
			g.hunt.reset(i)
			g.clear_fall(i)
			if g.cameras:
				g.cameras[i].initialized = false
		has_pin = false
		open = false
		g.resume()
		g.notify_user(rows[index][0])


func project(p: Vector2) -> Vector2:
	return Vector2(1050,440)+(p-center)*920./span


func draw(ui,s: Vector2):
	var g = ui.game
	ui.box(0,0,s.x,s.y,Color("080f19fa"))
	ui.mark(75,62,1.)
	ui.txt(Vector2(155,85),"FIELD GUIDE    /    %06d" % g.world_seed,23,ui.CYAN)
	ui.txt(Vector2(70,159),"DESERT MAP",76,ui.PAPER,ui.DISPLAY)
	var start := clampi(index-4,0,maxi(0,rows.size()-9))
	for j in range(start,mini(start+9,rows.size())):
		var y := 195.+(j-start)*48.
		ui.box(74,y,464.,44.,ui.ORANGE if j==index else Color("152536"))
		ui.txt(Vector2(92,y+31.),rows[j][0].to_upper(),25,ui.PAPER,ui.DISPLAY)
		var miles: float = rows[j][1].distance_to(rows[0][1])/1609.344
		ui.txt(Vector2(520,y+30.),"%.1f MI" % miles,18,ui.PAPER,ui.body,2)
	var m = g.riders[0]
	ui.txt(Vector2(74,676),"DAILY    /    %.1f S AIR    +75 CR" % daily_air if day!=daily else "DAILY    /    COMPLETE",26,ui.YELLOW,ui.DISPLAY)
	ui.txt(Vector2(74,714),"%s   /   %.1f MI   •   %d RECOVERIES" % [g.RIDES[m.kind].to_upper(),xp[m.kind]/1609.344,calls],21,ui.CYAN,ui.DISPLAY)
	ui.txt(Vector2(74,749),"Drive 5 mi per vehicle to unlock Midnight.",19,ui.DIM)
	if record>0.:
		ui.txt(Vector2(74,780),"BEST RECOVERY   /   %.1f S" % record,19,ui.CYAN,ui.DISPLAY)
	if chart:
		ui.draw_texture_rect(chart,Rect2(590,80,920,720),false)
	for i in range(1,8):
		ui.box(590+i*115,80,1,720,Color("efeed127"))
		ui.box(590,80+i*90,920,1,Color("efeed127"))
	for i in rows.size():
		var pos := project(rows[i][1])
		if not Rect2(602,92,896,696).has_point(pos):
			continue
		ui.disc(pos,9.,ui.INK)
		ui.disc(pos,6.,ui.CYAN if not i else (ui.YELLOW if not rows[i][2] else ui.PAPER))
	if is_instance_of(g.session,g.GroupRide):
		for rider in g.session.peers.values():
			var pos := project(flat(rider.model))
			if Rect2(602,92,896,696).has_point(pos):
				ui.disc(pos,7.,ui.ORANGE)
	for i in 32:
		var origin := Vector2(1050,440)
		ui.draw_line(origin + 19.*Vector2.from_angle(i*TAU/32.),origin + 19.*Vector2.from_angle((i+1)*TAU/32.),ui.YELLOW,3.,true)
	ui.txt(Vector2(1050,403),rows[index][0],26,ui.PAPER,ui.body,1,5)
	ui.txt(Vector2(1484,774),"%.1f MI ACROSS" % (span/1609.344),22,ui.PAPER,ui.DISPLAY,2,4)
	var hint := "↑ ↓  Place      ‹ ›  Zoom      A / Enter  Pin      B / Esc  Back"
	if rows[index][2] and local(g) and not stranded:
		hint += "      X / C  Fast travel"
	ui.txt(Vector2(73,853),hint,23,ui.PAPER)


func guide(ui, size: Vector2, i: int):
	var g = ui.game
	if not g.hud or (not has_pin and not stranded):
		return
	var m = g.riders[i]
	var goal := flat(stranded) if stranded else pin
	var delta := goal-flat(m)
	var relative := wrapf(Vector2(m.basis.z.x,m.basis.z.z).angle()-delta.angle(),-PI,PI)
	var x := size.x*.5-clampf(relative,-1.,1.)*248.
	var label := "%d FT" % roundi(delta.length()/.3048)
	if stranded:
		if not g.tow.attached:
			label = "QUAD   /   "+label if delta.length()>9.14 else g.controls.hint(g.controls.slots[0],"tow")+"    ATTACH"
		else:
			label = "PULL   /   %d FT LEFT" % ceili(maxf(0.,18.3-goal.distance_to(origin))/.3048)
	ui.txt(Vector2(x,257. if g.rear_view.view else 205.),("◀   " if relative>.46 else "")+label+("   ▶" if relative<-.46 else ""),25,ui.YELLOW,ui.DISPLAY,1,4)
