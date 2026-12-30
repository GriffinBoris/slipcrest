extends SceneTree

const Island = preload("res://tests/IslandFixture.cs")
static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Sand=preload("res://src/simulation/terrain/Sand.cs")
const Machine=preload("res://src/simulation/vehicles/Machine.cs")
const DT:=1./120.
var checks:=0
var fails:=0

func check(ok:bool,message:String):
	checks+=1
	if not ok:
		printerr("FAIL ",message)
		fails+=1

# Rough lava at Blackreach, for a wheel to climb over.
const LAVA:=Vector2(-2120.,1500.)

# The same flat base and identical wheels in both runs. Only the shared
# contact survey differs, so suspension changes cannot come from a dune.
const Lane = preload("res://tests/fixtures/ContactDepthLane.cs")


func traverse(model:int,rough:bool)->PackedFloat32Array:
	var surface:=Lane.new()
	surface.surveyed=rough
	var m = MachineApi.Create(surface,model)
	m.spawn(LAVA)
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
	var world:=Sand.new()
	var peer:=Sand.new()
	# Blocks on lava, plates of salt, stones, and roots in the woods.
	var sites:=[LAVA,Vector2(-1241.,1840.),Vector2(-809.,1040.),Vector2(-400.,-700.)]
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
			var h = world.field.Lift(x,z)
			low=minf(low,h)
			high=maxf(high,h)
			if j:worst=maxf(worst,absf(h-last))
			agree=agree and world.height(x,z)==peer.height(x,z)
			last=h
		print("  ",site,"   ",snappedf(1000.*(high-low),.1)," mm relief    max step ",snappedf(1000.*worst,.1)," mm")
		check(agree,"two independent surveys agree")
		check(worst<.018 and high-low>.017,"continuous wheel-scale relief at "+str(site))
	var spot:=Vector2i(roundi(LAVA.x/spec.SandPitch),roundi(LAVA.y/spec.SandPitch))
	var p = Vector2(spot)*spec.SandPitch
	var undug:=world.height(p.x,p.y)
	check(absf(world.rock(spot)-undug)<.000001,"banks rest on the same height as the wheels")
	world.add(spot,-.17,.8,false)
	check(absf(world.height(p.x,p.y)-undug+.17)<.00001,"rut retains its measured depth")
	check(world.rock(spot)==undug and peer.height(p.x,p.y)==undug,"stamps do not alter permanent support")
	for model in spec.MachineTruck+1:
		var rough:=traverse(model,true)
		var flat:=traverse(model,false)
		var rms:=0.
		for i in rough.size():rms+=pow(rough[i]-flat[i],2)
		rms=sqrt(rms/rough.size())
		print("  Vehicle ",model," suspension difference ",snappedf(rms*1000.,.1)," mm RMS")
		check(rms>.003 and rms<.066,"vehicle follows the surface "+str(model))
	print("Contact depth: ",checks," checks, ",fails," failures")
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(fails>0))
