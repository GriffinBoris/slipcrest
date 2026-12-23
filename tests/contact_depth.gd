extends SceneTree
const Sand=preload("res://src/simulation/terrain/sand.gd")
const Bed=preload("res://src/simulation/terrain/contact_bed.gd")
const Route=preload("res://src/delivery/copper_run.gd")
const Drives=preload("res://src/delivery/field_games.gd")
const Machine=preload("res://src/simulation/vehicles/machine.gd")
const DT:=1./120.
var checks:=0
var fails:=0

func check(ok:bool,message:String):
	checks+=1
	if not ok:
		printerr("FAIL ",message)
		fails+=1

# The same flat base and identical wheels in both runs. Only the shared
# contact survey differs, so suspension changes cannot come from a dune.
class Lane extends Sand:
	var surveyed:=true
	func base(_x:float,_z:float)->float:
		return 0.
	func sheet(x:float,z:float)->Vector2:
		return Vector2(ContactBed.lift(x,z,8.,.79,0.,0.) if surveyed else 0.,.27)

func traverse(model:int,rough:bool)->PackedFloat32Array:
	var surface:=Lane.new()
	surface.surveyed=rough
	var m:=Machine.new(surface,mini(model,Machine.TRUCK))
	var setup=Drives.DEFAULT.duplicate()
	setup[0]=model
	Drives.tune(m,setup)
	m.spawn(Vector2(331.,317.))
	m.v.z=14.
	m.parked=false
	for w in m.wheels:w.speed=14./w.radius
	var report:=PackedFloat32Array()
	var peak:=0.
	var gaps:=0
	for i in 210:
		m.step(DT,.32,0.,0.,0.,0.,false)
		surface.settle(DT)
		peak=maxf(peak,absf(m.v.y))
		if not m.grounded:gaps+=1
		if i>=40:report.append(m.wheels[0].compression)
	check(m.crash_count==0 and gaps<28 and m.total>15. and peak<2.,"stable crossing for vehicle "+str(model))
	return report

func _initialize():
	check(Bed.data.size()==256*256*4,"four contact surveys")
	var world:=Sand.new()
	var peer:=Sand.new()
	var route:=Route.create()
	var cell:=Vector2i(-5440,-6240)
	var cached:=world.rock(cell)
	world.haul=route
	peer.haul=Route.create()
	check(world.soil.Samples == 0,"survey invalidates old support cache")
	for layer in 4:
		var seamless:=true
		for j in 90:
			var u:float=sin(.314*j)
			var v:float=cos(.717*j)
			seamless=seamless and absf(Bed.sample(u,v,layer)-Bed.sample(u-1.,v+1.,layer))<.000001
		check(seamless,"wrapped contact scan "+str(layer))
	var sites:=[Vector2(-219.,-253.),Vector2(-214.,-257.),Vector2(191.,-181.),
		Vector2(332.,344.),Vector2(11469.,-600.)]
	for site:Vector2 in sites:
		var low:=INF
		var high:=-INF
		var worst:=0.
		var agree:=true
		var last:=0.
		for j in 601:
			var p:=site+Vector2(.01*j-3.,.43*sin(j*.016))
			var x:=p.x
			var z:=p.y
			var h:=Bed.lift(x,z,8.*(1.-route.track(x,z)),Sand.District.ground(x,z),
				Sand.MX.prepared(p),world.playa(x,z))
			low=minf(low,h)
			high=maxf(high,h)
			if j:worst=maxf(worst,absf(h-last))
			agree=agree and world.height(x,z)==peer.height(x,z)
			last=h
		print("  ",site,"   ",snappedf(1000.*(high-low),.1)," mm relief    max step ",snappedf(1000.*worst,.1)," mm")
		check(agree,"two independent surveys agree")
		check(worst<.018 and high-low>.017,"continuous wheel-scale relief at "+str(site))
	var road_cell:=Vector2i(roundi(-212.88/Sand.PITCH),roundi(-255./Sand.PITCH))
	var p:=Vector2(road_cell)*Sand.PITCH
	var undug:=world.height(p.x,p.y)
	check(absf(world.rock(road_cell)-undug)<.000001,"banks rest on the same height as the wheels")
	world.add(road_cell,-.17,.8,false)
	check(absf(world.height(p.x,p.y)-undug+.17)<.00001,"rut retains its measured depth")
	check(world.rock(road_cell)==undug and peer.height(p.x,p.y)==undug,"stamps do not alter permanent support")
	check(is_finite(cached) and Bed.lift(0.,0.,8.,0.,0.,0.)==0.,"no contact tile outside survey")
	for model in 7:
		var rough:=traverse(model,true)
		var flat:=traverse(model,false)
		var rms:=0.
		for i in rough.size():rms+=pow(rough[i]-flat[i],2)
		rms=sqrt(rms/rough.size())
		print("  Vehicle ",model," suspension difference ",snappedf(rms*1000.,.1)," mm RMS")
		check(rms>.003 and rms<.066,"vehicle follows the surface "+str(model))
	print("Contact depth: ",checks," checks, ",fails," failures")
	quit(int(fails>0))
